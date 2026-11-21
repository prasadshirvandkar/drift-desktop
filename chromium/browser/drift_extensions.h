// Extensions on the engine (drift_extensions.mm).

#ifndef DRIFT_BROWSER_DRIFT_EXTENSIONS_H_
#define DRIFT_BROWSER_DRIFT_EXTENSIONS_H_

#include <string>
#include <utility>
#include <vector>

class Profile;

namespace drift {

// --load-extension with Drift's folders, and the profiles each loads in, for Chromium's start-up.
void AppendExtensionSwitches(std::vector<std::pair<std::string, std::string>>* switches);

// Tells Drift's handler when `profile`'s extensions.settings changes: an extension installed,
// turned on or off, or removed.
void WatchExtensionSettings(Profile* profile);
// Before the profiles go, at shutdown.
void StopWatchingExtensionSettings();

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_EXTENSIONS_H_
