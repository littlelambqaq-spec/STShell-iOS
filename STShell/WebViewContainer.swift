import SwiftUI
import WebKit
import UIKit
import CoreGraphics

final class WebViewController: ObservableObject {
    weak var webView: WKWebView?
    @Published var sampledTopColor: Color = Color(uiColor: .systemBackground)
    @Published var isTopColorLight: Bool? = nil
    @Published var currentURLString: String = ""
    @Published var isLoading: Bool = false
    @Published var loadErrorMessage: String? = nil

    private var sampleWorkItem: DispatchWorkItem?
    private var isSampling: Bool = false
    fileprivate var didAutoRetryCurrentLoad: Bool = false

    func load(urlString: String) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized = (trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://"))
            ? trimmed
            : "http://\(trimmed)"
        guard let url = URL(string: normalized) else { return }

        currentURLString = normalized
        didAutoRetryCurrentLoad = false
        DispatchQueue.main.async {
            self.loadErrorMessage = nil
            self.isLoading = true
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        webView?.load(request)
    }

    func reload() {
        didAutoRetryCurrentLoad = false
        DispatchQueue.main.async {
            self.loadErrorMessage = nil
            self.isLoading = true
        }
        if webView?.url != nil {
            webView?.reload()
        } else if !currentURLString.isEmpty {
            load(urlString: currentURLString)
        }
    }

    func applyAdBlock(enabled: Bool) {
        guard let controller = webView?.configuration.userContentController else { return }
        AdBlockManager.shared.apply(to: controller, enabled: enabled)
    }

    func clearCache(completion: @escaping () -> Void) {
        let dataTypes = Set([
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeFetchCache,
            WKWebsiteDataTypeOfflineWebApplicationCache
        ])
        WKWebsiteDataStore.default().removeData(ofTypes: dataTypes, modifiedSince: Date(timeIntervalSince1970: 0)) {
            DispatchQueue.main.async {
                completion()
            }
        }
    }

    func scheduleTopColorSample(delay: TimeInterval = 0.25) {
        sampleWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.sampleTopEdgePixels()
        }
        sampleWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func sampleTopEdgePixels() {
        guard !isSampling,
              UIApplication.shared.applicationState == .active,
              let webView = webView,
              webView.window != nil,
              webView.bounds.width > 20,
              webView.bounds.height > 20 else {
            return
        }

        isSampling = true
        let width = webView.bounds.width
        let insetX: CGFloat = min(14, width * 0.08)

        let config = WKSnapshotConfiguration()
        config.rect = CGRect(x: insetX, y: 1, width: max(width - insetX * 2, 12), height: 4)
        config.snapshotWidth = NSNumber(value: 48)
        config.afterScreenUpdates = false

        webView.takeSnapshot(with: config) { [weak self] image, _ in
            guard let self = self else { return }
            self.isSampling = false

            guard let cgImage = image?.cgImage,
                  let result = Self.extractMedianColor(from: cgImage) else {
                return
            }

            DispatchQueue.main.async {
                withAnimation(.easeInOut(duration: 0.22)) {
                    self.sampledTopColor = result.color
                    self.isTopColorLight = result.isLight
                }
            }
        }
    }

    func applyFallbackRGB(r: Int, g: Int, b: Int) {
        let rf = Double(r) / 255.0
        let gf = Double(g) / 255.0
        let bf = Double(b) / 255.0
        let lum = 0.299 * rf + 0.587 * gf + 0.114 * bf
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.22)) {
                self.sampledTopColor = Color(red: rf, green: gf, blue: bf)
                self.isTopColorLight = lum > 0.58
            }
        }
    }

    private static func extractMedianColor(from cgImage: CGImage) -> (color: Color, isLight: Bool)? {
        let sampleW = 32
        let sampleH = 2
        let bytesPerPixel = 4
        let bytesPerRow = sampleW * bytesPerPixel
        var rawData = [UInt8](repeating: 0, count: sampleW * sampleH * bytesPerPixel)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let ctx = CGContext(
            data: &rawData,
            width: sampleW,
            height: sampleH,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))

        var rs: [Double] = []
        var gs: [Double] = []
        var bs: [Double] = []
        rs.reserveCapacity(sampleW * sampleH)
        gs.reserveCapacity(sampleW * sampleH)
        bs.reserveCapacity(sampleW * sampleH)

        for i in stride(from: 0, to: rawData.count, by: 4) {
            let a = Double(rawData[i + 3]) / 255.0
            guard a > 0.15 else { continue }
            let r = min(Double(rawData[i]) / 255.0 / a, 1.0)
            let g = min(Double(rawData[i + 1]) / 255.0 / a, 1.0)
            let b = min(Double(rawData[i + 2]) / 255.0 / a, 1.0)
            rs.append(r)
            gs.append(g)
            bs.append(b)
        }

        guard !rs.isEmpty else { return nil }
        rs.sort()
        gs.sort()
        bs.sort()

        let mid = rs.count / 2
        let r = rs[mid]
        let g = gs[mid]
        let b = bs[mid]
        let lum = 0.299 * r + 0.587 * g + 0.114 * b

        return (Color(red: r, green: g, blue: b), lum > 0.58)
    }
}

struct WebViewContainer: UIViewRepresentable {
    let urlString: String
    let adBlockEnabled: Bool
    let appearanceMode: Int
    @ObservedObject var controller: WebViewController

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        let userContentController = WKUserContentController()
        userContentController.add(context.coordinator, name: "themeColor")
        userContentController.add(context.coordinator, name: "themeChanged")

        let themeObserverJS = #"""
        (function() {
            var notifyTimer = null;
            function notifyNative(delay) {
                if (notifyTimer) clearTimeout(notifyTimer);
                notifyTimer = setTimeout(function() {
                    try {
                        window.webkit.messageHandlers.themeChanged.postMessage(1);
                    } catch (e) {}
                }, delay || 350);
            }

            function parseRGB(str) {
                if (!str) return null;
                var m = str.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([\d.]+))?\)/);
                if (!m) return null;
                var a = m[4] !== undefined ? parseFloat(m[4]) : 1;
                if (a < 0.85) return null;
                return { r: parseInt(m[1], 10), g: parseInt(m[2], 10), b: parseInt(m[3], 10) };
            }

            function sendFallbackColor() {
                try {
                    var candidates = [
                        document.querySelector('#top-settings-holder'),
                        document.querySelector('#top-bar'),
                        document.body,
                        document.documentElement
                    ];
                    for (var i = 0; i < candidates.length; i++) {
                        var el = candidates[i];
                        if (!el) continue;
                        var rgb = parseRGB(window.getComputedStyle(el).backgroundColor);
                        if (rgb) {
                            window.webkit.messageHandlers.themeColor.postMessage(rgb);
                            return;
                        }
                    }
                } catch (e) {}
            }

            function attachObservers() {
                try {
                    var attrObs = new MutationObserver(function() {
                        notifyNative(320);
                    });

                    var targets = [
                        document.documentElement,
                        document.body,
                        document.querySelector('#bg1'),
                        document.querySelector('#bg_custom'),
                        document.querySelector('#top-settings-holder'),
                        document.querySelector('#top-bar'),
                        document.querySelector('#sheld')
                    ];
                    for (var i = 0; i < targets.length; i++) {
                        if (targets[i]) {
                            attrObs.observe(targets[i], { attributes: true, attributeFilter: ['style', 'class'] });
                        }
                    }

                    if (document.head) {
                        var headObs = new MutationObserver(function() {
                            notifyNative(400);
                        });
                        headObs.observe(document.head, { childList: true, subtree: true, characterData: true });
                    }
                } catch (e) {}
            }

            window.addEventListener('load', function() {
                sendFallbackColor();
                attachObservers();
                notifyNative(300);
                setTimeout(function() { attachObservers(); notifyNative(100); }, 1500);
                setTimeout(function() { notifyNative(100); }, 3200);
            });

            document.addEventListener('click', function() { notifyNative(420); }, true);
            document.addEventListener('change', function() { notifyNative(350); }, true);
            document.addEventListener('input', function(e) {
                var t = e && e.target;
                if (t && (t.type === 'color' || t.type === 'range' || t.tagName === 'SELECT')) {
                    notifyNative(350);
                }
            }, true);

            attachObservers();
            notifyNative(600);
        })();
        """#

        let script = WKUserScript(source: themeObserverJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        userContentController.addUserScript(script)
        AdBlockManager.shared.apply(to: userContentController, enabled: adBlockEnabled)

        config.userContentController = userContentController

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = true
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = true
        applyInterfaceStyle(to: webView)

        controller.webView = webView
        controller.load(urlString: urlString)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        applyInterfaceStyle(to: uiView)

        let normalizedTarget = normalize(urlString)
        let normalizedCurrent = normalize(controller.currentURLString)
        if !normalizedTarget.isEmpty && normalizedTarget != normalizedCurrent {
            controller.load(urlString: urlString)
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "themeColor")
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "themeChanged")
    }

    private func applyInterfaceStyle(to webView: WKWebView) {
        switch appearanceMode {
        case 1:
            webView.overrideUserInterfaceStyle = .light
        case 2:
            webView.overrideUserInterfaceStyle = .dark
        default:
            let sysStyle = UIScreen.main.traitCollection.userInterfaceStyle
            webView.overrideUserInterfaceStyle = sysStyle == .unspecified ? .light : sysStyle
        }
    }

    private func normalize(_ str: String) -> String {
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return trimmed
        }
        return trimmed.isEmpty ? "" : "http://\(trimmed)"
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        private let controller: WebViewController

        init(controller: WebViewController) {
            self.controller = controller
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.controller.loadErrorMessage = nil
                self.controller.isLoading = true
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.controller.isLoading = false
                self.controller.loadErrorMessage = nil
            }
            controller.scheduleTopColorSample(delay: 0.35)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
                self?.controller.sampleTopEdgePixels()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                self?.controller.sampleTopEdgePixels()
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleLoadFailure(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleLoadFailure(error)
        }

        private func handleLoadFailure(_ error: Error) {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                return
            }

            // First failure after reinstall is frequently caused by iOS Local Network permission prompt.
            // Retry once automatically after 1.5s before showing the error card.
            if !controller.didAutoRetryCurrentLoad {
                controller.didAutoRetryCurrentLoad = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    guard let self = self else { return }
                    let target = self.controller.currentURLString
                    guard !target.isEmpty, let url = URL(string: target) else { return }
                    self.controller.webView?.load(URLRequest(url: url))
                }
                return
            }

            DispatchQueue.main.async {
                self.controller.isLoading = false
                self.controller.loadErrorMessage = error.localizedDescription
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "themeChanged" {
                controller.scheduleTopColorSample(delay: 0.18)
                return
            }

            if message.name == "themeColor",
               controller.isTopColorLight == nil,
               let dict = message.body as? [String: Any],
               let r = dict["r"] as? Int,
               let g = dict["g"] as? Int,
               let b = dict["b"] as? Int {
                controller.applyFallbackRGB(r: r, g: g, b: b)
            }
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
            presentAlert(title: "柏宝阁", message: message) { alert in
                alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
            }
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            presentAlert(title: "柏宝阁", message: message) { alert in
                alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
                alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
            }
        }

        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
            presentAlert(title: "柏宝阁", message: prompt) { alert in
                alert.addTextField { tf in tf.text = defaultText }
                alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
                alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
                    completionHandler(alert.textFields?.first?.text)
                })
            }
        }

        private func presentAlert(title: String, message: String, configure: (UIAlertController) -> Void) {
            guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                  let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
                return
            }
            var topVC = root
            while let presented = topVC.presentedViewController {
                topVC = presented
            }
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            configure(alert)
            topVC.present(alert, animated: true)
        }
    }
}
