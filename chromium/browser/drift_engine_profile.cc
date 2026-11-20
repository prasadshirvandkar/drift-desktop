#include "drift/browser/drift_engine_profile.h"

#include "chrome/browser/profiles/profile.h"

namespace drift {

namespace {
Profile* g_profile = nullptr;
}  // namespace

void SetEngineProfile(Profile* profile) {
  g_profile = profile;
}

Profile* EngineProfile(bool incognito) {
  if (!g_profile) {
    return nullptr;
  }
  return incognito ? g_profile->GetPrimaryOTRProfile(/*create_if_needed=*/true) : g_profile;
}

}  // namespace drift
