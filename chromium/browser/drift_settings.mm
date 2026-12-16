// Drift's settings that live in Chromium (DriftCEF.h's DriftCEFRuntime class methods): HTTPS-Only
// Mode and the website appearance in each profile, secure DNS in Local State, and Chromium's own
// strings for Drift's menus. A setting made before a profile loads reaches it when it does
// (drift::ApplySettings, from DriftBrowserMainExtraParts).

#import "drift/engine/DriftCEF.h"

#include "base/files/file_path.h"
#include "base/strings/sys_string_conversions.h"
#include "chrome/browser/browser_process.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/themes/theme_service.h"
#include "chrome/browser/themes/theme_service_factory.h"
#include "chrome/common/pref_names.h"
#include "chrome/grit/generated_resources.h"
#include "components/prefs/pref_change_registrar.h"
#include "base/json/json_reader.h"
#include "base/json/json_writer.h"
#include "components/prefs/pref_service.h"
#include "drift/browser/drift_engine_profile.h"
#include "drift/engine/DriftContentBlocker.h"
#include "ui/base/l10n/l10n_util.h"

// The class's methods are spread over the engine's files by design.
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"

namespace drift {

namespace {
BOOL g_https_only = NO;
BOOL g_fingerprinting = NO;
NSInteger g_appearance = 0;
void (^g_dns_changed)(void);
PrefChangeRegistrar* g_dns_registrar = nullptr;
bool g_ready = false;

void ApplyToProfile(Profile* profile) {
  // "Always use secure connections" is Chrome's HTTPS-First in Balanced Mode ("Warn you for
  // insecure public sites"), not its strict mode (Cra #625): an address on the user's own network
  // (192.168…, 10…, Tailscale's 100.64.0.0/10, a .local or single-label name) can't get a public
  // certificate, so it loads over HTTP without the full-page warning. Public sites still upgrade
  // and warn. Both prefs are written, so Chrome's own heuristics never turn a mode on by themselves.
  profile->GetPrefs()->SetBoolean(prefs::kHttpsOnlyModeEnabled, false);
  profile->GetPrefs()->SetBoolean(prefs::kHttpsFirstBalancedMode, g_https_only);
  // Read for each page as it's made, and live in open ones (patches/0011); the off-the-record
  // profile reads its original's.
  profile->GetPrefs()->SetBoolean("drift.fingerprinting_protection", g_fingerprinting);
  // With mDNS off (Drift's switches), pages get the public address STUN reports and no local one.
  profile->GetPrefs()->SetString(prefs::kWebRTCIPHandlingPolicy, "default_public_interface_only");
  if (ThemeService* theme = ThemeServiceFactory::GetForProfile(profile)) {
    theme->SetBrowserColorScheme(static_cast<ThemeService::BrowserColorScheme>(g_appearance));
  }
}

void DNSChanged() {
  if (g_dns_changed) {
    dispatch_async(dispatch_get_main_queue(), g_dns_changed);
  }
}

PrefService* LocalState() {
  return g_ready && g_browser_process ? g_browser_process->local_state() : nullptr;
}
}  // namespace

void ApplySettings(Profile* profile) {
  g_ready = true;
  ApplyToProfile(profile);
  if (!g_dns_registrar && LocalState()) {
    g_dns_registrar = new PrefChangeRegistrar();
    g_dns_registrar->Init(LocalState());
    g_dns_registrar->Add(prefs::kDnsOverHttpsMode, base::BindRepeating(&DNSChanged));
    g_dns_registrar->Add(prefs::kDnsOverHttpsTemplates, base::BindRepeating(&DNSChanged));
    DNSChanged();
  }
}

}  // namespace drift

@interface DriftCEFRuntime (DriftEngineSettings)
@end

@implementation DriftCEFRuntime (DriftEngineSettings)

+ (void)setHttpsOnlyModeEnabled:(BOOL)enabled {
  drift::g_https_only = enabled;
  for (Profile* p : drift::LoadedProfiles()) {
    drift::ApplyToProfile(p);
  }
}

+ (void)setFingerprintingProtectionEnabled:(BOOL)enabled {
  drift::g_fingerprinting = enabled;
  for (Profile* p : drift::LoadedProfiles()) {
    drift::ApplyToProfile(p);
  }
}

+ (void)setWebsiteAppearance:(NSInteger)mode {
  drift::g_appearance = MAX(0, MIN(2, mode));
  for (Profile* p : drift::LoadedProfiles()) {
    drift::ApplyToProfile(p);
  }
}

+ (NSInteger)websiteAppearance {
  return drift::g_appearance;
}

+ (NSString*)secureDNSMode {
  PrefService* local = drift::LocalState();
  return local ? base::SysUTF8ToNSString(local->GetString(prefs::kDnsOverHttpsMode)) : nil;
}

+ (NSString*)secureDNSTemplates {
  PrefService* local = drift::LocalState();
  return local ? base::SysUTF8ToNSString(local->GetString(prefs::kDnsOverHttpsTemplates)) : nil;
}

+ (BOOL)setSecureDNSMode:(NSString*)mode templates:(NSString*)templates {
  PrefService* local = drift::LocalState();
  if (!local || [self secureDNSIsManaged]) {
    return NO;
  }
  local->SetString(prefs::kDnsOverHttpsMode, base::SysNSStringToUTF8(mode));
  local->SetString(prefs::kDnsOverHttpsTemplates, base::SysNSStringToUTF8(templates));
  return YES;
}

+ (BOOL)secureDNSIsManaged {
  PrefService* local = drift::LocalState();
  return local && (local->IsManagedPreference(prefs::kDnsOverHttpsMode) ||
                   local->IsManagedPreference(prefs::kDnsOverHttpsTemplates));
}

+ (void)setSecureDNSChangeHandler:(void (^)(void))handler {
  drift::g_dns_changed = [handler copy];
  if (drift::g_dns_registrar) {
    drift::DNSChanged();
  }
}

// Drift's ad and tracker blocking (drift/browser/drift_content_blocker.h), as CEF's bridge had it.
+ (void)setContentBlockingEnabled:(BOOL)enabled {
  drift_blocker::Enabled().store(enabled);
}

+ (BOOL)contentBlockingEnabled {
  return drift_blocker::Enabled().load();
}

+ (void)setBlockedDomains:(NSArray<NSString*>*)domains {
  auto* set = new drift_blocker::DomainSet();
  set->reserve(domains.count);
  for (NSString* d in domains) {
    drift_blocker::AddListLine(*set, d.UTF8String ?: "");
  }
  drift_blocker::Publish(set);
}

+ (void)loadBlockedDomainsFromFile:(NSString*)path completion:(void (^)(NSInteger))completion {
  void (^done)(NSInteger) = [completion copy];
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
    NSData* data = [NSData dataWithContentsOfFile:path];
    NSInteger count = 0;
    if (data.length) {
      drift_blocker::DomainSet* set =
          drift_blocker::ParseList(std::string_view(static_cast<const char*>(data.bytes), data.length));
      count = static_cast<NSInteger>(set->size());
      drift_blocker::Publish(set);
    }
    if (done) {
      dispatch_async(dispatch_get_main_queue(), ^{
        done(count);
      });
    }
  });
}

+ (NSInteger)blockedDomainCount {
  return static_cast<NSInteger>(drift_blocker::Count());
}

+ (BOOL)shouldBlockRequestURL:(NSString*)requestURL onPageURL:(NSString*)pageURL {
  return drift_blocker::ShouldBlock(drift_blocker::WebHost(requestURL.UTF8String ?: ""),
                                    drift_blocker::WebHost(pageURL.UTF8String ?: ""));
}

// A preference of the start-up profile, as JSON (a space's own profile is still to come: nil).
+ (NSString*)preference:(NSString*)name forProfile:(NSString*)profilePath {
  Profile* profile = drift::LoadedProfile(base::FilePath(base::SysNSStringToUTF8(profilePath ?: @"")));
  const PrefService::Preference* pref =
      profile ? profile->GetPrefs()->FindPreference(base::SysNSStringToUTF8(name)) : nullptr;
  if (!pref || !pref->GetValue()) {
    return nil;
  }
  std::optional<std::string> json = base::WriteJson(*pref->GetValue());
  return json ? base::SysUTF8ToNSString(*json) : nil;
}

+ (BOOL)setPreference:(NSString*)name json:(NSString*)json forProfile:(NSString*)profilePath {
  Profile* profile = drift::LoadedProfile(base::FilePath(base::SysNSStringToUTF8(profilePath ?: @"")));
  std::string path = base::SysNSStringToUTF8(name);
  const PrefService::Preference* pref = profile ? profile->GetPrefs()->FindPreference(path) : nullptr;
  std::optional<base::Value> value = base::JSONReader::Read(base::SysNSStringToUTF8(json), base::JSON_PARSE_RFC);
  if (!pref || !value || !pref->IsUserModifiable()) {
    return NO;
  }
  profile->GetPrefs()->Set(path, *value);
  return YES;
}

// The last incognito window closed (its pages with it): the next incognito page starts a fresh
// off-the-record profile, with no cookies or storage carried over.
+ (void)endIncognitoSession {
  Profile* profile = drift::EngineProfile(false);
  if (profile && profile->HasPrimaryOTRProfile()) {
    profile->DestroyOffTheRecordProfile(profile->GetPrimaryOTRProfile(/*create_if_needed=*/false));
  }
}

+ (NSInteger)liveBrowserCount {
  return drift::LivePageCount();
}

+ (NSString*)chromiumString:(DriftChromiumString)string {
  if (!drift::g_ready) {
    return nil;
  }
  int message = 0;
  switch (string) {
    case DriftChromiumStringOpenLinkInNewTab:
      message = IDS_CONTENT_CONTEXT_OPENLINKNEWTAB;
      break;
    case DriftChromiumStringSearchLensForImage:
      message = IDS_CONTENT_CONTEXT_SEARCHLENSFORIMAGE;
      break;
    case DriftChromiumStringSearchWebForImage:
      message = IDS_CONTENT_CONTEXT_SEARCHLENSFORIMAGE;  // Chromium 159 dropped its own string.
      break;
  }
  return message ? base::SysUTF16ToNSString(l10n_util::GetStringUTF16(message)) : nil;
}

@end
