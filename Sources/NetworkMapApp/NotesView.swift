import NetworkMapCore
import SwiftUI

/// "Worth a look": what stands out on this network, shown where a device's detail goes when none is picked.
/// Each finding is a slim row: a number, a few words, and a glimpse of the machines it is about. One opens
/// at a time. The open one lists its devices, and the desk lights those machines while the rest step back.
struct NotesView: View {
    let notes: [Note]
    /// The finding that is open, if any.
    @Binding var open: String?
    /// What to call each of a note's devices, so they can be told apart.
    let labels: ([String]) -> [(id: String, label: String)]
    /// The device behind an id, for its picture.
    let device: (String) -> Device?
    let pick: (String) -> Void
    /// The device whose row the pointer is over, so its machine can stir on the desk; nil when it is over none.
    let hover: (String?) -> Void
    /// Set when the silent devices' makers could be found with an admin-approved read.
    let findMakers: (() -> Void)?
    let findingMakers: Bool
    /// What the last admin-approved read came to, in a sentence.
    let makersFound: String?
    /// Whether the open finding lists every one of its devices, past the first few.
    @State private var showsAll = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How many devices an open finding lists before it offers the rest.
    private static let firstFew = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Worth a look", accent: true)
            Text(headline).font(.system(size: 22, weight: .semibold, design: .rounded)).padding(.bottom, 2)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(notes.enumerated()), id: \.element.id) { index, note in
                    if note.id == open {
                        lens(note).padding(.vertical, 6).transition(.opacity)
                    } else {
                        row(note)
                        if index < notes.count - 1, notes[index + 1].id != open {
                            Rectangle().fill(Theme.line.opacity(0.7)).frame(height: 1).padding(.horizontal, 8)
                        }
                    }
                }
            }
            if notes.contains(where: { !$0.allClear }) {
                Text("Open one to light up its devices on the desk.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
        }
        .onChange(of: open) { showsAll = false }
    }

    /// No count here: every row under it leads with a number of its own.
    private var headline: String { notes.isEmpty ? "Nothing stands out" : "What stands out" }

    private func toggle(_ note: Note) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { open = open == note.id ? nil : note.id }
    }

    /// A closed finding: its number, its few words, and up to three of its machines.
    @ViewBuilder private func row(_ note: Note) -> some View {
        let face = HStack(alignment: .center, spacing: 10) {
            Group {
                if note.allClear {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.good)
                } else {
                    Text("\(note.count)").font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
                }
            }
            .frame(width: 38, alignment: .leading)
            Text(note.caption)
                .font(.system(size: 14, weight: .medium))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            glimpse(note)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 10)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
        if note.allClear {
            face.help(note.hint).accessibilityElement(children: .combine).accessibilityLabel(note.title)
        } else {
            Button { toggle(note) } label: { face }
                .buttonStyle(LensRowStyle())
                .accessibilityLabel(note.title)
                .accessibilityHint("Opens it and lights its devices on the desk")
        }
    }

    /// Up to three of a finding's machines, overlapping like a hand of cards, and how many more there are.
    @ViewBuilder private func glimpse(_ note: Note) -> some View {
        let kinds: [(kind: DeviceKind, dimmed: Bool)] = note.devices.prefix(3).map { id in
            let found = device(id)
            return (found?.effectiveKind ?? .unknown, found?.lastReplyMs == nil)
        } + note.extras.prefix(max(0, 3 - note.devices.count)).map { _ in (.unknown, true) }
        let more = note.devices.count + note.extras.count - kinds.count
        HStack(spacing: 6) {
            HStack(spacing: -9) {
                ForEach(Array(kinds.enumerated()), id: \.offset) { _, item in
                    MachineIcon(kind: item.kind, size: 34, dimmed: item.dimmed)
                }
            }
            if more > 0 {
                Text("+\(more)").font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(Theme.muted)
            }
        }
        .accessibilityHidden(true)
    }

    /// The open finding: what it means in a line, then its devices, each with the fact that put it here.
    private func lens(_ note: Note) -> some View {
        let all = labels(note.devices)
        let shown = showsAll ? all : Array(all.prefix(Self.firstFew))
        return VStack(alignment: .leading, spacing: 8) {
            Button { toggle(note) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(note.count)")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.accent)
                    Text(note.caption)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(note.title)
            .accessibilityHint("Closes it")
            Text(note.hint)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .help(note.detail)
            VStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1) }
                    let found = device(item.id)
                    LensDevice(
                        kind: found?.effectiveKind ?? .unknown, dimmed: found?.lastReplyMs == nil, label: item.label,
                        tag: note.tags[item.id], hover: { hover($0 ? item.id : nil) }
                    ) { pick(item.id) }
                }
                // Something the finding is about that is not on the desk is listed as a stranger.
                ForEach(Array(note.extras.enumerated()), id: \.offset) { index, extra in
                    if index > 0 || !shown.isEmpty { Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1) }
                    LensDevice(kind: .unknown, dimmed: true, label: extra.label, tag: extra.tag, hover: nil, action: nil)
                }
            }
            if all.count > shown.count {
                Button("Show all \(all.count)") {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { showsAll = true }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.accent)
            }
            if note.topic == .silent { makers }
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line))
        .overlay(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 4, height: 34).padding(.top, 14)
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var makers: some View {
        if let findMakers {
            Button(findingMakers ? "Waiting for your password…" : "Find their makers…", action: findMakers)
                .buttonStyle(AccentButton(small: true))
                .disabled(findingMakers)
                .help(
                    "macOS hides each device's hardware address from apps, and that address says who made it. With your Mac "
                        + "password the app reads them once from this Mac. Nothing is installed and nothing is sent to any device.")
                .padding(.top, 2)
        }
        if let makersFound {
            Text(makersFound).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A closed finding lights faintly under the pointer.
private struct LensRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Hovered(pressed: configuration.isPressed) { configuration.label }
    }

    private struct Hovered<Label: View>: View {
        let pressed: Bool
        @ViewBuilder let label: () -> Label
        @State private var hovering = false

        var body: some View {
            label()
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.accent.opacity(pressed ? 0.14 : hovering ? 0.08 : 0)))
                .onHover { hovering = $0 }
        }
    }
}

/// One device in an open finding: its machine, its name, and the fact that put it there.
private struct LensDevice: View {
    let kind: DeviceKind
    let dimmed: Bool
    let label: String
    let tag: String?
    /// Told when the pointer comes over the row and when it leaves.
    let hover: ((Bool) -> Void)?
    /// Picks the device. Nil for something that is not on the desk.
    let action: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        if let action {
            Button(action: action) { face }
                .buttonStyle(.plain)
                .onHover {
                    hovering = $0
                    hover?($0)
                }
                .accessibilityLabel(tag.map { "\(label), \($0.replacingOccurrences(of: "\n", with: ", "))" } ?? label)
                .accessibilityHint("Shows this device")
        } else {
            face.accessibilityElement(children: .combine)
        }
    }

    private var face: some View {
        HStack(alignment: .center, spacing: 10) {
            MachineIcon(kind: kind, size: 34, dimmed: dimmed)
            Text(label)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(dimmed && action == nil ? Theme.muted : Theme.ink)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            if let tag {
                Text(tag)
                    .font(Theme.mono(11.5))
                    .foregroundStyle(Theme.accent)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.accent.opacity(hovering ? 0.1 : 0)))
        .contentShape(Rectangle())
    }
}
