#include "drift/browser/drift_engine_profile.h"

#include <map>
#include <memory>
#include <utility>
#include <vector>

#include "base/files/file_path.h"
#include "base/functional/bind.h"
#include "base/logging.h"
#include "base/no_destructor.h"
#include "chrome/browser/browser_process.h"
#include "chrome/browser/profiles/keep_alive/profile_keep_alive_types.h"
#include "chrome/browser/profiles/profile_manager.h"
#include "chrome/browser/profiles/keep_alive/scoped_profile_keep_alive.h"
#include "chrome/browser/profiles/profile.h"

namespace drift {

namespace {
Profile* g_profile = nullptr;
// Chrome destroys a profile once its last Chrome window closes (a DevTools one, on this engine);
// Drift's own windows hold it as an app's windows do.
ScopedProfileKeepAlive* g_profile_keep_alive = nullptr;

// A space's own profiles (by folder), held as the start-up one is, and the pages waiting for one.
std::map<base::FilePath, std::unique_ptr<ScopedProfileKeepAlive>>& SpaceKeepAlives() {
  static base::NoDestructor<std::map<base::FilePath, std::unique_ptr<ScopedProfileKeepAlive>>> keep;
  return *keep;
}
std::map<base::FilePath, std::vector<base::OnceClosure>>& Waiting() {
  static base::NoDestructor<std::map<base::FilePath, std::vector<base::OnceClosure>>> waiting;
  return *waiting;
}

void SpaceProfileLoaded(base::FilePath path, Profile* profile) {
  if (profile) {
    SpaceKeepAlives()[path] = std::make_unique<ScopedProfileKeepAlive>(profile, ProfileKeepAliveOrigin::kAppWindow);
  } else {
    LOG(WARNING) << "Drift engine: the profile at " << path << " didn't load";
  }
  std::vector<base::OnceClosure> waiting = std::move(Waiting()[path]);
  Waiting().erase(path);
  for (base::OnceClosure& ready : waiting) {
    std::move(ready).Run();
  }
}
}  // namespace

void SetEngineProfile(Profile* profile) {
  if (!profile) {
    SpaceKeepAlives().clear();
  }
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

Profile* LoadedProfile(const base::FilePath& path) {
  if (path.empty()) {
    return EngineProfile(false);
  }
  ProfileManager* manager = g_browser_process ? g_browser_process->profile_manager() : nullptr;
  return manager && g_profile ? manager->GetProfileByPath(path) : nullptr;
}

std::vector<Profile*> LoadedProfiles() {
  std::vector<Profile*> profiles;
  ProfileManager* manager = g_browser_process ? g_browser_process->profile_manager() : nullptr;
  if (!manager || !g_profile) {
    return profiles;
  }
  for (Profile* profile : manager->GetLoadedProfiles()) {
    if (!profile->IsOffTheRecord()) {
      profiles.push_back(profile);
    }
  }
  return profiles;
}

Profile* ProfileAt(const base::FilePath& path, base::OnceClosure ready) {
  if (path.empty()) {
    return EngineProfile(false);
  }
  ProfileManager* manager = g_browser_process ? g_browser_process->profile_manager() : nullptr;
  if (!manager || !g_profile) {
    return nullptr;
  }
  if (Profile* profile = manager->GetProfileByPath(path)) {
    if (!SpaceKeepAlives().count(path)) {
      SpaceKeepAlives()[path] = std::make_unique<ScopedProfileKeepAlive>(profile, ProfileKeepAliveOrigin::kAppWindow);
    }
    return profile;
  }
  bool first = Waiting()[path].empty();
  Waiting()[path].push_back(std::move(ready));
  if (first) {
    // Made if it isn't there yet, as a new space's profile is.
    manager->CreateProfileAsync(path, base::BindOnce(&SpaceProfileLoaded, path));
  }
  return nullptr;
}

}  // namespace drift
