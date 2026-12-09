# Silo Node for macOS

A menu bar app that runs a [Silo](https://siloserver.org) transcode node on a Mac with Apple
silicon, so a Silo server running elsewhere (for example in Docker on a Linux machine) can convert
video with the Mac's VideoToolbox hardware.

The app is a thin shell. The node itself is the `silo` binary from the Silo server the Mac pairs
with, installed and updated by that binary's own installer (`silo node install`), so it always
matches the server's build. The app pairs with the server from Admin's pairing text, shows what
the node is doing, and restarts or removes it. Quitting the app leaves the node running.

The app is built to cost next to nothing while nobody looks at it: the panel and the setup window
exist only while they are open, the node's local health route is read once a minute when idle
(every 10 seconds while it converts video, every 2 seconds while the panel is open), CPU and
memory are measured with libproc calls only while the panel is open, and `launchctl` runs only
when the node does not answer.

Status: pre-release. Pairing works against a server with the pairing routes.

**Release blocker:** before the first release, the app must check that the node binary it
downloads is signed with Silo's Developer ID (Team ID requirement via `SecStaticCodeCheckValidity`)
before running it. Until the server's release build signs the darwin node binary, the only check is
the SHA-256 from the pasted pairing text, which proves the file matches the text, not that the text
came from a Silo server the user runs.

## Build

Needs Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
scripts/test.sh          # unit tests
scripts/build.sh Release # build/Build/Products/Release/Silo Node.app, signed ad hoc
```

A Debug build draws every state of the panel, the setup window and the menu bar item, light and
dark, to PNG files and quits, without Screen Recording permission. Run it from a Terminal in the
Mac's own session:

```sh
"build/Build/Products/Debug/Silo Node.app/Contents/MacOS/Silo Node" --render-previews /tmp/previews
```

`scripts/make-app-icon.swift` makes the app icon from the Silo project icon in `silo-branding`.
The Silo name, mark and icons are trademarks of Silo Media L.L.C. and not covered by the AGPL; see
`Sources/SiloNode/Assets.xcassets/NOTICE`.

Releases are signed with a Developer ID, notarized, and published outside the App Store.

## License

GNU Affero General Public License v3.0, as Silo Server.
