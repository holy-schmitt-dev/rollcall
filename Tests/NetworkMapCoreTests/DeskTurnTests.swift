import Foundation
import Testing
@testable import NetworkMapCore

private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }

/// True when `later`, listed after `earlier`, in fact stands behind it and would be drawn over it.
private func wrongWayRound(_ earlier: Cuboid, _ later: Cuboid) -> Bool {
    func behind(_ a: Cuboid, _ b: Cuboid) -> Bool {
        a.x + a.w <= b.x + 1e-9 || a.y + a.d <= b.y + 1e-9 || a.z + a.h <= b.z + 1e-9
    }
    return behind(later, earlier) && !behind(earlier, later)
}

@Suite struct MachineTurnTests {
    private let kinds = DeviceKind.choices + [.unknown]

    private func boxes(_ shape: MachineShape) -> [Cuboid] {
        shape.parts.compactMap { if case .box(let box) = $0 { box } else { nil } }
    }

    private func marks(_ shape: MachineShape) -> [FaceMark] {
        shape.parts.compactMap { if case .mark(let mark) = $0 { mark } else { nil } }
    }

    @Test func aQuarterTurnSwapsTheFootprintAndKeepsEveryBox() {
        for kind in kinds {
            let shape = MachineShape.of(kind)
            for facing in 0...3 {
                let turned = MachineShape.of(kind, facing: facing)
                #expect(near(turned.width, facing % 2 == 0 ? shape.width : shape.depth), "\(kind) \(facing)")
                #expect(near(turned.depth, facing % 2 == 0 ? shape.depth : shape.width), "\(kind) \(facing)")
                #expect(near(turned.height, shape.height), "\(kind) \(facing)")
                #expect(boxes(turned).count == boxes(shape).count, "\(kind) \(facing)")
                for box in boxes(turned) {
                    #expect(box.x > -1e-9 && box.y > -1e-9 && box.x + box.w < turned.width + 1e-9 && box.y + box.d < turned.depth + 1e-9)
                }
            }
            #expect(MachineShape.of(kind, facing: 4) == shape)
            #expect(MachineShape.of(kind, facing: -1) == MachineShape.of(kind, facing: 3))
        }
    }

    @Test func theFrontComesRoundToTheRightAndThenGoesOutOfSight() {
        for kind in kinds {
            let front = marks(MachineShape.of(kind))
            #expect(front.allSatisfy { $0.face == .left }, "\(kind)")
            let once = marks(MachineShape.of(kind, facing: 1))
            #expect(once.count == front.count && once.allSatisfy { $0.face == .right }, "\(kind)")
            #expect(marks(MachineShape.of(kind, facing: 2)).isEmpty, "\(kind)")
            #expect(marks(MachineShape.of(kind, facing: 3)).isEmpty, "\(kind)")
        }
    }

    @Test func aDetailStaysInTheMiddleOfTheFaceItIsOn() throws {
        let camera = MachineShape.of(.camera, facing: 1)
        let mark = try #require(marks(camera).first)
        let face = mark.box.right
        let middle = DeskPoint(face.map(\.x).reduce(0, +) / 4, face.map(\.y).reduce(0, +) / 4)
        let drawn = mark.point(0.5, 0.5)
        #expect(near(drawn.x, middle.x) && near(drawn.y, middle.y))
        // Left to right on the face is still left to right on the drawing: nothing is mirrored.
        #expect(mark.point(1, 0.5).x > mark.point(0, 0.5).x)
    }

    @Test func aTurnedMachineIsDrawnBackToFront() {
        for kind in kinds {
            for facing in 1...3 {
                let list = boxes(MachineShape.of(kind, facing: facing))
                for later in list.indices {
                    for earlier in 0..<later {
                        #expect(!wrongWayRound(list[earlier], list[later]), "\(kind) facing \(facing): box \(later) before \(earlier)")
                    }
                }
            }
        }
    }

    @Test func aDetailIsDrawnStraightAfterTheBoxItIsOn() {
        for kind in kinds {
            let parts = MachineShape.of(kind, facing: 1).parts
            for (index, part) in parts.enumerated() {
                guard case .mark(let mark) = part else { continue }
                let owner = parts[..<index].last { if case .box = $0 { true } else { false } }
                guard case .box(let box)? = owner else {
                    Issue.record("\(kind): a detail with no box before it")
                    continue
                }
                // The detail lies on the right face of the box drawn just before it.
                #expect(near(mark.box.x + mark.box.w, box.x + box.w), "\(kind)")
            }
        }
    }

    @Test func aSpunTopFaceTurnsItsSquareWithTheBox() {
        let box = Cuboid(0, 0, 0, 6, 4, 2)
        var mark = FaceMark(face: .top, box: box, marks: [])
        let corner = mark.point(0, 0)
        #expect(near(corner.x, Iso.point(0, 0, 2).x) && near(corner.y, Iso.point(0, 0, 2).y))
        mark.spin = 1
        let spun = mark.point(0, 0), across = mark.point(1, 0)
        #expect(near(spun.x, Iso.point(0, 4, 2).x) && near(spun.y, Iso.point(0, 4, 2).y))
        #expect(near(across.x, Iso.point(0, 0, 2).x) && near(across.y, Iso.point(0, 0, 2).y))
        mark.spin = 2
        #expect(near(mark.point(0, 0).x, Iso.point(6, 4, 2).x) && near(mark.point(1, 1).y, Iso.point(0, 0, 2).y))
    }
}

@Suite struct DeskTurnTests {
    private func items() -> [DeskItem] {
        let kinds: [DeviceKind] = [.router, .fridge, .television, .camera, .plug, .phone, .laptop, .unknown, .oven, .printer]
        return (0..<34).map { index in
            DeskItem(
                id: "d\(index)", maker: ["Acme", "Hooli", nil, "Initech"][index % 4], kind: kinds[index % kinds.count],
                isNew: index == 33, order: UInt32(index))
        }
    }

    @Test func noTurnAndFourTurnsAreTheDeskAsItWasLaidOut() {
        let scene = DeskLayout.scene(for: items())
        #expect(scene.turned(0) == scene)
        #expect(scene.turned(4) == scene)
        #expect(scene.turned(-1) == scene.turned(3))
    }

    @Test func aQuarterTurnSwapsTheDeskAndTurnsEveryMachine() {
        let scene = DeskLayout.scene(for: items())
        for turns in 1...3 {
            let turned = scene.turned(turns)
            #expect(near(turned.width, turns % 2 == 0 ? scene.width : scene.depth))
            #expect(near(turned.depth, turns % 2 == 0 ? scene.depth : scene.width))
            #expect(turned.spots.count == scene.spots.count)
            #expect(Set(turned.spots.map(\.id)) == Set(scene.spots.map(\.id)))
            #expect(turned.spots.allSatisfy { $0.facing == turns })
            #expect(turned.trays.map(\.id) == scene.trays.map(\.id))
            #expect(turned.trays.allSatisfy { $0.nameOnRight == (turns % 2 == 1) })
        }
    }

    @Test func turnedMachinesStayOnTheirTraysClearOfEachOtherAndOfTheName() {
        let scene = DeskLayout.scene(for: items())
        for turns in 0...3 {
            let turned = scene.turned(turns)
            let trays = Dictionary(uniqueKeysWithValues: turned.trays.map { ($0.id, $0) })
            for spot in turned.spots {
                let tray = trays[spot.tray]!
                let box = spot.bounds
                let label = "turn \(turns) \(spot.id)"
                #expect(box.x >= tray.x + DeskLayout.padding - 1e-6, "\(label)")
                #expect(box.y >= tray.y + DeskLayout.padding - 1e-6, "\(label)")
                // The strip the tray's name is written on is left clear, on whichever front edge it is.
                let strip = DeskLayout.padding + DeskLayout.labelStrip
                let right = tray.x + tray.w - (tray.nameOnRight ? strip : DeskLayout.padding)
                let front = tray.y + tray.d - (tray.nameOnRight ? DeskLayout.padding : strip)
                #expect(box.x + box.w <= right + 1e-6, "\(label)")
                #expect(box.y + box.d <= front + 1e-6, "\(label)")
            }
            for one in turned.spots.indices {
                for other in turned.spots.indices where other > one {
                    let a = turned.spots[one].bounds, b = turned.spots[other].bounds
                    let apart = a.x + a.w <= b.x + 1e-6 || b.x + b.w <= a.x + 1e-6 || a.y + a.d <= b.y + 1e-6 || b.y + b.d <= a.y + 1e-6
                    #expect(apart, "turn \(turns): \(turned.spots[one].id) and \(turned.spots[other].id) overlap")
                }
            }
        }
    }

    @Test func aTurnedDeskIsDrawnBackToFront() {
        let scene = DeskLayout.scene(for: items())
        for turns in 1...3 {
            let list = scene.turned(turns).spots.map(\.bounds)
            for later in list.indices {
                for earlier in 0..<later {
                    #expect(!wrongWayRound(list[earlier], list[later]), "turn \(turns): spot \(later) before \(earlier)")
                }
            }
        }
    }

    @Test func theHighestPointIsMeasuredAfresh() {
        let turned = DeskLayout.scene(for: items()).turned(1)
        let highest = turned.spots.map { ($0.x + $0.y) / 2 - DeskLayout.trayTop - $0.bounds.h }.min() ?? 0
        #expect(near(turned.top, min(0, highest)))
    }

    @Test func aClickFindsTheTurnedMachine() throws {
        let turned = DeskLayout.scene(for: items()).turned(1)
        let spot = try #require(turned.spots.last)
        let box = spot.bounds
        let middle = Iso.point(box.x + box.w / 2, box.y + box.d / 2, box.z + box.h)
        #expect(turned.spot(at: middle)?.id == spot.id)
    }
}

@Suite struct DeskSwingTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 5000)
    private func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

    private func items() -> [DeskItem] {
        let kinds: [DeviceKind] = [.router, .fridge, .television, .camera, .plug, .phone]
        return (0..<12).map { DeskItem(id: "d\($0)", maker: ["Acme", "Hooli"][$0 % 2], kind: kinds[$0 % kinds.count], isNew: false, order: UInt32($0)) }
    }

    private func facts(_ items: [DeskItem]) -> [String: MachineFacts] {
        Dictionary(uniqueKeysWithValues: items.map { ($0.id, MachineFacts(answering: true, replyMs: 20, lastSeen: at(-500), kind: $0.kind)) })
    }

    private func settled() -> (stage: DeskStage, scene: DeskScene) {
        var stage = DeskStage()
        let scene = DeskLayout.scene(for: items())
        stage.update(scene: scene, facts: facts(items()), selected: nil, filter: nil, at: at(-100))
        return (stage, scene)
    }

    /// The middle of each machine as it is shown at one instant.
    private func middles(_ stage: DeskStage, at now: Date, about centre: (Double, Double)) -> [String: (x: Double, y: Double)] {
        let swing = stage.swing(at: now)
        var result: [String: (x: Double, y: Double)] = [:]
        for track in stage.tracks {
            let pose = track.pose(at: now)
            let shape = MachineShape.of(pose.shownKind, facing: pose.facing)
            let place: (x: Double, y: Double) = swing?.place(
                x: pose.x, y: pose.y, width: shape.width, depth: shape.depth, aboutX: centre.0, y: centre.1) ?? (x: pose.x, y: pose.y)
            result[track.id] = (place.x + shape.width / 2, place.y + shape.depth / 2)
        }
        return result
    }

    @Test func aDeskAtRestIsNotSwinging() {
        let (stage, _) = settled()
        #expect(stage.swing(at: t0) == nil)
    }

    @Test func aTurnStartsWithEveryMachineWhereItStoodAndEndsWithItRoundTheCorner() {
        var (stage, scene) = settled()
        let before = middles(stage, at: t0, about: (scene.width / 2, scene.depth / 2))
        let turned = scene.turned(1)
        stage.update(scene: turned, facts: facts(items()), selected: nil, filter: nil, turned: 1, at: t0)
        // At the first instant nothing has moved on the drawing: the desk is still shown about its old middle.
        let start = middles(stage, at: t0, about: (scene.width / 2, scene.depth / 2))
        for (id, was) in before {
            #expect(near(start[id]!.x, was.x) && near(start[id]!.y, was.y), "\(id)")
        }
        #expect(stage.tracks.allSatisfy { !$0.isLeaving && $0.pose(at: t0).opacity == 1 })
        let end = middles(stage, at: at(DeskTiming.swing + 0.01), about: (turned.width / 2, turned.depth / 2))
        for spot in turned.spots {
            let box = spot.bounds
            #expect(near(end[spot.id]!.x, box.x + box.w / 2) && near(end[spot.id]!.y, box.y + box.d / 2), "\(spot.id)")
        }
        #expect(stage.swing(at: at(DeskTiming.swing + 0.01)) == nil)
        #expect(stage.busyUntil >= at(DeskTiming.swing))
    }

    @Test func partWayRoundEveryMachineIsAsFarFromTheMiddleAsItStarted() throws {
        var (stage, scene) = settled()
        let before = middles(stage, at: t0, about: (0, 0))
        stage.update(scene: scene.turned(1), facts: facts(items()), selected: nil, filter: nil, turned: 1, at: t0)
        let now = at(DeskTiming.swing * 0.4)
        let swing = try #require(stage.swing(at: now))
        #expect(swing.angle > 0.1 && swing.angle < .pi / 2 - 0.1)
        #expect(swing.progress > 0 && swing.progress < 1)
        let midway = middles(stage, at: now, about: (0, 0))
        for (id, was) in before {
            // A swing, not a slide: the distance from the middle of the desk does not change on the way.
            let far = ((was.x - scene.width / 2) * (was.x - scene.width / 2) + (was.y - scene.depth / 2) * (was.y - scene.depth / 2)).squareRoot()
            let place = midway[id]!
            #expect(abs((place.x * place.x + place.y * place.y).squareRoot() - far) < 1e-6, "\(id)")
        }
    }

    @Test func machinesShowTheSideTheyHadUntilHalfWayRound() {
        var (stage, scene) = settled()
        stage.update(scene: scene.turned(1), facts: facts(items()), selected: nil, filter: nil, turned: 1, at: t0)
        #expect(stage.tracks.allSatisfy { $0.pose(at: at(DeskTiming.swing * 0.3)).facing == 0 })
        #expect(stage.tracks.allSatisfy { $0.pose(at: at(DeskTiming.swing * 0.7)).facing == 1 })
        #expect(stage.tracks.allSatisfy { $0.pose(at: at(DeskTiming.swing * 0.3)).squash == 1 })
    }

    @Test func traysSwingWithTheDesk() {
        var (stage, scene) = settled()
        let turned = scene.turned(1)
        stage.update(scene: turned, facts: facts(items()), selected: nil, filter: nil, turned: 1, at: t0)
        // A tray is already the shape it will be; the swing is what shows it on its way round.
        for tray in turned.trays {
            let pose = stage.trays.first { $0.id == tray.id }!.pose(at: t0)
            #expect(near(pose.x, tray.x) && near(pose.y, tray.y) && near(pose.w, tray.w) && near(pose.d, tray.d), "\(tray.id)")
            #expect(pose.nameOnRight)
            #expect(pose.opacity == 1)
        }
    }

    @Test func aHalfTurnMovesMachinesBackToMakeRoomForTheNameAsItSwings() {
        var (stage, scene) = settled()
        let turned = scene.turned(2)
        stage.update(scene: turned, facts: facts(items()), selected: nil, filter: nil, turned: 2, at: t0)
        let spot = turned.spots[0]
        let track = stage.tracks.first { $0.id == spot.id }!
        // It starts where a plain half turn puts it and ends the width of the name strip further back.
        #expect(near(track.pose(at: t0).y, spot.y + DeskLayout.labelStrip))
        #expect(near(track.pose(at: at(1)).y, spot.y))
    }

    @Test func aSecondTurnBeforeTheFirstIsOverCarriesOnFromWhereTheDeskIs() throws {
        var (stage, scene) = settled()
        stage.update(scene: scene.turned(1), facts: facts(items()), selected: nil, filter: nil, turned: 1, at: t0)
        let midway = at(DeskTiming.swing / 2)
        let left = try #require(stage.swing(at: midway)).angle
        stage.update(scene: scene.turned(2), facts: facts(items()), selected: nil, filter: nil, turned: 1, at: midway)
        #expect(near(try #require(stage.swing(at: midway)).angle, left + .pi / 2))
    }

    @Test func aTraysNameRidesRoundOnlyWhileItsEdgeStaysInFront() throws {
        var (stage, scene) = settled()
        // From the start to one quarter turn the name's edge comes round from front-left to front-right.
        stage.update(scene: scene.turned(1), facts: facts(items()), selected: nil, filter: nil, turned: 1, at: t0)
        #expect(try #require(stage.swing(at: t0)).nameRides)
        // One more and that edge has gone round the back: the name is written afresh on the other side.
        stage.update(scene: scene.turned(2), facts: facts(items()), selected: nil, filter: nil, turned: 1, at: at(5))
        #expect(!(try #require(stage.swing(at: at(5))).nameRides))
        // And back again the other way.
        stage.update(scene: scene.turned(1), facts: facts(items()), selected: nil, filter: nil, turned: -1, at: at(10))
        #expect(!(try #require(stage.swing(at: at(10))).nameRides))
        stage.update(scene: scene, facts: facts(items()), selected: nil, filter: nil, turned: -1, at: at(15))
        let back = try #require(stage.swing(at: at(15)))
        #expect(back.nameRides && back.angle < 0)
    }

    @Test func theFitCanBeWorkedOutFromTheEdgesOfAnyDrawing() {
        let scene = DeskLayout.scene(for: items())
        let usual = DeskFit.fitting(scene, width: 900, height: 500)
        let bottom: Double = (scene.width + scene.depth) * 0.5 + DeskLayout.slab
        let same = DeskFit.fitting(
            left: -scene.depth * 0.866, right: scene.width * 0.866, top: scene.top - 10, bottom: bottom, width: 900, height: 500)
        #expect(usual == same)
        // A drawing twice as wide is shown at most half as large.
        let wide = DeskFit.fitting(left: -400, right: 400, top: -10, bottom: 100, width: 900, height: 500)
        let wider = DeskFit.fitting(left: -800, right: 800, top: -10, bottom: 100, width: 900, height: 500)
        #expect(abs(wider.scale - wide.scale / 2) < 1e-9)
    }

    @Test func withReduceMotionATurnIsThereAtOnce() {
        var (stage, scene) = settled()
        let turned = scene.turned(1)
        stage.update(scene: turned, facts: facts(items()), selected: nil, filter: nil, turned: 1, at: t0)
        #expect(stage.swing(at: t0, reduceMotion: true) == nil)
        for spot in turned.spots {
            let pose = stage.tracks.first { $0.id == spot.id }!.pose(at: t0, reduceMotion: true)
            #expect(near(pose.x, spot.x) && near(pose.y, spot.y) && pose.facing == 1, "\(spot.id)")
        }
    }

    @Test func aMachineOnItsWayOutSwingsRoundWithTheRest() {
        var (stage, scene) = settled()
        let fewer = Array(items().dropLast())
        let smaller = DeskLayout.scene(for: fewer)
        stage.update(scene: smaller, facts: facts(fewer), selected: nil, filter: nil, at: at(-0.2))
        let going = stage.tracks.first { $0.isLeaving }!
        let was = going.pose(at: at(-0.2))
        stage.update(scene: smaller.turned(1), facts: facts(fewer), selected: nil, filter: nil, turned: 1, at: t0)
        let now = stage.tracks.first { $0.isLeaving }!.pose(at: t0)
        let shape = MachineShape.of(was.shownKind)
        // One quarter turn of the desk it stood on, by its middle: x becomes y, and y is measured from the
        // other side. It still shows the side it had.
        #expect(now.facing == 0)
        #expect(near(now.x + shape.width / 2, was.y + shape.depth / 2))
        #expect(near(now.y + shape.depth / 2, smaller.width - was.x - shape.width / 2))
        _ = scene
    }
}
