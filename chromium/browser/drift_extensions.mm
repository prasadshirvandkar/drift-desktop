// Extensions on the engine, the parts the bridge has (docs/chromium-engine.md): Drift's unpacked
// extension folders loaded at start-up, each in the profiles Drift lists for it (patches/0008),
// and the profile's extensions.settings, read live and watched, for Drift's extension list.

#import "drift/engine/DriftCEF.h"

#include <memory>
#include <optional>
#include <string>
#include <utility>
#include <vector>

#include "base/functional/bind.h"
#include "base/json/json_writer.h"
#include "base/no_destructor.h"
#include "base/files/file_path.h"
#include "base/strings/sys_string_conversions.h"
#include "chrome/browser/profiles/profile.h"
#include "components/prefs/pref_change_registrar.h"
#include "components/prefs/pref_service.h"
#include "drift/browser/drift_engine_profile.h"
#include "drift/browser/drift_extensions.h"

// The class's methods are spread over the engine's files by design.
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"

namespace drift {

namespace {

constexpr char kExtensionSettings[] = "extensions.settings";

NSArray<NSString*>* __strong g_extension_paths;
NSString* __strong g_extension_profiles;
void (^__strong g_settings_handler)(void);
bool g_settings_change_pending = false;

std::vector<std::unique_ptr<PrefChangeRegistrar>>& Watchers() {
  static base::NoDestructor<std::vector<std::unique_ptr<PrefChangeRegistrar>>> watchers;
  return *watchers;
}

// An install changes the pref several times in a row: one call for all of them.
void SettingsChanged() {
  if (!g_settings_handler || g_settings_change_pending) {
    return;
  }
  g_settings_change_pending = true;
  dispatch_async(dispatch_get_main_queue(), ^{
    g_settings_change_pending = false;
    if (g_settings_handler) {
      g_settings_handler();
    }
  });
}

// A profile as Drift names it: nil or "Default" is the start-up one, else a space's own folder
// (nil until it has loaded).
Profile* ProfileNamed(NSString* profilePath) {
  if (!profilePath.length || [profilePath isEqualToString:@"Default"]) {
    return EngineProfile(false);
  }
  return LoadedProfile(base::FilePath(base::SysNSStringToUTF8(profilePath)));
}

}  // namespace

void AppendExtensionSwitches(std::vector<std::pair<std::string, std::string>>* switches) {
  if (!g_extension_paths.count) {
    return;
  }
  switches->push_back({"load-extension", base::SysNSStringToUTF8([g_extension_paths componentsJoinedByString:@","])});
  if (g_extension_profiles.length) {
    switches->push_back({"drift-load-extension-profiles", base::SysNSStringToUTF8(g_extension_profiles)});
  }
}

void WatchExtensionSettings(Profile* profile) {
  auto registrar = std::make_unique<PrefChangeRegistrar>();
  registrar->Init(profile->GetPrefs());
  registrar->Add(kExtensionSettings, base::BindRepeating(&SettingsChanged));
  Watchers().push_back(std::move(registrar));
}

void StopWatchingExtensionSettings() {
  Watchers().clear();
}

}  // namespace drift

@interface DriftCEFRuntime (DriftEngineExtensions)
@end

@implementation DriftCEFRuntime (DriftEngineExtensions)

// Before Chromium starts: they go on its command line (+runMessageLoop).
+ (void)setExtensionPaths:(NSArray<NSString*>*)paths profiles:(NSString*)profiles {
  drift::g_extension_paths = [paths copy];
  drift::g_extension_profiles = [profiles copy];
}

+ (NSString*)extensionSettingsForProfile:(NSString*)profilePath {
  Profile* profile = drift::ProfileNamed(profilePath);
  const base::Value* value = profile ? profile->GetPrefs()->GetUserPrefValue(drift::kExtensionSettings) : nullptr;
  if (!value) {
    // Loaded with no extension installed yet: an empty list, as CEF's pref read gives it.
    return profile ? @"{}" : nil;
  }
  std::optional<std::string> json = base::WriteJson(*value);
  return json ? base::SysUTF8ToNSString(*json) : nil;
}

+ (void)setExtensionSettingsChangeHandler:(void (^)(void))handler {
  drift::g_settings_handler = [handler copy];
}

@end
