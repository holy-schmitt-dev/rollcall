import SwiftUI
import NetworkMapCore

/// How one machine is drawn at one instant.
struct MachineLook: Sendable {
    var id: String
    var kind: DeviceKind
    var x: Double
    var y: Double
    /// Raised off its tray, in desk units.
    var lift = 0.0
    var opacity = 1.0
    /// 0 when the device is not answering, 1 when it is.
    var lit = 1.0
    /// 1 at rest; above 1 while an answer flashes.
    var glow = 1.0
    /// 1 at rest; towards 0 as the machine turns into another.
    var squash = 1.0
    /// How much of the selection plate is drawn, 0 to 1.
    var plate = 0.0
    /// 1 when the brand filter has picked other machines and this one steps back.
    var hush = 0.0
    /// How far its name tag has popped, 0 to 1.
    var tag = 0.0
    /// Idle: what its screen gains or loses, and how bright its small lights are.
    var flicker = 0.0
    var breath = 1.0
    /// The side it shows: how many quarter turns it has gone round with the desk.
    var facing = 0
}

extension MachineLook {
    init(_ pose: MachinePose, id: String) {
        self.init(id: id, kind: pose.shownKind, x: pose.x, y: pose.y)
        facing = pose.facing
        lift = pose.lift
        opacity = pose.opacity
        lit = min(pose.glow, 1)
        glow = max(pose.glow, 1)
        squash = pose.squash
        plate = pose.plate
        hush = pose.dim
        tag = pose.tag
        flicker = pose.flicker
        breath = pose.breath
    }
}

/// A machine's parts as ready-made outlines, built once per kind.
struct MachinePaths: Sendable {
    enum Role: Sendable {
        case silhouette(DeskMaterial)
        case top(DeskMaterial), left(DeskMaterial), right(DeskMaterial)
        case outline
        case mark(Mark.Paint)
    }

    var pieces: [(path: Path, role: Role)] = []

    /// Every machine from each of its four sides.
    private static let sides: [[DeviceKind: MachinePaths]] = (0...3).map { facing in
        var table: [DeviceKind: MachinePaths] = [:]
        for kind in DeviceKind.choices + [.unknown] { table[kind] = MachinePaths(MachineShape.of(kind, facing: facing)) }
        return table
    }

    static func of(_ kind: DeviceKind, facing: Int = 0) -> MachinePaths? {
        sides[((facing % 4) + 4) % 4][kind]
    }

    init(_ shape: MachineShape) {
        for part in shape.parts {
            switch part {
            case .box(let box): add(box)
            case .mark(let face): add(face)
            }
        }
    }

    init(boxes: [Cuboid]) {
        for box in boxes { add(box) }
    }

    static func polygon(_ points: [DeskPoint]) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.x, y: $0.y) })
        path.closeSubpath()
        return path
    }

    private mutating func add(_ box: Cuboid) {
        // The silhouette goes down first so no hairline of the ground shows between the faces.
        pieces.append((Self.polygon(box.outline), .silhouette(box.material)))
        pieces.append((Self.polygon(box.top), .top(box.material)))
        pieces.append((Self.polygon(box.left), .left(box.material)))
        pieces.append((Self.polygon(box.right), .right(box.material)))
        if box.outlined { pieces.append((Self.polygon(box.outline), .outline)) }
    }

    private mutating func add(_ face: FaceMark) {
        let t = face.transform
        let onFace = CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: t.tx, ty: t.ty)
        for mark in face.marks {
            let outline = Self.unitPath(mark.shape)
            if let fill = mark.fill { pieces.append((outline.applying(onFace), .mark(fill))) }
            if let stroke = mark.stroke {
                // Stroked in the face's own square and then laid on the face, as the canvas drawings are.
                let stroked = outline.strokedPath(StrokeStyle(lineWidth: mark.strokeWidth, lineCap: .round, lineJoin: .round))
                pieces.append((stroked.applying(onFace), .mark(stroke)))
            }
        }
    }

    private static func unitPath(_ shape: Mark.Shape) -> Path {
        switch shape {
        case .rect(let x, let y, let w, let h, let rx, let ry):
            return Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerSize: CGSize(width: rx, height: ry))
        case .ellipse(let cx, let cy, let rx, let ry):
            return Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
        case .path(let steps):
            var path = Path()
            for step in steps {
                switch step {
                case .move(let x, let y): path.move(to: CGPoint(x: x, y: y))
                case .line(let x, let y): path.addLine(to: CGPoint(x: x, y: y))
                case .quad(let cx, let cy, let x, let y): path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
                case .close: path.closeSubpath()
                }
            }
            return path
        }
    }
}

/// Draws the desk: slab, trays with their names lying flat, then every machine back to front.
enum DeskRenderer {
    /// `swing` is a turn of the desk under way: the slab and trays are then drawn part of the way round,
    /// about `middle`, the middle of the desk as drawn. The machines come already placed.
    static func draw(
        width: Double, depth: Double, trays: [TrayPose], looks: [MachineLook], names: [String: String], fit: DeskFit,
        palette: DeskPalette, swing: DeskSwing? = nil, middle: (x: Double, y: Double) = (0, 0), viewWidth: Double? = nil,
        in context: inout GraphicsContext
    ) {
        var desk = context
        desk.translateBy(x: fit.x, y: fit.y)
        desk.scaleBy(x: fit.scale, y: fit.scale)
        // The ink line is thin, but never thinner than one point on screen.
        let line = max(0.34, 1 / fit.scale)

        if let swing {
            turning(swing, about: middle, trays: trays, line: line, palette: palette, in: &desk)
        } else {
            resting(width: width, depth: depth, trays: trays, line: line, palette: palette, in: &desk)
        }
        for look in looks {
            draw(look, line: line, palette: palette, in: &desk)
        }
        for look in looks where look.tag > 0.01 {
            if let name = names[look.id] {
                drawTag(name, show: look.tag, above: look, fit: fit, palette: palette, viewWidth: viewWidth, in: &context)
            }
        }
    }

    private static func resting(
        width: Double, depth: Double, trays: [TrayPose], line: Double, palette: DeskPalette, in desk: inout GraphicsContext
    ) {
        let slab = MachinePaths(boxes: [Cuboid(0, 0, -DeskLayout.slab, width, depth, DeskLayout.slab, .slab)])
        fill(slab, lit: 1, glow: 1, line: line, palette: palette, in: &desk)
        for tray in trays where tray.opacity > 0.01 {
            let paths = MachinePaths(boxes: [Cuboid(tray.x, tray.y, 0, tray.w, tray.d, DeskLayout.trayTop, .tray)])
            if tray.opacity < 0.995 {
                // A tray that is appearing or going fades as one piece, name and all.
                var fading = desk
                fading.opacity = tray.opacity
                fading.drawLayer { layer in
                    fill(paths, lit: 1, glow: 1, line: line, palette: palette, in: &layer)
                    label(tray, palette: palette, in: &layer)
                }
            } else {
                fill(paths, lit: 1, glow: 1, line: line, palette: palette, in: &desk)
                label(tray, palette: palette, in: &desk)
            }
        }
    }

    /// The slab and the trays part of the way round a turn.
    private static func turning(
        _ swing: DeskSwing, about middle: (x: Double, y: Double), trays: [TrayPose], line: Double, palette: DeskPalette,
        in desk: inout GraphicsContext
    ) {
        func corners(_ x: Double, _ y: Double, _ w: Double, _ d: Double) -> [(x: Double, y: Double)] {
            [(x, y), (x + w, y), (x + w, y + d), (x, y + d)].map { swing.point($0.0, $0.1, aboutX: middle.x, y: middle.y) }
        }
        slabOnItsWayRound(
            corners(0, 0, 2 * swing.centreX, 2 * swing.centreY), swing: swing, from: -DeskLayout.slab, height: DeskLayout.slab,
            material: .slab, line: line, palette: palette, in: &desk)
        // Back to front as they stand right now.
        let placed = trays.filter { $0.opacity > 0.01 }.map { tray in
            (tray: tray, corners: corners(tray.x, tray.y, tray.w, tray.d))
        }
        let ordered = placed.sorted {
            $0.corners.reduce(0) { $0 + $1.x + $1.y } < $1.corners.reduce(0) { $0 + $1.x + $1.y }
        }
        for item in ordered {
            var layer = desk
            layer.opacity = item.tray.opacity
            slabOnItsWayRound(
                item.corners, swing: swing, from: 0, height: DeskLayout.trayTop, material: .tray, line: line, palette: palette, in: &layer)
            if swing.nameRides {
                label(item.tray, palette: palette, swing: swing, about: middle, in: &layer)
            } else {
                // The name leaves the edge that is going round the back and is written on the one coming to the front.
                label(item.tray, palette: palette, swing: swing, about: middle, leaving: true, opacity: 1 - swing.progress / 0.3, in: &layer)
                label(item.tray, palette: palette, swing: swing, about: middle, opacity: (swing.progress - 0.7) / 0.3, in: &layer)
            }
        }
    }

    /// A flat box whose four corners are anywhere on the floor: top, the sides that face us, one outline.
    private static func slabOnItsWayRound(
        _ corners: [(x: Double, y: Double)], swing: DeskSwing, from z: Double, height: Double, material: DeskMaterial, line: Double,
        palette: DeskPalette, in desk: inout GraphicsContext
    ) {
        let tones = palette.tones(material, lit: 1)
        let top = corners.map { Iso.point($0.x, $0.y, z + height) }, foot = corners.map { Iso.point($0.x, $0.y, z) }
        let hull = MachinePaths.polygon(Self.hull(top + foot))
        desk.fill(hull, with: .color(tones.right.color))
        // Which way each edge faced before the turn; it faces us while it looks down the drawing.
        let faced: [(Double, Double)] = [(0, -1), (1, 0), (0, 1), (-1, 0)]
        for (index, way) in faced.enumerated() {
            let now = swing.direction(way.0, way.1)
            guard now.x + now.y > 0 else { continue }
            let next = (index + 1) % 4
            let side = MachinePaths.polygon([top[index], top[next], foot[next], foot[index]])
            // Facing front-left it takes the left tone, front-right the right tone, and in between a mix.
            let toLeft = max(now.y, 0) / (max(now.x, 0) + max(now.y, 0))
            desk.fill(side, with: .color(tones.right.mixed(tones.left, toLeft).color))
        }
        desk.fill(MachinePaths.polygon(top), with: .color(tones.top.color))
        desk.stroke(hull, with: .color(palette.ink.color), style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
    }

    /// The outline round a set of points.
    private static func hull(_ points: [DeskPoint]) -> [DeskPoint] {
        let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard sorted.count > 2 else { return sorted }
        func cross(_ o: DeskPoint, _ a: DeskPoint, _ b: DeskPoint) -> Double { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        var lower: [DeskPoint] = [], upper: [DeskPoint] = []
        for point in sorted {
            while lower.count >= 2, cross(lower[lower.count - 2], lower[lower.count - 1], point) <= 0 { lower.removeLast() }
            lower.append(point)
        }
        for point in sorted.reversed() {
            while upper.count >= 2, cross(upper[upper.count - 2], upper[upper.count - 1], point) <= 0 { upper.removeLast() }
            upper.append(point)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }

    /// One machine on its own, for a list row or a header.
    static func drawAlone(
        _ kind: DeviceKind, facing: Int = 0, lit: Double, in context: inout GraphicsContext, size: CGSize, palette: DeskPalette
    ) {
        let shape = MachineShape.of(kind, facing: facing)
        let left = -shape.depth * 0.866, right = shape.width * 0.866
        let top = -shape.height, bottom = (shape.width + shape.depth) * 0.5
        let scale = min(size.width / (right - left), size.height / (bottom - top)) * 0.92
        var alone = context
        alone.translateBy(x: (size.width - (left + right) * scale) / 2, y: (size.height - (top + bottom) * scale) / 2)
        alone.scaleBy(x: scale, y: scale)
        if let paths = MachinePaths.of(kind, facing: facing) {
            fill(paths, lit: lit, glow: 1, line: max(0.34, 1 / scale), palette: palette, in: &alone)
        }
    }

    private static func draw(_ look: MachineLook, line: Double, palette: DeskPalette, in desk: inout GraphicsContext) {
        guard look.opacity > 0.01, let paths = MachinePaths.of(look.kind, facing: look.facing) else { return }
        let shape = MachineShape.of(look.kind, facing: look.facing)
        if look.plate > 0.01 {
            let grow = 1.6 * look.plate
            let plate = Cuboid(look.x - grow, look.y - grow, DeskLayout.trayTop, shape.width + 2 * grow, shape.depth + 2 * grow, 0.5, .plate)
            var under = desk
            // The ring goes with its machine: one that is fading off the desk takes its ring with it.
            under.opacity = min(1, look.plate * 1.4) * look.opacity
            fill(MachinePaths(boxes: [plate]), lit: 1, glow: 1, line: line, palette: palette, in: &under)
        }
        var machine = desk
        let origin = Iso.point(look.x, look.y, DeskLayout.trayTop + look.lift)
        machine.translateBy(x: origin.x, y: origin.y)
        if look.squash < 0.999 {
            let centre = Iso.point(shape.width / 2, shape.depth / 2, 0).x
            machine.translateBy(x: centre, y: 0)
            machine.scaleBy(x: max(look.squash, 0.02), y: 1)
            machine.translateBy(x: -centre, y: 0)
        }
        // A machine that is appearing or leaving fades as one piece, so its parts do not show through each other.
        if look.opacity < 0.995 {
            machine.opacity = look.opacity
            machine.drawLayer { layer in
                fill(
                    paths, lit: look.lit, glow: look.glow, hush: look.hush, flicker: look.flicker, breath: look.breath, line: line,
                    palette: palette, in: &layer)
            }
        } else {
            fill(
                paths, lit: look.lit, glow: look.glow, hush: look.hush, flicker: look.flicker, breath: look.breath, line: line,
                palette: palette, in: &machine)
        }
    }

    private static func fill(
        _ paths: MachinePaths, lit: Double, glow: Double, hush: Double = 0, flicker: Double = 0, breath: Double = 1, line: Double,
        palette: DeskPalette, in context: inout GraphicsContext
    ) {
        // A device that is not answering keeps its shape but loses its colour: solid, dull, lights out.
        // One the filter passed over stays solid too and takes on the colour of its tray.
        let fade = 0.5 * (1 - lit)
        let back = palette.tones(.tray, lit: 1).top
        let away = 0.72 * hush
        func tone(_ colour: RGB) -> RGB { colour.mixed(palette.dull, fade).mixed(back, away) }
        func shade(_ colour: RGB) -> GraphicsContext.Shading { .color(tone(colour).color) }
        for piece in paths.pieces {
            switch piece.role {
            case .silhouette(let material):
                context.fill(piece.path, with: shade(palette.tones(material, lit: lit).right))
            case .top(let material):
                context.fill(piece.path, with: shade(palette.tones(material, lit: lit).top))
            case .left(let material):
                context.fill(piece.path, with: shade(palette.tones(material, lit: lit).left))
            case .right(let material):
                context.fill(piece.path, with: shade(palette.tones(material, lit: lit).right))
            case .outline:
                context.stroke(
                    piece.path, with: .color(palette.ink.color.opacity((1 - 0.4 * (1 - lit)) * (1 - 0.62 * hush))),
                    style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
            case .mark(let paint):
                let shines = paint == .screen || paint == .light
                if shines, palette.glows, lit > 0.05, hush < 0.95 {
                    let halo = palette.screen.color
                    context.stroke(piece.path, with: .color(halo.opacity(0.10 * lit * glow * (1 - hush))), lineWidth: 2.6)
                    context.stroke(piece.path, with: .color(halo.opacity(0.16 * lit * glow * (1 - hush))), lineWidth: 1.2)
                }
                // Small lights breathe; screens flicker a little either way.
                var colour = palette.color(paint, lit: paint == .light ? lit * (0.5 + 0.5 * breath) : lit, glow: glow)
                if paint == .screen, flicker != 0 {
                    colour = colour.mixed(flicker > 0 ? palette.screenHot : palette.screenOff, abs(flicker) * 2.5)
                }
                context.fill(piece.path, with: .color((shines ? colour.mixed(back, away) : tone(colour)).color))
            }
        }
    }

    /// The tray's name and count, written flat on the tray along the front edge it has room on. `leaving`
    /// writes it where it was before a turn took that edge round the back.
    private static func label(
        _ tray: TrayPose, palette: DeskPalette, swing: DeskSwing? = nil, about middle: (x: Double, y: Double) = (0, 0),
        leaving: Bool = false, opacity: Double = 1, in desk: inout GraphicsContext
    ) {
        guard opacity > 0.01 else { return }
        // Where the writing starts, which way it runs, and which way is down its letters, on the floor.
        var start = tray.nameOnRight
            ? (x: tray.x + tray.w - DeskLayout.labelBaseline, y: tray.y + tray.d - DeskLayout.labelInset)
            : (x: tray.x + DeskLayout.labelInset, y: tray.y + tray.d - DeskLayout.labelBaseline)
        var along = tray.nameOnRight ? (x: 0.0, y: -1.0) : (x: 1.0, y: 0.0)
        var down = tray.nameOnRight ? (x: 1.0, y: 0.0) : (x: 0.0, y: 1.0)
        if leaving {
            // The opposite edge of the same tray, the other way up.
            start = (2 * tray.x + tray.w - start.x, 2 * tray.y + tray.d - start.y)
            along = (-along.x, -along.y)
            down = (-down.x, -down.y)
        }
        if let swing {
            start = swing.point(start.x, start.y, aboutX: middle.x, y: middle.y)
            along = swing.direction(along.x, along.y)
            down = swing.direction(down.x, down.y)
        }
        let at = Iso.point(start.x, start.y, DeskLayout.trayTop)
        var flat = desk
        flat.opacity = min(max(opacity, 0), 1)
        flat.concatenate(CGAffineTransform(
            a: (along.x - along.y) * 0.866, b: (along.x + along.y) * 0.5, c: (down.x - down.y) * 0.866, d: (down.x + down.y) * 0.5,
            tx: at.x, ty: at.y))
        let text = Text("\(tray.title) · \(tray.count)")
            .font(.system(size: 3.2, weight: .bold, design: .monospaced))
            .tracking(0.35)
            .foregroundStyle(palette.label.color)
        flat.draw(text, at: .zero, anchor: .bottomLeading)
    }

    private static func drawTag(
        _ text: String, show: Double, above look: MachineLook, fit: DeskFit, palette: DeskPalette, viewWidth: Double?,
        in context: inout GraphicsContext
    ) {
        let shape = MachineShape.of(look.kind, facing: look.facing)
        let top = fit.point(Iso.point(look.x + shape.width / 2, look.y + shape.depth / 2, DeskLayout.trayTop + look.lift + shape.height))
        let resolved = context.resolve(
            Text(NameTag.short(text)).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(palette.tagText.color))
        let size = resolved.measure(in: CGSize(width: 320, height: 40))
        var box = CGRect(x: top.x - size.width / 2 - 9, y: top.y - 14 - size.height - 8, width: size.width + 18, height: size.height + 8)
        // The tag stays inside the desk's view; its pointer stays over the machine.
        if let viewWidth { box.origin.x = min(max(box.minX, 6), max(6, viewWidth - box.width - 6)) }
        let tip = min(max(top.x, box.minX + 12), box.maxX - 12)
        var tag = context
        tag.opacity = min(1, show)
        // It pops: grows from 80 % to full size about its foot.
        let foot = CGPoint(x: top.x, y: box.maxY + 6)
        tag.translateBy(x: foot.x, y: foot.y)
        tag.scaleBy(x: 0.8 + 0.2 * show, y: 0.8 + 0.2 * show)
        tag.translateBy(x: -foot.x, y: -foot.y)
        var pointer = Path()
        pointer.move(to: CGPoint(x: tip - 5, y: box.maxY - 1))
        pointer.addLine(to: CGPoint(x: tip, y: box.maxY + 5))
        pointer.addLine(to: CGPoint(x: tip + 5, y: box.maxY - 1))
        pointer.closeSubpath()
        tag.fill(Path(roundedRect: box, cornerRadius: 7), with: .color(palette.tagFill.color))
        tag.fill(pointer, with: .color(palette.tagFill.color))
        tag.draw(resolved, at: CGPoint(x: box.midX, y: box.midY), anchor: .center)
    }
}
