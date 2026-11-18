import SwiftUI
import WidgetKit

struct RemoteWidgetView: View {
    let entry: RemoteWidgetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var isDark: Bool { colorScheme == .dark }
    private var isFullColor: Bool { renderingMode == .fullColor }
    private var shell: Color { isDark ? Color(red: 0.10, green: 0.10, blue: 0.11) : Color(red: 0.93, green: 0.94, blue: 0.95) }
    private var key: Color { isFullColor ? (isDark ? Color(white: 0.19) : .white) : .primary.opacity(0.15) }
    private var rim: Color { .primary.opacity(isDark ? 0.09 : 0.10) }
    private var accent: Color { isDark ? Color(red: 1, green: 0.56, blue: 0.32) : Color(red: 0.70, green: 0.25, blue: 0.08) }
    private var isConfirmingOff: Bool { entry.feedback == .confirmOff }

    var body: some View {
        Group {
            if let name = entry.name {
                switch family {
                case .systemSmall: small
                default: medium(name)
                }
            } else {
                setup
            }
        }
        .containerBackground(for: .widget) { shell }
    }

    // MARK: Medium — status and power · direction pad · volume rocker

    private func medium(_ name: String) -> some View {
        GeometryReader { proxy in
            let inset: CGFloat = 12, gap: CGFloat = 10
            let height = proxy.size.height - inset * 2
            let rocker = (height * 0.36).rounded()
            let row = min(50, ((height - 44) / 2).rounded(.down))
            HStack(spacing: gap) {
                VStack(spacing: 6) {
                    header(name)
                    powerKey(cornerRadius: 14)
                        .frame(height: row)
                    HStack(spacing: 6) {
                        shortcut(.home, icon: "house", label: "Home")
                        shortcut(.back, icon: "arrow.uturn.backward", label: "Back")
                    }
                    .frame(height: row)
                }
                .frame(maxWidth: .infinity)
                directionPad(size: height)
                volumeRocker
                    .frame(width: rocker, height: height)
            }
            .padding(inset)
        }
    }

    private func header(_ name: String) -> some View {
        Link(destination: RemoteWidget.appURL) {
            VStack(alignment: .leading, spacing: 1) {
                // A notice replaces the name so it can wrap without crowding the keys below.
                if entry.feedback == nil {
                    Text(name)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .privacySensitive()
                    Text(status)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(status)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .invalidatableContent()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
        .accessibilityHint("Opens the TV remote")
    }

    private var volumeRocker: some View {
        VStack(spacing: 0) {
            control(.volumeUp, label: "Volume up") { symbol("plus", size: 17) }
            hairline
            control(.mute, label: "Mute") { symbol("speaker.slash", size: 14).foregroundStyle(.secondary) }
            hairline
            control(.volumeDown, label: "Volume down") { symbol("minus", size: 17) }
        }
        .background { Capsule().fill(key) }
        .overlay { Capsule().strokeBorder(rim, lineWidth: 1) }
    }

    private var hairline: some View {
        Rectangle()
            .fill(rim)
            .frame(height: 1)
            .padding(.horizontal, 10)
    }

    // MARK: Small — direction pad with power, back and volume in the corners

    private var small: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let corner = (side * 0.20).rounded()
            let inset = (side * 0.03).rounded()
            let near = inset + corner / 2, far = side - near
            // The dial sits slightly high so Home fits between Back and Volume down,
            // while still clearing the top corner keys.
            let dial = (side * 0.68).rounded()
            ZStack {
                Group {
                    if entry.feedback == nil {
                        directionPad(size: dial)
                    } else {
                        statusDial(size: dial)
                    }
                }
                .position(x: side / 2, y: (side * 0.405).rounded())
                cornerKey(.home, icon: "house", label: "Home", size: corner)
                    .position(x: side / 2, y: far)
                cornerKey(.power, icon: "power", label: "Power", size: corner)
                    .position(x: near, y: near)
                cornerKey(.volumeUp, icon: "speaker.plus", label: "Volume up", size: corner)
                    .position(x: far, y: near)
                cornerKey(.back, icon: "arrow.uturn.backward", label: "Back", size: corner)
                    .position(x: near, y: far)
                cornerKey(.volumeDown, icon: "speaker.minus", label: "Volume down", size: corner)
                    .position(x: far, y: far)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func cornerKey(_ button: WidgetRemoteButton, icon: String, label: LocalizedStringKey, size: CGFloat) -> some View {
        if button == .power {
            powerKey(cornerRadius: size / 2)
                .frame(width: size, height: size)
        } else {
            control(button, label: label) {
                symbol(icon, size: size * 0.38)
                    .background(key, in: Circle())
                    .overlay { Circle().strokeBorder(rim, lineWidth: 1) }
            }
            .frame(width: size, height: size)
        }
    }

    private func statusDial(size: CGFloat) -> some View {
        Link(destination: RemoteWidget.appURL) {
            VStack(spacing: 4) {
                Image(systemName: isConfirmingOff ? "power" : "tv")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(accent)
                    .widgetAccentable()
                    .accessibilityHidden(true)
                Text(isConfirmingOff ? "Press again to turn off" : status)
                    .font(.system(size: 11, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                    .invalidatableContent()
            }
            .padding(size * 0.17)
            .frame(width: size, height: size)
            .background(key, in: Circle())
            .overlay { Circle().strokeBorder(rim, lineWidth: 1) }
            .contentShape(Circle())
        }
        .foregroundStyle(.primary)
    }

    // MARK: Shared keys

    private func powerKey(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return control(.power, label: isConfirmingOff ? "Confirm power off" : "Power") {
            symbol("power", size: 17)
                .foregroundStyle(isConfirmingOff && isFullColor ? Color.white : accent)
                .background(isConfirmingOff ? accent : accent.opacity(isDark ? 0.16 : 0.11), in: shape)
                .widgetAccentable()
        }
    }

    private func directionPad(size: CGFloat) -> some View {
        let cell = size / 3
        return ZStack {
            Circle().fill(key)
            Circle().strokeBorder(rim, lineWidth: 1)
            VStack(spacing: 0) {
                arrow(.up, "chevron.up", "Up", size: cell)
                HStack(spacing: 0) {
                    arrow(.left, "chevron.left", "Left", size: cell)
                    control(.ok, label: "OK") {
                        Text("OK")
                            .font(.system(size: max(11, cell * 0.27), weight: .bold, design: .rounded))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background {
                                Circle().fill(.primary.opacity(isDark ? 0.13 : 0.07)).padding(2)
                            }
                            .contentShape(Circle())
                    }
                    .frame(width: cell, height: cell)
                    arrow(.right, "chevron.right", "Right", size: cell)
                }
                arrow(.down, "chevron.down", "Down", size: cell)
            }
        }
        .frame(width: size, height: size)
    }

    private func arrow(_ button: WidgetRemoteButton, _ icon: String, _ label: LocalizedStringKey, size: CGFloat) -> some View {
        control(button, label: label) { symbol(icon, size: max(13, size * 0.32)) }
            .frame(width: size, height: size)
    }

    private func shortcut(_ button: WidgetRemoteButton, icon: String, label: LocalizedStringKey) -> some View {
        control(button, label: label) {
            symbol(icon, size: 15)
                .background(key, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(rim, lineWidth: 1) }
        }
    }

    private func symbol(_ name: String, size: CGFloat) -> some View {
        Image(systemName: name)
            .font(.system(size: size, weight: .semibold))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private func control<Content: View>(
        _ button: WidgetRemoteButton, label: LocalizedStringKey, @ViewBuilder content: () -> Content
    ) -> some View {
        if let revision = entry.revision {
            Button(intent: WidgetRemoteIntent(button, revision: revision), label: content)
                .buttonStyle(.plain)
                .accessibilityLabel(Text(label))
        } else {
            content()
                .accessibilityHidden(true)
        }
    }

    // MARK: Not paired

    @ViewBuilder
    private var setup: some View {
        Link(destination: RemoteWidget.appURL) {
            Group {
                if family == .systemSmall {
                    VStack(alignment: .leading, spacing: 0) {
                        setupIcon
                        Spacer(minLength: 8)
                        Text("Connect a TV")
                            .font(.headline)
                        Text("Open Remote to pair your LG TV.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                } else {
                    HStack(spacing: 14) {
                        setupIcon
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Connect a TV")
                                .font(.headline)
                            Text("Open Remote to pair or reconnect your LG TV.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
            }
            .multilineTextAlignment(.leading)
        }
        .foregroundStyle(.primary)
    }

    private var setupIcon: some View {
        Image(systemName: "tv")
            .font(.system(size: 24, weight: .medium))
            .frame(width: 50, height: 50)
            .foregroundStyle(accent)
            .background(key, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .widgetAccentable()
            .accessibilityHidden(true)
    }

    private var status: LocalizedStringKey {
        switch entry.feedback {
        case .wakeSent: "Wake sent"
        case .waking: "Waiting for TV"
        case .confirmOff: "Press power again to turn off"
        case .offSent: "Power-off sent"
        case .missingWakeInfo: "Open app to set up wake"
        case .wakeFailed: "Couldn’t send wake"
        case .reconnect: "Open app to reconnect"
        case .pairAgain: "Open app to pair again"
        case nil: "Tap to open remote"
        }
    }
}
