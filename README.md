# MediaBar

**Your music, right in the macOS menu bar.**

MediaBar is a lightweight native macOS app that shows what is playing and gives you instant access to playback and volume controls — without switching apps or opening a separate player.

![Platform: macOS](https://img.shields.io/badge/platform-macOS-lightgrey)
![Swift](https://img.shields.io/badge/Swift-AppKit-F05138)
![License: MIT](https://img.shields.io/badge/license-MIT-blue)
![Status: development preview](https://img.shields.io/badge/status-development%20preview-orange)

![MediaBar in the macOS menu bar](docs/menu-bar-real.webp)

*Actual screenshot of MediaBar in the macOS menu bar.*

## Features

### Controls at your fingertips

- **Currently playing:** see the artist and track title directly in the menu bar.
- **Hover to scroll:** long titles scroll smoothly when you hover, without changing the font or the size of the menu bar item.
- **Playback controls:** play, pause, skip to the previous or next track whenever the source supports those actions.
- **Instant feedback:** the play/pause icon updates immediately, then reconciles with the actual playback state.
- **Mute:** click the speaker icon next to the track title to mute or restore the current system output.
- **Exit menu:** right-click the menu bar item to quit MediaBar.
- **Compact layout:** subtle separators distinguish MediaBar from other menu bar items. When no track is available, only a small status item remains.

### Now Playing

Click the track title to open a native popover.

<img src="docs/now-playing-real.webp" alt="Screenshot of the Now Playing popover with artwork, multiline title, volume slider and playback controls" width="387">

*Actual screenshot of the Now Playing popover.*

| Control | What it does |
| --- | --- |
| Artwork and track information | Displays cover art, the full multiline track title and artist. Click to open the playback source. |
| Vertical volume slider | Adjusts the current system output volume. |
| Speaker icon under the volume slider | Mutes or restores sound; synchronized with the menu bar button. |
| Previous / Play / Pause / Next | Controls the current media session. Unsupported actions are disabled. |
| Timeline | Click or drag to seek to a new position in supported media. |
| Elapsed and remaining time | Updates locally during playback, accounts for playback speed, and periodically synchronizes with system metadata. |

Click outside the popover or click the menu bar title again to dismiss it.

### Jump back to your music

Click the cover art or track information to activate the source application. In supported Chromium-based browsers, MediaBar attempts to select the matching tab by title. If no unique match can be found, it opens the browser itself.

The tab-matching implementation targets Brave, Chrome, Edge, Vivaldi and Chromium. Brave is the primary development test source; the other browsers still need compatibility testing.

## Installation

### Download the app (no Terminal required)

Download version 1.0.1 from the [Releases/1.0.1 folder](Releases/1.0.1) after the build completes:

| Mac | Download |
| --- | --- |
| Apple Silicon (M1 and later) | [MediaBar-arm64.dmg](https://github.com/boikomary/MediaBar/raw/refs/heads/main/Releases/1.0.1/MediaBar-arm64.dmg) |
| Intel | [MediaBar-x86_64.dmg](https://github.com/boikomary/MediaBar/raw/refs/heads/main/Releases/1.0.1/MediaBar-x86_64.dmg) |

The download links become available after the successful 1.0.1 build. The previous [1.0.0 installers](Releases/1.0.0) remain available. Intel runtime compatibility has not yet been verified.

1. Open the downloaded DMG.
2. Drag MediaBar into Applications.
3. Open MediaBar from Applications. The app appears in the menu bar.

The packaged app includes media-control; no Homebrew or Xcode installation is required. Preview builds are ad-hoc signed, not Apple-notarized. macOS may block the first launch; review the warning and, if you trust the download, approve it in System Settings → Privacy & Security. Only download from this repository.

### Install via Terminal (build from source)

#### Developer requirements

- macOS (the Swift package targets macOS 13 or later; end-to-end compatibility across versions is not yet verified).
- Xcode or Xcode Command Line Tools.
- [Homebrew](https://brew.sh/).
- [media-control](https://github.com/ungive/media-control), installed separately.

#### Build and run

Install the dependency:

```bash
brew install media-control
```

Clone the project and build the application:

```bash
git clone https://github.com/boikomary/MediaBar.git
cd MediaBar
bash scripts/build-app.sh
open dist/MediaBar.app
```

The build script creates an ad-hoc signed application bundle in `dist/MediaBar.app`. MediaBar runs in the menu bar without a Dock icon.

### Quit

Right-click (or Control-click) MediaBar in the menu bar and select **Exit**. This closes MediaBar without stopping playback.

## Permissions and limitations

- **Browser automation:** opening the matching browser tab uses AppleScript. macOS may request permission to control the browser. If access is denied or matching fails, MediaBar falls back to activating the application.
- **System volume:** mute and volume controls affect the default system audio output, not just the current music or browser tab. Some external audio devices do not expose adjustable volume or mute controls.
- **Media session support:** the available playback and seek actions depend on what the source reports. Live streams or individual videos may not support skipping or seeking.
- **Now Playing:** the popover is MediaBar's own AppKit interface, not Apple's original system panel.
- **Compatibility:** media-control depends on macOS media infrastructure that can change between OS releases. The project is under active development; not all features and devices have been independently tested.

## Troubleshooting

| Issue | What to check |
| --- | --- |
| No track appears | Start playback and run `media-control get` in Terminal to check whether the source publishes metadata. |
| MediaBar shows a warning | Verify that media-control is installed at `/opt/homebrew/bin/media-control` or `/usr/local/bin/media-control`. |
| Previous or next is disabled | The current media source may not expose those commands. |
| Volume controls are unavailable | Check whether the selected audio output supports software volume or mute. |
| Clicking artwork only opens the browser | Check Automation permissions in System Settings → Privacy & Security, and whether the media title uniquely matches a tab. |

## How it works

MediaBar is written in Swift using AppKit. It reads playback metadata and sends media commands through media-control, uses a local playback clock for smooth timeline updates, and uses CoreAudio for system volume. It does not require a browser extension for the implemented functionality.

## Roadmap

- Configurable menu bar title width and controls.
- Launch at login.
- Broader compatibility testing.
- Verify packaged installers on Apple Silicon and Intel.
- Easier installation through Homebrew.

## Contributing

Issues, feedback and pull requests are welcome. When reporting a problem, include your macOS version, media source and steps to reproduce it. Please remove private information from logs and screenshots.

## License

MediaBar is available under the [MIT License](LICENSE).

The separately installed or bundled [media-control](https://github.com/ungive/media-control) dependency is distributed under its own license.
