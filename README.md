# Silo Node for macOS

A menu bar app that runs a [Silo](https://siloserver.org) transcode node on a Mac with Apple
silicon (macOS 15 or later), so a Silo server running elsewhere (for example in Docker on a Linux
machine) can convert video with the Mac's VideoToolbox hardware.

The app is a thin shell. The node itself is the `silo` binary from the Silo server the Mac pairs
with, installed and updated by that binary's own installer (`silo node install`), so it always
matches the server's build. Before running a downloaded node binary, the app checks both the
SHA-256 from Admin's pairing text and Silo's Apple Developer ID code signature
(`org.siloserver.node.agent`, Team ID `298TA5KFL8`, hardened runtime). Afterwards the app shows what the node is doing, and
restarts or removes it. Quitting the app leaves the node running.

The app is built to cost next to nothing while nobody looks at it: the panel and the setup window
exist only while they are open, the node's local health route is read once a minute when idle
(every 10 seconds while it converts video, every 2 seconds while the panel is open), CPU and
memory are measured with libproc calls only while the panel is open, and `launchctl` runs only
when the node does not answer.

## Requirements

- A Mac with Apple silicon running **macOS 15 (Sequoia)** or later (matches the bundled Silo FFmpeg
  macOS build).
- An official Silo Server release image with **Admin › Nodes › Add a Mac** and a Developer ID signed
  darwin node binary. Servers built from source or forks sign the darwin node ad hoc; pair those
  from Terminal using the command shown in **Add a Mac** (which verifies the binary by SHA-256).

## Build

The app is written in [Blood](https://github.com/anomalyco/blood) and calls AppKit, Foundation, and
Security directly, with no Swift or Objective-C source. Blood is pre-alpha and changes between
releases. `package.blood` pins the compiler version, and `scripts/install-blood.sh` installs it and
checks its SHA-256.

Downloads, certificate checks, SHA-256, and code signature checks are macOS's own (`NSURLSession`,
CommonCrypto, Security). Blood's TLS and cryptography are unaudited, so the app does not use them.

Needs Xcode 16 or later.

```sh
scripts/install-blood.sh ~/blood && export PATH="$HOME/blood:$PATH"
scripts/test.sh     # checks and unit tests
scripts/build.sh    # build/Silo Node.app, signed ad hoc
```

After `scripts/build.sh`, `scripts/previews.sh` draws every state of the panel, the setup window,
and the menu bar item (light and dark) to PNG files without Screen Recording permission:

```sh
scripts/previews.sh /tmp/previews
```

`scripts/make-app-icon.swift` makes the app icon from the Silo project icon in `silo-branding`.

## Releases

Releases are built for Apple silicon (`arm64`), signed with Silo's Developer ID Application
certificate, packaged into a signed and notarized DMG (`Silo-Node-<version>-arm64.dmg` + `.sha256`),
and published on GitHub Releases outside the App Store.

- Before publishing a first release, confirm that a published `silo-server` image carrying the
  Developer ID signed `silo-darwin-arm64` binary has shipped.
- Local release build: `scripts/release.sh --version 0.1.0 --keychain-profile <notary-profile>`
- CI release workflow: **Actions › Release** (`.github/workflows/release.yml`), triggered manually
  on `main` using the protected `apple-signing` environment (`TEAM_ID`,
  `DEVELOPER_ID_CERTIFICATE_P12_BASE64`, `DEVELOPER_ID_CERTIFICATE_PASSWORD`,
  `APP_STORE_CONNECT_API_KEY_KEY_ID`, `APP_STORE_CONNECT_API_KEY_ISSUER_ID`, and
  `APP_STORE_CONNECT_API_KEY_KEY`).

## License & Trademarks

Silo Node is licensed under the **GNU Affero General Public License v3.0 or later**
(`AGPL-3.0-or-later`), with an additional permission under AGPL section 7 for linking with Apple
platform SDKs; see [LICENSE](LICENSE) and [PLATFORM-EXCEPTION.md](PLATFORM-EXCEPTION.md).

The Silo name, mark, and icons are trademarks of **Silo Media L.L.C.** and are not covered by the
AGPL; see [TRADEMARK.md](TRADEMARK.md) and [Sources/SiloNode/Assets.xcassets/NOTICE](Sources/SiloNode/Assets.xcassets/NOTICE).
