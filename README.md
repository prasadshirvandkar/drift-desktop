<p align="center">
  <img src="brand/drift-icon.svg" alt="Drift logo" width="128" height="128">
</p>

<h1 align="center">Drift</h1>

<p align="center">
  A lightweight macOS browser with a sidebar instead of a tab strip.<br>
  Native Swift and AppKit, on Chromium's own engine, with Chrome extensions.
</p>

**Drift** is a native Arc-style browser for macOS: sidebar, Spaces, pinned tabs,
folders, Command Bar and Chrome extensions, without an account or cloud sync.
This tree is the native (Swift) app; the Electron Drift lives on the same
repository’s other branches.

Some Arc-era extras (Little Windows, Peek, Capture, Easels, Boosts, live
folders, Library ▸ Media, Gmail and Calendar previews, the menu bar mode, the
update banner, the now-playing player, Tidy Downloads, 5-Second Previews,
alternate app icons, the Performance pane) are intentionally out of scope here.

## Build from source

    scripts/build.sh          # builds build/Drift.app (the engine: scripts/build-chromium.sh, or fetched)
    scripts/run.sh            # build if needed, then open
    scripts/dev.sh            # dev loop: debug DriftDev.app, rebuilds + relaunches on save
    scripts/test.sh           # the test suites

Needs Xcode 16+ and CMake (`brew install cmake`). [docs/development.md](docs/development.md)
covers the code layout, scripting hooks and test instances.

Drift keeps its data in `~/Library/Application Support/Drift Native`, apart from the
Electron Drift's while both are installed.

## Licence

MIT, see [LICENSE](LICENSE). Arc is a trademark of The Browser Company. Drift is an
independent project and is not affiliated with it.
