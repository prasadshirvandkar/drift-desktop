#import "BrowserBridge.h"

@implementation DriftBrowser
@synthesize delegate = _delegate;
@end

@implementation EaselColorObserver
- (instancetype)init {
    if ((self = [super init])) { _background = @""; _theme = @""; }
    return self;
}
- (void)browser:(DriftBrowser *)browser didReportBackgroundColor:(NSString *)hex { self.background = hex; }
- (void)browser:(DriftBrowser *)browser didReportThemeColor:(NSString *)hex { self.theme = hex; }
- (void)browser:(DriftBrowser *)browser didChangeTitle:(NSString *)title {}
- (void)browser:(DriftBrowser *)browser didChangeURL:(NSString *)url {}
- (void)browser:(DriftBrowser *)browser didChangeLoading:(BOOL)loading canGoBack:(BOOL)back canGoForward:(BOOL)forward {}
- (void)browser:(DriftBrowser *)browser didFinishLoadingURL:(NSString *)url title:(NSString *)title statusCode:(NSInteger)code {}
- (void)browserDidClose:(DriftBrowser *)browser {}
@end
