import Foundation
import Testing
@testable import NetworkMapCore

@Suite struct DeskMotionTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1000)

    private func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

    private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-5 }

    private func items(_ count: Int, kind: DeviceKind = .unknown) -> [DeskItem] {
        (0..<count).map { DeskItem(id: "d\($0)", maker: nil, kind: kind, isNew: false, order: UInt32($0)) }
    }

    private func twoMakers() -> [DeskItem] {
        [
            DeskItem(id: "a0", maker: "Acme", kind: .camera, isNew: false, order: 0),
            DeskItem(id: "a1", maker: "Acme", kind: .plug, isNew: false, order: 1),
            DeskItem(id: "h0", maker: "Hooli", kind: .camera, isNew: false, order: 2),
            DeskItem(id: "h1", maker: "Hooli", kind: .plug, isNew: false, order: 3),
        ]
    }

    private func facts(_ items: [DeskItem], answering: Bool = true, replyMs: Double? = 20, seen: Double = -100) -> [String: MachineFacts] {
        Dictionary(uniqueKeysWithValues: items.map {
            ($0.id, MachineFacts(answering: answering, replyMs: replyMs, lastSeen: at(seen), kind: $0.kind))
        })
    }

    /// A desk that has stood long enough for everything on it to have come to rest.
    private func settled(_ items: [DeskItem], selected: String? = nil) -> DeskStage {
        var stage = DeskStage()
        stage.update(scene: DeskLayout.scene(for: items), facts: facts(items), selected: selected, filter: nil, at: at(-100))
        return stage
    }

    private func track(_ stage: DeskStage, _ id: String) throws -> MachineTrack {
        try #require(stage.tracks.first { $0.id == id })
    }

    @Test func theFirstPictureRisesBackToFrontOneMachineAfterAnother() {
        var stage = DeskStage()
        let items = items(5)
        let scene = DeskLayout.scene(for: items)
        stage.update(scene: scene, facts: facts(items), selected: nil, filter: nil, at: t0)
        #expect(stage.tracks.map(\.id) == scene.spots.map(\.id))
        for (index, track) in stage.tracks.enumerated() {
            let starts = Double(index) * 0.035
            #expect(near(track.pose(at: at(starts)).opacity, 0))
            let mid = track.pose(at: at(starts + 0.175))
            #expect(mid.opacity > 0 && mid.opacity < 1)
            #expect(mid.lift < 0)
            let end = track.pose(at: at(starts + 0.35))
            #expect(near(end.opacity, 1))
            #expect(near(end.lift, 0))
        }
    }

    @Test func aCrowdedFirstPictureIsAllUpWithinOneAndAHalfSeconds() throws {
        var stage = DeskStage()
        let items = items(250)
        stage.update(scene: DeskLayout.scene(for: items), facts: facts(items), selected: nil, filter: nil, at: t0)
        let last = try #require(stage.tracks.last)
        #expect(near(last.pose(at: at(1.1)).opacity, 0))
        for track in stage.tracks {
            #expect(near(track.pose(at: at(1.5)).opacity, 1))
            #expect(near(track.pose(at: at(1.5)).lift, 0))
        }
        #expect(near(stage.busyUntil.timeIntervalSince(t0), 1.5))
    }

    @Test func devicesFoundAfterTheFirstOneRiseInTurnInsteadOfDropping() throws {
        // On a real network the first picture comes in pieces: one device is heard, then the rest together.
        var stage = DeskStage()
        let all = items(44)
        let one = [all[0]]
        stage.update(scene: DeskLayout.scene(for: one), facts: facts(one), selected: nil, filter: nil, at: at(-3))
        stage.update(scene: DeskLayout.scene(for: all), facts: facts(all), selected: nil, filter: nil, at: t0)
        let late = stage.tracks.filter { $0.id != "d0" }
        #expect(late.count == 43)
        for (index, track) in late.enumerated() {
            let starts = Double(index) * 1.15 / 42
            #expect(near(track.pose(at: at(starts)).opacity, 0))
            // It comes up into place; nothing falls from above.
            #expect(track.pose(at: at(starts)).lift < 0)
            #expect(track.pose(at: at(starts + 0.1)).lift < 0)
            #expect(near(track.pose(at: at(starts + 0.35)).opacity, 1))
            #expect(near(track.pose(at: at(starts + 0.35)).lift, 0))
        }
        #expect(near(stage.busyUntil.timeIntervalSince(t0), 1.5))
    }

    @Test func anArrivalDropsFromAboveAndSettles() throws {
        var stage = settled(items(3))
        // Only a device that stands on the New tray is an arrival.
        let more = items(3) + [DeskItem(id: "d3", maker: nil, kind: .unknown, isNew: true, order: 3)]
        stage.update(scene: DeskLayout.scene(for: more), facts: facts(more), selected: nil, filter: nil, at: t0)
        let arrival = try track(stage, "d3")
        #expect(near(arrival.pose(at: t0).lift, 14))
        #expect(near(arrival.pose(at: t0).opacity, 0))
        let mid = arrival.pose(at: at(0.25))
        #expect(mid.lift > 0 && mid.lift < 14)
        #expect(mid.opacity > 0)
        #expect(near(arrival.pose(at: at(0.5)).lift, 0))
        let rest = arrival.pose(at: at(1))
        #expect(near(rest.lift, 0))
        #expect(near(rest.opacity, 1))
        // The ones that were already there do not drop in again.
        #expect(near(try track(stage, "d0").pose(at: t0).opacity, 1))
        #expect(near(try track(stage, "d0").pose(at: t0).lift, 0))
    }

    @Test func anAnswerFlashesAndDiesAway() throws {
        let items = items(2)
        var stage = settled(items)
        let scene = DeskLayout.scene(for: items)
        #expect(near(try track(stage, "d0").pose(at: t0).glow, 1))
        stage.update(scene: scene, facts: facts(items, replyMs: 0, seen: 0), selected: nil, filter: nil, at: t0)
        let heard = try track(stage, "d0")
        #expect(near(heard.pose(at: t0).glow, 1.6))
        let mid = heard.pose(at: at(0.25)).glow
        #expect(mid > 1 && mid < 1.6)
        #expect(near(heard.pose(at: at(0.5)).glow, 1))
        // The same news again is not an answer.
        stage.update(scene: scene, facts: facts(items, replyMs: 0, seen: 0), selected: nil, filter: nil, at: at(10))
        #expect(near(try track(stage, "d0").pose(at: at(10)).glow, 1))
    }

    @Test func aSlowDevicesFlashOutlastsAFastOnes() throws {
        let items = items(2)
        var stage = settled(items)
        var heard = facts(items, seen: 0)
        heard["d0"]?.replyMs = 10
        heard["d1"]?.replyMs = 800
        stage.update(scene: DeskLayout.scene(for: items), facts: heard, selected: nil, filter: nil, at: t0)
        let fast = try track(stage, "d0"), slow = try track(stage, "d1")
        // Each flashes when its answer came back, so the quick one is first.
        #expect(fast.pose(at: at(0.02)).glow > 1.5)
        #expect(near(slow.pose(at: at(0.02)).glow, 1))
        #expect(slow.pose(at: at(0.81)).glow > 1.5)
        #expect(near(fast.pose(at: at(2)).glow, 1))
        #expect(slow.pose(at: at(2)).glow > 1)
        #expect(near(slow.pose(at: at(0.8 + 2.5)).glow, 1))
    }

    @Test func aFlashNeverStartsLaterThanASecondOrLastsLongerThanThree() throws {
        let items = items(1)
        var stage = settled(items)
        stage.update(scene: DeskLayout.scene(for: items), facts: facts(items, replyMs: 5000, seen: 0), selected: nil, filter: nil, at: t0)
        let slow = try track(stage, "d0")
        #expect(near(slow.pose(at: at(1)).glow, 1.6))
        #expect(near(slow.pose(at: at(4)).glow, 1))
        #expect(near(stage.busyUntil.timeIntervalSince(t0), 4))
    }

    @Test func goingDarkTakesSixTenthsOfASecond() throws {
        let items = items(1)
        var stage = settled(items)
        stage.update(scene: DeskLayout.scene(for: items), facts: facts(items, answering: false), selected: nil, filter: nil, at: t0)
        let dark = try track(stage, "d0")
        #expect(near(dark.pose(at: t0).glow, 1))
        let mid = dark.pose(at: at(0.3)).glow
        #expect(mid > 0 && mid < 1)
        #expect(near(dark.pose(at: at(0.6)).glow, 0))
    }

    @Test func aDeviceThatAnswersAgainLightsBackUp() throws {
        let items = items(1)
        var stage = DeskStage()
        let scene = DeskLayout.scene(for: items)
        stage.update(scene: scene, facts: facts(items, answering: false), selected: nil, filter: nil, at: at(-100))
        #expect(near(try track(stage, "d0").pose(at: t0).glow, 0))
        stage.update(scene: scene, facts: facts(items, replyMs: 0, seen: 0), selected: nil, filter: nil, at: t0)
        #expect(try track(stage, "d0").pose(at: at(0.1)).glow > 0.5)
        #expect(near(try track(stage, "d0").pose(at: at(2)).glow, 1))
    }

    @Test func aMachineThatBecomesAnotherSquashesToNothingAndBack() throws {
        var stage = settled(items(1))
        let known = items(1, kind: .camera)
        stage.update(scene: DeskLayout.scene(for: known), facts: facts(known), selected: nil, filter: nil, at: t0)
        let turning = try track(stage, "d0")
        #expect(near(turning.pose(at: t0).squash, 1))
        #expect(turning.pose(at: t0).shownKind == .unknown)
        #expect(turning.pose(at: at(0.2)).squash < 1)
        #expect(turning.pose(at: at(0.2)).shownKind == .unknown)
        #expect(turning.pose(at: at(0.25)).squash < 0.02)
        #expect(turning.pose(at: at(0.3)).squash < 1)
        #expect(turning.pose(at: at(0.3)).shownKind == .camera)
        #expect(near(turning.pose(at: at(0.5)).squash, 1))
        #expect(turning.pose(at: at(0.5)).shownKind == .camera)
    }

    @Test func pickingAMachineLiftsItWhileItsRingDraws() throws {
        let items = items(3)
        var stage = settled(items)
        let scene = DeskLayout.scene(for: items)
        stage.update(scene: scene, facts: facts(items), selected: "d1", filter: nil, at: t0)
        let picked = try track(stage, "d1")
        #expect(near(picked.pose(at: t0).lift, 0))
        #expect(near(picked.pose(at: t0).plate, 0))
        #expect(near(picked.pose(at: t0).tag, 0))
        let mid = picked.pose(at: at(0.125))
        #expect(mid.lift > 0 && mid.lift < 2.5)
        #expect(mid.plate > 0 && mid.plate < 1)
        let up = picked.pose(at: at(0.25))
        #expect(near(up.lift, 2.5))
        #expect(near(up.plate, 1))
        #expect(near(up.tag, 1))
        #expect(near(try track(stage, "d0").pose(at: at(0.25)).lift, 0))
        #expect(near(try track(stage, "d0").pose(at: at(0.25)).plate, 0))

        stage.update(scene: scene, facts: facts(items), selected: nil, filter: nil, at: at(5))
        let down = try track(stage, "d1")
        #expect(near(down.pose(at: at(5)).lift, 2.5))
        #expect(near(down.pose(at: at(5.25)).lift, 0))
        #expect(near(down.pose(at: at(5.25)).plate, 0))
    }

    @Test func aChangeOfMindMidwayCarriesOnFromWhereTheMachineIs() throws {
        let items = items(2)
        var stage = settled(items)
        let scene = DeskLayout.scene(for: items)
        stage.update(scene: scene, facts: facts(items), selected: "d0", filter: nil, at: t0)
        let rising = try track(stage, "d0").pose(at: at(0.1)).lift
        stage.update(scene: scene, facts: facts(items), selected: nil, filter: nil, at: at(0.1))
        #expect(near(try track(stage, "d0").pose(at: at(0.1)).lift, rising))
        #expect(near(try track(stage, "d0").pose(at: at(0.35)).lift, 0))
    }

    @Test func aFilterRaisesItsMachinesAndDimsTheRest() throws {
        let items = twoMakers()
        var stage = settled(items)
        let scene = DeskLayout.scene(for: items)
        let acme = try #require(scene.spots.first { $0.id == "a0" }).tray
        stage.update(scene: scene, facts: facts(items), selected: nil, filter: acme, at: t0)
        for id in ["a0", "a1"] {
            let mid = try track(stage, id).pose(at: at(0.15))
            #expect(mid.lift > 0 && mid.lift < 1.5)
            let end = try track(stage, id).pose(at: at(0.3))
            #expect(near(end.lift, 1.5))
            #expect(near(end.dim, 0))
        }
        for id in ["h0", "h1"] {
            let mid = try track(stage, id).pose(at: at(0.15))
            #expect(mid.dim > 0 && mid.dim < 1)
            let end = try track(stage, id).pose(at: at(0.3))
            #expect(near(end.dim, 1))
            #expect(near(end.lift, 0))
        }
        // The machine the user picked is never dimmed, whatever the filter.
        stage.update(scene: scene, facts: facts(items), selected: "h0", filter: acme, at: at(5))
        #expect(near(try track(stage, "h0").pose(at: at(6)).dim, 0))
        #expect(near(try track(stage, "h1").pose(at: at(6)).dim, 1))
    }

    @Test func aSpotlightLightsItsMachinesOnWhicheverTrayAndDimsTheRest() throws {
        let items = twoMakers()
        var stage = settled(items)
        let scene = DeskLayout.scene(for: items)
        stage.update(scene: scene, facts: facts(items), selected: nil, filter: nil, spotlight: ["a0", "h1"], at: t0)
        for id in ["a0", "h1"] {
            let mid = try track(stage, id).pose(at: at(0.15))
            #expect(mid.lift > 0 && mid.lift < 1.5)
            let end = try track(stage, id).pose(at: at(0.3))
            #expect(near(end.lift, 1.5))
            #expect(near(end.dim, 0))
        }
        for id in ["a1", "h0"] {
            let end = try track(stage, id).pose(at: at(0.3))
            #expect(near(end.dim, 1))
            #expect(near(end.lift, 0))
        }
        // The machine the user picked is never dimmed, whatever is in the light.
        stage.update(scene: scene, facts: facts(items), selected: "h0", filter: nil, spotlight: ["a0", "h1"], at: at(5))
        #expect(near(try track(stage, "h0").pose(at: at(6)).dim, 0))
        #expect(near(try track(stage, "a1").pose(at: at(6)).dim, 1))
        // Put away, everything comes back.
        stage.update(scene: scene, facts: facts(items), selected: nil, filter: nil, spotlight: nil, at: at(10))
        for id in ["a0", "a1", "h0", "h1"] {
            let end = try track(stage, id).pose(at: at(11))
            #expect(near(end.dim, 0))
            #expect(near(end.lift, 0))
        }
    }

    @Test func aSpotlightOutranksTheBrandFilterAndAnEmptyOneDimsNothing() throws {
        let items = twoMakers()
        var stage = settled(items)
        let scene = DeskLayout.scene(for: items)
        let acme = try #require(scene.spots.first { $0.id == "a0" }).tray
        stage.update(scene: scene, facts: facts(items), selected: nil, filter: acme, spotlight: ["h0"], at: t0)
        #expect(near(try track(stage, "h0").pose(at: at(1)).dim, 0))
        #expect(near(try track(stage, "h0").pose(at: at(1)).lift, 1.5))
        #expect(near(try track(stage, "a0").pose(at: at(1)).dim, 1))
        #expect(near(try track(stage, "a0").pose(at: at(1)).lift, 0))
        // A finding about nothing on the desk leaves the desk as it is.
        stage.update(scene: scene, facts: facts(items), selected: nil, filter: nil, spotlight: [], at: at(5))
        for id in ["a0", "a1", "h0", "h1"] { #expect(near(try track(stage, id).pose(at: at(6)).dim, 0)) }
    }

    @Test func aDeviceThatLeavesFadesWhereItStoodAndIsThenDropped() throws {
        let items = items(3)
        var stage = settled(items)
        let order = stage.tracks.map(\.id)
        let stood = try track(stage, "d1").pose(at: t0)
        let fewer = items.filter { $0.id != "d1" }
        let scene = DeskLayout.scene(for: fewer)
        stage.update(scene: scene, facts: facts(fewer), selected: nil, filter: nil, at: t0)
        // It keeps its place in the drawing order while it goes.
        #expect(stage.tracks.map(\.id) == order)
        let going = try track(stage, "d1")
        #expect(going.isLeaving)
        #expect(near(going.pose(at: t0).opacity, 1))
        let mid = going.pose(at: at(0.4))
        #expect(mid.opacity > 0 && mid.opacity < 1)
        #expect(mid.x == stood.x && mid.y == stood.y)
        #expect(near(going.pose(at: at(0.8)).opacity, 0))
        stage.update(scene: scene, facts: facts(fewer), selected: nil, filter: nil, at: at(1))
        #expect(stage.tracks.map(\.id) == order.filter { $0 != "d1" })
    }

    @Test func aDeviceThatComesStraightBackComesInAfresh() throws {
        let items = items(2)
        var stage = settled(items)
        let fewer = [items[0]]
        stage.update(scene: DeskLayout.scene(for: fewer), facts: facts(fewer), selected: nil, filter: nil, at: t0)
        stage.update(scene: DeskLayout.scene(for: items), facts: facts(items), selected: nil, filter: nil, at: at(0.2))
        #expect(stage.tracks.filter { $0.id == "d1" }.count == 1)
        #expect(!(try track(stage, "d1").isLeaving))
        #expect(near(try track(stage, "d1").pose(at: at(2)).opacity, 1))
    }

    @Test func aDeviceThatIsNowKnownByAnotherIDKeepsItsMachine() throws {
        let before = [
            DeskItem(id: "ip:77", maker: nil, kind: .unknown, isNew: false, order: 77),
            DeskItem(id: "d1", maker: nil, kind: .unknown, isNew: false, order: 1),
        ]
        var stage = settled(before, selected: "ip:77")
        // More was learned about it: it has a name of its own now, and it is a camera.
        let after = [DeskItem(id: "host:kitchen", maker: nil, kind: .camera, isNew: false, order: 77), before[1]]
        stage.update(
            scene: DeskLayout.scene(for: after), facts: facts(after), selected: "host:kitchen", filter: nil,
            renamed: ["ip:77": "host:kitchen"], at: t0)
        // One machine, not one fading out under another dropping in.
        #expect(stage.tracks.count == 2)
        #expect(!stage.tracks.contains { $0.isLeaving })
        let machine = try track(stage, "host:kitchen")
        let now = machine.pose(at: t0)
        #expect(near(now.opacity, 1))
        #expect(near(now.lift, 2.5))
        #expect(near(now.plate, 1))
        #expect(now.shownKind == .unknown)
        #expect(machine.pose(at: at(0.25)).squash < 0.01)
        #expect(machine.pose(at: at(0.5)).shownKind == .camera)
    }

    @Test func theFirstPictureHasItsTraysAtOnce() {
        var stage = DeskStage()
        let items = twoMakers()
        stage.update(scene: DeskLayout.scene(for: items), facts: facts(items), selected: nil, filter: nil, at: t0)
        #expect(stage.trays.map(\.id).sorted() == ["maker:acme", "maker:hooli", "new"])
        #expect(stage.trays.allSatisfy { near($0.pose(at: t0).opacity, 1) })
    }

    @Test func traysSlideToTheirNewPlacesWithTheirMachines() throws {
        let before = twoMakers()
        var stage = settled(before)
        let was = DeskLayout.scene(for: before)
        // Enough new Hooli devices to rearrange the desk.
        let after = before + (0..<12).map {
            DeskItem(id: "h\($0 + 2)", maker: "Hooli", kind: .fridge, isNew: false, order: UInt32(10 + $0))
        }
        let scene = DeskLayout.scene(for: after)
        stage.update(scene: scene, facts: facts(after), selected: nil, filter: nil, at: t0)
        let moved = try #require(scene.trays.first { tray in
            was.trays.contains { $0.id == tray.id && ($0.x != tray.x || $0.y != tray.y || $0.w != tray.w || $0.d != tray.d) }
        })
        let old = try #require(was.trays.first { $0.id == moved.id })
        let tray = try #require(stage.trays.first { $0.id == moved.id })
        let start = tray.pose(at: t0)
        #expect(near(start.x, old.x) && near(start.y, old.y) && near(start.w, old.w) && near(start.d, old.d))
        let end = tray.pose(at: at(0.45))
        #expect(near(end.x, moved.x) && near(end.y, moved.y) && near(end.w, moved.w) && near(end.d, moved.d))
        #expect(end.count == moved.count && end.title == moved.title)
        #expect(near(end.opacity, 1))
        // With Reduce Motion it is in its new place at once.
        let still = tray.pose(at: t0, reduceMotion: true)
        #expect(near(still.x, moved.x) && near(still.y, moved.y) && near(still.w, moved.w) && near(still.d, moved.d))
        #expect(stage.busyUntil >= at(0.45))
    }

    @Test func aTrayThatAppearsFadesInAndOneThatIsNoLongerNeededFadesOut() throws {
        let before = twoMakers()
        var stage = settled(before)
        // The Hooli devices go, and a device nobody can name turns up.
        let after = Array(before.prefix(2)) + [DeskItem(id: "u0", maker: nil, kind: .unknown, isNew: false, order: 9)]
        let scene = DeskLayout.scene(for: after)
        stage.update(scene: scene, facts: facts(after), selected: nil, filter: nil, at: t0)
        let appearing = try #require(stage.trays.first { $0.id == "unknown" })
        #expect(near(appearing.pose(at: t0).opacity, 0))
        #expect(near(appearing.pose(at: at(0.45)).opacity, 1))
        let going = try #require(stage.trays.first { $0.id == "maker:hooli" })
        #expect(near(going.pose(at: t0).opacity, 1))
        #expect(going.pose(at: at(0.2)).opacity < 1)
        #expect(near(going.pose(at: at(0.45)).opacity, 0))
        stage.update(scene: scene, facts: facts(after), selected: nil, filter: nil, at: at(1))
        #expect(stage.trays.map(\.id).sorted() == scene.trays.map(\.id).sorted())
    }

    @Test func aMachineWhoseSpotMovesSlidesThere() throws {
        var items = twoMakers() + [DeskItem(id: "u0", maker: nil, kind: .unknown, isNew: false, order: 9)]
        var stage = settled(items)
        let before = try #require(DeskLayout.scene(for: items).spots.first { $0.id == "u0" })
        // Learning who made it moves it to that maker's tray.
        items[4] = DeskItem(id: "u0", maker: "Acme", kind: .unknown, isNew: false, order: 9)
        let scene = DeskLayout.scene(for: items)
        let after = try #require(scene.spots.first { $0.id == "u0" })
        #expect(before.x != after.x || before.y != after.y)
        stage.update(scene: scene, facts: facts(items), selected: nil, filter: nil, at: t0)
        let moving = try track(stage, "u0")
        #expect(near(moving.pose(at: t0).x, before.x) && near(moving.pose(at: t0).y, before.y))
        let mid = moving.pose(at: at(0.2))
        #expect(!(near(mid.x, before.x) && near(mid.y, before.y)))
        #expect(!(near(mid.x, after.x) && near(mid.y, after.y)))
        #expect(near(moving.pose(at: at(0.45)).x, after.x) && near(moving.pose(at: at(0.45)).y, after.y))
    }

    @Test func hoveringLiftsAMachineALittle() throws {
        var stage = settled(items(2))
        stage.hover("d1", at: t0)
        #expect(near(try track(stage, "d1").pose(at: t0).lift, 0))
        #expect(near(try track(stage, "d1").pose(at: at(0.12)).lift, 0.8))
        #expect(near(try track(stage, "d0").pose(at: at(0.12)).lift, 0))
        #expect(stage.busyUntil >= at(0.12))
        stage.hover(nil, at: at(1))
        #expect(near(try track(stage, "d1").pose(at: at(1.12)).lift, 0))
    }

    @Test func withReduceMotionNothingTravels() throws {
        var stage = DeskStage()
        var items = twoMakers() + [DeskItem(id: "u0", maker: nil, kind: .unknown, isNew: false, order: 9)]
        var scene = DeskLayout.scene(for: items)
        stage.update(scene: scene, facts: facts(items), selected: nil, filter: nil, at: t0)
        for track in stage.tracks {
            let spot = try #require(scene.spots.first { $0.id == track.id })
            for moment in [0.0, 0.1, 0.3, 2] {
                let pose = track.pose(at: at(moment), reduceMotion: true)
                #expect(pose.x == spot.x && pose.y == spot.y)
                #expect(pose.lift == 0)
                #expect(pose.squash == 1)
                #expect(pose.flicker == 0)
            }
        }
        // Everything at once: one arrives, one is picked, one turns into something else and changes tray.
        items[4] = DeskItem(id: "u0", maker: "Acme", kind: .camera, isNew: false, order: 9)
        items.append(DeskItem(id: "late", maker: nil, kind: .printer, isNew: true, order: 10))
        scene = DeskLayout.scene(for: items)
        stage.update(scene: scene, facts: facts(items, seen: 10), selected: "a0", filter: nil, at: at(10))
        stage.hover("h0", at: at(10))
        for track in stage.tracks {
            let spot = try #require(scene.spots.first { $0.id == track.id })
            for moment in [10.0, 10.05, 10.2, 10.6, 14] {
                let pose = track.pose(at: at(moment), reduceMotion: true)
                #expect(pose.x == spot.x && pose.y == spot.y)
                #expect(pose.lift == (track.id == "a0" ? 2.5 : 0))
                #expect(pose.squash == 1)
                #expect(pose.shownKind == spot.kind)
            }
        }
        // It still fades in and still shows that it was heard from.
        let late = try track(stage, "late")
        #expect(near(late.pose(at: at(10), reduceMotion: true).opacity, 0))
        #expect(near(late.pose(at: at(12), reduceMotion: true).opacity, 1))
        #expect(try track(stage, "h1").pose(at: at(10.03), reduceMotion: true).glow > 1)
    }

    @Test func busyUntilCoversTheLongestRunningTransition() throws {
        let items = items(3)
        var stage = settled(items)
        #expect(stage.busyUntil < t0)
        let fewer = items.filter { $0.id != "d1" }
        var heard = facts(fewer)
        heard["d0"] = MachineFacts(answering: true, replyMs: 800, lastSeen: t0, kind: .unknown)
        let scene = DeskLayout.scene(for: fewer)
        stage.update(scene: scene, facts: heard, selected: "d2", filter: nil, at: t0)
        // The slow flash (0.8 s late, 2.5 s long) outlasts the fade (0.8 s) and the lift (0.25 s).
        #expect(near(stage.busyUntil.timeIntervalSince(t0), 3.3))
        stage.update(scene: scene, facts: heard, selected: "d2", filter: nil, at: at(10))
        #expect(stage.busyUntil < at(10))
    }

    @Test func idleScreensFlickerAndLightsBreatheWithinBounds() throws {
        let items = items(2)
        var stage = settled(items)
        var heard = facts(items)
        heard["d1"]?.answering = false
        stage.update(scene: DeskLayout.scene(for: items), facts: heard, selected: nil, filter: nil, at: at(-50))
        let live = try track(stage, "d0"), dark = try track(stage, "d1")
        var seen: Set<Double> = []
        for step in 0..<200 {
            let pose = live.pose(at: at(Double(step) * 0.05))
            #expect(abs(pose.flicker) <= 0.06)
            #expect(pose.breath >= 0 && pose.breath <= 1)
            seen.insert((pose.flicker * 1000).rounded())
            #expect(dark.pose(at: at(Double(step) * 0.05)).flicker == 0)
        }
        #expect(seen.count > 10)
        #expect(live.pose(at: t0, reduceMotion: true).flicker == 0)
        #expect(live.pose(at: t0, reduceMotion: true).breath == 1)
    }
}
