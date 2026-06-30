import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var appModel: AppModel
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    @AppStorage("jitters.theme") private var themeRaw = AppTheme.system.rawValue
    @AppStorage("jitters.haptics") private var hapticsEnabled = true
    @AppStorage("jitters.reminderOn") private var reminderOn = false
    @AppStorage("jitters.reminderHour") private var reminderHour = 15
    @AppStorage("jitters.reminderMinute") private var reminderMinute = 0

    @State private var showPaywall = false
    @State private var showDeleteConfirm = false
    @State private var restoreMessage: String?

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return "Jitters \(v)"
    }

    private var reminderTime: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(from: DateComponents(hour: reminderHour, minute: reminderMinute)) ?? Date()
            },
            set: { newValue in
                let c = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                reminderHour = c.hour ?? 15
                reminderMinute = c.minute ?? 0
                if reminderOn { Reminders.schedule(hour: reminderHour, minute: reminderMinute) }
            }
        )
    }

    /// Caffeine half-life slider binding (Pro). Reads/writes through the data layer so the gate
    /// can never be bypassed in the UI.
    private var halfLifeBinding: Binding<Double> {
        Binding(
            get: { appModel.effectiveHalfLife(isPro: store.isPro) },
            set: { appModel.setHalfLife($0) }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                proSection
                appearanceSection
                sensitivitySection
                reminderSection
                dataSection
                aboutSection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .tint(Color.jittersAccent)
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .alert("Delete all data?", isPresented: $showDeleteConfirm) {
                Button("Delete", role: .destructive) {
                    appModel.deleteAllData()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently erases your logged cups on this device. This can't be undone.")
            }
        }
    }

    @ViewBuilder
    private var proSection: some View {
        Section {
            if store.isPro {
                HStack {
                    Label("Jitters Pro", systemImage: "sparkles")
                    Spacer()
                    Text("Unlocked").foregroundStyle(.secondary)
                }
            } else {
                Button {
                    Haptics.tap(); showPaywall = true
                } label: {
                    HStack {
                        Label("Unlock Jitters Pro", systemImage: "sparkles")
                        Spacer()
                        Text(store.displayPrice).foregroundStyle(.secondary)
                    }
                }
                Button("Restore Purchase") {
                    Task {
                        await store.restore()
                        restoreMessage = store.isPro ? "Restored." : "No previous purchase found."
                    }
                }
                if let restoreMessage {
                    Text(restoreMessage).font(.footnote).foregroundStyle(.secondary)
                }
            }
        } footer: {
            if !store.isPro {
                Text("One-time purchase. Personalized caffeine sensitivity, per-drink amounts, and the afternoon cutoff reminder.")
            }
        }
    }

    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Theme", selection: $themeRaw) {
                ForEach(AppTheme.allCases) { Text($0.label).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
        }
    }

    /// Personalize caffeine sensitivity (Pro). A shorter half-life means caffeine clears faster, so
    /// the cutoff moves later; a longer one moves it earlier. Free users see the standard average.
    @ViewBuilder
    private var sensitivitySection: some View {
        Section {
            Toggle("Haptics", isOn: $hapticsEnabled)
            if store.isPro {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Caffeine sensitivity", systemImage: "person.fill.viewfinder")
                        Spacer()
                        Text("\(String(format: "%.1f", halfLifeBinding.wrappedValue))h half-life")
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: halfLifeBinding, in: 3...8, step: 0.5)
                        .accessibilityLabel("Caffeine half-life in hours")
                }
            } else {
                Button {
                    Haptics.tap(); showPaywall = true
                } label: {
                    HStack {
                        Label("Caffeine sensitivity", systemImage: "person.fill.viewfinder")
                        Spacer()
                        Text("Pro").foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Personalize")
        } footer: {
            Text(store.isPro
                 ? "How long caffeine lingers for you. Lower clears faster (later cutoff); higher lingers longer (earlier cutoff)."
                 : "Free uses an average 5-hour caffeine half-life. Pro tunes the cutoff to your own sensitivity.")
        }
    }

    /// Afternoon cutoff reminder (Pro): a nudge before your cutoff so you don't have that last cup.
    @ViewBuilder
    private var reminderSection: some View {
        Section {
            if store.isPro {
                Toggle("Afternoon cutoff reminder", isOn: $reminderOn)
                    .onChange(of: reminderOn) { _, on in
                        if on {
                            Task {
                                let granted = await Reminders.requestAuthorization()
                                if granted {
                                    Reminders.schedule(hour: reminderHour, minute: reminderMinute)
                                } else {
                                    reminderOn = false
                                }
                            }
                        } else {
                            Reminders.cancel()
                        }
                    }
                if reminderOn {
                    DatePicker("Remind me at", selection: reminderTime, displayedComponents: .hourAndMinute)
                }
            } else {
                Button {
                    Haptics.tap(); showPaywall = true
                } label: {
                    HStack {
                        Label("Afternoon cutoff reminder", systemImage: "bell.badge")
                        Spacer()
                        Text("Pro").foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Reminder")
        } footer: {
            Text("An optional once-a-day nudge near your caffeine cutoff. Notifications are only requested if you turn this on.")
        }
    }

    @ViewBuilder
    private var dataSection: some View {
        Section {
            Button("Delete all data", role: .destructive) { showDeleteConfirm = true }
        } footer: {
            Text("Erases your logged cups on this device. Jitters stores everything locally — nothing leaves your phone.")
        }
    }

    private var aboutSection: some View {
        Section {
            Link("Privacy Policy", destination: URL(string: "https://shimondeitel.github.io/jitters-site/privacy.html")!)
        } footer: {
            Text(version).frame(maxWidth: .infinity, alignment: .center).padding(.top, 4)
        }
    }
}
