// Drift's engine API on Chromium (docs/chromium-engine.md, phase 2): the same classes, methods and
// delegate selectors as Sources/DriftCEF/include/DriftCEF.h, so the Swift app calls either engine
// the same way. Phase 2a covers plain pages: create, load, navigate, and the delegate's title, URL,
// loading, progress, commit, finish, failure and close. The rest of DriftCEF.h follows in phase 3.

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@class DriftBrowser;

#define DRIFT_ENGINE_EXPORT __attribute__((visibility("default")))

/// The page's events, on the main thread. Optional here: phase 2a sends a subset of DriftCEF.h's.
@protocol DriftBrowserDelegate <NSObject>
@optional
- (void)browser:(DriftBrowser *)browser didChangeTitle:(NSString *)title;
- (void)browser:(DriftBrowser *)browser didChangeURL:(NSString *)url;
- (void)browser:(DriftBrowser *)browser didChangeLoading:(BOOL)loading canGoBack:(BOOL)canGoBack canGoForward:(BOOL)canGoForward;
- (void)browser:(DriftBrowser *)browser didChangeProgress:(double)progress;
- (void)browser:(DriftBrowser *)browser didFinishLoadingURL:(NSString *)url title:(NSString *)title statusCode:(NSInteger)statusCode;
- (void)browser:(DriftBrowser *)browser didFailLoadingURL:(NSString *)url errorCode:(NSInteger)errorCode;
- (void)browser:(DriftBrowser *)browser didChangeCommittedLoad:(BOOL)committed;
- (void)browserDidClose:(DriftBrowser *)browser;
@end

DRIFT_ENGINE_EXPORT
@interface DriftBrowser : NSObject
@property (nonatomic, weak, nullable) id<DriftBrowserDelegate> delegate;
/// The page's own view (WebContents' NSView) inside a plain view: put it in your hierarchy and
/// size it; the page follows. No Chrome window: `hostWindow` is always nil.
@property (nonatomic, readonly) NSView *containerView;
@property (nonatomic, readonly, nullable) NSWindow *hostWindow;
@property (nonatomic, readonly, copy) NSString *currentURL;
@property (nonatomic, readonly, copy) NSString *currentTitle;
@property (nonatomic, readonly) BOOL isLoading;
@property (nonatomic, readonly) BOOL hasCommittedLoad;
@property (nonatomic, readonly) BOOL canGoBack;
@property (nonatomic, readonly) BOOL canGoForward;
@property (nonatomic, readonly) BOOL isCreated;
@property (nonatomic, readonly) BOOL isClosed;
@property (nonatomic, readonly) BOOL isIncognito;
@property (nonatomic, readonly, copy, nullable) NSString *profilePath;
@property (nonatomic, strong, nullable) id userInfo;

- (instancetype)initWithFrame:(NSRect)frame url:(nullable NSString *)url delegate:(nullable id<DriftBrowserDelegate>)delegate;
- (instancetype)initWithFrame:(NSRect)frame url:(nullable NSString *)url delegate:(nullable id<DriftBrowserDelegate>)delegate
                    incognito:(BOOL)incognito;
- (instancetype)initWithFrame:(NSRect)frame url:(nullable NSString *)url delegate:(nullable id<DriftBrowserDelegate>)delegate
                    incognito:(BOOL)incognito profilePath:(nullable NSString *)profilePath;
- (instancetype)init NS_UNAVAILABLE;

- (void)loadURL:(NSString *)url;
- (void)goBack;
- (void)goForward;
- (void)reload;
- (void)reloadIgnoringCache;
- (void)stopLoading;
- (void)setFocused:(BOOL)focused;
- (double)zoomLevel;
- (void)setZoomLevel:(double)level;
- (void)setAudioMuted:(BOOL)muted;
- (void)executeJavaScript:(NSString *)script;
/// Shown in Drift's card or hidden with its tab: Chromium stops drawing a hidden page.
- (void)setPageVisible:(BOOL)visible;
- (void)close;
@end

NS_ASSUME_NONNULL_END
