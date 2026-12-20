import SwiftUI
import WebKit

enum Web {
    static let ua = "Version/17.0 Mobile/15E148 Safari/604.1"
}

struct WebContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

// MARK: - Vue web visible (connexion + lecteur du match)

enum PlayerState { case idle, loading, ready, noVideo }

final class WebModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    @Published var playerState: PlayerState = .idle
    private var isoTimer: Timer?

    override init() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.allowsPictureInPictureMediaPlayback = true
        cfg.preferences.isElementFullscreenEnabled = true
        cfg.websiteDataStore = WKWebsiteDataStore.default()
        cfg.applicationNameForUserAgent = Web.ua
        webView = WKWebView(frame: .zero, configuration: cfg)
        super.init()
        let bg = UIColor.black
        webView.isOpaque = false
        webView.backgroundColor = bg
        webView.scrollView.backgroundColor = bg
        webView.navigationDelegate = self
        webView.uiDelegate = self
    }

    func load(_ urlString: String) {
        let full = urlString.hasPrefix("http") ? urlString : Channel.base + urlString
        guard let url = URL(string: full) else { return }
        webView.load(URLRequest(url: url))
    }

    func playMatch(_ url: String) {
        playerState = .loading
        load(url)
        isoTimer?.invalidate()
        var tries = 0
        isoTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            tries += 1
            self.webView.evaluateJavaScript(WebModel.isolateJS) { res, _ in
                let r = res as? String
                if r == "ok" || r == "done" {
                    t.invalidate()
                    self.playerState = .ready
                } else if tries >= 25 {
                    t.invalidate()
                    self.playerState = .noVideo
                }
            }
        }
    }

    func stop() {
        isoTimer?.invalidate()
        playerState = .idle
        webView.loadHTMLString("", baseURL: nil)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }

    // Isole le lecteur vidéo : cache tout le reste de la page.
    static let isolateJS = #"""
    (function(){
      if (window.__iso) return 'done';
      var v = document.querySelector('video');
      if (!v) return 'none';
      var r = v.getBoundingClientRect();
      if (r.width < 50) return 'none';
      var c = v;
      while (c.parentElement && c.parentElement !== document.body) {
        var p = c.parentElement, pr = p.getBoundingClientRect();
        if (pr.width <= r.width * 1.08 && pr.height <= r.height * 1.5) { c = p; } else { break; }
      }
      var n = c;
      while (n && n !== document.body && n.parentElement) {
        Array.prototype.slice.call(n.parentElement.children).forEach(function(s){
          if (s !== n && ['SCRIPT','STYLE','LINK'].indexOf(s.tagName) < 0) s.style.setProperty('display','none','important');
        });
        n = n.parentElement;
      }
      document.documentElement.style.setProperty('background','#000','important');
      document.body.style.setProperty('background','#000','important');
      c.style.setProperty('position','fixed','important');
      c.style.setProperty('top','0','important');
      c.style.setProperty('left','0','important');
      c.style.setProperty('width','100vw','important');
      c.style.setProperty('height','100vh','important');
      c.style.setProperty('z-index','2147483647','important');
      c.style.setProperty('background','#000','important');
      v.style.setProperty('width','100%','important');
      v.style.setProperty('height','100%','important');
      v.style.setProperty('object-fit','contain','important');
      window.__iso = true;
      return 'ok';
    })()
    """#
}

// MARK: - Lecture des matchs en arrière-plan (session connectée)

struct Match: Identifiable {
    let id: String
    let home: String
    let away: String
    let time: String
    let comp: String
    let isLive: Bool
    let hasTV: Bool
    let image: URL?
    var title: String { away.isEmpty ? home : "\(home) – \(away)" }
}

struct Rail: Identifiable {
    let channel: Channel
    var matches: [Match]
    var id: String { channel.id }
}

final class Scraper: NSObject, ObservableObject, WKNavigationDelegate {
    let webView: WKWebView
    @Published var rails: [Rail] = []
    @Published var isRefreshing = false
    @Published var report = "Pas encore de rapport."
    private var loadCont: CheckedContinuation<Void, Never>?
    private var loadToken = 0

    override init() {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = WKWebsiteDataStore.default()
        cfg.applicationNameForUserAgent = Web.ua
        let hook = WKUserScript(source: Scraper.hookJS, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        cfg.userContentController.addUserScript(hook)
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: cfg)
        super.init()
        webView.navigationDelegate = self
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finishLoad() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finishLoad() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finishLoad() }

    private func finishLoad() {
        loadCont?.resume()
        loadCont = nil
    }

    private func load(_ path: String) async {
        loadToken += 1
        let token = loadToken
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            loadCont = c
            webView.load(URLRequest(url: URL(string: Channel.base + path)!))
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                if let self = self, self.loadToken == token { self.finishLoad() }
            }
        }
    }

    @MainActor
    func refresh() async {
        if isRefreshing { return }
        isRefreshing = true
        defer { isRefreshing = false }
        var newRails: [Rail] = []
        var rep = "Rapport de lecture\n"

        for ch in Channel.scrapable {
            await load(ch.path)
            var items: [Match] = []
            var last: Parsed?
            for _ in 0..<4 {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                _ = try? await webView.evaluateJavaScript("window.scrollTo(0, document.body.scrollHeight / 2)")
                if let json = (try? await webView.evaluateJavaScript(Scraper.extractJS)) as? String,
                   let p = Scraper.parse(json) {
                    last = p
                    items = p.items
                    if !items.isEmpty { break }
                }
            }
            rep += "\n== \(ch.path) : \(items.count) matchs (page: \(last?.href ?? "?"))\n"
            if items.isEmpty, let l = last {
                rep += "Texte de la page:\n\(l.text)\n"
            }
            if let l = last {
                for raw in l.raw.prefix(3) { rep += "ex: \(raw)\n" }
                if !l.calls.isEmpty { rep += "Appels JSON:\n" + l.calls.joined(separator: "\n") + "\n" }
            }
            newRails.append(Rail(channel: ch, matches: items))
            rails = newRails
            report = rep
        }
        report = rep
    }

    // MARK: JS

    static let hookJS = #"""
    (function(){
      window.__calls = [];
      var of = window.fetch;
      if (of) {
        window.fetch = function(){
          var a = arguments;
          var u = (a[0] && a[0].url) || a[0];
          return of.apply(this, a).then(function(r){
            try { if ((r.headers.get('content-type') || '').indexOf('json') >= 0) window.__calls.push(String(u).slice(0, 220)); } catch(e) {}
            return r;
          });
        };
      }
      var oo = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function(m, u){
        var x = this;
        x.addEventListener('load', function(){
          try { if ((x.getResponseHeader('content-type') || '').indexOf('json') >= 0) window.__calls.push(String(u).slice(0, 220)); } catch(e) {}
        });
        return oo.apply(this, arguments);
      };
    })();
    """#

    static let extractJS = #"""
    (function(){
      var out = [], seen = {};
      document.querySelectorAll('a[href]').forEach(function(a){
        var h = a.getAttribute('href') || '';
        if (!/-m\d+/.test(h)) return;
        var url; try { url = new URL(h, location.origin).href; } catch(e) { return; }
        if (seen[url]) return; seen[url] = 1;
        var lines = (a.innerText || '').split('\n').map(function(s){ return s.trim(); }).filter(Boolean);
        var img = '';
        var im = a.querySelector('img');
        if (im) img = im.currentSrc || im.src || im.getAttribute('data-src') || '';
        if (!img) {
          var els = [a].concat(Array.prototype.slice.call(a.querySelectorAll('*')));
          for (var i = 0; i < els.length; i++) {
            var b = getComputedStyle(els[i]).backgroundImage;
            if (b && b.indexOf('url(') === 0) { img = b.slice(4, -1).replace(/["']/g, ''); break; }
          }
        }
        if (img) { try { img = new URL(img, location.href).href; } catch(e) {} }
        if (img.indexOf('data:') === 0) img = '';
        out.push({url: url, lines: lines.slice(0, 14), img: img, tv: !!a.querySelector('svg')});
      });
      return JSON.stringify({
        items: out.slice(0, 60),
        calls: (window.__calls || []).slice(-15),
        text: (document.body.innerText || '').replace(/\s+/g, ' ').slice(0, 700),
        href: location.href
      });
    })()
    """#

    // MARK: Parsing

    struct Parsed {
        var items: [Match]
        var calls: [String]
        var text: String
        var href: String
        var raw: [String]
    }

    static func parse(_ json: String) -> Parsed? {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let arr = obj["items"] as? [[String: Any]] ?? []
        var items: [Match] = []
        var raws: [String] = []
        for d in arr {
            if let m = makeMatch(d) { items.append(m) }
            if let l = d["lines"] as? [String] { raws.append(l.joined(separator: " | ")) }
        }
        return Parsed(items: items,
                      calls: obj["calls"] as? [String] ?? [],
                      text: obj["text"] as? String ?? "",
                      href: obj["href"] as? String ?? "",
                      raw: raws)
    }

    static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: .regularExpression) != nil
    }

    static func pretty(_ slug: String) -> String {
        var s = slug
        s = s.replacingOccurrences(of: #"-[a-z]\d+$"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "-", with: " ")
        return s.capitalized
    }

    static func makeMatch(_ d: [String: Any]) -> Match? {
        guard let url = d["url"] as? String, let lines = d["lines"] as? [String] else { return nil }
        let time = lines.first { matches($0, #"^\d{1,2}[:h]\d{2}$"#) } ?? ""
        let live = lines.contains { $0.lowercased() == "live" || $0.lowercased().contains("en direct") }
            || lines.contains { matches($0, #"^\d+\s*[-–:]\s*\d+$"#) }

        var names: [String] = []
        for l in lines {
            let low = l.lowercased()
            if l.count < 2 || low == "nul" || low == "live" || low.contains("en direct") || l.contains("•") { continue }
            if matches(l, #"^[\d\s,.:+\-–h%]+$"#) { continue }
            if !names.contains(l) { names.append(l) }
        }

        let comps = URL(string: url)?.pathComponents ?? []
        var comp = lines.first { $0.contains("•") } ?? ""
        if comp.isEmpty, comps.count >= 3 { comp = pretty(comps[comps.count - 2]) }

        var home = names.count > 0 ? names[0] : ""
        var away = names.count > 1 ? names[1] : ""
        if home.isEmpty, let last = comps.last {
            home = pretty(last.replacingOccurrences(of: #"-m\d+$"#, with: "", options: .regularExpression))
            away = ""
        }
        if home.isEmpty { return nil }

        let img = (d["img"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        return Match(id: url, home: home, away: away, time: time, comp: comp,
                     isLive: live, hasTV: d["tv"] as? Bool ?? false, image: img)
    }
}
