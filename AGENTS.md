# Silo Node for macOS

Menu bar app (Blood and AppKit, macOS 15+, Apple silicon) that runs a Silo transcode node on a Mac.
See README.md.

- The node logic lives in silo-server (`internal/nodeinstall`, `internal/transcodenode`). The app
  drives the `silo` binary and reads the node's local files and health answer; it never
  reimplements install, swap, drain, or key handling. Paths the app reads mirror
  `internal/nodeinstall/node_command.go`; change them together.
- `src/main.blood` owns all state and runs the AppKit event loop. Controls only queue an `Act`.
  Background tasks (`src/work.blood`) send `News` and can't reach AppKit: thread-safe calls are in
  `Sys`, AppKit calls in `Kit`. Keep it that way; the compiler enforces it.
- Use macOS for TLS, hashing, and signature checks, never Blood's `pkg/tls` or `std.crypto`.
- List every new selector, class, and C symbol in `package.blood` under `ffi`.
- Blood is pre-alpha. Change its version in `package.blood` and `scripts/install-blood.sh` together,
  then rerun the tests and compare `scripts/previews.sh` output before and after.
- `blood check` without a path also checks the `objc` package's unused helpers and fails. Use
  `scripts/test.sh`.
- Build and test with `scripts/build.sh` and `scripts/test.sh` on a Mac.
- Public text follows silo-server's rules: no private hosts, addresses, or personal data.
