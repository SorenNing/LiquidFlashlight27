#!/usr/bin/env python3
"""Host-only archive/signature parser tests. Synthetic data is not Apple signing."""
from pathlib import Path
import importlib.util,struct,hashlib,io,tarfile,gzip
P=Path(__file__).resolve().parents[1]
def module(name):
 s=importlib.util.spec_from_file_location(name,P/'tools'/(name+'.py'));m=importlib.util.module_from_spec(s);s.loader.exec_module(m);return m
v=module('verify');bld=module('build')
entries=[('var/jb/Library/Application Support/Bundle/assets/a.png',b'PNG\0bytes',0o644),('var/jb/Library/MobileSubstrate/DynamicLibraries/x.dylib',b'test',0o755)]
tar=bld.tarpack(entries);assert v.untar(gzip.compress(tar,mtime=0))=={n:d for n,d,_ in entries}
for name in ['/bad','../escape','a/../../bad']:
 try:bld.tarpack([(name,b'bad',0o644)])
 except AssertionError:pass
 else:raise AssertionError('unsafe path accepted')
# CodeDirectory version 0x20400 with one SHA256 page; tests parser offsets/tampering.
page=b'A'*4096;ident=b'synthetic-test\0';hofs=88+len(ident);length=hofs+32
cd=bytearray(length);struct.pack_into('>9I',cd,0,0xfade0c02,length,0x20400,0,hofs,88,0,1,len(page));struct.pack_into('4B',cd,36,32,2,0,12);cd[88:88+len(ident)]=ident;cd[hofs:]=hashlib.sha256(page).digest()
sig=struct.pack('>5I',0xfade0cc0,20+len(cd),1,0,20)+cd
assert v.signature_pages(page+sig,len(page),len(sig))['code_pages_verified']==1
try:v.signature_pages(b'B'+page[1:]+sig,len(page),len(sig))
except AssertionError:pass
else:raise AssertionError('tampered code page accepted')
# Exercise real Mach-O load-command offsets and dependency extraction as well.
name=b'/usr/lib/libSystem.B.dylib\0';dylibsize=(24+len(name)+7)&~7
load=struct.pack('<6I',0xc,dylibsize,24,0,0,0)+name
load+=b'\0'*(dylibsize-len(load))
commands=struct.pack('<6I',0x32,24,2,0x110000,0x110000,0)+load+struct.pack('<4I',0x1d,16,4096,len(sig))
for arch,subtype in [('arm64',0),('arm64e',0x80000002)]:
 header=struct.pack('<8I',0xfeedfacf,0x100000c,subtype,6,3,len(commands),0,0)
 code=header+commands;code+=b'\0'*(4096-len(code))
 cd[hofs:]=hashlib.sha256(code).digest()
 signed=code+struct.pack('>5I',0xfade0cc0,20+len(cd),1,0,20)+cd
 result=v.verify_macho(signed,arch)
 assert result['dependencies']==['/usr/lib/libSystem.B.dylib'] and result['platform']=='iOS'
 assert result['code_pages_verified']==1 and result['cpusubtype']==hex(subtype)
print('LF27_ARCHIVE_AND_CODEDIRECTORY_PARSER_OK synthetic_fixture=true hardware_test=false')
