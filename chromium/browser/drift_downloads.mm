// Downloads on the engine (drift_downloads.h): Chrome's download manager saves them (to its download
// folder, ~/Downloads); Drift hears each one's progress and can pause, resume or cancel it.
// +[DriftCEFRuntime setDownloadDestinationHandler:] (Drift's save panel) is still to come.

#include "drift/browser/drift_downloads.h"

#import "drift/engine/DriftCEF.h"

#include <set>

#include "base/logging.h"
#include "base/no_destructor.h"
#include "base/strings/sys_string_conversions.h"
#include "chrome/browser/profiles/profile.h"
#include "components/download/public/common/download_item.h"
#include "content/public/browser/browser_context.h"
#include "content/public/browser/download_item_utils.h"
#include "content/public/browser/download_manager.h"
#include "drift/browser/drift_actions.h"
#include "drift/browser/drift_engine_profile.h"
#include "drift/browser/drift_engine_unported.h"

// DriftCEF.h's methods not written here are generated stubs (engine/generate_stubs.py).
#pragma clang diagnostic ignored "-Wincomplete-implementation"
// The class's methods are spread over the engine's files by design.
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"

// drift_browser.mm.
@interface DriftBrowser (DriftEngineAgentDownloads)
- (NSString*)agentDownloadPathFor:(download::DownloadItem*)item;
- (void)agentDownloadUpdated:(download::DownloadItem*)item info:(DriftDownloadInfo*)info;
@end

namespace drift {

namespace {

DriftDownloadInfo* Info(download::DownloadItem* item) {
  DriftDownloadInfo* info = [[DriftDownloadInfo alloc] init];
  info.identifier = item->GetId();
  info.url = base::SysUTF8ToNSString(item->GetURL().spec());
  info.fullPath = base::SysUTF8ToNSString(item->GetTargetFilePath().value());
  info.suggestedName = base::SysUTF8ToNSString(item->GetFileNameToReportUser().value());
  info.receivedBytes = item->GetReceivedBytes();
  info.totalBytes = item->GetTotalBytes();
  info.percent = item->PercentComplete();
  // Chromium's DownloadState and Drift's are in the same order.
  info.state = static_cast<DriftDownloadState>(item->GetState());
  info.paused = item->IsPaused();
  return info;
}

class DownloadWatcher : public content::DownloadManager::Observer, public download::DownloadItem::Observer {
 public:
  explicit DownloadWatcher(content::DownloadManager* manager) : manager_(manager) { manager_->AddObserver(this); }
  ~DownloadWatcher() override {
    if (manager_) {
      manager_->RemoveObserver(this);
    }
  }

  content::DownloadManager* manager() { return manager_; }

  // DownloadManager::Observer:
  void OnDownloadCreated(content::DownloadManager*, download::DownloadItem* item) override {
    item->AddObserver(this);
    OnDownloadUpdated(item);
  }
  void ManagerGoingDown(content::DownloadManager*) override {
    manager_->RemoveObserver(this);
    manager_ = nullptr;
  }

  // DownloadItem::Observer:
  void OnDownloadUpdated(download::DownloadItem* item) override {
    content::WebContents* contents = content::DownloadItemUtils::GetWebContents(item);
    DriftBrowser* browser = contents ? BrowserForContents(contents) : nil;
    // A download an extension's popup starts is its tab's, as in Chrome.
    if (!browser && contents) {
      browser = TabForPopup(contents);
    }
    if (browser.isAgent) {
      [browser agentDownloadUpdated:item info:Info(item)];
      return;
    }
    id<DriftBrowserDelegate> delegate = browser.delegate;
    if ([delegate respondsToSelector:@selector(browser:didUpdateDownload:)]) {
      [delegate browser:browser didUpdateDownload:Info(item)];
    }
  }
  void OnDownloadDestroyed(download::DownloadItem* item) override { item->RemoveObserver(this); }

 private:
  raw_ptr<content::DownloadManager> manager_;
};

std::vector<std::unique_ptr<DownloadWatcher>>& Watchers() {
  static base::NoDestructor<std::vector<std::unique_ptr<DownloadWatcher>>> watchers;
  return *watchers;
}

}  // namespace

void WatchDownloads(Profile* profile) {
  content::DownloadManager* manager = profile->GetDownloadManager();
  for (const auto& w : Watchers()) {
    if (w->manager() == manager) {
      return;
    }
  }
  Watchers().push_back(std::make_unique<DownloadWatcher>(manager));
}

namespace {
void (^g_destination_handler)(NSString* _Nullable, NSString*, void (^)(NSString* _Nullable));
}  // namespace

bool HasDownloadDestinationHandler() {
  return g_destination_handler != nil;
}

void ChooseDownloadDestination(download::DownloadItem* item,
                               const base::FilePath& chosen,
                               base::OnceCallback<void(std::optional<base::FilePath>)> done) {
  // Drift's own profile folder for a space's profile; nil for Default and off the record, which
  // are all this engine has yet.
  // Chrome may not have named the file yet: the page's suggestion (a link's download attribute),
  // else the name Chrome would show.
  // An agent page's: the MCP client's path for the download it asked for, none for the rest.
  content::WebContents* contents = content::DownloadItemUtils::GetWebContents(item);
  DriftBrowser* browser = contents ? BrowserForContents(contents) : nil;
  if (browser.isAgent) {
    NSString* path = [browser agentDownloadPathFor:item];
    std::move(done).Run(path ? std::optional<base::FilePath>(base::FilePath(base::SysNSStringToUTF8(path)))
                             : std::nullopt);
    return;
  }
  std::string file = chosen.BaseName().value();
  if (file.empty()) {
    file = item->GetSuggestedFilename();
  }
  if (file.empty()) {
    file = item->GetFileNameToReportUser().value();
  }
  NSString* name = base::SysUTF8ToNSString(file);
  __block base::OnceCallback<void(std::optional<base::FilePath>)> callback = std::move(done);
  g_destination_handler(nil, name, ^(NSString* path) {
    if (!callback) {
      return;
    }
    std::move(callback).Run(path.length ? std::optional<base::FilePath>(base::FilePath(base::SysNSStringToUTF8(path)))
                                        : std::nullopt);
  });
}

download::DownloadItem* FindDownload(uint32_t identifier) {
  for (const auto& w : Watchers()) {
    if (w->manager()) {
      if (download::DownloadItem* item = w->manager()->GetDownload(identifier)) {
        return item;
      }
    }
  }
  return nullptr;
}

}  // namespace drift

@interface DriftCEFRuntime (DriftEngineDownloads)
@end

@implementation DriftCEFRuntime (DriftEngineDownloads)

+ (void)setDownloadDestinationHandler:(void (^)(NSString* _Nullable profilePath, NSString* suggestedName,
                                                void (^completion)(NSString* _Nullable path)))handler {
  drift::g_destination_handler = [handler copy];
}

+ (BOOL)controlDownload:(uint32_t)identifier action:(DriftDownloadControl)action {
  download::DownloadItem* item = drift::FindDownload(identifier);
  if (!item || item->GetState() != download::DownloadItem::IN_PROGRESS) {
    return NO;
  }
  switch (action) {
    case DriftDownloadControlPause:
      item->Pause();
      break;
    case DriftDownloadControlResume:
      item->Resume(/*user_resume=*/true);
      break;
    case DriftDownloadControlCancel:
      item->Cancel(/*user_cancel=*/true);
      break;
  }
  return YES;
}

@end
