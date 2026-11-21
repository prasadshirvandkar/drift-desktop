#include "drift/browser/drift_engine_profile.h"

#include "chrome/browser/profiles/keep_alive/profile_keep_alive_types.h"
#include "chrome/browser/profiles/keep_alive/scoped_profile_keep_alive.h"
#include "chrome/browser/profiles/profile.h"

namespace drift {

namespace {
Profile* g_profile = nullptr;
// Chrome destroys a profile once its last Chrome window closes (a DevTools one, on this engine);
// Drift's own windows hold it as an app's windows do.
ScopedProfileKeepAlive* g_profile_keep_alive = nullptr;
}  // namespace

void SetEngineProfile(Profile* profile) {
  g_profile = profile;
  delete g_profile_keep_alive;
  g_profile_keep_alive =
      profile ? new ScopedProfileKeepAlive(profile, ProfileKeepAliveOrigin::kAppWindow) : nullptr;
}

Profile* EngineProfile(bool incognito) {
  if (!g_profile) {
    return nullptr;
  }
  return incognito ? g_profile->GetPrimaryOTRProfile(/*create_if_needed=*/true) : g_profile;
}

}  // namespace drift
