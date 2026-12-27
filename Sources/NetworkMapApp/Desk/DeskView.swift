import SwiftUI
import NetworkMapCore

/// The desk: every device as a machine on its maker's tray, moving as the network does. Pick one by clicking it.
struct DeskView: View {
    let model: ScanModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Nothing is redrawn while none of the app's windows can be seen.
    @State private var visible = true
    /// While something is moving the desk is drawn at the display's rate; at rest, 15 times a second for the idle flicker.
    @State private var busy = true
    @State private var hovered: String?
    /// Where the pointer last was, so that when the desk rearranges under a still pointer the right machine is under it.
    @State private var pointer: CGPoint?
    /// The desk's size before it last changed, so the drawing eases to its new scale instead of jumping.
    @State private var from: Extent?
    @State private var resized = Date.distantPast
    /// Where the camera was before a button moved it, so the desk eases to its new place.
    @State private var cameraFrom: DeskCamera?
    @State private var cameraMoved = Date.distantPast
    /// How far the pinch and the drag under way had got when they last moved the desk.
    @State private var pinched = 1.0
    @State private var dragged = CGSize.zero
    @State private var dragging = false
    /// How many quarter turns the twist under way has already given the desk.
    @State private var twisted = 0

    /// How long the desk takes to ease to where a button sent it.
    private static let glide = 0.28

    private struct Extent: Equatable {
        var width, depth, top: Double

        init(_ scene: DeskScene) {
            width = scene.width
            depth = scene.depth
            top = scene.top
        }

        func towards(_ other: Extent, _ amount: Double) -> Extent {
            var result = self
            result.width += (other.width - width) * amount
            result.depth += (other.depth - depth) * amount
            result.top += (other.top - top) * amount
            return result
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let scene = model.deskScene
            let stage = model.stage
            let extent = Extent(scene)
            let palette = scheme == .dark ? DeskPalette.dark : DeskPalette.light
            let names = Dictionary(model.rows.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            let camera = model.camera
            let until = max(stage.busyUntil, resized.addingTimeInterval(DeskTiming.move), cameraMoved.addingTimeInterval(Self.glide))
            // With Reduce Motion there is no idle flicker, so a desk at rest is not redrawn at all.
            TimelineView(.animation(minimumInterval: busy ? nil : 1.0 / 15, paused: !visible || (reduceMotion && !busy))) { timeline in
                let now = timeline.date
                // The slab eases to its new size along with the trays on it.
                let drawn = shown(extent, at: now)
                // A turn of the desk under way: everything is shown part of the way round, about the middle of the desk as drawn.
                let swing = stage.swing(at: now, reduceMotion: reduceMotion)
                let middle = (x: drawn.width / 2, y: drawn.depth / 2)
                let fit = shown(camera, at: now).applied(
                    to: swing.map { fitting($0, drawn, in: proxy.size) } ?? fitting(drawn, in: proxy.size),
                    width: proxy.size.width, height: proxy.size.height)
                Canvas { context, _ in
                    #if DEBUG
                    let began = CACurrentMediaTime()
                    defer { FrameTimes.shared.add(CACurrentMediaTime() - began) }
                    #endif
                    var looks = stage.tracks.map { MachineLook($0.pose(at: now, reduceMotion: reduceMotion), id: $0.id) }
                    if let swing { looks = swung(looks, by: swing, about: middle) }
                    let trays = stage.trays.map { $0.pose(at: now, reduceMotion: reduceMotion) }
                    DeskRenderer.draw(
                        width: drawn.width, depth: drawn.depth, trays: trays, looks: looks, names: names, fit: fit,
                        palette: palette, swing: swing, middle: middle, viewWidth: proxy.size.width, in: &context)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { location in
                model.selectedID = scene.spot(at: placed(extent, in: proxy.size).desk(DeskPoint(location.x, location.y)))?.id
            }
            // A drag moves the desk once it has been brought closer; a pinch brings it closer about the fingers.
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        let step = CGSize(width: value.translation.width - dragged.width, height: value.translation.height - dragged.height)
                        dragged = value.translation
                        dragging = model.camera.zoom > 1
                        model.moveCamera(glide: false) {
                            $0.pan(x: step.width, y: step.height, width: proxy.size.width, height: proxy.size.height)
                        }
                    }
                    .onEnded { _ in
                        dragged = .zero
                        dragging = false
                    }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        let step = value.magnification / pinched
                        pinched = value.magnification
                        model.moveCamera(glide: false) {
                            $0.zoom(
                                by: step, at: DeskPoint(value.startLocation.x, value.startLocation.y), width: proxy.size.width,
                                height: proxy.size.height)
                        }
                    }
                    .onEnded { _ in pinched = 1 }
            )
            // A twist of two fingers turns the desk a quarter turn once it is plainly a twist, and again each quarter after.
            .simultaneousGesture(
                RotateGesture(minimumAngleDelta: .degrees(12))
                    .onChanged { value in
                        let degrees = value.rotation.degrees
                        let quarters = Int((degrees + (degrees < 0 ? -60 : 60)) / 90)
                        guard quarters != twisted else { return }
                        // Fingers going clockwise turn the desk clockwise.
                        let step = twisted - quarters
                        twisted = quarters
                        model.moveCamera(glide: true) { $0.turn(by: step) }
                    }
                    .onEnded { _ in twisted = 0 }
            )
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    pointer = location
                    hovered = scene.spot(at: placed(extent, in: proxy.size).desk(DeskPoint(location.x, location.y)))?.id
                case .ended:
                    pointer = nil
                    hovered = nil
                }
            }
            .onChange(of: scene) { _, scene in
                hovered = pointer.flatMap { scene.spot(at: placed(Extent(scene), in: proxy.size).desk(DeskPoint($0.x, $0.y)))?.id }
            }
            .onChange(of: camera) { old, camera in
                let now = Date()
                cameraFrom = model.cameraGlides && !reduceMotion ? shown(old, at: now) : nil
                cameraMoved = now
                hovered = pointer.flatMap { scene.spot(at: placed(extent, in: proxy.size).desk(DeskPoint($0.x, $0.y)))?.id }
            }
            // Picking a machine, here or in the list, brings the desk in on it a little. Picking another
            // glides across to that one, and letting go puts the desk back where it was.
            .onChange(of: model.selectedID, initial: true) { _, id in
                if let id {
                    guard let point = whereDrawn(id, in: proxy.size) else { return }
                    model.focusDesk(on: point, width: proxy.size.width, height: proxy.size.height)
                } else {
                    model.focusDesk(on: nil, width: proxy.size.width, height: proxy.size.height)
                }
            }
            // A turn or a new size moves the picked machine in the view, so the desk follows it.
            .onChange(of: camera.turns) { _, _ in follow(in: proxy.size) }
            .onChange(of: proxy.size) { _, size in follow(in: size) }
            .pointerStyle(dragging ? .grabActive : hovered != nil ? .link : camera.zoom > 1 ? .grabIdle : .default)
            .overlay(alignment: .bottomTrailing) {
                DeskControls(model: model, size: proxy.size)
                    .padding(.trailing, 28)
                    .padding(.bottom, 6)
            }
            .onChange(of: hovered) { _, id in model.hover(id) }
            .onChange(of: extent) { old, _ in
                let now = Date()
                from = reduceMotion ? nil : shown(old, at: now)
                resized = now
            }
            .task(id: until) {
                let wait = until.timeIntervalSinceNow
                busy = wait > 0
                guard wait > 0 else { return }
                try? await Task.sleep(for: .seconds(wait + 0.05))
                if !Task.isCancelled { busy = false }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeOcclusionStateNotification)) { _ in
            visible = NSApp.occlusionState.contains(.visible)
        }
        .accessibilityElement()
        .accessibilityLabel("The desk: \(model.deskCount) devices drawn as machines on trays by maker. The list below has the same devices.")
    }

    /// Where the middle of a machine is drawn in a view this size when the whole desk shows.
    private func whereDrawn(_ id: String, in size: CGSize) -> DeskPoint? {
        let scene = model.deskScene
        guard size.width > 0, size.height > 0, let spot = scene.spots.first(where: { $0.id == id }) else { return nil }
        let box = spot.bounds
        return fitting(Extent(scene), in: size).point(Iso.point(box.x + box.w / 2, box.y + box.d / 2, box.z + box.h / 2))
    }

    private func follow(in size: CGSize) {
        guard let id = model.selectedID, let point = whereDrawn(id, in: size) else { return }
        model.followDesk(to: point, width: size.width, height: size.height)
    }

    /// The size the desk is drawn at right now: on its way from the old size to the new one.
    private func shown(_ target: Extent, at now: Date) -> Extent {
        guard let from else { return target }
        let progress = now.timeIntervalSince(resized) / DeskTiming.move
        guard progress < 1 else { return target }
        let left = 1 - max(progress, 0)
        return from.towards(target, 1 - left * left * left)
    }

    private func fitting(_ extent: Extent, in size: CGSize) -> DeskFit {
        DeskFit.fitting(deskWidth: extent.width, deskDepth: extent.depth, deskTop: extent.top, width: size.width, height: size.height)
    }

    /// The fit for a desk part of the way round a turn: the slab's corners reach further than at rest.
    private func fitting(_ swing: DeskSwing, _ extent: Extent, in size: CGSize) -> DeskFit {
        let w = 2 * swing.centreX, d = 2 * swing.centreY
        let corners = [(0.0, 0.0), (w, 0.0), (w, d), (0.0, d)].map {
            swing.point($0.0, $0.1, aboutX: extent.width / 2, y: extent.depth / 2)
        }
        let across = corners.map { ($0.x - $0.y) * 0.866 }, down = corners.map { ($0.x + $0.y) * 0.5 }
        return DeskFit.fitting(
            left: across.min() ?? 0, right: across.max() ?? 1, top: (down.min() ?? 0) + extent.top - 10,
            bottom: (down.max() ?? 1) + DeskLayout.slab, width: size.width, height: size.height)
    }

    /// The machines where they are part of the way round a turn, back to front as they stand right now.
    private func swung(_ looks: [MachineLook], by swing: DeskSwing, about middle: (x: Double, y: Double)) -> [MachineLook] {
        looks.map { look -> (look: MachineLook, depth: Double) in
            let shape = MachineShape.of(look.kind, facing: look.facing)
            let place = swing.place(x: look.x, y: look.y, width: shape.width, depth: shape.depth, aboutX: middle.x, y: middle.y)
            var moved = look
            moved.x = place.x
            moved.y = place.y
            return (moved, place.x + place.y + (shape.width + shape.depth) / 2)
        }
        .sorted { $0.depth < $1.depth }
        .map(\.look)
    }

    /// Where the desk will be once it has settled, with the camera on it: what a click or the pointer is over.
    private func placed(_ extent: Extent, in size: CGSize) -> DeskFit {
        model.camera.applied(to: fitting(extent, in: size), width: size.width, height: size.height)
    }

    /// The camera as drawn right now: on its way from where it was to where a button sent it.
    private func shown(_ target: DeskCamera, at now: Date) -> DeskCamera {
        guard let cameraFrom else { return target }
        let progress = now.timeIntervalSince(cameraMoved) / Self.glide
        guard progress < 1 else { return target }
        let left = 1 - max(progress, 0)
        return cameraFrom.towards(target, 1 - left * left * left)
    }
}

/// The small buttons on the desk: closer, further, and back to the whole desk.
struct DeskControls: View {
    let model: ScanModel
    let size: CGSize

    var body: some View {
        let camera = model.camera
        HStack(spacing: 8) {
            if !camera.isHome {
                Button("Reset view") { model.moveCamera(glide: true) { $0.goHome() } }
                    .buttonStyle(DeskButton(wide: true))
                    .keyboardShortcut("0", modifiers: .command)
                    .help("Show the whole desk again, the way it started")
                    .transition(.opacity)
            }
            HStack(spacing: 0) {
                Button { model.moveCamera(glide: true) { $0.turn(by: 1) } } label: { Image(systemName: "rotate.left") }
                    .buttonStyle(DeskButton())
                    .keyboardShortcut("[", modifiers: .command)
                    .help("Turn the desk a quarter turn to the left")
                    .accessibilityLabel("Turn the desk left")
                Rectangle().fill(Theme.line).frame(width: 1, height: 16)
                Button { model.moveCamera(glide: true) { $0.turn(by: -1) } } label: { Image(systemName: "rotate.right") }
                    .buttonStyle(DeskButton())
                    .keyboardShortcut("]", modifiers: .command)
                    .help("Turn the desk a quarter turn to the right. You can also twist with two fingers.")
                    .accessibilityLabel("Turn the desk right")
            }
            .background(Capsule().fill(Theme.card))
            .overlay(Capsule().strokeBorder(Theme.line))
            HStack(spacing: 0) {
                Button { zoom(by: 1 / 1.5) } label: { Image(systemName: "minus") }
                    .buttonStyle(DeskButton())
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(camera.zoom <= 1)
                    .help("Move back")
                    .accessibilityLabel("Zoom out")
                Rectangle().fill(Theme.line).frame(width: 1, height: 16)
                Button { zoom(by: 1.5) } label: { Image(systemName: "plus") }
                    .buttonStyle(DeskButton())
                    .keyboardShortcut("=", modifiers: .command)
                    .disabled(camera.zoom >= DeskCamera.closest)
                    .help("Move closer. You can also pinch, and drag to move around.")
                    .accessibilityLabel("Zoom in")
            }
            .background(Capsule().fill(Theme.card))
            .overlay(Capsule().strokeBorder(Theme.line))
        }
        .animation(.snappy(duration: 0.2), value: camera.isHome)
    }

    private func zoom(by factor: Double) {
        model.moveCamera(glide: true) {
            $0.zoom(by: factor, at: DeskPoint(size.width / 2, size.height / 2), width: size.width, height: size.height)
        }
    }
}

private struct DeskButton: ButtonStyle {
    var wide = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .bold, design: wide ? .monospaced : .default))
            .foregroundStyle(Theme.ink.opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.3))
            .padding(.horizontal, wide ? 10 : 0)
            .frame(minWidth: 30, minHeight: 26)
            .background { if wide { Capsule().fill(Theme.card).overlay(Capsule().strokeBorder(Theme.line)) } }
            .contentShape(Rectangle())
    }
}

/// One machine, small, for a list row or the detail header.
struct MachineIcon: View {
    let kind: DeviceKind
    var size: CGFloat = 34
    var dimmed = false
    var facing = 0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = scheme == .dark ? DeskPalette.dark : DeskPalette.light
        Canvas { context, size in
            DeskRenderer.drawAlone(kind, facing: facing, lit: dimmed ? 0 : 1, in: &context, size: size, palette: palette)
        }
        .frame(width: size, height: size)
        .opacity(dimmed ? 0.6 : 1)
        .accessibilityHidden(true)
    }
}
