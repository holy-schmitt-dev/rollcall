import AppKit
import SwiftUI
import NetworkMapCore

struct NoNetworkView: View {
    var body: some View {
        Notice(
            kind: .router, title: "Not on a network",
            text: "Join a Wi-Fi or wired network and the devices on it appear here.")
    }
}

struct BlockedView: View {
    var body: some View {
        Notice(
            kind: .unknown, title: "macOS is blocking the view",
            text: "Roll Call needs permission to see devices on your local network. Turn it on for Roll Call in System Settings, under Privacy & Security, Local Network. The list fills in by itself once it's on.",
            action: "Open Local Network settings"
        ) {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") {
                NSWorkspace.shared.open(url)
            }
        }
    }
}

private struct Notice: View {
    let kind: DeviceKind
    let title: String
    let text: String
    var action: String?
    var perform: () -> Void = {}

    var body: some View {
        VStack(spacing: 16) {
            KindTile(kind: kind, size: 72)
            Text(title).font(.system(size: 24, weight: .semibold, design: .rounded))
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 440)
            if let action {
                Button(action, action: perform).buttonStyle(AccentButton())
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
