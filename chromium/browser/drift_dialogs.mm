// A page's alert(), confirm(), prompt() and "Leave site?" on the engine: a sheet on the page's
// window. Chrome's own dialogs are tab-modal views hung from a Chrome browser window, which Drift's
// pages don't have. A dialog stays answerable over DevTools (Page.handleJavaScriptDialog, MCP's
// page_dialog): whichever answers first closes it.

#include "drift/browser/drift_dialogs.h"

#import <Cocoa/Cocoa.h>

#include <map>
#include <string>
#include <utility>

#include "base/no_destructor.h"
#include "base/strings/sys_string_conversions.h"
#include "content/public/browser/javascript_dialog_manager.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "ui/gfx/native_ui_types.h"
#include "url/gurl.h"
#include "url/origin.h"

namespace drift {

namespace {

struct OpenDialog {
  NSAlert* __strong alert = nil;
  NSTextField* __strong field = nil;
  content::JavaScriptDialogManager::DialogClosedCallback callback;
};

class DialogManager : public content::JavaScriptDialogManager {
 public:
  void RunJavaScriptDialog(content::WebContents* contents,
                           content::RenderFrameHost* frame,
                           content::JavaScriptDialogType type,
                           const std::u16string& message,
                           const std::u16string& default_prompt,
                           DialogClosedCallback callback,
                           bool* did_suppress_message) override {
    NSWindow* window = contents->GetTopLevelNativeWindow().GetNativeNSWindow();
    // One at a time, and only on a page in a window; a second waits its turn in the page.
    if (!window || dialogs_.count(contents)) {
      *did_suppress_message = true;
      return;
    }
    NSAlert* alert = [[NSAlert alloc] init];
    alert.messageText = Title(frame);
    alert.informativeText = base::SysUTF16ToNSString(message);
    [alert addButtonWithTitle:@"OK"];
    NSTextField* field = nil;
    if (type != content::JAVASCRIPT_DIALOG_TYPE_ALERT) {
      [alert addButtonWithTitle:@"Cancel"];
    }
    if (type == content::JAVASCRIPT_DIALOG_TYPE_PROMPT) {
      field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 260, 24)];
      field.stringValue = base::SysUTF16ToNSString(default_prompt);
      alert.accessoryView = field;
      alert.window.initialFirstResponder = field;
    }
    Show(contents, window, alert, field, std::move(callback));
  }

  void RunBeforeUnloadDialog(content::WebContents* contents,
                             content::RenderFrameHost*,
                             bool is_reload,
                             DialogClosedCallback callback) override {
    NSWindow* window = contents->GetTopLevelNativeWindow().GetNativeNSWindow();
    if (!window || dialogs_.count(contents)) {
      // Nowhere to ask: the page goes, as a page Drift closes does.
      std::move(callback).Run(true, std::u16string());
      return;
    }
    NSAlert* alert = [[NSAlert alloc] init];
    alert.messageText = is_reload ? @"Reload site?" : @"Leave site?";
    alert.informativeText = @"Changes you made may not be saved.";
    [alert addButtonWithTitle:is_reload ? @"Reload" : @"Leave"];
    [alert addButtonWithTitle:@"Cancel"];
    Show(contents, window, alert, nil, std::move(callback));
  }

  bool HandleJavaScriptDialog(content::WebContents* contents,
                              bool accept,
                              const std::u16string* prompt_override) override {
    auto it = dialogs_.find(contents);
    if (it == dialogs_.end()) {
      return false;
    }
    if (prompt_override && it->second.field) {
      it->second.field.stringValue = base::SysUTF16ToNSString(*prompt_override);
    }
    Close(contents, accept);
    return true;
  }

  void CancelDialogs(content::WebContents* contents, bool) override {
    if (dialogs_.count(contents)) {
      Close(contents, false);
    }
  }

 private:
  // As Chrome titles them: the page's site.
  static NSString* Title(content::RenderFrameHost* frame) {
    const GURL& url = frame ? frame->GetLastCommittedURL() : GURL();
    if (url.SchemeIsHTTPOrHTTPS() && !url.host().empty()) {
      return [NSString stringWithFormat:@"%s says", std::string(url.host()).c_str()];
    }
    return @"This page says";
  }

  void Show(content::WebContents* contents,
            NSWindow* window,
            NSAlert* alert,
            NSTextField* field,
            DialogClosedCallback callback) {
    OpenDialog& dialog = dialogs_[contents];
    dialog.alert = alert;
    dialog.field = field;
    dialog.callback = std::move(callback);
    DialogManager* manager = this;
    [alert beginSheetModalForWindow:window
                  completionHandler:^(NSModalResponse response) {
                    manager->Closed(contents, response == NSAlertFirstButtonReturn);
                  }];
  }

  // From code (DevTools, a cancel): the sheet's handler finishes it.
  void Close(content::WebContents* contents, bool accept) {
    NSAlert* alert = dialogs_[contents].alert;
    NSWindow* sheet = alert.window;
    [sheet.sheetParent endSheet:sheet returnCode:accept ? NSAlertFirstButtonReturn : NSAlertSecondButtonReturn];
  }

  void Closed(content::WebContents* contents, bool accept) {
    auto it = dialogs_.find(contents);
    if (it == dialogs_.end()) {
      return;
    }
    std::u16string input = it->second.field ? base::SysNSStringToUTF16(it->second.field.stringValue) : std::u16string();
    DialogClosedCallback callback = std::move(it->second.callback);
    dialogs_.erase(it);
    if (callback) {
      std::move(callback).Run(accept, input);
    }
  }

  std::map<content::WebContents*, OpenDialog> dialogs_;
};

}  // namespace

content::JavaScriptDialogManager* PageDialogs() {
  static base::NoDestructor<DialogManager> manager;
  return manager.get();
}

}  // namespace drift
