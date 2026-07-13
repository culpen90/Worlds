# Worlds for macOS

This directory contains the native macOS port of Worlds. It does not embed or
ship Unity. The application is built in Swift and uses SwiftUI/AppKit for the
Mac interface, a deterministic pure-Swift simulation core, and Metal/Core
Graphics for map rendering.

## Requirements

- macOS 14 or newer
- Xcode 16 or newer (Xcode 26 is used for release verification)

## Development

```sh
cd NativeMac
swift test
swift run Worlds
```

## Build the app

```sh
cd NativeMac
./scripts/build-macos.sh
open dist/Worlds.app
```

The legacy Unity project remains at the repository root as a behavioral and
asset reference while parity work is completed. Unity is not required to
build or run the native app.
