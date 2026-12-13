import SwiftUI
import UIKit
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
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true

        // Weak bridge avoids WKUserContentController retain cycle.
        let userContentController = WKUserContentController()
        userContentController.add(
            WeakScriptMessageHandler(delegate: context.coordinator),
            name: ClickerEngine.statsHandlerName
        )
        // Only hide the "Open in App" nag bar; never touch login modals.
        let dismissBannerJS = """
        (function() {
          var css = document.createElement('style');
          css.textContent = '[data-e2e="launch-app-banner"] { display: none !important; }';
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
        private var popupWebViews: [WKWebView] = []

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

        // Block TikTok native app deep-link / App Store redirects that cause blank screens.
        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else {
                decisionHandler(.allow)
                return
            }

            let allowedSchemes: Set<String> = ["http", "https", "about", "blob", "data"]
            if allowedSchemes.contains(scheme) {
                decisionHandler(.allow)
            } else {
                // Cancel tiktok://, snssdk1233://, itms-apps://, etc.
                decisionHandler(.cancel)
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

        // Proper child WKWebView for OAuth / TikTok login popups (preserves window.opener & postMessage).
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            let popup = WKWebView(frame: webView.bounds, configuration: configuration)
            popup.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            popup.customUserAgent = webView.customUserAgent
            popup.navigationDelegate = self
            popup.uiDelegate = self
            popup.backgroundColor = .black
            popup.scrollView.backgroundColor = .black

            // Close button overlay so user can dismiss stuck login popups anytime.
            let closeBtn = UIButton(type: .system)
            closeBtn.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
            closeBtn.tintColor = .white
            closeBtn.backgroundColor = UIColor.black.withAlphaComponent(0.65)
            closeBtn.layer.cornerRadius = 18
            closeBtn.translatesAutoresizingMaskIntoConstraints = false
            closeBtn.addTarget(self, action: #selector(closeTopPopup), for: .touchUpInside)
            popup.addSubview(closeBtn)

            NSLayoutConstraint.activate([
                closeBtn.topAnchor.constraint(equalTo: popup.safeAreaLayoutGuide.topAnchor, constant: 12),
                closeBtn.trailingAnchor.constraint(equalTo: popup.safeAreaLayoutGuide.trailingAnchor, constant: -14),
                closeBtn.widthAnchor.constraint(equalToConstant: 36),
                closeBtn.heightAnchor.constraint(equalToConstant: 36),
            ])

            webView.addSubview(popup)
            popupWebViews.append(popup)
            return popup
        }

        func webViewDidClose(_ webView: WKWebView) {
            if let index = popupWebViews.firstIndex(of: webView) {
                popupWebViews.remove(at: index)
                webView.removeFromSuperview()
            }
        }

        @objc private func closeTopPopup() {
            if let popup = popupWebViews.popLast() {
                popup.removeFromSuperview()
            }
        }
    }
}
