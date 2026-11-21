// Chrome's own windows on the engine (drift_windows.mm).

#ifndef DRIFT_BROWSER_DRIFT_WINDOWS_H_
#define DRIFT_BROWSER_DRIFT_WINDOWS_H_

namespace drift {

// From start-up on: Chrome's normal windows hand their tabs to Drift and close; DevTools windows
// start where Drift says.
void WatchChromeWindows();

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_WINDOWS_H_
