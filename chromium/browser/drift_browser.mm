// DriftBrowser on Chromium (DriftCEF.h, through chromium/engine/): a WebContents, its NSView in a
// plain container view, and its events sent to the delegate. What isn't here yet is stubbed
// (engine/generate_stubs.py).

#import "drift/engine/DriftCEF.h"

#include <memory>

#include "base/strings/sys_string_conversions.h"
#include "chrome/browser/profiles/profile.h"
#include "content/public/browser/host_zoom_map.h"
#include "content/public/browser/navigation_controller.h"
#include "content/public/browser/navigation_entry.h"
#include "content/public/browser/navigation_handle.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "content/public/browser/web_contents_delegate.h"
#include "content/public/browser/web_contents_observer.h"
#include "drift/browser/drift_engine_profile.h"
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

 private:
  __weak DriftBrowser* owner_;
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
@synthesize userInfo = _userInfo;
@synthesize hasCommittedLoad = _hasCommittedLoad;
@synthesize isClosed = _isClosed;

- (instancetype)initWithFrame:(NSRect)frame
                          url:(NSString*)url
                     delegate:(id<DriftBrowserDelegate>)delegate
                    incognito:(BOOL)incognito
                  profilePath:(NSString*)profilePath
                      history:(NSDictionary<NSString*, id>*)history {
  // Phase 3 puts the saved back and forward list in; until then the page loads its address.
  if (history) {
    drift::Unported(@"-[DriftBrowser initWithFrame:url:delegate:incognito:profilePath:history:] history");
  }
  return [self initWithFrame:frame url:url delegate:delegate incognito:incognito profilePath:profilePath];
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
    Profile* profile = drift::EngineProfile(incognito);
    if (profile) {
      content::WebContents::CreateParams params(profile);
      _contents = content::WebContents::Create(params);
      _events = std::make_unique<drift::PageEvents>(_contents.get(), self);
      [LivePages() addObject:self];
      NSView* page = _contents->GetNativeView().GetNativeNSView();
      page.frame = _containerView.bounds;
      page.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
      [_containerView addSubview:page];
      if (url.length) {
        [self loadURL:url];
      }
    }
  }
  return self;
}

- (void)dealloc {
  [self close];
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
  if (!_contents) {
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

- (void)pageClosedItself {
  [self close];
  if ([_delegate respondsToSelector:@selector(browserDidClose:)]) {
    [_delegate browserDidClose:self];
  }
}

@end
