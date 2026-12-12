import SwiftUI
import WebKit

/// The web Studio (tools/timing_editor/index.html, copied into the app at build time) running
/// in a WKWebView. Its three endpoints are served from the draft, so no Mac server is needed:
/// GET /data, GET /audio/<stem>.wav, POST /save.
@Observable
final class StudioWebModel: NSObject, WKURLSchemeHandler, WKScriptMessageHandler {
    let draft: SnippetDraft
    let artist: String
    var lastSave: Date?
    @ObservationIgnored private(set) var webView: WKWebView?

    static let scheme = "btstudio"

    init(draft: SnippetDraft, artist: String) {
        self.draft = draft
        self.artist = artist
    }

    func makeWebView() -> WKWebView {
        if let webView { return webView }
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(self, forURLScheme: Self.scheme)
        config.mediaTypesRequiringUserActionForPlayback = []
        let ucc = config.userContentController
        ucc.add(WeakHandler(self), name: "studioSave")
        ucc.addUserScript(WKUserScript(source: "document.documentElement.classList.add('app');",
                                       injectionTime: .atDocumentStart, forMainFrameOnly: true))
        ucc.addUserScript(WKUserScript(source: Self.saveBridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        ucc.addUserScript(WKUserScript(source: Self.touchShim, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.isOpaque = false
        wv.backgroundColor = .black
        wv.scrollView.backgroundColor = .black
        #if DEBUG
        wv.isInspectable = true
        #endif
        wv.load(URLRequest(url: URL(string: "\(Self.scheme)://studio/index.html")!))
        webView = wv
        return wv
    }

    /// Clicks the page's own "Salvează" so the latest edits come back before publishing.
    func save() async {
        _ = try? await webView?.evaluateJavaScript("document.getElementById('save')?.click(); true")
        try? await Task.sleep(for: .milliseconds(350))
    }

    // MARK: WKURLSchemeHandler

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        let path = task.request.url?.path ?? "/"
        switch path {
        case "/", "/index.html":
            let url = Bundle.main.url(forResource: "studio-editor", withExtension: "html")
            respond(task, url.flatMap { try? Data(contentsOf: $0) }, "text/html; charset=utf-8")
        case "/data":
            respond(task, draft.editorData(artist: artist), "application/json")
        case "/audio/mix.wav":
            respond(task, draft.mixWAV.flatMap { try? Data(contentsOf: $0) }, "audio/wav")
        case "/audio/vocals.wav":
            respond(task, draft.vocalsWAV.flatMap { try? Data(contentsOf: $0) }, "audio/wav")
        default:
            respond(task, nil, "text/plain")
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}

    private func respond(_ task: any WKURLSchemeTask, _ data: Data?, _ type: String) {
        let body = data ?? Data("not found".utf8)
        let resp = HTTPURLResponse(url: task.request.url!, statusCode: data == nil ? 404 : 200, httpVersion: "HTTP/1.1",
                                   headerFields: ["Content-Type": type, "Content-Length": "\(body.count)",
                                                  "Cache-Control": "no-store"])!
        task.didReceive(resp)
        task.didReceive(body)
        task.didFinish()
    }

    // MARK: Save bridge

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let json = message.body as? String,
              let doc = try? JSONDecoder().decode(SaveDoc.self, from: Data(json.utf8)) else { return }
        draft.words = doc.words.sorted { $0.start < $1.start }
        draft.savedInStudio = true
        lastSave = .now
    }

    private struct SaveDoc: Decodable { let words: [EditorWord] }

    /// POST bodies to custom schemes are unreliable in WebKit, so "/save" goes through a message.
    private static let saveBridge = """
    (() => {
      const real = window.fetch.bind(window);
      window.fetch = (url, opts) => {
        if (url === "/save") {
          window.webkit.messageHandlers.studioSave.postMessage(opts.body);
          return Promise.resolve(new Response('{"ok":true}', { status: 200, headers: { "Content-Type": "application/json" } }));
        }
        return real(url, opts);
      };
    })();
    """

    /// The editor listens for mouse events; turn one-finger touches on its canvases into them.
    private static let touchShim = """
    (() => {
      const kinds = { touchstart: "mousedown", touchmove: "mousemove", touchend: "mouseup", touchcancel: "mouseup" };
      let target = null;
      for (const [t, m] of Object.entries(kinds)) {
        document.addEventListener(t, e => {
          if (t === "touchstart") target = e.target instanceof HTMLCanvasElement ? e.target : null;
          if (!target || e.touches.length > 1) return;
          const p = e.changedTouches[0];
          target.dispatchEvent(new MouseEvent(m, { bubbles: true, cancelable: true, view: window,
            clientX: p.clientX, clientY: p.clientY, screenX: p.screenX, screenY: p.screenY,
            button: 0, buttons: m === "mouseup" ? 0 : 1 }));
          e.preventDefault();
          if (m === "mouseup") target = null;
        }, { passive: false, capture: true });
      }
    })();
    """
}

/// WKUserContentController retains its handlers; keep the model out of that cycle.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(_ t: any WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        target?.userContentController(c, didReceive: m)
    }
}

struct StudioWebView: UIViewRepresentable {
    let model: StudioWebModel
    func makeUIView(context: Context) -> WKWebView { model.makeWebView() }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
