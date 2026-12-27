import SwiftUI
import NetworkMapCore

struct DeviceDetailView: View {
    let model: ScanModel

    var body: some View {
        ScrollView {
            Group {
                if let device = model.selected {
                    DeviceDetail(device: device, model: model).id(device.id)
                } else {
                    NotesView(
                        notes: model.notes, open: Bindable(model).openNote, labels: { model.labels(for: $0) },
                        device: { model.device($0) }, pick: { model.selectedID = $0 }, hover: { model.hover($0) },
                        findMakers: model.canFindMakers ? { model.findMakers() } : nil,
                        findingMakers: model.findingMakers, makersFound: model.makersFound)
                    .onAppear { model.notesAppeared() }
                    .onDisappear { model.notesDisappeared() }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.panel)
    }
}

private struct DeviceDetail: View {
    let device: Device
    let model: ScanModel
    @State private var name: String
    @State private var brand: String
    /// The name, brand and "what it is" boxes stay out of the way until the pencil in the header is pressed.
    @State private var naming: Bool
    @FocusState private var nameFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(device: Device, model: ScanModel) {
        self.device = device
        self.model = model
        _name = State(initialValue: device.userName ?? "")
        _brand = State(initialValue: device.userMaker ?? "")
        _naming = State(initialValue: model.namingStartsOpen)
    }

    var body: some View {
        let summary = DeviceSummary(device, at: Date())
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(text: "Selected", accent: true)
                HStack(alignment: .center, spacing: 14) {
                    KindTile(kind: device.effectiveKind, size: 58, dimmed: device.lastReplyMs == nil)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(device.displayName)
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                            .lineLimit(2)
                        Text(summary.subtitle)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    namingButton
                    closeButton
                }
            }
            if naming { namingCard.transition(.opacity.combined(with: .move(edge: .top))) }
            // The app's own sentence until a writer has described the device, then the writer's.
            // A writer that only recognised what the device is gives no sentences: a guess is worded by the app.
            let told = model.tellings[device.id].flatMap { $0.sentences.isEmpty ? nil : $0 }
            VStack(alignment: .leading, spacing: 6) {
                Text(told?.sentences ?? summary.headline)
                    .font(.system(size: 15))
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                if let told {
                    Text("Written by \(told.writer) from what this device announces.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: told?.sentences)
            // All that is known of its maker is who made the radio inside: say so, whoever wrote the lines above.
            if let note = summary.radioNote {
                Text(note)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Circle()
                    .fill(device.lastReplyMs != nil ? Theme.good : Theme.muted.opacity(0.5))
                    .frame(width: 8, height: 8)
                Text(summary.status).font(.system(size: 13, weight: .medium))
            }
            HistoryView(history: DeviceHistory(for: device, in: model.presence, at: Date()))
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "What it offers")
                if summary.offers.isEmpty {
                    Text("Nothing you can use from here without its own app or account.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(summary.offers, id: \.self) { offer in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.accent)
                        if let start = offer.range(of: "http")?.lowerBound, let url = URL(string: String(offer[start...])) {
                            Link(offer, destination: url).font(.system(size: 13)).foregroundStyle(Theme.accent)
                        } else {
                            Text(offer).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            Button {
                withAnimation(.snappy(duration: 0.25)) { model.showTechnical.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(model.showTechnical ? "Hide technical details" : "Show technical details")
                    Image(systemName: model.showTechnical ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .bold))
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if model.showTechnical { technical(summary) }
            Text("Read-only. Nothing on this device was touched or changed.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.muted)
        }
    }

    private var namingButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { naming.toggle() }
        } label: {
            Image(systemName: "pencil")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(naming ? Theme.panel : Theme.muted)
                .frame(width: 28, height: 28)
                .background(Circle().fill(naming ? Theme.accent : Color.clear))
                .overlay(Circle().strokeBorder(naming ? Color.clear : Theme.line))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(naming ? "Done" : "Rename it, or say who made it and what it is")
        .accessibilityLabel(naming ? "Done renaming" : "Rename it, or say who made it and what it is")
    }

    /// Puts the device away. With nothing picked the details show what is worth a look.
    private var closeButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { model.selectedID = nil }
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.muted)
                .frame(width: 28, height: 28)
                .overlay(Circle().strokeBorder(Theme.line))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Close. The details go back to what is worth a look.")
        .accessibilityLabel("Close this device")
    }

    private var namingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Your name for it")
            HStack(spacing: 8) {
                box(device.deviceName ?? "Name this device", text: $name) { model.rename(device, to: name) }
                    .focused($nameFocused)
                if name != (device.userName ?? "") {
                    Button("Save") { model.rename(device, to: name) }.buttonStyle(AccentButton(small: true))
                }
            }
            HStack(spacing: 8) {
                Text("Brand").font(.system(size: 13))
                Spacer(minLength: 12)
                // Until the owner says otherwise the box shows the app's own reading, greyed.
                box(device.userMaker == nil ? device.maker ?? "Who made it" : "Who made it", text: $brand) {
                    model.setMaker(device, to: brand)
                }
                .frame(maxWidth: 190)
                .accessibilityLabel("Brand")
                if brand != (device.userMaker ?? "") {
                    Button("Save") { model.setMaker(device, to: brand) }.buttonStyle(AccentButton(small: true))
                }
            }
            HStack {
                Text("What it is").font(.system(size: 13))
                Spacer()
                Picker("What it is", selection: Binding(get: { device.userKind }, set: { model.setKind(device, to: $0) })) {
                    let reading = model.kindIsWritersGuess(device.id) ? "the model's guess" : "the app's reading"
                    Text(device.kind == .unknown ? "Not set" : "\(device.kind.noun.capitalisedFirst) (\(reading))").tag(DeviceKind?.none)
                    Divider()
                    ForEach(DeviceKind.choices, id: \.self) { kind in
                        Text(kind.noun.capitalisedFirst).tag(DeviceKind?.some(kind))
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            Text(model.remembersNames
                ? "What you set here stays on this Mac. Nothing is sent to the device."
                : "Nothing is sent to the device. This network can't be told apart from others, so what you set lasts until the app closes.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line))
        .onAppear { nameFocused = true }
        // The box keeps to what was saved, however it came to be saved.
        .onChange(of: device.userMaker) { _, said in brand = said ?? "" }
    }

    /// A text box of the card. Return saves it; Escape closes the card.
    private func box(_ placeholder: String, text: Binding<String>, save: @escaping () -> Void) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.paper))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.line))
            .onSubmit(save)
            .onExitCommand { withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { naming = false } }
    }

    private func technical(_ summary: DeviceSummary) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 0) {
                ForEach(summary.facts) { fact in
                    HStack(alignment: .top, spacing: 10) {
                        Text(fact.label).foregroundStyle(Theme.muted).frame(width: 118, alignment: .leading)
                        Text(fact.value).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(Theme.mono(11.5))
                    .padding(.vertical, 6)
                    Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: "How we know")
                if let guess = model.tellings[device.id], model.kindIsWritersGuess(device.id) {
                    // Where a guess came from is said in so many words: the model's, and from which of the device's words.
                    Text("\(guess.writer) recognised it\(guess.because.map { " from “\($0)”" } ?? " from its name"). That is a guess: set what it is above if it is wrong.")
                        .font(.system(size: 13))
                        .fixedSize(horizontal: false, vertical: true)
                } else if summary.because.isEmpty {
                    Text("Nothing it has said tells the app what it is.").font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
                ForEach(summary.because, id: \.self) { reason in
                    Text(reason).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: "Everything it said")
                LazyVStack(alignment: .leading, spacing: 3) {
                    if summary.said.isEmpty { Text("> it has said nothing").foregroundStyle(Theme.screenText) }
                    ForEach(Array(summary.said.enumerated()), id: \.offset) { _, line in
                        Text(readout(line)).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .font(Theme.mono(11))
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.screen))
            }
        }
        .transition(.opacity)
    }

    private func readout(_ line: DeviceSummary.Line) -> AttributedString {
        var label = AttributedString(line.label + "  ")
        label.foregroundColor = Theme.screenText.opacity(0.6)
        var value = AttributedString(line.value)
        value.foregroundColor = Theme.screenText
        return label + value
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
