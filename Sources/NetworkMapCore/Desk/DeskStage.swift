import Foundation

/// One machine's motion: where it is heading, what it is in the middle of, and how it looks at any instant.
public struct MachineTrack: Sendable, Identifiable {
    enum Entrance: Sendable {
        /// It was there all along and has only now been found: fades in while rising into place.
        case rise(Date)
        /// It has just joined the network: drops in from above and settles.
        case drop(Date)
    }

    struct Flash: Sendable {
        var start: Date
        var length: TimeInterval

        /// A flash starts when the answer came back and lasts longer for a slow answer.
        init(replyMs: Double?, after now: Date) {
            let reply = max(replyMs ?? 0, 0)
            start = now.addingTimeInterval(min(DeskTiming.flashLatest, reply / 1000))
            length = min(DeskTiming.flashMost, DeskTiming.flash + reply * DeskTiming.flashPerReplyMs)
        }

        init(start: Date, replyMs: Double?) {
            self.init(replyMs: replyMs, after: start)
            self.start = start
        }
    }

    public fileprivate(set) var id: String
    public fileprivate(set) var tray: String
    public fileprivate(set) var kind: DeviceKind
    var was: DeviceKind
    var turned = Date.distantPast
    /// The side it will show once any swing is over, the side it showed before, and when the swing began.
    var facing: Int
    var wasFacing: Int
    var spun = Date.distantPast
    var entrance: Entrance
    var x: Glide
    var y: Glide
    var lift = Glide(0)
    var dim = Glide(0)
    var plate = Glide(0)
    var hover = Glide(0)
    var lit: Glide
    var flash: Flash?
    var left: Date?
    var lastSeen: Date
    let seed: Double

    /// It is no longer on the network and is fading off the desk.
    public var isLeaving: Bool { left != nil }

    init(spot: DeskScene.Spot, kind: DeviceKind, answering: Bool, lastSeen: Date, entrance: Entrance) {
        id = spot.id
        tray = spot.tray
        self.kind = kind
        was = kind
        facing = spot.facing
        wasFacing = spot.facing
        self.entrance = entrance
        x = Glide(spot.x)
        y = Glide(spot.y)
        lit = Glide(answering ? 1 : 0)
        self.lastSeen = lastSeen
        // The same machine always flickers the same way; two machines never in step.
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in spot.id.utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        seed = Double(hash % 10_007) / 10_007
    }

    /// When the last thing this machine is in the middle of ends.
    var end: Date {
        var latest = max(
            x.end, y.end, lift.end, dim.end, plate.end, hover.end, lit.end, turned.addingTimeInterval(DeskTiming.turn),
            spun.addingTimeInterval(DeskTiming.swing))
        switch entrance {
        case .rise(let start): latest = max(latest, start.addingTimeInterval(DeskTiming.rise))
        case .drop(let start): latest = max(latest, start.addingTimeInterval(DeskTiming.drop + DeskTiming.bounce))
        }
        if let flash { latest = max(latest, flash.start.addingTimeInterval(flash.length)) }
        if let left { latest = max(latest, left.addingTimeInterval(DeskTiming.leave)) }
        return latest
    }

    /// With Reduce Motion nothing travels: places, heights and shapes are where they will end up, and only
    /// brightness and opacity change over time.
    public func pose(at now: Date, reduceMotion: Bool = false) -> MachinePose {
        var opacity = 1.0
        var offset = 0.0
        switch entrance {
        case .rise(let start):
            let progress = min(max(now.timeIntervalSince(start) / DeskTiming.rise, 0), 1)
            let eased = 1 - (1 - progress) * (1 - progress) * (1 - progress)
            opacity = eased
            offset = DeskTiming.riseFrom * (1 - eased)
        case .drop(let start):
            let since = now.timeIntervalSince(start)
            let progress = min(max(since / DeskTiming.drop, 0), 1)
            opacity = min(1, progress / 0.3)
            if progress < 1 {
                offset = DeskTiming.dropHeight * (1 - progress * progress)
            } else {
                let bounce = (since - DeskTiming.drop) / DeskTiming.bounce
                offset = bounce < 1 ? DeskTiming.bounceHeight * sin(.pi * bounce) : 0
            }
        }
        if let left { opacity *= 1 - min(max(now.timeIntervalSince(left) / DeskTiming.leave, 0), 1) }

        let lit = self.lit.value(at: now)
        var glow = lit
        if let flash {
            let progress = now.timeIntervalSince(flash.start) / flash.length
            if progress >= 0, progress < 1 { glow += DeskTiming.flashPeak * (1 - progress) * (1 - progress) }
        }
        let picked = plate.value(at: now)
        let turn = now.timeIntervalSince(turned) / DeskTiming.turn
        let turning = !reduceMotion && turn >= 0 && turn < 1
        let seconds = now.timeIntervalSinceReferenceDate
        let wave = 0.6 * sin(2 * .pi * (0.9 * seconds + seed)) + 0.4 * sin(2 * .pi * (2.7 * seconds + 3 * seed))
        let shownKind = turning && turn < 0.5 ? was : kind
        let shownFacing = shows(at: now, reduceMotion: reduceMotion)
        // Until half way round it still shows the side it had, standing on the middle of its spot.
        var inset = (x: 0.0, y: 0.0)
        if shownFacing != facing {
            let rest = MachineShape.of(kind, facing: facing), shown = MachineShape.of(shownKind, facing: shownFacing)
            inset = ((rest.width - shown.width) / 2, (rest.depth - shown.depth) / 2)
        }
        return MachinePose(
            x: (reduceMotion ? x.to : x.value(at: now)) + inset.x,
            y: (reduceMotion ? y.to : y.value(at: now)) + inset.y,
            lift: reduceMotion
                ? lift.to
                : lift.value(at: now) + hover.value(at: now) * DeskTiming.hoverLift * (1 - picked) + offset,
            opacity: opacity,
            glow: glow,
            dim: dim.value(at: now),
            squash: turning ? abs(cos(.pi * turn)) : 1,
            shownKind: shownKind,
            facing: shownFacing,
            plate: picked,
            tag: picked,
            flicker: reduceMotion ? 0 : DeskTiming.flicker * lit * wave,
            breath: reduceMotion ? 1 : 0.5 + 0.5 * sin(2 * .pi * (seconds / DeskTiming.breath + seed)))
    }
}

extension MachineTrack {
    /// The side it shows at an instant: the one it had until the desk is half way round.
    func shows(at now: Date, reduceMotion: Bool = false) -> Int {
        reduceMotion || now.timeIntervalSince(spun) >= DeskTiming.swing / 2 ? facing : wasFacing
    }

    /// Goes round with the desk it stands on, `width` by `depth` before the turn.
    mutating func spin(by turns: Int, width: Double, depth: Double, at now: Date) {
        let shape = MachineShape.of(kind, facing: facing)
        let rect = Cuboid(x.value(at: now), y.value(at: now), 0, shape.width, shape.depth, 0).turned(turns, width: width, depth: depth)
        wasFacing = shows(at: now)
        facing = Depth.turns(facing + turns)
        spun = now
        x = Glide(rect.x)
        y = Glide(rect.y)
    }
}

/// How one tray is drawn at one instant.
public struct TrayPose: Sendable, Equatable {
    public var id: String
    public var title: String
    public var count: Int
    public var isNew: Bool
    public var x, y, w, d: Double
    public var opacity: Double
    /// Its name is written along its front-right edge instead of its front-left one.
    public var nameOnRight = false
}

/// One tray's motion: it slides and resizes to where the desk now has it, fades in when it is first
/// needed and out when it no longer is.
public struct TrayTrack: Sendable, Identifiable {
    public let id: String
    var title: String
    var count: Int
    var isNew: Bool
    var nameOnRight: Bool
    var x: Glide
    var y: Glide
    var w: Glide
    var d: Glide
    var shown = Glide(1)
    var left: Date?

    /// No device stands on it any more and it is fading off the desk.
    public var isLeaving: Bool { left != nil }

    init(_ tray: DeskScene.Tray) {
        id = tray.id
        title = tray.title
        count = tray.count
        isNew = tray.isNew
        nameOnRight = tray.nameOnRight
        x = Glide(tray.x)
        y = Glide(tray.y)
        w = Glide(tray.w)
        d = Glide(tray.d)
    }

    /// Goes round with the desk it lies on, `width` by `depth` before the turn.
    mutating func spin(by turns: Int, width: Double, depth: Double, at now: Date) {
        let rect = Cuboid(x.value(at: now), y.value(at: now), 0, w.value(at: now), d.value(at: now), 0)
            .turned(turns, width: width, depth: depth)
        x = Glide(rect.x)
        y = Glide(rect.y)
        w = Glide(rect.w)
        d = Glide(rect.d)
    }

    var end: Date { max(x.end, y.end, w.end, d.end, shown.end) }

    /// With Reduce Motion a tray is where it will end up; only its opacity changes over time.
    public func pose(at now: Date, reduceMotion: Bool = false) -> TrayPose {
        TrayPose(
            id: id, title: title, count: count, isNew: isNew,
            x: reduceMotion ? x.to : x.value(at: now), y: reduceMotion ? y.to : y.value(at: now),
            w: reduceMotion ? w.to : w.value(at: now), d: reduceMotion ? d.to : d.value(at: now),
            opacity: shown.value(at: now), nameOnRight: nameOnRight)
    }
}

/// The desk over time. Each update says how things stand now; the stage works out what has to move,
/// flash, fade or turn to get there, and every track can then be asked how it looks at any instant.
public struct DeskStage: Sendable {
    /// In drawing order, back to front. Machines that have left stay, fading, where they stood.
    public private(set) var tracks: [MachineTrack] = []
    /// Trays on their way out first, then the trays of the desk as it now stands.
    public private(set) var trays: [TrayTrack] = []
    /// When the last thing in motion comes to rest. After it only the idle flicker is left.
    public private(set) var busyUntil = Date.distantPast
    private var hovered: String?
    /// The desk as it stood at the last update.
    private var width = 0.0
    private var depth = 0.0
    /// A turn of the desk: when it began and how far round there was to go, in radians.
    private var swingStart = Date.distantPast
    private var swingFrom = 0.0
    private var nameRides = true

    public init() {}

    /// The turn of the desk under way at an instant, if there is one. With Reduce Motion a turn is
    /// there at once.
    public func swing(at now: Date, reduceMotion: Bool = false) -> DeskSwing? {
        guard !reduceMotion, swingFrom != 0 else { return nil }
        let progress = max(now.timeIntervalSince(swingStart) / DeskTiming.swing, 0)
        guard progress < 1 else { return nil }
        // Slow away, quick through the middle, slow to rest: a turntable.
        let eased = progress < 0.5 ? 4 * progress * progress * progress : 1 - pow(2 - 2 * progress, 3) / 2
        return DeskSwing(
            angle: swingFrom * (1 - eased), progress: progress, centreX: width / 2, centreY: depth / 2, nameRides: nameRides)
    }

    /// `renamed` maps the old id of a device to the id it is known by now: its machine stays where it is
    /// instead of one leaving and another arriving. `turned` says how many quarter turns the desk has
    /// gone round since the last update: everything on it swings round to where the scene now has it.
    /// `spotlight` is a set of machines to light wherever they stand, the rest stepping back, the way the
    /// brand filter does for one tray. It outranks the filter; an empty one lights nothing and dims nothing.
    public mutating func update(
        scene: DeskScene, facts: [String: MachineFacts], selected: String?, filter: String?, spotlight: Set<String>? = nil,
        renamed: [String: String] = [:], turned quarters: Int = 0, at now: Date
    ) {
        let inLight = spotlight.flatMap { $0.isEmpty ? nil : $0 }
        if quarters != 0, !tracks.isEmpty || !trays.isEmpty {
            // Everything is put where a plain turn of the old desk leaves it; from there the swing brings
            // it round on the drawing, and anything the new arrangement has elsewhere slides the rest.
            let left = swing(at: now)?.angle ?? 0
            for index in tracks.indices { tracks[index].spin(by: quarters, width: width, depth: depth, at: now) }
            for index in trays.indices { trays[index].spin(by: quarters, width: width, depth: depth, at: now) }
            swingFrom = left + Double(quarters) * .pi / 2
            swingStart = now
            // The name's edge stays in front from the start to a quarter turn left, and from a half turn to
            // three quarters: a single step that begins with the name on the front-left edge and goes left,
            // or begins on the front-right edge and goes right.
            let onRight = trays.first?.nameOnRight ?? false
            nameRides = abs(quarters) == 1 && (quarters == 1) != onRight
        }
        width = scene.width
        depth = scene.depth
        let present = Set(scene.spots.map(\.id))
        if !renamed.isEmpty {
            var standing = Set(tracks.lazy.filter { !$0.isLeaving }.map(\.id))
            for index in tracks.indices where !tracks[index].isLeaving {
                guard let new = renamed[tracks[index].id], present.contains(new), standing.insert(new).inserted else { continue }
                tracks[index].id = new
            }
            if let old = hovered, let new = renamed[old] { hovered = new }
        }
        slideTrays(to: scene, at: now)

        var known: [String: MachineTrack] = [:]
        // Machines on their way out are drawn just before the machine that used to follow them.
        var ahead: [String: [MachineTrack]] = [:]
        var going: [MachineTrack] = []
        for var old in tracks {
            if present.contains(old.id) {
                if !old.isLeaving { known[old.id] = old }
                ahead[old.id, default: []].append(contentsOf: going)
                going = []
                continue
            }
            if old.left == nil { old.left = now }
            if let left = old.left, now.timeIntervalSince(left) >= DeskTiming.leave { continue }
            going.append(old)
        }

        // Only a device on the New tray has just joined the network. Any other machine that is not on the
        // desk yet was there all along and has only now been found: those come up one after another.
        let arrivals = Set(scene.trays.lazy.filter(\.isNew).map(\.id))
        let found = scene.spots.lazy.filter { known[$0.id] == nil && !arrivals.contains($0.tray) }.count
        let step = min(DeskTiming.step, (DeskTiming.firstPicture - DeskTiming.rise) / Double(max(found - 1, 1)))
        var risen = 0

        var next: [MachineTrack] = []
        next.reserveCapacity(scene.spots.count + going.count)
        for spot in scene.spots {
            next.append(contentsOf: ahead[spot.id] ?? [])
            let fact = facts[spot.id]
            let answering = fact?.answering ?? false
            let kind = fact?.kind ?? spot.kind
            var track: MachineTrack
            if var old = known[spot.id] {
                old.x.aim(spot.x, at: now, over: DeskTiming.move)
                old.y.aim(spot.y, at: now, over: DeskTiming.move)
                old.tray = spot.tray
                if old.facing != spot.facing {
                    old.wasFacing = old.shows(at: now)
                    old.facing = spot.facing
                    old.spun = now
                }
                if old.kind != kind {
                    old.was = old.kind
                    old.kind = kind
                    old.turned = now
                }
                old.lit.aim(answering ? 1 : 0, at: now, over: answering ? DeskTiming.wake : DeskTiming.dark)
                if let fact {
                    if answering, fact.lastSeen > old.lastSeen { old.flash = .init(replyMs: fact.replyMs, after: now) }
                    old.lastSeen = max(old.lastSeen, fact.lastSeen)
                }
                track = old
            } else {
                let arrived = arrivals.contains(spot.tray)
                let entrance: MachineTrack.Entrance = arrived ? .drop(now) : .rise(now.addingTimeInterval(Double(risen) * step))
                if !arrived { risen += 1 }
                track = MachineTrack(spot: spot, kind: kind, answering: answering, lastSeen: fact?.lastSeen ?? now, entrance: entrance)
                // An arrival lights up as it lands.
                if arrived, answering {
                    track.flash = .init(start: now.addingTimeInterval(DeskTiming.drop), replyMs: fact?.replyMs)
                }
            }
            let isPicked = spot.id == selected
            let wasPicked = track.plate.to == 1
            // Nil when nothing is singled out; otherwise whether this machine is one of those that are.
            let singledOut = inLight.map { $0.contains(spot.id) } ?? filter.map { $0 == spot.tray }
            track.lift.aim(
                isPicked ? DeskTiming.pickLift : (singledOut == true ? DeskTiming.filterLift : 0), at: now,
                over: isPicked != wasPicked ? DeskTiming.pick : DeskTiming.filter)
            track.plate.aim(isPicked ? 1 : 0, at: now, over: DeskTiming.pick)
            track.dim.aim(singledOut == false && !isPicked ? 1 : 0, at: now, over: DeskTiming.filter)
            next.append(track)
        }
        next.append(contentsOf: going)
        tracks = next
        settle()
    }

    private mutating func settle() {
        busyUntil = max(
            tracks.map(\.end).max() ?? .distantPast, trays.map(\.end).max() ?? .distantPast,
            swingFrom != 0 ? swingStart.addingTimeInterval(DeskTiming.swing) : .distantPast)
    }

    private mutating func slideTrays(to scene: DeskScene, at now: Date) {
        // Before anything has been drawn the trays are simply there; after that a tray fades in.
        let drawn = !trays.isEmpty || !tracks.isEmpty
        var old = Dictionary(trays.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var staying: [TrayTrack] = []
        for tray in scene.trays {
            var track: TrayTrack
            if let known = old.removeValue(forKey: tray.id) {
                track = known
                track.left = nil
                track.shown.aim(1, at: now, over: DeskTiming.move)
                track.x.aim(tray.x, at: now, over: DeskTiming.move)
                track.y.aim(tray.y, at: now, over: DeskTiming.move)
                track.w.aim(tray.w, at: now, over: DeskTiming.move)
                track.d.aim(tray.d, at: now, over: DeskTiming.move)
                track.title = tray.title
                track.count = tray.count
                track.isNew = tray.isNew
                track.nameOnRight = tray.nameOnRight
            } else {
                track = TrayTrack(tray)
                if drawn {
                    track.shown = Glide(0)
                    track.shown.aim(1, at: now, over: DeskTiming.move)
                }
            }
            staying.append(track)
        }
        // Trays nobody stands on any more fade where they were, under the ones that stay.
        var going: [TrayTrack] = []
        for var track in trays where old[track.id] != nil {
            if track.left == nil {
                track.left = now
                track.shown.aim(0, at: now, over: DeskTiming.move)
            }
            if let left = track.left, now.timeIntervalSince(left) < DeskTiming.move { going.append(track) }
        }
        trays = going + staying
    }

    /// The machine under the pointer rises a little; `nil` when the pointer is over none.
    public mutating func hover(_ id: String?, at now: Date) {
        guard id != hovered else { return }
        hovered = id
        for index in tracks.indices where !tracks[index].isLeaving {
            tracks[index].hover.aim(tracks[index].id == id ? 1 : 0, at: now, over: DeskTiming.hover)
        }
        settle()
    }
}
