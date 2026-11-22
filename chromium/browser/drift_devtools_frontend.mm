// A tab's DevTools docked in Drift's card (docs/chromium-engine.md, phase 4b), as CEF's Alloy pages
// had them: Drift's own frontend page (Chrome's DevTools app on Chrome's DevToolsUIBindings,
// attached to the tab) in a borderless window of the engine's, which Drift attaches over the dock
// area beside the page (devToolsHostViewForBrowser:, browser:didCreateDevToolsView:). Chrome's
// DevToolsWindow, which only comes in a Chrome window, stays for pages Drift gives no dock
// (drift_devtools.mm).

#include "drift/browser/drift_devtools_frontend.h"

#include <map>
#include <memory>
#include <string>

#include "base/no_destructor.h"
#include "base/strings/sys_string_conversions.h"
#include "base/strings/utf_string_conversions.h"
#include "base/task/single_thread_task_runner.h"
#include "chrome/browser/devtools/devtools_ui_bindings.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/ui/webui/devtools/devtools_ui.h"
#include "components/input/native_web_keyboard_event.h"
#include "content/public/browser/devtools_agent_host.h"
#include "content/public/browser/keyboard_event_processing_result.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "content/public/browser/web_contents_delegate.h"
#include "content/public/browser/web_contents_observer.h"
#include "third_party/blink/public/mojom/devtools/console_message.mojom.h"
#include "ui/base/page_transition_types.h"
#include "url/gurl.h"

// The frontend's window: borderless, and takes keys (DevTools is typed into).
@interface DriftDevToolsFrontendWindow : NSWindow
@end

@implementation DriftDevToolsFrontendWindow
- (BOOL)canBecomeKeyWindow {
  return YES;
}
- (BOOL)canBecomeMainWindow {
  return NO;
}
@end

namespace drift {

namespace {

constexpr char kFrontendURL[] = "devtools://devtools/bundled/devtools_app.html";

// CEF's hooks for its docked (Alloy) frontend, as DriftCEF.mm ran them: a close button in the
// frontend's tab bar (the dock has no title bar), closeWindow, and the panel shown, so Console
// and Network can tell a switch from a close (GitHub #138). They report through the console.
// Chromium 158's tab bar puts the selected tab in as a new element, after the class changes: the
// panel is read once the bar has settled, and insertions count.
constexpr char kHooks[] =
    "(function(){var h=window.InspectorFrontendHost;if(!h||h.__drift)return;h.__drift=1;"
    "function find(root,sel){var r=root.querySelector(sel);if(r)return r;var all=root.querySelectorAll('*');"
    "for(var i=0;i<all.length;i++){if(all[i].shadowRoot){var f=find(all[i].shadowRoot,sel);if(f)return f;}}return null;}"
    "function make(){var b=document.createElement('button');b.id='drift-close';b.title='Close DevTools';b.setAttribute('aria-label','Close DevTools');"
    "b.style.cssText='all:unset;box-sizing:border-box;cursor:pointer;width:26px;height:26px;margin:0 2px;display:inline-flex;align-items:center;justify-content:center;border-radius:4px;color:var(--icon-default,#9aa0a6)';"
    "b.innerHTML='<svg width=\"14\" height=\"14\" viewBox=\"0 0 14 14\"><path d=\"M2 2l10 10M12 2L2 12\" stroke=\"currentColor\" stroke-width=\"1.6\" stroke-linecap=\"round\" fill=\"none\"/></svg>';"
    "b.onmouseenter=function(){b.style.background='var(--sys-color-state-hover-on-subtle,rgba(128,128,128,.25))';};"
    "b.onmouseleave=function(){b.style.background='';};b.onclick=function(){console.log('__cra_devtools_close');};return b;}"
    "var timer=null;"
    "function installClose(){if(timer)return;var n=0;timer=setInterval(function(){"
    "if(find(document,'#drift-close')){clearInterval(timer);timer=null;return;}"
    "var bar=find(document,'.tabbed-pane-right-toolbar');"
    "if(bar&&bar.parentNode){var b=make();b.style.alignSelf='center';b.style.margin='0 4px 0 2px';b.style.order='9999';bar.parentNode.appendChild(b);clearInterval(timer);timer=null;return;}"
    "if(++n>60){clearInterval(timer);timer=null;var f=make();f.style.position='fixed';f.style.top='1px';f.style.right='4px';f.style.zIndex='2147483647';document.body.appendChild(f);}},150);}"
    "function removeClose(){if(timer){clearInterval(timer);timer=null;}var b=find(document,'#drift-close');if(b)b.remove();}"
    "h.closeWindow=function(){console.log('__cra_devtools_close');};"
    // Chrome asks the frontend for a panel or the element picker once it reports loadCompleted
    // (DevToolsWindow::DoAction); -runDevToolsAction queues on __craRun until then.
    "var lc=h.loadCompleted;h.loadCompleted=function(){var r=lc&&lc.apply(h,arguments);h.__craLoaded=1;"
    "var q=h.__craRun||[];h.__craRun=[];q.forEach(function(f){f();});return r;};"
    // The panel on show, so Console and Network can tell a switch from a close (GitHub #138):
    // the main tab bar is the one with Elements; its selected tab is #tab-<panel>.
    "(function(){var now=null,n=0,w=setInterval(function(){var e=find(document,'#tab-elements'),tabs=e&&e.parentNode;"
    "if(tabs){clearInterval(w);var report=function(){var t=tabs.querySelector('.tabbed-pane-header-tab.selected');"
    "var p=t&&t.id.indexOf('tab-')==0?t.id.slice(4):null;if(p&&p!==now){now=p;console.log('__cra_devtools_panel:'+p);}};"
    "report();var later=0;new MutationObserver(function(){clearTimeout(later);later=setTimeout(report,50);})"
    ".observe(tabs,{attributes:true,childList:true,subtree:true,attributeFilter:['class']});return;}"
    "if(++n>200)clearInterval(w);},150);})();"
    "if(!/[?&]can_dock=/.test(location.search)){installClose();return;}"
    "var sent=false;"
    "h.setInspectedPageBounds=function(b){sent=true;try{console.log('__cra_devtools_bounds:'+JSON.stringify({x:b.x,y:b.y,width:b.width,height:b.height}));}catch(e){}};"
    // Chrome never hears about docking: the shell owns the layout. The frontend only
    // needs its acknowledgement (DockController waits for it before relayout). Docked, the
    // frontend shows its own close button; undocked, the window's title bar has one.
    "h.setIsDocked=function(d,cb){console.log('__cra_devtools_docked:'+(d?1:0));removeClose();"
    "if(cb)setTimeout(function(){cb();},0);};"
    // Docked frontends re-send the placeholder on resize; an undocked one stays silent.
    "window.dispatchEvent(new Event('resize'));"
    "requestAnimationFrame(function(){requestAnimationFrame(function(){setTimeout(function(){if(!sent)console.log('__cra_devtools_docked:0');},80);});});"
    "})();";
constexpr char kCloseMessage[] = "__cra_devtools_close";
constexpr char kPanelMessage[] = "__cra_devtools_panel:";

class Frontend;

std::map<content::WebContents*, std::unique_ptr<Frontend>>& Frontends() {
  static base::NoDestructor<std::map<content::WebContents*, std::unique_ptr<Frontend>>> frontends;
  return *frontends;
}

// The bindings own their delegate: this one, which forwards to the frontend while it's there.
class BindingsDelegate : public DevToolsUIBindings::Delegate {
 public:
  explicit BindingsDelegate(Frontend* frontend) : frontend_(frontend) {}
  void Forget() { frontend_ = nullptr; }

  content::WebContents* GetInspectedWebContents() override;
  void ActivateWindow() override;
  void CloseWindow() override;
  void Inspect(scoped_refptr<content::DevToolsAgentHost>) override {}
  void SetInspectedPageBounds(const gfx::Rect&) override {}
  void InspectElementCompleted() override {}
  void SetIsDocked(bool) override {}
  void OpenInNewTab(const std::string& url) override;
  void OpenSearchResultsInNewTab(const std::string&) override {}
  void SetWhitelistedShortcuts(const std::string&) override {}
  void SetEyeDropperActive(bool) override {}
  void OpenNodeFrontend() override {}
  void InspectedContentsClosing() override { CloseWindow(); }
  void OnLoadCompleted() override;
  void ReadyForTest() override {}
  void ConnectionReady() override {}
  void SetOpenNewWindowForPopups(bool) override {}
  infobars::ContentInfoBarManager* GetInfoBarManager() override { return nullptr; }
  void RenderProcessGone(bool) override { CloseWindow(); }
  void ShowCertificateViewer(const std::string&) override {}
  int GetDockStateForLogging() override { return 0; }
  int GetOpenedByForLogging() override { return 0; }
  int GetClosedByForLogging() override { return 0; }

 private:
  raw_ptr<Frontend> frontend_;
};

class Frontend : public content::WebContentsDelegate,
                 public content::WebContentsObserver {
 public:
  Frontend(DriftBrowser* page, content::WebContents* inspected, NSView* host)
      : content::WebContentsObserver(inspected), page_(page), inspected_(inspected) {
    Profile* profile = Profile::FromBrowserContext(inspected->GetBrowserContext());
    frontend_ = content::WebContents::Create(content::WebContents::CreateParams(profile));
    frontend_->SetDelegate(this);
    GURL url(std::string(kFrontendURL) + "?remoteBase=" + DevToolsUI::GetRemoteBaseURL().spec() + "&targetType=tab");
    frontend_->GetController().LoadURL(url, content::Referrer(), ui::PAGE_TRANSITION_AUTO_TOPLEVEL, std::string());
    bindings_ = DevToolsUIBindings::ForWebContents(frontend_.get());
    if (bindings_) {
      auto delegate = std::make_unique<BindingsDelegate>(this);
      bindings_delegate_ = delegate.get();
      bindings_->SetDelegate(delegate.release());
      bindings_->AttachTo(content::DevToolsAgentHost::GetOrCreateForTab(inspected));
    }
    NSRect frame = host.window ? [host.window convertRectToScreen:[host convertRect:host.bounds toView:nil]]
                               : NSMakeRect(0, 0, 600, 600);
    window_ = [[DriftDevToolsFrontendWindow alloc] initWithContentRect:frame
                                                             styleMask:NSWindowStyleMaskBorderless
                                                               backing:NSBackingStoreBuffered
                                                                 defer:NO];
    window_.releasedWhenClosed = NO;
    NSView* view = frontend_->GetNativeView().GetNativeNSView();
    view.frame = window_.contentView.bounds;
    view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [window_.contentView addSubview:view];
  }

  ~Frontend() override {
    if (bindings_delegate_) {
      bindings_delegate_->Forget();
    }
    [window_.parentWindow removeChildWindow:window_];
    [window_ orderOut:nil];
    window_.contentView = nil;
  }

  bool ok() const { return bindings_ != nullptr; }
  content::WebContents* contents() { return frontend_.get(); }
  NSWindow* window() { return window_; }
  NSView* view() { return frontend_->GetNativeView().GetNativeNSView(); }

  // Goes (later: not inside Chrome's own call), telling Drift.
  void Close() {
    if (closing_) {
      return;
    }
    closing_ = true;
    content::WebContents* key = inspected_;
    DriftBrowser* page = page_;
    base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(FROM_HERE, base::BindOnce(
                                                                               [](content::WebContents* key, DriftBrowser* page) {
                                                                                 Frontends().erase(key);
                                                                                 if ([page.delegate respondsToSelector:@selector(browserDidCloseDevTools:)]) {
                                                                                   [page.delegate browserDidCloseDevTools:page];
                                                                                 }
                                                                               },
                                                                               key, page));
  }

  content::WebContents* inspected() { return inspected_; }
  void Activate() { [window_ makeKeyWindow]; }
  void InjectHooks() {
    frontend_->GetPrimaryMainFrame()->ExecuteJavaScript(base::UTF8ToUTF16(std::string(kHooks)), base::NullCallback());
  }
  void OpenInNewTab(const std::string& url) {
    DriftBrowser* page = page_;
    NSString* address = base::SysUTF8ToNSString(url);
    dispatch_async(dispatch_get_main_queue(), ^{
      [page.delegate browser:page requestsNewTabWithURL:address inBackground:NO];
    });
  }

  // WebContentsDelegate (the frontend): Drift's shortcuts work in DevTools too (⌥⌘I closes them).
  content::KeyboardEventProcessingResult PreHandleKeyboardEvent(content::WebContents*,
                                                                const input::NativeWebKeyboardEvent& event) override {
    DriftBrowser* page = page_;
    NSEvent* e = event.os_event.Get();
    if (page && e && e.type == NSEventTypeKeyDown && [page.delegate browser:page handleKeyEvent:e]) {
      return content::KeyboardEventProcessingResult::HANDLED;
    }
    return content::KeyboardEventProcessingResult::NOT_HANDLED;
  }
  bool HandleKeyboardEvent(content::WebContents*, const input::NativeWebKeyboardEvent& event) override {
    DriftBrowser* page = page_;
    NSEvent* e = event.os_event.Get();
    return page && e && e.type == NSEventTypeKeyDown && [page.delegate browser:page handleUnhandledKeyEvent:e];
  }

  bool DidAddMessageToConsole(content::WebContents*,
                              blink::mojom::ConsoleMessageLevel,
                              const std::u16string& message,
                              int32_t,
                              const std::u16string&) override {
    std::string m = base::UTF16ToUTF8(message);
    if (m == kCloseMessage) {
      Close();
      return true;
    }
    if (m.starts_with(kPanelMessage)) {
      DriftBrowser* page = page_;
      NSString* panel = base::SysUTF8ToNSString(m.substr(sizeof(kPanelMessage) - 1));
      if (page && panel.length && [page.delegate respondsToSelector:@selector(browser:devToolsShowsPanel:)]) {
        [page.delegate browser:page devToolsShowsPanel:panel];
      }
      return true;
    }
    return false;
  }

  // WebContentsObserver (the inspected page):
  void WebContentsDestroyed() override { Close(); }

 private:
  __weak DriftBrowser* page_;
  raw_ptr<content::WebContents> inspected_;
  std::unique_ptr<content::WebContents> frontend_;
  raw_ptr<DevToolsUIBindings> bindings_ = nullptr;
  raw_ptr<BindingsDelegate> bindings_delegate_ = nullptr;
  NSWindow* __strong window_ = nil;
  bool closing_ = false;
};

content::WebContents* BindingsDelegate::GetInspectedWebContents() {
  return frontend_ ? frontend_->inspected() : nullptr;
}
void BindingsDelegate::ActivateWindow() {
  if (frontend_) {
    frontend_->Activate();
  }
}
void BindingsDelegate::CloseWindow() {
  if (frontend_) {
    frontend_->Close();
  }
}
void BindingsDelegate::OnLoadCompleted() {
  if (frontend_) {
    frontend_->InjectHooks();
  }
}
void BindingsDelegate::OpenInNewTab(const std::string& url) {
  if (frontend_) {
    frontend_->OpenInNewTab(url);
  }
}

Frontend* Find(content::WebContents* inspected) {
  auto it = inspected ? Frontends().find(inspected) : Frontends().end();
  return it == Frontends().end() ? nullptr : it->second.get();
}

}  // namespace

bool OpenDockedDevTools(DriftBrowser* page, content::WebContents* inspected, NSView* host) {
  if (Find(inspected)) {
    return true;
  }
  auto frontend = std::make_unique<Frontend>(page, inspected, host);
  if (!frontend->ok()) {
    return false;
  }
  NSView* view = frontend->view();
  Frontends()[inspected] = std::move(frontend);
  if ([page.delegate respondsToSelector:@selector(browser:didCreateDevToolsView:)]) {
    [page.delegate browser:page didCreateDevToolsView:view];
  }
  return true;
}

content::WebContents* DockedDevToolsContents(content::WebContents* inspected) {
  Frontend* frontend = Find(inspected);
  return frontend ? frontend->contents() : nullptr;
}

NSWindow* DockedDevToolsWindow(content::WebContents* inspected) {
  Frontend* frontend = Find(inspected);
  return frontend ? frontend->window() : nil;
}

void CloseDockedDevTools(content::WebContents* inspected) {
  if (Frontend* frontend = Find(inspected)) {
    frontend->Close();
  }
}

void CloseAllDockedDevTools() {
  Frontends().clear();
}

}  // namespace drift
