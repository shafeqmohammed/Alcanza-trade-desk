import UIKit
import WebKit

final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private var web: WKWebView!
    private let webDir = Bundle.main.url(forResource: "web", withExtension: nil)!

    override func loadView() {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()                     // keeps the sign-in between launches
        cfg.allowsInlineMediaPlayback = true
        cfg.dataDetectorTypes = []
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        cfg.applicationNameForUserAgent = "AlcanzaTradeDeskiOS/\(version)"
        cfg.userContentController.add(WeakHandler(self), name: "alcanza")

        web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.isOpaque = false
        web.backgroundColor = UIColor(named: "LaunchBackground")
        web.scrollView.backgroundColor = UIColor(named: "LaunchBackground")
        web.scrollView.contentInsetAdjustmentBehavior = .never  // the page pads itself with env(safe-area-inset-*)
        web.allowsBackForwardNavigationGestures = true
        if #available(iOS 16.4, *) { web.isInspectable = true }
        view = web
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        open(hash: nil)
    }

    func open(hash: String?) {
        let index = webDir.appendingPathComponent("index.html")
        if let h = hash, !h.isEmpty, web.url != nil {
            web.evaluateJavaScript("location.hash=\(jsString(h))", completionHandler: nil)
            return
        }
        var url = index
        if let h = hash, !h.isEmpty, let u = URL(string: index.absoluteString + "#" + h) { url = u }
        web.loadFileURL(url, allowingReadAccessTo: webDir)
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .default }

    // MARK: Links: app pages stay inside, other websites, WhatsApp, mail and phone open outside
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        if url.isFileURL || url.scheme == "about" || url.scheme == "blob" || url.scheme == "data" { return decisionHandler(.allow) }
        if action.targetFrame?.isMainFrame == false && action.navigationType == .other { return decisionHandler(.allow) }
        UIApplication.shared.open(url)
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { UIApplication.shared.open(url) }   // target=_blank links
        return nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    // MARK: alert / confirm / prompt
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(a, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        present(a, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(a.textFields?.first?.text) })
        present(a, animated: true)
    }

    // MARK: Bridge from the page: save a file, share a quote, print a document
    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "save":
            let raw = (body["name"] as? String) ?? "alcanza.csv"
            let name = raw.replacingOccurrences(of: "[^A-Za-z0-9._ -]", with: "_", options: .regularExpression)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            do {
                try ((body["text"] as? String) ?? "").write(to: url, atomically: true, encoding: .utf8)
                share([url])
            } catch {
                toast("Couldn't save the file")
            }
        case "download":
            // Original from the document vault (admins and managers only). Fetch it, then offer Save to Files / AirDrop / share.
            guard let link = body["url"] as? String, let url = URL(string: link), url.scheme == "https" else { return }
            let raw = (body["name"] as? String) ?? "document"
            let name = raw.replacingOccurrences(of: "[^A-Za-z0-9._ -]", with: "_", options: .regularExpression)
            toast("Downloading…")
            URLSession.shared.downloadTask(with: url) { [weak self] tmp, response, error in
                guard let self = self else { return }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard let tmp = tmp, error == nil, code < 400 else {
                    DispatchQueue.main.async { self.toast("Couldn't download the file") }
                    return
                }
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent(name)
                try? FileManager.default.removeItem(at: dest)
                do {
                    try FileManager.default.moveItem(at: tmp, to: dest)
                    DispatchQueue.main.async { self.share([dest]) }
                } catch {
                    DispatchQueue.main.async { self.toast("Couldn't save the file") }
                }
            }.resume()
        case "share":
            let text = (body["text"] as? String) ?? ""
            share([text], subject: body["title"] as? String)
        case "print":
            let pc = UIPrintInteractionController.shared
            let info = UIPrintInfo(dictionary: nil)
            info.jobName = "Alcanza document"
            info.outputType = .general
            pc.printInfo = info
            pc.printFormatter = web.viewPrintFormatter()
            pc.present(animated: true, completionHandler: nil)
        default:
            break
        }
    }

    private func share(_ items: [Any], subject: String? = nil) {
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let s = subject { vc.setValue(s, forKey: "subject") }
        if let pop = vc.popoverPresentationController {           // iPad
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 80, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        present(vc, animated: true)
    }

    private func toast(_ msg: String) {
        web.evaluateJavaScript("window.toast&&toast(\(jsString(msg)))", completionHandler: nil)
    }

    private func jsString(_ s: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: [s])
        let arr = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        return String(arr.dropFirst().dropLast())
    }
}

/// Avoids a retain cycle between WKUserContentController and the view controller.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(uc, didReceive: message)
    }
}
