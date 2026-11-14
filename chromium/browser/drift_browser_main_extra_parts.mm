// Drift's part in Chrome's start-up (docs/chromium-engine.md).

#include "drift/browser/drift_browser_main_extra_parts.h"

#import <Cocoa/Cocoa.h>

#include <algorithm>
#include <string>

#include "base/command_line.h"
#include "base/logging.h"
#include "base/strings/string_number_conversions.h"
#include "chrome/browser/profiles/profile.h"
#include "content/public/browser/navigation_controller.h"
#include "content/public/browser/web_contents.h"
#include "ui/gfx/native_ui_types.h"
#include "url/gurl.h"

namespace drift {

namespace {

constexpr char kTestPage[] = "drift-test-page";
constexpr char kTestPages[] = "drift-test-pages";

}  // namespace

struct DriftBrowserMainExtraParts::TestWindow {
  NSWindow* __strong window = nil;
};

DriftBrowserMainExtraParts::DriftBrowserMainExtraParts() = default;
DriftBrowserMainExtraParts::~DriftBrowserMainExtraParts() = default;

void DriftBrowserMainExtraParts::PostProfileInit(Profile* profile,
                                                 bool is_initial_profile) {
  if (is_initial_profile) {
    profile_ = profile;
  }
}

void DriftBrowserMainExtraParts::PostBrowserStart() {
  const base::CommandLine* command_line =
      base::CommandLine::ForCurrentProcess();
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
  LOG(WARNING) << "Drift engine test: " << count << " page(s) of "
               << url.spec();
}

void DriftBrowserMainExtraParts::PostMainMessageLoopRun() {
  pages_.clear();
  if (window_) {
    [window_->window close];
    window_.reset();
  }
}

}  // namespace drift
