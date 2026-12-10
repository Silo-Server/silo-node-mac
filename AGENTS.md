# Silo Node for macOS

Menu bar app (SwiftUI, macOS 15+, Apple silicon) that runs a Silo transcode node on a Mac. See README.md.

- The node logic lives in silo-server (`internal/nodeinstall`, `internal/transcodenode`). The app
  drives the `silo` binary and reads the node's local files and health answer; it never
  reimplements install, swap, drain, or key handling. Paths the app reads mirror
  `internal/nodeinstall/node_command.go`; change them together.
- Generate the project with XcodeGen from `project.yml`; never commit `SiloNode.xcodeproj`.
- Build and test with `scripts/build.sh` and `scripts/test.sh` on a Mac.
- Public text follows silo-server's rules: no private hosts, addresses, or personal data.
