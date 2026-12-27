import AppKit
import SwiftUI
import NetworkMapCore

/// The canvas colours: cream paper, navy ink, one purple accent, a green readout on a dark screen.
enum Theme {
    static let paper = Color.dynamic(0xF6F2E8, 0x151329)
    static let panel = Color.dynamic(0xEFE6D2, 0x1E1B3A)
    static let card = Color.dynamic(0xFFFFFF, 0x2A2650)
    static let ink = Color.dynamic(0x1E1B3A, 0xF6EBD8)
    static let muted = Color.dynamic(0x57534A, 0xB7AE98)
    static let line = Color.dynamic(0xCABFA6, 0x403B66)
    static let accent = Color.dynamic(0x5B3FD9, 0xA493FF)
    static let good = Color.dynamic(0x2F9E5F, 0x2BD98C)
    static let tile = Color(hex: 0xF6EBD8)
    static let tileShade = Color(hex: 0xD3BE98)
    static let tileInk = Color(hex: 0x1E1B3A)
    static let screen = Color(hex: 0x20201C)
    static let screenText = Color(hex: 0x2BD98C)

    static func label(_ size: CGFloat = 11) -> Font { .system(size: size, weight: .semibold, design: .monospaced) }
    static func mono(_ size: CGFloat = 12) -> Font { .system(size: size, design: .monospaced) }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255, opacity: 1)
    }

    /// One colour for the light appearance and one for the dark.
    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

extension String {
    var capitalisedFirst: String { prefix(1).uppercased() + dropFirst() }
}

extension DeviceKind {
    var symbol: String {
        switch self {
        case .router: "wifi.router"
        case .camera: "web.camera"
        case .doorbell: "bell"
        case .chime: "bell.and.waves.left.and.right"
        case .plug: "powerplug"
        case .bulb: "lightbulb"
        case .oven: "oven"
        case .fridge: "refrigerator"
        case .dishwasher: "dishwasher"
        case .television: "tv"
        case .setTopBox: "tv.and.mediabox"
        case .laptop: "laptopcomputer"
        case .tablet: "ipad"
        case .phone: "iphone"
        case .thermostat: "thermometer.medium"
        case .garage: "door.garage.closed"
        case .sensor: "sensor"
        case .printer: "printer"
        case .speaker: "hifispeaker"
        case .console: "gamecontroller"
        case .desktop: "desktopcomputer"
        case .storage: "externaldrive"
        case .watch: "applewatch"
        case .hub: "house"
        case .display: "display"
        case .vacuum: "fan"
        case .litterBox: "cat"
        case .petFeeder: "pawprint"
        case .laundry: "washer"
        case .lightSwitch: "lightswitch.on"
        case .unknown: "questionmark"
        }
    }
}

/// A cream tile with an ink outline, in the materials of the desk machines on the canvas.
struct KindTile: View {
    let kind: DeviceKind
    var size: CGFloat = 34
    var dimmed = false

    var body: some View {
        MachineIcon(kind: kind, size: size, dimmed: dimmed)
    }
}

struct AccentButton: ButtonStyle {
    var small = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: small ? 12 : 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, small ? 10 : 14)
            .padding(.vertical, small ? 6 : 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x5B3FD9)))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct SectionLabel: View {
    let text: String
    var accent = false

    var body: some View {
        Text(text.uppercased())
            .font(Theme.label())
            .tracking(1.5)
            .foregroundStyle(accent ? Theme.accent : Theme.muted)
    }
}
