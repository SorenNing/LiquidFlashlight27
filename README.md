# LiquidFlashlight27 / 液态手电筒

Independent compatibility-port project targeting iOS 17 / Dynamic Island devices.
Package ID: `com.ning.liquidflashlight27`. Author/Maintainer: **Ning&bazik1337**.

## Provenance

- Original Core Animation packages are extracted from the user-provided
  `iPhone16,2_27.3_24C5058a_Restore.ipsw`, not substituted from Flashlight18.
- Firmware identity, original paths, byte counts and SHA256 are recorded in
  `firmware-manifest.json`. Three packages, 26 files; all CAML asset references
  must resolve. Unmodified source assets are kept under `firmware-original/`.
- Reference sample: Flashlight18 1.0.6, SHA256
  `b72ff023c068ba45440ff048f2075b9145b93255b8a71aa27cede7e9cd3c7d9a`.
  The reference is a compiled package, **not publicly supplied source code**.
  Backend partition arithmetic is reconstructed from its instructions; native
  panel behavior is reconstructed separately against 27.3 SpringBoard.
- No original Flashlight18 executable or dylib is redistributed in this project.
- Native code addresses and uncertain ABI details are evidence, not runtime
  addresses or a guarantee of iOS 17 compatibility.

## Build and verification

The workflow is **manual-dispatch only** on `macos-latest`. `tools/build.py`
compiles both architectures with Xcode, verifies Apple strict code signatures,
checks genuine `arm64e` subtype `0x80000002`, and creates standard Debian archives.
arm64 rootless installs under `var/jb/`; arm64e uses the RootHide package layout.
`tools/verify.py` independently reads the final archive, all payload MD5s, every
CodeDirectory code page, architecture, injection filters and original asset hashes.

Local Linux portable tests and syntax checks are not an iOS runtime test.
Neither compilation nor strict signing establishes live System Aperture behavior,
actual beam angle, color-temperature fidelity, device lifetime or stability.

## Runtime boundaries

- SpringBoard-only UI injection. Media backend limited to `mediaserverd` and
  `cameracaptured`.
- No standalone overlay window, fake hardware-support BOOL, or replacement PNG
  panel. The original Core Animation package supplies the visual artwork.
- Missing private APIs/resources must leave the system torch intact rather than
  install partially verified hooks.
- No auto-respring, daemon kill or userspace reboot in package scripts.
- Conflicts with Flashlight18 to avoid simultaneous control of the same ISP hook.

This repository is development source until its build receipt and real-device
acceptance results are supplied. Do not describe static evidence as a successful
hardware test.
