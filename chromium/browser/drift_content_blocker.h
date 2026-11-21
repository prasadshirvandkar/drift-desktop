// Drift's ad and tracker blocking on the engine: a URLLoaderFactory in front of each document's
// subresource requests (chromium/patches/0006, in ChromeContentBrowserClient), which cancels
// third-party requests to listed domains as CEF's bridge did (engine/DriftContentBlocker.h).

#ifndef DRIFT_BROWSER_DRIFT_CONTENT_BLOCKER_H_
#define DRIFT_BROWSER_DRIFT_CONTENT_BLOCKER_H_

namespace content {
class RenderFrameHost;
}

namespace network {
class URLLoaderFactoryBuilder;
}

namespace drift {

// Puts Drift's factory in front of `frame`'s requests: its subresources, or (`navigation`) its
// loads, where it serves Notes and blocks listed subframes but never a page's own load.
void AddContentBlocker(content::RenderFrameHost* frame,
                       bool navigation,
                       network::URLLoaderFactoryBuilder& factory_builder);

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_CONTENT_BLOCKER_H_
