import Foundation
import SwiftData

/// A logged caffeinated drink. All properties have defaults and there are NO unique constraints.
/// Stored locally on-device via SwiftData.
@Model
final class CaffeineLog {
    var id: UUID = UUID()
    var date: Date = Date.now
    var drinkID: String = "coffee"
    var drinkName: String = "Coffee"
    var milligrams: Int = 95          // caffeine content of this cup, in mg

    init(id: UUID = UUID(), date: Date = .now, drinkID: String = "coffee",
         drinkName: String = "Coffee", milligrams: Int = 95) {
        self.id = id
        self.date = date
        self.drinkID = drinkID
        self.drinkName = drinkName
        self.milligrams = milligrams
    }
}

/// A type of caffeinated drink with a typical caffeine amount (mg). Pure value type, bundled
/// reference data — no network, no files. The free tier logs every cup as a generic "Coffee"
/// at a standard dose; choosing per-drink amounts (espresso, tea, soda, …) is a Pro bonus.
struct Drink: Identifiable, Equatable, Hashable {
    let id: String
    let name: String
    let symbol: String       // SF Symbol
    let milligrams: Int      // typical caffeine content
    let isPro: Bool

    init(id: String, name: String, symbol: String, milligrams: Int, isPro: Bool = false) {
        self.id = id; self.name = name; self.symbol = symbol
        self.milligrams = milligrams; self.isPro = isPro
    }

    // MARK: Free drink — the default "a cup of coffee".
    static let coffee = Drink(id: "coffee", name: "Coffee", symbol: "cup.and.saucer.fill", milligrams: 95)

    // MARK: Pro drinks — per-drink caffeine amounts.
    static let espresso  = Drink(id: "espresso",  name: "Espresso",     symbol: "cup.and.heat.waves.fill", milligrams: 63,  isPro: true)
    static let blackTea  = Drink(id: "black-tea", name: "Black tea",    symbol: "mug.fill",                milligrams: 47,  isPro: true)
    static let greenTea  = Drink(id: "green-tea", name: "Green tea",    symbol: "leaf.fill",               milligrams: 28,  isPro: true)
    static let soda      = Drink(id: "soda",      name: "Cola",         symbol: "takeoutbag.and.cup.and.straw.fill", milligrams: 34, isPro: true)
    static let energy    = Drink(id: "energy",    name: "Energy drink", symbol: "bolt.fill",               milligrams: 160, isPro: true)
    static let matcha    = Drink(id: "matcha",    name: "Matcha",       symbol: "leaf.circle.fill",        milligrams: 70,  isPro: true)

    static let free: [Drink] = [coffee]
    static let proDrinks: [Drink] = [espresso, blackTea, greenTea, soda, energy, matcha]
    static let all: [Drink] = free + proDrinks

    static func byID(_ id: String) -> Drink? { all.first { $0.id == id } }
}

/// Shared time helpers for user-facing labels.
enum TimeLabel {
    /// "9:42 PM" style.
    static func clock(_ date: Date, calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.locale = .current
        f.dateStyle = .none
        f.timeStyle = .short
        return f.string(from: date)
    }

    /// "2h 15m" style for a duration in seconds (always non-negative for display).
    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        if h > 0 && m > 0 { return "\(h)h \(m)m" }
        if h > 0 { return "\(h)h" }
        return "\(m)m"
    }
}
