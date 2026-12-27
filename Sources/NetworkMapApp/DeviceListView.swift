import SwiftUI
import NetworkMapCore

struct RootView: View {
    let model: ScanModel
    /// The details beside the desk can be put away, and their edge dragged. Both are remembered.
    @AppStorage("detailHidden") private var detailHidden = false
    @AppStorage("detailWidth") private var detailWidth = 0.0

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 940
            Group {
                switch model.state {
                case .noNetwork:
                    NoNetworkView()
                case .blocked:
                    BlockedView()
                case .listening, .lookingClosely:
                    if wide {
                        HStack(spacing: 0) {
                            DeviceListView(model: model, compact: false, stacked: false)
                            if !detailHidden {
                                DeviceDetailView(model: model)
                                    .frame(width: PanelLayout.width(window: proxy.size.width, chosen: detailWidth))
                                    .overlay(alignment: .leading) {
                                        PanelEdge(width: $detailWidth)
                                            .gesture(
                                                DragGesture(minimumDistance: 1, coordinateSpace: .named("window")).onChanged { drag in
                                                    detailWidth = PanelLayout.width(
                                                        window: proxy.size.width, chosen: max(1, proxy.size.width - drag.location.x))
                                                })
                                    }
                                    .transition(.move(edge: .trailing))
                            }
                        }
                    } else {
                        VStack(spacing: 0) {
                            DeviceListView(model: model, compact: proxy.size.width < 700, stacked: true)
                            if !detailHidden, model.selected != nil || (model.showsNotes && !model.notes.isEmpty) {
                                Rectangle().fill(Theme.line).frame(height: 1)
                                DeviceDetailView(model: model)
                                    .frame(height: proxy.size.height * 0.46)
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .coordinateSpace(name: "window")
        }
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
    }
}

/// The left edge of the details. Drag it to make them wider or narrower; double-click to put it back.
private struct PanelEdge: View {
    @Binding var width: Double
    @State private var hovering = false

    var body: some View {
        ZStack(alignment: .leading) {
            Rectangle().fill(Theme.line).frame(width: 1)
            Capsule().fill(hovering ? Theme.accent : Theme.line).frame(width: 5, height: 44).offset(x: -2)
        }
        .frame(width: 12, alignment: .leading)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .pointerStyle(.columnResize)
        .simultaneousGesture(TapGesture(count: 2).onEnded { width = 0 })
        .help("Drag to resize the details. Double-click to reset.")
        .accessibilityElement()
        .accessibilityLabel("Edge of the details")
        .accessibilityAdjustableAction { direction in
            let now = width > 0 ? width : 400
            switch direction {
            case .increment: width = now + 40
            case .decrement: width = max(PanelLayout.least, now - 40)
            @unknown default: break
            }
        }
    }
}

/// What is left of the list when it is put away: a bar under the desk that brings it back.
private struct ListBar: View {
    static let height: CGFloat = 38
    let title: String
    let count: Int
    let show: () -> Void

    var body: some View {
        Button(action: show) {
            HStack(spacing: 8) {
                SectionLabel(text: title)
                Text("\(count)").font(Theme.mono(10.5)).foregroundStyle(Theme.muted)
                Spacer(minLength: 8)
                Image(systemName: "chevron.up")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.muted)
                    .frame(width: 24, height: 18)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show the device list (⌥⌘L)")
        .accessibilityLabel("Show the device list, \(count) devices")
    }
}

/// The header's two buttons that show or hide the list and the details. Each is lit while its part shows.
private struct PaneButton: ButtonStyle {
    let on: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle((on ? Theme.accent : Theme.muted).opacity(configuration.isPressed ? 0.6 : 1))
            .frame(minWidth: 34, minHeight: 29)
            .contentShape(Rectangle())
    }
}

private enum Columns {
    static let brand: CGFloat = 130
    static let address: CGFloat = 128
    static let answers: CGFloat = 104
    static let says: CGFloat = 150
}

/// The bar between the desk and the list. Drag it to give one more room; double-click to put it back.
private struct SplitHandle: View {
    static let height: CGFloat = 14
    @Binding var share: Double
    @State private var hovering = false

    var body: some View {
        ZStack {
            Rectangle().fill(Theme.line.opacity(hovering ? 0.9 : 0.5)).frame(height: 1)
            Capsule().fill(hovering ? Theme.accent : Theme.line).frame(width: 44, height: 5)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .pointerStyle(.rowResize)
        .simultaneousGesture(TapGesture(count: 2).onEnded { share = SplitLayout.usualShare })
        .help("Drag to resize the desk and the list. Double-click to reset.")
        .accessibilityElement()
        .accessibilityLabel("Divider between the desk and the list")
        .accessibilityValue("Desk takes \(Int((share * 100).rounded())) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: share = min(share + 0.05, 0.95)
            case .decrement: share = max(share - 0.05, 0.05)
            @unknown default: break
            }
        }
    }
}

struct DeviceListView: View {
    let model: ScanModel
    let compact: Bool
    /// In a narrow window the details sit under the list instead of beside it.
    let stacked: Bool
    /// The list under the desk and the details can each be put away, to leave just the desk. Both are remembered.
    @AppStorage("listHidden") private var listHidden = false
    @AppStorage("detailHidden") private var detailHidden = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openSettings) private var openSettings

    /// The desk's share of the room under the header. The divider sets it, and it is remembered.
    @AppStorage("deskShare") private var share = SplitLayout.usualShare

    /// The height of the list's own heading: its title, the column heads and the rule under them.
    private static let listHead: CGFloat = 56

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 28)
                .padding(.top, 24)
                .padding(.bottom, 14)
            BrandFilter(model: model)
                .padding(.bottom, 4)
            // Everything under the header is shared between the desk and the list. The desk grows with the
            // window, the divider moves the line between them, and only the list scrolls.
            GeometryReader { below in
                let room = below.size.height - SplitHandle.height - Self.listHead
                VStack(alignment: .leading, spacing: 0) {
                    // With the list put away the desk has the whole room, down to a bar that brings the list back.
                    DeskView(model: model)
                        .frame(height: listHidden
                            ? max(0, below.size.height - ListBar.height) : SplitLayout.deskHeight(room: room, share: share))
                    if listHidden {
                        ListBar(title: model.showsAway ? "Away" : "Here now", count: model.sortedRows.count) {
                            withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { listHidden = false }
                        }
                    } else {
                        SplitHandle(share: $share)
                            .gesture(
                                DragGesture(minimumDistance: 1, coordinateSpace: .named("split")).onChanged { drag in
                                    share = SplitLayout.share(forDesk: drag.location.y - SplitHandle.height / 2, room: room)
                                })
                        list
                    }
                }
            }
            .coordinateSpace(name: "split")
        }
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand { direction in
            switch direction {
            case .down: model.moveSelection(by: 1)
            case .up: model.moveSelection(by: -1)
            default: break
            }
        }
        // Escape puts the picked device away.
        .onExitCommand { model.selectedID = nil }
    }

    /// The list's heading and its rows. Only the rows scroll.
    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    SectionLabel(text: model.showsAway ? "Away" : "Here now")
                    Spacer(minLength: 8)
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { listHidden = true }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.muted)
                            .frame(width: 24, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Hide the device list (⌥⌘L)")
                    .accessibilityLabel("Hide the device list")
                }
                .padding(.horizontal, 28)
                Spacer(minLength: 0)
                heads
                    .padding(.horizontal, 28)
                    .padding(.bottom, 8)
                Rectangle().fill(Theme.line).frame(height: 1)
            }
            .frame(height: Self.listHead)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(model.sortedRows) { row in
                            Button {
                                model.selectedID = row.id
                            } label: {
                                DeviceRowView(row: row, selected: row.id == model.selectedID, compact: compact)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                // A device picked on the desk, or with the arrow keys, is brought into view in the list.
                .onChange(of: model.selectedID) { _, picked in
                    guard let picked else { return }
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { reader.scrollTo(picked) }
                }
            }
        }
    }

    /// Hide the list, the details, or both, to leave just the desk.
    private var paneButtons: some View {
        HStack(spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { listHidden.toggle() }
            } label: {
                Image(systemName: "list.bullet")
            }
            .buttonStyle(PaneButton(on: !listHidden))
            .keyboardShortcut("l", modifiers: [.command, .option])
            .help(listHidden ? "Show the device list (⌥⌘L)" : "Hide the device list (⌥⌘L)")
            .accessibilityLabel(listHidden ? "Show the device list" : "Hide the device list")
            Rectangle().fill(Theme.line).frame(width: 1, height: 16)
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { detailHidden.toggle() }
            } label: {
                Image(systemName: "sidebar.right")
            }
            .buttonStyle(PaneButton(on: !detailHidden))
            .keyboardShortcut("i", modifiers: [.command, .option])
            .help(detailHidden ? "Show the details (⌥⌘I)" : "Hide the details (⌥⌘I)")
            .accessibilityLabel(detailHidden ? "Show the details" : "Hide the details")
        }
        .background(Capsule().fill(Theme.card))
        .overlay(Capsule().strokeBorder(Theme.line))
    }

    /// The way into Settings from the window itself; ⌘, and the app menu lead there too.
    private var settingsButton: some View {
        Button {
            openSettings()
        } label: {
            Image(systemName: "gearshape")
        }
        .buttonStyle(PaneButton(on: false))
        .background(Capsule().fill(Theme.card))
        .overlay(Capsule().strokeBorder(Theme.line))
        .help("Settings (⌘,)")
        .accessibilityLabel("Settings")
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Roll Call", accent: true)
                Text(model.isMine ? "On your network" : "On this network")
                    .font(.system(size: compact ? 24 : 32, weight: .semibold, design: .rounded))
                Text(model.summaryLine)
                    .font(.system(size: 14))
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.notes.isEmpty {
                    // The way back to the notes: they show in the details whenever no device is picked.
                    let up = !detailHidden && model.selected == nil && (!stacked || model.showsNotes)
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) {
                            if stacked, !detailHidden { model.toggleNotes() } else { model.showNotes() }
                            detailHidden = false
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text("WORTH A LOOK").font(Theme.label(10.5)).tracking(1)
                            Text("\(model.notes.count)").font(Theme.mono(10.5)).opacity(0.75)
                        }
                        .foregroundStyle(up ? Color.white : Theme.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(up ? Theme.accent : Color.clear))
                        .overlay(Capsule().strokeBorder(Theme.accent.opacity(up ? 0 : 0.6)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(up ? (stacked ? "Put these away" : "These are showing in the details") : "Show what is worth a look")
                    .accessibilityLabel(
                        up ? (stacked ? "Hide what is worth a look" : "What is worth a look is showing")
                            : "Show the \(model.notes.count) things worth a look")
                }
            }
            Spacer(minLength: 12)
            let controls = compact ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            controls {
                LivePill(model: model)
                HStack(spacing: 8) {
                    paneButtons
                    settingsButton
                }
            }
        }
    }

    private var heads: some View {
        HStack(spacing: 12) {
            head("Device", .name).frame(maxWidth: .infinity, alignment: .leading)
            if !compact { head("Brand", .brand).frame(width: Columns.brand, alignment: .leading) }
            head("Address", .address).frame(width: Columns.address, alignment: .leading)
            head(model.showsAway ? "Away for" : "Answers in", .reply).frame(width: Columns.answers, alignment: .leading)
            if !compact { head("Says", .says).frame(width: Columns.says, alignment: .leading) }
        }
        .padding(.horizontal, 12)
    }

    private func head(_ title: String, _ key: ScanModel.SortKey) -> some View {
        Button {
            model.sort(by: key)
        } label: {
            HStack(spacing: 4) {
                Text(title.uppercased()).font(Theme.label(10.5)).tracking(1)
                if model.sortKey == key {
                    Image(systemName: model.ascending ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .bold))
                }
            }
            .foregroundStyle(model.sortKey == key ? Theme.ink : Theme.muted)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sort by \(title)")
    }
}

/// All, then one button per tray with its count. Picking one makes its machines stand out and filters the list.
/// Last, set a little apart, the devices that are away: picking it brings them up in place of who is here.
private struct BrandFilter: View {
    let model: ScanModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("ALL", model.roster.here.count, nil)
                ForEach(model.deskScene.trays.filter { $0.count > 0 }) { tray in
                    chip(tray.title, tray.count, tray.id)
                }
                let away = model.roster.away.count
                if away > 0 || model.showsAway {
                    Rectangle().fill(Theme.line).frame(width: 1, height: 16).padding(.horizontal, 4)
                    awayChip(away)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 2)
        }
    }

    /// Dashed while it is off, like a day the app has nothing for: these devices are not here.
    private func awayChip(_ count: Int) -> some View {
        let on = model.showsAway
        return Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { model.showsAway.toggle() }
        } label: {
            HStack(spacing: 6) {
                Text("AWAY").font(Theme.label(10.5)).tracking(1)
                Text("\(count)").font(Theme.mono(10.5)).opacity(0.75)
            }
            .foregroundStyle(on ? Color.white : Theme.muted)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(on ? Color(hex: 0x5B3FD9) : Color.clear))
            .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.muted.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(on ? "Back to the devices that are here" : "Devices that were here and have not been heard from for half an hour or more")
        .accessibilityLabel(on ? "Showing the \(count) devices that are away" : "Show the \(count) devices that are away")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func chip(_ title: String, _ count: Int, _ tray: String?) -> some View {
        let on = model.filter == tray && !model.showsAway
        return Button {
            model.showsAway = false
            model.filter = tray
        } label: {
            HStack(spacing: 6) {
                Text(title).font(Theme.label(10.5)).tracking(1)
                Text("\(count)").font(Theme.mono(10.5)).opacity(0.75)
            }
            .foregroundStyle(on ? Color.white : Theme.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(on ? Color(hex: 0x5B3FD9) : Theme.card))
            .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.line))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tray == nil ? "Show all \(count) devices" : "Show the \(count) on the \(title.capitalized) tray")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct DeviceRowView: View {
    let row: DeviceRow
    let selected: Bool
    let compact: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                KindTile(kind: row.kind, size: 34, dimmed: !row.isAnswering)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                    Text(row.kind == .unknown ? "Hasn't said what it is" : row.kind.noun.capitalisedFirst)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !compact {
                Text(row.brand)
                    .font(.system(size: 13))
                    .foregroundStyle(row.brand == "Unknown" ? Theme.muted : Theme.ink)
                    .lineLimit(1)
                    .frame(width: Columns.brand, alignment: .leading)
            }
            Text(row.address).font(Theme.mono(12)).frame(width: Columns.address, alignment: .leading)
            HStack(spacing: 6) {
                Circle()
                    .fill(row.isAnswering ? Theme.good : .clear)
                    .overlay(Circle().strokeBorder(row.isAnswering ? .clear : Theme.muted, lineWidth: 1))
                    .frame(width: 7, height: 7)
                Text(row.answersIn).font(Theme.mono(12)).foregroundStyle(row.isAnswering ? Theme.ink : Theme.muted)
                    .accessibilityLabel(row.isAway ? "Away for \(row.answersIn)" : row.answersIn)
            }
            .frame(width: Columns.answers, alignment: .leading)
            if !compact {
                Text(row.says)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .frame(width: Columns.says, alignment: .leading)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9).fill(selected ? Theme.accent.opacity(0.14) : hovering ? Theme.panel : .clear))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? Theme.accent : .clear, lineWidth: 1))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct LivePill: View {
    let model: ScanModel
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if model.canBeMine {
                // The badge is also where the owner says this network is theirs.
                Menu {
                    Toggle("This is my network", isOn: Binding(get: { model.isMine }, set: { model.setMine($0) }))
                } label: {
                    badge(menu: true)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Say whether this network is yours")
            } else {
                badge(menu: false)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true }
        }
    }

    private func badge(menu: Bool) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Theme.good)
                .frame(width: 8, height: 8)
                .overlay(
                    Circle()
                        .stroke(Theme.good.opacity(0.6), lineWidth: 2)
                        .scaleEffect(pulse ? 2.6 : 1)
                        .opacity(pulse ? 0 : 1))
            Text("LIVE").font(Theme.label()).tracking(1.2)
            Text(status)
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
            if menu {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Theme.muted)
            }
        }
        .fixedSize()
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Capsule().fill(Theme.card))
        .overlay(Capsule().strokeBorder(Theme.line))
        .contentShape(Capsule())
    }

    /// The app always looks closely. For its first moments on a network it is still finding out which one it is.
    private var status: String { model.state == .lookingClosely ? "Looking closely" : "Starting up" }
}

