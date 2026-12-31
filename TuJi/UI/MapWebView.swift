import SwiftUI
import WebKit

/// WKWebView host for the bundled `map.html` (AMap JS API v1.4.15, no personal key required).
/// The page's own touch handlers drive pan/pinch; the WebView's internal scroll and page-zoom
/// recognizers are disabled so the map never scrolls a surrounding page.
struct MapWebView: UIViewRepresentable {
    let bridge: MapBridge

    func makeCoordinator() -> Coordinator {
        Coordinator(bridge: bridge)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false

        let script = WKUserScript(
            source: Self.nativeBridgeScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        configuration.userContentController.addUserScript(script)

        let messageHandler = WeakScriptMessageHandler(bridge)
        context.coordinator.messageHandler = messageHandler
        configuration.userContentController.add(messageHandler, name: "tuji")

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.91, green: 0.94, blue: 0.92, alpha: 1.0)
        webView.scrollView.backgroundColor = webView.backgroundColor
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.panGestureRecognizer.isEnabled = false
        webView.scrollView.pinchGestureRecognizer?.isEnabled = false
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsLinkPreview = false
        webView.isMultipleTouchEnabled = true

        bridge.attach(webView)

        if let mapURL = Bundle.main.url(forResource: "map", withExtension: "html") {
            webView.loadFileURL(mapURL, allowingReadAccessTo: mapURL.deletingLastPathComponent())
        } else {
            DispatchQueue.main.async {
                bridge.reportMapError("未找到内置地图页面 map.html")
            }
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.navigationDelegate = nil
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "tuji")
        coordinator.bridge.detach(uiView)
    }

    private static let nativeBridgeScript = """
    (function () {
        if (window.TujiNative) { return; }
        function post(type, payload) {
            window.webkit.messageHandlers.tuji.postMessage({
                type: type,
                payload: typeof payload === 'undefined' ? null : payload
            });
        }
        window.TujiNative = {
            onMapReady: function () { post('ready'); },
            onMapError: function (message) { post('error', String(message)); },
            onFollowChanged: function (following) { post('follow', !!following); },
            onMapTypeChanged: function (satellite) { post('mapType', !!satellite); },
            onLoadedTrackChanged: function (active) { post('loadedTrack', !!active); }
        };
    })();
    """

    final class Coordinator: NSObject, WKNavigationDelegate {
        let bridge: MapBridge
        fileprivate var messageHandler: WeakScriptMessageHandler?

        init(bridge: MapBridge) {
            self.bridge = bridge
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            // Only the bundled map page may load in this WebView. External links (for example the
            // map provider's logo) are blocked rather than replacing the live map.
            if navigationAction.targetFrame?.isMainFrame == true,
               let scheme = navigationAction.request.url?.scheme?.lowercased(),
               scheme != "file" {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let code = (error as NSError).code
            if code == NSURLErrorCancelled { return }
            bridge.reportMapError("地图页面加载失败：\(error.localizedDescription)")
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            let code = (error as NSError).code
            if code == NSURLErrorCancelled { return }
            bridge.reportMapError("地图页面加载失败：\(error.localizedDescription)")
        }

        /// iOS can reclaim the WebContent process under memory pressure. Without handling this
        /// callback the native side would keep "ready" and every later JS update would be lost,
        /// leaving the map visibly frozen. Reload the local page and let the bridge resync.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            bridge.prepareForReload()
            webView.reload()
        }
    }

}

/// Kept at file scope so the access level of Coordinator's stored property can match its type.
fileprivate final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var delegate: WKScriptMessageHandler?

    init(_ delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}
