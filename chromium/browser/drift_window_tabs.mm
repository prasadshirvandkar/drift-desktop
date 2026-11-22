// Each Drift window's tabs in a Chrome Browser (docs/chromium-engine.md, phase 4): what
// chrome.tabs, chrome.windows and extension actions read. One Browser per Drift window and
// profile, with Drift's own BrowserWindow (drift_browser_window.h), never shown. A page's
// WebContents goes into its window's tab strip once its view is in that window, keeping Drift's
// WebContentsDelegate; it moves strips with the page, without a reload, and comes back to its
// DriftBrowser before the page closes.

#include "drift/browser/drift_window_tabs.h"

#import <Cocoa/Cocoa.h>

#include <map>
#include <memory>
#include <utility>
#include <vector>

#include "base/functional/bind.h"
#include "base/auto_reset.h"
#include "base/no_destructor.h"
#include "base/strings/sys_string_conversions.h"
#include "base/task/single_thread_task_runner.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/ui/browser.h"
#include "chrome/browser/ui/browser_manager_service.h"
#include "chrome/browser/ui/browser_active_state_manager/browser_active_state_manager.h"
#include "chrome/browser/ui/browser_window/public/create_browser_window.h"
#include "chrome/browser/ui/tabs/tab_enums.h"
#include "chrome/browser/ui/tabs/tab_strip_model.h"
#include "content/public/browser/web_contents.h"
#include "url/gurl.h"
#include "chrome/browser/ui/side_panel/side_panel_ui.h"
#include "drift/browser/drift_browser_window.h"
#include "drift/browser/drift_engine_profile.h"
#include "drift/browser/drift_side_panel_ui.h"
#include "drift/browser/drift_windows.h"
#include "chrome/browser/ui/tabs/tab_strip_model_observer.h"
#include "base/memory/weak_ptr.h"
#import "drift/engine/DriftCEF.h"
#include "ui/gfx/native_ui_types.h"

@interface DriftBrowser (DriftEngineStrip)
- (content::WebContents*)webContents;
- (BOOL)joinsTabStrip;
- (std::unique_ptr<content::WebContents>)handOverToStrip;
- (void)joinedStrip;
- (void)takeBackFromStrip:(std::unique_ptr<content::WebContents>)contents;
- (BOOL)adoptStripContents:(content::WebContents*)contents;
@end

namespace drift {

namespace {

using Key = std::pair<void*, Profile*>;  // the Drift NSWindow, the page's profile

// Set once Drift quits: Chrome's close of its Browsers would wait on the tabs' beforeunload, which
// goes to Drift's delegate, so Drift drops them first and makes no more.
bool g_quitting = false;

// While Drift itself sets the active tab (the page it shows), or inserts a showing page.
bool g_activating = false;

// Owned by their profile's BrowserManagerService, as every Browser is.
std::map<Key, Browser*>& Browsers() {
  static base::NoDestructor<std::map<Key, Browser*>> browsers;
  return *browsers;
}

// Which Browser holds each page's WebContents now.
std::map<content::WebContents*, Browser*>& Holders() {
  static base::NoDestructor<std::map<content::WebContents*, Browser*>> holders;
  return *holders;
}

// Tabs Chrome puts in a Drift window's strip itself (an extension's chrome.tabs.create): each
// becomes a Drift tab that keeps the page where it is, so the extension's tab id stays this page;
// with no host for it, its address goes to the stray page handler and the tab closes.
class StripWatcher : public TabStripModelObserver {
 public:
  StripWatcher(Browser* browser, NSWindow* window) : browser_(browser) {
    browser->GetTabStripModel()->AddObserver(this);
    // Chrome's window code tells a Browser when its window comes to the front and leaves it, which
    // chrome.action.openPopup() and "the current window" go by; Drift's window does here.
    BrowserActiveStateManager* state = BrowserActiveStateManager::From(browser);
    NSNotificationCenter* center = NSNotificationCenter.defaultCenter;
    key_observer_ = [center addObserverForName:NSWindowDidBecomeKeyNotification
                                        object:window
                                         queue:nil
                                    usingBlock:^(NSNotification*) {
                                      state->DidBecomeActive();
                                    }];
    resign_observer_ = [center addObserverForName:NSWindowDidResignKeyNotification
                                           object:window
                                            queue:nil
                                       usingBlock:^(NSNotification*) {
                                         state->DidBecomeInactive();
                                       }];
    if (window.isKeyWindow) {
      state->DidBecomeActive();
    }
  }
  ~StripWatcher() override {
    [NSNotificationCenter.defaultCenter removeObserver:key_observer_];
    [NSNotificationCenter.defaultCenter removeObserver:resign_observer_];
    browser_->GetTabStripModel()->RemoveObserver(this);
  }

  void OnTabStripModelChanged(TabStripModel*, const TabStripModelChange& change,
                              const TabStripSelectionChange& selection) override {
    // An extension made another tab active (chrome.tabs.update): Drift brings it to the front.
    // Drift's own changes (ActivatePage) are no request.
    // Only a plain selection change: a tab Drift moves or closes makes Chrome pick another.
    if (change.type() == TabStripModelChange::kSelectionOnly && selection.active_tab_changed() && !g_activating &&
        selection.new_contents) {
      if (DriftBrowser* page = BrowserForContents(selection.new_contents)) {
        dispatch_async(dispatch_get_main_queue(), ^{
          if ([page.delegate respondsToSelector:@selector(browserRequestsActivation:byPage:)]) {
            [page.delegate browserRequestsActivation:page byPage:NO];
          }
        });
      }
    }
    if (change.type() != TabStripModelChange::kInserted) {
      return;
    }
    for (const auto& inserted : change.GetInsert()->contents) {
      // Chrome's own empty tab (it adds one to a window it thinks has none): nobody asked for it.
      const GURL& url = inserted.contents->GetVisibleURL();
      if (url.is_empty() || url.IsAboutBlank() || url.host() == "newtab" || url.host() == "new-tab-page") {
        base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
            FROM_HERE, base::BindOnce(&StripWatcher::Drop, weak_factory_.GetWeakPtr(), inserted.contents->GetWeakPtr()));
        continue;
      }
      if (!BrowserForContents(inserted.contents)) {
        base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
            FROM_HERE, base::BindOnce(&StripWatcher::Offer, weak_factory_.GetWeakPtr(), inserted.contents->GetWeakPtr()));
      }
    }
  }

 private:
  void Offer(base::WeakPtr<content::WebContents> weak) {
    content::WebContents* contents = weak.get();
    TabStripModel* tabs = browser_->GetTabStripModel();
    int index = contents ? tabs->GetIndexOfWebContents(contents) : TabStripModel::kNoTab;
    if (index == TabStripModel::kNoTab || BrowserForContents(contents)) {
      return;
    }
    Profile* profile = browser_->GetProfile();
    NSString* folder = profile->IsOffTheRecord() ? nil : base::SysUTF8ToNSString(profile->GetBaseName().AsUTF8Unsafe());
    NSString* url = base::SysUTF8ToNSString(contents->GetVisibleURL().spec());
    DriftBrowser* host = OfferExtensionTab(url, folder, index != tabs->active_index());
    // Recorded first: adopting places the page, which must find it in this strip.
    Holders()[contents] = browser_;
    if (host && [host adoptStripContents:contents]) {
      return;
    }
    Holders().erase(contents);
    OfferStrayPage(url, folder);
    tabs->DetachAndDeleteWebContentsAt(index);
  }

  void Drop(base::WeakPtr<content::WebContents> weak) {
    TabStripModel* tabs = browser_->GetTabStripModel();
    int index = weak ? tabs->GetIndexOfWebContents(weak.get()) : TabStripModel::kNoTab;
    if (index != TabStripModel::kNoTab && !BrowserForContents(weak.get())) {
      tabs->DetachAndDeleteWebContentsAt(index);
    }
  }

  raw_ptr<Browser> browser_;
  // Chrome code asks a Browser for its side panel UI (drift_side_panel_ui.mm).
  std::unique_ptr<SidePanelUI> side_panel_ui_ = MakeSidePanelUI(browser_);
  id __strong key_observer_ = nil;
  id __strong resign_observer_ = nil;
  base::WeakPtrFactory<StripWatcher> weak_factory_{this};
};

std::map<Browser*, std::unique_ptr<StripWatcher>>& Watchers() {
  static base::NoDestructor<std::map<Browser*, std::unique_ptr<StripWatcher>>> watchers;
  return *watchers;
}

// The pages a Browser holds go back to their DriftBrowsers, then the Browser goes.
void DropBrowser(Key key) {
  auto it = Browsers().find(key);
  if (it == Browsers().end()) {
    return;
  }
  TabStripModel* tabs = it->second->GetTabStripModel();
  while (tabs->count() > 0) {
    content::WebContents* contents = tabs->GetWebContentsAt(0);
    DriftBrowser* page = BrowserForContents(contents);
    Holders().erase(contents);
    std::unique_ptr<content::WebContents> owned = tabs->DetachWebContentsAtForInsertion(0);
    if (page) {
      [page takeBackFromStrip:std::move(owned)];
    }
  }
  Browser* browser = it->second;
  Browsers().erase(it);
  Watchers().erase(browser);
  BrowserManagerService::SynchronouslyDestroyBrowser(browser);
}

Browser* BrowserFor(NSWindow* window, Profile* profile) {
  Key key{(__bridge void*)window, profile};
  auto it = Browsers().find(key);
  if (it != Browsers().end()) {
    return it->second;
  }
  auto* chrome_window = new DriftBrowserWindow();  // the Browser owns it
  chrome_window->SetNativeWindow(gfx::NativeWindow(window));
  // Chrome closes a Browser whose last tab went (and chrome.windows.remove): its pages come back
  // to Drift, later, outside Chrome's own call.
  chrome_window->SetCloseCallback(base::BindOnce([](Key k) {
    base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(FROM_HERE, base::BindOnce(&DropBrowser, k));
  }, key));
  BrowserWindowCreateParams params(BrowserWindowInterface::TYPE_NORMAL, profile, /*from_user_gesture=*/false);
  params.window = chrome_window;
  params.omit_from_session_restore = true;
  params.should_trigger_session_restore = false;
  Browser* browser = static_cast<Browser*>(CreateBrowserWindow(std::move(params)));
  Browsers()[key] = browser;
  Watchers()[browser] = std::make_unique<StripWatcher>(browser, window);
  return browser;
}

}  // namespace

void PlacePageInWindow(DriftBrowser* page, NSWindow* window) {
  content::WebContents* contents = [page webContents];
  if (g_quitting || !contents || !window || ![page joinsTabStrip]) {
    return;
  }
  Profile* profile = Profile::FromBrowserContext(contents->GetBrowserContext());
  Browser* target = BrowserFor(window, profile);
  auto held = Holders().find(contents);
  Browser* current = held == Holders().end() ? nullptr : held->second;
  if (current == target) {
    return;
  }
  std::unique_ptr<content::WebContents> owned;
  if (current) {
    TabStripModel* from = current->GetTabStripModel();
    owned = from->DetachWebContentsAtForInsertion(from->GetIndexOfWebContents(contents));
  } else {
    owned = [page handOverToStrip];
  }
  if (!owned) {
    return;
  }
  TabStripModel* to = target->GetTabStripModel();
  // The page showing in its window is the strip's active tab.
  bool showing = contents->GetVisibility() == content::Visibility::VISIBLE;
  {
    base::AutoReset<bool> ours(&g_activating, true);
    to->InsertWebContentsAt(to->count(), std::move(owned), showing ? AddTabTypes::ADD_ACTIVE : AddTabTypes::ADD_NONE);
  }
  Holders()[contents] = target;
  [page joinedStrip];
}

void ActivatePage(DriftBrowser* page) {
  auto held = Holders().find([page webContents]);
  if (held == Holders().end()) {
    return;
  }
  TabStripModel* tabs = held->second->GetTabStripModel();
  int index = tabs->GetIndexOfWebContents(held->first);
  if (index != TabStripModel::kNoTab && index != tabs->active_index()) {
    base::AutoReset<bool> ours(&g_activating, true);
    tabs->ActivateTabAt(index);
  }
}

void TakePageBack(DriftBrowser* page) {
  content::WebContents* contents = [page webContents];
  auto held = Holders().find(contents);
  if (held == Holders().end()) {
    return;
  }
  TabStripModel* tabs = held->second->GetTabStripModel();
  Holders().erase(held);
  std::unique_ptr<content::WebContents> owned =
      tabs->DetachWebContentsAtForInsertion(tabs->GetIndexOfWebContents(contents));
  [page takeBackFromStrip:std::move(owned)];
}

void DropAllWindowBrowsers() {
  g_quitting = true;
  std::vector<Key> keys;
  for (const auto& [key, browser] : Browsers()) {
    keys.push_back(key);
  }
  for (const Key& key : keys) {
    DropBrowser(key);
  }
}

}  // namespace drift
