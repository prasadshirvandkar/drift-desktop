// Chrome's infobars above a Drift page (drift_infobars.mm).

#ifndef DRIFT_BROWSER_DRIFT_INFOBARS_H_
#define DRIFT_BROWSER_DRIFT_INFOBARS_H_

#include <memory>

#import <AppKit/AppKit.h>

namespace content {
class WebContents;
}

namespace drift {

class PageInfoBars {
 public:
  virtual ~PageInfoBars();
};

// Shows `contents`' infobars at the top of `container`, the page's view below them, while the
// result lives.
std::unique_ptr<PageInfoBars> ShowPageInfoBars(content::WebContents* contents, NSView* container);

}  // namespace drift

#endif  // DRIFT_BROWSER_DRIFT_INFOBARS_H_
