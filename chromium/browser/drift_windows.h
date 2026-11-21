// Chrome's own windows on the engine (drift_windows.mm).

#ifndef DRIFT_BROWSER_DRIFT_WINDOWS_H_
#define DRIFT_BROWSER_DRIFT_WINDOWS_H_

#ifdef __OBJC__
@class DriftBrowser;
@class NSString;
#endif

namespace drift {

// From start-up on: Chrome's normal windows hand their tabs to Drift and close; DevTools windows
// start where Drift says.
void WatchChromeWindows();

#ifdef __OBJC__
// Drift's extension tab handler: the host for a page Chrome made as a tab, or nil.
DriftBrowser* OfferExtensionTab(NSString* url, NSString* profile, BOOL background);
// Drift's stray page handler gets the address (on the main queue).
void OfferStrayPage(NSString* url, NSString* profile);
#endif

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_WINDOWS_H_
