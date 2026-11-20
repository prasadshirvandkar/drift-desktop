// Downloads on the engine: each one's progress to the DriftBrowser whose page started it.

#ifndef DRIFT_BROWSER_DRIFT_DOWNLOADS_H_
#define DRIFT_BROWSER_DRIFT_DOWNLOADS_H_

#include <optional>

#include "base/files/file_path.h"
#include "base/functional/callback.h"

class Profile;

namespace download {
class DownloadItem;
}

namespace drift {

// Starts watching the profile's downloads (once per profile).
void WatchDownloads(Profile* profile);

// Drift's +[DriftCEFRuntime setDownloadDestinationHandler:] is set: it picks where downloads go.
bool HasDownloadDestinationHandler();

// Asks Drift's handler where `item` goes, Chrome's own choice being `chosen`; `done` gets the
// path, or nothing to cancel (chromium/patches/0004, in ChromeDownloadManagerDelegate).
void ChooseDownloadDestination(download::DownloadItem* item,
                               const base::FilePath& chosen,
                               base::OnceCallback<void(std::optional<base::FilePath>)> done);

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_DOWNLOADS_H_
