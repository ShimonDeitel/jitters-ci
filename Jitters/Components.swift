import SwiftUI

/// The hero card on Home: your caffeine cutoff time, big and clear, with a one-line reason.
struct CutoffCard: View {
    let cutoff: Date
    let bedtime: Date
    let pastCutoff: Bool

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: pastCutoff ? "moon.zzz.fill" : "cup.and.saucer.fill")
                    .font(.subheadline.weight(.semibold))
                Text(pastCutoff ? "Caffeine cutoff passed" : "Last caffeine by")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(pastCutoff ? .secondary : Color.jittersAccent)

            Text(TimeLabel.clock(cutoff))
                .font(.system(size: 54, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .minimumScaleFactor(0.6)
                .lineLimit(1)

            Text(pastCutoff
                 ? "It's past your cutoff. A cup now may still be lingering at bedtime (\(TimeLabel.clock(bedtime)))."
                 : "Stop here so caffeine has faded by bedtime (\(TimeLabel.clock(bedtime))).")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(Color.jittersCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(pastCutoff
            ? "Caffeine cutoff passed. Last caffeine should have been by \(TimeLabel.clock(cutoff))."
            : "Last caffeine by \(TimeLabel.clock(cutoff)).")
    }
}

/// A small "X mg in your system now" gauge.
struct NowGauge: View {
    let mgNow: Double
    let mgAtBed: Double

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.jittersAccent)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Int(mgNow.rounded())) mg in your system")
                    .font(.headline)
                Text(mgAtBed < 1
                     ? "Essentially clear by bedtime."
                     : "About \(Int(mgAtBed.rounded())) mg left at bedtime.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
        .background(Color.jittersCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(Int(mgNow.rounded())) milligrams of caffeine in your system now")
    }
}

/// A selectable drink chip; shows a small lock when the drink is Pro and the user isn't.
struct DrinkChip: View {
    let drink: Drink
    let selected: Bool
    let locked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: drink.symbol).font(.system(size: 13, weight: .semibold))
                    Text(drink.name).font(.subheadline.weight(.semibold))
                    if locked {
                        Image(systemName: "lock.fill").font(.system(size: 10, weight: .bold))
                    }
                }
                Text("\(drink.milligrams) mg")
                    .font(.caption2)
                    .foregroundStyle(selected ? .white.opacity(0.85) : .secondary)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(minWidth: 92)
            .background(
                selected ? Color.jittersAccent : Color.jittersCard,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .foregroundStyle(selected ? .white : .primary)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("drink-\(drink.id)")
        .accessibilityLabel("\(drink.name), \(drink.milligrams) milligrams\(locked ? ", locked" : "")")
    }
}

/// A single logged cup row in today's list. Tapping the trash removes it.
struct LogRow: View {
    let log: CaffeineLog
    let mgNow: Double           // how much of THIS cup is still in the body now
    let onDelete: () -> Void

    private var symbol: String { Drink.byID(log.drinkID)?.symbol ?? "cup.and.saucer.fill" }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.jittersAccent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(log.drinkName).font(.body.weight(.medium))
                Text("\(TimeLabel.clock(log.date)) · \(log.milligrams) mg")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text("\(Int(mgNow.rounded())) mg left")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.jittersField, in: Capsule())
            Button(action: onDelete) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(log.drinkName) logged at \(TimeLabel.clock(log.date))")
        }
        .padding(14)
        .background(Color.jittersCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// A small labelled metric tile.
struct MetricTile: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(Color.jittersAccent)
                .minimumScaleFactor(0.6).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .background(Color.jittersCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// A lightweight "caffeine fades" line chart drawn from the engine's decay curve. No Charts
/// dependency — a plain shape, so it renders the same on every iOS 17 device.
struct FadeChart: View {
    let points: [(date: Date, mg: Double)]
    var height: CGFloat = 120

    private var maxMg: Double { max(1, points.map { $0.mg }.max() ?? 1) }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                // Filled area under the curve.
                path(in: CGSize(width: w, height: h), closed: true)
                    .fill(Color.jittersAccent.opacity(0.12))
                // The curve itself.
                path(in: CGSize(width: w, height: h), closed: false)
                    .stroke(Color.jittersAccent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(height: height)
        .accessibilityLabel("Caffeine fading over the day")
    }

    private func point(_ i: Int, in size: CGSize) -> CGPoint {
        guard points.count > 1 else { return CGPoint(x: 0, y: size.height) }
        let x = size.width * CGFloat(i) / CGFloat(points.count - 1)
        let y = size.height * (1 - CGFloat(points[i].mg / maxMg))
        return CGPoint(x: x, y: y)
    }

    private func path(in size: CGSize, closed: Bool) -> Path {
        var p = Path()
        guard points.count > 1 else { return p }
        p.move(to: point(0, in: size))
        for i in 1..<points.count { p.addLine(to: point(i, in: size)) }
        if closed {
            p.addLine(to: CGPoint(x: size.width, y: size.height))
            p.addLine(to: CGPoint(x: 0, y: size.height))
            p.closeSubpath()
        }
        return p
    }
}
