// Extensions' live action state and side panel requests (drift_extension_events.mm).

#ifndef DRIFT_BROWSER_DRIFT_EXTENSION_EVENTS_H_
#define DRIFT_BROWSER_DRIFT_EXTENSION_EVENTS_H_

class Profile;

namespace drift {

// Extensions.setActionUpdatesEnabled on the browser-level channel.
void SetActionUpdatesEnabled(bool enabled);

// A profile that loaded after updates were turned on.
void WatchActionsInProfile(Profile* profile);

// At shutdown, before the profiles go.
void StopExtensionEvents();

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_EXTENSION_EVENTS_H_
