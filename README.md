# MediaBar

Native macOS menu bar media controller. Displays the current track and playback buttons directly in the menu bar.

## Development preview

This is an experimental first implementation, not a tested release. Requires macOS 13+ (actual compatibility depends on media-control), Xcode command line tools and [media-control](https://github.com/ungive/media-control) installed separately.

```sh
brew install media-control
git clone https://github.com/boikomary/MediaBar.git
cd MediaBar
bash scripts/build-app.sh
open dist/MediaBar.app
```

The current version polls system media metadata every two seconds, truncates long titles, and disables unsupported playback controls. Clicking the title opens a basic menu, not Apple's original Now Playing panel.

## Roadmap

- Verify build and playback controls on macOS 26 with Brave.
- Add native-style media popover, settings, scrolling titles and launch at login.
- Package and test releases.

MediaBar source code is MIT licensed. The separately installed media-control dependency has its own license.
