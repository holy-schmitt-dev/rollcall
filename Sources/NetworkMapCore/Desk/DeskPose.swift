import Foundation

/// What is known about one device that changes how its machine looks.
public struct MachineFacts: Sendable, Equatable {
    public var answering: Bool
    public var replyMs: Double?
    /// When the device was last heard from. A later time than before is an answer, and the machine flashes.
    public var lastSeen: Date
    public var kind: DeviceKind

    public init(answering: Bool, replyMs: Double?, lastSeen: Date, kind: DeviceKind) {
        self.answering = answering
        self.replyMs = replyMs
        self.lastSeen = lastSeen
        self.kind = kind
    }
}

/// How one machine is drawn at one instant.
public struct MachinePose: Sendable, Equatable {
    public var x: Double
    public var y: Double
    /// Height above its tray; below zero while it rises into place.
    public var lift: Double
    public var opacity: Double
    /// 0 dark, 1 answering, up to 1.6 at the top of a flash.
    public var glow: Double
    /// 0 to 1: how far it has stepped back because the filter picked other machines.
    public var dim: Double
    /// 1 at rest, 0 at the instant it turns into another machine.
    public var squash: Double
    public var shownKind: DeviceKind
    /// The side it is showing: how many quarter turns it has gone round with the desk. `x` and `y` are
    /// the corner of the machine as shown.
    public var facing = 0
    /// How much of the selection ring is drawn, and how far its name tag has popped.
    public var plate: Double
    public var tag: Double
    /// Idle: what its screen gains or loses, within ±0.06.
    public var flicker: Double
    /// Idle: how bright its small lights are, 0 to 1.
    public var breath: Double
}

/// Every duration and distance of the desk's motion, in seconds and desk units.
public enum DeskTiming {
    public static let step = 0.035
    public static let firstPicture = 1.5
    public static let rise = 0.35
    public static let riseFrom = -3.0
    public static let drop = 0.5
    public static let dropHeight = 14.0
    public static let bounce = 0.22
    public static let bounceHeight = 1.1
    public static let flash = 0.5
    public static let flashPeak = 0.6
    public static let flashPerReplyMs = 1.0 / 400
    public static let flashMost = 3.0
    public static let flashLatest = 1.0
    public static let dark = 0.6
    public static let wake = 0.25
    public static let turn = 0.5
    public static let pick = 0.25
    public static let pickLift = 2.5
    public static let filter = 0.3
    public static let filterLift = 1.5
    public static let leave = 0.8
    public static let move = 0.45
    /// How long the desk takes to swing round a quarter turn.
    public static let swing = 0.6
    public static let hover = 0.12
    public static let hoverLift = 0.8
    public static let flicker = 0.06
    public static let breath = 4.0
}

/// One number on its way from where it was to where it should be, easing out.
struct Glide: Sendable, Equatable {
    var from: Double
    var to: Double
    var start = Date.distantPast
    var length: TimeInterval = 0

    init(_ value: Double) {
        from = value
        to = value
    }

    func value(at now: Date) -> Double {
        guard length > 0 else { return to }
        let progress = now.timeIntervalSince(start) / length
        if progress >= 1 { return to }
        if progress <= 0 { return from }
        let left = 1 - progress
        return from + (to - from) * (1 - left * left * left)
    }

    var end: Date { length > 0 ? start.addingTimeInterval(length) : .distantPast }

    /// Heads for a new value from wherever it is now, so a change of mind midway does not jump.
    mutating func aim(_ target: Double, at now: Date, over length: TimeInterval) {
        guard target != to else { return }
        let current = value(at: now)
        from = current
        to = target
        start = now
        self.length = length
    }
}

/// A turn of the whole desk that is under way. Everything is where it will stand; the swing says how
/// far round from there it is shown right now.
public struct DeskSwing: Sendable, Equatable {
    /// How far there is still to go, in radians. It reaches 0 as the desk comes to rest.
    public var angle: Double
    /// 0 as the turn starts, 1 as it ends.
    public var progress: Double
    /// The middle of the desk as it will stand.
    public var centreX: Double
    public var centreY: Double
    /// The edge each tray's name is written on stays in front all the way round, so the name rides with
    /// its tray. Otherwise that edge goes round the back and the name is written afresh.
    public var nameRides = true

    /// A point of the desk as it will stand, where it is shown right now. The desk is shown about
    /// `aboutX`, `y`: the middle of the desk as drawn, which eases from the old middle to the new one.
    public func point(_ x: Double, _ y: Double, aboutX: Double, y aboutY: Double) -> (x: Double, y: Double) {
        let turned = direction(x - centreX, y - centreY)
        return (aboutX + turned.x, aboutY + turned.y)
    }

    /// A direction on the desk as it will stand, as it is shown right now.
    public func direction(_ dx: Double, _ dy: Double) -> (x: Double, y: Double) {
        (dx * cos(angle) - dy * sin(angle), dx * sin(angle) + dy * cos(angle))
    }

    /// Where a machine or tray that will stand at `x`, `y` is shown right now: it keeps its middle on
    /// the swing and does not itself turn.
    public func place(x: Double, y: Double, width: Double, depth: Double, aboutX: Double, y aboutY: Double) -> (x: Double, y: Double) {
        let middle = point(x + width / 2, y + depth / 2, aboutX: aboutX, y: aboutY)
        return (middle.x - width / 2, middle.y - depth / 2)
    }
}
