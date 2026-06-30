import SwiftUI

/// "Watch today's caffeine fade" — a chart of how the caffeine in your body rises and falls across
/// today, plus a few at-a-glance numbers. All values come from the pure `CaffeineEngine`.
struct StatsView: View {
    @EnvironmentObject var appModel: AppModel
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    @AppStorage("jitters.bedHour") private var bedHour = 23
    @AppStorage("jitters.bedMinute") private var bedMinute = 0

    private var halfLife: Double { appModel.effectiveHalfLife(isPro: store.isPro) }

    private var bedtime: Date {
        CaffeineEngine.nextBedtime(hour: bedHour, minute: bedMinute, now: appModel.now)
    }

    /// The window we chart: from the start of today (or the first cup) through bedtime.
    private var window: (start: Date, end: Date) {
        let cal = Calendar.current
        let startOfDay = cal.startOfDay(for: appModel.now)
        let firstCup = appModel.todaysLogs.map { $0.date }.min()
        let start = min(firstCup ?? startOfDay, startOfDay)
        let end = max(bedtime, appModel.now.addingTimeInterval(3600))
        return (start, end)
    }

    private var curve: [(date: Date, mg: Double)] {
        CaffeineEngine.decayCurve(logs: appModel.todaysLogs, start: window.start, end: window.end,
                                  samples: 40, halfLifeHours: halfLife)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                JittersBackground()
                ScrollView {
                    VStack(spacing: 20) {
                        chartCard
                        metrics
                        bedtimeProjection
                        if !store.isPro { proHint }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("Caffeine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .tint(Color.jittersAccent)
            .onAppear { appModel.refresh() }
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Today's caffeine").font(.headline)
            if appModel.todaysLogs.isEmpty {
                Text("Log a cup on the home screen to see it rise and fade here.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                FadeChart(points: curve, height: 140)
                HStack {
                    Text(TimeLabel.clock(window.start))
                    Spacer()
                    Text("Bedtime \(TimeLabel.clock(bedtime))")
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .background(Color.jittersCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var metrics: some View {
        HStack(spacing: 12) {
            MetricTile(value: "\(appModel.totalMgToday)", label: "mg today")
            MetricTile(value: "\(Int(appModel.remainingNow(isPro: store.isPro).rounded()))", label: "mg now")
            MetricTile(value: "\(appModel.todaysLogs.count)", label: "cups")
        }
    }

    private var bedtimeProjection: some View {
        let atBed = appModel.remainingAtBedtime(bedtime, isPro: store.isPro)
        return HStack(spacing: 14) {
            Image(systemName: atBed < 1 ? "moon.stars.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.jittersAccent)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(atBed < 1 ? "Clear for sleep" : "\(Int(atBed.rounded())) mg left at bedtime")
                    .font(.headline)
                Text(atBed < 1
                     ? "Your caffeine should be essentially gone by bedtime."
                     : "That's like part of a cup still working as you try to sleep.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
        .background(Color.jittersCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var proHint: some View {
        Text("Jitters Pro personalizes the curve to your own caffeine sensitivity and unlocks per-drink amounts.")
            .font(.caption).foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
    }
}
