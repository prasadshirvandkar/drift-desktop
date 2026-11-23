import AppKit
import DriftCEF
import ImageIO

extension MainWindowController {
    /// Arc's Capture (⇧⌘2 again closes it): the page dims, a click takes the element under the
    /// pointer and a drag a rectangle, then a menu copies, saves or sends it (CaptureOverlay).
    /// Chromium draws the picture it works on (Page.captureScreenshot), so it holds the page
    /// whatever display the window is on and whatever is in front of it.
    /// `liftImageAt` (Capture Image… on an image, page points from its top left): the image there
    /// is taken at once and moves to the middle of the page with the menu beside it, as in Arc.
    func capturePage(liftImageAt point: NSPoint? = nil) {
        if let open = captureOverlay, open.isOpen {
            open.close()
            if point == nil { return }
        }
        guard captureRequest == nil, let source = captureSource() else { return }
        let b = source.browser
        let request = UUID()
        captureRequest = (request, source.window)
        guard let point else { takeCapture(b, liftImageAt: nil, request: request); return }
        // Where the image is first: the picture is taken with the menu already closed.
        let scale = source.window.backingScaleFactor
        let script = ContentCapture.imageRectScript(x: point.x * scale, y: point.y * scale)
        let params = (try? JSONSerialization.data(withJSONObject: ["expression": script, "returnByValue": true]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        b.evaluate(inIsolatedWorld: PageScript.world, params: params) { [weak self, weak b] result, _ in
            MainActor.assumeIsolated {
                guard let self, self.captureRequest?.id == request else { return }
                guard let b else { self.captureRequest = nil; return }
                let value = result.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
                    .flatMap { ($0["result"] as? [String: Any])?["value"] as? [String: Any] }
                guard let value, let source = self.captureSource(), source.browser === b,
                      let rect = ContentCapture.elementRect(fromPicker: value, scale: scale, pageBounds: CGRect(origin: .zero, size: source.rect.size))
                else { self.captureRequest = nil; return }
                self.takeCapture(b, liftImageAt: rect, request: request)
            }
        }
    }

    private func takeCapture(_ b: DriftBrowser, liftImageAt image: CGRect?, request: UUID) {
        let lift = image
        b.sendDevToolsMethod("Page.captureScreenshot", params: #"{"format":"png","captureBeyondViewport":false}"#) { [weak self, weak b] shot, error in
            MainActor.assumeIsolated {
                guard let self, self.captureRequest?.id == request else { return }
                self.captureRequest = nil
                guard let b, let source = self.captureSource(), source.browser === b else { return }
                guard let image = Self.screenshotImage(shot) else {
                    NSLog("Drift: capture failed: %@", error ?? "no data")
                    self.showToast("Capture Failed")
                    return
                }
                let overlay = CaptureOverlay(over: source.window, pageRect: source.rect, shot: image, browser: b)
                overlay.onFinish = { [weak self] action, png in self?.captureFinished(action, png) }
                self.captureOverlay = overlay
                if let lift { overlay.lift(lift) }
            }
        }
    }

    /// The focused page on screen.
    private func captureSource() -> (browser: DriftBrowser, window: NSWindow, rect: NSRect)? {
        guard let rt = browsers.visibleRuntime, let window = self.window else { return nil }
        let browser = rt.browser
        guard browser.isCreated, !browser.isClosed else { return nil }
        guard let rect = pageScreenRect(browser: browser) else { return nil }
        return (browser, window, rect)
    }

    func pageScreenRect(_ rt: TabRuntime) -> NSRect? {
        pageScreenRect(browser: rt.browser)
    }

    private func pageScreenRect(browser: DriftBrowser) -> NSRect? {
        let view = browser.containerView
        guard let w = view.window, !view.isHiddenOrHasHiddenAncestor, view.bounds.width > 1, view.bounds.height > 1 else { return nil }
        return w.convertToScreen(view.convert(view.bounds, to: nil))
    }

    static func screenshotImage(_ shot: String?) -> CGImage? {
        guard let shot, let o = try? JSONSerialization.jsonObject(with: Data(shot.utf8)) as? [String: Any],
              let b64 = o["data"] as? String, let png = Data(base64Encoded: b64),
              let source = CGImageSourceCreateWithData(png as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
