import SwiftUI
import WebKit
import UIKit

final class WebViewStore: ObservableObject {
    weak var webView: WKWebView?
    @Published var isLoading: Bool = false
    @Published var loadError: String? = nil

    @Published var pageTopColor: Color? = nil
    @Published var pageBottomColor: Color? = nil
    @Published var isPageTopDark: Bool? = nil

    func load(urlString: String) {
        guard let url = URL(string: urlString) else {
            loadError = "无效的网址格式：\(urlString)"
            return
        }
        loadError = nil
        let request = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 30)
        webView?.load(request)
    }

    func reload() {
        loadError = nil
        webView?.reload()
    }

    func clearCacheAndReload() {
        let dataStore = WKWebsiteDataStore.default()
        let types: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]
        dataStore.removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            DispatchQueue.main.async {
                self?.reload()
            }
        }
    }
}

struct WebViewContainer: UIViewRepresentable {
    let urlString: String
    let ignoreTopSafeArea: Bool
    let adBlockEnabled: Bool
    @ObservedObject var store: WebViewStore

    // 常见网页广告域名与弹窗拦截规则（iOS 原生 Safari 内容拦截器引擎）
    private static let adBlockRulesJSON = #"""
    [
      {
        "trigger": { "url-filter": ".*(doubleclick\\.net|googlesyndication\\.com|googleadservices\\.com|adnxs\\.com|taboola\\.com|outbrain\\.com|popads\\.net|popcash\\.net|propellerads\\.com|exoclick\\.com|juicyads\\.com|adsterra\\.com|cpro\\.baidu\\.com|pos\\.baidu\\.com|hm\\.baidu\\.com|tanx\\.com|allyes\\.com|360yield\\.com|criteo\\.com|amazon-adsystem\\.com).*" },
        "action": { "type": "block" }
      },
      {
        "trigger": { "url-filter": ".*" },
        "action": {
          "type": "css-display-none",
          "selector": "ins.adsbygoogle, [id^='google_ads_'], [class*='ad-banner'], [class*='ad_banner'], [id*='ad-banner'], .ad-container, .ads-wrapper, iframe[src*='ads'], iframe[src*='doubleclick']"
        }
      }
    ]
    """#

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let initJS = #"""
        (function() {
            function parseRGB(str) {
                if (!str || str === 'transparent' || str === 'rgba(0, 0, 0, 0)') return null;
                const m = str.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([\d.]+))?\)/);
                if (!m) return null;
                const a = m[4] !== undefined ? parseFloat(m[4]) : 1;
                if (a < 0.15) return null;
                return { r: parseInt(m[1]), g: parseInt(m[2]), b: parseInt(m[3]) };
            }

            function sampleColorAt(x, y) {
                const els = document.elementsFromPoint ? document.elementsFromPoint(x, y) : [];
                for (let el of els) {
                    const bg = getComputedStyle(el).backgroundColor;
                    const rgb = parseRGB(bg);
                    if (rgb) return rgb;
                }
                return parseRGB(getComputedStyle(document.body).backgroundColor)
                    || parseRGB(getComputedStyle(document.documentElement).backgroundColor);
            }

            function reportThemeColors() {
                try {
                    const w = window.innerWidth || 390;
                    const h = window.innerHeight || 844;
                    const topRGB = sampleColorAt(w / 2, 12);
                    const bottomRGB = sampleColorAt(w / 2, h - 12) || topRGB;
                    if (topRGB && window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.themeColor) {
                        window.webkit.messageHandlers.themeColor.postMessage({
                            topR: topRGB.r, topG: topRGB.g, topB: topRGB.b,
                            botR: bottomRGB.r, botG: bottomRGB.g, botB: bottomRGB.b
                        });
                    }
                } catch (e) {}
            }

            document.addEventListener('DOMContentLoaded', function() {
                var meta = document.querySelector('meta[name="viewport"]');
                if (meta) {
                    if (!meta.content.includes('viewport-fit=cover')) {
                        meta.content = meta.content + ', viewport-fit=cover';
                    }
                } else {
                    meta = document.createElement('meta');
                    meta.name = 'viewport';
                    meta.content = 'width=device-width, initial-scale=1.0, viewport-fit=cover';
                    document.head.appendChild(meta);
                }

                setTimeout(reportThemeColors, 300);
                setTimeout(reportThemeColors, 1200);

                const observer = new MutationObserver(function() {
                    clearTimeout(window.__stColorTimer);
                    window.__stColorTimer = setTimeout(reportThemeColors, 250);
                });
                if (document.documentElement) {
                    observer.observe(document.documentElement, { attributes: true, attributeFilter: ['style', 'class', 'data-theme'] });
                }
                if (document.body) {
                    observer.observe(document.body, { attributes: true, attributeFilter: ['style', 'class'] });
                }
            });

            window.addEventListener('load', function() {
                setTimeout(reportThemeColors, 500);
            });

            const origClick = HTMLAnchorElement.prototype.click;
            HTMLAnchorElement.prototype.click = function() {
                if (this.href && this.href.startsWith('blob:') && this.download) {
                    const filename = this.download || 'export.json';
                    fetch(this.href)
                        .then(r => r.blob())
                        .then(blob => {
                            const reader = new FileReader();
                            reader.onloadend = function() {
                                const base64 = reader.result.split(',')[1];
                                window.webkit.messageHandlers.blobDownload.postMessage({
                                    filename: filename,
                                    data: base64
                                });
                            };
                            reader.readAsDataURL(blob);
                        });
                    return;
                }
                return origClick.apply(this, arguments);
            };
        })();
        """#
        let script = WKUserScript(source: initJS, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        config.userContentController.addUserScript(script)
        config.userContentController.add(context.coordinator, name: "blobDownload")
        config.userContentController.add(context.coordinator, name: "themeColor")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear

        store.webView = webView
        context.coordinator.lastLoadedURL = urlString
        context.coordinator.lastAdBlockState = adBlockEnabled
        applyAdBlocker(to: webView, enabled: adBlockEnabled) {
            store.load(urlString: urlString)
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.lastAdBlockState != adBlockEnabled {
            context.coordinator.lastAdBlockState = adBlockEnabled
            applyAdBlocker(to: uiView, enabled: adBlockEnabled) {
                store.reload()
            }
        }
        if context.coordinator.lastLoadedURL != urlString {
            context.coordinator.lastLoadedURL = urlString
            store.load(urlString: urlString)
        }
    }

    private func applyAdBlocker(to webView: WKWebView, enabled: Bool, completion: @escaping () -> Void) {
        let controller = webView.configuration.userContentController
        controller.removeAllContentRuleLists()
        guard enabled else {
            completion()
            return
        }
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "BaiBaoGeAdBlocker",
            encodedContentRuleList: Self.adBlockRulesJSON
        ) { ruleList, _ in
            DispatchQueue.main.async {
                if let ruleList = ruleList {
                    controller.add(ruleList)
                }
                completion()
            }
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "blobDownload")
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "themeColor")
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate {
        let store: WebViewStore
        var lastLoadedURL: String = ""
        var lastAdBlockState: Bool = true
        private var pendingDownloadURL: URL?

        init(store: WebViewStore) {
            self.store = store
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.store.isLoading = true
                self.store.loadError = nil
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.store.isLoading = false
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let nsError = error as NSError
            if nsError.code == NSURLErrorCancelled { return }
            DispatchQueue.main.async {
                self.store.isLoading = false
                self.store.loadError = error.localizedDescription
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            let nsError = error as NSError
            if nsError.code == NSURLErrorCancelled { return }
            DispatchQueue.main.async {
                self.store.isLoading = false
                self.store.loadError = error.localizedDescription
            }
        }

        func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
               let trust = challenge.protectionSpace.serverTrust {
                completionHandler(.useCredential, URLCredential(trust: trust))
            } else {
                completionHandler(.performDefaultHandling, nil)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if navigationResponse.canShowMIMEType {
                decisionHandler(.allow)
            } else {
                decisionHandler(.download)
            }
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
        }

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(suggestedFilename)
            try? FileManager.default.removeItem(at: tempURL)
            pendingDownloadURL = tempURL
            completionHandler(tempURL)
        }

        func downloadDidFinish(_ download: WKDownload) {
            if let fileURL = pendingDownloadURL {
                DispatchQueue.main.async {
                    Self.presentShareSheet(for: fileURL)
                }
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "themeColor", let body = message.body as? [String: Any] {
                let topR = (body["topR"] as? Double) ?? 255
                let topG = (body["topG"] as? Double) ?? 255
                let topB = (body["topB"] as? Double) ?? 255
                let botR = (body["botR"] as? Double) ?? topR
                let botG = (body["botG"] as? Double) ?? topG
                let botB = (body["botB"] as? Double) ?? topB

                let luminance = (0.299 * topR + 0.587 * topG + 0.114 * topB) / 255.0
                DispatchQueue.main.async {
                    self.store.pageTopColor = Color(red: topR / 255.0, green: topG / 255.0, blue: topB / 255.0)
                    self.store.pageBottomColor = Color(red: botR / 255.0, green: botG / 255.0, blue: botB / 255.0)
                    self.store.isPageTopDark = luminance < 0.55
                }
                return
            }

            if message.name == "blobDownload",
               let body = message.body as? [String: String],
               let filename = body["filename"],
               let base64 = body["data"],
               let fileData = Data(base64Encoded: base64) {
                let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
                do {
                    try fileData.write(to: tempURL)
                    DispatchQueue.main.async {
                        Self.presentShareSheet(for: tempURL)
                    }
                } catch {
                    print("[Download] Failed to save blob: \(error)")
                }
            }
        }

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler() })
            Self.topViewController()?.present(alert, animated: true)
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
            Self.topViewController()?.present(alert, animated: true)
        }

        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { tf in
                tf.text = defaultText
            }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
                completionHandler(alert.textFields?.first?.text)
            })
            Self.topViewController()?.present(alert, animated: true)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            // 如果开启了防广告，拦截第三方域名强行弹出的新窗口
            if AppSettings.shared.adBlockEnabled,
               let targetHost = navigationAction.request.url?.host,
               let currentHost = webView.url?.host,
               targetHost != currentHost {
                return nil
            }
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }

        private static func topViewController() -> UIViewController? {
            let scene = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive }
            var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
            while let presented = top?.presentedViewController {
                top = presented
            }
            return top
        }

        private static func presentShareSheet(for url: URL) {
            guard let vc = topViewController() else { return }
            let activityVC = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            if let popover = activityVC.popoverPresentationController {
                popover.sourceView = vc.view
                popover.sourceRect = CGRect(x: vc.view.bounds.midX, y: vc.view.bounds.midY, width: 0, height: 0)
            }
            vc.present(activityVC, animated: true)
        }
    }
}
