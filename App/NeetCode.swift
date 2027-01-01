import AppKit
import SwiftUI
import WebKit

/// Reads the list of solved problems from neetcode.io, in a web view where the person has signed in.
/// The sign-in stays in this web view's own storage. NeetCode has no official API, so this can break
/// when the site changes.
@MainActor
final class NeetCodeReader: NSObject, WKNavigationDelegate, WKUIDelegate {
    let web: WKWebView
    private var popup: NSWindow?
    private var loading: CheckedContinuation<Void, Error>?
    private let page = URL(string: "https://neetcode.io/practice")!

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        // Some sign-in pages turn away web views that do not say they are Safari-compatible.
        config.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700), configuration: config)
        super.init()
        web.navigationDelegate = self
        web.uiDelegate = self
    }

    func showSite() { web.load(URLRequest(url: page)) }

    func solved() async throws -> [String] {
        // A page left open for hours can hold an old sign-in. Loading it again renews it.
        do { return try await read(reload: false) } catch { return try await read(reload: true) }
    }

    private func read(reload: Bool) async throws -> [String] {
        if reload || web.url?.host?.hasSuffix("neetcode.io") != true || web.isLoading {
            guard loading == nil else { throw SyncError(message: "still loading") }
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                loading = c
                showSite()
                DispatchQueue.main.asyncAfter(deadline: .now() + 40) { [weak self] in
                    self?.finish(SyncError(message: "the site took too long to load"))
                }
            }
        }
        let result = try await web.callAsyncJavaScript(Self.script, arguments: [:], in: nil, contentWorld: .page)
        guard let text = result as? String,
              let object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else {
            throw SyncError(message: "the answer could not be read")
        }
        if let error = object["error"] as? String { throw SyncError(message: error) }
        guard let payload = object["payload"] else { throw SyncError(message: "the answer was empty") }
        return NeetCodeList.refs(payload)
    }

    private func finish(_ error: Error?) {
        guard let c = loading else { return }
        loading = nil
        if let error { c.resume(throwing: error) } else { c.resume() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === web { finish(nil) }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if webView === web { finish(error) }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if webView === web { finish(error) }
    }

    // "Sign in with Google" and "with GitHub" open a second window.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let child = WKWebView(frame: NSRect(x: 0, y: 0, width: 520, height: 660), configuration: configuration)
        child.uiDelegate = self
        let window = NSWindow(contentRect: child.frame, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Sign in to NeetCode"
        window.isReleasedWhenClosed = false
        window.contentView = child
        window.center()
        window.makeKeyAndOrderFront(nil)
        popup = window
        return child
    }
    func webViewDidClose(_ webView: WKWebView) {
        popup?.close()
        popup = nil
    }

    /// Takes the signed-in token from the site's own storage, waits while the site renews an old one,
    /// and asks for the solved list the way the site does.
    private static let script = """
    const fromDB = () => new Promise((resolve) => {
      const open = indexedDB.open("firebaseLocalStorageDb");
      open.onupgradeneeded = () => open.transaction.abort();
      open.onerror = () => resolve([]);
      open.onsuccess = () => {
        const db = open.result;
        if (!db.objectStoreNames.contains("firebaseLocalStorage")) { db.close(); return resolve([]); }
        const all = db.transaction("firebaseLocalStorage", "readonly").objectStore("firebaseLocalStorage").getAll();
        all.onerror = () => { db.close(); resolve([]); };
        all.onsuccess = () => { db.close(); resolve(all.result.map((r) => r && r.value)); };
      };
    });
    const users = async () => {
      const out = await fromDB();
      for (const key of Object.keys(localStorage)) {
        if (key.startsWith("firebase:authUser:")) { try { out.push(JSON.parse(localStorage.getItem(key))); } catch (e) {} }
      }
      return out.filter((u) => u && u.stsTokenManager && u.stsTokenManager.accessToken && !u.isAnonymous);
    };
    let token = null, seen = false;
    for (let i = 0; i < 15 && !token; i++) {
      const found = await users();
      seen = seen || found.length > 0;
      const fresh = found.find((u) => Number(u.stsTokenManager.expirationTime) > Date.now() + 30000);
      if (fresh) { token = fresh.stsTokenManager.accessToken; break; }
      await new Promise((r) => setTimeout(r, 1000));
    }
    if (!token) return JSON.stringify({ error: seen ? "the sign-in has expired. Open it in Settings." : "not signed in. Open it in Settings." });
    try {
      const r = await fetch("https://neetcode.io/api/callableFunctionHttp", {
        method: "POST", credentials: "include",
        headers: { "Content-Type": "application/json", Authorization: "Bearer " + token },
        body: JSON.stringify({ data: { functionId: "getCompletedProblems" } })
      });
      if (!r.ok) return JSON.stringify({ error: "the site answered " + r.status });
      const json = await r.json();
      if (json.error || json.data == null || json.data.error) return JSON.stringify({ error: "the site did not return the solved list" });
      return JSON.stringify({ payload: json.data });
    } catch (e) { return JSON.stringify({ error: String(e) }); }
    """
}

struct NeetCodeSite: NSViewRepresentable {
    var reader: NeetCodeReader
    func makeNSView(context: Context) -> WKWebView {
        reader.showSite()
        return reader.web
    }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
