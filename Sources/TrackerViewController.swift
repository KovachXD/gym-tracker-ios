import UIKit
import WebKit

/// Shows the tracker page and keeps the workouts in a file on the phone.
final class TrackerViewController: UIViewController {
    private var webView: WKWebView!
    private let scheme = "gymtracker"

    private var dataFile: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("gym-tracker.json")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(named: "Background")

        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(self, forURLScheme: scheme)
        config.userContentController.add(self, name: "save")
        config.userContentController.add(self, name: "backup")

        webView = WKWebView(frame: .zero, configuration: config)
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.keyboardDismissMode = .interactive
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        loadPage()
    }

    private func loadPage() {
        // The page saves to localStorage. This copies the saved file in before the
        // page starts, and sends every later save back to be written to the file.
        var saved = "null"
        if let text = try? String(contentsOf: dataFile, encoding: .utf8),
           let quoted = try? JSONEncoder().encode(text),
           let literal = String(data: quoted, encoding: .utf8) {
            saved = literal
        }
        let script = """
        (() => {
          const KEY = "gym-tracker", saved = \(saved), setItem = Storage.prototype.setItem;
          if (saved !== null) { try { setItem.call(localStorage, KEY, saved); } catch {} }
          Storage.prototype.setItem = function (key, value) {
            if (key === KEY) window.webkit.messageHandlers.save.postMessage(String(value));
            try { setItem.call(this, key, value); } catch (error) { if (key !== KEY) throw error; }
          };
        })();
        """
        let content = webView.configuration.userContentController
        content.removeAllUserScripts()
        content.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        webView.load(URLRequest(url: URL(string: "\(scheme)://app/index.html")!))
    }

    private func showMessage(_ title: String, _ text: String) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: title, message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    private func shareBackup(name: String, text: String) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent((name as NSString).lastPathComponent)
        do {
            try Data(text.utf8).write(to: file, options: .atomic)
        } catch {
            showMessage("Backup failed", error.localizedDescription)
            return
        }
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view // needed on iPad
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: 80, width: 1, height: 1)
        present(sheet, animated: true)
    }
}

// MARK: - Serving the page that ships inside the app

extension TrackerViewController: WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, url.lastPathComponent == "index.html",
              let file = Bundle.main.url(forResource: "index", withExtension: "html"),
              let page = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        task.didReceive(URLResponse(url: url, mimeType: "text/html", expectedContentLength: page.count, textEncodingName: "utf-8"))
        task.didReceive(page)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

// MARK: - Messages from the page

extension TrackerViewController: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "save", let text = message.body as? String {
            do {
                try Data(text.utf8).write(to: dataFile, options: .atomic)
            } catch {
                showMessage("Couldn't save", "Your last change wasn't saved. \(error.localizedDescription)")
            }
        } else if message.name == "backup", let body = message.body as? [String: String],
                  let name = body["name"], let text = body["text"] {
            shareBackup(name: name, text: text)
        }
    }
}

// MARK: - Pop-ups and recovery

extension TrackerViewController: WKUIDelegate, WKNavigationDelegate {
    /// The "Delete?" and "Replace?" questions the page asks.
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        guard presentedViewController == nil else { return false }
        return await withCheckedContinuation { answer in
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in answer.resume(returning: false) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in answer.resume(returning: true) })
            present(alert, animated: true)
        }
    }

    /// iOS can shut the page down to free memory. Load it again from the saved file.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loadPage()
    }
}
