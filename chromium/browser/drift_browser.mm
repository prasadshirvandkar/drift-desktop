// DriftBrowser on Chromium (DriftCEF.h, through chromium/engine/): a WebContents, its NSView in a
// plain container view, and its events sent to the delegate. What isn't here yet is stubbed
// (engine/generate_stubs.py).

#import "drift/engine/DriftCEF.h"

#include <memory>

#include "base/logging.h"
#include "base/strings/sys_string_conversions.h"
#include "chrome/browser/profiles/profile.h"
#include "base/json/json_reader.h"
#include "base/json/json_writer.h"
#include "chrome/browser/favicon/favicon_utils.h"
#include "components/favicon/content/content_favicon_driver.h"
#include "components/favicon/core/favicon_driver_observer.h"
#include "components/find_in_page/find_notification_details.h"
#include "components/find_in_page/find_result_observer.h"
#include "components/find_in_page/find_tab_helper.h"
#include "components/find_in_page/find_types.h"
#include "content/public/browser/devtools_agent_host.h"
#include "ui/gfx/image/image.h"
#include "content/public/browser/devtools_agent_host_client.h"
#include "content/public/browser/host_zoom_map.h"
#include "content/public/browser/navigation_controller.h"
#include "content/public/browser/navigation_entry.h"
#include "content/public/browser/navigation_handle.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "content/public/browser/web_contents_delegate.h"
#include "content/public/browser/web_contents_observer.h"
#include "third_party/blink/public/mojom/window_features/window_features.mojom.h"
#include "ui/base/window_open_disposition.h"
#include "drift/browser/drift_engine_profile.h"
#include "drift/browser/drift_page_methods.h"
#include "drift/browser/drift_engine_unported.h"

// DriftCEF.h's methods not written here are generated stubs in another file
// (engine/generate_stubs.py), which this file's @implementation can't see.
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-property-implementation"
#include "ui/gfx/native_ui_types.h"
#include "url/gurl.h"

@interface DriftBrowser ()
- (void)pageTitleChanged;
- (void)pageURLChanged;
- (void)pageLoadingChanged;
- (void)pageProgress:(double)progress;
- (void)pageCommitted:(BOOL)committed;
- (void)pageFinished;
- (void)pageFailed:(NSString*)url error:(NSInteger)error;
- (void)pageClosedItself;
- (void)devToolsMessage:(NSString*)json;
- (void)pageFound:(NSInteger)count active:(NSInteger)active;
- (void)pageIcon:(NSImage*)image url:(NSString*)url;
- (BOOL)adoptContents:(content::WebContents*)contents;
- (void)pageOpensTab:(NSString*)url background:(BOOL)background;
- (DriftBrowser*)pagePopupHost:(NSString*)url background:(BOOL)background;
@end

namespace drift {

// The WebContents' observer and delegate, forwarding to its DriftBrowser.
class PageEvents : public content::WebContentsObserver, public content::WebContentsDelegate {
 public:
  PageEvents(content::WebContents* contents, DriftBrowser* owner)
      : content::WebContentsObserver(contents), owner_(owner) {
    contents->SetDelegate(this);
  }
  ~PageEvents() override {
    if (web_contents()) {
      web_contents()->SetDelegate(nullptr);
    }
  }

  // WebContentsObserver:
  void TitleWasSet(content::NavigationEntry*) override { [owner_ pageTitleChanged]; }
  void DidStartLoading() override { [owner_ pageLoadingChanged]; }
  void DidStopLoading() override { [owner_ pageLoadingChanged]; }
  void LoadProgressChanged(double progress) override { [owner_ pageProgress:progress]; }
  void DidStartNavigation(content::NavigationHandle* handle) override {
    if (handle->IsInPrimaryMainFrame() && !handle->IsSameDocument()) {
      [owner_ pageCommitted:NO];
    }
  }
  void DidFinishNavigation(content::NavigationHandle* handle) override {
    if (!handle->IsInPrimaryMainFrame()) {
      return;
    }
    if (handle->HasCommitted()) {
      [owner_ pageURLChanged];
      if (!handle->IsSameDocument()) {
        [owner_ pageCommitted:YES];
      }
    }
    if (handle->GetNetErrorCode() != net::OK && !handle->IsSameDocument()) {
      [owner_ pageFailed:base::SysUTF8ToNSString(handle->GetURL().spec())
                   error:handle->GetNetErrorCode()];
    }
  }
  void DidFinishLoad(content::RenderFrameHost* frame, const GURL&) override {
    if (frame->IsInPrimaryMainFrame()) {
      [owner_ pageFinished];
    }
  }

  // WebContentsDelegate:
  void NavigationStateChanged(content::WebContents*, content::InvalidateTypes changed) override {
    if (changed & content::INVALIDATE_TYPE_URL) {
      [owner_ pageURLChanged];
    }
    [owner_ pageLoadingChanged];
  }
  void CloseContents(content::WebContents*) override { [owner_ pageClosedItself]; }

  // Links that open elsewhere: Cmd-click, middle-click, a server redirect to a new tab.
  content::WebContents* OpenURLFromTab(
      content::WebContents* source,
      const content::OpenURLParams& params,
      base::OnceCallback<void(content::NavigationHandle&)> navigation_handle_callback) override {
    if (params.disposition == WindowOpenDisposition::kCurrentTab) {
      content::NavigationController::LoadURLParams load(params);
      source->GetController().LoadURLWithParams(load);
      return source;
    }
    [owner_ pageOpensTab:base::SysUTF8ToNSString(params.url.spec())
              background:params.disposition == WindowOpenDisposition::kNewBackgroundTab];
    return nullptr;
  }

  // window.open and target=_blank: the page Chromium made goes to the popup host Drift gives.
  content::WebContents* AddNewContents(content::WebContents* source,
                                       std::unique_ptr<content::WebContents> new_contents,
                                       const GURL& target_url,
                                       WindowOpenDisposition disposition,
                                       const blink::mojom::WindowFeatures& window_features,
                                       bool user_gesture,
                                       bool* was_blocked) override {
    DriftBrowser* host = [owner_ pagePopupHost:base::SysUTF8ToNSString(target_url.spec())
                                    background:disposition == WindowOpenDisposition::kNewBackgroundTab];
    content::WebContents* contents = new_contents.get();
    if (!host || ![host adoptContents:new_contents.release()]) {
      if (was_blocked) {
        *was_blocked = !host;
      }
      return nullptr;
    }
    return contents;
  }

 private:
  __weak DriftBrowser* owner_;
};

// Chrome's find-in-page and favicon helpers on the page (Chrome attaches them through a tab's
// TabFeatures, which Drift's pages don't have), their results to the DriftBrowser.
class PageHelpers : public find_in_page::FindResultObserver, public favicon::FaviconDriverObserver {
 public:
  PageHelpers(content::WebContents* contents, DriftBrowser* owner) : owner_(owner) {
    find_in_page::FindTabHelper::CreateForWebContents(contents);
    find_ = find_in_page::FindTabHelper::FromWebContents(contents);
    find_->AddObserver(this);
    favicon::CreateContentFaviconDriverForWebContents(contents);
    favicons_ = favicon::ContentFaviconDriver::FromWebContents(contents);
    if (favicons_) {
      favicons_->AddObserver(this);
    }
  }
  ~PageHelpers() override {
    find_->RemoveObserver(this);
    if (favicons_) {
      favicons_->RemoveObserver(this);
    }
  }
  find_in_page::FindTabHelper* find() { return find_; }

  // FindResultObserver:
  void OnFindResultAvailable(content::WebContents*) override {
    const find_in_page::FindNotificationDetails& result = find_->find_result();
    [owner_ pageFound:result.number_of_matches() active:result.active_match_ordinal()];
  }

  // FaviconDriverObserver:
  void OnFaviconUpdated(favicon::FaviconDriver*,
                        NotificationIconType type,
                        const GURL& icon_url,
                        bool,
                        const gfx::Image& image) override {
    if (type == NON_TOUCH_16_DIP && !image.IsEmpty()) {
      [owner_ pageIcon:image.ToNSImage() url:base::SysUTF8ToNSString(icon_url.spec())];
    }
  }

 private:
  __weak DriftBrowser* owner_;
  raw_ptr<find_in_page::FindTabHelper> find_;
  raw_ptr<favicon::ContentFaviconDriver> favicons_;
};

// The page's DevTools session for -sendDevToolsMethod: (CEF's SendDevToolsMessage), trusted as
// CEF's own client is. Attached on first use.
class DevToolsChannel : public content::DevToolsAgentHostClient {
 public:
  DevToolsChannel(content::WebContents* contents, DriftBrowser* owner)
      : owner_(owner), host_(content::DevToolsAgentHost::GetOrCreateFor(contents)) {
    host_->AttachClient(this);
  }
  ~DevToolsChannel() override {
    if (host_) {
      host_->DetachClient(this);
    }
  }
  bool Send(const std::string& json) {
    if (!host_) {
      return false;
    }
    host_->DispatchProtocolMessage(this, base::as_byte_span(json));
    return true;
  }

  // DevToolsAgentHostClient:
  void DispatchProtocolMessage(content::DevToolsAgentHost*, base::span<const uint8_t> message) override {
    [owner_ devToolsMessage:base::SysUTF8ToNSString(std::string(message.begin(), message.end()))];
  }
  void AgentHostClosed(content::DevToolsAgentHost*) override { host_ = nullptr; }
  bool IsTrusted() override { return true; }
  bool MayReadLocalFiles() override { return true; }
  bool AllowUnsafeOperations() override { return true; }

 private:
  __weak DriftBrowser* owner_;
  scoped_refptr<content::DevToolsAgentHost> host_;
};

}  // namespace drift

namespace {
// Every DriftBrowser with a page, for drift::CloseAllPages.
NSHashTable<DriftBrowser*>* LivePages() {
  static NSHashTable<DriftBrowser*>* pages = [NSHashTable weakObjectsHashTable];
  return pages;
}
}  // namespace

void drift::CloseAllPages() {
  for (DriftBrowser* b in LivePages().allObjects) {
    [b close];
  }
}

@implementation DriftBrowser {
  std::unique_ptr<content::WebContents> _contents;
  std::unique_ptr<drift::PageEvents> _events;
  std::unique_ptr<drift::DevToolsChannel> _devTools;
  std::unique_ptr<drift::PageHelpers> _helpers;
  NSMutableDictionary<NSNumber*, void (^)(NSString*, NSString*)>* _pendingDevTools;
  int _nextDevToolsID;
  NSView* _containerView;
  BOOL _incognito;
  NSString* _profilePath;
  NSString* _lastTitle;
  NSString* _lastURL;
  BOOL _lastLoading;
  BOOL _lastBack;
  BOOL _lastForward;
}

#include "drift/engine/gen/DriftBrowser.dynamic.inc"
@synthesize delegate = _delegate;
@synthesize devToolsEventHandler = _devToolsEventHandler;
@synthesize userInfo = _userInfo;
@synthesize hasCommittedLoad = _hasCommittedLoad;
@synthesize isClosed = _isClosed;

- (instancetype)initWithFrame:(NSRect)frame
                          url:(NSString*)url
                     delegate:(id<DriftBrowserDelegate>)delegate
                    incognito:(BOOL)incognito
                  profilePath:(NSString*)profilePath
                      history:(NSDictionary<NSString*, id>*)history {
  // The saved back and forward list goes in before anything loads (Drift.restoreHistory); if it
  // can't, the address loads instead.
  if (!history[@"history"]) {
    return [self initWithFrame:frame url:url delegate:delegate incognito:incognito profilePath:profilePath];
  }
  self = [self initWithFrame:frame url:nil delegate:delegate incognito:incognito profilePath:profilePath];
  if (self && [self ensureContents]) {
    base::DictValue params;
    params.Set("history", base::SysNSStringToUTF8([history[@"history"] description]));
    params.Set("index", [history[@"index"] intValue]);
    base::DictValue result;
    std::string error;
    drift::HandlePageMethod(_contents.get(), "restoreHistory", &params, &result, &error);
    NSInteger count = result.FindInt("restored").value_or(0);
    NSString* failure = error.empty() ? nil : base::SysUTF8ToNSString(error);
    if (failure) {
      LOG(WARNING) << "Drift engine: history not restored (" << error << "), loading the address";
      [self loadURL:url];
    }
    // As CEF's bridge reports it: once the caller has the page.
    __weak DriftBrowser* weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
      DriftBrowser* strongSelf = weakSelf;
      id<DriftBrowserDelegate> d = strongSelf.delegate;
      if ([d respondsToSelector:@selector(browser:didRestoreHistoryEntries:error:)]) {
        [d browser:strongSelf didRestoreHistoryEntries:count error:count > 0 ? nil : (failure ?: @"nothing restored")];
      }
    });
  }
  return self;
}

- (instancetype)initWithFrame:(NSRect)frame url:(NSString*)url delegate:(id<DriftBrowserDelegate>)delegate {
  return [self initWithFrame:frame url:url delegate:delegate incognito:NO profilePath:nil];
}

- (instancetype)initWithFrame:(NSRect)frame
                          url:(NSString*)url
                     delegate:(id<DriftBrowserDelegate>)delegate
                    incognito:(BOOL)incognito {
  return [self initWithFrame:frame url:url delegate:delegate incognito:incognito profilePath:nil];
}

- (instancetype)initWithFrame:(NSRect)frame
                          url:(NSString*)url
                     delegate:(id<DriftBrowserDelegate>)delegate
                    incognito:(BOOL)incognito
                  profilePath:(NSString*)profilePath {
  if ((self = [super init])) {
    _delegate = delegate;
    _incognito = incognito;
    _profilePath = [profilePath copy];
    _containerView = [[NSView alloc] initWithFrame:frame];
    _containerView.autoresizesSubviews = YES;
    _lastTitle = @"";
    _lastURL = @"";
    // With no address this is a popup host: it waits for the page Chromium makes for a
    // window.open (-adoptContents:), as CEF's bridge does. A load makes a page of its own.
    if (url.length) {
      [self loadURL:url];
    }
  }
  return self;
}

// The page's WebContents in the container view, its events to the delegate.
- (void)takeContents:(content::WebContents*)contents {
  _contents.reset(contents);
  _events = std::make_unique<drift::PageEvents>(_contents.get(), self);
  [LivePages() addObject:self];
  _helpers = std::make_unique<drift::PageHelpers>(_contents.get(), self);
  NSView* page = _contents->GetNativeView().GetNativeNSView();
  page.frame = _containerView.bounds;
  page.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  [_containerView addSubview:page];
}

- (BOOL)ensureContents {
  if (_contents) {
    return YES;
  }
  Profile* profile = _isClosed ? nullptr : drift::EngineProfile(_incognito);
  if (!profile) {
    return NO;
  }
  [self takeContents:content::WebContents::Create(content::WebContents::CreateParams(profile)).release()];
  return YES;
}

// A popup host takes the page Chromium made for a window.open or target=_blank link: the opener
// keeps its window.opener. NO when this one has a page already.
- (BOOL)adoptContents:(content::WebContents*)contents {
  if (_contents || _isClosed) {
    return NO;
  }
  [self takeContents:contents];
  return YES;
}

- (void)dealloc {
  [self close];
}

// MARK: DevTools

- (void)sendDevToolsMethod:(NSString*)method
                    params:(NSString*)params
                completion:(void (^)(NSString* _Nullable, NSString* _Nullable))completion {
  if (!_contents) {
    completion(nil, @"no browser");
    return;
  }
  // Drift's own methods are answered here (drift_page_methods.h), as the CEF patches answer them.
  for (NSString* domain in @[ @"Drift.", @"Cra." ]) {
    if (![method hasPrefix:domain]) {
      continue;
    }
    std::optional<base::DictValue> parsed =
        params.length ? base::JSONReader::ReadDict(base::SysNSStringToUTF8(params), base::JSON_PARSE_RFC)
                      : std::nullopt;
    base::DictValue result;
    std::string error;
    std::string name = base::SysNSStringToUTF8([method substringFromIndex:domain.length]);
    if (!drift::HandlePageMethod(_contents.get(), name, parsed ? &*parsed : nullptr, &result, &error)) {
      drift::Unported([@"DevTools method " stringByAppendingString:method]);
      error = "not available on this engine yet";
    }
    BOOL ok = error.empty();
    NSString* reply = ok ? base::SysUTF8ToNSString(base::WriteJson(result).value_or("{}"))
                         : [NSString stringWithFormat:@"{\"message\":\"%s\"}", error.c_str()];
    void (^done)(NSString*, NSString*) = [completion copy];
    dispatch_async(dispatch_get_main_queue(), ^{
      ok ? done(reply, nil) : done(nil, reply);
    });
    return;
  }
  if (!_devTools) {
    _devTools = std::make_unique<drift::DevToolsChannel>(_contents.get(), self);
    _pendingDevTools = [NSMutableDictionary dictionary];
  }
  // Clear of the ids DevTools' own clients use, as CEF's bridge does.
  int messageID = ++_nextDevToolsID + 100000;
  _pendingDevTools[@(messageID)] = [completion copy];
  NSString* message = [NSString stringWithFormat:@"{\"id\":%d,\"method\":\"%@\",\"params\":%@}", messageID, method,
                                                 params.length ? params : @"{}"];
  if (!_devTools->Send(base::SysNSStringToUTF8(message))) {
    [_pendingDevTools removeObjectForKey:@(messageID)];
    completion(nil, @"DevTools session closed");
  }
}

// A reply or an event from the page's DevTools session.
- (void)devToolsMessage:(NSString*)json {
  NSDictionary* message = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding]
                                                          options:0
                                                            error:nil];
  if (![message isKindOfClass:[NSDictionary class]]) {
    return;
  }
  NSString* (^encode)(id) = ^NSString*(id value) {
    if (!value) {
      return @"{}";
    }
    NSData* data = [NSJSONSerialization dataWithJSONObject:value options:0 error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"{}";
  };
  if (NSNumber* messageID = message[@"id"]) {
    void (^done)(NSString*, NSString*) = _pendingDevTools[messageID];
    [_pendingDevTools removeObjectForKey:messageID];
    if (!done) {
      return;
    }
    NSString* result = message[@"error"] ? nil : encode(message[@"result"]);
    NSString* error = message[@"error"] ? encode(message[@"error"]) : nil;
    dispatch_async(dispatch_get_main_queue(), ^{
      done(result, error);
    });
    return;
  }
  NSString* method = message[@"method"];
  if (method && _devToolsEventHandler) {
    _devToolsEventHandler(method, encode(message[@"params"]));
  }
}

// MARK: State

// Before a page reports its background: black while websites are dark, white while light. Phase 3
// follows Drift's website appearance setting (+[DriftCEFRuntime setWebsiteAppearance:]); until
// then, the app's appearance.
+ (NSColor*)pageCanvasColor {
  NSAppearanceName name =
      [NSApp.effectiveAppearance bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
  return [name isEqualToString:NSAppearanceNameDarkAqua] ? NSColor.blackColor : NSColor.whiteColor;
}

- (NSView*)containerView { return _containerView; }
- (NSWindow*)hostWindow { return nil; }
- (BOOL)isCreated { return _contents != nullptr; }
- (BOOL)isIncognito { return _incognito; }
- (NSString*)profilePath { return _profilePath; }
- (NSString*)currentURL {
  return _contents ? base::SysUTF8ToNSString(_contents->GetLastCommittedURL().spec()) : @"";
}
- (NSString*)currentTitle {
  return _contents ? base::SysUTF16ToNSString(_contents->GetTitle()) : @"";
}
- (BOOL)isLoading { return _contents && _contents->IsLoading(); }
- (BOOL)canGoBack { return _contents && _contents->GetController().CanGoBack(); }
- (BOOL)canGoForward { return _contents && _contents->GetController().CanGoForward(); }

// MARK: Actions

- (void)loadURL:(NSString*)url {
  if (![self ensureContents]) {
    return;
  }
  GURL gurl(base::SysNSStringToUTF8(url));
  if (!gurl.is_valid()) {
    return;
  }
  content::NavigationController::LoadURLParams params(gurl);
  params.transition_type = ui::PAGE_TRANSITION_TYPED;
  _contents->GetController().LoadURLWithParams(params);
}

- (void)goBack {
  if (self.canGoBack) {
    _contents->GetController().GoBack();
  }
}

- (void)goForward {
  if (self.canGoForward) {
    _contents->GetController().GoForward();
  }
}

- (void)reload {
  if (_contents) {
    _contents->GetController().Reload(content::ReloadType::NORMAL, true);
  }
}

- (void)reloadIgnoringCache {
  if (_contents) {
    _contents->GetController().Reload(content::ReloadType::BYPASSING_CACHE, true);
  }
}

- (void)stopLoading {
  if (_contents) {
    _contents->Stop();
  }
}

- (void)setFocused:(BOOL)focused {
  if (_contents && focused) {
    _contents->Focus();
  }
}

- (double)zoomLevel { return _contents ? content::HostZoomMap::GetZoomLevel(_contents.get()) : 0; }

- (void)setZoomLevel:(double)level {
  if (_contents) {
    content::HostZoomMap::SetZoomLevel(_contents.get(), level);
  }
}

- (void)setAudioMuted:(BOOL)muted {
  if (_contents) {
    _contents->SetAudioMuted(muted);
  }
}

- (void)executeJavaScript:(NSString*)script {
  if (!_contents) {
    return;
  }
  _contents->GetPrimaryMainFrame()->ExecuteJavaScriptForTests(
      base::SysNSStringToUTF16(script), base::NullCallback(), content::ISOLATED_WORLD_ID_GLOBAL);
}

- (void)setPageVisible:(BOOL)visible {
  if (!_contents) {
    return;
  }
  if (visible) {
    _contents->WasShown();
  } else {
    _contents->WasHidden();
  }
}

- (void)close {
  if (_isClosed) {
    return;
  }
  _isClosed = YES;
  _devTools.reset();
  _helpers.reset();
  NSDictionary<NSNumber*, void (^)(NSString*, NSString*)>* waiting = [_pendingDevTools copy];
  [_pendingDevTools removeAllObjects];
  for (NSNumber* key in waiting) {
    waiting[key](nil, @"page closed");
  }
  _events.reset();
  if (_contents) {
    [_contents->GetNativeView().GetNativeNSView() removeFromSuperview];
    _contents.reset();
  }
}

// MARK: Events (from drift::PageEvents)

- (void)pageTitleChanged {
  NSString* title = self.currentTitle;
  if ([title isEqualToString:_lastTitle]) {
    return;
  }
  _lastTitle = title;
  if ([_delegate respondsToSelector:@selector(browser:didChangeTitle:)]) {
    [_delegate browser:self didChangeTitle:title];
  }
}

- (void)pageURLChanged {
  NSString* url = self.currentURL;
  if ([url isEqualToString:_lastURL]) {
    return;
  }
  _lastURL = url;
  if ([_delegate respondsToSelector:@selector(browser:didChangeURL:)]) {
    [_delegate browser:self didChangeURL:url];
  }
}

- (void)pageLoadingChanged {
  BOOL loading = self.isLoading, back = self.canGoBack, forward = self.canGoForward;
  if (loading == _lastLoading && back == _lastBack && forward == _lastForward) {
    return;
  }
  _lastLoading = loading;
  _lastBack = back;
  _lastForward = forward;
  if ([_delegate respondsToSelector:@selector(browser:didChangeLoading:canGoBack:canGoForward:)]) {
    [_delegate browser:self didChangeLoading:loading canGoBack:back canGoForward:forward];
  }
}

- (void)pageProgress:(double)progress {
  if ([_delegate respondsToSelector:@selector(browser:didChangeProgress:)]) {
    [_delegate browser:self didChangeProgress:progress];
  }
}

- (void)pageCommitted:(BOOL)committed {
  _hasCommittedLoad = committed;
  if ([_delegate respondsToSelector:@selector(browser:didChangeCommittedLoad:)]) {
    [_delegate browser:self didChangeCommittedLoad:committed];
  }
}

- (void)pageFinished {
  content::NavigationEntry* entry = _contents ? _contents->GetController().GetLastCommittedEntry() : nullptr;
  NSInteger status = entry ? entry->GetHttpStatusCode() : 0;
  if ([_delegate respondsToSelector:@selector(browser:didFinishLoadingURL:title:statusCode:)]) {
    [_delegate browser:self didFinishLoadingURL:self.currentURL title:self.currentTitle statusCode:status];
  }
}

- (void)pageFailed:(NSString*)url error:(NSInteger)error {
  if ([_delegate respondsToSelector:@selector(browser:didFailLoadingURL:errorCode:)]) {
    [_delegate browser:self didFailLoadingURL:url errorCode:error];
  }
}

- (void)pageOpensTab:(NSString*)url background:(BOOL)background {
  if ([_delegate respondsToSelector:@selector(browser:requestsNewTabWithURL:inBackground:)]) {
    [_delegate browser:self requestsNewTabWithURL:url inBackground:background];
  }
}

- (DriftBrowser*)pagePopupHost:(NSString*)url background:(BOOL)background {
  if ([_delegate respondsToSelector:@selector(browser:popupHostForURL:inBackground:)]) {
    return [_delegate browser:self popupHostForURL:url inBackground:background];
  }
  return nil;
}

- (void)findText:(NSString*)text forward:(BOOL)forward matchCase:(BOOL)matchCase findNext:(BOOL)findNext {
  if (_helpers && text.length) {
    _helpers->find()->StartFinding(base::SysNSStringToUTF16(text), forward, matchCase, /*find_match=*/true);
  }
}

- (void)stopFinding:(BOOL)clearSelection {
  if (_helpers) {
    _helpers->find()->StopFinding(clearSelection ? find_in_page::SelectionAction::kClear
                                                 : find_in_page::SelectionAction::kKeep);
  }
}

- (void)pageFound:(NSInteger)count active:(NSInteger)active {
  if ([_delegate respondsToSelector:@selector(browser:didFindMatches:activeMatch:)]) {
    [_delegate browser:self didFindMatches:count activeMatch:active];
  }
}

- (void)pageIcon:(NSImage*)image url:(NSString*)url {
  if (image && [_delegate respondsToSelector:@selector(browser:didLoadFavicon:forURL:)]) {
    [_delegate browser:self didLoadFavicon:image forURL:url];
  }
}

- (void)pageClosedItself {
  [self close];
  if ([_delegate respondsToSelector:@selector(browserDidClose:)]) {
    [_delegate browserDidClose:self];
  }
}

@end
