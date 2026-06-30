import SwiftUI

/// The one screen that matters: set your bedtime, see the latest time for your last caffeine, log
/// each cup, and watch today's caffeine fade. All math is pure on-device `CaffeineEngine`.
struct HomeView: View {
    var forceScreen: String?

    @EnvironmentObject var store: Store
    @EnvironmentObject var appModel: AppModel

    @AppStorage("jitters.bedHour") private var bedHour = 23
    @AppStorage("jitters.bedMinute") private var bedMinute = 0
    @AppStorage("jitters.drink") private var drinkID = "coffee"

    @State private var showSettings = false
    @State private var showStats = false
    @State private var showPaywall = false

    // MARK: Derived

    private var bedtime: Date {
        CaffeineEngine.nextBedtime(hour: bedHour, minute: bedMinute, now: appModel.now)
    }
    private var cutoff: Date { appModel.cutoff(bedtime: bedtime, isPro: store.isPro) }
    private var pastCutoff: Bool { appModel.now >= cutoff }

    /// The drink the Log button will record (falls back to Coffee if a Pro drink is picked w/o Pro).
    private var selectedDrink: Drink {
        let d = Drink.byID(drinkID) ?? .coffee
        return (d.isPro && !store.isPro) ? .coffee : d
    }

    private var loggable: [Drink] { store.isPro ? Drink.all : Drink.free }

    private var bedtimeBinding: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(from: DateComponents(hour: bedHour, minute: bedMinute)) ?? Date()
            },
            set: { newValue in
                let c = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                bedHour = c.hour ?? 23
                bedMinute = c.minute ?? 0
                appModel.refresh()
            }
        )
    }

    var body: some View {
        NavigationStack {
            ZStack {
                JittersBackground()
                ScrollView {
                    VStack(spacing: 20) {
                        bedtimeRow
                        CutoffCard(cutoff: cutoff, bedtime: bedtime, pastCutoff: pastCutoff)
                        NowGauge(mgNow: appModel.remainingNow(isPro: store.isPro),
                                 mgAtBed: appModel.remainingAtBedtime(bedtime, isPro: store.isPro))
                        logSection
                        todaySection
                        footnote
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("Jitters")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { Haptics.tap(); showStats = true } label: {
                        Image(systemName: "chart.xyaxis.line")
                    }
                    .accessibilityIdentifier("open-stats")
                    .accessibilityLabel("Caffeine chart")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Haptics.tap(); showSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityIdentifier("open-settings")
                    .accessibilityLabel("Settings")
                }
            }
            .tint(Color.jittersAccent)
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showStats) { StatsView() }
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .onAppear {
                appModel.refresh()
                applyForceScreen()
            }
        }
    }

    // MARK: Bedtime

    private var bedtimeRow: some View {
        HStack {
            Label("Bedtime", systemImage: "bed.double.fill")
                .font(.headline)
            Spacer()
            DatePicker("Bedtime", selection: bedtimeBinding, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .accessibilityIdentifier("bedtime-picker")
        }
        .padding(16)
        .background(Color.jittersCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: Log a cup

    private var logSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Log a cup").font(.title3.weight(.bold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Drink.all) { d in
                        let locked = d.isPro && !store.isPro
                        DrinkChip(drink: d, selected: d.id == selectedDrink.id, locked: locked) {
                            Haptics.tap()
                            if locked { showPaywall = true } else { drinkID = d.id }
                        }
                    }
                }
                .padding(.horizontal, 2)
            }
            Button {
                Haptics.success()
                appModel.logCup(selectedDrink, at: Date())
            } label: {
                Label("Log \(selectedDrink.name) now (\(selectedDrink.milligrams) mg)", systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .prominentButton()
            .accessibilityIdentifier("log-cup")
            if !store.isPro {
                Text("Free logs a standard cup of coffee. Jitters Pro adds per-drink amounts (espresso, tea, soda) and a personalized caffeine sensitivity.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Today's cups

    @ViewBuilder
    private var todaySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Today").font(.title3.weight(.bold))
                Spacer()
                if !appModel.todaysLogs.isEmpty {
                    Text("\(appModel.totalMgToday) mg total")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            if appModel.todaysLogs.isEmpty {
                emptyToday
            } else {
                ForEach(appModel.todaysLogs) { log in
                    LogRow(log: log,
                           mgNow: CaffeineEngine.remaining(
                               mg: log.milligrams, taken: log.date, now: appModel.now,
                               halfLifeHours: appModel.effectiveHalfLife(isPro: store.isPro))) {
                        Haptics.tap(); appModel.deleteLog(id: log.id)
                    }
                }
                Button("Clear today") { Haptics.tap(); appModel.clearToday() }
                    .font(.subheadline).tint(.secondary)
                    .padding(.top, 2)
            }
        }
    }

    private var emptyToday: some View {
        VStack(spacing: 10) {
            Image(systemName: "cup.and.saucer")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Color.jittersAccent)
            Text("No cups logged yet").font(.headline)
            Text("Log each coffee or tea and Jitters tracks how much caffeine is still in you.")
                .font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(Color.jittersCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var footnote: some View {
        Text("A general guide based on average caffeine clearance, not medical advice. Pure on-device — nothing leaves your phone.")
            .font(.caption2).foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
    }

    private func applyForceScreen() {
        guard let s = forceScreen else { return }
        switch s {
        case "stats": showStats = true
        case "settings": showSettings = true
        case "paywall": showPaywall = true
        default: break
        }
    }
}
