// Extensions' toolbar actions on the engine (docs/chromium-engine.md, phase 4). Drift's toolbar runs
// an action with Extensions.triggerAction on the browser-level channel, as with CEF; Chrome's own
// answer needs its toolbar, so the engine answers it: Chrome's ExtensionActionRunner on the tab
// (activeTab granted, chrome.action.onClicked), and the action's popup in a window of Drift's,
// sized to the page, which Drift frames under its button (ExtensionPopupWindow).

#include "drift/browser/drift_actions.h"

#import <Cocoa/Cocoa.h>

#include <memory>
#include <string>

#include "base/functional/bind.h"
#include "base/no_destructor.h"
#include "base/strings/sys_string_conversions.h"
#include "base/task/single_thread_task_runner.h"
#include "chrome/browser/extensions/extension_action_runner.h"
#include "chrome/browser/extensions/extension_tab_util.h"
#include "chrome/browser/extensions/extension_view.h"
#include "chrome/browser/extensions/extension_view_host.h"
#include "chrome/browser/extensions/extension_view_host_factory.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/ui/browser_window/public/global_browser_collection.h"
#include "chrome/browser/ui/extensions/extension_popup_types.h"
#include "chrome/browser/ui/extensions/extension_side_panel_utils.h"
#include "content/public/browser/devtools_agent_host.h"
#include "content/public/browser/render_widget_host_view.h"
#include "content/public/browser/web_contents.h"
#include "extensions/browser/extension_action.h"
#include "extensions/browser/extension_action_manager.h"
#include "extensions/browser/extension_registry.h"
#include "chrome/browser/ui/tabs/tab_strip_model.h"
#include "drift/browser/drift_browser_window.h"
#include "drift/browser/drift_engine_profile.h"
#include "ui/gfx/native_ui_types.h"

// A borderless window that takes keys: the popup page is typed into.
@interface DriftExtensionPopupWindow : NSWindow
@end

@implementation DriftExtensionPopupWindow
- (BOOL)canBecomeKeyWindow {
  return YES;
}
- (BOOL)canBecomeMainWindow {
  return NO;
}
@end

namespace drift {

namespace {

// Chrome's bubble border round the page (ExtensionPopupWindow.bubbleInset).
constexpr CGFloat kInset = 7;

// One popup at a time, as Chrome's toolbar has it.
class Popup : public extensions::ExtensionView {
 public:
  static void Show(std::unique_ptr<extensions::ExtensionViewHost> host, NSWindow* parent, DriftBrowser* tab) {
    Current().reset();  // the last one closes
    Current() = std::unique_ptr<Popup>(new Popup(std::move(host), parent));
    Current()->tab_ = tab;
  }

  content::WebContents* contents() const { return host_->host_contents(); }
  // chrome.action.openPopup()'s answer: the host once its page has loaded, null if it closes first.
  void set_on_shown(ShowPopupCallback callback) { on_shown_ = std::move(callback); }
  DriftBrowser* tab() const { return tab_; }

  static std::unique_ptr<Popup>& Current() {
    static base::NoDestructor<std::unique_ptr<Popup>> popup;
    return *popup;
  }

  ~Popup() override {
    if (on_shown_) {
      std::move(on_shown_).Run(nullptr);
    }
    [[NSNotificationCenter defaultCenter] removeObserver:close_observer_];
    window_.contentView = nil;
    [window_ orderOut:nil];
    if (window_.parentWindow) {
      [window_.parentWindow removeChildWindow:window_];
    }
    host_->set_view(nullptr);
  }

  // ExtensionView:
  gfx::NativeView GetNativeView() override { return host_->host_contents()->GetNativeView(); }

  void ResizeDueToAutoResize(content::WebContents*, const gfx::Size& size) override {
    // Grows and shrinks from its top edge, where Drift anchors it.
    NSRect frame = window_.frame;
    CGFloat top = NSMaxY(frame);
    frame.size = NSMakeSize(size.width() + 2 * kInset, size.height() + 2 * kInset);
    frame.origin.y = top - frame.size.height;
    [window_ setFrame:frame display:YES];
    if (!shown_) {
      shown_ = true;
      window_.alphaValue = 1;
    }
  }

  void RenderFrameCreated(content::RenderFrameHost*) override { SizeFromPage(); }

  bool HandleKeyboardEvent(content::WebContents*, const input::NativeWebKeyboardEvent&) override { return false; }

  // The page's render view exists by now for certain: it reports its size from here on. One that
  // never reports (an empty page) shows at its size so far.
  void OnLoaded() override {
    SizeFromPage();
    if (on_shown_) {
      std::move(on_shown_).Run(host_.get());
    }
    base::SingleThreadTaskRunner::GetCurrentDefault()->PostDelayedTask(
        FROM_HERE, base::BindOnce([] {
          if (Popup* popup = Current().get(); popup && !popup->shown_) {
            popup->shown_ = true;
            popup->window_.alphaValue = 1;
          }
        }),
        base::Milliseconds(500));
  }

  void SizeFromPage() {
    if (content::RenderWidgetHostView* view = host_->host_contents()->GetRenderWidgetHostView()) {
      view->EnableAutoResize(extensions::kExtensionPopupMinSize, extensions::kExtensionPopupMaxSize);
    }
  }

 private:
  Popup(std::unique_ptr<extensions::ExtensionViewHost> host, NSWindow* parent) : host_(std::move(host)) {
    host_->set_view(this);
    // window.close() in the popup, or the extension going away.
    host_->SetCloseHandler(base::BindOnce([](extensions::ExtensionHost*) {
      base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(FROM_HERE, base::BindOnce([] { Current().reset(); }));
    }));
    window_ = [[DriftExtensionPopupWindow alloc] initWithContentRect:NSMakeRect(0, 0, extensions::kExtensionPopupMinSize.width(),
                                                                               extensions::kExtensionPopupMinSize.height())
                                                           styleMask:NSWindowStyleMaskBorderless
                                                             backing:NSBackingStoreBuffered
                                                               defer:NO];
    window_.releasedWhenClosed = NO;
    window_.identifier = kExtensionPopupWindowIdentifier;
    // Unseen until the page has its size (Drift waits for that too).
    window_.alphaValue = 0;
    // Chrome's bubble keeps a clear margin round the page, which Drift's frame allows for.
    window_.opaque = NO;
    window_.backgroundColor = NSColor.clearColor;
    NSView* page = GetNativeView().GetNativeNSView();
    page.frame = NSInsetRect(window_.contentView.bounds, kInset, kInset);
    page.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [window_.contentView addSubview:page];
    // Placed by the Drift window it belongs to; Drift's ExtensionPopupWindow frames it.
    NSRect p = parent.frame;
    [window_ setFrameTopLeftPoint:NSMakePoint(NSMaxX(p) - extensions::kExtensionPopupMinSize.width() - 12, NSMaxY(p) - 60)];
    [parent addChildWindow:window_ ordered:NSWindowAbove];
    [window_ orderFront:nil];
    // Drift closes it (dismiss): the host goes with it.
    close_observer_ = [[NSNotificationCenter defaultCenter]
        addObserverForName:NSWindowWillCloseNotification
                    object:window_
                     queue:nil
                usingBlock:^(NSNotification*) {
                  base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(FROM_HERE,
                                                                              base::BindOnce([] { Current().reset(); }));
                }];
    host_->CreateRendererSoon();
  }

  std::unique_ptr<extensions::ExtensionViewHost> host_;
  NSWindow* __strong window_ = nil;
  id __strong close_observer_ = nil;
  bool shown_ = false;
  __weak DriftBrowser* tab_ = nil;
  ShowPopupCallback on_shown_;
};

// chrome.action.openPopup() in a Drift window (patches/0017): the popup over its active tab.
bool OpenPopupForAPI(BrowserWindowInterface& browser, const extensions::Extension& extension, ShowPopupCallback callback) {
  if (!DriftBrowserWindow::IsDriftWindow(browser.GetWindow())) {
    return false;
  }
  content::WebContents* contents = browser.GetTabStripModel()->GetActiveWebContents();
  Profile* profile = browser.GetProfile();
  extensions::ExtensionAction* action = extensions::ExtensionActionManager::Get(profile)->GetExtensionAction(extension);
  GURL url = action && contents ? action->GetPopupUrl(extensions::ExtensionTabUtil::GetTabId(contents)) : GURL();
  NSWindow* window = contents ? contents->GetTopLevelNativeWindow().GetNativeNSWindow() : nil;
  if (!url.is_valid() || !window) {
    return false;
  }
  Popup::Show(extensions::ExtensionViewHostFactory::CreatePopupHost(extension, url, &browser), window,
              BrowserForContents(contents));
  Popup::Current()->set_on_shown(std::move(callback));
  return true;
}

NSString* Error(const std::string& message) {
  return [NSString stringWithFormat:@"{\"code\":-32000,\"message\":\"%s\"}", message.c_str()];
}

}  // namespace

NSString* const kExtensionPopupWindowIdentifier = @"DriftExtensionPopup";

void TriggerAction(NSString* params, void (^completion)(NSString* _Nullable, NSString* _Nullable)) {
  NSDictionary* p = [NSJSONSerialization JSONObjectWithData:[params dataUsingEncoding:NSUTF8StringEncoding]
                                                    options:0
                                                      error:nil];
  NSString* extension_id = [p isKindOfClass:NSDictionary.class] ? p[@"id"] : nil;
  NSString* target_id = [p isKindOfClass:NSDictionary.class] ? p[@"targetId"] : nil;
  if (![extension_id isKindOfClass:NSString.class] || ![target_id isKindOfClass:NSString.class]) {
    completion(nil, Error("Invalid parameters"));
    return;
  }
  scoped_refptr<content::DevToolsAgentHost> target =
      content::DevToolsAgentHost::GetForId(base::SysNSStringToUTF8(target_id));
  content::WebContents* contents = target ? target->GetWebContents() : nullptr;
  if (!contents) {
    completion(nil, Error("No tab with given id"));
    return;
  }
  Profile* profile = Profile::FromBrowserContext(contents->GetBrowserContext());
  const extensions::Extension* extension = extensions::ExtensionRegistry::Get(profile)->enabled_extensions().GetByID(
      base::SysNSStringToUTF8(extension_id));
  if (!extension) {
    completion(nil, Error("No enabled extension with id " + base::SysNSStringToUTF8(extension_id)));
    return;
  }
  extensions::ExtensionActionRunner* runner = extensions::ExtensionActionRunner::GetForWebContents(contents);
  BrowserWindowInterface* browser = GlobalBrowserCollection::GetInstance()->FindBrowserWithTab(contents);
  if (!runner || !browser) {
    completion(nil, Error("The tab isn't in a Drift window yet"));
    return;
  }
  extensions::ExtensionAction::ShowAction action = runner->RunAction(extension, /*grant_tab_permissions=*/true);
  if (action == extensions::ExtensionAction::ShowAction::kShowPopup) {
    extensions::ExtensionAction* extension_action =
        extensions::ExtensionActionManager::Get(profile)->GetExtensionAction(*extension);
    GURL url = extension_action ? extension_action->GetPopupUrl(extensions::ExtensionTabUtil::GetTabId(contents)) : GURL();
    NSWindow* window = contents->GetTopLevelNativeWindow().GetNativeNSWindow();
    if (url.is_valid() && window) {
      Popup::Show(extensions::ExtensionViewHostFactory::CreatePopupHost(*extension, url, browser), window,
                  BrowserForContents(contents));
    }
  }
  // As Chrome's toolbar does: a side panel action toggles its panel (Drift's, patches/0016).
  if (action == extensions::ExtensionAction::ShowAction::kToggleSidePanel) {
    extensions::side_panel_util::ToggleExtensionSidePanel(browser, extension->id());
  }
  completion(@"{}", nil);
}

DriftBrowser* TabForPopup(content::WebContents* contents) {
  Popup* popup = Popup::Current().get();
  return popup && popup->contents() == contents ? popup->tab() : nil;
}

void WatchOpenPopup() {
  SetDriftOpenPopupHandler(&OpenPopupForAPI);
}

void ClosePopup() {
  SetDriftOpenPopupHandler(nullptr);
  Popup::Current().reset();
}

}  // namespace drift
