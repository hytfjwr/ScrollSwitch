<p align="center">
  <img src="Resources/Icon/AppIcon.png" width="128" alt="ScrollSwitch icon">
</p>

<h1 align="center">ScrollSwitch</h1>

<p align="center">Separate scroll directions for trackpad and mouse on macOS.</p>

## Install

```sh
brew install --cask hytfjwr/tap/scrollswitch
```

The app is not notarized, so the cask removes its quarantine attribute. Quit ScrollSwitch before upgrading.

On first launch, allow ScrollSwitch in System Settings › Privacy & Security › Accessibility. On macOS 27.3 and later, add it with + under System & App Protection Override and choose Override System Protections; Choose Apps is not enough.

Requires macOS 14 or later on Apple silicon.

## Limitations

ScrollSwitch tells devices apart by how they scroll: continuous scrolling counts as a trackpad and line-by-line scrolling as a mouse. A Magic Mouse or a mouse with smooth-scrolling software is therefore treated as a trackpad.

## Build

```sh
swift test
scripts/build-app.sh release   # build/release/ScrollSwitch.app
```

## License

MIT
