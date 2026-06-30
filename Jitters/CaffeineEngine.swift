import Foundation

/// Pure, deterministic caffeine logic — the heart of Jitters.
///
/// Two ideas drive the whole app:
///  1. A **cutoff time**: the latest moment you can have your last caffeine so that, by bedtime,
///     enough has cleared from your body that it won't wreck your sleep. We model caffeine as
///     decaying exponentially (a half-life), and pick the cutoff so the dose has faded to a small
///     fraction of itself by the time your head hits the pillow.
///  2. **Caffeine remaining**: given the cups you logged today, how much caffeine is still in your
///     system right now (each cup decays independently, then they're summed).
///
/// Everything here is a free function over value types: no I/O, no clock reads except the explicit
/// `now`/`bedtime` you pass in, so it is fully unit-testable and identical in every time zone.
enum CaffeineEngine {

    /// Default caffeine half-life in the body (hours). ~5h is a widely used average for adults.
    static let defaultHalfLifeHours: Double = 5.0

    /// By bedtime we want a dose to have decayed to this fraction of itself (12.5% ≈ three
    /// half-lives). The smaller this is, the earlier the cutoff. This is the "linger" tolerance.
    static let defaultBedtimeFraction: Double = 0.125

    /// Clamp helpers so stored/injected values can never drive the model out of a sane range.
    static func clampHalfLife(_ hours: Double) -> Double { min(max(hours, 2.0), 10.0) }
    static func clampFraction(_ f: Double) -> Double { min(max(f, 0.03125), 0.5) }

    // MARK: Cutoff

    /// How many hours before bedtime caffeine must stop, derived purely from the half-life and the
    /// bedtime tolerance fraction. To fall to fraction `f`, you need `log2(1/f)` half-lives:
    ///   hoursBeforeBed = halfLife * log2(1 / fraction).
    static func lingerHours(halfLifeHours: Double = defaultHalfLifeHours,
                            bedtimeFraction: Double = defaultBedtimeFraction) -> Double {
        let hl = clampHalfLife(halfLifeHours)
        let f = clampFraction(bedtimeFraction)
        return hl * log2(1.0 / f)
    }

    /// The latest time today you can have caffeine: bedtime minus the linger window.
    static func cutoffTime(bedtime: Date,
                           halfLifeHours: Double = defaultHalfLifeHours,
                           bedtimeFraction: Double = defaultBedtimeFraction) -> Date {
        let hours = lingerHours(halfLifeHours: halfLifeHours, bedtimeFraction: bedtimeFraction)
        return bedtime.addingTimeInterval(-hours * 3600)
    }

    /// Resolve a bedtime *clock time* (hour/minute) into the next actual bedtime Date at or after
    /// `now`. If today's bedtime has already passed, it rolls to tomorrow — so the cutoff is always
    /// computed against an upcoming bedtime, never a stale one.
    static func nextBedtime(hour: Int, minute: Int, now: Date, calendar: Calendar = .current) -> Date {
        var comps = calendar.dateComponents([.year, .month, .day], from: now)
        comps.hour = min(max(hour, 0), 23)
        comps.minute = min(max(minute, 0), 59)
        comps.second = 0
        let candidate = calendar.date(from: comps) ?? now
        if candidate <= now {
            return calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate
        }
        return candidate
    }

    /// True once `now` is at or past the caffeine cutoff for the given bedtime.
    static func isPastCutoff(now: Date, bedtime: Date,
                             halfLifeHours: Double = defaultHalfLifeHours,
                             bedtimeFraction: Double = defaultBedtimeFraction) -> Bool {
        now >= cutoffTime(bedtime: bedtime, halfLifeHours: halfLifeHours, bedtimeFraction: bedtimeFraction)
    }

    /// Seconds remaining until the cutoff (negative once it has passed).
    static func secondsUntilCutoff(now: Date, bedtime: Date,
                                   halfLifeHours: Double = defaultHalfLifeHours,
                                   bedtimeFraction: Double = defaultBedtimeFraction) -> TimeInterval {
        cutoffTime(bedtime: bedtime, halfLifeHours: halfLifeHours, bedtimeFraction: bedtimeFraction)
            .timeIntervalSince(now)
    }

    // MARK: Decay

    /// Remaining caffeine (mg) from a single dose of `mg` taken at `taken`, evaluated at `now`,
    /// using exponential decay: remaining = mg * 0.5 ^ (elapsedHours / halfLife). A dose in the
    /// future (or right now) contributes its full amount; a dose in the past has decayed.
    static func remaining(mg: Int, taken: Date, now: Date,
                          halfLifeHours: Double = defaultHalfLifeHours) -> Double {
        let hl = clampHalfLife(halfLifeHours)
        let elapsedHours = now.timeIntervalSince(taken) / 3600.0
        if elapsedHours <= 0 { return Double(max(0, mg)) }
        return Double(max(0, mg)) * pow(0.5, elapsedHours / hl)
    }

    /// Total caffeine (mg) still in the body at `now`, summing every logged dose's decay.
    static func totalRemaining(logs: [CaffeineLog], now: Date,
                               halfLifeHours: Double = defaultHalfLifeHours) -> Double {
        logs.reduce(0) { $0 + remaining(mg: $1.milligrams, taken: $1.date, now: now,
                                        halfLifeHours: halfLifeHours) }
    }

    /// Projected caffeine still in the body once you reach `bedtime`, given today's logged doses.
    /// This is the number that actually matters for sleep.
    static func remainingAtBedtime(logs: [CaffeineLog], bedtime: Date,
                                   halfLifeHours: Double = defaultHalfLifeHours) -> Double {
        totalRemaining(logs: logs, now: bedtime, halfLifeHours: halfLifeHours)
    }

    /// A decay curve of total remaining caffeine sampled at `samples` points between `start` and
    /// `end`, for drawing the "watch today's caffeine fade" chart. Returns (time, mg) pairs.
    static func decayCurve(logs: [CaffeineLog], start: Date, end: Date, samples: Int = 24,
                           halfLifeHours: Double = defaultHalfLifeHours) -> [(date: Date, mg: Double)] {
        guard samples > 1, end > start else {
            return [(start, totalRemaining(logs: logs, now: start, halfLifeHours: halfLifeHours))]
        }
        let span = end.timeIntervalSince(start)
        return (0..<samples).map { i in
            let t = start.addingTimeInterval(span * Double(i) / Double(samples - 1))
            return (t, totalRemaining(logs: logs, now: t, halfLifeHours: halfLifeHours))
        }
    }

    /// Only the logs from the calendar day containing `now` — the "today" the home screen shows.
    static func todaysLogs(_ logs: [CaffeineLog], now: Date, calendar: Calendar = .current) -> [CaffeineLog] {
        logs.filter { calendar.isDate($0.date, inSameDayAs: now) }
    }
}
