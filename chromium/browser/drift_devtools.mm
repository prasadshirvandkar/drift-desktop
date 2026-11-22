// DevTools on the engine: a page's inspector (Chrome's DevToolsWindow, undocked in a window of its
// own until Drift docks it in its card), the browser-level protocol channel Drift drives extensions'
// toolbar buttons through (CEF's private pipe), and the few of Chrome's commands that run without
// a Chrome window.

#import "drift/engine/DriftCEF.h"

#include <memory>
#include <set>
#include <string>

#include "base/containers/span.h"
#include "base/no_destructor.h"
#include "base/strings/sys_string_conversions.h"
#include "base/strings/utf_string_conversions.h"
#include "chrome/browser/devtools/devtools_toggle_action.h"
#include "chrome/browser/devtools/devtools_window.h"
#include "chrome/browser/media/router/media_router_feature.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/app/chrome_command_ids.h"
#include "chrome/browser/ui/browser_commands.h"
#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "components/media_router/browser/media_router_dialog_controller.h"
#include "components/media_router/browser/media_router_metrics.h"
#include "components/tabs/public/tab_interface.h"
#include "content/public/browser/devtools_agent_host.h"
#include "content/public/browser/devtools_agent_host_client.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "content/public/browser/web_contents_observer.h"
#include "drift/browser/drift_actions.h"
#include "drift/browser/drift_devtools_frontend.h"
#include "drift/browser/drift_devtools_events.h"
#include "drift/browser/drift_extension_events.h"
#include "drift/browser/drift_engine_profile.h"
#include "ui/gfx/native_ui_types.h"

// The class's methods are spread over the engine's files by design.
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-property-implementation"
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"

@interface DriftBrowser (DriftEngineDevToolsAccess)
- (content::WebContents*)webContents;
@end

namespace {

// The frontend page of `inspected`'s DevTools, while they are open.
content::WebContents* Frontend(content::WebContents* inspected) {
  // Docked in Drift's card (drift_devtools_frontend.mm), else Chrome's DevToolsWindow.
  if (content::WebContents* docked = drift::DockedDevToolsContents(inspected)) {
    return docked;
  }
  DevToolsWindow* window = inspected ? DevToolsWindow::GetInstanceForInspectedWebContents(inspected) : nullptr;
  if (!window) {
    return nullptr;
  }
  // Every page has an agent host here, the frontend's own included (DevTools can inspect DevTools).
  for (const scoped_refptr<content::DevToolsAgentHost>& host : content::DevToolsAgentHost::GetAll()) {
    content::WebContents* contents = host->GetWebContents();
    if (contents && DevToolsWindow::AsDevToolsWindow(contents) == window) {
      return contents;
    }
  }
  return nullptr;
}

// Tells the page's delegate when its DevTools close (-browserDidCloseDevTools:). Deletes itself.
class FrontendWatcher : public content::WebContentsObserver {
 public:
  static void Watch(content::WebContents* frontend, DriftBrowser* browser) {
    if (!frontend || Watched().count(frontend)) {
      return;
    }
    Watched().insert(frontend);
    new FrontendWatcher(frontend, browser);
  }

 private:
  FrontendWatcher(content::WebContents* frontend, DriftBrowser* browser)
      : content::WebContentsObserver(frontend), browser_(browser) {}

  static std::set<content::WebContents*>& Watched() {
    static base::NoDestructor<std::set<content::WebContents*>> watched;
    return *watched;
  }

  void WebContentsDestroyed() override {
    Watched().erase(web_contents());
    DriftBrowser* browser = browser_;
    dispatch_async(dispatch_get_main_queue(), ^{
      if (browser && !browser.isClosed) {
        [browser.delegate browserDidCloseDevTools:browser];
      }
    });
    delete this;
  }

  __weak DriftBrowser* browser_;
};

// What -devToolsAction asks of the frontend, as Chrome's DevToolsWindow::DoAction calls it.
NSString* FrontendCall(NSString* action) {
  if ([action isEqualToString:@"inspect"]) {
    return @"enterInspectElementMode()";
  }
  if ([@[ @"console", @"network", @"elements" ] containsObject:action]) {
    return [NSString stringWithFormat:@"showPanel('%@')", action];
  }
  return nil;
}

// Runs `call` on the frontend's DevToolsAPI once it has loaded. The frontend reports itself loaded
// to Chrome only (loadCompleted), so a frontend that has just finished loading gets a second to set
// its panels up first.
void RunFrontendCall(base::WeakPtr<content::WebContents> frontend, NSString* call, int attempt) {
  if (!frontend || attempt > 100) {
    return;
  }
  if (frontend->IsLoading() || !frontend->GetPrimaryMainFrame()->IsRenderFrameLive()) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
      RunFrontendCall(frontend, call, attempt + 1);
    });
    return;
  }
  NSString* js = [NSString stringWithFormat:@"(function(){var n=0;function run(){var a=window.DevToolsAPI;"
                                            "if(a&&window.InspectorFrontendAPI&&(document.readyState==='complete'||n>30))"
                                            "{setTimeout(function(){a.%@;},%d);return;}if(++n<60)setTimeout(run,100);}run();})();",
                                           call, attempt ? 1000 : 0];
  frontend->GetPrimaryMainFrame()->ExecuteJavaScript(base::SysNSStringToUTF16(js), base::NullCallback());
}

// The browser target's protocol session: Target.*, Extensions.*, SystemInfo.*, as CEF's
// --remote-debugging-pipe carried them. Trusted, as the pipe's client is.
class BrowserChannel : public content::DevToolsAgentHostClient {
 public:
  static BrowserChannel& Get() {
    static base::NoDestructor<BrowserChannel> channel;
    return *channel;
  }

  void Send(NSString* method, NSString* params, NSString* sessionID, void (^completion)(NSString*, NSString*)) {
    if (!host_) {
      host_ = content::DevToolsAgentHost::CreateForBrowser(nullptr,
                                                          content::DevToolsAgentHost::CreateServerSocketCallback());
      host_->AttachClient(this);
      pending_ = [NSMutableDictionary dictionary];
    }
    int messageID = ++next_id_;
    pending_[@(messageID)] = [completion copy];
    NSString* session = sessionID.length ? [NSString stringWithFormat:@",\"sessionId\":\"%@\"", sessionID] : @"";
    NSString* message = [NSString stringWithFormat:@"{\"id\":%d,\"method\":\"%@\",\"params\":%@%@}", messageID, method,
                                                   params.length ? params : @"{}", session];
    host_->DispatchProtocolMessage(this, base::as_byte_span(base::SysNSStringToUTF8(message)));
  }

  void SetEventHandler(void (^handler)(NSString*, NSString*, NSString*)) { event_handler_ = [handler copy]; }

  // An event of the engine's own, as Chrome's go: on the main queue, after the current call.
  void Emit(NSString* method, NSDictionary* params) {
    void (^handler)(NSString*, NSString*, NSString*) = event_handler_;
    NSData* json = params ? [NSJSONSerialization dataWithJSONObject:params options:0 error:nil] : nil;
    if (!handler || !json) {
      return;
    }
    NSString* body = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
    dispatch_async(dispatch_get_main_queue(), ^{
      handler(method, body, nil);
    });
  }

  // DevToolsAgentHostClient:
  void DispatchProtocolMessage(content::DevToolsAgentHost*, base::span<const uint8_t> bytes) override {
    NSData* data = [NSData dataWithBytes:bytes.data() length:bytes.size()];
    NSDictionary* message = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![message isKindOfClass:NSDictionary.class]) {
      return;
    }
    NSString* (^encode)(id) = ^NSString*(id value) {
      if (!value) {
        return @"{}";
      }
      // As CEF's pipe handed it over: NSJSONSerialization's own form ("/" as "\/").
      NSData* json = [NSJSONSerialization dataWithJSONObject:value options:0 error:nil];
      return json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : @"{}";
    };
    NSNumber* messageID = [message[@"id"] isKindOfClass:NSNumber.class] ? message[@"id"] : nil;
    if (!messageID) {
      NSString* method = message[@"method"];
      void (^handler)(NSString*, NSString*, NSString*) = event_handler_;
      if (handler && [method isKindOfClass:NSString.class]) {
        NSString* params = encode(message[@"params"]);
        NSString* session = [message[@"sessionId"] isKindOfClass:NSString.class] ? message[@"sessionId"] : nil;
        // The pipe delivered on the main queue, after the call that caused the event returned.
        dispatch_async(dispatch_get_main_queue(), ^{
          handler(method, params, session);
        });
      }
      return;
    }
    void (^done)(NSString*, NSString*) = pending_[messageID];
    [pending_ removeObjectForKey:messageID];
    if (!done) {
      return;
    }
    NSString* result = message[@"error"] ? nil : encode(message[@"result"]);
    NSString* error = message[@"error"] ? encode(message[@"error"]) : nil;
    dispatch_async(dispatch_get_main_queue(), ^{
      done(result, error);
    });
  }
  void AgentHostClosed(content::DevToolsAgentHost*) override {
    host_ = nullptr;
    NSDictionary* pending = pending_;
    pending_ = [NSMutableDictionary dictionary];
    for (NSNumber* key in pending) {
      void (^done)(NSString*, NSString*) = pending[key];
      done(nil, @"DevTools session closed");
    }
  }
  bool IsTrusted() override { return true; }
  bool MayReadLocalFiles() override { return true; }
  bool MayWriteLocalFiles() override { return true; }
  bool AllowUnsafeOperations() override { return true; }

 private:
  friend class base::NoDestructor<BrowserChannel>;
  BrowserChannel() = default;
  ~BrowserChannel() override = default;

  scoped_refptr<content::DevToolsAgentHost> host_;
  NSMutableDictionary<NSNumber*, void (^)(NSString*, NSString*)>* __strong pending_;
  void (^__strong event_handler_)(NSString*, NSString*, NSString*);
  int next_id_ = 0;
};

}  // namespace

namespace drift {
void EmitBrowserEvent(NSString* method, NSDictionary* params) {
  BrowserChannel::Get().Emit(method, params);
}
}  // namespace drift

@interface DriftBrowser (DriftEngineDevTools)
@end

@implementation DriftBrowser (DriftEngineDevTools)

- (BOOL)hasDevTools {
  content::WebContents* contents = [self webContents];
  return contents &&
         (drift::DockedDevToolsContents(contents) || DevToolsWindow::GetInstanceForInspectedWebContents(contents));
}

- (NSWindow*)devToolsWindow {
  if (NSWindow* docked = drift::DockedDevToolsWindow([self webContents])) {
    return docked;
  }
  content::WebContents* frontend = Frontend([self webContents]);
  return frontend ? frontend->GetTopLevelNativeWindow().GetNativeNSWindow() : nil;
}

- (void)showDevToolsInspectingPoint:(NSPoint)point {
  content::WebContents* contents = [self webContents];
  if (!contents) {
    return;
  }
  BOOL open = [self hasDevTools];
  // Drift gives a dock beside the page (its card): Drift's own frontend there, as CEF's Alloy
  // pages had it. Otherwise Chrome's DevTools window.
  BOOL docked = drift::DockedDevToolsContents(contents) != nullptr;
  if (!open && [self.delegate respondsToSelector:@selector(devToolsHostViewForBrowser:)]) {
    if (NSView* host = [self.delegate devToolsHostViewForBrowser:self]) {
      docked = drift::OpenDockedDevTools(self, contents, host);
    }
  }
  if (docked) {
    if (!NSEqualPoints(point, NSZeroPoint)) {
      content::DevToolsAgentHost::GetOrCreateFor(contents)->InspectElement(contents->GetPrimaryMainFrame(),
                                                                           (int)point.x, (int)point.y);
    }
    [drift::DockedDevToolsWindow(contents) makeKeyWindow];
  } else if (!NSEqualPoints(point, NSZeroPoint)) {
    DevToolsWindow::InspectElement(contents->GetPrimaryMainFrame(), (int)point.x, (int)point.y);
  } else {
    DevToolsWindow::OpenDevToolsWindow(contents, DevToolsToggleAction::Show(),
                                       DevToolsOpenedByAction::kMainMenuOrMainShortcut);
  }
  if (!docked) {
    FrontendWatcher::Watch(Frontend(contents), self);
  }
  // A frontend that was already up takes the action at once; a new one once it has loaded.
  [self runDevToolsActionWaiting:!open];
}

- (void)showDevTools {
  [self showDevToolsInspectingPoint:NSZeroPoint];
}

- (void)applyDevToolsAction {
  [self runDevToolsActionWaiting:NO];
}

- (void)runDevToolsActionWaiting:(BOOL)justOpened {
  NSString* call = FrontendCall(self.devToolsAction);
  content::WebContents* frontend = Frontend([self webContents]);
  if (!frontend) {
    return;
  }
  self.devToolsAction = nil;
  if (call) {
    RunFrontendCall(frontend->GetWeakPtr(), call, justOpened ? 1 : 0);
  }
}

- (void)closeDevTools {
  if (drift::DockedDevToolsContents([self webContents])) {
    drift::CloseDockedDevTools([self webContents]);
    return;
  }
  if (content::WebContents* frontend = Frontend([self webContents])) {
    frontend->ClosePage();
  }
}

- (void)executeJavaScript:(NSString*)script inDevTools:(BOOL)inDevTools {
  if (!inDevTools) {
    [self executeJavaScript:script];
    return;
  }
  content::WebContents* frontend = Frontend([self webContents]);
  if (frontend && frontend->GetPrimaryMainFrame()->IsRenderFrameLive()) {
    frontend->GetPrimaryMainFrame()->ExecuteJavaScript(base::SysNSStringToUTF16(script), base::NullCallback());
  }
}

// Chrome's commands Drift's menus offer, where they run without a Chrome window: Cast… shows its
// dialog over the page, the Task Manager its own window.
- (BOOL)runChromeCommand:(NSString*)name {
  content::WebContents* contents = [self webContents];
  if (!contents) {
    return NO;
  }
  if ([name isEqualToString:@"IDC_TASK_MANAGER"]) {
    if (!chrome::CanOpenTaskManager()) {
      return NO;
    }
    chrome::OpenTaskManager(nullptr);
    return YES;
  }
  if ([name isEqualToString:@"IDC_ROUTE_MEDIA"]) {
    if (!media_router::MediaRouterEnabled(contents->GetBrowserContext())) {
      return NO;
    }
    auto* controller = media_router::MediaRouterDialogController::GetOrCreateForWebContents(contents);
    if (!controller) {
      return NO;
    }
    controller->ShowMediaRouterDialog(media_router::MediaRouterDialogActivationLocation::APP_MENU);
    return YES;
  }
  // Chrome's commands that reach for the window's side panel, on the Browser holding the page
  // (drift_side_panel_ui.mm answers them): Chrome's own panels aren't Drift's, so they do nothing.
  static constexpr struct {
    const char* name;
    int command;
  } kPanelCommands[] = {
      {"IDC_SHOW_BOOKMARK_SIDE_PANEL", IDC_SHOW_BOOKMARK_SIDE_PANEL},
      {"IDC_SHOW_HISTORY_CLUSTERS_SIDE_PANEL", IDC_SHOW_HISTORY_CLUSTERS_SIDE_PANEL},
      {"IDC_SHOW_TABS_FROM_OTHER_DEVICES_SIDE_PANEL", IDC_SHOW_TABS_FROM_OTHER_DEVICES_SIDE_PANEL},
      {"IDC_SHOW_COMMENTS_SIDE_PANEL", IDC_SHOW_COMMENTS_SIDE_PANEL},
      {"IDC_READING_LIST_MENU_SHOW_UI", IDC_READING_LIST_MENU_SHOW_UI},
      {"IDC_READING_LIST_MENU_ADD_TAB", IDC_READING_LIST_MENU_ADD_TAB},
  };
  for (const auto& entry : kPanelCommands) {
    if ([name isEqualToString:@(entry.name)]) {
      tabs::TabInterface* tab = tabs::TabInterface::MaybeGetFromContents(contents);
      BrowserWindowInterface* browser = tab ? tab->GetBrowserWindowInterface() : nullptr;
      return browser && chrome::ExecuteCommand(browser, entry.command);
    }
  }
  return NO;
}

@end

@interface DriftCEFRuntime (DriftEngineDevTools)
@end

@implementation DriftCEFRuntime (DriftEngineDevTools)

// The browser target is there once the profile is: Drift asks before its first call.
+ (BOOL)hasBrowserDevTools {
  return drift::EngineProfile(false) != nullptr;
}

+ (void)sendBrowserDevToolsMethod:(NSString*)method
                           params:(NSString*)params
                       completion:(void (^)(NSString* _Nullable, NSString* _Nullable))completion {
  [self sendBrowserDevToolsMethod:method params:params sessionID:nil completion:completion];
}

+ (void)sendBrowserDevToolsMethod:(NSString*)method
                           params:(NSString*)params
                        sessionID:(NSString*)sessionID
                       completion:(void (^)(NSString* _Nullable, NSString* _Nullable))completion {
  if (!drift::EngineProfile(false)) {
    completion(nil, @"no DevTools session yet");
    return;
  }
  // Extensions' live actions and side panel requests (drift_extension_events.mm), as CEF's patch
  // added them to Chrome's Extensions domain.
  if (!sessionID.length && [method isEqualToString:@"Extensions.setActionUpdatesEnabled"]) {
    NSDictionary* p = [NSJSONSerialization JSONObjectWithData:[params dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    drift::SetActionUpdatesEnabled([p isKindOfClass:NSDictionary.class] && [p[@"enabled"] boolValue]);
    void (^done)(NSString*, NSString*) = [completion copy];
    dispatch_async(dispatch_get_main_queue(), ^{
      done(@"{}", nil);
    });
    return;
  }
  // Chrome's own answer needs its toolbar; the engine runs the action (drift_actions.mm).
  if (!sessionID.length && [method isEqualToString:@"Extensions.triggerAction"]) {
    void (^done)(NSString*, NSString*) = [completion copy];
    drift::TriggerAction(params, ^(NSString* result, NSString* error) {
      dispatch_async(dispatch_get_main_queue(), ^{
        done(result, error);
      });
    });
    return;
  }
  BrowserChannel::Get().Send(method, params, sessionID, completion);
}

+ (void)setBrowserDevToolsEventHandler:(void (^)(NSString*, NSString*, NSString* _Nullable))handler {
  BrowserChannel::Get().SetEventHandler(handler);
}

@end
