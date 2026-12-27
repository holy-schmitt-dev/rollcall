import NetworkMapCore
import SwiftUI

/// Settings › Descriptions: which model, if any, puts devices into words.
struct DescriptionsSettings: View {
    private enum Kind { case apple, server, none }

    let model: ScanModel
    @State private var selection = Kind.apple
    @State private var address = ""
    @State private var found: [String] = []
    @State private var picked = ""
    @State private var problem: String?
    @State private var checking = false
    /// The address the list of models came from. Only a checked address is ever chosen: what is typed
    /// in the field afterwards is not, until it has been checked too.
    @State private var checked: String?

    var body: some View {
        SettingsPage(
            eyebrow: "Descriptions", title: "Who puts each device into words",
            blurb: "A model on this Mac can describe a device from what it announces, and recognise one the "
                + "app's own rules do not know. A model's guess is always shown as a guess."
        ) {
            SettingsChoice(title: "Apple's on-device model", detail: AppleModelStatus.current.sentence, on: selection == Kind.apple) {
                select(.apple)
            }
            SettingsChoice(
                title: "Another local model", detail: "A model server on this Mac or this network, such as Ollama or LM Studio.",
                on: selection == Kind.server
            ) {
                select(.server)
            } extra: {
                serverFields
            }
            SettingsChoice(title: "None", detail: "Descriptions come from the app's own wording.", on: selection == Kind.none) {
                select(.none)
            }
            SettingsFootnote(text: "Nothing is sent off this Mac or this network.")
        }
        .onAppear {
            showSaved()
            // Apple's model may have been switched on since launch, or the chosen server started.
            model.recheckWriter()
            #if DEBUG
            if let asked = DebugCapture.settingsAddress {
                selection = .server
                address = asked
                check()
            }
            #endif
        }
    }

    private var serverFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("localhost:11434", text: $address)
                    .textFieldStyle(.plain)
                    .font(Theme.mono(13))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Theme.paper))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.line))
                    .onSubmit(check)
                    .accessibilityLabel("Model server address")
                    .onChange(of: address) { _, typed in
                        // Another address is another server: its models are not known until it is checked.
                        guard let checked, typed != checked else { return }
                        self.checked = nil
                        found = []
                        picked = ""
                    }
                Button(checking ? "Checking…" : "Check", action: check)
                    .disabled(checking || address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let problem {
                Text(problem).font(.system(size: 12)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
            if !found.isEmpty {
                Picker("Model", selection: $picked) {
                    Text("Choose a model").tag("")
                    ForEach(found, id: \.self) { Text($0).tag($0) }
                }
                .frame(maxWidth: 320, alignment: .leading)
                .onChange(of: picked) { _, name in
                    if !name.isEmpty, let checked { model.choose(.server(address: checked, model: name)) }
                }
            }
            if checked == nil, model.serverIsElsewhere {
                Text("This server was chosen on another network, so it is not used here. Check it again to use it on this one.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if picked.isEmpty {
                Text("Until a model is picked here, descriptions keep coming from \(inUse).")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// What is writing descriptions now, for the line under an unfinished server choice.
    private var inUse: String {
        switch model.writerChoice {
        case .apple: "Apple's on-device model"
        case .server(_, let name): name
        case .none: "the app's own wording"
        }
    }

    private func select(_ kind: Kind) {
        selection = kind
        switch kind {
        case .apple: model.choose(.apple)
        case .none: model.choose(.none)
        // A server is only in use once a model has been picked from the list a check of it gave.
        case .server: if !picked.isEmpty, let checked { model.choose(.server(address: checked, model: picked)) }
        }
    }

    private func showSaved() {
        switch model.writerChoice {
        case .apple:
            selection = .apple
        case .none:
            selection = .none
        case .server(let saved, let name):
            selection = .server
            address = saved
            found = [name]
            picked = name
        }
    }

    private func check() {
        let typed = address
        func refuse(_ why: String) {
            problem = why
            found = []
            picked = ""
            checked = nil
        }
        guard let server = ModelServerAddress(typed), server.isWithin(model.subnet) else {
            return refuse("That is not an address on this Mac or on the network it is on now.")
        }
        // A server on another machine is tied to this network, so the app has to be able to know it again.
        guard server.isOnThisMac || model.remembersNames else {
            return refuse("A model server on another machine is only used on a network the app can recognise again, and this one does not name itself. One on this Mac works anywhere.")
        }
        checking = true
        problem = nil
        Task {
            let models = await ModelServer.models(at: server)
            checking = false
            guard let models else { return refuse("Nothing answered like a model server at that address.") }
            if models.isEmpty { problem = "A model server answered, but it has no models." }
            found = models
            checked = typed
            if models.contains(picked) {
                // The same model at a server just checked: chosen again, here.
                model.choose(.server(address: typed, model: picked))
            } else {
                picked = ""
            }
        }
    }
}
