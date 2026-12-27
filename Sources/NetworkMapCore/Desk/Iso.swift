/// A point on the flat drawing, in desk units (before the window scales it).
public struct DeskPoint: Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }
}

/// The projection every Beigeware drawing uses: x runs to the lower right, y to the lower left, z up.
public enum Iso {
    public static func point(_ x: Double, _ y: Double, _ z: Double) -> DeskPoint {
        DeskPoint((x - y) * 0.866, (x + y) * 0.5 - z)
    }
}

/// What a box is made of. Each material is three tones (top, left, right) that the app's palette supplies.
public enum DeskMaterial: Sendable, Hashable {
    case cream, tan, tray, dark, gold, mint, paper, plate, slab
    /// A lamp shade: gold while the device answers, dull when it does not.
    case lamp
}

/// One cuboid of a machine. Only its top, left and right faces are ever seen.
public struct Cuboid: Sendable, Hashable {
    public var x, y, z, w, d, h: Double
    public var material: DeskMaterial
    /// Soft parts (feet, keys) have no ink line round them.
    public var outlined: Bool

    public init(
        _ x: Double, _ y: Double, _ z: Double, _ w: Double, _ d: Double, _ h: Double,
        _ material: DeskMaterial = .cream, outlined: Bool = true
    ) {
        self.x = x
        self.y = y
        self.z = z
        self.w = w
        self.d = d
        self.h = h
        self.material = material
        self.outlined = outlined
    }

    public var top: [DeskPoint] {
        [Iso.point(x, y, z + h), Iso.point(x + w, y, z + h), Iso.point(x + w, y + d, z + h), Iso.point(x, y + d, z + h)]
    }

    public var left: [DeskPoint] {
        [Iso.point(x, y + d, z + h), Iso.point(x + w, y + d, z + h), Iso.point(x + w, y + d, z), Iso.point(x, y + d, z)]
    }

    public var right: [DeskPoint] {
        [Iso.point(x + w, y, z + h), Iso.point(x + w, y + d, z + h), Iso.point(x + w, y + d, z), Iso.point(x + w, y, z)]
    }

    /// The silhouette: the one line drawn round a part.
    public var outline: [DeskPoint] {
        [
            Iso.point(x, y, z + h), Iso.point(x + w, y, z + h), Iso.point(x + w, y, z),
            Iso.point(x + w, y + d, z), Iso.point(x, y + d, z), Iso.point(x, y + d, z + h),
        ]
    }

    public func moved(x dx: Double = 0, y dy: Double = 0, z dz: Double = 0) -> Cuboid {
        Cuboid(x + dx, y + dy, z + dz, w, d, h, material, outlined: outlined)
    }

    /// The box after quarter turns of the floor it stands on, `width` by `depth`. Each turn brings the
    /// front-left side round to the front-right.
    public func turned(_ quarters: Int, width: Double, depth: Double) -> Cuboid {
        var box = self
        var floor = width
        var other = depth
        for _ in 0..<Depth.turns(quarters) {
            box = Cuboid(box.y, floor - box.x - box.w, box.z, box.d, box.w, box.h, box.material, outlined: box.outlined)
            swap(&floor, &other)
        }
        return box
    }
}

/// Working out what is drawn first.
enum Depth {
    /// Quarter turns as 0 to 3.
    static func turns(_ quarters: Int) -> Int { ((quarters % 4) + 4) % 4 }

    /// The order to draw boxes in so that none is drawn before one it stands in front of. Where neither
    /// of two boxes hides the other they keep the order they were given in.
    static func order(_ boxes: [Cuboid]) -> [Int] {
        let count = boxes.count
        func behind(_ a: Cuboid, _ b: Cuboid) -> Bool {
            a.x + a.w <= b.x + 1e-9 || a.y + a.d <= b.y + 1e-9 || a.z + a.h <= b.z + 1e-9
        }
        var waiting = [Int](repeating: 0, count: count)
        var after = [[Int]](repeating: [], count: count)
        for one in 0..<count {
            for other in (one + 1)..<max(count, one + 1) {
                let first = behind(boxes[one], boxes[other]), second = behind(boxes[other], boxes[one])
                if first, !second {
                    after[one].append(other)
                    waiting[other] += 1
                } else if second, !first {
                    after[other].append(one)
                    waiting[one] += 1
                }
            }
        }
        var order: [Int] = []
        order.reserveCapacity(count)
        var done = [Bool](repeating: false, count: count)
        while order.count < count {
            // The first box listed that has nothing left to go behind it; in a knot, the first box listed.
            guard let next = (0..<count).first(where: { !done[$0] && waiting[$0] == 0 }) ?? (0..<count).first(where: { !done[$0] })
            else { break }
            done[next] = true
            order.append(next)
            for later in after[next] { waiting[later] -= 1 }
        }
        return order
    }
}
