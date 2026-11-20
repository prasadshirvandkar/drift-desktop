// Downloads on the engine: each one's progress to the DriftBrowser whose page started it.

#ifndef DRIFT_BROWSER_DRIFT_DOWNLOADS_H_
#define DRIFT_BROWSER_DRIFT_DOWNLOADS_H_

class Profile;

namespace drift {

// Starts watching the profile's downloads (once per profile).
void WatchDownloads(Profile* profile);

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_DOWNLOADS_H_
