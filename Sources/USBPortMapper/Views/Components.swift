import SwiftUI
import USBMapCore

// MARK: - Colori coerenti per tipo di presa / bus

extension ConnectorType {
    var color: Color {
        switch self {
        case .usb2TypeA:     return .blue
        case .usb3TypeA:     return .teal
        case .typeCSwitch:   return .purple
        case .typeCNoSwitch: return .indigo
        case .internal:      return .gray
        }
    }
}

extension PortBus {
    var color: Color {
        switch self {
        case .usb2: return .blue
        case .usb3: return .teal
        case .unknown: return .secondary
        }
    }
    var shortTitle: String {
        switch self {
        case .usb2: return "HS · 2.0"
        case .usb3: return "SS · 3.x"
        case .unknown: return "?"
        }
    }
}

extension ValidationIssue.Severity {
    var symbol: String {
        switch self {
        case .error: return "xmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }
    var color: Color {
        switch self {
        case .error: return .red
        case .warning: return .orange
        case .info: return .blue
        }
    }
}

// MARK: - Badge

/// Badge showing the assigned connector type or excluded status.
struct ConnectorBadge: View {
    let type: ConnectorType?
    var compact = false

    var body: some View {
        let color = type?.color ?? .secondary
        HStack(spacing: 4) {
            Image(systemName: type?.symbol ?? "nosign")
            if !compact { Text(type?.title ?? L("Esclusa")) }
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 7).padding(.vertical, 3)
        .foregroundStyle(type == nil ? Color.secondary : color)
        .background(Capsule().fill(color.opacity(type == nil ? 0.08 : 0.16)))
        .help(type?.help ?? L("Porta esclusa: non verrà inserita nel kext."))
    }
}

struct BusBadge: View {
    let bus: PortBus
    var body: some View {
        Text(bus.shortTitle)
            .font(.caption2.monospaced().weight(.semibold))
            .padding(.horizontal, 5).padding(.vertical, 2)
            .foregroundStyle(bus.color)
            .overlay(Capsule().stroke(bus.color.opacity(0.6), lineWidth: 1))
            .help(bus == .usb2
                  ? L("Porta High‑Speed (USB 2.0). Ogni presa USB 3 ha anche una porta HS companion.")
                  : L("Porta SuperSpeed (USB 3.x). Si attiva solo con dispositivi USB 3."))
    }
}

/// Indicators for USB 2 and USB 3 test coverage.
struct TestedBadges: View {
    let port: USBPort
    var body: some View {
        HStack(spacing: 3) {
            mark("2.0", ok: port.seenSpeeds.contains { !$0.isSuperSpeed })
            mark("3.x", ok: port.seenSpeeds.contains { $0.isSuperSpeed })
        }
        .help(L("Velocità viste su questa porta durante i test"))
    }
    private func mark(_ t: String, ok: Bool) -> some View {
        Label(t, systemImage: ok ? "checkmark.circle.fill" : "circle.dashed")
            .labelStyle(.titleAndIcon)
            .font(.caption2)
            .foregroundStyle(ok ? Color.green : Color.secondary.opacity(0.6))
    }
}

/// Live status indicator.
struct LiveDot: View {
    let active: Bool
    var body: some View {
        Circle()
            .fill(active ? Color.green : Color.secondary.opacity(0.25))
            .frame(width: 9, height: 9)
            .shadow(color: active ? .green.opacity(0.8) : .clear, radius: 4)
            .help(active ? L("Dispositivo collegato ora") : L("Nessun dispositivo collegato"))
    }
}

// MARK: - Indicatore del limite di 15 porte

struct LimitGauge: View {
    let count: Int
    var limit = USBLimits.maxPortsPerController

    private var color: Color {
        count > limit ? .red : (count >= limit - 1 ? .orange : .green)
    }

    var body: some View {
        HStack(spacing: 8) {
            Gauge(value: Double(min(count, limit + 5)), in: 0...Double(limit + 5)) {
                EmptyView()
            }
            .gaugeStyle(.accessoryLinearCapacity)
            .tint(color)
            .frame(width: 140)
            Text("\(count)/\(limit)")
                .font(.callout.monospacedDigit().weight(.bold))
                .foregroundStyle(color)
            if count > limit {
                Label(L("Oltre il limite"), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(.red)
            }
        }
        .help(L("macOS gestisce al massimo %@ porte attive per controller. Ogni porta HS e SS conta come una.", limit))
    }
}

// MARK: - Riquadro generico

struct Card<Content: View>: View {
    let title: String
    var symbol: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).foregroundStyle(.secondary) }
                Text(title).font(.headline)
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.15)))
    }
}

struct StatusRow: View {
    enum State { case ok, warning, error, info }
    let state: State
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
    private var icon: String {
        switch state {
        case .ok: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        case .info: return "info.circle.fill"
        }
    }
    private var color: Color {
        switch state {
        case .ok: return .green
        case .warning: return .orange
        case .error: return .red
        case .info: return .blue
        }
    }
}

/// Menu for assigning a connector type or excluding the port.
struct ConnectorMenu: View {
    @EnvironmentObject var model: AppModel
    let port: USBPort

    var body: some View {
        Menu {
            ForEach(ConnectorType.allCases) { t in
                Button {
                    model.setConnector(t, for: port.id)
                } label: {
                    Label("\(t.title)  (\(t.shortCode))", systemImage: port.connector == t ? "checkmark" : t.symbol)
                }
                .help(t.help)
            }
            Divider()
            Button(role: .destructive) { model.setConnector(nil, for: port.id) } label: {
                Label(L("Escludi / disabilita"), systemImage: port.connector == nil ? "checkmark" : "nosign")
            }
        } label: {
            ConnectorBadge(type: port.connector)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}
