// Each Drift window's tabs in a Chrome Browser (drift_window_tabs.mm).

#ifndef DRIFT_BROWSER_DRIFT_WINDOW_TABS_H_
#define DRIFT_BROWSER_DRIFT_WINDOW_TABS_H_

#ifdef __OBJC__
@class DriftBrowser;
@class NSWindow;

namespace drift {

// The page's view is in `window` now: its WebContents goes into that window's tab strip (moving
// from another window's), unless it's an agent page.
void PlacePageInWindow(DriftBrowser* page, NSWindow* window);

// The page is the one showing in its window: the strip's active tab, for chrome.tabs.
void ActivatePage(DriftBrowser* page);

// Before the page closes: its WebContents comes back from the strip to its DriftBrowser.
void TakePageBack(DriftBrowser* page);

}  // namespace drift
#endif

namespace drift {

// At shutdown, before the profiles go.
void DropAllWindowBrowsers();

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_WINDOW_TABS_H_
