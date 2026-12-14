import SwiftUI
import WebKit
import UIKit

final class WebViewController: ObservableObject {
    weak var webView: WKWebView?
    @Published var sampledTopColor: Color = Color(uiColor: .systemBackground)
    @Published var currentURLString: String = ""

    func load(urlString: String) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized = (trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://"))
            ? trimmed
            : "http://\(trimmed)"
        guard let url = URL(string: normalized) else { return }
        currentURLString = normalized
        webView?.load(URLRequest(url: url))
    }

    func reload() {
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
}

struct WebViewContainer: UIViewRepresentable {
    let urlString: String
    let adBlockEnabled: Bool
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

        let colorSamplerJS = #"""
        (function() {
            function parseRGB(str) {
                if (!str) return null;
                var m = str.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([\d.]+))?\)/);
                if (!m) return null;
                var a = m[4] !== undefined ? parseFloat(m[4]) : 1;
                if (a < 0.15) return null;
                return { r: parseInt(m[1], 10), g: parseInt(m[2], 10), b: parseInt(m[3], 10) };
            }
            function sample() {
                try {
                    var candidates = [
                        document.querySelector('#top-settings-holder'),
                        document.querySelector('#top-bar'),
                        document.querySelector('header'),
                        document.body,
                        document.documentElement
                    ];
                    for (var i = 0; i < candidates.length; i++) {
                        var el = candidates[i];
                        if (!el) continue;
                        var bg = window.getComputedStyle(el).backgroundColor;
                        var rgb = parseRGB(bg);
                        if (rgb) {
                            window.webkit.messageHandlers.themeColor.postMessage(rgb);
                            return;
                        }
                    }
                } catch (e) {}
            }
            var timer = null;
            function scheduleSample() {
                if (timer) clearTimeout(timer);
                timer = setTimeout(sample, 450);
            }
            window.addEventListener('load', scheduleSample);
            if (document.documentElement) {
                var obs = new MutationObserver(scheduleSample);
                obs.observe(document.documentElement, { attributes: true, subtree: false, childList: true });
            }
            setTimeout(sample, 800);
            setTimeout(sample, 2200);
        })();
        """#

        let script = WKUserScript(source: colorSamplerJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        userContentController.addUserScript(script)
        AdBlockManager.shared.apply(to: userContentController, enabled: adBlockEnabled)

        config.userContentController = userContentController

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = true

        controller.webView = webView
        controller.load(urlString: urlString)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let normalizedTarget = normalize(urlString)
        let normalizedCurrent = normalize(controller.currentURLString)
        if !normalizedTarget.isEmpty && normalizedTarget != normalizedCurrent {
            controller.load(urlString: urlString)
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "themeColor")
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

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "themeColor",
                  let dict = message.body as? [String: Any],
                  let r = dict["r"] as? Int,
                  let g = dict["g"] as? Int,
                  let b = dict["b"] as? Int else { return }

            let sampled = Color(
                red: Double(r) / 255.0,
                green: Double(g) / 255.0,
                blue: Double(b) / 255.0
            )
            DispatchQueue.main.async {
                withAnimation(.easeInOut(duration: 0.25)) {
                    self.controller.sampledTopColor = sampled
                }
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
