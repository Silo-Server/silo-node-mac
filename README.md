# Silo Node for macOS

A menu bar app that runs a [Silo](https://siloserver.org) transcode node on a Mac with Apple
silicon, so a Silo server running elsewhere (for example in Docker on a Linux machine) can convert
video with the Mac's VideoToolbox hardware.

The app is a thin shell. The node itself is the `silo` binary from the Silo server the Mac pairs
with, installed and updated by that binary's own installer (`silo node install`), so it always
matches the server's build. The app finds the server, pairs with it, shows the node's state, and
restarts or removes it.

Status: early scaffold. Pairing waits on the server's pairing routes.

## Build

Needs Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
scripts/test.sh          # unit tests
scripts/build.sh Release # build/Build/Products/Release/Silo Node.app, signed ad hoc
```

Releases are signed with a Developer ID, notarized, and published outside the App Store.

## License

GNU Affero General Public License v3.0, as Silo Server.
