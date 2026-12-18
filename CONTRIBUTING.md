# Contributing to Shotty

Thanks for wanting to help!

## Bugs and ideas

Open an [issue](https://github.com/sanyyxx/Shotty/issues/new/choose). For bugs, please include your macOS version, your Mac (Apple Silicon or Intel), steps to reproduce, and the log from `~/Library/Logs/Shotty.log` if something failed.

## Code

1. Fork the repo and create a branch: `git checkout -b fix/history-drag`.
2. Build with `./build.sh` and check your change in the real app.
3. Keep the style of the surrounding code: plain AppKit, no third-party dependencies.
4. Open a pull request describing what changed and why. Screenshots or a short GIF help a lot for UI changes.

## Releases

1. Bump the version in `VERSION` and add a section to `CHANGELOG.md`.
2. Run `scripts/make-dmg.sh`.
3. Tag `vX.Y.Z` and attach `build/Shotty-X.Y.Z.dmg` and `.zip` to the GitHub release.
