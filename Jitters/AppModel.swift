import Foundation
import SwiftData
import SwiftUI

/// App state: owns the SwiftData store of logged caffeine cups, and enforces the free/Pro split at
/// the DATA layer (never UI-only). Pro itself is always decided live by StoreKit `currentEntitlements`
/// via the injected `Store`.
///
/// Free core (fully delivered): set a bedtime → see your caffeine cutoff; log each cup (generic
/// "Coffee" at a standard dose) → watch today's caffeine fade. Pro bonuses: a personalized caffeine
/// sensitivity, per-drink caffeine amounts (espresso/tea/soda/…), and the afternoon cutoff reminder.
@MainActor
final class AppModel: ObservableObject {
    let container: ModelContainer
    weak var store: Store?

    @Published private(set) var logs: [CaffeineLog] = []
    /// "Now", refreshed when the app comes forward so the cutoff/decay recompute.
    @Published var now: Date = .now

    init(container: ModelContainer) {
        self.container = container
        #if DEBUG
        seedIfRequested()
        #endif
        refresh()
    }

    // MARK: Container (local-only, on-device storage)

    static func makeContainer() -> ModelContainer {
        let schema = Schema([CaffeineLog.self])
        // Local-only, on-device store. No CloudKit / iCloud.
        let local = ModelConfiguration(schema: schema)
        if let c = try? ModelContainer(for: schema, configurations: local) { return c }
        // Last resort so the app never crashes on launch.
        let mem = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try! ModelContainer(for: schema, configurations: mem)
    }

    // MARK: Loading

    func refresh() {
        now = .now
        let d = FetchDescriptor<CaffeineLog>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        logs = (try? container.mainContext.fetch(d)) ?? []
    }

    /// Today's logged cups (most recent first), the set the home screen reasons about.
    var todaysLogs: [CaffeineLog] {
        CaffeineEngine.todaysLogs(logs, now: now).sorted { $0.date > $1.date }
    }

    // MARK: Logging cups

    /// Which drinks the current tier may log. Free is the single generic "Coffee"; per-drink
    /// amounts (espresso, tea, soda, …) are a Pro bonus. Enforced here, not just in the UI.
    func loggableDrinks(isPro: Bool) -> [Drink] {
        isPro ? Drink.all : Drink.free
    }

    /// Log a cup of the given drink at `when`. DATA-LAYER Pro gate: a free user can only ever log the
    /// generic Coffee — if a Pro drink reaches here past the UI, it is coerced to Coffee so the free
    /// tier can never silently store a Pro per-drink amount. The core (logging cups) is always free.
    @discardableResult
    func logCup(_ drink: Drink, at when: Date = .now) -> Bool {
        let allowed = (store?.isPro == true) || !drink.isPro
        let effective = allowed ? drink : .coffee
        let ctx = container.mainContext
        ctx.insert(CaffeineLog(date: when, drinkID: effective.id,
                               drinkName: effective.name, milligrams: effective.milligrams))
        try? ctx.save()
        refresh()
        return true
    }

    func deleteLog(id: UUID) {
        let ctx = container.mainContext
        if let log = logs.first(where: { $0.id == id }) {
            ctx.delete(log)
            try? ctx.save()
        }
        refresh()
    }

    /// Remove every cup logged today (a quick "reset today" for the user).
    func clearToday() {
        let ctx = container.mainContext
        for log in CaffeineEngine.todaysLogs(logs, now: now) { ctx.delete(log) }
        try? ctx.save()
        refresh()
    }

    // MARK: Caffeine sensitivity (Pro)

    /// The user's caffeine half-life in hours. Personalizing it is a Pro bonus; free users always
    /// get the standard average. Read it through here so the gate lives at the data layer.
    func effectiveHalfLife(isPro: Bool) -> Double {
        guard isPro else { return CaffeineEngine.defaultHalfLifeHours }
        let stored = UserDefaults.standard.object(forKey: Self.kHalfLife) as? Double
        return CaffeineEngine.clampHalfLife(stored ?? CaffeineEngine.defaultHalfLifeHours)
    }

    /// Persist a personalized half-life. No-ops (and never stores) for a free user — defense in depth.
    func setHalfLife(_ hours: Double) {
        guard store?.isPro == true else { return }
        UserDefaults.standard.set(CaffeineEngine.clampHalfLife(hours), forKey: Self.kHalfLife)
        refresh()
    }

    static let kHalfLife = "jitters.halfLifeHours"

    // MARK: Derived numbers used by the UI

    func cutoff(bedtime: Date, isPro: Bool) -> Date {
        CaffeineEngine.cutoffTime(bedtime: bedtime, halfLifeHours: effectiveHalfLife(isPro: isPro))
    }

    func remainingNow(isPro: Bool) -> Double {
        CaffeineEngine.totalRemaining(logs: todaysLogs, now: now, halfLifeHours: effectiveHalfLife(isPro: isPro))
    }

    func remainingAtBedtime(_ bedtime: Date, isPro: Bool) -> Double {
        CaffeineEngine.remainingAtBedtime(logs: todaysLogs, bedtime: bedtime,
                                          halfLifeHours: effectiveHalfLife(isPro: isPro))
    }

    var totalMgToday: Int {
        todaysLogs.reduce(0) { $0 + $1.milligrams }
    }

    // MARK: Erase

    /// Erase all on-device data (used by Delete Account).
    func deleteAllData() {
        let ctx = container.mainContext
        try? ctx.delete(model: CaffeineLog.self)
        try? ctx.save()
        UserDefaults.standard.removeObject(forKey: Self.kHalfLife)
        refresh()
    }

    // MARK: DEBUG seeding (compiled out of Release)

    #if DEBUG
    private func seedIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard let n = env["JITTERS_SEED"].flatMap(Int.init), n > 0 else { return }
        let ctx = container.mainContext
        if ((try? ctx.fetch(FetchDescriptor<CaffeineLog>()))?.isEmpty ?? true) {
            let drinks = Drink.all
            for i in 0..<n {
                let d = drinks[i % drinks.count]
                let when = Date.now.addingTimeInterval(-Double(i) * 3600)
                ctx.insert(CaffeineLog(date: when, drinkID: d.id, drinkName: d.name, milligrams: d.milligrams))
            }
            try? ctx.save()
        }
    }
    #endif
}
