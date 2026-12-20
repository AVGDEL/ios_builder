import Foundation

extension Match {
    /// Score heuristique : image (gros match), compétition majeure, grosses équipes, ordre sur la page Betclic.
    var interest: Double {
        let c = comp.lowercased()
        let t = (home + " " + away).lowercased()
        var s = 0.0

        if image != nil { s += 40 }

        let tier1 = ["champions", "premier league", "laliga", "serie a", "bundesliga", "ligue 1", "nba",
                     "grand chelem", "roland", "wimbledon", "us open", "australian", "top 14", "six nations",
                     "mondial", "coupe du monde", "euro 20", "nations"]
        let tier2 = ["europa", "conference", "coupe de france", "euroleague", "masters", "atp", "wta",
                     "ligue 2", "eredivisie", "primeira", "betclic elite", "pro a", "copa", "fa cup"]
        if tier1.contains(where: { c.contains($0) }) { s += 30 }
        else if tier2.contains(where: { c.contains($0) }) { s += 15 }

        let stars = ["real madrid", "barcelon", "paris sg", "paris saint", "psg", "marseille", "arsenal",
                     "manchester", "liverpool", "chelsea", "tottenham", "juventus", "inter milan", "milan",
                     "naples", "bayern", "dortmund", "atl\u{00E9}tico", "atletico", "lyon", "monaco",
                     "djokovic", "alcaraz", "sinner", "nadal", "medvedev", "zverev", "swiatek", "sabalenka",
                     "gauff", "lakers", "celtics", "warriors", "toulouse", "stade fran"]
        let hits = stars.filter { t.contains($0) }.count
        s += Double(min(hits, 2)) * 10

        s -= Double(order) * 0.5
        return s
    }
}

extension Match {
    var sportEmoji: String {
        let u = id.lowercased()
        if u.contains("foot") { return "\u{26BD}" }
        if u.contains("tennis") { return "\u{1F3BE}" }
        if u.contains("basket") { return "\u{1F3C0}" }
        if u.contains("rugby") { return "\u{1F3C9}" }
        return "\u{1F3C5}"
    }
}
