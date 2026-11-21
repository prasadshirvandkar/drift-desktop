// A page's right-click menu on the engine (drift_menu.mm).

#ifndef DRIFT_BROWSER_DRIFT_MENU_H_
#define DRIFT_BROWSER_DRIFT_MENU_H_

namespace content {
class RenderFrameHost;
struct ContextMenuParams;
}  // namespace content

namespace drift {

// Drift's changes to Chrome's page menu, from start-up on.
void SetUpPageMenus();

// +runNextPageMenuCommand:'s test hook: runs the command set for the next menu instead of showing
// it. False when none is set.
bool RunPageMenuInstead(content::RenderFrameHost& frame, const content::ContextMenuParams& params);

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_MENU_H_
