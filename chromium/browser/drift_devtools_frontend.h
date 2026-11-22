// A tab's DevTools docked in Drift's card (drift_devtools_frontend.mm).

#ifndef DRIFT_BROWSER_DRIFT_DEVTOOLS_FRONTEND_H_
#define DRIFT_BROWSER_DRIFT_DEVTOOLS_FRONTEND_H_

#import "drift/engine/DriftCEF.h"

namespace content {
class WebContents;
}

namespace drift {

// Opens Drift's own frontend for `inspected` in a window of the engine's, sized to `host` (Drift's
// dock area), and hands its view to the delegate (browser:didCreateDevToolsView:). False when the
// frontend couldn't be made.
bool OpenDockedDevTools(DriftBrowser* page, content::WebContents* inspected, NSView* host);

// The frontend page and its window while docked DevTools are open for `inspected`, else null.
content::WebContents* DockedDevToolsContents(content::WebContents* inspected);
NSWindow* DockedDevToolsWindow(content::WebContents* inspected);

// Closes them; the delegate hears browserDidCloseDevTools: once they've gone.
void CloseDockedDevTools(content::WebContents* inspected);

// At shutdown, before the profiles go.
void CloseAllDockedDevTools();

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_DEVTOOLS_FRONTEND_H_
