import XCTest
import SwiftData
import StoreKit
@testable import Jitters

/// Integration tests for the live app layer: the SwiftData log store, the free/Pro data-layer gate,
/// derived caffeine numbers, and the StoreKit product/price.
@MainActor
final class JittersLogicTests: XCTestCase {

    private func memoryModel() -> ModelContainer {
        try! ModelContainer(for: CaffeineLog.self,
                            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    // MARK: Logging cups (the free core)

    func testLogCupPersistsAndRefreshes() {
        let model = AppModel(container: memoryModel())
        XCTAssertTrue(model.logs.isEmpty)
        XCTAssertEqual(model.totalMgToday, 0)

        model.logCup(.coffee, at: .now)

        XCTAssertEqual(model.logs.count, 1)
        XCTAssertEqual(model.todaysLogs.count, 1)
        XCTAssertEqual(model.totalMgToday, Drink.coffee.milligrams)
        XCTAssertEqual(model.logs.first?.drinkID, "coffee")
    }

    func testDeleteLogRemovesIt() {
        let model = AppModel(container: memoryModel())
        model.logCup(.coffee, at: .now)
        let id = model.logs.first!.id
        model.deleteLog(id: id)
        XCTAssertTrue(model.logs.isEmpty)
    }

    func testClearTodayEmptiesTodaysCups() {
        let model = AppModel(container: memoryModel())
        model.logCup(.coffee, at: .now)
        model.logCup(.coffee, at: .now)
        XCTAssertEqual(model.todaysLogs.count, 2)
        model.clearToday()
        XCTAssertTrue(model.todaysLogs.isEmpty)
    }

    // MARK: Free/Pro split enforced at the DATA layer (defense-in-depth)

    func testFreeUserLoggingProDrinkIsCoercedToCoffee() {
        let model = AppModel(container: memoryModel())
        // No store attached → not Pro. Logging an espresso must store the generic Coffee, never the
        // Pro per-drink amount.
        model.logCup(.espresso, at: .now)
        XCTAssertEqual(model.logs.count, 1)
        XCTAssertEqual(model.logs.first?.drinkID, "coffee", "free tier can't store a Pro drink")
        XCTAssertEqual(model.logs.first?.milligrams, Drink.coffee.milligrams)
    }

    func testLoggableDrinksDependOnTier() {
        let model = AppModel(container: memoryModel())
        XCTAssertEqual(model.loggableDrinks(isPro: false).count, Drink.free.count)
        XCTAssertEqual(model.loggableDrinks(isPro: true).count, Drink.all.count)
    }

    func testFreeUserHalfLifeIsStandardAndCannotBeChanged() {
        UserDefaults.standard.removeObject(forKey: AppModel.kHalfLife)
        let model = AppModel(container: memoryModel())
        XCTAssertEqual(model.effectiveHalfLife(isPro: false), CaffeineEngine.defaultHalfLifeHours)
        // No store → not Pro → setHalfLife must not persist.
        model.setHalfLife(8.0)
        XCTAssertEqual(model.effectiveHalfLife(isPro: false), CaffeineEngine.defaultHalfLifeHours,
                       "free users always get the standard half-life")
        XCTAssertNil(UserDefaults.standard.object(forKey: AppModel.kHalfLife),
                     "a free user must never persist a custom half-life")
    }

    // MARK: Derived numbers wire the engine to the model

    func testRemainingNowAndAtBedtimeUseTheEngine() {
        let model = AppModel(container: memoryModel())
        let now = Date()
        model.logCup(.coffee, at: now)
        model.now = now
        // Fresh cup → essentially the full dose right now.
        XCTAssertEqual(model.remainingNow(isPro: false), Double(Drink.coffee.milligrams), accuracy: 0.01)
        // Five hours later (one half-life) → about half.
        let bedtime = now.addingTimeInterval(5 * 3600)
        XCTAssertEqual(model.remainingAtBedtime(bedtime, isPro: false),
                       Double(Drink.coffee.milligrams) / 2, accuracy: 0.5)
    }

    func testCutoffShiftsWithBedtime() {
        let model = AppModel(container: memoryModel())
        let earlyBed = Date()
        let lateBed = earlyBed.addingTimeInterval(3600)
        XCTAssertEqual(model.cutoff(bedtime: lateBed, isPro: false)
                        .timeIntervalSince(model.cutoff(bedtime: earlyBed, isPro: false)),
                       3600, accuracy: 1, "a later bedtime gives a later cutoff by the same amount")
    }

    func testDeleteAllDataWipesEverything() {
        let model = AppModel(container: memoryModel())
        model.logCup(.coffee, at: .now)
        model.deleteAllData()
        XCTAssertTrue(model.logs.isEmpty)
        XCTAssertEqual(model.totalMgToday, 0)
    }

    // MARK: StoreKit product loads from the config; Pro starts locked.

    func testStoreStartsLockedAtRightPrice() async {
        let store = Store()
        try? await Task.sleep(for: .seconds(0.3))
        XCTAssertEqual(Store.productID, "jitters_pro_unlock")
        XCTAssertEqual(store.displayPrice, "$0.99")
        XCTAssertFalse(store.isPro, "Pro must start locked")
    }
}
