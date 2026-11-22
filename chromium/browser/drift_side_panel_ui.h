// Chrome's SidePanelUI for Drift's Browsers (drift_side_panel_ui.mm).

#ifndef DRIFT_BROWSER_DRIFT_SIDE_PANEL_UI_H_
#define DRIFT_BROWSER_DRIFT_SIDE_PANEL_UI_H_

#include <memory>

class Browser;
class SidePanelUI;

namespace drift {

// The Browser's SidePanelUI while the result lives (it must go before the Browser does).
std::unique_ptr<SidePanelUI> MakeSidePanelUI(Browser* browser);

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_SIDE_PANEL_UI_H_
