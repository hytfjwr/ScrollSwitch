# ScrollSwitch

A small macOS menu bar app that lets your trackpad and your mouse scroll in different directions.

macOS has a single "Natural scrolling" setting shared by every pointing device. ScrollSwitch looks at each scroll event, decides whether it came from a trackpad or a mouse, and flips its direction only when that device should scroll differently from the system setting.

- Trackpad: natural scrolling on by default
- Mouse: natural scrolling off by default
- Both can be changed from the menu bar, and changes apply immediately

## Design principles

- Public Apple APIs only. No private frameworks or undocumented symbols.
- No third-party dependencies, no network access, no telemetry.
- Subscribes to scroll events only. Keyboard input is never observed.
- Fail open: events it cannot classify are passed through unchanged, and if the app quits or crashes macOS scrolls normally again.
- Never changes the system-wide scrolling setting.

## Requirements

- macOS 14 or later (developed and tested on macOS 27.3)
- Apple silicon (Intel builds are possible but untested)
- Xcode 16.4 or later to build

## Build

```sh
swift test                        # run the unit tests
scripts/build-app.sh release      # creates build/release/ScrollSwitch.app
scripts/audit.sh build/release/ScrollSwitch.app   # public-API, dependency and entitlement checks
```

The app is ad-hoc signed by default. macOS ties the scrolling permission to the code signature, so with ad-hoc signing you must grant the permission again after every rebuild. To keep it, sign with a stable identity:

```sh
SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" scripts/build-app.sh release
```

## Install

### Homebrew

```sh
brew install --cask hytfjwr/tap/scrollswitch
```

ScrollSwitch is not notarized by Apple. The cask removes the quarantine attribute from the installed app so that it opens without a Gatekeeper prompt; install it only if you trust this repository and its release builds. Releases are signed with the same self-signed certificate every time, so the scrolling permission survives updates.

To update, quit ScrollSwitch first and then run `brew upgrade --cask scrollswitch`. Replacing the app while an old copy is running can leave input unresponsive until that copy quits.

### From source

1. Build it (see above) and quit ScrollSwitch if it is running.
2. Copy the app to Applications:
   ```sh
   cp -R build/release/ScrollSwitch.app /Applications/
   ```
3. Open it. A self-built app is not notarized; if Gatekeeper blocks it, open System Settings › Privacy & Security and choose Open Anyway.
4. Grant the permission when asked (see below).

## Permission

ScrollSwitch needs permission to modify input events. It asks for it on launch.

- Open System Settings › Privacy & Security and allow ScrollSwitch. On macOS 27.3 and later this permission may be listed under **System & App Protection Override** instead of **Accessibility**.
- You do not need to restart the app; it starts working within a few seconds of the permission being granted.
- Input Monitoring is not required.
- If the permission is removed while the app is running, ScrollSwitch stops changing events and shows "Permission required".

## Menu

| Item | What it does |
|------|--------------|
| Enable ScrollSwitch | Turns event processing on or off. When off, the app removes its event tap entirely. |
| Natural Scrolling for Trackpad / Mouse | The direction for each kind of device. |
| Status | Active, Off, or Permission required. "Could not start" means the permission is granted but macOS refused the event tap; "Stopped after repeated interruptions" means macOS kept disabling it. Both offer Restart. |
| Launch at Login | Registers the app as a login item. If macOS asks for approval, use the button that appears. |
| About / Quit | Standard items. |

## Known limitations

The public APIs do not say which physical device produced a scroll event, so ScrollSwitch classifies events by their characteristics:

- Continuous (pixel-based) scrolling is treated as the trackpad, line-based scrolling as the mouse.
- **Magic Mouse** produces continuous scrolling and is therefore treated as a trackpad.
- **Mice with smooth-scrolling drivers** (for example vendor utilities that turn wheel input into continuous scrolling) may also be treated as a trackpad.
- Scroll events whose source is not the HID system (typically events posted by other apps) are left unchanged and follow the system setting. Software that posts events as if they came from the HID system, such as some drivers and input utilities, cannot be told apart from real devices and is classified like any other event.
- Input arriving through remote desktop tools or Universal Control may be classified differently from the physical device that produced it.
- Do not run another scroll-direction utility at the same time, and do not enable scroll reversal in a mouse vendor's utility as well; the direction may be flipped twice.
- After ScrollSwitch flips an event, the event still reports the system's natural-scrolling flag. Apps that read that flag for their own logic may behave as if the system setting applied.

## Uninstall

1. Turn off Launch at Login in the menu, then quit ScrollSwitch.
2. Delete the app:
   ```sh
   brew uninstall --cask scrollswitch     # if installed with Homebrew
   rm -rf /Applications/ScrollSwitch.app  # if installed from source
   ```
3. Optionally remove its settings and the permission entry:
   ```sh
   defaults delete io.github.hytfjwr.ScrollSwitch
   tccutil reset All io.github.hytfjwr.ScrollSwitch
   ```

## Releasing

Once per repository, enable *Settings › Actions › General › Allow GitHub Actions to create and approve pull requests*.

1. Run the **Release** workflow from the Actions tab and choose the version bump (choose `minor` for the first release, 0.1.0). It opens a pull request that updates `Resources/Info.plist` and `CHANGELOG.md`.
2. Merge that pull request. The **Publish** workflow tags the release, builds, audits and signs the app, attaches `ScrollSwitch.zip` to a GitHub release, and opens a pull request on `hytfjwr/homebrew-tap` to update the cask.

Repository secrets used by the Publish workflow:

| Secret | Purpose | If missing |
|--------|---------|------------|
| `SIGNING_CERTIFICATE_P12_BASE64`, `SIGNING_CERTIFICATE_PASSWORD` | Self-signed code signing certificate, so the permission survives updates | The app is ad-hoc signed and users must grant the permission again after each update |
| `HOMEBREW_TAP_TOKEN` | Pushes the cask update to the tap | The tap is not updated |

## License

MIT. See [LICENSE](LICENSE).
