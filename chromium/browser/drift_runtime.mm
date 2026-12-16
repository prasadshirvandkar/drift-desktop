// DriftCEFRuntime, DriftApplication and DriftCEF.h's small classes on Chromium (phase 2b): Drift's
// main.swift starts Chromium through ChromeMain, which owns the run loop, NSApp and its delegate.

#import "drift/engine/DriftCEF.h"

#include <string>
#include <vector>

#include "base/command_line.h"
#include "base/logging.h"
#include "base/strings/sys_string_conversions.h"
#import "chrome/browser/app_controller_mac.h"
#import "chrome/browser/chrome_browser_application_mac.h"
#include "chrome/browser/lifetime/application_lifetime.h"
#include "components/keep_alive_registry/keep_alive_types.h"
#include "components/keep_alive_registry/scoped_keep_alive.h"
#include "components/version_info/version_info.h"
#include "drift/browser/drift_engine_unported.h"
#include "drift/browser/drift_extensions.h"
#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/ui/browser_window/public/global_browser_collection.h"
#include "drift/browser/drift_relaunch.h"
#include "ui/gfx/native_ui_types.h"
#include "drift/browser/drift_window_tabs.h"

// DriftCEF.h's methods not written here are generated stubs in another file
// (engine/generate_stubs.py), which this file's @implementation can't see.
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-property-implementation"
#import "drift/browser/drift_runtime.h"

extern "C" int ChromeMain(int argc, const char** argv);

namespace drift {

namespace {
NSMutableSet<NSString*>* g_unported;
id<NSApplicationDelegate> g_app_delegate;  // Drift's AppDelegate, kept beside Chrome's AppController.
NSString* g_cache_path;
NSString* g_locale;
BOOL g_mock_keychain = NO;
BOOL g_quit_approved = NO;
NSString* g_log_path;
ScopedKeepAlive* g_keep_alive = nullptr;
void (^__strong g_relaunch_handler)(NSArray<NSString*>*);
}  // namespace

// The last click (left mouse-up) or Return in any window, for the download Chromium makes of an
// Option-clicked link (#298): where it landed and the keys held. Set in -sendEvent:.
namespace {
NSWindow* __weak g_last_press_window;
NSView* __weak g_last_press_view;
NSEventModifierFlags g_last_press_modifiers = 0;
NSTimeInterval g_last_press_time = -1;

void NoteLastPress(NSEvent* event) {
  BOOL click = event.type == NSEventTypeLeftMouseUp;
  BOOL enter = event.type == NSEventTypeKeyDown && (event.keyCode == 36 || event.keyCode == 76);  // Return, Enter
  if (!click && !enter) {
    return;
  }
  NSWindow* window = event.window;
  NSView* view = nil;
  if (click) {
    NSView* root = window.contentView.superview ?: window.contentView;
    view = [root hitTest:event.locationInWindow];
  } else if ([window.firstResponder isKindOfClass:[NSView class]]) {
    view = (NSView*)window.firstResponder;
  }
  g_last_press_window = window;
  g_last_press_view = view;
  g_last_press_modifiers = event.modifierFlags;
  g_last_press_time = event.timestamp;
}
}  // namespace

bool TakeLastPressIn(NSView* page, NSUInteger* modifiers, NSTimeInterval* age) {
  NSView* view = g_last_press_view;
  BOOL in_page = view && page && [view isDescendantOf:page];
  *modifiers = in_page ? g_last_press_modifiers : 0;
  *age = in_page && g_last_press_time >= 0 ? NSProcessInfo.processInfo.systemUptime - g_last_press_time : -1;
  return in_page;
}

void ForgetLastPress() {
  g_last_press_time = -1;  // one click, one pane
}

bool HandleRelaunch(const base::CommandLine& command_line) {
  if (!g_relaunch_handler) {
    return false;
  }
  NSMutableArray<NSString*>* urls = [NSMutableArray array];
  for (const auto& arg : command_line.GetArgs()) {
    NSString* s = base::SysUTF8ToNSString(arg);
    for (NSString* scheme in @[ @"http://", @"https://", @"drift://", @"file://" ]) {
      if ([s hasPrefix:scheme]) {
        [urls addObject:s];
        break;
      }
    }
  }
  g_relaunch_handler(urls);
  return true;
}

void HoldKeepAlive() {
  if (!g_keep_alive) {
    g_keep_alive = new ScopedKeepAlive(KeepAliveOrigin::APP_CONTROLLER, KeepAliveRestartOption::DISABLED);
  }
}

void ReleaseKeepAlive() {
  delete g_keep_alive;
  g_keep_alive = nullptr;
}

void Unported(NSString* what) {
  if (!g_unported) {
    g_unported = [NSMutableSet set];
  }
  if ([g_unported containsObject:what]) {
    return;
  }
  [g_unported addObject:what];
  LOG(WARNING) << "Drift engine: not ported yet: " << base::SysNSStringToUTF8(what);
}

id<NSApplicationDelegate> EmbedderAppDelegate() {
  return g_app_delegate;
}

}  // namespace drift

@implementation DriftDownloadInfo
@synthesize identifier = _identifier;
@synthesize url = _url;
@synthesize fullPath = _fullPath;
@synthesize suggestedName = _suggestedName;
@synthesize receivedBytes = _receivedBytes;
@synthesize totalBytes = _totalBytes;
@synthesize percent = _percent;
@synthesize state = _state;
@synthesize paused = _paused;
@end

@implementation DriftSSLStatus
@synthesize secureConnection = _secureConnection;
@synthesize certStatus = _certStatus;
@synthesize contentStatus = _contentStatus;
@synthesize certificates = _certificates;
- (instancetype)init {
  if ((self = [super init])) {
    _certificates = @[];
  }
  return self;
}
@end

// NSApp must be Chrome's BrowserCrApplication, and DriftCEF.h's DriftApplication is a plain
// NSApplication subclass: main.swift's DriftApplication.shared makes a DriftCrApplication instead,
// which is Chrome's class with Drift's part.
@interface DriftCrApplication : BrowserCrApplication
@end

// Requests to come to the front made while Drift was in the background that went through,
// counted before a background test copy (DRIFT_TEST_BACKGROUND=1) refuses them all (#274;
// drift://debug?activations=). Chromium brings the app forward whenever it shows a window of its own.
static NSInteger g_background_activations = 0;

static BOOL DriftTestBackground() {
  static BOOL background = [[NSProcessInfo processInfo].environment[@"DRIFT_TEST_BACKGROUND"] isEqualToString:@"1"];
  return background;
}

@implementation DriftCrApplication

- (BOOL)driftAllowsActivation {
  if (!self.isActive) g_background_activations++;
  return !DriftTestBackground();
}

- (void)activateIgnoringOtherApps:(BOOL)flag {
  if ([self driftAllowsActivation]) [super activateIgnoringOtherApps:flag];
}

- (void)activate {
  if ([self driftAllowsActivation]) [super activate];
}

// Chrome wants NSApp.delegate empty until its AppController takes it, and finds the controller
// there; Drift's AppDelegate (set by main.swift before ChromeMain) is kept beside it, and the
// controller hands it the calls Drift handles (chromium/patches/0003).
- (void)sendEvent:(NSEvent*)event {
  drift::NoteLastPress(event);
  [super sendEvent:event];
}

- (void)setDelegate:(id<NSApplicationDelegate>)delegate {
  if (delegate && ![delegate isKindOfClass:[AppController class]]) {
    drift::g_app_delegate = delegate;
    return;
  }
  [super setDelegate:delegate];
}

// Quitting asks Drift first (it saves its windows and pages), then goes through Chrome's own
// terminate. Chrome's exit calls -terminate: again on its way (AttemptExit): once Drift has said
// yes, it goes straight through.
- (void)terminate:(id)sender {
  id<NSApplicationDelegate> drift = drift::g_app_delegate;
  if (!drift::g_quit_approved && [drift respondsToSelector:@selector(applicationShouldTerminate:)]) {
    switch ([drift applicationShouldTerminate:self]) {
      case NSTerminateCancel:
      case NSTerminateLater:  // -replyToApplicationShouldTerminate: follows.
        return;
      case NSTerminateNow:
        break;
    }
  }
  drift::g_quit_approved = YES;
  drift::ReleaseKeepAlive();
  drift::DropAllWindowBrowsers();
  [super terminate:sender];
}

- (void)replyToApplicationShouldTerminate:(BOOL)shouldTerminate {
  if (shouldTerminate) {
    drift::g_quit_approved = YES;
    drift::ReleaseKeepAlive();
    drift::DropAllWindowBrowsers();
    [super terminate:nil];
  }
}

@end

@implementation DriftApplication

+ (instancetype)sharedApplication {
  // Chrome's application class reads the command line as it starts; main.swift makes NSApp before
  // ChromeMain would set it up, so it's set up here, and ChromeMain keeps it (+runMessageLoop).
  if (!base::CommandLine::InitializedForCurrentProcess()) {
    base::CommandLine::Init(0, nullptr);
  }
  return (DriftApplication*)[DriftCrApplication sharedApplication];
}

+ (NSInteger)backgroundActivations {
  return g_background_activations;
}

@end

// Chromium's NativeWidgetMacNSWindow can stay up while another app is active.
@protocol DriftActivationIndependentWindow
- (void)setActivationIndependence:(BOOL)independence;
@end

@implementation DriftCEFRuntime

#include "drift/engine/gen/DriftCEFRuntime.dynamic.inc"

+ (BOOL)initializeWithCachePath:(NSString*)cachePath
               userAgentProduct:(NSString*)product
                        logPath:(NSString*)logPath
                         locale:(NSString*)locale
                 useChromeStyle:(BOOL)useChromeStyle
                useMockKeychain:(BOOL)useMockKeychain {
  // Chromium starts in -runMessageLoop: ChromeMain does it all and returns at quit.
  drift::g_cache_path = [cachePath copy];
  drift::g_log_path = [logPath copy];
  drift::g_locale = [locale copy];
  drift::g_mock_keychain = useMockKeychain;
  return YES;
}

+ (void)runMessageLoop {
  std::vector<std::string> args;
  for (NSString* a in NSProcessInfo.processInfo.arguments) {
    args.push_back(base::SysNSStringToUTF8(a));
  }
  // Drift's switches. The command line may already be set up (+[DriftApplication
  // sharedApplication]), and ChromeMain keeps one it finds: they go on it too.
  // As CEF's bridge sets them (DriftCEF.mm, OnBeforeCommandLineProcessing), less what only its
  // Chrome-style windows, extensions and DevTools pipe need.
  std::vector<std::pair<std::string, std::string>> switches = {
      {"user-data-dir", base::SysNSStringToUTF8(drift::g_cache_path ?: @"")},
      {"no-startup-window", ""},
      {"no-first-run", ""},
      {"no-default-browser-check", ""},
      {"disable-session-crashed-bubble", ""},
      {"hide-crash-restore-bubble", ""},
      // The profile Chrome starts with is Default, whatever Local State last used (#81).
      {"profile-directory", "Default"},
      {"autoplay-policy", "document-user-activation-required"},
      // No local IP to announce over mDNS: pages get none (webrtc.ip_handling_policy). No "Gemini
      // in Chrome" component extension: Drift has no use for it, and its service worker kept an
      // extension process (~15 MB) running in every profile.
      // DestroyProfileOnBrowserClose: Chrome unloads a profile once its last Browser closes, but
      // Drift's spares, agent pages and Web Store install pages live outside every Browser, and
      // went with it (~WebContentsOfBrowserContext from ProfileDestroyer::Timeout in Cra's crash
      // reports): Drift's profiles stay loaded until it quits.
      // AutofillAiWalletPrivatePasses (Google Wallet passes, which need a Google account Drift
      // doesn't sign in to) made every new page ask LocalAuthentication, synchronously on the main
      // thread, whether Touch ID re-auth is available before its first navigation.
      // ScalableFrameEviction: hidden tabs keep their last frame (~15 MB of GPU memory each) for an
      // instant switch back; Chromium keeps 5 and doubles that when memory is plentiful. Drift keeps 5.
      {"disable-features", "WebRtcHideLocalIpsWithMdns,ApiGlicPrivate,DestroyProfileOnBrowserClose,"
                           "AutofillAiWalletPrivatePasses,ScalableFrameEviction"},
      // In-place tab discarding (#153); Picture in Picture's origin strip hidden from the start,
      // as Drift's own top bar shows the host (#246); the webRequest proxy from the start, so an
      // extension with webRequest never strands a navigation in flight.
      {"enable-features", "WebContentsDiscard,VideoPipForceTrustedForMediaPlaybackForTesting,"
                          "ForceWebRequestProxyForTest"},
  };
  // Kerberos/NTLM single sign-on hosts, as IT sets them for Chrome or Edge.
  NSString* allowlist = NSProcessInfo.processInfo.environment[@"DRIFT_AUTH_SERVER_ALLOWLIST"];
  for (NSString* domain in @[ @"com.google.Chrome", @"com.microsoft.Edge" ]) {
    for (NSString* key in @[ @"AuthServerAllowlist", @"AuthServerWhitelist" ]) {
      if (allowlist.length) {
        break;
      }
      id value = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)domain));
      if ([value isKindOfClass:NSString.class] && [value length]) {
        allowlist = value;
      }
    }
  }
  if (allowlist.length) {
    switches.push_back({"auth-server-allowlist", base::SysNSStringToUTF8(allowlist)});
  }
  if (drift::g_locale.length) {
    switches.push_back({"lang", base::SysNSStringToUTF8(drift::g_locale)});
  }
  if (drift::g_mock_keychain) {
    switches.push_back({"use-mock-keychain", ""});
  }
  drift::AppendExtensionSwitches(&switches);
  // Chromium's log goes where CEF's went (Drift's chromium.log), or to stderr for scenarios
  // (DRIFT_ENGINE_LOG_STDERR=1).
  if ([NSProcessInfo.processInfo.environment[@"DRIFT_ENGINE_LOG_STDERR"] isEqualToString:@"1"]) {
    switches.push_back({"enable-logging", "stderr"});
  } else if (drift::g_log_path.length) {
    switches.push_back({"enable-logging", ""});
    switches.push_back({"log-file", base::SysNSStringToUTF8(drift::g_log_path)});
  }
  base::CommandLine* command_line =
      base::CommandLine::InitializedForCurrentProcess() ? base::CommandLine::ForCurrentProcess() : nullptr;
  if (command_line && command_line->argv().size() <= 1) {
    // Made empty for NSApp: give it the process's own arguments first.
    base::CommandLine::StringVector argv(args.begin(), args.end());
    command_line->InitFromArgv(argv);
  }
  for (const auto& [name, value] : switches) {
    args.push_back("--" + name + (value.empty() ? "" : "=" + value));
    if (command_line) {
      command_line->AppendSwitchASCII(name, value);
    }
  }
  // Safe Browsing's key (docs/release.md): scripts/build.sh writes it to Info.plist, and Chromium
  // reads it from the environment, as CEF's bridge set it.
  NSString* api_key = [NSBundle.mainBundle objectForInfoDictionaryKey:@"DriftGoogleAPIKey"];
  if ([api_key isKindOfClass:NSString.class] && api_key.length) {
    setenv("GOOGLE_API_KEY", api_key.UTF8String, 1);
  }
  std::vector<const char*> argv;
  for (const std::string& a : args) {
    argv.push_back(a.c_str());
  }
  argv.push_back(nullptr);
  ChromeMain(static_cast<int>(args.size()), argv.data());
}

+ (void)setRelaunchHandler:(void (^)(NSArray<NSString*>*))handler {
  drift::g_relaunch_handler = [handler copy];
}

+ (void)quitMessageLoop {
  drift::ReleaseKeepAlive();
  drift::DropAllWindowBrowsers();
  chrome::AttemptExit();
}

+ (void)closeAllBrowsersAndQuit {
  drift::ReleaseKeepAlive();
  drift::DropAllWindowBrowsers();
  chrome::AttemptExit();
}

// ChromeMain has shut Chromium down by the time it returns.
+ (void)shutdown {
}

+ (BOOL)anotherInstanceWasNotified {
  return NO;
}

+ (NSString*)chromiumVersion {
  return base::SysUTF8ToNSString(std::string(version_info::GetVersionNumber()));
}

// Picture in Picture's window over every Space, other apps' full-screen ones included (Drift's
// PictureInPictureChrome asks for it), as CEF's bridge did.
+ (void)floatOverFullScreenSpaces:(NSWindow*)window {
  if (!window) {
    return;
  }
  if ([window respondsToSelector:@selector(setActivationIndependence:)]) {
    [(id<DriftActivationIndependentWindow>)window setActivationIndependence:YES];
    // It also turns canHide off; Chrome's Picture in Picture has always hidden with the app (⌘H).
    window.canHide = YES;
  }
  // Chromium makes every top-level window `.managed`, and a managed window stays off another app's
  // full-screen Space whatever else it says.
  NSWindowCollectionBehavior behavior = window.collectionBehavior;
  behavior &= ~(NSWindowCollectionBehaviorPrimary | NSWindowCollectionBehaviorFullScreenPrimary |
                NSWindowCollectionBehaviorManaged);
  behavior |= NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
  window.collectionBehavior = behavior;
  // Shown while a full-screen Space is in front, the window moves onto it once ordered again.
  if (window.isVisible) {
    [window orderFrontRegardless];
  }
}

// Drift's pages are views in its own windows on this engine: no page windows, and no extension
// windows until extensions are ported.
+ (BOOL)isPageWindow:(NSWindow*)window {
  return NO;
}

// A popup window an extension opened (windows.create type popup): Chrome's own, which stays so
// (drift_windows.mm).
+ (BOOL)isExtensionWindow:(NSWindow*)window {
  BrowserWindowInterface* browser =
      window ? GlobalBrowserCollection::GetInstance()->FindBrowserWithWindow(gfx::NativeWindow(window)) : nullptr;
  return browser && (browser->GetType() == BrowserWindowInterface::TYPE_POPUP ||
                     browser->GetType() == BrowserWindowInterface::TYPE_APP_POPUP);
}

+ (NSString*)cefVersion {
  return @"none (Chromium)";
}

@end
