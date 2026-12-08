# Silo Node for macOS

A menu bar app that runs a [Silo](https://siloserver.org) transcode node on a Mac with Apple
silicon, so a Silo server running elsewhere (for example in Docker on a Linux machine) can convert
video with the Mac's VideoToolbox hardware.

The app is a thin shell. The node itself is the `silo` binary from the Silo server the Mac pairs
with, installed and updated by that binary's own installer (`silo node install`), so it always
matches the server's build. The app finds the server, pairs with it, shows the node's state, and
restarts or removes it.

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

Releases are signed with a Developer ID, notarized, and published outside the App Store.

## License

GNU Affero General Public License v3.0, as Silo Server.
