import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

struct Channel: Identifiable {
    let id: String
    let name: String
    let subtitle: String
    let emoji: String
    let path: String
    let colors: [Color]

    static let base = "https://www.betclic.fr"

    static let live = Channel(id: "live", name: "Direct", subtitle: "Matchs en cours", emoji: "🔴", path: "/live",
                              colors: [Color(hex: 0xE5242C), Color(hex: 0x7A1030)])
    static let football = Channel(id: "foot", name: "Football", subtitle: "Toutes les compétitions", emoji: "⚽", path: "/football-s1",
                                  colors: [Color(hex: 0x16A34A), Color(hex: 0x0B3D2E)])
    static let tennis = Channel(id: "tennis", name: "Tennis", subtitle: "ATP · WTA", emoji: "🎾", path: "/tennis-s2",
                                colors: [Color(hex: 0xCA8A04), Color(hex: 0x4A3200)])
    static let basket = Channel(id: "basket", name: "Basket", subtitle: "NBA · Euroleague", emoji: "🏀", path: "/basket-ball-s4",
                                colors: [Color(hex: 0xEA580C), Color(hex: 0x6B240B)])
    static let rugby = Channel(id: "rugby", name: "Rugby", subtitle: "Top 14 · Tournoi", emoji: "🏉", path: "/rugby-a-xv-s5",
                               colors: [Color(hex: 0x2563EB), Color(hex: 0x1E1B4B)])
    static let home = Channel(id: "home", name: "Mon compte", subtitle: "Connexion & accueil", emoji: "👤", path: "/",
                              colors: [Color(hex: 0x3B3F5C), Color(hex: 0x161828)])

    static let all: [Channel] = [live, football, tennis, basket, rugby, home]
    static let grid: [Channel] = [football, tennis, basket, rugby]
    static let scrapable: [Channel] = [live, football, tennis, basket, rugby]
}
