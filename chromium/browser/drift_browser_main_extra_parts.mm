// Drift's part in Chrome's start-up (docs/chromium-engine.md).

#include "drift/browser/drift_browser_main_extra_parts.h"

#import <Cocoa/Cocoa.h>

#include <algorithm>
#include <string>

#include "base/command_line.h"
#include "base/logging.h"
#include "base/strings/string_number_conversions.h"
#include "base/strings/string_split.h"
#include "base/strings/sys_string_conversions.h"
#include "chrome/browser/profiles/profile.h"
#include "content/public/browser/navigation_controller.h"
#include "content/public/browser/web_contents.h"
#include "ui/gfx/native_ui_types.h"
#include "drift/browser/drift_downloads.h"
#include "drift/browser/drift_engine_profile.h"
#include "drift/browser/drift_extensions.h"
#include "drift/browser/drift_actions.h"
#include "drift/browser/drift_devtools_frontend.h"
#include "drift/browser/drift_extension_events.h"
#include "drift/browser/drift_menu.h"
#include "drift/browser/drift_windows.h"
#include "drift/browser/drift_window_tabs.h"
#include "drift/browser/drift_runtime.h"
#import "drift/engine/DriftCEF.h"
#include "url/gurl.h"

// --drift-test-browser=<url>,<url>: a DriftBrowser (the engine API Drift's Swift code calls) loads
// the first address, then the second, then goes back, logging every delegate event.
@interface DriftTestBrowserLog : NSObject
@property(nonatomic, copy) NSArray<NSString*>* urls;
@property(nonatomic) int finished;
@end

@implementation DriftTestBrowserLog
@synthesize urls = _urls;
@synthesize finished = _finished;
- (void)log:(NSString*)line {
  LOG(WARNING) << "Drift engine browser: " << base::SysNSStringToUTF8(line);
}
- (void)browser:(DriftBrowser*)b didChangeTitle:(NSString*)title {
  [self log:[NSString stringWithFormat:@"title %@", title]];
}
- (void)browser:(DriftBrowser*)b didChangeURL:(NSString*)url {
  [self log:[NSString stringWithFormat:@"url %@", url]];
}
- (void)browser:(DriftBrowser*)b didChangeLoading:(BOOL)loading canGoBack:(BOOL)back canGoForward:(BOOL)forward {
  [self log:[NSString stringWithFormat:@"loading=%d back=%d forward=%d", loading, back, forward]];
}
- (void)browser:(DriftBrowser*)b didChangeCommittedLoad:(BOOL)committed {
  [self log:[NSString stringWithFormat:@"committed=%d", committed]];
}
- (void)browser:(DriftBrowser*)b didFailLoadingURL:(NSString*)url errorCode:(NSInteger)error {
  [self log:[NSString stringWithFormat:@"failed %@ %ld", url, (long)error]];
}
- (void)browser:(DriftBrowser*)b didFinishLoadingURL:(NSString*)url title:(NSString*)title statusCode:(NSInteger)status {
  [self log:[NSString stringWithFormat:@"finished %@ \"%@\" HTTP %ld", url, title, (long)status]];
  self.finished += 1;
  if (self.finished == 1 && self.urls.count > 1) {
    [b loadURL:self.urls[1]];
  } else if (self.finished == 2) {
    [b goBack];
  } else if (self.finished == 3) {
    [self log:[NSString stringWithFormat:@"done: at %@, back=%d forward=%d", b.currentURL, b.canGoBack, b.canGoForward]];
  }
}
@end

namespace drift {

namespace {

constexpr char kTestPage[] = "drift-test-page";
constexpr char kTestPages[] = "drift-test-pages";
// Shows each page in turn, 0.4 s apiece, then the first again: every page has drawn once, as
// each of Drift's tabs has by the time it's hidden, for a fair memory comparison.
constexpr char kTestCycle[] = "drift-test-cycle";
constexpr char kTestBrowser[] = "drift-test-browser";

}  // namespace

struct DriftBrowserMainExtraParts::TestWindow {
  NSWindow* __strong window = nil;
  DriftBrowser* __strong browser = nil;
  DriftTestBrowserLog* __strong log = nil;
};

DriftBrowserMainExtraParts::DriftBrowserMainExtraParts() = default;
DriftBrowserMainExtraParts::~DriftBrowserMainExtraParts() = default;

void DriftBrowserMainExtraParts::PostProfileInit(Profile* profile,
                                                 bool is_initial_profile) {
  if (is_initial_profile) {
    profile_ = profile;
    SetEngineProfile(profile);
    HoldKeepAlive();
    WatchDownloads(profile);
    WatchBlockedPopups();
    ApplySettings(profile);
    WatchExtensionSettings(profile);
    SetUpPageMenus();
    WatchChromeWindows();
    WatchOpenPopup();
    WatchTranslateStates();
  } else if (!profile->IsOffTheRecord()) {
    // A space's own profile, loaded when its first page needed it: set up as the start-up one.
    WatchDownloads(profile);
    ApplySettings(profile);
    WatchExtensionSettings(profile);
    WatchActionsInProfile(profile);
  }
}

void DriftBrowserMainExtraParts::PostBrowserStart() {
  const base::CommandLine* command_line =
      base::CommandLine::ForCurrentProcess();
  if (command_line->HasSwitch(kTestBrowser) && profile_) {
    TestBrowser(command_line->GetSwitchValueASCII(kTestBrowser));
    return;
  }
  if (!command_line->HasSwitch(kTestPage) || !profile_) {
    return;
  }
  GURL url(command_line->GetSwitchValueASCII(kTestPage));
  if (!url.is_valid()) {
    LOG(ERROR) << "Drift engine test: not a URL: "
               << command_line->GetSwitchValueASCII(kTestPage);
    return;
  }
  int count = 1;
  if (command_line->HasSwitch(kTestPages)) {
    base::StringToInt(command_line->GetSwitchValueASCII(kTestPages), &count);
  }
  count = std::clamp(count, 1, 100);

  window_ = std::make_unique<TestWindow>();
  NSWindow* window = [[NSWindow alloc]
      initWithContentRect:NSMakeRect(120, 120, 1200, 800)
                styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                          NSWindowStyleMaskResizable |
                          NSWindowStyleMaskMiniaturizable
                  backing:NSBackingStoreBuffered
                    defer:NO];
  window.releasedWhenClosed = NO;
  window.title = @"Drift engine test";
  window_->window = window;

  for (int i = 0; i < count; ++i) {
    content::WebContents::CreateParams params(profile_);
    std::unique_ptr<content::WebContents> contents =
        content::WebContents::Create(params);
    GURL page = url;
    if (count > 1) {
      GURL::Replacements query;
      std::string q = "n=" + base::NumberToString(i + 1);
      query.SetQueryStr(q);
      page = url.ReplaceComponents(query);
    }
    contents->GetController().LoadURLWithParams(
        content::NavigationController::LoadURLParams(page));
    NSView* view = contents->GetNativeView().GetNativeNSView();
    view.frame = window.contentView.bounds;
    view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    if (i == 0) {
      [window.contentView addSubview:view];
    } else {
      contents->WasHidden();
    }
    pages_.push_back(std::move(contents));
  }
  [window makeKeyAndOrderFront:nil];
  if (command_line->HasSwitch(kTestCycle) && count > 1) {
    for (int step = 1; step <= count; ++step) {
      const size_t from = static_cast<size_t>(step - 1);
      const size_t to = static_cast<size_t>(step % count);
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, step * 400 * NSEC_PER_MSEC),
                     dispatch_get_main_queue(), ^{
                       if (!window_ || pages_.size() <= std::max(from, to)) {
                         return;
                       }
                       NSView* old_view = pages_[from]->GetNativeView().GetNativeNSView();
                       NSView* new_view = pages_[to]->GetNativeView().GetNativeNSView();
                       [old_view removeFromSuperview];
                       pages_[from]->WasHidden();
                       new_view.frame = window_->window.contentView.bounds;
                       [window_->window.contentView addSubview:new_view];
                       pages_[to]->WasShown();
                       if (to == 0) {
                         LOG(WARNING) << "Drift engine test: every page shown once";
                       }
                     });
    }
  }
  LOG(WARNING) << "Drift engine test: " << count << " page(s) of "
               << url.spec();
}

void DriftBrowserMainExtraParts::TestBrowser(const std::string& urls) {
  NSMutableArray<NSString*>* list = [NSMutableArray array];
  for (const std::string& u : base::SplitString(urls, ",", base::TRIM_WHITESPACE, base::SPLIT_WANT_NONEMPTY)) {
    [list addObject:base::SysUTF8ToNSString(u)];
  }
  if (!list.count) {
    return;
  }
  window_ = std::make_unique<TestWindow>();
  NSWindow* window = [[NSWindow alloc]
      initWithContentRect:NSMakeRect(140, 140, 1000, 700)
                styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
                  backing:NSBackingStoreBuffered
                    defer:NO];
  window.releasedWhenClosed = NO;
  window.title = @"Drift engine browser test";
  DriftTestBrowserLog* log = [[DriftTestBrowserLog alloc] init];
  log.urls = list;
  DriftBrowser* browser = [[DriftBrowser alloc] initWithFrame:window.contentView.bounds url:nil
                                                     delegate:(id<DriftBrowserDelegate>)log];
  browser.containerView.frame = window.contentView.bounds;
  browser.containerView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  [window.contentView addSubview:browser.containerView];
  [window makeKeyAndOrderFront:nil];
  LOG(WARNING) << "Drift engine browser: created=" << browser.isCreated
               << " hostWindow=" << (browser.hostWindow ? "yes" : "none");
  [browser loadURL:list[0]];
  window_->window = window;
  window_->browser = browser;
  window_->log = log;
}

void DriftBrowserMainExtraParts::PostMainMessageLoopRun() {
  ClosePopup();
  CloseAllDockedDevTools();
  StopExtensionEvents();
  CloseAllPages();
  DropAllWindowBrowsers();
  StopWatchingExtensionSettings();
  SetEngineProfile(nullptr);  // and its keep-alive, before Chrome tears the profiles down
  pages_.clear();
  if (window_ && window_->browser) {
    [window_->browser close];
  }
  if (window_) {
    [window_->window close];
    window_.reset();
  }
}

}  // namespace drift
