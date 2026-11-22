// Chrome's own windows on the engine. Drift's pages have none; Chromium still makes some itself:
// an extension's chrome.tabs.create or windows.create, a page an extension opens after it loads,
// and DevTools. A normal one's tabs become Drift's (the extension tab handler adopts the page, so
// the extension keeps its tab; else the stray page handler gets its address) and the window goes,
// unseen. DevTools windows start where Drift says (#354). Popup windows stay Chrome's.

#import "drift/engine/DriftCEF.h"

#include <map>
#include <memory>
#include <set>
#include <string>

#include "base/memory/raw_ptr.h"
#include "base/functional/bind.h"
#include "base/memory/weak_ptr.h"
#include "base/no_destructor.h"
#include "base/scoped_observation.h"
#include "base/strings/sys_string_conversions.h"
#include "base/task/single_thread_task_runner.h"
#include "chrome/browser/profiles/profile.h"
#include "ui/base/base_window.h"
#include "chrome/browser/ui/browser_window/public/browser_collection_observer.h"
#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/ui/browser_window/public/global_browser_collection.h"
#include "chrome/browser/ui/tabs/tab_strip_model.h"
#include "chrome/browser/ui/tabs/tab_strip_model_observer.h"
#include "content/public/browser/web_contents.h"
#include "drift/browser/drift_browser_window.h"
#include "drift/browser/drift_windows.h"
#include "ui/gfx/native_ui_types.h"

// The class's methods are spread over the engine's files by design.
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"

@interface DriftBrowser (DriftEngineAdopt)
- (BOOL)adoptContents:(content::WebContents*)contents;
@end

namespace drift {

namespace {

DriftBrowser* _Nullable (^__strong g_extension_tab_handler)(NSString*, NSString* _Nullable, BOOL, DriftBrowser* _Nullable);
void (^__strong g_stray_page_handler)(NSString*, NSString* _Nullable);
NSRect (^__strong g_start_handler)(NSSize);
NSInteger g_shown = 0;
NSInteger g_shown_away = 0;
NSInteger g_shown_animated = 0;

NSWindow* NSWindowOf(BrowserWindowInterface* browser) {
  ui::BaseWindow* window = browser->GetWindow();
  return window ? window->GetNativeWindow().GetNativeNSWindow() : nil;
}

// The profile folder Drift names spaces by; nil off the record.
NSString* ProfileFolder(Profile* profile) {
  if (!profile || profile->IsOffTheRecord()) {
    return nil;
  }
  return base::SysUTF8ToNSString(profile->GetBaseName().AsUTF8Unsafe());
}

// `away` counts DevTools windows shown off every Drift window on screen (CEF's NotePageWindowShown).
void NoteShown(NSWindow* window) {
  g_shown++;
  if (window.animationBehavior != NSWindowAnimationBehaviorNone) {
    g_shown_animated++;
  }
  NSPoint centre = NSMakePoint(NSMidX(window.frame), NSMidY(window.frame));
  BOOL any = NO;
  for (NSWindow* w in NSApp.windows) {
    if (w == window || !w.isVisible || w.parentWindow || w.alphaValue == 0) {
      continue;
    }
    if (NSPointInRect(centre, w.frame)) {
      return;
    }
    any = YES;
  }
  if (any) {
    g_shown_away++;
  }
}

// One of Chrome's normal windows, emptied into Drift as its tabs come.
class TabsToDrift : public TabStripModelObserver {
 public:
  explicit TabsToDrift(BrowserWindowInterface* browser) : browser_(browser) {
    browser->GetTabStripModel()->AddObserver(this);
  }

  void Handle() {
    TabStripModel* tabs = browser_->GetTabStripModel();
    while (tabs->count() > 0) {
      content::WebContents* contents = tabs->GetWebContentsAt(0);
      bool background = tabs->active_index() != 0;
      NSString* url = base::SysUTF8ToNSString(contents->GetVisibleURL().spec());
      NSString* profile = ProfileFolder(browser_->GetProfile());
      DriftBrowser* host = nil;
      // Chrome's own empty tab (after a Web Store install): nobody asked for it.
      bool empty = url.length == 0 || [url isEqualToString:@"about:blank"] || [url hasPrefix:@"chrome://newtab"] ||
                   [url hasPrefix:@"chrome://new-tab-page"];
      if (!empty && g_extension_tab_handler) {
        host = g_extension_tab_handler(url, profile, background, nil);
      }
      if (host) {
        std::unique_ptr<content::WebContents> page = tabs->DetachWebContentsAtForInsertion(0);
        if ([host adoptContents:page.get()]) {
          (void)page.release();  // the host owns it now
        }
        continue;
      }
      if (!empty && g_stray_page_handler) {
        void (^handler)(NSString*, NSString*) = g_stray_page_handler;
        dispatch_async(dispatch_get_main_queue(), ^{
          handler(url, profile);
        });
      }
      tabs->DetachWebContentsAtForInsertion(0);  // and destroyed
    }
  }

  // TabStripModelObserver:
  void OnTabStripModelChanged(TabStripModel*, const TabStripModelChange& change, const TabStripSelectionChange&) override {
    if (change.type() == TabStripModelChange::kInserted) {
      Later();
    }
  }

  void Later() {
    base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
        FROM_HERE, base::BindOnce(&TabsToDrift::HandleAndClose, weak_factory_.GetWeakPtr()));
  }

  void Stop() { browser_->GetTabStripModel()->RemoveObserver(this); }

 private:
  void HandleAndClose() {
    Handle();
    if (ui::BaseWindow* window = browser_->GetWindow()) {
      window->Close();
    }
  }

  raw_ptr<BrowserWindowInterface> browser_;
  base::WeakPtrFactory<TabsToDrift> weak_factory_{this};
};

class WindowWatcher : public BrowserCollectionObserver {
 public:
  WindowWatcher() { observation_.Observe(GlobalBrowserCollection::GetInstance()); }

  void OnBrowserCreated(BrowserWindowInterface* browser) override {
    // A Drift window's own Browser (drift_window_tabs.mm): its tabs are Drift's already.
    if (DriftBrowserWindow::IsDriftWindow(browser->GetWindow())) {
      return;
    }
    NSWindow* window = NSWindowOf(browser);
    switch (browser->GetType()) {
      case BrowserWindowInterface::TYPE_NORMAL: {
        // Never seen: its tabs go to Drift and it closes.
        window.alphaValue = 0;
        window.animationBehavior = NSWindowAnimationBehaviorNone;
        auto tabs = std::make_unique<TabsToDrift>(browser);
        tabs->Later();
        normal_[browser] = std::move(tabs);
        break;
      }
      case BrowserWindowInterface::TYPE_DEVTOOLS: {
        NSRect frame = g_start_handler && window ? g_start_handler(window.frame.size) : NSZeroRect;
        if (!NSIsEmptyRect(frame)) {
          [window setFrame:frame display:NO];
        }
        // Ordered out as soon as it shows, a window plays macOS's closing animation beside the
        // primary display, which switched it off another app's full-screen Space (#354).
        window.animationBehavior = NSWindowAnimationBehaviorNone;
        if (window) {
          NoteShown(window);
        }
        break;
      }
      case BrowserWindowInterface::TYPE_POPUP:
      case BrowserWindowInterface::TYPE_APP_POPUP: {
        // An extension's popup window (a wallet's unlock window) opened over a full-screen Drift
        // joins that Space instead of taking one of its own. Over a windowed Drift it stays a
        // primary window: an auxiliary one can't go full screen itself (chrome.windows.update with
        // state 'fullscreen', a popped-out video), and Chromium waited for that for good.
        BOOL over_full_screen = NO;
        for (NSWindow* other in NSApp.windows) {
          if (other != window && other.isVisible && (other.styleMask & NSWindowStyleMaskFullScreen)) {
            over_full_screen = YES;
          }
        }
        if (window && over_full_screen) {
          window.collectionBehavior = NSWindowCollectionBehaviorFullScreenAuxiliary |
                                      NSWindowCollectionBehaviorMoveToActiveSpace;
        }
        break;
      }
      default:
        break;
    }
  }

  void OnBrowserClosed(BrowserWindowInterface* browser) override {
    auto it = normal_.find(browser);
    if (it != normal_.end()) {
      it->second->Stop();
      normal_.erase(it);
    }
  }

 private:
  std::map<BrowserWindowInterface*, std::unique_ptr<TabsToDrift>> normal_;
  base::ScopedObservation<BrowserCollection, BrowserCollectionObserver> observation_{this};
};

}  // namespace

DriftBrowser* OfferExtensionTab(NSString* url, NSString* profile, BOOL background) {
  return g_extension_tab_handler ? g_extension_tab_handler(url, profile, background, nil) : nil;
}

void OfferStrayPage(NSString* url, NSString* profile) {
  if (void (^handler)(NSString*, NSString*) = g_stray_page_handler) {
    dispatch_async(dispatch_get_main_queue(), ^{
      handler(url, profile);
    });
  }
}

void WatchChromeWindows() {
  static base::NoDestructor<WindowWatcher> watcher;
}

}  // namespace drift

@interface DriftCEFRuntime (DriftEngineWindows)
@end

@implementation DriftCEFRuntime (DriftEngineWindows)

+ (void)setExtensionTabHandler:(DriftBrowser* _Nullable (^)(NSString*, NSString* _Nullable, BOOL,
                                                             DriftBrowser* _Nullable))handler {
  drift::g_extension_tab_handler = [handler copy];
}

+ (void)setStrayPageHandler:(void (^)(NSString*, NSString* _Nullable))handler {
  drift::g_stray_page_handler = [handler copy];
}

+ (void)setPageWindowStartHandler:(NSRect (^)(NSSize))handler {
  drift::g_start_handler = [handler copy];
}

+ (NSString*)pageWindowsReadout {
  return [NSString stringWithFormat:@"shown=%ld away=%ld animated=%ld", (long)drift::g_shown, (long)drift::g_shown_away,
                                    (long)drift::g_shown_animated];
}

@end
