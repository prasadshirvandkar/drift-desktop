// DriftBrowser on Chromium (DriftCEF.h, through chromium/engine/): a WebContents, its NSView in a
// plain container view, and its events sent to the delegate. What isn't here yet is stubbed
// (engine/generate_stubs.py).

#import "drift/engine/DriftCEF.h"

#include <array>
#include <memory>

#include "base/auto_reset.h"
#include "base/functional/bind.h"
#include "base/logging.h"
#include "base/task/sequenced_task_runner.h"
#include "base/files/file_path.h"
#include "base/strings/sys_string_conversions.h"
#include "chrome/browser/ui/autofill/autofill_client_provider.h"
#include "chrome/browser/ui/autofill/autofill_client_provider_factory.h"
#include "chrome/browser/profiles/profile.h"
#include "base/json/json_reader.h"
#include "base/json/json_writer.h"
#include "chrome/browser/content_settings/host_content_settings_map_factory.h"
#include "chrome/browser/favicon/favicon_utils.h"
#include "chrome/browser/media/webrtc/media_capture_devices_dispatcher.h"
#include "chrome/browser/media/webrtc/media_stream_capture_indicator.h"
#include "components/webrtc/media_capture_indicator.h"
#include "chrome/browser/picture_in_picture/picture_in_picture_window_manager.h"
#include "chrome/browser/printing/print_view_manager_common.h"
#include "chrome/browser/printing/printing_init.h"
#include "components/blocked_content/popup_blocker_tab_helper.h"
#include "components/content_settings/core/browser/host_content_settings_map.h"
#include "components/permissions/permission_prompt.h"
#include "components/permissions/permission_request.h"
#include "components/permissions/permission_request_manager.h"
#include "components/permissions/permission_uma_constants.h"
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
#include "content/public/browser/keyboard_event_processing_result.h"
#include "content/public/browser/ssl_status.h"
#include "net/cert/x509_certificate.h"
#include "net/cert/x509_util.h"
#include "content/public/browser/web_contents_observer.h"
#include "components/input/native_web_keyboard_event.h"
#include "third_party/blink/public/mojom/frame/fullscreen.mojom.h"
#include "third_party/blink/public/mojom/window_features/window_features.mojom.h"
#include "ui/base/window_open_disposition.h"
#include "drift/browser/drift_engine_profile.h"
#include "drift/browser/drift_infobars.h"
#include "drift/browser/drift_page_methods.h"
#include "drift/browser/drift_tab.h"
#include "drift/browser/drift_menu.h"
#include "drift/browser/drift_runtime.h"
#include "drift/browser/drift_window_tabs.h"
#include "drift/browser/drift_modal_dialogs.h"
#include "drift/browser/drift_web_store.h"
#include "chrome/browser/translate/chrome_translate_client.h"
#include "drift/browser/drift_dialogs.h"
#include "chrome/browser/file_select_helper.h"
#include "chrome/browser/ui/prefs/prefs_tab_helper.h"
#include "drift/browser/drift_downloads.h"
#include "base/functional/callback_helpers.h"
#include "components/download/public/common/download_item.h"
#include "content/public/browser/browser_context.h"
#include "content/public/browser/context_menu_params.h"
#include "content/public/browser/download_manager.h"
#include "content/public/browser/download_request_utils.h"
#include "content/public/browser/file_select_listener.h"
#include "net/traffic_annotation/network_traffic_annotation.h"
#include "third_party/blink/public/mojom/choosers/file_chooser.mojom.h"
#include "extensions/browser/view_type_utils.h"
#include "extensions/common/mojom/view_type.mojom.h"
#include "drift/browser/drift_engine_unported.h"

// DriftCEF.h's methods not written here are generated stubs in another file
// (engine/generate_stubs.py), which this file's @implementation can't see.
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-property-implementation"
// The classes' methods are spread over the engine's files by design.
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"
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
- (void)pageAudible:(BOOL)audible;
- (void)pageCapture:(BOOL)capturing;
- (void)pageFullscreen:(BOOL)fullscreen;
- (BOOL)pageKey:(NSEvent*)event unhandled:(BOOL)unhandled;
- (void)pageNavigating:(NSString*)url started:(BOOL)started;
- (void)pageThemeColor:(NSString*)hex;
- (void)pageStatus:(NSString*)text;
- (void)pageFocused;
- (void)pagePictureInPicture:(BOOL)active;
- (void)pageMediaPlaying:(BOOL)playing;
- (BOOL)pageAppLink:(NSString*)url userGesture:(BOOL)userGesture;
- (void)pageProcessEvent:(NSString*)kind detail:(NSString*)detail;
- (void)pageAsks:(NSString*)origin kinds:(NSUInteger)kinds completion:(void (^)(BOOL))completion;
- (void)pageWithdrewRequest;
- (BOOL)adoptContents:(content::WebContents*)contents;
- (content::WebContents*)webContents;
- (void)pageOpensTab:(NSString*)url background:(BOOL)background;
- (DriftBrowser*)pagePopupHost:(NSString*)url background:(BOOL)background;
- (BOOL)pageContextMenu:(content::RenderFrameHost&)frame params:(const content::ContextMenuParams&)params;
@end

namespace drift {

// A page's WebContents: owned by its DriftBrowser, or by its window's tab strip while it's in one
// (drift_window_tabs.mm), the DriftBrowser keeping the pointer.
class OwnedPage {
 public:
  content::WebContents* get() const { return page_; }
  content::WebContents* operator->() const { return page_; }
  explicit operator bool() const { return page_ != nullptr; }
  void reset(content::WebContents* contents = nullptr) {
    page_ = contents;
    owned_.reset(contents);
  }
  std::unique_ptr<content::WebContents> TakeForStrip() { return std::move(owned_); }
  // A page Chrome made in a strip (an extension's chrome.tabs.create): the strip keeps it.
  void AdoptInStrip(content::WebContents* contents) {
    owned_.reset();
    page_ = contents;
  }
  bool InStrip() const { return page_ && !owned_; }
  void ReturnFromStrip(std::unique_ptr<content::WebContents> contents) {
    owned_ = std::move(contents);
    page_ = owned_.get();
  }

 private:
  std::unique_ptr<content::WebContents> owned_;
  raw_ptr<content::WebContents> page_ = nullptr;
};

}  // namespace drift

// The page's place in Drift's view tree: in a window, its tab joins that window's tab strip.
@interface DriftPageContainerView : NSView
@property(nonatomic, weak) DriftBrowser* page;
@end

// content's WebContentsOcclusionCheckerMac, by name (it isn't in content's public API).
@protocol DriftOcclusionChecker <NSObject>
+ (id<DriftOcclusionChecker>)sharedInstance;
- (void)scheduleOcclusionStateUpdates;
@end

namespace {

// Chromium works out whether a window is covered only when a window moves, reorders or macOS
// reports a change, and until then calls each of its pages visible: a page put in a window that
// is already covered (Drift opened behind other apps, a tab made while the window was) stayed
// "visible" without drawing a frame, so it took no input for 4 s after loading (paint holding)
// and no new size. A pass over the windows makes it occluded, then hidden, as Chrome's tabs are.
void UpdatePageOcclusion() {
  Class checker = NSClassFromString(@"WebContentsOcclusionCheckerMac");
  if (![checker respondsToSelector:@selector(sharedInstance)]) {
    return;
  }
  id<DriftOcclusionChecker> shared = [(id<DriftOcclusionChecker>)checker sharedInstance];
  if ([shared respondsToSelector:@selector(scheduleOcclusionStateUpdates)]) {
    [shared scheduleOcclusionStateUpdates];
  }
}

}  // namespace

@implementation DriftPageContainerView
@synthesize page = _page;
- (void)viewDidMoveToWindow {
  [super viewDidMoveToWindow];
  if (self.window && self.page) {
    drift::PlacePageInWindow(self.page, self.window);
    UpdatePageOcclusion();
  }
}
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
  void OnAudioStateChanged(bool audible) override { [owner_ pageAudible:audible]; }
  void DidStartNavigation(content::NavigationHandle* handle) override {
    if (handle->IsInPrimaryMainFrame() && !handle->IsSameDocument()) {
      [owner_ pageNavigating:base::SysUTF8ToNSString(handle->GetURL().spec()) started:YES];
      [owner_ pageCommitted:NO];
    }
  }
  void DidRedirectNavigation(content::NavigationHandle* handle) override {
    if (handle->IsInPrimaryMainFrame()) {
      [owner_ pageNavigating:base::SysUTF8ToNSString(handle->GetURL().spec()) started:NO];
    }
  }
  void DidChangeThemeColor() override {
    std::optional<SkColor> color = web_contents()->GetThemeColor();
    [owner_ pageThemeColor:color ? [NSString stringWithFormat:@"#%02X%02X%02X", SkColorGetR(*color),
                                                               SkColorGetG(*color), SkColorGetB(*color)]
                                 : @""];
  }
  void OnWebContentsFocused(content::RenderWidgetHost*) override { [owner_ pageFocused]; }
  void PrimaryMainFrameRenderProcessGone(base::TerminationStatus status) override {
    static constexpr std::array<const char*, 8> kNames = {"normal", "abnormal", "killed", "crashed",
                                                          "still-running", "oom", "launch-failed",
                                                          "integrity-failure"};
    size_t i = static_cast<size_t>(status);
    [owner_ pageProcessEvent:@"terminated"
                      detail:i < kNames.size() ? @(kNames[i]) : [NSString stringWithFormat:@"%zu", i]];
  }
  void MediaStartedPlaying(const MediaPlayerInfo&, const content::MediaPlayerId&) override {
    [owner_ pageMediaPlaying:YES];
  }
  void MediaStoppedPlaying(const MediaPlayerInfo&, const content::MediaPlayerId&, MediaStoppedReason) override {
    [owner_ pageMediaPlaying:NO];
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
  void DidFailLoad(content::RenderFrameHost* frame, const GURL&, int error_code) override {
    if (frame->IsInPrimaryMainFrame()) {
      [owner_ pageProcessEvent:@"loadError" detail:[NSString stringWithFormat:@"%d", error_code]];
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
  void RendererUnresponsive(content::WebContents*,
                            content::RenderWidgetHost*,
                            base::RepeatingClosure) override {
    [owner_ pageProcessEvent:@"unresponsive" detail:@""];
  }
  void RendererResponsive(content::WebContents*, content::RenderWidgetHost*) override {
    [owner_ pageProcessEvent:@"responsive" detail:@""];
  }

  // Drift's reserved shortcuts before the page sees them; the rest once the page leaves them.
  content::KeyboardEventProcessingResult PreHandleKeyboardEvent(
      content::WebContents*,
      const input::NativeWebKeyboardEvent& event) override {
    NSEvent* e = event.os_event.Get();
    if (event.GetType() != blink::WebInputEvent::Type::kRawKeyDown || !e || e.type != NSEventTypeKeyDown) {
      return content::KeyboardEventProcessingResult::NOT_HANDLED;
    }
    return [owner_ pageKey:e unhandled:NO] ? content::KeyboardEventProcessingResult::HANDLED
                                           : content::KeyboardEventProcessingResult::NOT_HANDLED;
  }
  bool HandleKeyboardEvent(content::WebContents*, const input::NativeWebKeyboardEvent& event) override {
    NSEvent* e = event.os_event.Get();
    if (event.GetType() != blink::WebInputEvent::Type::kRawKeyDown || !e || e.type != NSEventTypeKeyDown) {
      return false;
    }
    return [owner_ pageKey:e unhandled:YES];
  }

  // The link under the pointer, for Drift's status bubble.
  void UpdateTargetURL(content::WebContents*, const GURL& url) override {
    [owner_ pageStatus:url.is_empty() ? @"" : base::SysUTF8ToNSString(url.spec())];
  }

  // Element fullscreen (a video): Drift fills the window with the page's card.
  void EnterFullscreenModeForTab(content::RenderFrameHost*, const blink::mojom::FullscreenOptions&) override {
    fullscreen_ = true;
    [owner_ pageFullscreen:YES];
  }
  void ExitFullscreenModeForTab(content::WebContents*) override {
    fullscreen_ = false;
    [owner_ pageFullscreen:NO];
  }
  bool IsFullscreenForTabOrPending(const content::WebContents*) override { return fullscreen_; }

  // Picture in Picture: a page gets it only through its delegate, which hands the video to
  // Chrome's window manager, as Chrome's browser does.
  content::PictureInPictureResult EnterPictureInPicture(content::WebContents* contents) override {
    content::PictureInPictureResult result =
        PictureInPictureWindowManager::GetInstance()->EnterVideoPictureInPicture(contents);
    if (result == content::PictureInPictureResult::kSuccess) {
      [owner_ pagePictureInPicture:YES];
    }
    return result;
  }
  void ExitPictureInPicture() override {
    PictureInPictureWindowManager::GetInstance()->ExitPictureInPicture();
    [owner_ pagePictureInPicture:NO];
  }

  // Chrome's page menu, unless Drift takes the right-click (agent pages, MCP clients, the test hook).
  bool HandleContextMenu(content::RenderFrameHost& frame, const content::ContextMenuParams& params) override {
    return [owner_ pageContextMenu:frame params:params];
  }
  // Agent pages' alert(), confirm() and prompt() return at once, as CEF's windowless pages' did.
  bool ShouldSuppressDialogs(content::WebContents*) override { return owner_.isAgent; }
  content::JavaScriptDialogManager* GetJavaScriptDialogManager(content::WebContents*) override {
    return drift::PageDialogs();
  }
  // Chrome's file picker, a sheet on the page's window; agent pages never show one.
  void RunFileChooser(content::RenderFrameHost* frame,
                      scoped_refptr<content::FileSelectListener> listener,
                      const blink::mojom::FileChooserParams& params) override {
    if (owner_.isAgent) {
      listener->FileSelectionCanceled();
      return;
    }
    FileSelectHelper::RunFileChooser(frame, std::move(listener), params);
  }
  void EnumerateDirectory(content::WebContents* contents,
                          scoped_refptr<content::FileSelectListener> listener,
                          const base::FilePath& path) override {
    if (owner_.isAgent) {
      listener->FileSelectionCanceled();
      return;
    }
    FileSelectHelper::EnumerateDirectory(contents, std::move(listener), path);
  }
  // Camera and microphone: Chrome's dispatcher asks through the permission prompt (DriftPrompt);
  // agent pages get none.
  void RequestMediaAccessPermission(content::WebContents* contents,
                                    const content::MediaStreamRequest& request,
                                    content::MediaResponseCallback callback) override {
    if (owner_.isAgent) {
      std::move(callback).Run(blink::mojom::StreamDevicesSet(),
                              blink::mojom::MediaStreamRequestResult::PERMISSION_DENIED, nullptr);
      return;
    }
    MediaCaptureDevicesDispatcher::GetInstance()->ProcessMediaAccessRequest(contents, request, std::move(callback),
                                                                            nullptr);
  }
  bool CheckMediaAccessPermission(content::RenderFrameHost* frame,
                                  const url::Origin& origin,
                                  blink::mojom::MediaStreamType type) override {
    return MediaCaptureDevicesDispatcher::GetInstance()->CheckMediaAccessPermission(frame, origin, type);
  }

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
    if (!params.url.SchemeIsHTTPOrHTTPS() && !params.url.SchemeIsFile() &&
        [owner_ pageAppLink:base::SysUTF8ToNSString(params.url.spec()) userGesture:params.user_gesture]) {
      return nullptr;
    }
    if (OpensSplitPane(params.url, params.disposition, params.user_gesture)) {
      return nullptr;
    }
    // Option-click: Chrome saves the link; Arc opens it in Split View (#298).
    if (params.disposition == WindowOpenDisposition::kSaveToDisk && params.user_gesture &&
        [owner_.delegate respondsToSelector:@selector(browser:opensSplitForDownloadURL:clickModifiers:clickAge:)] &&
        [owner_.delegate browser:owner_
              opensSplitForDownloadURL:base::SysUTF8ToNSString(params.url.spec())
                        clickModifiers:NSEventModifierFlagOption
                              clickAge:0]) {
      return nullptr;
    }
    // Shift-click (Chrome: a new window) may open in a Peek.
    id<DriftBrowserDelegate> delegate = owner_.delegate;
    if (params.user_gesture && params.disposition == WindowOpenDisposition::kNewWindow &&
        [delegate respondsToSelector:@selector(browser:opensPeekForURL:shiftClick:newTab:)] &&
        [delegate browser:owner_ opensPeekForURL:base::SysUTF8ToNSString(params.url.spec()) shiftClick:YES newTab:NO]) {
      return nullptr;
    }
    [owner_ pageOpensTab:base::SysUTF8ToNSString(params.url.spec())
              background:params.disposition == WindowOpenDisposition::kNewBackgroundTab];
    return nullptr;
  }

  // Chromium makes an Option-clicked link a download of it; Arc opens it in Split View (#298). The
  // click that asked is the last one in this page, a moment ago.
  void CanDownload(const GURL& url, const std::string&, base::OnceCallback<void(bool)> callback) override {
    DriftBrowser* page = owner_;
    id<DriftBrowserDelegate> delegate = page.delegate;
    if ([delegate respondsToSelector:@selector(browser:opensSplitForDownloadURL:clickModifiers:clickAge:)]) {
      NSUInteger modifiers = 0;
      NSTimeInterval age = -1;
      drift::TakeLastPressIn(page.containerView, &modifiers, &age);
      if ([delegate browser:page
              opensSplitForDownloadURL:base::SysUTF8ToNSString(url.spec())
                        clickModifiers:modifiers
                              clickAge:age]) {
        drift::ForgetLastPress();
        std::move(callback).Run(false);
        return;
      }
    }
    std::move(callback).Run(true);
  }

  // window.focus(), or clients.focus() from a notification click: the page asks for its tab.
  void ActivateContents(content::WebContents*) override {
    DriftBrowser* page = owner_;
    if ([page.delegate respondsToSelector:@selector(browserRequestsActivation:byPage:)]) {
      dispatch_async(dispatch_get_main_queue(), ^{
        [page.delegate browserRequestsActivation:page byPage:YES];
      });
    }
  }

  // A link opened in Split View (Chrome's split view): Drift's split pane, for web pages.
  bool OpensSplitPane(const GURL& url, WindowOpenDisposition disposition, bool user_gesture) {
    id<DriftBrowserDelegate> delegate = owner_.delegate;
    if (!user_gesture || disposition != WindowOpenDisposition::kNewSplitView || !url.SchemeIsHTTPOrHTTPS() ||
        ![delegate respondsToSelector:@selector(browser:requestsSplitPaneWithURL:)]) {
      return false;
    }
    __weak DriftBrowser* page = owner_;
    NSString* address = base::SysUTF8ToNSString(url.spec());
    dispatch_async(dispatch_get_main_queue(), ^{
      DriftBrowser* b = page;
      [b.delegate browser:b requestsSplitPaneWithURL:address];
    });
    return true;
  }

  // window.open and target=_blank: the page Chromium made goes to the popup host Drift gives.
  content::WebContents* AddNewContents(content::WebContents* source,
                                       std::unique_ptr<content::WebContents> new_contents,
                                       const GURL& target_url,
                                       WindowOpenDisposition disposition,
                                       const blink::mojom::WindowFeatures& window_features,
                                       bool user_gesture,
                                       bool* was_blocked) override {
    // Another app's address (spotify:): Drift's "Open <app>?" takes it, before any tab (#207).
    if (!target_url.SchemeIsHTTPOrHTTPS() && !target_url.SchemeIsFile() && !target_url.IsAboutBlank() &&
        [owner_ pageAppLink:base::SysUTF8ToNSString(target_url.spec()) userGesture:user_gesture]) {
      return nullptr;
    }
    if (OpensSplitPane(target_url, disposition, user_gesture)) {
      return nullptr;
    }
    // A target=_blank link the user clicked (Shift-clicked: a new window) may open in a Peek; a
    // window.open with features (a sign-in pop-up) is kNewPopup and stays one.
    id<DriftBrowserDelegate> delegate = owner_.delegate;
    if (user_gesture &&
        (disposition == WindowOpenDisposition::kNewForegroundTab || disposition == WindowOpenDisposition::kNewWindow) &&
        [delegate respondsToSelector:@selector(browser:opensPeekForURL:shiftClick:newTab:)] &&
        [delegate browser:owner_
              opensPeekForURL:base::SysUTF8ToNSString(target_url.spec())
                   shiftClick:disposition == WindowOpenDisposition::kNewWindow
                       newTab:disposition == WindowOpenDisposition::kNewForegroundTab]) {
      return nullptr;
    }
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
  bool fullscreen_ = false;
  __weak DriftBrowser* owner_;
};

// Chrome's find-in-page and favicon helpers on the page (Chrome attaches them through a tab's
// TabFeatures, which Drift's pages don't have), their results to the DriftBrowser.
class PageHelpers : public find_in_page::FindResultObserver,
                    public favicon::FaviconDriverObserver,
                    public webrtc::MediaCaptureIndicator::Observer {
 public:
  PageHelpers(content::WebContents* contents, DriftBrowser* owner) : owner_(owner) {
    // Chrome's autofill client, which Chrome's tabs get from TabFeatures and extension popups
    // from ExtensionViewHost: chrome://settings reads it while it builds its WebUI, and a page
    // without one crashed there (accept-languages, settings-on-startup, page-history-webui).
    autofill::AutofillClientProviderFactory::GetForProfile(
        Profile::FromBrowserContext(contents->GetBrowserContext()))
        .CreateClientForWebContents(contents);
    find_in_page::FindTabHelper::CreateForWebContents(contents);
    find_ = find_in_page::FindTabHelper::FromWebContents(contents);
    find_->AddObserver(this);
    favicon::CreateContentFaviconDriverForWebContents(contents);
    favicons_ = favicon::ContentFaviconDriver::FromWebContents(contents);
    if (favicons_) {
      favicons_->AddObserver(this);
    }
    contents_ = contents;
    capture_ = MediaCaptureDevicesDispatcher::GetInstance()->GetMediaStreamCaptureIndicator();
    capture_->AddObserver(this);
  }
  ~PageHelpers() override {
    capture_->RemoveObserver(this);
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

  // webrtc::MediaCaptureIndicator::Observer: the page's camera or microphone, as Chrome's tab
  // recording indicator counts them.
  void OnIsCapturingVideoChanged(content::WebContents* contents, bool) override { CaptureChanged(contents); }
  void OnIsCapturingAudioChanged(content::WebContents* contents, bool) override { CaptureChanged(contents); }
  void CaptureChanged(content::WebContents* contents) {
    if (contents == contents_) {
      [owner_ pageCapture:capture_->IsCapturingUserMedia(contents)];
    }
  }
  bool capturing() const { return capture_->IsCapturingUserMedia(contents_); }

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
  raw_ptr<content::WebContents> contents_;
  scoped_refptr<MediaStreamCaptureIndicator> capture_;
};

// The requests a Drift prompt is answering, while its Accept or Deny runs.
const permissions::PermissionPrompt::Delegate* g_answering_prompt = nullptr;

// Chrome's permission requests on Drift's sheet: the request goes to the delegate's
// -browser:requestsPermissionForOrigin:kinds:completion:, and its answer to Chrome. Destroyed when
// Chrome drops the request (the page navigated or closed), which withdraws Drift's sheet.
class DriftPrompt : public permissions::PermissionPrompt {
 public:
  DriftPrompt(content::WebContents* contents, Delegate* delegate) : delegate_(delegate->GetWeakPtr()) {
    if (g_answering_prompt == delegate) {
      // A page's <usermedia> or <geolocation> element while macOS hasn't given Drift that access:
      // answering runs Chrome's next step for it, which shows the same, already answered requests
      // again (its "allow in System Settings" step). Answering them a second time ran a spent
      // callback (Cra #111, its 0.1.45 crash reports). Drift asks nothing more: the requests finish
      // on the next turn, as Chrome's step does when it closes.
      base::SequencedTaskRunner::GetCurrentDefault()->PostTask(
          FROM_HERE, base::BindOnce(
                         [](base::WeakPtr<Delegate> requests) {
                           if (requests) {
                             requests->FinalizeCurrentRequests();
                           }
                         },
                         delegate_));
      return;
    }
    NSUInteger kinds = 0;
    for (const auto& request : delegate->Requests()) {
      switch (request->request_type()) {
        case permissions::RequestType::kCameraStream:
          kinds |= 1;
          break;
        case permissions::RequestType::kMicStream:
          kinds |= 2;
          break;
        case permissions::RequestType::kGeolocation:
          kinds |= 4;
          break;
        case permissions::RequestType::kNotifications:
          kinds |= 8;
          break;
        default:
          kinds |= 16;
      }
    }
    owner_ = BrowserForContents(contents);
    base::WeakPtr<Delegate> weak = delegate_;
    [owner_ pageAsks:base::SysUTF8ToNSString(url::Origin::Create(delegate->GetRequestingOrigin()).Serialize())
               kinds:kinds
          completion:^(BOOL allowed) {
            if (!weak) {
              return;
            }
            base::AutoReset<const Delegate*> answering(&g_answering_prompt, weak.get());
            PromptOptions options = std::monostate();
            allowed ? weak->Accept(options) : weak->Deny(options);
          }];
  }
  ~DriftPrompt() override { [owner_ pageWithdrewRequest]; }

  // PermissionPrompt:
  bool UpdateAnchor() override { return true; }
  TabSwitchingBehavior GetTabSwitchingBehavior() override { return TabSwitchingBehavior::kKeepPromptAlive; }
  permissions::PermissionPromptDisposition GetPromptDisposition() const override {
    return permissions::PermissionPromptDisposition::ANCHORED_BUBBLE;
  }
  bool IsAskPrompt() const override { return true; }
  std::optional<gfx::Rect> GetViewBoundsInScreen() const override { return std::nullopt; }
  std::vector<permissions::ElementAnchoredBubbleVariant> GetPromptVariants() const override { return {}; }
  std::optional<permissions::feature_params::PermissionElementPromptPosition> GetPromptPosition() const override {
    return std::nullopt;
  }

 private:
  base::WeakPtr<Delegate> delegate_;
  __weak DriftBrowser* owner_;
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
// While drift::CloseAllPages runs (after Chrome's message loop has stopped): pages are deleted at
// once, not on a next turn that won't come before the profiles go.
bool g_closing_all_pages = false;

// Every DriftBrowser with a page, for drift::CloseAllPages.
NSHashTable<DriftBrowser*>* LivePages() {
  static NSHashTable<DriftBrowser*>* pages = [NSHashTable weakObjectsHashTable];
  return pages;
}
}  // namespace

DriftBrowser* drift::BrowserForContents(content::WebContents* contents) {
  for (DriftBrowser* b in LivePages().allObjects) {
    if ([b webContents] == contents) {
      return b;
    }
  }
  return nil;
}

void drift::WatchBlockedPopups() {
  drift::DriftTab::SetBlockedPopupsChangedCallback(base::BindRepeating([](content::WebContents* contents) {
    DriftBrowser* browser = drift::BrowserForContents(contents);
    id<DriftBrowserDelegate> delegate = browser.delegate;
    if (![delegate respondsToSelector:@selector(browser:didChangeBlockedPopups:urls:)]) {
      return;
    }
    NSMutableArray<NSNumber*>* ids = [NSMutableArray array];
    NSMutableArray<NSString*>* urls = [NSMutableArray array];
    if (auto* helper = blocked_content::PopupBlockerTabHelper::FromWebContents(contents)) {
      for (const auto& [popup_id, url] : helper->GetBlockedPopupRequests()) {
        [ids addObject:@(popup_id)];
        [urls addObject:base::SysUTF8ToNSString(url.spec())];
      }
    }
    [delegate browser:browser didChangeBlockedPopups:ids urls:urls];
  }));
}

// A page's translate steps and state (patches/0020) to its delegate, which draws Arc's translate
// UI; a page that isn't Drift's keeps Chrome's.
static bool TranslateStateChanged(content::WebContents* contents, const std::string& json) {
  DriftBrowser* browser = drift::BrowserForContents(contents);
  id<DriftBrowserDelegate> delegate = browser.delegate;
  if (!browser || ![delegate respondsToSelector:@selector(browser:didChangeTranslateState:)]) {
    return false;
  }
  NSString* state = base::SysUTF8ToNSString(json);
  dispatch_async(dispatch_get_main_queue(), ^{
    [delegate browser:browser didChangeTranslateState:state];
  });
  return true;
}

void drift::WatchTranslateStates() {
  ChromeTranslateClient::SetDriftTranslateStateHandler(&TranslateStateChanged);
}

bool drift::IsAgentPage(content::WebContents* contents) {
  return BrowserForContents(contents).isAgent;
}

long drift::LivePageCount() {
  return static_cast<long>(LivePages().allObjects.count);
}

void drift::CloseAllPages() {
  base::AutoReset<bool> now(&g_closing_all_pages, true);
  for (DriftBrowser* b in LivePages().allObjects) {
    [b close];
  }
}

namespace {
// +[DriftCEFRuntime setDocumentStartScript:...]: Page.addScriptToEvaluateOnNewDocument params,
// installed on every page as it's made, as CEF's bridge does.
NSArray<NSString*>* g_document_start_params;
BOOL (^g_app_link_handler)(DriftBrowser*, NSString*, BOOL);
void (^g_process_event_handler)(NSString*, NSString*, NSString* _Nullable);
}  // namespace

@interface DriftCEFRuntime (DriftEngineScripts)
@end

@implementation DriftCEFRuntime (DriftEngineScripts)
+ (void)setAppLinkHandler:(BOOL (^)(DriftBrowser* browser, NSString* url, BOOL userGesture))handler {
  g_app_link_handler = [handler copy];
}

+ (void)setProcessEventHandler:(void (^)(NSString* kind, NSString* detail, NSString* _Nullable site))handler {
  g_process_event_handler = [handler copy];
}

+ (void)setDocumentStartScript:(NSString*)script isolatedScript:(NSString*)isolatedScript world:(NSString*)world {
  NSMutableArray<NSString*>* all = [NSMutableArray array];
  for (NSDictionary* params in @[ @{@"source" : script ?: @"", @"runImmediately" : @YES},
                                  @{@"source" : isolatedScript ?: @"", @"worldName" : world ?: @"",
                                    @"runImmediately" : @YES} ]) {
    if (![params[@"source"] length]) {
      continue;
    }
    NSData* json = [NSJSONSerialization dataWithJSONObject:params options:0 error:nil];
    if (json) {
      [all addObject:[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]];
    }
  }
  g_document_start_params = all;
}
@end

@implementation DriftBrowser {
  drift::OwnedPage _contents;
  std::unique_ptr<drift::PageEvents> _events;
  std::unique_ptr<drift::DevToolsChannel> _devTools;
  std::unique_ptr<drift::PageHelpers> _helpers;
  std::unique_ptr<drift::DriftTab> _tab;
  std::unique_ptr<drift::PageDialogHost> _dialogHost;
  std::unique_ptr<drift::PageInfoBars> _infoBars;
  NSString* _navigatingURL;
  BOOL _inPictureInPicture;
  BOOL _closedByPage;
  BOOL _pictureInPicturePlaying;
  NSInteger _navigationStarts;
  NSMutableDictionary<NSNumber*, void (^)(NSString*, NSString*)>* _pendingDevTools;
  int _nextDevToolsID;
  NSView* _containerView;
  BOOL _incognito;
  NSString* _profilePath;
  // While a space's own profile loads: what the page opens once it has.
  NSString* _pendingURL;
  NSDictionary<NSString*, id>* _pendingHistory;
  BOOL _waitingForProfile;
  BOOL _spareWaiting;  // a spare whose profile is still loading
  BOOL _sidePanel;
  BOOL _isAgent;
  BOOL _suppressesContextMenu;
  NSString* _interceptedDragData;
  // Agent pages: kept drawing while hidden, and the one download an MCP client asked for.
  base::ScopedClosureRunner _agentCapture;
  BOOL _agentDownloadActive;
  BOOL _agentDownloadCancelled;
  uint32_t _agentDownloadID;
  NSString* _agentDownloadURL;
  NSString* _agentDownloadPath;
  NSMutableSet<NSNumber*>* _agentFinishedDownloads;
  void (^_agentDownloadUpdate)(DriftDownloadInfo*);
  NSString* _lastTitle;
  NSString* _lastURL;
  BOOL _lastLoading;
  BOOL _lastBack;
  BOOL _lastForward;
}

#include "drift/engine/gen/DriftBrowser.dynamic.inc"
@synthesize delegate = _delegate;
@synthesize devToolsAction = _devToolsAction;
// drift_devtools.mm.
@dynamic hasDevTools;
@dynamic devToolsWindow;
@synthesize devToolsEventHandler = _devToolsEventHandler;
@synthesize userInfo = _userInfo;
@synthesize hasCommittedLoad = _hasCommittedLoad;
@synthesize isClosed = _isClosed;
@synthesize isAgent = _isAgent;
@synthesize suppressesContextMenu = _suppressesContextMenu;
@synthesize interceptedDragData = _interceptedDragData;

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
  if (self) {
    _pendingHistory = [history copy];
    _pendingURL = [url copy];
    [self restorePendingHistory];
  }
  return self;
}

// The saved list goes in once the page has its profile (a space's own may still be loading).
- (void)restorePendingHistory {
  NSDictionary<NSString*, id>* history = _pendingHistory;
  NSString* url = _pendingURL;
  if (!history || ![self ensureContents]) {
    return;
  }
  _pendingHistory = nil;
  _pendingURL = nil;
  {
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
    DriftPageContainerView* container = [[DriftPageContainerView alloc] initWithFrame:frame];
    container.page = self;
    _containerView = container;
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

// A windowless agent page for an MCP client: never in a window, drawn at 1280×800 all the same so
// screenshots work; no dialogs, prompts, menus or downloads of its own (CEF's windowless pages).
- (instancetype)initAgentWithURL:(NSString*)url profilePath:(NSString*)profilePath {
  if ((self = [self initWithFrame:NSMakeRect(0, 0, 1280, 800) url:nil delegate:nil incognito:NO profilePath:profilePath])) {
    _isAgent = YES;
    _agentFinishedDownloads = [NSMutableSet set];
    [self loadURL:url];
  }
  return self;
}

// An extension's side panel page: Chrome's view type for one, and no tab of its own, so the
// extension sees no sender.tab and tabs.getCurrent() gives undefined (#265).
- (instancetype)initWithFrame:(NSRect)frame
        extensionSidePanelURL:(NSString*)url
                     delegate:(id<DriftBrowserDelegate>)delegate
                  profilePath:(NSString*)profilePath {
  if ((self = [self initWithFrame:frame url:nil delegate:delegate incognito:NO profilePath:profilePath])) {
    _sidePanel = YES;
    [self loadURL:url];
  }
  return self;
}

// The page's WebContents in the container view, its events to the delegate.
- (void)takeContents:(content::WebContents*)contents {
  _contents.reset(contents);
  [self setUpContents];
}

// A page that stays in its window's tab strip (drift_window_tabs.mm): an extension's
// chrome.tabs.create, so the extension's tab id keeps meaning this page.
- (BOOL)adoptStripContents:(content::WebContents*)contents {
  if (_contents || _isClosed) {
    return NO;
  }
  _contents.AdoptInStrip(contents);
  [self setUpContents];
  [self joinedStrip];
  return YES;
}

- (void)setUpContents {
  _events = std::make_unique<drift::PageEvents>(_contents.get(), self);
  [LivePages() addObject:self];
  if (_sidePanel) {
    extensions::SetViewType(_contents.get(), extensions::mojom::ViewType::kExtensionSidePanel);
  } else if (!_contents.InStrip()) {
    _tab = std::make_unique<drift::DriftTab>(_contents.get());
  }
  _helpers = std::make_unique<drift::PageHelpers>(_contents.get(), self);
  // Chrome's web-modal dialogs (passkeys, HTTP sign-in) over the page; agent pages show none.
  if (!_isAgent) {
    _dialogHost = drift::HostPageDialogs(_contents.get(), _containerView);
  }
  if (_isAgent) {
    // No permission manager: Chrome turns the page's requests down without asking anyone.
    _agentCapture = _contents->IncrementCapturerCount(gfx::Size(1280, 800), /*stay_hidden=*/true,
                                                      /*stay_awake=*/false, /*is_activity=*/false);
  } else {
  permissions::PermissionRequestManager::CreateForWebContents(_contents.get());
  permissions::PermissionRequestManager::FromWebContents(_contents.get())
      ->set_view_factory_for_testing(base::BindRepeating(
          [](content::WebContents* contents, permissions::PermissionPrompt::Delegate* delegate)
              -> std::unique_ptr<permissions::PermissionPrompt> {
            return std::make_unique<drift::DriftPrompt>(contents, delegate);
          }));
  }
  printing::InitializePrintingForWebContents(_contents.get());
  // Chrome's web prefs, pushed to the page live (fingerprinting protection, fonts).
  PrefsTabHelper::CreateForWebContents(_contents.get());
  // Drift's document start scripts, before anything loads; the page agent runs them only while
  // its Page domain is on. DevTools messages run in order.
  if (g_document_start_params.count) {
    [self sendDevToolsMethod:@"Page.enable" params:@"{}" completion:^(NSString*, NSString*) {}];
    for (NSString* params in g_document_start_params) {
      [self sendDevToolsMethod:@"Page.addScriptToEvaluateOnNewDocument"
                        params:params
                    completion:^(NSString*, NSString* error) {
                      if (error) {
                        LOG(WARNING) << "Drift engine: document start script not installed: "
                                     << base::SysNSStringToUTF8(error);
                      }
                    }];
    }
  }
  NSView* page = _contents->GetNativeView().GetNativeNSView();
  page.frame = _containerView.bounds;
  page.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  [_containerView addSubview:page];
  // A page made hidden (a background tab from a ⌘-click or a page's window.open) gets a hidden view
  // from Chrome (WebContentsViewMac::CreateView), which Chrome's own view host unhides when it
  // attaches the page. Drift's pages never attach there, so Drift unhides it: the page is shown and
  // hidden with its container. Left hidden, such a tab stayed black when shown (Cra 0.1.44).
  page.hidden = NO;
  if (_containerView.window) {
    UpdatePageOcclusion();
  }
  // Chrome's infobars above the page (chrome.debugger's among them); agent pages and side panels
  // show none.
  _infoBars.reset();
  if (!_isAgent && !_sidePanel) {
    _infoBars = drift::ShowPageInfoBars(_contents.get(), _containerView);
  }
  if (_containerView.window) {
    drift::PlacePageInWindow(self, _containerView.window);
  }
}

// MARK: The window's tab strip (drift_window_tabs.mm)

// Tabs only: no agent pages, side panels or closed pages.
- (BOOL)joinsTabStrip {
  return _contents && !_isAgent && !_sidePanel && !_isClosed;
}

// Chrome's tab (TabModel) replaces Drift's DriftTab while the page is in a strip.
- (std::unique_ptr<content::WebContents>)handOverToStrip {
  _tab.reset();
  return _contents.TakeForStrip();
}

// The Browser made itself the page's delegate: Drift's comes back.
- (void)joinedStrip {
  _contents->SetDelegate(_events.get());
  drift::ReattachPageDialogs(_contents.get(), _dialogHost.get());
}

- (void)takeBackFromStrip:(std::unique_ptr<content::WebContents>)contents {
  _contents.ReturnFromStrip(std::move(contents));
  _contents->SetDelegate(_events.get());
  drift::ReattachPageDialogs(_contents.get(), _dialogHost.get());
  if (!_isClosed && !_sidePanel) {
    _tab = std::make_unique<drift::DriftTab>(_contents.get());
  }
}

// A spare page: its WebContents with nothing loaded, so the tab that takes it only loads its
// address and its Back list starts there. No window of its own to wait for.
- (void)prepareSpare {
  _spareWaiting = ![self ensureContents] && _waitingForProfile;
}

- (BOOL)ensureContents {
  if (_contents) {
    return YES;
  }
  Profile* profile = _isClosed ? nullptr : [self pageProfile];
  if (!profile) {
    return NO;
  }
  [self takeContents:content::WebContents::Create(content::WebContents::CreateParams(profile)).release()];
  return YES;
}

// Off the record, the start-up profile, or a space's own (its folder): null while that one loads,
// and the page opens what it was asked for once it has.
- (Profile*)pageProfile {
  if (_incognito || !_profilePath.length) {
    return drift::EngineProfile(_incognito);
  }
  if (_waitingForProfile) {
    return nullptr;
  }
  __weak DriftBrowser* weakSelf = self;
  Profile* profile = drift::ProfileAt(base::FilePath(base::SysNSStringToUTF8(_profilePath)), base::BindOnce(^{
                                        [weakSelf profileLoaded];
                                      }));
  _waitingForProfile = profile == nullptr;
  return profile;
}

- (void)profileLoaded {
  _waitingForProfile = NO;
  if (_isClosed) {
    return;
  }
  if (_pendingHistory) {
    [self restorePendingHistory];
  } else if (NSString* url = _pendingURL) {
    _pendingURL = nil;
    [self loadURL:url];
  } else if (_spareWaiting) {
    _spareWaiting = NO;
    [self ensureContents];
  }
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
  for (NSString* domain in @[ @"Drift." ]) {
    if (![method hasPrefix:domain]) {
      continue;
    }
    std::optional<base::DictValue> parsed =
        params.length ? base::JSONReader::ReadDict(base::SysNSStringToUTF8(params), base::JSON_PARSE_RFC)
                      : std::nullopt;
    base::DictValue result;
    std::string error;
    std::string name = base::SysNSStringToUTF8([method substringFromIndex:domain.length]);
    // A Web Store install replies once it's over (drift_web_store.mm).
    if (name == "installFromWebStore") {
      void (^done)(NSString*, NSString*) = [completion copy];
      drift::InstallFromWebStore(_contents.get(), parsed ? &*parsed : nullptr,
                                 base::BindOnce(
                                     [](void (^reply)(NSString*, NSString*), base::DictValue result, std::string error) {
                                       if (error.empty()) {
                                         reply(base::SysUTF8ToNSString(base::WriteJson(result).value_or("{}")), nil);
                                       } else {
                                         reply(nil, [NSString stringWithFormat:@"{\"message\":\"%s\"}", error.c_str()]);
                                       }
                                     },
                                     done));
      return;
    }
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

// Runtime.evaluate in the main frame's isolated world `world`, as CEF's bridge does it: over the
// page's own DevTools session.
- (void)evaluateInIsolatedWorld:(NSString*)world params:(NSString*)params
                     completion:(void (^)(NSString* _Nullable, NSString* _Nullable))completion {
    __weak DriftBrowser* weakSelf = self;
    id (^parse)(NSString*) = ^id(NSString* json) {
        return json ? [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
    };
    [self sendDevToolsMethod:@"Page.getFrameTree" params:@"{}" completion:^(NSString* tree, NSString* error) {
        NSString* frameID = [parse(tree) valueForKeyPath:@"frameTree.frame.id"];
        DriftBrowser* s = weakSelf;
        if (!s || ![frameID isKindOfClass:NSString.class]) { completion(nil, error ?: @"no frame"); return; }
        NSData* body = [NSJSONSerialization dataWithJSONObject:@{@"frameId": frameID, @"worldName": world} options:0 error:nil];
        [s sendDevToolsMethod:@"Page.createIsolatedWorld" params:[[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding]
                   completion:^(NSString* made, NSString* worldError) {
            NSNumber* context = [parse(made) valueForKey:@"executionContextId"];
            NSMutableDictionary* evaluate = [parse(params) mutableCopy];
            DriftBrowser* page = weakSelf;
            if (!page || ![context isKindOfClass:NSNumber.class] || ![evaluate isKindOfClass:NSMutableDictionary.class]) {
                completion(nil, worldError ?: @"no isolated world");
                return;
            }
            evaluate[@"contextId"] = context;
            NSData* json = [NSJSONSerialization dataWithJSONObject:evaluate options:0 error:nil];
            [page sendDevToolsMethod:@"Runtime.evaluate" params:[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]
                       completion:completion];
        }];
    }];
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
    // As Chromium writes it: "/" stays as it is (NSJSONSerialization would write "\/").
    NSData* data = [NSJSONSerialization dataWithJSONObject:value options:NSJSONWritingWithoutEscapingSlashes error:nil];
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
  // The drag an MCP client's page_drag started, held for its drop (CEF's bridge kept it the same way).
  if ([method isEqualToString:@"Input.dragIntercepted"]) {
    if (json.length > 65536) {
      _interceptedDragData = @"{\"oversized\":true}";
      return;
    }
    NSDictionary* drag = message[@"params"][@"data"];
    if ([drag isKindOfClass:NSDictionary.class]) {
      _interceptedDragData = encode(drag);
    }
    return;
  }
  if (method && _devToolsEventHandler && json.length <= 262144) {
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
- (BOOL)isCreated { return _contents.get() != nullptr; }
- (BOOL)isIncognito { return _incognito; }
- (NSString*)profilePath { return _profilePath; }
// The committed page's address, or before the first commit the one on its way, as CEF's bridge
// gave it (an MCP client checks a tab it just opened).
- (NSString*)currentURL {
  if (!_contents) {
    return @"";
  }
  const GURL& committed = _contents->GetLastCommittedURL();
  return base::SysUTF8ToNSString((committed.is_empty() ? _contents->GetVisibleURL() : committed).spec());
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
    // Its profile is loading: the address goes in once it has.
    if (_waitingForProfile) {
      _pendingURL = [url copy];
    }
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
    drift::ActivatePage(self);
    _contents->WasShown();
  } else {
    _contents->WasHidden();
  }
}

- (void)close {
  if (_isClosed) {
    return;
  }
  [self cancelAgentDownload];
  drift::TakePageBack(self);
  _isClosed = YES;
  [LivePages() removeObject:self];
  _agentCapture = base::ScopedClosureRunner();
  _devTools.reset();
  _helpers.reset();
  _tab.reset();
  NSDictionary<NSNumber*, void (^)(NSString*, NSString*)>* waiting = [_pendingDevTools copy];
  [_pendingDevTools removeAllObjects];
  for (NSNumber* key in waiting) {
    waiting[key](nil, @"page closed");
  }
  _events.reset();
  _infoBars.reset();
  if (_contents && _dialogHost) {
    drift::ReattachPageDialogs(_contents.get(), nullptr);
  }
  _dialogHost.reset();
  if (_contents) {
    [_contents->GetNativeView().GetNativeNSView() removeFromSuperview];
    std::unique_ptr<content::WebContents> closing = _contents.TakeForStrip();
    _contents.reset();
    // Deleted on the next turn, as CEF's close was: close can come from inside the page's own
    // callbacks (a page that answers from its navigation, and its owner closes it), and Chrome
    // stops when a page is deleted while it tells its observers something (~WebContentsImpl, Cra's
    // 0.1.44 crash reports). Nothing of Drift's is its delegate by then.
    if (closing) {
      closing->SetDelegate(nullptr);
      if (!g_closing_all_pages) {
        base::SequencedTaskRunner::GetCurrentDefault()->DeleteSoon(FROM_HERE, std::move(closing));
      }
    }
  }
}

// MARK: Agent pages

// A right-click: the test hook's command, nothing for an agent page or while an MCP client holds
// the menu back (its contextmenu event still reaches the page), Chrome's menu otherwise.
- (BOOL)pageContextMenu:(content::RenderFrameHost&)frame params:(const content::ContextMenuParams&)params {
  if (!_isAgent && drift::RunPageMenuInstead(frame, params)) {
    return YES;
  }
  return _isAgent || _suppressesContextMenu;
}

// An MCP client's download, saved to `path`. Downloads the page starts itself never go through.
- (BOOL)startAgentDownload:(NSString*)url path:(NSString*)path update:(void (^)(DriftDownloadInfo*))update {
  GURL target(base::SysNSStringToUTF8(url));
  if (!_isAgent || !_contents || _isClosed || _agentDownloadActive || !target.is_valid()) {
    return NO;
  }
  _agentDownloadActive = YES;
  _agentDownloadURL = base::SysUTF8ToNSString(target.spec());
  _agentDownloadPath = [path copy];
  if (_agentDownloadID) {
    [_agentFinishedDownloads addObject:@(_agentDownloadID)];
  }
  _agentDownloadID = 0;
  _agentDownloadCancelled = NO;
  _agentDownloadUpdate = [update copy];
  std::unique_ptr<download::DownloadUrlParameters> params =
      content::DownloadRequestUtils::CreateDownloadForWebContentsMainFrame(_contents.get(), target,
                                                                           MISSING_TRAFFIC_ANNOTATION);
  params->set_file_path(base::FilePath(base::SysNSStringToUTF8(path)));
  _contents->GetBrowserContext()->GetDownloadManager()->DownloadUrl(std::move(params));
  return YES;
}

- (BOOL)agentDownloadReady {
  return !_agentDownloadActive;
}

- (void)cancelAgentDownload {
  if (_isClosed || !_isAgent) {
    return;
  }
  _agentDownloadCancelled = YES;
  if (download::DownloadItem* item = _agentDownloadID ? drift::FindDownload(_agentDownloadID) : nullptr) {
    if (item->GetState() == download::DownloadItem::IN_PROGRESS) {
      item->Cancel(/*user_cancel=*/true);
    }
  }
}

// Where an agent page's download goes: the MCP client's path for the download it asked for, nil
// (cancelled) for anything else.
- (NSString*)agentDownloadPathFor:(download::DownloadItem*)item {
  uint32_t identifier = item->GetId();
  if ([_agentFinishedDownloads containsObject:@(identifier)] || _agentDownloadCancelled || !_agentDownloadURL ||
      ![_agentDownloadURL isEqualToString:base::SysUTF8ToNSString(item->GetOriginalUrl().spec())] ||
      (_agentDownloadID && _agentDownloadID != identifier)) {
    return nil;
  }
  _agentDownloadID = identifier;
  return _agentDownloadPath;
}

// An agent page's download moved on: to the MCP client's update, stopped past 64 MB.
- (void)agentDownloadUpdated:(download::DownloadItem*)item info:(DriftDownloadInfo*)info {
  uint32_t identifier = item->GetId();
  BOOL running = item->GetState() == download::DownloadItem::IN_PROGRESS;
  if ([_agentFinishedDownloads containsObject:@(identifier)] || !_agentDownloadURL ||
      ![_agentDownloadURL isEqualToString:base::SysUTF8ToNSString(item->GetOriginalUrl().spec())] ||
      (_agentDownloadID && _agentDownloadID != identifier)) {
    if (running) {
      item->Cancel(/*user_cancel=*/true);
    }
    return;
  }
  _agentDownloadID = identifier;
  constexpr int64_t kLimit = 64 * 1024 * 1024;
  if (running && (_agentDownloadCancelled || item->GetReceivedBytes() > kLimit || item->GetTotalBytes() > kLimit)) {
    _agentDownloadCancelled = YES;
    item->Cancel(/*user_cancel=*/true);
  }
  if (_agentDownloadCancelled && info.state != DriftDownloadStateComplete) {
    info.state = DriftDownloadStateCancelled;
  }
  void (^update)(DriftDownloadInfo*) = _agentDownloadUpdate;
  if (info.state != DriftDownloadStateInProgress) {
    _agentDownloadActive = NO;
    _agentDownloadUpdate = nil;
  }
  if (update) {
    update(info);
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
  [self probeBackgroundColor];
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

- (content::WebContents*)webContents {
  return _contents.get();
}

- (void)pageAsks:(NSString*)origin kinds:(NSUInteger)kinds completion:(void (^)(BOOL))completion {
  if ([_delegate respondsToSelector:@selector(browser:requestsPermissionForOrigin:kinds:completion:)]) {
    [_delegate browser:self requestsPermissionForOrigin:origin kinds:kinds completion:completion];
  } else {
    completion(NO);
  }
}

- (void)pageWithdrewRequest {
  if ([_delegate respondsToSelector:@selector(browserWithdrewPermissionRequest:)]) {
    [_delegate browserWithdrewPermissionRequest:self];
  }
}

- (void)print {
  if (_contents) {
    printing::StartBasicPrint(_contents.get());
  }
}

// Chrome's pop-up setting for the page's site.
- (BOOL)popupsAllowed {
  if (!_contents) {
    return NO;
  }
  GURL url = _contents->GetLastCommittedURL();
  HostContentSettingsMap* map = HostContentSettingsMapFactory::GetForProfile(_contents->GetBrowserContext());
  return map->GetContentSetting(url, url, ContentSettingsType::POPUPS) == CONTENT_SETTING_ALLOW;
}

- (void)setPopupsAllowed:(BOOL)allowed {
  if (!_contents) {
    return;
  }
  GURL url = _contents->GetLastCommittedURL();
  HostContentSettingsMapFactory::GetForProfile(_contents->GetBrowserContext())
      ->SetContentSettingDefaultScope(url, GURL(), ContentSettingsType::POPUPS,
                                      allowed ? CONTENT_SETTING_ALLOW : CONTENT_SETTING_DEFAULT);
}

// The colour the page paints behind its content, as CEF's bridge reads it (DriftCEF.mm's
// DRIFT_PAGE_BACKGROUND_FN), as "#RRGGBB".
- (void)probeBackgroundColor {
  if (!_contents) {
    return;
  }
  static const char16_t kProbe[] =
      u"(function(){var r=document.documentElement;if(!r)return '';"
      u"var bg=function(e){var c=e?getComputedStyle(e).backgroundColor:'';return c&&c!=='transparent'&&c!=='rgba(0, 0, 0, 0)'?c:'';};"
      u"var c=bg(r)||bg(document.body);"
      u"if(!c){var d=document.createElement('div');d.style.color='Canvas';r.appendChild(d);c=getComputedStyle(d).color;d.remove();}"
      u"var m=c.match(/\\d+(\\.\\d+)?/g);if(!m||m.length<3)return '';"
      u"return '#'+m.slice(0,3).map(function(v){return ('0'+Math.round(+v).toString(16)).slice(-2);}).join('');})()";
  __weak DriftBrowser* weakSelf = self;
  _contents->GetPrimaryMainFrame()->ExecuteJavaScriptInIsolatedWorld(
      kProbe, base::BindOnce(^(base::Value value) {
        DriftBrowser* strongSelf = weakSelf;
        const std::string* hex = value.GetIfString();
        if (!strongSelf || !hex || hex->empty()) {
          return;
        }
        id<DriftBrowserDelegate> d = strongSelf.delegate;
        if ([d respondsToSelector:@selector(browser:didReportBackgroundColor:)]) {
          [d browser:strongSelf didReportBackgroundColor:base::SysUTF8ToNSString(*hex)];
        }
      }),
      content::ISOLATED_WORLD_ID_CONTENT_END);
}

- (BOOL)isAudible {
  return _contents && _contents->IsCurrentlyAudible();
}

- (BOOL)isCapturingMedia {
  return _helpers && _helpers->capturing();
}

- (void)exitFullscreen {
  if (_contents) {
    _contents->ExitFullscreen(/*will_cause_resize=*/true);
  }
}

- (void)pageAudible:(BOOL)audible {
  if ([_delegate respondsToSelector:@selector(browser:didChangeSoundPlaying:)]) {
    [_delegate browser:self didChangeSoundPlaying:audible];
  }
  if ([_delegate respondsToSelector:@selector(browser:didChangeAudible:)]) {
    [_delegate browser:self didChangeAudible:audible];
  }
}

- (void)pageCapture:(BOOL)capturing {
  if ([_delegate respondsToSelector:@selector(browser:didChangeMediaCapture:)]) {
    [_delegate browser:self didChangeMediaCapture:capturing];
  }
}

- (void)pageFullscreen:(BOOL)fullscreen {
  if ([_delegate respondsToSelector:@selector(browser:didChangeFullscreen:)]) {
    [_delegate browser:self didChangeFullscreen:fullscreen];
  }
}

- (NSString*)navigatingURL {
  return _navigatingURL;
}

- (NSInteger)navigationStarts {
  return _navigationStarts;
}

- (BOOL)pageKey:(NSEvent*)event unhandled:(BOOL)unhandled {
  if (unhandled) {
    return [_delegate respondsToSelector:@selector(browser:handleUnhandledKeyEvent:)] &&
           [_delegate browser:self handleUnhandledKeyEvent:event];
  }
  return [_delegate respondsToSelector:@selector(browser:handleKeyEvent:)] && [_delegate browser:self handleKeyEvent:event];
}

- (void)pageNavigating:(NSString*)url started:(BOOL)started {
  _navigatingURL = [url copy];
  if (started) {
    _navigationStarts += 1;
  }
}

- (void)pageThemeColor:(NSString*)hex {
  if ([_delegate respondsToSelector:@selector(browser:didReportThemeColor:)]) {
    [_delegate browser:self didReportThemeColor:hex];
  }
}

- (void)pageStatus:(NSString*)text {
  if ([_delegate respondsToSelector:@selector(browser:didChangeStatusMessage:)]) {
    [_delegate browser:self didChangeStatusMessage:text];
  }
}

- (void)pageFocused {
  if ([_delegate respondsToSelector:@selector(browserDidReceiveFocus:)]) {
    [_delegate browserDidReceiveFocus:self];
  }
}

// MARK: Picture in Picture

- (BOOL)isInPictureInPicture {
  return _inPictureInPicture;
}

- (BOOL)isPictureInPicturePlaying {
  return _inPictureInPicture && _pictureInPicturePlaying;
}

// The page's own Picture in Picture API on its biggest playing video (or the biggest one), as CEF's
// bridge asks it. A user gesture lends the page activation for a few seconds, enough to open
// pop-ups (blocked-popups), so it's used only once there is a video to show.
- (void)requestPictureInPictureAutomatic:(BOOL)automatic {
  NSString* pick = [NSString
      stringWithFormat:@"(()=>{const auto=%@;if(document.pictureInPictureElement)return null;"
                       @"const area=v=>{const r=v.getBoundingClientRect();return r.width*r.height;};"
                       @"return [...document.querySelectorAll('video')].filter(v=>!v.disablePictureInPicture&&v.readyState>=1)"
                       @".filter(v=>!auto||(!v.paused&&!v.ended&&!v.muted&&v.volume>0&&v.videoWidth>0))"
                       @".sort((a,b)=>((b.paused?0:1)-(a.paused?0:1))||(area(b)-area(a)))[0]||null;})()",
                       automatic ? @"true" : @"false"];
  NSString* look = [@"!!" stringByAppendingString:pick];
  NSString* request = [pick stringByAppendingString:@"?.requestPictureInPicture().catch(()=>{})"];
  NSData* lookJSON = [NSJSONSerialization dataWithJSONObject:@{@"expression" : look, @"returnByValue" : @YES}
                                                     options:0
                                                       error:nil];
  __weak DriftBrowser* weakSelf = self;
  [self sendDevToolsMethod:@"Runtime.evaluate"
                    params:[[NSString alloc] initWithData:lookJSON encoding:NSUTF8StringEncoding]
                completion:^(NSString* result, NSString*) {
                  if (![result containsString:@"\"value\":true"]) {
                    return;
                  }
                  [weakSelf runPictureInPictureScript:request];
                }];
}

- (void)runPictureInPictureScript:(NSString*)script {
  NSData* json = [NSJSONSerialization dataWithJSONObject:@{@"expression" : script, @"userGesture" : @YES}
                                                 options:0
                                                   error:nil];
  [self sendDevToolsMethod:@"Runtime.evaluate"
                    params:[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]
                completion:^(NSString*, NSString*) {}];
}

- (void)exitPictureInPicture {
  [self runPictureInPictureScript:@"if(document.pictureInPictureElement){document.exitPictureInPicture().catch(()=>{});}"];
}

- (void)closePictureInPicture {
  [self runPictureInPictureScript:@"(()=>{const v=document.pictureInPictureElement;if(!v)return;v.pause();"
                                  @"document.exitPictureInPicture().catch(()=>{});})()"];
}

- (void)togglePictureInPicturePlayback {
  [self runPictureInPictureScript:@"(()=>{const v=document.pictureInPictureElement;if(!v)return;"
                                  @"if(v.paused||v.ended){v.play().catch(()=>{});}else{v.pause();}})()"];
}

- (void)skipPictureInPictureBy:(double)seconds {
  [self runPictureInPictureScript:[NSString stringWithFormat:@"(()=>{const v=document.pictureInPictureElement;"
                                                             @"if(!v)return;let t=v.currentTime+(%f);"
                                                             @"if(isFinite(v.duration))t=Math.min(t,v.duration);"
                                                             @"v.currentTime=Math.max(0,t);})()",
                                                             seconds]];
}

- (void)pagePictureInPicture:(BOOL)active {
  if (_inPictureInPicture == active) {
    return;
  }
  _inPictureInPicture = active;
  if ([_delegate respondsToSelector:@selector(browser:didChangePictureInPicture:)]) {
    [_delegate browser:self didChangePictureInPicture:active];
  }
}

- (void)pageMediaPlaying:(BOOL)playing {
  _pictureInPicturePlaying = playing;
  if (_inPictureInPicture && [_delegate respondsToSelector:@selector(browser:didChangePictureInPicturePlayback:)]) {
    [_delegate browser:self didChangePictureInPicturePlayback:playing];
  }
}

// MARK: Connection

// The connection of the page on screen, from its visible navigation entry.
- (DriftSSLStatus*)sslStatus {
  content::NavigationEntry* entry = _contents ? _contents->GetController().GetVisibleEntry() : nullptr;
  if (!entry) {
    return nil;
  }
  const content::SSLStatus& ssl = entry->GetSSL();
  DriftSSLStatus* status = [[DriftSSLStatus alloc] init];
  status.secureConnection = ssl.certificate != nullptr;
  status.certStatus = static_cast<NSUInteger>(ssl.cert_status);
  status.contentStatus = static_cast<NSUInteger>(ssl.content_status);
  NSMutableArray<NSData*>* certificates = [NSMutableArray array];
  if (ssl.certificate) {
    auto add = [&](const CRYPTO_BUFFER* buffer) {
      base::span<const uint8_t> der = net::x509_util::CryptoBufferAsSpan(buffer);
      [certificates addObject:[NSData dataWithBytes:der.data() length:der.size()]];
    };
    add(ssl.certificate->cert_buffer());
    for (const auto& intermediate : ssl.certificate->intermediate_buffers()) {
      add(intermediate.get());
    }
  }
  status.certificates = certificates;
  return status;
}

- (BOOL)pageAppLink:(NSString*)url userGesture:(BOOL)userGesture {
  return g_app_link_handler && g_app_link_handler(self, url, userGesture);
}

// The site's host only, never a URL; none for incognito pages.
- (void)pageProcessEvent:(NSString*)kind detail:(NSString*)detail {
  if (!g_process_event_handler) {
    return;
  }
  NSString* site = _incognito ? nil : [NSURL URLWithString:self.currentURL].host;
  g_process_event_handler(kind, detail, site);
}

- (BOOL)closedByPage {
  return _closedByPage;
}

// Chromium keeps the page's popups in step with its window itself.
- (void)notifyMoveOrResizeStarted {
}

- (void)pageClosedItself {
  _closedByPage = YES;
  [self close];
  if ([_delegate respondsToSelector:@selector(browserDidClose:)]) {
    [_delegate browserDidClose:self];
  }
}

@end
