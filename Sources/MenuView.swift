import SwiftUI

struct BudShape: Shape {
    var mirrored = false
    func path(in rect: CGRect) -> Path { Path(Glyph.bud(in: rect, mirrored: mirrored, flipped: true)) }
}

struct CaseShape: Shape {
    func path(in rect: CGRect) -> Path { Path(Glyph.chargingCase(in: rect, flipped: true)) }
}

/// The breakdown shown at the top of the menu.
struct MenuView: View {
    @ObservedObject var monitor: BudsMonitor
    @ObservedObject var noise: NoiseController
    let width: CGFloat

    init(monitor: BudsMonitor, width: CGFloat = 300) {
        self.monitor = monitor
        self.width = width
        noise = monitor.noise
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            HStack(spacing: 8) {
                Tile(title: "Left", slot: monitor.left, caption: budCaption(monitor.left, other: monitor.right)) {
                    BudShape().aspectRatio(Glyph.budAspect, contentMode: .fit)
                }
                Tile(title: "Right", slot: monitor.right, caption: budCaption(monitor.right, other: monitor.left)) {
                    BudShape(mirrored: true).aspectRatio(Glyph.budAspect, contentMode: .fit)
                }
                Tile(title: "Case", slot: monitor.charger, caption: caseCaption) {
                    CaseShape().fill(style: FillStyle(eoFill: true))
                        .aspectRatio(Glyph.caseAspect, contentMode: .fit)
                        .padding(.vertical, 3)
                }
            }
            if let model = noise.model {
                NoiseSwitch(modes: model.modes, current: noise.current, enabled: monitor.connected) {
                    noise.select($0)
                }
            }
            Text(footer)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: width)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(monitor.deviceName).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Spacer()
            if monitor.connecting {
                ProgressView().controlSize(.mini)
                Text("Connecting").font(.caption).foregroundStyle(.secondary)
            } else if monitor.canConnect {
                Button("Connect") { monitor.connect() }
                    .controlSize(.small)
            } else {
                Circle()
                    .fill(monitor.connected ? Color.green : Color.secondary.opacity(0.5))
                    .frame(width: 7, height: 7)
                Text(monitor.connected ? "Connected" : "Not connected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func budCaption(_ slot: Slot, other: Slot) -> String {
        if slot.live { return slot.charging ? "Charging" : "Connected" }
        guard let seen = slot.seen else { return monitor.connected && other.live ? "In case" : "No reading" }
        let age = Self.age(seen, now: monitor.now)
        return monitor.connected && other.live ? "In case · \(age.replacingOccurrences(of: " ago", with: ""))" : age
    }

    private var caseCaption: String {
        let slot = monitor.charger
        if slot.live { return slot.charging ? "Charging" : "Lid open" }
        if let seen = slot.seen { return Self.age(seen, now: monitor.now) }
        return "No reading"
    }

    private var footer: String {
        if monitor.bluetoothDenied {
            return "Bluetooth access is off. Allow it in System Settings › Privacy & Security › Bluetooth."
        }
        if !monitor.connected { return "Showing the last known levels. Connect the earbuds to update." }
        if monitor.scanning, !monitor.live { return "Reading…" }
        if [monitor.left, monitor.right, monitor.charger].allSatisfy({ $0.level == nil }) {
            return "No battery reading yet. This works with earbuds that broadcast their battery over Google Fast Pair."
        }
        var parts: [String] = []
        if let lastRead = monitor.lastRead { parts.append("Updated \(Self.age(lastRead, now: monitor.now))") }
        parts.append(monitor.live
            ? "Live while open"
            : "Checks every \(Int(BudsMonitor.refreshInterval / 60)) min")
        if !monitor.charger.live { parts.append("Open the case with a bud inside to read it") }
        return parts.joined(separator: " · ")
    }

    static func age(_ date: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 { return "just now" }
        if seconds < 3600 { return "\(seconds / 60)m ago" }
        if seconds < 86400 { return "\(seconds / 3600)h ago" }
        return "\(seconds / 86400)d ago"
    }
}

private struct Tile<Icon: View>: View {
    let title: String
    let slot: Slot
    let caption: String
    @ViewBuilder var icon: Icon

    var body: some View {
        VStack(spacing: 5) {
            icon
                .frame(height: 34)
                .foregroundStyle(slot.live ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            HStack(spacing: 2) {
                if slot.charging {
                    Image(systemName: "bolt.fill").font(.system(size: 10)).foregroundStyle(.green)
                }
                Text(slot.level.map { "\($0)%" } ?? "–")
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(slot.live ? .primary : .secondary)
            }
            LevelBar(level: slot.level, live: slot.live)
            Text(title).font(.caption).fontWeight(.medium)
            Text(caption)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(height: 13)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
    }
}

private struct LevelBar: View {
    let level: Int?
    let live: Bool

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                if let level {
                    Capsule().fill(color(level)).frame(width: max(4, proxy.size.width * CGFloat(level) / 100))
                }
            }
        }
        .frame(width: 52, height: 4)
    }

    private func color(_ level: Int) -> Color {
        guard live else { return Color.secondary.opacity(0.6) }
        if level < 20 { return .red }
        if level < 40 { return .orange }
        return .green
    }
}

/// One segment per noise control mode the earbuds have.
private struct NoiseSwitch: View {
    let modes: [NoiseMode]
    let current: String?
    let enabled: Bool
    let select: (NoiseMode) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(modes) { mode in
                let selected = mode.id == current
                Button {
                    select(mode)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: mode.symbol).font(.system(size: 14))
                        Text(mode.title).font(.system(size: 10.5, weight: .medium)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(selected ? Color.accentColor : Color.clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }
}
