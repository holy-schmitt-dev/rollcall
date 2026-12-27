/// The machines, ported from the canvas drawing kit (`reference/drawing/kit.js`) number for number, plus
/// the kinds other homes need. Each is written facing the lower right, as on the canvas, and turned on
/// the way out so its front faces the lower left, as every machine on the desk does.
enum Machines {
    static let all: [DeviceKind: MachineShape] = {
        var table: [DeviceKind: MachineShape] = [:]
        for kind in DeviceKind.choices + [.unknown] { table[kind] = MachineShape(parts: build(kind).parts) }
        return table
    }()

    /// Every machine after one, two and three quarter turns.
    static let turned: [[DeviceKind: MachineShape]] = (1...3).map { turns in all.mapValues { $0.turned(turns) } }

    private struct Kit {
        var parts: [MachineShape.Part] = []

        /// A box as the canvas kit writes it; x and y swap as it is turned.
        mutating func box(
            _ x: Double, _ y: Double, _ z: Double, _ w: Double, _ d: Double, _ h: Double,
            _ material: DeskMaterial = .cream, outlined: Bool? = nil
        ) {
            let soft = material == .dark || material == .mint
            parts.append(.box(Cuboid(y, x, z, d, w, h, material, outlined: outlined ?? !soft)))
        }

        /// Details on a box's front face.
        mutating func front(_ x: Double, _ y: Double, _ z: Double, _ w: Double, _ d: Double, _ h: Double, _ marks: [Mark]) {
            parts.append(.mark(FaceMark(face: .left, box: Cuboid(y, x, z, d, w, h), marks: marks)))
        }

        mutating func key(
            _ x: Double, _ y: Double, _ z: Double, _ w: Double = 2.4, _ d: Double = 2.4, _ h: Double = 1.1, gold: Bool = false
        ) {
            box(x, y, z, w, d, h, gold ? .gold : .mint, outlined: false)
        }
    }

    private static let prompt = "M0.2 0.3L0.32 0.42L0.2 0.54M0.38 0.56H0.52"

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private static func build(_ kind: DeviceKind) -> Kit {
        var k = Kit()
        switch kind {
        case .router:
            k.box(0, 0, 0, 8, 8, 22)
            k.box(1.2, 1.2, 22, 5.6, 5.6, 0.7, .dark)
            k.front(0, 0, 0, 8, 8, 22, [.rect(0.36, 0.84, 0.28, 0.032, rx: 0.016, .light)])
        case .camera:
            k.box(0.5, 0.5, 0, 7, 7, 1, .dark)
            k.box(3, 3, 1, 2, 2, 3)
            k.box(0, 0, 4, 8, 8, 8)
            k.front(0, 0, 4, 8, 8, 8, [
                .circle(0.5, 0.5, 0.3, .navy), .circle(0.5, 0.5, 0.15, .navySoft), .circle(0.6, 0.4, 0.055, .light),
            ])
        case .doorbell:
            k.box(2.8, 1.5, 0, 2.4, 5, 13)
            k.front(2.8, 1.5, 0, 2.4, 5, 13, [
                .ellipse(0.5, 0.2, 0.25, 0.096, .navy), .ellipse(0.5, 0.72, 0.3, 0.115, .gold, stroke: .ink, width: 0.03),
            ])
        case .chime:
            k.box(1, 1, 0, 6, 6, 7)
            k.front(1, 1, 0, 6, 6, 7, [
                .line("M0.25 0.3H0.75M0.25 0.46H0.75M0.25 0.62H0.75", 0.045, .navySoft), .circle(0.5, 0.82, 0.04, .light),
            ])
        case .plug:
            k.box(1, 0.5, 0, 6, 7, 8)
            k.front(1, 0.5, 0, 6, 7, 8, [
                .rect(0.3, 0.28, 0.075, 0.2, rx: 0.02, .navy), .rect(0.625, 0.28, 0.075, 0.2, rx: 0.02, .navy),
                .ellipse(0.5, 0.68, 0.055, 0.048, .navy),
            ])
        case .bulb:
            k.box(1.5, 1.5, 0, 5, 5, 1, .dark)
            k.box(3.4, 3.4, 1, 1.2, 1.2, 6)
            k.box(0.5, 0.5, 7, 7, 7, 5, .lamp)
        case .unknown:
            k.box(0.5, 0.5, 0, 7, 7, 7)
            k.front(0.5, 0.5, 0, 7, 7, 7, [
                .line("M0.36 0.38Q0.36 0.24 0.5 0.24Q0.64 0.24 0.64 0.38Q0.64 0.47 0.5 0.53V0.6", 0.055),
                .circle(0.5, 0.74, 0.04, .ink),
            ])
        case .oven:
            k.box(0, 0, 0, 14, 14, 14)
            k.front(0, 0, 0, 14, 14, 14, [
                .rect(0.14, 0.36, 0.72, 0.46, rx: 0.04, .navy), .line("M0.18 0.28H0.82", 0.035, .navySoft),
                .circle(0.22, 0.13, 0.045, .navySoft), .circle(0.4, 0.13, 0.045, .navySoft), .circle(0.58, 0.13, 0.045, .navySoft),
                .circle(0.78, 0.13, 0.052, .gold, stroke: .ink, width: 0.012),
            ])
        case .fridge:
            k.box(0, 0, 0, 12, 12, 26)
            k.front(0, 0, 0, 12, 12, 26, [
                .line("M0 0.36H1", 0.012), .rect(0.1, 0.2, 0.06, 0.11, rx: 0.02, .navySoft),
                .rect(0.1, 0.42, 0.06, 0.2, rx: 0.02, .navySoft),
            ])
        case .dishwasher:
            k.box(0, 0, 0, 14, 14, 13)
            k.front(0, 0, 0, 14, 14, 13, [
                .line("M0 0.2H1", 0.02), .rect(0.38, 0.06, 0.24, 0.08, rx: 0.02, .screen),
                .rect(0.2, 0.28, 0.6, 0.05, rx: 0.02, .navySoft),
            ])
        case .television:
            k.box(0.5, 4, 0, 4, 3, 1.6, .dark)
            k.box(0.5, 21, 0, 4, 3, 1.6, .dark)
            k.box(1.5, 0, 1.6, 2, 28, 15)
            k.front(1.5, 0, 1.6, 2, 28, 15, [
                .rect(0.03, 0.05, 0.94, 0.88, rx: 0.02, ry: 0.035, .screen), .filled("M0.45 0.36L0.57 0.49L0.45 0.62Z", .screenInk),
            ])
        case .setTopBox:
            k.box(0, 0, 0, 9, 9, 3, .dark)
            k.front(0, 0, 0, 9, 9, 3, [.ellipse(0.5, 0.5, 0.03, 0.09, .light)])
            k.box(11, 1.5, 0, 2.2, 6, 0.9)
            k.key(11.5, 2.2, 0.9, 1.2, 1.2, 0.4)
        case .laptop:
            k.box(0, 0, 0, 12, 14, 1.2)
            k.box(0, 0, 1.2, 1.2, 14, 10)
            k.front(0, 0, 1.2, 1.2, 14, 10, [.rect(0.06, 0.08, 0.88, 0.8, rx: 0.04, .screen), .line(prompt, 0.035, .screenInk)])
            for i in 0..<3 {
                for j in 0..<4 {
                    k.key(3 + Double(i) * 2.8, 1.5 + Double(j) * 2.9, 1.2, 2.1, 2.3, 0.5, gold: i == 2 && j == 0)
                }
            }
        case .tablet:
            k.box(-1.5, 3, 0, 2, 4, 1, .dark)
            k.box(0, 0, 0, 1.2, 10, 13)
            k.front(0, 0, 0, 1.2, 10, 13, [.rect(0.07, 0.06, 0.86, 0.88, rx: 0.05, ry: 0.04, .screen)])
        case .phone:
            k.box(-0.8, 0.5, 0, 2.6, 4, 0.8, .dark)
            k.box(0, 0, 0.8, 1, 5, 10)
            k.front(0, 0, 0.8, 1, 5, 10, [.rect(0.1, 0.05, 0.8, 0.9, rx: 0.1, ry: 0.05, .screen)])
        case .thermostat:
            k.box(-1, 3, 0, 3.5, 4, 1, .dark)
            k.box(0, 0, 1, 1.6, 10, 10)
            k.front(0, 0, 1, 1.6, 10, 10, [
                .rect(0.1, 0.1, 0.8, 0.8, rx: 0.12, .screen), .circle(0.5, 0.5, 0.2, nil, stroke: .screenInk, width: 0.05),
            ])
        case .garage:
            k.box(0, 0, 0, 8, 16, 11)
            k.front(0, 0, 0, 8, 16, 11, [
                .rect(0.1, 0.2, 0.8, 0.8, .tan), .line("M0.1 1V0.2H0.9V1M0.1 0.4H0.9M0.1 0.6H0.9M0.1 0.8H0.9", 0.016),
                .rect(0.44, 0.87, 0.12, 0.05, rx: 0.02, .gold),
            ])
            k.box(-0.6, -0.6, 11, 9.2, 17.2, 1.3, .dark)
        case .sensor:
            k.box(1.5, 1, 0, 4, 6, 8)
            k.front(1.5, 1, 0, 4, 6, 8, [
                .rect(0.14, 0.14, 0.72, 0.44, rx: 0.06, .screen),
                .line("M0.2 0.38H0.36L0.44 0.24L0.54 0.5L0.62 0.38H0.8", 0.04, .screenInk),
            ])

        // The kinds below are not on the canvas. Same materials, same rules: a few boxes and one tell each.
        case .printer:
            k.box(0, 0, 0, 10, 14, 6)
            k.box(0.8, 2.5, 6, 0.6, 9, 5.5, .paper)
            k.front(0, 0, 0, 10, 14, 6, [
                .rect(0.14, 0.52, 0.72, 0.16, rx: 0.02, ry: 0.05, .navy), .rect(0.14, 0.2, 0.18, 0.12, rx: 0.02, ry: 0.04, .navySoft),
                .ellipse(0.84, 0.26, 0.02, 0.045, .light),
            ])
            k.box(10, 4, 2, 2.6, 6, 0.3, .paper)
        case .speaker:
            k.box(0.5, 0.5, 0, 6, 6, 0.6, .dark)
            k.box(0, 0, 0.6, 7, 7, 13)
            k.front(0, 0, 0.6, 7, 7, 13, [
                .ellipse(0.5, 0.64, 0.343, 0.185, .navy), .ellipse(0.5, 0.64, 0.17, 0.092, .navySoft),
                .ellipse(0.5, 0.22, 0.157, 0.085, .navy), .ellipse(0.5, 0.93, 0.03, 0.016, .light),
            ])
        case .console:
            k.box(0, 0, 0, 9, 12, 3.2)
            k.front(0, 0, 0, 9, 12, 3.2, [
                .rect(0.1, 0.34, 0.5, 0.16, rx: 0.02, ry: 0.07, .navy), .ellipse(0.82, 0.42, 0.02, 0.075, .light),
            ])
            k.box(11, 3.5, 0, 3.2, 5.6, 1)
            k.key(11.5, 4.1, 1, 1, 1, 0.4)
            k.key(12.8, 4.1, 1, 1, 1, 0.4)
            k.key(12.1, 7.2, 1, 1.2, 1.2, 0.4, gold: true)
        case .desktop:
            k.box(0, 0, 0, 12, 13, 4)
            k.box(1, 1, 4, 10, 11, 10)
            k.front(1, 1, 4, 10, 11, 10, [.rect(0.1, 0.1, 0.8, 0.72, rx: 0.07, ry: 0.06, .screen), .line(prompt, 0.04, .screenInk)])
            k.front(0, 0, 0, 12, 13, 4, [
                .rect(0.54, 0.36, 0.34, 0.14, rx: 0.02, ry: 0.05, .navy), .ellipse(0.14, 0.44, 0.022, 0.07, .light),
            ])
            k.box(13.5, 1.5, 0, 3.6, 10, 0.9)
            k.key(14, 2.2, 0.9, 2.4, 2.4, 0.5)
            k.key(14, 5.1, 0.9, 2.4, 2.4, 0.5)
            k.key(14, 8, 0.9, 2.4, 2.4, 0.5, gold: true)
        case .storage:
            k.box(0.5, 0.5, 0, 8, 7, 0.6, .dark)
            k.box(0, 0, 0.6, 9, 8, 12)
            k.front(0, 0, 0.6, 9, 8, 12, [
                .rect(0.14, 0.1, 0.72, 0.13, rx: 0.03, ry: 0.02, .navy), .rect(0.14, 0.29, 0.72, 0.13, rx: 0.03, ry: 0.02, .navy),
                .rect(0.14, 0.48, 0.72, 0.13, rx: 0.03, ry: 0.02, .navy), .rect(0.14, 0.67, 0.72, 0.13, rx: 0.03, ry: 0.02, .navy),
                .ellipse(0.2, 0.9, 0.03, 0.02, .light), .ellipse(0.32, 0.9, 0.03, 0.02, .light),
            ])
        case .watch:
            k.box(-0.8, 0.3, 0, 2.6, 3.4, 0.8, .dark)
            k.box(0.15, 1, 0.8, 0.8, 2, 1.6, .dark)
            k.box(0, 0.4, 2.4, 1.1, 3.2, 3.6)
            k.front(0, 0.4, 2.4, 1.1, 3.2, 3.6, [.rect(0.12, 0.1, 0.76, 0.8, rx: 0.14, ry: 0.12, .screen)])
            k.box(0.15, 1, 6, 0.8, 2, 1.6, .dark)
        case .display:
            // A screen leaning on its speaker: a dark block behind, a lip of it showing under the screen.
            k.box(-3.5, 1.5, 0, 6.5, 9, 1.2, .dark)
            k.box(-3.5, 1.5, 1.2, 4.5, 9, 3.6, .dark)
            k.box(1, 0, 1.2, 1.2, 12, 9)
            k.front(1, 0, 1.2, 1.2, 12, 9, [
                .rect(0.05, 0.07, 0.9, 0.86, rx: 0.04, ry: 0.05, .screen),
                .ellipse(0.5, 0.5, 0.2, 0.267, .screen, stroke: .screenInk, width: 0.035),
                .line("M0.5 0.33V0.5L0.6 0.58", 0.035, .screenInk),
            ])
        case .hub:
            k.box(0, 0, 0, 8, 8, 2.6)
            k.box(0.6, 0.6, 2.6, 0.9, 0.9, 6, .dark)
            k.box(0.6, 6.5, 2.6, 0.9, 0.9, 6, .dark)
            k.front(0, 0, 0, 8, 8, 2.6, [.rect(0.2, 0.36, 0.6, 0.26, rx: 0.04, ry: 0.13, .light)])
        case .vacuum:
            k.box(0, 0, 0, 12, 12, 2.6)
            k.box(3.5, 3.5, 2.6, 5, 5, 0.7, .dark)
            k.front(0, 0, 0, 12, 12, 2.6, [
                .rect(0.04, 0.3, 0.92, 0.36, rx: 0.03, ry: 0.12, .navy), .ellipse(0.5, 0.48, 0.025, 0.1, .light),
            ])
        case .litterBox:
            // A hooded box with a doorway and a step. The two ears say whose it is.
            k.box(0, 0, 0, 13, 15, 12)
            k.box(10.6, 0, 12, 2.4, 3.4, 3.2)
            k.box(10.6, 11.6, 12, 2.4, 3.4, 3.2)
            k.key(5, 6.3, 12, 2.4, 2.4, 0.9, gold: true)
            k.front(0, 0, 0, 13, 15, 12, [.filled("M0.2 1V0.5Q0.2 0.2 0.5 0.2Q0.8 0.2 0.8 0.5V1Z", .navy)])
            k.box(13, 2.5, 0, 4.5, 10, 1.5, .tray)
        case .petFeeder:
            // A hopper with a bowl in front: a little display for how full it is, and a paw.
            k.box(0, 1.5, 0, 9, 11, 15)
            k.box(0.9, 2.4, 15, 7.2, 9.2, 1.1, .dark)
            k.front(0, 1.5, 0, 9, 11, 15, [
                .rect(0.3, 0.1, 0.4, 0.34, rx: 0.06, ry: 0.05, .screen),
                .rect(0.36, 0.3, 0.28, 0.09, rx: 0.02, .screenInk),
                // One gold paw print: a pad and four toes, drawn as a single mark.
                .filled(
                    "M0.406 0.672Q0.406 0.614 0.5 0.614Q0.594 0.614 0.594 0.672Q0.594 0.73 0.5 0.73Q0.406 0.73 0.406 0.672ZM0.339 0.602Q0.339 0.567 0.379 0.567Q0.419 0.567 0.419 0.602Q0.419 0.637 0.379 0.637Q0.339 0.637 0.339 0.602ZM0.414 0.549Q0.414 0.514 0.454 0.514Q0.494 0.514 0.494 0.549Q0.494 0.584 0.454 0.584Q0.414 0.584 0.414 0.549ZM0.506 0.549Q0.506 0.514 0.546 0.514Q0.586 0.514 0.586 0.549Q0.586 0.584 0.546 0.584Q0.506 0.584 0.506 0.549ZM0.581 0.602Q0.581 0.567 0.621 0.567Q0.661 0.567 0.661 0.602Q0.661 0.637 0.621 0.637Q0.581 0.637 0.581 0.602Z",
                    .gold),
            ])
            k.box(9, 2.5, 0, 6.5, 9, 2.2, .tray)
            k.box(10.2, 4, 2.2, 4.1, 6, 0.25, .dark)
        case .laundry:
            k.box(0, 0, 0, 13, 13, 15)
            k.front(0, 0, 0, 13, 13, 15, [
                .line("M0 0.2H1", 0.02), .rect(0.14, 0.06, 0.3, 0.08, rx: 0.02, .screen),
                .ellipse(0.5, 0.6, 0.3, 0.26, .navy), .ellipse(0.5, 0.6, 0.2, 0.173, .navySoft),
                .ellipse(0.8, 0.1, 0.05, 0.043, .gold, stroke: .ink, width: 0.012),
            ])
        case .lightSwitch:
            k.box(1.6, 2, 0, 3.8, 4, 0.8, .dark)
            k.box(2.8, 1, 0.8, 1.4, 6, 10)
            k.front(2.8, 1, 0.8, 1.4, 6, 10, [
                .rect(0.3, 0.2, 0.4, 0.56, rx: 0.06, ry: 0.04, .navySoft), .rect(0.34, 0.23, 0.32, 0.25, rx: 0.04, ry: 0.03, .tan),
                .ellipse(0.5, 0.88, 0.045, 0.027, .light),
            ])
        }
        return k
    }
}
