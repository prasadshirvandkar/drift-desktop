// Extensions' live action state and side panel requests (drift_extension_events.mm).

#ifndef DRIFT_BROWSER_DRIFT_EXTENSION_EVENTS_H_
#define DRIFT_BROWSER_DRIFT_EXTENSION_EVENTS_H_

#include <string>

#include "chrome/browser/ui/extensions/extension_side_panel_utils.h"

class Profile;

namespace content {
class WebContents;
}

namespace drift {

// Extensions.setActionUpdatesEnabled on the browser-level channel.
void SetActionUpdatesEnabled(bool enabled);

// A profile that loaded after updates were turned on.
void WatchActionsInProfile(Profile* profile);

// At shutdown, before the profiles go.
void StopExtensionEvents();

// An extension's side panel request for `web_contents`'s tab, to Drift's panel (drift_side_panel_ui.mm
// sends Chrome's own SidePanelUI calls here); false when the extension has no panel there or
// Drift isn't listening.
bool RequestExtensionSidePanel(content::WebContents* web_contents,
                               const std::string& extension_id,
                               extensions::side_panel_util::DriftSidePanelRequest request);

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_EXTENSION_EVENTS_H_
