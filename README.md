<p align="center">
  <img src="brand/drift-icon.svg" alt="Drift logo" width="128" height="128">
</p>

<h1 align="center">Drift</h1>

<p align="center">
  A lightweight macOS browser with a sidebar instead of a tab strip.<br>
  Native Swift and AppKit, on Chromium (CEF), with Chrome extensions.
</p>

This is the native Drift: the same feature set as the Electron Drift
([drift-desktop](https://github.com/prasadshirvandkar/drift-desktop)), rebuilt on
[Drift](https://github.com/VictorKildahl/cra), a native Arc-style browser by Victor Kildahl
(MIT). Features Drift has and Drift doesn't (Little Windows, Peek, Capture, live folders,
the update banner, the now-playing player, Tidy Downloads, alternate app icons, the
Performance pane) are left out.

## Build from source

    scripts/build.sh          # fetches CEF on first run, builds build/Drift.app
    scripts/run.sh            # build if needed, then open
    scripts/dev.sh            # dev loop: debug DriftDev.app, rebuilds + relaunches on save
    scripts/test.sh           # the test suites

Needs Xcode 16+ and CMake (`brew install cmake`). [docs/development.md](docs/development.md)
covers the code layout, scripting hooks and test instances.

Drift keeps its data in `~/Library/Application Support/Drift Native`, apart from the
Electron Drift's while both are installed.

## Licence

MIT, see [LICENSE](LICENSE), which keeps Drift's copyright notice. Arc is a trademark of
The Browser Company. Drift is an independent project and is not affiliated with it.
