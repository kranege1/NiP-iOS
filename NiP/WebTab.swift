//
//  WebTab.swift
//  NiP
//
//  Eine WKWebView für die Rolle dieses Geräts. Die Instanz bleibt bestehen,
//  damit Socket-Verbindung und Spielzustand nicht verloren gehen.
//

import Foundation
import WebKit
import AVFAudio
import Combine
import UIKit

final class WebTab: NSObject, ObservableObject, Identifiable, WKNavigationDelegate, WKUIDelegate {
    let role: AppRole
    let webView: WKWebView

    @Published var progress: Double = 0
    @Published var isLoading = false
    @Published var errorText: String?
    @Published var title: String?
    /// Meldet den Namen, mit dem der Spieler beigetreten ist.
    var onPlayerName: ((String) -> Void)?
    /// Screen: Vorlese-Befehl vom Host.
    var onSpeak: ((String, String, Bool) -> Void)?
    var onStopSpeaking: (() -> Void)?

    private var baseURL: URL
    private var progressObservation: NSKeyValueObservation?
    private var titleObservation: NSKeyValueObservation?

    var id: String { role.id }

    init(role: AppRole, baseURL: URL, dataStore: WKWebsiteDataStore = .default(),
         playerName: String? = nil,
         prefillName: String? = nil,
         forceNameEntry: Bool = false) {
        self.role = role
        self.baseURL = baseURL

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.isElementFullscreenEnabled = true

        // Spieler- und Admin-Ansicht bekommen das iOS-Theme; die Screen-Seite
        // hat ein eigenes Layout und bleibt unangetastet.
        if role != .screen {
            configuration.userContentController.addUserScript(MobileTheme.userScript)
        }

        // Name vor dem Laden setzen, damit die Seite automatisch beitritt
        // (Host, der mitspielt, und Debug-Tests).
        // Spielleitung beim Mitspielen: Namen immer selbst bestätigen.
        if forceNameEntry {
            let source = """
            try {
                localStorage.removeItem('np_playerName');
                localStorage.removeItem('np_lastAnswer');
                localStorage.removeItem('np_last_seq');
                localStorage.removeItem('np_outbox_v1');
            } catch (e) {}
            """
            configuration.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
            )
        }

        if let prefillName, !prefillName.isEmpty {
            let encoded = (try? JSONEncoder().encode(prefillName)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
            let source = """
            (function () {
                function fill() {
                    try {
                        var field = document.getElementById('playerName');
                        // Nur als Vorschlag im Platzhalter – ein Wert würde
                        // automatisch beitreten.
                        if (field && !field.value) {
                            field.placeholder = \(encoded);
                        }
                    } catch (error) { }
                }
                if (document.readyState === 'loading') {
                    document.addEventListener('DOMContentLoaded', fill);
                } else {
                    fill();
                }
                window.setTimeout(fill, 400);
                window.setTimeout(fill, 1200);
            })();
            """
            configuration.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
            )
        }

        if let playerName, !playerName.isEmpty {
            let encoded = (try? JSONEncoder().encode(playerName)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
            let source = "try{localStorage.setItem('np_playerName', \(encoded));}catch(e){}"
            configuration.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
            )
        }

        #if DEBUG
        // UI-Test: -autoAnswer "Text" beantwortet die nächste Frage automatisch.
        if let answer = UserDefaults.standard.string(forKey: "autoAnswer"), !answer.isEmpty {
            let encoded = (try? JSONEncoder().encode(answer)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
            let source = """
            (function () {
                var answeredFor = null;
                window.setInterval(function () {
                    var q = document.getElementById('currentQuestion');
                    var input = document.getElementById('answerInput');
                    var button = document.getElementById('submitAnswerBtn');
                    if (!q || !input || !button || q.offsetParent === null) { return; }
                    var text = q.textContent || '';
                    if (!text || text === answeredFor) { return; }
                    answeredFor = text;
                    input.value = \(encoded);
                    button.click();
                }, 1500);
            })();
            """
            configuration.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
            )
        }

        // UI-Test: -playerName Anna setzt den Namen vor dem Laden und tritt automatisch bei.
        if role == .player, let name = UserDefaults.standard.string(forKey: "playerName") {
            let encoded = (try? JSONEncoder().encode(name)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
            let source = """
            try { localStorage.setItem('np_playerName', \(encoded)); } catch (e) {}
            (function () {
                function fill() {
                    try {
                        var field = document.getElementById('playerName');
                        if (field && !field.value) {
                            field.value = \(encoded);
                            field.dispatchEvent(new Event('input', { bubbles: true }));
                        }
                    } catch (error) {}
                }
                if (document.readyState === 'loading') {
                    document.addEventListener('DOMContentLoaded', fill);
                } else {
                    fill();
                }
                window.setTimeout(fill, 500);
                window.setTimeout(fill, 1500);
            })();
            """
            configuration.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
            )
        }
        #endif

        webView = WKWebView(frame: .zero, configuration: configuration)

        super.init()

        webView.configuration.userContentController.add(self, name: "nip")
        webView.navigationDelegate = self
        webView.tintColor = .systemOrange
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        // Platz für den Home-Indikator, damit der letzte Button erreichbar bleibt.
        let bottomInset: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 20 : 34
        webView.scrollView.contentInset.bottom = bottomInset
        webView.scrollView.verticalScrollIndicatorInsets.bottom = bottomInset
        webView.allowsLinkPreview = false

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
            DispatchQueue.main.async { self?.progress = webView.estimatedProgress }
        }
        titleObservation = webView.observe(\.title, options: [.new]) { [weak self] webView, _ in
            DispatchQueue.main.async { self?.title = webView.title }
        }

        load(baseURL: baseURL)
    }

    deinit {
        progressObservation?.invalidate()
        titleObservation?.invalidate()
    }

    func load(baseURL: URL) {
        self.baseURL = baseURL
        errorText = nil
        progress = 0
        isLoading = true
        webView.load(URLRequest(url: role.url(base: baseURL), cachePolicy: .reloadRevalidatingCacheData))
    }

    func reload() {
        errorText = nil
        isLoading = true
        webView.reload()
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
        errorText = nil
    }

    /// Meldet dem Host, welche Stimmenqualität auf diesem Gerät installiert ist.
    private func reportVoices() {
        var parts: [String] = []
        for language in SpeechService.languages {
            let quality = SpeechService.shared.bestQuality(for: language)?.rawValue ?? -1
            parts.append("\(language.code):\(quality)")
        }
        let map = parts.joined(separator: ",")
        guard let encoded = map.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: baseURL.absoluteString + "/api/screenvoices?map=" + encoded) else { return }
        URLSession.shared.dataTask(with: url).resume()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        progress = 1
        if role == .screen { reportVoices() }
        #if DEBUG
        // UI-Test: -scroll bottom scrollt ans Seitenende.
        if UserDefaults.standard.string(forKey: "scroll") == "bottom" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                webView.evaluateJavaScript("window.scrollTo(0, document.body.scrollHeight);")
            }
        }
        #endif
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    /// Externe Ziele an das System übergeben, statt sie in der App zu laden.
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let isWeb = url.scheme == "http" || url.scheme == "https"
        if isWeb, let host = url.host, host == baseURL.host {
            decisionHandler(.allow)
            return
        }
        if isWeb || url.scheme == "mailto" || url.scheme == "tel" {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    private func handle(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return }
        isLoading = false
        errorText = nsError.localizedDescription
    }

    // MARK: - WKUIDelegate

    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        presentAlert(message: message, actions: [("OK", { completionHandler() })])
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        presentAlert(message: message,
                     actions: [("Abbrechen", { completionHandler(false) }),
                               ("OK", { completionHandler(true) })])
    }

    private func presentAlert(message: String, actions: [(String, () -> Void)]) {
        DispatchQueue.main.async {
            guard let controller = Self.topViewController() else { return }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            for action in actions {
                alert.addAction(UIAlertAction(title: action.0, style: .default) { _ in action.1() })
            }
            if alert.actions.isEmpty {
                alert.addAction(UIAlertAction(title: "OK", style: .default))
            }
            controller.present(alert, animated: true)
        }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow }
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

// MARK: - WKScriptMessageHandler

extension WebTab: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "nip",
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        if type == "playerName", let name = body["name"] as? String {
            onPlayerName?(name)
        } else if type == "speakStop" {
            onStopSpeaking?()
        } else if type == "speak",
                  let text = body["text"] as? String,
                  let language = body["language"] as? String {
            let local = body["local"] as? Bool ?? false
            onSpeak?(text, language, local)
        } else if type == "haptic", let kind = body["kind"] as? String {
            switch kind {
            case "light":
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            case "medium":
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            case "success":
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            case "warning":
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            case "error":
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            default:
                break
            }
        }
    }
}
