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
    private var pollTimer: Timer?
    private var isGeneratingReply: Bool = false
    fileprivate var didAutoRetryCurrentLoad: Bool = false

    deinit {
        pollTimer?.invalidate()
    }

    func startBackgroundMonitor() {
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: 1.2, repeats: true) { [weak self] _ in
            self?.tickWebMonitorIfNeeded()
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    func setGeneratingState(_ active: Bool) {
        isGeneratingReply = active
    }

    private func tickWebMonitorIfNeeded() {
        guard let webView = webView else { return }
        let manager = NotificationManager.shared
        guard manager.isGenNotifyEnabled || manager.isErrNotifyEnabled else { return }
        let inBackground = UIApplication.shared.applicationState != .active
        guard inBackground || isGeneratingReply else { return }
        webView.evaluateJavaScript("window.__bbgTick ? window.__bbgTick() : ''", completionHandler: nil)
    }

    func load(urlString: String) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized = (trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://"))
            ? trimmed
            : "http://\(trimmed)"
        guard let url = URL(string: normalized) else { return }

        currentURLString = normalized
        didAutoRetryCurrentLoad = false
        isGeneratingReply = false
        NotificationManager.shared.setGenerationActive(false)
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
        isGeneratingReply = false
        NotificationManager.shared.setGenerationActive(false)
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
        userContentController.add(context.coordinator, name: "bbgAlert")

        let bbgMonitorJS = #"""
        (function() {
            if (window.__bbgIOSAlertInstalled) return;
            window.__bbgIOSAlertInstalled = true;

            var lastErrText = "";
            var lastErrTime = 0;
            var lastDoneTime = 0;
            var lastStopTime = 0;
            var isGenerating = false;
            var genStartTime = 0;
            var userStopped = false;
            var genHadError = false;
            var pendingDoneAt = 0;
            var pendingErrAt = 0;
            var pendingErrMsg = "";
            var stEventHooked = false;
            var toastrHooked = false;

            function postNative(payload) {
                try {
                    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.bbgAlert) {
                        window.webkit.messageHandlers.bbgAlert.postMessage(payload);
                    }
                } catch (e) {}
            }

            function notifyGenState(active) {
                postNative({ type: "genState", active: !!active });
            }

            function markGenStart() {
                var wasGen = isGenerating;
                isGenerating = true;
                userStopped = false;
                genHadError = false;
                pendingDoneAt = 0;
                pendingErrAt = 0;
                pendingErrMsg = "";
                genStartTime = Date.now();
                if (!wasGen) {
                    notifyGenState(true);
                }
            }

            function markUserStop() {
                userStopped = true;
                lastStopTime = Date.now();
                pendingDoneAt = 0;
                pendingErrAt = 0;
                if (isGenerating) {
                    isGenerating = false;
                    notifyGenState(false);
                }
            }

            function stripHtml(html) {
                return String(html || "").replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim();
            }

            function reportError(rawMsg) {
                var now = Date.now();
                if (userStopped || (now - lastStopTime < 2500)) return;
                genHadError = true;
                pendingDoneAt = 0;
                pendingErrAt = 0;
                if (isGenerating) {
                    isGenerating = false;
                    notifyGenState(false);
                }

                var clean = stripHtml(rawMsg) || "酒馆请求或生成过程中出现错误";
                if (clean.length > 120) clean = clean.slice(0, 120) + "…";
                if (clean === lastErrText && now - lastErrTime < 4000) return;
                lastErrText = clean;
                lastErrTime = now;
                postNative({ type: "error", body: clean });
            }

            function scheduleFallbackError(msg, delayMs) {
                var now = Date.now();
                if (userStopped || (now - lastStopTime < 2500)) return;
                genHadError = true;
                pendingDoneAt = 0;
                pendingErrMsg = msg;
                pendingErrAt = now + (delayMs || 300);
                setTimeout(flushPendingErr, (delayMs || 300) + 20);
            }

            function flushPendingErr() {
                if (!pendingErrAt) return;
                var now = Date.now();
                if (now < pendingErrAt) return;
                var msg = pendingErrMsg;
                pendingErrAt = 0;
                pendingErrMsg = "";
                if (now - lastErrTime > 1200) {
                    reportError(msg);
                }
            }

            function extractCleanPreview(mesNode) {
                var txt = mesNode.querySelector(".mes_text");
                if (!txt) return "";
                try {
                    var clone = txt.cloneNode(true);
                    var codeNodes = clone.querySelectorAll("style, script, noscript, svg");
                    for (var i = 0; i < codeNodes.length; i++) {
                        codeNodes[i].remove();
                    }
                    var proseClone = clone.cloneNode(true);
                    var metaNodes = proseClone.querySelectorAll("details, think, thinking, .mes_reasoning, .reasoning_block, [hidden]");
                    for (var j = 0; j < metaNodes.length; j++) {
                        metaNodes[j].remove();
                    }
                    var clean = (proseClone.textContent || "").replace(/\s+/g, " ").trim();
                    if (!clean) {
                        clean = (clone.textContent || "").replace(/\s+/g, " ").trim();
                    }
                    if (clean.length > 86) {
                        clean = clean.slice(0, 86) + "…";
                    }
                    return clean;
                } catch (e) {
                    var fallback = (txt.textContent || "").replace(/\s+/g, " ").trim();
                    return fallback.length > 86 ? fallback.slice(0, 86) + "…" : fallback;
                }
            }

            function reportDone() {
                var now = Date.now();
                if (now - lastDoneTime < 2200) return;
                if (userStopped || (now - lastStopTime < 3000)) return;
                if (genHadError || (now - lastErrTime < 3500)) return;

                var charName = "";
                var snippet = "";
                if (typeof document !== "undefined") {
                    try {
                        var allMes = document.querySelectorAll("#chat .mes");
                        var lastMes = allMes.length > 0 ? allMes[allMes.length - 1] : null;
                        if (lastMes) {
                            if (lastMes.getAttribute("is_user") === "true") {
                                return;
                            }
                            var ch = lastMes.querySelector(".ch_name, .name_text");
                            charName = ch && ch.textContent ? ch.textContent.trim() : "";
                            snippet = extractCleanPreview(lastMes);
                        }
                    } catch (e) {}
                }

                lastDoneTime = now;
                var body = snippet || "AI 回复已生成完毕，点击返回查看";
                postNative({
                    type: "done",
                    character: charName,
                    body: body
                });
            }

            function scheduleDone(delayMs) {
                if (userStopped || genHadError || (Date.now() - lastStopTime < 3000) || (Date.now() - lastErrTime < 3500)) {
                    return;
                }
                pendingDoneAt = Date.now() + (delayMs || 450);
                setTimeout(flushPendingDone, (delayMs || 450) + 30);
            }

            function flushPendingDone() {
                if (!pendingDoneAt) return;
                if (Date.now() < pendingDoneAt) return;
                pendingDoneAt = 0;
                reportDone();
            }

            // 1. Capture manual stop taps (touch / pointer / click on iOS)
            function onPotentialStopEvent(ev) {
                var t = ev && ev.target;
                if (t && t.closest && t.closest("#mes_stop, .mes_stop, [data-i18n='Stop']")) {
                    markUserStop();
                }
            }
            if (typeof document !== "undefined") {
                document.addEventListener("pointerdown", onPotentialStopEvent, true);
                document.addEventListener("touchstart", onPotentialStopEvent, true);
                document.addEventListener("click", onPotentialStopEvent, true);
            }

            // 2. Hook window.toastr.error
            function tryHookToastr() {
                if (toastrHooked) return;
                if (window.toastr && typeof window.toastr.error === "function") {
                    toastrHooked = true;
                    var origErr = window.toastr.error;
                    window.toastr.error = function(message, title) {
                        try {
                            var combined = (title ? stripHtml(title) + "：" : "") + stripHtml(message);
                            if (combined) reportError(combined);
                        } catch (e) {}
                        return origErr.apply(this, arguments);
                    };
                }
            }
            tryHookToastr();

            // 3. DOM observer for .toast-error popups
            var seenToasts = typeof WeakSet !== "undefined" ? new WeakSet() : null;
            function scanErrorToasts() {
                if (typeof document === "undefined" || !document.querySelectorAll) return;
                var errs = document.querySelectorAll("#toast-container .toast-error, .toast.toast-error");
                for (var i = 0; i < errs.length; i++) {
                    var node = errs[i];
                    if (seenToasts && seenToasts.has(node)) continue;
                    if (seenToasts) seenToasts.add(node);
                    var title = node.querySelector(".toast-title");
                    var body = node.querySelector(".toast-message");
                    var text = ((title ? title.textContent + "：" : "") + (body ? body.textContent : node.textContent || "")).trim();
                    if (text) reportError(text);
                }
            }

            function attachDomObserver() {
                if (typeof document === "undefined" || !document.documentElement || window.__bbgDomObsAttached) return;
                window.__bbgDomObsAttached = true;
                new MutationObserver(scanErrorToasts).observe(document.documentElement, { childList: true, subtree: true });
            }
            attachDomObserver();
            if (typeof document !== "undefined") {
                document.addEventListener("DOMContentLoaded", attachDomObserver);
            }

            // 4. Intercept fetch & XHR generation requests for streaming / HTTP / JSON errors
            var GEN_URL_RE = /(\/generate\b|generateContent|streamGenerateContent|\/chat\/completions\b|\/v1\/completions\b|\/v1\/messages\b|\/api\/backends\/(chat-completions|text-completions)\/generate)/i;
            var NON_GEN_RE = /\/(save|get|rename|delete|export|import|recent|search|tags|settings|status|models|list|token|count|tokenize|image|tts|voice|translate|caption|classify|embed|vector|abort|stop)/i;

            function isGenRequest(urlStr, methodStr) {
                if (!urlStr) return false;
                var m = String(methodStr || "GET").toUpperCase();
                if (m !== "POST") return false;
                if (!GEN_URL_RE.test(urlStr)) return false;
                if (NON_GEN_RE.test(urlStr) && !/\/backends\/(chat-completions|text-completions)\/generate/i.test(urlStr)) return false;
                return true;
            }

            function extractErrFromJson(obj) {
                if (!obj || typeof obj !== "object") return "";
                if (obj.error) {
                    if (typeof obj.error === "string") return obj.error;
                    if (typeof obj.error.message === "string") return obj.error.message;
                    if (typeof obj.message === "string") return obj.message;
                    if (obj.error === true) return obj.detail || "酒馆接口返回错误";
                    try { return JSON.stringify(obj.error); } catch (e) { return "酒馆接口返回错误"; }
                }
                return "";
            }

            if (window.fetch && !window.__bbgFetchHooked) {
                window.__bbgFetchHooked = true;
                var origFetch = window.fetch;
                window.fetch = function(input, init) {
                    var urlStr = typeof input === "string" ? input : (input && input.url ? input.url : "");
                    var methodStr = (init && init.method) || (input && input.method) || "GET";
                    var isGen = isGenRequest(urlStr, methodStr);
                    if (isGen) {
                        markGenStart();
                    }
                    return origFetch.apply(this, arguments).then(function(res) {
                        if (isGen) {
                            if (!res.ok && res.status >= 400) {
                                genHadError = true;
                                pendingDoneAt = 0;
                                try {
                                    res.clone().text().then(function(txt) {
                                        var detail = "";
                                        try { detail = extractErrFromJson(JSON.parse(txt)); } catch (e) {}
                                        if (!detail && txt) detail = stripHtml(txt).slice(0, 80);
                                        scheduleFallbackError("生成请求失败 (HTTP " + res.status + ")" + (detail ? "：" + detail : ""), 320);
                                    }).catch(function() {
                                        scheduleFallbackError("生成请求失败 (HTTP " + res.status + ")", 320);
                                    });
                                } catch (e) {
                                    scheduleFallbackError("生成请求失败 (HTTP " + res.status + ")", 320);
                                }
                            } else {
                                var ctype = (res.headers && res.headers.get ? (res.headers.get("content-type") || "") : "").toLowerCase();
                                if (ctype.indexOf("application/json") !== -1) {
                                    try {
                                        res.clone().json().then(function(data) {
                                            var jerr = extractErrFromJson(data);
                                            if (jerr) {
                                                scheduleFallbackError(jerr, 320);
                                            }
                                        }).catch(function() {});
                                    } catch (e) {}
                                } else if (ctype.indexOf("text/event-stream") !== -1 && res.body) {
                                    try {
                                        var reader = res.clone().body.getReader();
                                        var decoder = new TextDecoder();
                                        var tailBuf = "";
                                        (function pump() {
                                            reader.read().then(function(chunk) {
                                                if (chunk.done) return;
                                                tailBuf += decoder.decode(chunk.value, { stream: true });
                                                if (tailBuf.length > 4096) tailBuf = tailBuf.slice(-4096);
                                                if (tailBuf.indexOf('"error"') !== -1) {
                                                    var lines = tailBuf.split(/\r?\n/);
                                                    for (var k = 0; k < lines.length; k++) {
                                                        var ln = lines[k].trim();
                                                        if (ln.indexOf("data:") === 0) {
                                                            var payload = ln.slice(5).trim();
                                                            if (payload && payload !== "[DONE]") {
                                                                try {
                                                                    var parsed = JSON.parse(payload);
                                                                    var serr = extractErrFromJson(parsed);
                                                                    if (serr) reportError(serr);
                                                                } catch (e) {}
                                                            }
                                                        }
                                                    }
                                                }
                                                pump();
                                            }).catch(function(err) {
                                                if (!userStopped && (Date.now() - lastStopTime > 2500) && (!err || err.name !== "AbortError")) {
                                                    scheduleFallbackError("流式生成中断：" + (err && err.message ? err.message : "连接断开"), 320);
                                                }
                                            });
                                        })();
                                    } catch (e) {}
                                }
                            }
                        }
                        return res;
                    }).catch(function(err) {
                        if (isGen && !userStopped && (Date.now() - lastStopTime > 2500) && (!err || err.name !== "AbortError")) {
                            scheduleFallbackError("网络连接中断或请求失败：" + (err && err.message ? err.message : "未知错误"), 320);
                        }
                        throw err;
                    });
                };
            }

            if (window.XMLHttpRequest && !window.__bbgXhrHooked) {
                window.__bbgXhrHooked = true;
                var origOpen = XMLHttpRequest.prototype.open;
                var origSend = XMLHttpRequest.prototype.send;
                XMLHttpRequest.prototype.open = function(method, url) {
                    this.__bbgIsGen = isGenRequest(String(url || ""), String(method || "GET"));
                    return origOpen.apply(this, arguments);
                };
                XMLHttpRequest.prototype.send = function() {
                    if (this.__bbgIsGen) {
                        markGenStart();
                        var xhr = this;
                        xhr.addEventListener("load", function() {
                            if (xhr.status >= 400) {
                                scheduleFallbackError("生成请求失败 (HTTP " + xhr.status + ")", 320);
                            }
                        });
                        xhr.addEventListener("error", function() {
                            if (!userStopped && (Date.now() - lastStopTime > 2500)) {
                                scheduleFallbackError("网络连接中断或请求失败", 320);
                            }
                        });
                    }
                    return origSend.apply(this, arguments);
                };
            }

            // 5. Hook SillyTavern EventSource + DOM stop-button fallback
            function isStopButtonActive(btn) {
                if (!btn || btn.hidden) return false;
                var inlineDisp = btn.style && btn.style.display;
                if (inlineDisp === "none") return false;
                try {
                    var cs = window.getComputedStyle(btn);
                    if (cs.display === "none" || cs.visibility === "hidden") return false;
                    return true;
                } catch (e) {
                    return !!inlineDisp && inlineDisp !== "none";
                }
            }

            function tryHookSillyTavernEvents() {
                if (stEventHooked) return;
                try {
                    if (window.SillyTavern && typeof window.SillyTavern.getContext === "function") {
                        var ctx = window.SillyTavern.getContext();
                        var evSrc = ctx && ctx.eventSource;
                        var et = ctx && (ctx.event_types || ctx.eventTypes);
                        if (evSrc && typeof evSrc.on === "function") {
                            stEventHooked = true;
                            var evStart = (et && et.GENERATION_STARTED) || "generation_started";
                            var evStop = (et && et.GENERATION_STOPPED) || "generation_stopped";
                            var evEnd = (et && et.GENERATION_ENDED) || "generation_ended";

                            evSrc.on(evStart, function() {
                                markGenStart();
                            });
                            evSrc.on(evStop, function() {
                                markUserStop();
                            });
                            evSrc.on(evEnd, function() {
                                var wasGen = isGenerating;
                                var wasStopped = userStopped || (Date.now() - lastStopTime < 3000);
                                var hadErr = genHadError || (Date.now() - lastErrTime < 3500);
                                isGenerating = false;
                                userStopped = false;
                                notifyGenState(false);
                                if (!wasStopped && !hadErr && (wasGen || Date.now() - genStartTime < 600000)) {
                                    scheduleDone(450);
                                }
                            });
                        }
                    }
                } catch (e) {}
            }

            function pollState() {
                tryHookToastr();
                attachDomObserver();
                scanErrorToasts();
                tryHookSillyTavernEvents();
                flushPendingErr();
                flushPendingDone();

                if (isGenerating && Date.now() - genStartTime > 600000) {
                    isGenerating = false;
                    notifyGenState(false);
                }

                if (typeof document !== "undefined") {
                    var stopBtn = document.getElementById("mes_stop");
                    var domGen = isStopButtonActive(stopBtn) || !!(document.body && document.body.classList && document.body.classList.contains("generating"));
                    if (domGen && !isGenerating) {
                        markGenStart();
                    } else if (!domGen && isGenerating && !stEventHooked) {
                        var wasStopped = userStopped || (Date.now() - lastStopTime < 3000);
                        var hadErr = genHadError || (Date.now() - lastErrTime < 3500);
                        isGenerating = false;
                        userStopped = false;
                        notifyGenState(false);
                        if (!wasStopped && !hadErr) {
                            scheduleDone(480);
                        }
                    }
                }
            }

            window.__bbgTick = function() {
                pollState();
                return isGenerating ? "1" : "0";
            };

            setInterval(pollState, 500);
        })();
        """#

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

        let monitorScript = WKUserScript(source: bbgMonitorJS, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        let themeScript = WKUserScript(source: themeObserverJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        userContentController.addUserScript(monitorScript)
        userContentController.addUserScript(themeScript)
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
        controller.startBackgroundMonitor()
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
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "bbgAlert")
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
            controller.setGeneratingState(false)
            NotificationManager.shared.setGenerationActive(false)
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

            controller.setGeneratingState(false)
            NotificationManager.shared.setGenerationActive(false)
            DispatchQueue.main.async {
                self.controller.isLoading = false
                self.controller.loadErrorMessage = error.localizedDescription
                if UIApplication.shared.applicationState != .active {
                    NotificationManager.shared.sendErrorNotification(
                        messageBody: "无法连接到酒馆：\(error.localizedDescription)"
                    )
                }
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "bbgAlert",
               let dict = message.body as? [String: Any],
               let type = dict["type"] as? String {
                switch type {
                case "genState":
                    let active = (dict["active"] as? Bool) ?? false
                    controller.setGeneratingState(active)
                    NotificationManager.shared.setGenerationActive(active)
                case "done":
                    controller.setGeneratingState(false)
                    NotificationManager.shared.setGenerationActive(false)
                    let character = dict["character"] as? String
                    let body = (dict["body"] as? String) ?? ""
                    NotificationManager.shared.sendGenerationDoneNotification(
                        characterName: character,
                        messageBody: body
                    )
                case "error":
                    controller.setGeneratingState(false)
                    NotificationManager.shared.setGenerationActive(false)
                    let body = (dict["body"] as? String) ?? ""
                    NotificationManager.shared.sendErrorNotification(messageBody: body)
                default:
                    break
                }
                return
            }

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
