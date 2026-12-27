/// One detail drawn on a face, in the face's own square: 0,0 is its top left corner and 1,1 its bottom right.
public struct Mark: Sendable, Hashable {
    public enum Shape: Sendable, Hashable {
        case rect(x: Double, y: Double, w: Double, h: Double, rx: Double, ry: Double)
        case ellipse(cx: Double, cy: Double, rx: Double, ry: Double)
        case path([Step])
    }

    public enum Step: Sendable, Hashable {
        case move(Double, Double)
        case line(Double, Double)
        case quad(Double, Double, Double, Double)
        case close
    }

    public enum Paint: Sendable, Hashable {
        /// A display. It goes dark with the device.
        case screen
        /// What is written on a display.
        case screenInk
        /// An indicator lamp. It goes dark with the device and breathes while idle.
        case light
        case ink, navy, navySoft, gold, tan
    }

    public var shape: Shape
    public var fill: Paint?
    public var stroke: Paint?
    public var strokeWidth: Double

    public init(_ shape: Shape, fill: Paint? = nil, stroke: Paint? = nil, strokeWidth: Double = 0) {
        self.shape = shape
        self.fill = fill
        self.stroke = stroke
        self.strokeWidth = strokeWidth
    }

    public static func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, rx: Double = 0, ry: Double? = nil, _ fill: Paint) -> Mark {
        Mark(.rect(x: x, y: y, w: w, h: h, rx: rx, ry: ry ?? rx), fill: fill)
    }

    public static func ellipse(
        _ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ fill: Paint?, stroke: Paint? = nil, width: Double = 0
    ) -> Mark {
        Mark(.ellipse(cx: cx, cy: cy, rx: rx, ry: ry), fill: fill, stroke: stroke, strokeWidth: width)
    }

    public static func circle(_ cx: Double, _ cy: Double, _ r: Double, _ fill: Paint?, stroke: Paint? = nil, width: Double = 0) -> Mark {
        ellipse(cx, cy, r, r, fill, stroke: stroke, width: width)
    }

    public static func line(_ drawing: String, _ width: Double, _ paint: Paint = .ink) -> Mark {
        Mark(.path(steps(drawing)), stroke: paint, strokeWidth: width)
    }

    public static func filled(_ drawing: String, _ paint: Paint) -> Mark {
        Mark(.path(steps(drawing)), fill: paint)
    }

    /// Reads the notation the canvas drawings use: M (move), L (line), H and V (level and upright lines),
    /// Q (curve) and Z (close), each with absolute numbers.
    public static func steps(_ drawing: String) -> [Step] {
        var steps: [Step] = []
        var command: Character = "M"
        var numbers: [Double] = []
        var text = ""
        var at = (x: 0.0, y: 0.0)

        func flushNumber() {
            if let value = Double(text) { numbers.append(value) }
            text = ""
        }
        func flushCommand() {
            flushNumber()
            switch command {
            case "M", "L":
                var index = 0
                while index + 1 < numbers.count {
                    at = (numbers[index], numbers[index + 1])
                    steps.append(command == "M" && index == 0 ? .move(at.x, at.y) : .line(at.x, at.y))
                    index += 2
                }
            case "H":
                for value in numbers {
                    at.x = value
                    steps.append(.line(at.x, at.y))
                }
            case "V":
                for value in numbers {
                    at.y = value
                    steps.append(.line(at.x, at.y))
                }
            case "Q":
                var index = 0
                while index + 3 < numbers.count {
                    at = (numbers[index + 2], numbers[index + 3])
                    steps.append(.quad(numbers[index], numbers[index + 1], at.x, at.y))
                    index += 4
                }
            case "Z":
                steps.append(.close)
            default:
                break
            }
            numbers = []
        }

        var started = false
        for character in drawing {
            if "MLHVQZ".contains(character) {
                if started { flushCommand() }
                command = character
                started = true
            } else if character == " " || character == "," {
                flushNumber()
            } else {
                text.append(character)
            }
        }
        if started { flushCommand() }
        return steps
    }
}

/// Where a face's own square lands on the drawing: x' = a·u + c·v + tx, y' = b·u + d·v + ty.
public struct FaceTransform: Sendable, Hashable {
    public var a, b, c, d, tx, ty: Double
}

/// The details on one face of a box.
public struct FaceMark: Sendable, Hashable {
    public enum Face: Sendable, Hashable { case left, right, top }

    public var face: Face
    public var box: Cuboid
    public var marks: [Mark]
    /// On a top face: how many quarter turns the square has gone round with its machine.
    public var spin = 0

    public init(face: Face, box: Cuboid, marks: [Mark], spin: Int = 0) {
        self.face = face
        self.box = box
        self.marks = marks
        self.spin = spin
    }

    public var transform: FaceTransform {
        switch face {
        case .left:
            let origin = Iso.point(box.x, box.y + box.d, box.z + box.h)
            return FaceTransform(a: box.w * 0.866, b: box.w * 0.5, c: 0, d: box.h, tx: origin.x, ty: origin.y)
        case .right:
            let origin = Iso.point(box.x + box.w, box.y + box.d, box.z + box.h)
            return FaceTransform(a: box.d * 0.866, b: -box.d * 0.5, c: 0, d: box.h, tx: origin.x, ty: origin.y)
        case .top:
            // The square's corner and the two edges leaving it, as places on the floor.
            let z = box.z + box.h
            let (corner, across, down): ((Double, Double), (Double, Double), (Double, Double)) = switch Depth.turns(spin) {
            case 1: ((box.x, box.y + box.d), (0, -box.d), (box.w, 0))
            case 2: ((box.x + box.w, box.y + box.d), (-box.w, 0), (0, -box.d))
            case 3: ((box.x + box.w, box.y), (0, box.d), (-box.w, 0))
            default: ((box.x, box.y), (box.w, 0), (0, box.d))
            }
            let origin = Iso.point(corner.0, corner.1, z)
            return FaceTransform(
                a: (across.0 - across.1) * 0.866, b: (across.0 + across.1) * 0.5, c: (down.0 - down.1) * 0.866,
                d: (down.0 + down.1) * 0.5, tx: origin.x, ty: origin.y)
        }
    }

    /// Where a point of the face's square lands on the drawing.
    public func point(_ u: Double, _ v: Double) -> DeskPoint {
        let t = transform
        return DeskPoint(t.a * u + t.c * v + t.tx, t.b * u + t.d * v + t.ty)
    }

    public func moved(x dx: Double = 0, y dy: Double = 0, z dz: Double = 0) -> FaceMark {
        FaceMark(face: face, box: box.moved(x: dx, y: dy, z: dz), marks: marks, spin: spin)
    }

    /// True when these details lie on that face of `other`: the box they are drawn on.
    func lies(on other: Cuboid) -> Bool {
        func within(_ low: Double, _ length: Double, _ from: Double, _ size: Double) -> Bool {
            low >= from - 1e-9 && low + length <= from + size + 1e-9
        }
        switch face {
        case .left:
            return abs(box.y + box.d - other.y - other.d) < 1e-9 && within(box.x, box.w, other.x, other.w) && within(box.z, box.h, other.z, other.h)
        case .right:
            return abs(box.x + box.w - other.x - other.w) < 1e-9 && within(box.y, box.d, other.y, other.d) && within(box.z, box.h, other.z, other.h)
        case .top:
            return abs(box.z + box.h - other.z - other.h) < 1e-9 && within(box.x, box.w, other.x, other.w) && within(box.y, box.d, other.y, other.d)
        }
    }
}

extension FaceMark.Face {
    /// Where the face is after quarter turns; `nil` once it has gone round the back.
    func turned(_ quarters: Int) -> FaceMark.Face? {
        switch (self, Depth.turns(quarters)) {
        case (_, 0), (.top, _): self
        case (.left, 1): .right
        case (.right, 3): .left
        default: nil
        }
    }
}

/// A desk machine: a short stack of boxes with a few details on their faces, listed in the order they are drawn.
public struct MachineShape: Sendable, Hashable {
    public enum Part: Sendable, Hashable {
        case box(Cuboid)
        case mark(FaceMark)
    }

    public var parts: [Part]
    /// Its footprint on the desk (along x, along y) and how tall it stands.
    public var width: Double
    public var depth: Double
    public var height: Double

    /// Shifts the parts so the machine's lowest corner is at 0, 0, 0 and measures it.
    public init(parts: [Part]) {
        let boxes = parts.compactMap { part -> Cuboid? in if case .box(let box) = part { box } else { nil } }
        let minX = boxes.map(\.x).min() ?? 0
        let minY = boxes.map(\.y).min() ?? 0
        let minZ = boxes.map(\.z).min() ?? 0
        self.parts = parts.map { part in
            switch part {
            case .box(let box): .box(box.moved(x: -minX, y: -minY, z: -minZ))
            case .mark(let face): .mark(face.moved(x: -minX, y: -minY, z: -minZ))
            }
        }
        width = (boxes.map { $0.x + $0.w }.max() ?? 0) - minX
        depth = (boxes.map { $0.y + $0.d }.max() ?? 0) - minY
        height = (boxes.map { $0.z + $0.h }.max() ?? 0) - minZ
    }

    public static func of(_ kind: DeviceKind) -> MachineShape { Machines.all[kind] ?? Machines.all[.unknown]! }

    /// The machine as it looks after the desk has gone round that many quarter turns.
    public static func of(_ kind: DeviceKind, facing: Int) -> MachineShape {
        let turns = Depth.turns(facing)
        guard turns > 0 else { return of(kind) }
        return Machines.turned[turns - 1][kind] ?? Machines.turned[turns - 1][.unknown]!
    }

    /// The same machine after quarter turns. Its front comes round to the right, then goes out of sight;
    /// the boxes are put back in drawing order and each detail stays with the box it is drawn on.
    public func turned(_ quarters: Int) -> MachineShape {
        let turns = Depth.turns(quarters)
        guard turns > 0 else { return self }
        var groups: [(base: Cuboid, box: Cuboid, marks: [FaceMark])] = []
        for part in parts {
            switch part {
            case .box(let box):
                groups.append((box, box.turned(turns, width: width, depth: depth), []))
            case .mark(let mark):
                guard let face = mark.face.turned(turns), !groups.isEmpty else { continue }
                let owner = groups.lastIndex { mark.lies(on: $0.base) } ?? groups.count - 1
                groups[owner].marks.append(FaceMark(
                    face: face, box: mark.box.turned(turns, width: width, depth: depth), marks: mark.marks,
                    spin: face == .top ? mark.spin + turns : 0))
            }
        }
        return MachineShape(parts: Depth.order(groups.map(\.box)).flatMap { index in
            [.box(groups[index].box)] + groups[index].marks.map { .mark($0) }
        })
    }
}
