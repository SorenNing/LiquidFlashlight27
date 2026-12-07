#!/usr/bin/env python3
"""Compile production C++ policy; source contracts cover ObjC lifecycle wiring only."""
from pathlib import Path
import os
import platform
import re
import shlex
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
INTEGRATION = ROOT / 'integration'

CPP = r'''
#include "LF27StatePolicy.hpp"
#include <cassert>
#include <limits>
using namespace LF27Policy;
int main() {
    const double nan = std::numeric_limits<double>::quiet_NaN();
    const double inf = std::numeric_limits<double>::infinity();
    assert(valid({.02, 0}) && valid({1, 1}));
    for (double bad : {0., -.1, .019, 1.001, nan, inf, -inf})
        assert(!valid({bad, .5}));
    for (double bad : {-.001, 1.001, nan, inf, -inf})
        assert(!valid({.5, bad}));
    assert(persistenceDelay == .75);
    assert(std::fabs(persistenceTolerance - .0375) < 1e-15);
    LastOnState s;
    assert(!s.hasValue && !s.dirty && !s.due(100));
    assert(!s.restore({0, .5}) && !s.hasValue);
    assert(s.restore({.4, .3}) && s.hasValue && !s.dirty);
    assert(!s.observe({.7, .6}, false, 10));
    assert(!s.observe({.7, .6}, true, nan));
    assert(!s.observe({.7, .6}, true, inf));
    assert(!s.observe({nan, .6}, true, 10));
    assert(!s.observe({0, .6}, true, 10)); // OFF cannot replace last-on.
    assert(s.value.intensity == .4 && s.value.width == .3);
    assert(s.observe({.7, .6}, true, 10));
    assert(s.deadline == 10.75 && !s.due(10.749999) && s.due(10.75));
    assert(!s.due(nan) && !s.due(inf));
    assert(!s.observe({.7, .6}, true, 10.5));
    assert(s.deadline == 10.75); // Unchanged input must not postpone a save.
    assert(s.observe({.8, .6}, true, 10.5));
    assert(s.deadline == 11.25 && !s.due(10.75) && s.due(11.25));
    assert(!s.observe({0, 0}, true, 11));
    assert(s.dirty && s.value.intensity == .8 && s.value.width == .6);
    s.didSave();
    assert(!s.dirty && s.deadline == 0 && !s.due(20));
    assert(!s.restore({inf, 0}) && s.value.intensity == .8);
    Recovery recovery;
    assert(!recovery.consume(false, true) && recovery.remaining == 1);
    assert(!recovery.consume(true, false) && recovery.remaining == 1);
    assert(recovery.consume(true, true) && recovery.remaining == 0);
    for (int i = 0; i < 10; ++i) assert(!recovery.consume(true, true));
    recovery.newOnCycle();
    assert(recovery.consume(true, true) && !recovery.consume(true, true));
    for (int mask = 0; mask < 4; ++mask) {
        bool main = mask & 1, external = mask & 2;
        assert(mainDisplay(main, external) == (main && !external));
    }
    for (int mask = 0; mask < 32; ++mask) {
        bool a = mask & 1, r = mask & 2, w = mask & 4;
        bool b = mask & 8, suppressed = mask & 16;
        assert(canPresent(a, r, w, b, suppressed) ==
               (a && r && w && b && !suppressed));
    }
    assert(cameraBundle("com.apple.camera"));
    assert(!cameraBundle(nullptr) && !cameraBundle("com.apple.Camera"));
    assert(!cameraBundle("com.apple.camera.other"));
}
'''


def body(source, signature):
    """Get one definition without being fooled by interface declarations."""
    match = re.search(re.escape(signature) + r'\s*\{', source)
    assert match, 'Missing definition: ' + signature
    start = match.end() - 1
    depth = 0
    for end in range(start, len(source)):
        depth += (source[end] == '{') - (source[end] == '}')
        if depth == 0:
            return source[start + 1:end]
    raise AssertionError('Unclosed definition: ' + signature)


def stop_contract(source):
    stop = re.sub(r'\s+', '', body(source, '- (void)stop'))
    required = ('if(self.terminating)return;',
                'if(self.started)[selfcaptureTorchState];',
                '[selfflushTorchState];', '[selfdropElement:',
                'self.terminating=YES;', 'self.started=NO;')
    positions = [stop.index(token) for token in required]
    assert positions == sorted(positions), 'stop must capture/flush before teardown'
    assert 'dispatch_' not in stop and 'scheduleTorchStateSave' not in stop


def source_contracts():
    raw = (INTEGRATION / 'LF27Integration.mm').read_text()
    source = re.sub(r'//[^\n]*|/\*.*?\*/', '', raw, flags=re.S)
    stop_contract(source)
    # Regression sensitivity: the old exit implementation must fail this contract.
    old = source.replace('if(self.started)[self captureTorchState];', '', 1)
    stop_start = old.index('- (void)stop {')
    old = old[:stop_start] + old[stop_start:].replace('[self flushTorchState];', '', 1)
    try:
        stop_contract(old)
    except (AssertionError, ValueError):
        pass
    else:
        raise AssertionError('Old stop bug was not detected')
    capture = body(source, '- (void)captureTorchState')
    assert 'self.started&&!self.terminating' in capture
    flush = body(source, '- (void)flushTorchState')
    assert flush.index('[self.persistenceTimer invalidate]') < flush.index('LF27WriteSavedState')
    assert 'if(!_lastOn.dirty)return;' in flush and '_lastOn.didSave()' in flush
    assert 'CFPreferencesSynchronize(gStateDomain' in source
    assert 'timer.tolerance=LF27Policy::persistenceTolerance;' in source
    main_scene = body(source, 'static id LF27MainWindowScene(void)')
    assert 'LF27Policy::mainDisplay(' in main_scene
    assert 'isMainDisplayWindowScene' in main_scene and 'isExternalDisplayWindowScene' in main_scene
    # There is NO pure-C++ portrait-only admission function today. Preserve the
    # actual non-fixed, host-geometry policy, rather than inventing a new gate.
    assert re.search(r'LF27FixedOrientation\(id,SEL\)\s*\{return false;\}', source)
    assert 'add("isFixedInOrientation",(IMP)LF27FixedOrientation,"B@:")' in source
    layout = body(source, '- (void)layoutInContainer:(UIView *)container')
    assert 'container.window.screen==UIScreen.mainScreen' in layout
    assert 'panel.hidden=!expanded||!self.panel.isReady||suppressed;' in layout
    collapse = body(source, 'static void LF27SetLayoutMode(id self,SEL cmd,long long mode,long long reason)')
    assert collapse.index('if(mode!=3){[s.manager captureTorchState];[s.manager flushTorchState];}') < collapse.index('method_getImplementation')
    assert 'mode!=3 && !s.manager.wasOn' in collapse
    close = body(source, '- (void)requestExpanded:(BOOL)expanded')
    assert 'else if(!self.manager.wasOn)' in close
    assert 'panelRequestedPower:' not in close and 'turnFlashlightOff' not in close
    panel = (ROOT / 'frontend/LF27PanelController.mm').read_text()
    dismiss = body(panel, '- (void)scheduleDismissIfOff')
    assert 'if(!self.isReady||!_expanded||_active||_touching||_model.intensity>=_settings.minimumIntensity)return;' in dismiss
    assert 'strong.isReady && strong->_expanded && !strong->_active && !strong->_touching' in dismiss
    assert 'strong->_model.intensity<strong->_settings.minimumIntensity' in dismiss


def main():
    source_contracts()
    cxx = shlex.split(os.environ.get('CXX', ''))
    if not cxx:
        candidates = ('clang++', 'g++') if sys.platform == 'darwin' else ('g++', 'clang++')
        cxx = next(([shutil.which(c)] for c in candidates if shutil.which(c)), [])
    if not cxx or not shutil.which(cxx[0]):
        raise RuntimeError('Set CXX or install clang++/g++')
    with tempfile.TemporaryDirectory(prefix='lf27-policy-', dir='/tmp' if sys.platform.startswith('linux') else None) as temp:
        cpp, executable = Path(temp) / 'policy.cpp', Path(temp) / 'policy-test'
        cpp.write_text('#include <initializer_list>\n' + CPP)
        command = cxx + ['-std=c++17', '-Wall', '-Wextra', '-Werror', '-UNDEBUG',
                         '-I', str(INTEGRATION), str(cpp), '-o', str(executable)]
        print('+', shlex.join(command), flush=True)
        subprocess.run(command, check=True, timeout=180)
        loader = Path('/lib') / f'ld-musl-{platform.machine()}.so.1'
        command = [str(loader), str(executable)] if sys.platform.startswith('linux') and loader.is_file() else [str(executable)]
        print('+', shlex.join(command), flush=True)
        subprocess.run(command, check=True, timeout=20)
    print('PASS: production C++ validity/nonfinite, .75 debounce/.0375 tolerance, bounded recovery, main-display/admission/camera; stop old-bug negative control; source host-orientation/collapse/dismiss contracts (not a portrait-only gate)')


if __name__ == '__main__':
    main()
