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

// MARK: - Vue web visible (connexion + page du match)

final class WebModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    @Published var isolated = false
    @Published var searching = false
    @Published var log = ""
    private var isoTimer: Timer?
    private var currentURL = ""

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
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = self
        webView.uiDelegate = self
    }

    func load(_ urlString: String) {
        let full = urlString.hasPrefix("http") ? urlString : Channel.base + urlString
        guard let url = URL(string: full) else { return }
        webView.load(URLRequest(url: url))
    }

    // Ouvre la page du match, puis cherche le lecteur en arrière-plan.
    func playMatch(_ url: String) {
        currentURL = url
        isolated = false
        log = ""
        load(url)
        startIsolation()
    }

    func toggleIsolation() {
        if isolated {
            isolated = false
            searching = false
            isoTimer?.invalidate()
            load(currentURL)
        } else {
            startIsolation()
        }
    }

    func retry() {
        playMatch(currentURL)
    }

    private func startIsolation() {
        isoTimer?.invalidate()
        searching = true
        var tries = 0
        isoTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            tries += 1
            self.webView.evaluateJavaScript(WebModel.isolateJS) { res, _ in
                let r = (res as? String) ?? "erreur js"
                if self.log.count < 1500 { self.log += "t=\(tries) \(r)\n" }
                if r == "ok" || r == "done" {
                    t.invalidate()
                    self.searching = false
                    self.isolated = true
                } else if tries >= 30 {
                    t.invalidate()
                    self.searching = false
                }
            }
        }
    }

    func stop() {
        isoTimer?.invalidate()
        searching = false
        isolated = false
        webView.loadHTMLString("", baseURL: nil)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }

    // Isole le lecteur vidéo (y compris dans les shadow DOM) : cache tout le reste.
    static let isolateJS = #"""
    (function(){
      if (window.__iso) return 'done';
      function deepFind(root, sel, out) {
        try { root.querySelectorAll(sel).forEach(function(e){ out.push(e); }); } catch(e) {}
        var all = root.querySelectorAll('*');
        for (var i = 0; i < all.length; i++) { if (all[i].shadowRoot) deepFind(all[i].shadowRoot, sel, out); }
        return out;
      }
      function up(n) {
        return (n.parentNode instanceof ShadowRoot) ? n.parentNode.host : n.parentElement;
      }
      var vids = deepFind(document, 'video', []);
      var v = null;
      for (var i = 0; i < vids.length; i++) {
        var rr = vids[i].getBoundingClientRect();
        if (rr.width > 100 && rr.height > 60) { v = vids[i]; break; }
      }
      if (!v) {
        return 'none: videos=' + vids.length + ' iframes=' + document.querySelectorAll('iframe').length + ' path=' + location.pathname;
      }
      var r = v.getBoundingClientRect();
      var c = v;
      for (var k = 0; k < 8; k++) {
        var p = up(c);
        if (!p || p === document.body) break;
        var pr = p.getBoundingClientRect();
        if (pr.width <= r.width * 1.08 && pr.height <= r.height * 1.5) { c = p; } else { break; }
      }
      var n = c;
      while (n && n !== document.body) {
        var par = n.parentNode;
        if (par && par.children) {
          Array.prototype.slice.call(par.children).forEach(function(s){
            if (s !== n && ['SCRIPT','STYLE','LINK'].indexOf(s.tagName) < 0) s.style.setProperty('display','none','important');
          });
        }
        n = up(n);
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
      try { window.scrollTo(0, 0); var pr = v.play(); if (pr && pr.catch) pr.catch(function(){}); } catch(e) {}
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
    let minute: String
    let score: String
    let hasTV: Bool
    let image: URL?
    var order: Int = 0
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
            var acc: [String: Match] = [:]
            var ids: [String] = []
            var last: Parsed?
            var stagnant = 0
            var iters = 0

            for i in 0..<16 {
                iters = i + 1
                try? await Task.sleep(nanoseconds: i == 0 ? 2_500_000_000 : 1_200_000_000)
                var added = 0
                if let json = (try? await webView.evaluateJavaScript(Scraper.extractJS)) as? String,
                   let p = Scraper.parse(json) {
                    last = p
                    for m in p.items {
                        if let old = acc[m.id] {
                            if old.image == nil && m.image != nil {
                                var n = m
                                n.order = old.order
                                acc[m.id] = n
                            }
                        } else {
                            var n = m
                            n.order = ids.count
                            acc[m.id] = n
                            ids.append(m.id)
                            added += 1
                        }
                    }
                }
                if added == 0 { stagnant += 1 } else { stagnant = 0 }
                if stagnant >= (ids.isEmpty ? 4 : 2) { break }
                _ = try? await webView.evaluateJavaScript(Scraper.scrollJS)
            }

            let items = ids.compactMap { acc[$0] }
            let nLive = items.filter { $0.isLive }.count
            let nTV = items.filter { $0.hasTV }.count
            rep += "\n== \(ch.path) : \(items.count) matchs, live=\(nLive), tv=\(nTV), scrolls=\(iters) (page: \(last?.href ?? "?"))\n"
            if items.isEmpty, let l = last { rep += "Texte de la page:\n\(l.text)\n" }
            if let l = last {
                for raw in l.raw.prefix(5) { rep += "ex: \(raw)\n" }
            }
            newRails.append(Rail(channel: ch, matches: items))
            rails = newRails
            report = rep
        }
        report = rep
    }

    static let scrollJS = #"""
    (function(){
      window.scrollTo(0, document.documentElement.scrollHeight);
      var els = document.querySelectorAll('*');
      for (var i = 0; i < els.length; i++) {
        var e = els[i];
        if (e.scrollHeight > e.clientHeight + 200) {
          var oy = getComputedStyle(e).overflowY;
          if (oy === 'auto' || oy === 'scroll') e.scrollTop = e.scrollHeight;
        }
      }
      return 'ok';
    })()
    """#

    // MARK: JS

    static let hookJS = #"""
    (function(){
      window.__calls = [];
    })();
    """#

    static let extractJS = #"""
    (function(){
      var TVRE = /(^|[^a-z])(tv|stream|streaming|video|play)([^a-z]|$)/i;
      function isMatchHref(h) { return /-m\d+/.test(h || ''); }
      function cardOf(a) {
        var c = a;
        for (var i = 0; i < 5 && c.parentElement; i++) {
          var p = c.parentElement, s = {}, n = 0;
          p.querySelectorAll('a[href]').forEach(function(x){
            var h = x.getAttribute('href') || '';
            if (isMatchHref(h) && !s[h]) { s[h] = 1; n++; }
          });
          if (n > 1) break;
          c = p;
        }
        return c;
      }
      function attrs(e) {
        var parts = [e.tagName, e.getAttribute('class'), e.getAttribute('aria-label'), e.getAttribute('title'),
                     e.getAttribute('name'), e.getAttribute('data-icon'), e.getAttribute('data-qa'),
                     e.getAttribute('data-testid'), e.getAttribute('alt'), e.getAttribute('src')];
        var u = e.querySelector ? e.querySelector('use') : null;
        if (u) parts.push(u.getAttribute('href') || u.getAttribute('xlink:href'));
        return parts.filter(Boolean).join(' ');
      }
      function linesOf(el) {
        return (el.innerText || '').split('\n').map(function(s){ return s.trim(); }).filter(Boolean);
      }
      var out = [], seen = {};
      document.querySelectorAll('a[href]').forEach(function(a){
        var h = a.getAttribute('href') || '';
        if (!isMatchHref(h)) return;
        var url; try { url = new URL(h, location.origin).href; } catch(e) { return; }
        if (seen[url]) return; seen[url] = 1;
        var card = cardOf(a);
        var lines = linesOf(a);
        if (lines.length < 2) lines = linesOf(card);

        var img = '';
        var imgs = Array.prototype.slice.call(card.querySelectorAll('img'));
        for (var i = 0; i < imgs.length; i++) {
          if (imgs[i].getBoundingClientRect().width > 80) {
            img = imgs[i].currentSrc || imgs[i].src || imgs[i].getAttribute('data-src') || '';
            if (img) break;
          }
        }
        if (!img) {
          var els = [a].concat(Array.prototype.slice.call(a.querySelectorAll('*')));
          for (var j = 0; j < els.length; j++) {
            var b = getComputedStyle(els[j]).backgroundImage;
            if (b && b.indexOf('url(') === 0) { img = b.slice(4, -1).replace(/["']/g, ''); break; }
          }
        }
        if (img) { try { img = new URL(img, location.href).href; } catch(e) {} }
        if (img.indexOf('data:') === 0) img = '';

        var tv = false, sig = [];
        var cands = card.querySelectorAll('svg, img, [class*="icon" i], [class*="tv" i], [class*="stream" i], [class*="video" i]');
        for (var k = 0; k < cands.length; k++) {
          var e = cands[k];
          var w = e.getBoundingClientRect().width;
          if ((e.tagName === 'IMG' || e.tagName.toLowerCase() === 'svg') && w > 60) continue;
          var s = attrs(e).slice(0, 70);
          if (sig.indexOf(s) < 0 && sig.length < 6) sig.push(s);
          if (TVRE.test(s)) tv = true;
        }
        var lv = !!card.querySelector('[class*="live" i], [class*="inplay" i], [class*="in-play" i]');
        out.push({url: url, lines: lines.slice(0, 16), img: img, tv: tv, sig: sig, lv: lv});
      });
      return JSON.stringify({
        items: out.slice(0, 400),
        text: (document.body.innerText || '').replace(/\s+/g, ' ').slice(0, 600),
        href: location.href
      });
    })()
    """#

    // MARK: Parsing

    struct Parsed {
        var items: [Match]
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
        var seen = Set<String>()
        for d in arr {
            if var m = makeMatch(d), !seen.contains(m.id) {
                seen.insert(m.id)
                m.order = items.count
                items.append(m)
            }
            let l = (d["lines"] as? [String] ?? []).joined(separator: " | ")
            let sig = (d["sig"] as? [String] ?? []).joined(separator: " ; ")
            raws.append("tv=\(d["tv"] as? Bool ?? false) lv=\(d["lv"] as? Bool ?? false) | \(l) || icones: \(sig)")
        }
        return Parsed(items: items,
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
        let tv = d["tv"] as? Bool ?? false

        // Statut : minute (17'), mi-temps, quart-temps, set...
        var minute = ""
        for l in lines {
            if let r = l.range(of: #"^\d{1,3}(\+\d{1,2})?'"#, options: .regularExpression) {
                minute = String(l[r]); break
            }
        }
        let periodLine = lines.first { matches($0, #"(?i)^(mt|mi-temps|prolongation|tirs au but|q[1-4]|[1-5](er|e|ème) set|set \d|temps mort)\b"#) }
        let timeLine = lines.first(where: { matches($0, #"\d{1,2}:\d{2}"#) })
        let textLive = !minute.isEmpty || periodLine != nil || lines.contains("LIVE")
        let live = textLive || ((d["lv"] as? Bool ?? false) && timeLine == nil)
        if minute.isEmpty, let p = periodLine { minute = String(p.prefix(8)) }

        // Score : "a" "-" "b" sur trois lignes
        var score = ""
        if let i = lines.firstIndex(where: { $0 == "-" || $0 == "–" }), i > 0, i + 1 < lines.count,
           matches(lines[i - 1], #"^\d{1,3}$"#), matches(lines[i + 1], #"^\d{1,3}$"#) {
            score = "\(lines[i - 1]) - \(lines[i + 1])"
        }

        // Heure de début (matchs à venir)
        var time = ""
        if !live, let l = timeLine,
           let r = l.range(of: #"\d{1,2}:\d{2}"#, options: .regularExpression) {
            let t = String(l[r])
            let low = l.lowercased()
            time = low.hasPrefix("demain") ? "Demain \(t)" : t
        }

        // Noms des équipes
        var names: [String] = []
        for l in lines {
            let low = l.lowercased()
            if l.count < 2 || low == "nul" || low == "live" || low.contains("en direct") || l.contains("•") { continue }
            if l.hasPrefix("+") || low.hasPrefix("aujourd") || low.hasPrefix("demain") || low.hasPrefix("hier") { continue }
            if matches(l, #"^\d{1,3}(\+\d{1,2})?'"#) { continue }
            if matches(l, #"(?i)^(mt|mi-temps|prolongation|q[1-4])\b"#) { continue }
            if matches(l, #"^[\d\s,.:+\-–h%]+$"#) { continue }
            if !names.contains(l) { names.append(l) }
        }

        let comps = URL(string: url)?.pathComponents ?? []
        var comp = lines.first { $0.contains("•") && !matches($0, #"^\d{1,3}'"#) } ?? ""
        if comp.isEmpty, comps.count >= 3 { comp = pretty(comps[comps.count - 2]) }

        var home = ""
        var away = ""
        if let first = names.first, first.contains(" - ") {
            var t = first
            if names.count > 1, names[1].count < 8, let c = names[1].first, c.isLowercase { t += names[1] }
            let parts = t.components(separatedBy: " - ")
            home = parts[0]
            away = parts.count > 1 ? parts[1] : ""
        } else {
            home = names.count > 0 ? names[0] : ""
            away = names.count > 1 ? names[1] : ""
        }
        if home.isEmpty, let last = comps.last {
            home = pretty(last.replacingOccurrences(of: #"-m\d+$"#, with: "", options: .regularExpression))
            away = ""
        }
        if home.isEmpty { return nil }

        let img = (d["img"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        return Match(id: url, home: home, away: away, time: time, comp: comp,
                     isLive: live, minute: minute, score: score, hasTV: tv, image: img)
    }
}
