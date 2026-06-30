import XCTest
@testable import Jitters

/// Pure-logic tests for the caffeine engine — the deterministic heart of Jitters.
final class JittersTests: XCTestCase {

    private let cal = Calendar(identifier: .gregorian)

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        // A fixed reference day so the math is fully deterministic.
        var c = DateComponents()
        c.year = 2026; c.month = 6; c.day = 23
        c.hour = hour; c.minute = minute
        return cal.date(from: c)!
    }

    // MARK: Linger window & cutoff

    func testLingerHoursMatchesHalfLifeMath() {
        // With a 5h half-life and a 12.5% (1/8) bedtime fraction, you need log2(8) = 3 half-lives.
        let hours = CaffeineEngine.lingerHours(halfLifeHours: 5, bedtimeFraction: 0.125)
        XCTAssertEqual(hours, 15.0, accuracy: 0.0001, "3 half-lives of 5h is 15h")
    }

    func testCutoffIsBedtimeMinusLinger() {
        let bedtime = at(23, 0)
        let cutoff = CaffeineEngine.cutoffTime(bedtime: bedtime, halfLifeHours: 5, bedtimeFraction: 0.125)
        // 23:00 minus 15h = 08:00.
        XCTAssertEqual(cutoff, at(8, 0))
    }

    func testShorterHalfLifeMovesCutoffLater() {
        let bedtime = at(23, 0)
        let slow = CaffeineEngine.cutoffTime(bedtime: bedtime, halfLifeHours: 6)
        let fast = CaffeineEngine.cutoffTime(bedtime: bedtime, halfLifeHours: 4)
        XCTAssertGreaterThan(fast, slow, "faster clearance allows a later last cup")
    }

    func testIsPastCutoffAndSecondsRemaining() {
        let bedtime = at(23, 0) // cutoff at 08:00 with defaults
        XCTAssertFalse(CaffeineEngine.isPastCutoff(now: at(7, 0), bedtime: bedtime))
        XCTAssertTrue(CaffeineEngine.isPastCutoff(now: at(9, 0), bedtime: bedtime))
        let secs = CaffeineEngine.secondsUntilCutoff(now: at(7, 0), bedtime: bedtime)
        XCTAssertEqual(secs, 3600, accuracy: 1, "one hour until the 08:00 cutoff")
    }

    // MARK: nextBedtime resolution

    func testNextBedtimeRollsToTomorrowWhenPassed() {
        let now = at(23, 30)
        // Bedtime 23:00 already passed today → should resolve to tomorrow 23:00.
        let bed = CaffeineEngine.nextBedtime(hour: 23, minute: 0, now: now, calendar: cal)
        XCTAssertGreaterThan(bed, now)
        let comps = cal.dateComponents([.day, .hour], from: bed)
        XCTAssertEqual(comps.hour, 23)
        XCTAssertEqual(comps.day, 24, "rolled to the next day")
    }

    func testNextBedtimeStaysTodayWhenUpcoming() {
        let now = at(20, 0)
        let bed = CaffeineEngine.nextBedtime(hour: 23, minute: 0, now: now, calendar: cal)
        XCTAssertEqual(bed, at(23, 0))
    }

    func testNextBedtimeClampsOutOfRangeComponents() {
        let bed = CaffeineEngine.nextBedtime(hour: 99, minute: 99, now: at(0, 0), calendar: cal)
        let comps = cal.dateComponents([.hour, .minute], from: bed)
        XCTAssertEqual(comps.hour, 23)
        XCTAssertEqual(comps.minute, 59)
    }

    // MARK: Exponential decay

    func testRemainingHalvesEveryHalfLife() {
        let taken = at(12, 0)
        // After exactly one 5h half-life, 100mg → 50mg.
        let r1 = CaffeineEngine.remaining(mg: 100, taken: taken, now: at(17, 0), halfLifeHours: 5)
        XCTAssertEqual(r1, 50, accuracy: 0.001)
        // After two half-lives → 25mg.
        let r2 = CaffeineEngine.remaining(mg: 100, taken: taken, now: at(22, 0), halfLifeHours: 5)
        XCTAssertEqual(r2, 25, accuracy: 0.001)
    }

    func testRemainingForFutureOrNowIsFullDose() {
        let taken = at(12, 0)
        XCTAssertEqual(CaffeineEngine.remaining(mg: 80, taken: taken, now: taken), 80, accuracy: 0.0001)
        XCTAssertEqual(CaffeineEngine.remaining(mg: 80, taken: taken, now: at(10, 0)), 80, accuracy: 0.0001,
                       "a dose not yet taken contributes its full amount")
    }

    func testTotalRemainingSumsIndependentDoses() {
        let a = CaffeineLog(date: at(12, 0), milligrams: 100)
        let b = CaffeineLog(date: at(17, 0), milligrams: 100)
        // At 17:00: dose A has had one half-life (50), dose B is fresh (100) → 150.
        let total = CaffeineEngine.totalRemaining(logs: [a, b], now: at(17, 0), halfLifeHours: 5)
        XCTAssertEqual(total, 150, accuracy: 0.01)
    }

    func testRemainingAtBedtimeProjectsForward() {
        let cup = CaffeineLog(date: at(18, 0), milligrams: 200)
        // Bedtime 23:00 is one half-life (5h) later → 100mg still lingering.
        let atBed = CaffeineEngine.remainingAtBedtime(logs: [cup], bedtime: at(23, 0), halfLifeHours: 5)
        XCTAssertEqual(atBed, 100, accuracy: 0.01)
    }

    // MARK: Decay curve & today filter

    func testDecayCurveIsMonotonicallyNonIncreasingAfterLastDose() {
        let cup = CaffeineLog(date: at(8, 0), milligrams: 100)
        let curve = CaffeineEngine.decayCurve(logs: [cup], start: at(8, 0), end: at(20, 0),
                                              samples: 10, halfLifeHours: 5)
        XCTAssertEqual(curve.count, 10)
        for i in 1..<curve.count {
            XCTAssertLessThanOrEqual(curve[i].mg, curve[i - 1].mg + 0.0001,
                                     "caffeine only fades after the last dose")
        }
        XCTAssertEqual(curve.first?.mg ?? 0, 100, accuracy: 0.001)
    }

    func testTodaysLogsFiltersOtherDays() {
        let today = CaffeineLog(date: at(10, 0), milligrams: 95)
        let yesterday = CaffeineLog(date: cal.date(byAdding: .day, value: -1, to: at(10, 0))!, milligrams: 95)
        let only = CaffeineEngine.todaysLogs([today, yesterday], now: at(12, 0), calendar: cal)
        XCTAssertEqual(only.count, 1)
        XCTAssertEqual(only.first?.id, today.id)
    }

    // MARK: Clamping

    func testHalfLifeAndFractionClamp() {
        XCTAssertEqual(CaffeineEngine.clampHalfLife(0.5), 2.0)
        XCTAssertEqual(CaffeineEngine.clampHalfLife(99), 10.0)
        XCTAssertEqual(CaffeineEngine.clampFraction(0.9), 0.5)
        XCTAssertEqual(CaffeineEngine.clampFraction(0.0001), 0.03125)
    }

    // MARK: Drink reference data

    func testDrinkCatalogSplit() {
        XCTAssertEqual(Drink.free.count, 1)
        XCTAssertEqual(Drink.free.first, .coffee)
        XCTAssertFalse(Drink.coffee.isPro, "coffee is the free default")
        XCTAssertTrue(Drink.proDrinks.allSatisfy { $0.isPro })
        XCTAssertEqual(Drink.byID("espresso"), .espresso)
        XCTAssertNil(Drink.byID("nonexistent"))
        XCTAssertTrue(Drink.coffee.milligrams > 0)
    }

    // MARK: Store

    @MainActor
    func testProductID() {
        XCTAssertEqual(Store.productID, "jitters_pro_unlock")
    }
}
