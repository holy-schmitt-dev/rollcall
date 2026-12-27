/// One device, as far as the desk cares: who made it, what kind of machine it is, and where it sorts.
public struct DeskItem: Sendable, Hashable {
    public var id: String
    public var maker: String?
    public var kind: DeviceKind
    /// First seen after the network had been looked over once in full: it stands on the New tray until picked.
    public var isNew: Bool
    public var order: UInt32

    public init(id: String, maker: String?, kind: DeviceKind, isNew: Bool, order: UInt32) {
        self.id = id
        self.maker = maker
        self.kind = kind
        self.isNew = isNew
        self.order = order
    }
}

/// The desk at one moment: its size, its trays and where each machine stands, in desk units.
public struct DeskScene: Sendable, Equatable {
    public struct Tray: Sendable, Hashable, Identifiable {
        public var id: String
        public var title: String
        public var count: Int
        public var x, y, w, d: Double
        public var isNew: Bool
        /// Its name is written along its front-right edge instead of its front-left one.
        public var nameOnRight = false
    }

    public struct Spot: Sendable, Hashable, Identifiable {
        public var id: String
        public var kind: DeviceKind
        public var tray: String
        public var x, y: Double
        /// How many quarter turns the machine has gone round with the desk.
        public var facing: Int

        public init(id: String, kind: DeviceKind, tray: String, x: Double, y: Double, facing: Int = 0) {
            self.id = id
            self.kind = kind
            self.tray = tray
            self.x = x
            self.y = y
            self.facing = facing
        }

        /// The cuboid the machine fits in, standing on its tray.
        public var bounds: Cuboid {
            let shape = MachineShape.of(kind, facing: facing)
            return Cuboid(x, y, DeskLayout.trayTop, shape.width, shape.depth, shape.height)
        }
    }

    public var width: Double
    public var depth: Double
    /// The highest point any machine reaches on the drawing (up is negative).
    public var top: Double
    /// In the order the brand filter lists them.
    public var trays: [Tray]
    /// In drawing order: nothing is listed before a machine that stands behind it.
    public var spots: [Spot]

    public init(width: Double, depth: Double, top: Double, trays: [Tray], spots: [Spot]) {
        self.width = width
        self.depth = depth
        self.top = top
        self.trays = trays
        self.spots = spots
    }

    /// The desk as laid out, seen after quarter turns: each turn brings the front-left side round to the
    /// front-right. Every tray keeps its machines, and its name is written on whichever front edge the
    /// turn has left room on.
    public func turned(_ quarters: Int) -> DeskScene {
        let turns = Depth.turns(quarters)
        guard turns > 0 else { return self }
        var trays = self.trays
        for index in trays.indices {
            let tray = trays[index]
            let rect = Cuboid(tray.x, tray.y, 0, tray.w, tray.d, 0).turned(turns, width: width, depth: depth)
            (trays[index].x, trays[index].y, trays[index].w, trays[index].d) = (rect.x, rect.y, rect.w, rect.d)
            trays[index].nameOnRight = turns % 2 == 1
        }
        // After a half turn or three quarters the strip kept clear for the name is at the back of the
        // tray. The machines move back into it and the name is written at the front.
        let back = (x: turns == 3 ? DeskLayout.labelStrip : 0, y: turns == 2 ? DeskLayout.labelStrip : 0)
        let moved = spots.map { spot -> Spot in
            let shape = MachineShape.of(spot.kind, facing: spot.facing)
            let rect = Cuboid(spot.x, spot.y, 0, shape.width, shape.depth, 0).turned(turns, width: width, depth: depth)
            return Spot(id: spot.id, kind: spot.kind, tray: spot.tray, x: rect.x - back.x, y: rect.y - back.y, facing: Depth.turns(spot.facing + turns))
        }
        let ordered = Depth.order(moved.map(\.bounds)).map { moved[$0] }
        let top = ordered.reduce(0.0) { min($0, ($1.x + $1.y) / 2 - DeskLayout.trayTop - $1.bounds.h) }
        return DeskScene(
            width: turns % 2 == 1 ? depth : width, depth: turns % 2 == 1 ? width : depth, top: top, trays: trays, spots: ordered)
    }

    /// The machine drawn at a point of the drawing: the one in front where two overlap.
    public func spot(at point: DeskPoint) -> Spot? {
        spots.reversed().first { Self.contains($0.bounds.outline, point) }
    }

    static func contains(_ polygon: [DeskPoint], _ point: DeskPoint) -> Bool {
        var inside = false
        var previous = polygon.count - 1
        for index in polygon.indices {
            let a = polygon[index], b = polygon[previous]
            if (a.y > point.y) != (b.y > point.y), point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x {
                inside.toggle()
            }
            previous = index
        }
        return inside
    }
}

/// Arranges any network on the desk: a tray for each big maker, one for the rest, one for devices that
/// name no maker and one for new arrivals.
public enum DeskLayout {
    public static let margin = 8.0
    public static let trayGap = 8.0
    public static let padding = 4.0
    /// The strip at the front of a tray where its name is written.
    public static let labelStrip = 6.0
    public static let gap = 3.0
    public static let slab = 4.0
    public static let trayTop = 0.6
    /// Where a tray's name starts, measured from the tray's left edge, and how far its baseline is from the front edge.
    public static let labelInset = 2.6
    public static let labelBaseline = 1.7
    static let emptyRow = 8.0
    static let ownTrays = 6
    static let titleLength = 16

    /// One machine to place, with its measurements looked up once.
    private struct Piece {
        var item: DeskItem
        var width, depth, height: Double
        var rank: Int
    }

    private struct Group {
        var id: String
        var title: String
        /// In the order they are set down: tallest kinds first, at the back of the tray.
        var pieces: [Piece]
    }

    /// A tray's machines in rows, for one width of tray.
    private typealias Flow = (places: [(piece: Piece, x: Double, y: Double)], depth: Double)

    /// Where the trays go for one number of columns and one width, before any machine is set down.
    private struct Placement {
        var trays: [DeskScene.Tray]
        var columnOf: [Int]
        var columns: Int
        var width: Double
        var depth: Double
        var score: Double { width + depth }
        var lopsided: Double { abs(width - depth) }
    }

    private static let ranks: [DeviceKind: Int] = Dictionary(
        DeviceKind.choices.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })

    public static func scene(for items: [DeskItem]) -> DeskScene {
        let groups = grouped(items)
        let widest = groups.lazy.flatMap(\.pieces).map(\.width).max() ?? 0
        let narrowest = max(widest + 2 * padding, groups.map(labelWidth).max() ?? 0, 36)
        let widths = (0...60).map { narrowest + 4 * Double($0) }
        // How a tray's machines fall into rows depends only on how wide the tray is, so it is worked out once
        // per width and shared by every number of columns.
        var flows = [[Flow]?](repeating: nil, count: widths.count)
        var best: (placement: Placement, width: Int)?
        for columns in 1...min(3, groups.count) {
            for index in widths.indices {
                let flowed = flows[index] ?? groups.map { flow($0.pieces, inner: widths[index] - 2 * padding) }
                flows[index] = flowed
                let candidate = place(groups, flowed, columns: columns, columnWidth: widths[index])
                if let current = best?.placement {
                    let better = candidate.score < current.score - 0.001
                        || (abs(candidate.score - current.score) <= 0.001 && candidate.lopsided < current.lopsided - 0.001)
                    if better { best = (candidate, index) }
                } else {
                    best = (candidate, index)
                }
            }
        }
        guard let best, let flowed = flows[best.width] else {
            return DeskScene(width: 2 * margin, depth: 2 * margin, top: 0, trays: [], spots: [])
        }
        return build(best.placement, flowed)
    }

    private static func key(_ maker: String?) -> String? {
        guard let trimmed = maker?.trimmingCharacters(in: .whitespaces), !trimmed.isEmpty else { return nil }
        return trimmed.lowercased()
    }

    private static func grouped(_ items: [DeskItem]) -> [Group] {
        let ordered = items.sorted { ($0.order, $0.id) < ($1.order, $1.id) }
        var counts: [String: Int] = [:]
        var spelling: [String: String] = [:]
        for item in ordered where !item.isNew {
            guard let key = key(item.maker) else { continue }
            counts[key, default: 0] += 1
            if spelling[key] == nil { spelling[key] = item.maker?.trimmingCharacters(in: .whitespaces) }
        }
        let ranked = counts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
        let own = ranked.prefix(ownTrays).filter { $0.value >= 2 }.map(\.key)

        var members: [String: [DeskItem]] = [:]
        for item in ordered {
            let tray: String
            if item.isNew {
                tray = "new"
            } else if let key = key(item.maker) {
                tray = own.contains(key) ? "maker:" + key : "others"
            } else {
                tray = "unknown"
            }
            members[tray, default: []].append(item)
        }

        var groups = own.map { key in
            let name = (spelling[key] ?? key).uppercased()
            let title = name.count > titleLength ? String(name.prefix(titleLength)) + "…" : name
            return Group(id: "maker:" + key, title: title, pieces: standing(members["maker:" + key] ?? []))
        }
        if let others = members["others"] { groups.append(Group(id: "others", title: "OTHERS", pieces: standing(others))) }
        if let unknown = members["unknown"] { groups.append(Group(id: "unknown", title: "UNKNOWN", pieces: standing(unknown))) }
        groups.append(Group(id: "new", title: "NEW", pieces: standing(members["new"] ?? [])))
        return groups
    }

    /// Tallest kinds first, so they end up at the back of their tray.
    private static func standing(_ items: [DeskItem]) -> [Piece] {
        let pieces = items.map { item in
            let shape = MachineShape.of(item.kind)
            return Piece(item: item, width: shape.width, depth: shape.depth, height: shape.height, rank: ranks[item.kind] ?? ranks.count)
        }
        return pieces.sorted { a, b in
            if a.height != b.height { return a.height > b.height }
            return (a.rank, a.item.order, a.item.id) < (b.rank, b.item.order, b.item.id)
        }
    }

    /// Room for "MAKER · 12" written flat along the front of the tray.
    private static func labelWidth(_ group: Group) -> Double {
        labelLength(group) + 6
    }

    private static func labelLength(_ group: Group) -> Double {
        Double("\(group.title) · \(group.pieces.count)".count) * 2.3
    }

    /// How far a tray must stand from the one behind it so that none of its machines covers that tray's name.
    /// A machine hides what lies behind it on the drawing for as far back as it is tall.
    private static func clearance(_ places: [(piece: Piece, x: Double, y: Double)], nameEnds: Double) -> Double {
        var needed = trayGap
        for place in places {
            let left = padding + place.x
            guard left - place.piece.height < nameEnds else { continue }
            let reach = min(place.piece.height, left + place.piece.width - labelInset)
            needed = max(needed, reach - (padding + place.y) - labelBaseline + 0.5)
        }
        return needed
    }

    /// Rows of machines, fronts in line.
    private static func flow(_ pieces: [Piece], inner: Double) -> Flow {
        var places: [(piece: Piece, x: Double, y: Double)] = []
        places.reserveCapacity(pieces.count)
        var top = 0.0
        var begin = 0
        while begin < pieces.count {
            // One row: as many as fit, and always at least one.
            var end = begin
            var cursor = 0.0
            var deepest = 0.0
            while end < pieces.count, end == begin || cursor + pieces[end].width <= inner + 0.001 {
                cursor += pieces[end].width + gap
                deepest = max(deepest, pieces[end].depth)
                end += 1
            }
            var x = 0.0
            for piece in pieces[begin..<end] {
                places.append((piece, x, top + deepest - piece.depth))
                x += piece.width + gap
            }
            top += deepest + gap
            begin = end
        }
        return (places, max(emptyRow, top - gap))
    }

    private static func place(_ groups: [Group], _ flowed: [Flow], columns: Int, columnWidth: Double) -> Placement {
        var used = [Double](repeating: 0, count: columns)
        var nameEnds = [Double](repeating: 0, count: columns)
        var trays: [DeskScene.Tray] = []
        var columnOf: [Int] = []
        for (group, flow) in zip(groups, flowed) {
            let depth = flow.depth + 2 * padding + labelStrip
            let column = used.indices.min { used[$0] < used[$1] } ?? 0
            let x = margin + Double(column) * (columnWidth + trayGap)
            let y = margin + used[column] + (used[column] > 0 ? clearance(flow.places, nameEnds: nameEnds[column]) : 0)
            used[column] = y - margin + depth
            nameEnds[column] = labelInset + labelLength(group)
            trays.append(DeskScene.Tray(
                id: group.id, title: group.title, count: group.pieces.count, x: x, y: y, w: columnWidth, d: depth, isNew: group.id == "new"))
            columnOf.append(column)
        }
        return Placement(
            trays: trays, columnOf: columnOf, columns: columns,
            width: 2 * margin + Double(columns) * columnWidth + Double(columns - 1) * trayGap,
            depth: 2 * margin + (used.max() ?? 0))
    }

    /// Sets the machines down on the trays of the arrangement that won.
    private static func build(_ placement: Placement, _ flowed: [Flow]) -> DeskScene {
        var perColumn = [[DeskScene.Spot]](repeating: [], count: placement.columns)
        var top = 0.0
        for (index, tray) in placement.trays.enumerated() {
            for place in flowed[index].places {
                let x = tray.x + padding + place.x, y = tray.y + padding + place.y
                perColumn[placement.columnOf[index]].append(
                    DeskScene.Spot(id: place.piece.item.id, kind: place.piece.item.kind, tray: tray.id, x: x, y: y))
                top = min(top, (x + y) / 2 - trayTop - place.piece.height)
            }
        }
        return DeskScene(
            width: placement.width, depth: placement.depth, top: top, trays: placement.trays, spots: perColumn.flatMap { $0 })
    }
}
