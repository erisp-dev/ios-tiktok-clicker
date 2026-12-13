import SwiftUI
import WebKit

struct WebViewContainer: UIViewRepresentable {
    @ObservedObject var engine: ClickerEngine

    func makeCoordinator() -> Coordinator {
        Coordinator(engine: engine)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // Persistent default data store preserves login cookies and localStorage across launches.
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.allowsAirPlayForMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true

        // Weak bridge avoids WKUserContentController retain cycle.
        let userContentController = WKUserContentController()
        userContentController.add(
            WeakScriptMessageHandler(delegate: context.coordinator),
            name: ClickerEngine.statsHandlerName
        )
        // Suppress TikTok's "Open in TikTok App" blocking popups so web Live works cleanly.
        let dismissBannerJS = """
        (function() {
          var css = document.createElement('style');
          css.textContent = '[data-e2e="launch-app-banner"], [class*="DivBottomBanner"], [class*="OpenAppBanner"] { display: none !important; }';
          (document.head || document.documentElement).appendChild(css);
        })();
        """
        userContentController.addUserScript(
            WKUserScript(source: dismissBannerJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        )
        configuration.userContentController = userContentController

        let preferences = WKWebpagePreferences()
        preferences.allowsContentJavaScript = true
        configuration.defaultWebpagePreferences = preferences

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = ClickerDefaults.mobileSafariUserAgent
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = true
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never

        engine.webView = webView
        webView.load(URLRequest(url: ClickerDefaults.tiktokURL))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if engine.webView !== uiView {
            engine.webView = uiView
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(
            forName: ClickerEngine.statsHandlerName
        )
    }

    final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
        private weak var delegate: WKScriptMessageHandler?

        init(delegate: WKScriptMessageHandler) {
            self.delegate = delegate
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            delegate?.userContentController(userContentController, didReceive: message)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        private let engine: ClickerEngine

        init(engine: ClickerEngine) {
            self.engine = engine
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == ClickerEngine.statsHandlerName else { return }
            if let delta = message.body as? Int {
                Task { @MainActor in
                    engine.recordTapBatch(delta)
                }
            } else if let deltaNum = message.body as? NSNumber {
                let delta = deltaNum.intValue
                Task { @MainActor in
                    engine.recordTapBatch(delta)
                }
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            Task { @MainActor in
                engine.isLoadingPage = true
                engine.canGoBack = webView.canGoBack
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in
                engine.isLoadingPage = false
                engine.canGoBack = webView.canGoBack
                engine.handleWebViewDidFinishNavigation()
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            Task { @MainActor in
                engine.isLoadingPage = false
                engine.canGoBack = webView.canGoBack
            }
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            Task { @MainActor in
                engine.isLoadingPage = false
                engine.canGoBack = webView.canGoBack
            }
        }

        // Keep target="_blank" popups (e.g., OAuth/login links) inside the same WebView.
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }
    }
}
