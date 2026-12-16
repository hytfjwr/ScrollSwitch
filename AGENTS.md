# AGENTS.md

Guidance for humans and coding agents working on ScrollSwitch.

## What this is

A macOS menu bar app that lets the trackpad and the mouse use different scroll directions. It installs one active `CGEventTap` for scroll-wheel events only and flips the sign of the delta fields when the device's preferred direction differs from the system setting.

## Hard rules

- Public Apple APIs only. No private frameworks, no symbols or event fields missing from the SDK headers, no `dlopen`/`dlsym`, no `NSClassFromString`/`NSSelectorFromString`, no `@_silgen_name`.
- No third-party dependencies. `Package.swift` must not declare package dependencies.
- No network access, telemetry, or collection of user input. Subscribe to scroll-wheel events only.
- Fail open: when an event cannot be classified or processing fails, return it unchanged.
- Never change the system-wide natural scrolling preference.
- No per-event logging and no blocking work on the event path. The tap runs on the main run loop, so never block the main thread.
- Keep the entitlements empty and the hardened runtime on.

## Layout

- `Sources/ScrollSwitchCore`: classification, policy, event rewriting, tap lifecycle, state machine, settings. Everything that can be tested lives here.
- `Sources/ScrollSwitch`: SwiftUI menu bar UI, login item, wake handling.
- `Tests/ScrollSwitchCoreTests`: Swift Testing tests.
- `Resources/Info.plist`: bundle metadata used by the build script.
- `scripts/`: `.app` assembly and audits.

## Commands

```sh
swift build                       # debug build
swift test                        # unit tests
scripts/build-app.sh release      # assemble and sign build/release/ScrollSwitch.app
scripts/audit.sh build/release/ScrollSwitch.app   # public-API, dependency and entitlement checks
```

Run `swift test` and `scripts/audit.sh` before every commit that touches `Sources/`.

## Conventions

- Swift 6 language mode with strict concurrency. Code must also build with Swift 6.1 (Xcode 16.4), so avoid Swift 6.2+ features such as isolated deinit and default actor isolation.
- Event-path state lives on the `MainActor`; the tap callback enters it with `MainActor.assumeIsolated`.
- Keep classification in `ScrollClassifier.classify` and direction decisions in `ScrollPolicy.shouldInvert`, both pure and unit-tested.
- Comments explain why, in English, and cite only Apple headers, Apple documentation, or our own measurements.
- Behaviour that only real hardware can confirm (device classification, permission prompts, sleep/wake) must be listed as manually verified or unverified, never claimed from mocks alone.
