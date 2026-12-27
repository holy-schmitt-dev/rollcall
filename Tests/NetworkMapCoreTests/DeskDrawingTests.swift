import Testing
@testable import NetworkMapCore

@Suite struct IsoTests {
    private func close(_ a: DeskPoint, _ x: Double, _ y: Double) -> Bool { abs(a.x - x) < 0.001 && abs(a.y - y) < 0.001 }

    @Test func xRunsToTheLowerRightYToTheLowerLeftAndZUp() {
        #expect(close(Iso.point(0, 0, 0), 0, 0))
        #expect(close(Iso.point(10, 0, 0), 8.66, 5))
        #expect(close(Iso.point(0, 10, 0), -8.66, 5))
        #expect(close(Iso.point(0, 0, 10), 0, -10))
    }

    @Test func aBoxIsThreeFacesAndOneSilhouette() {
        let box = Cuboid(0, 0, 0, 10, 10, 10)
        #expect(box.top.count == 4)
        #expect(box.left.count == 4)
        #expect(box.right.count == 4)
        #expect(box.outline.count == 6)
        #expect(close(box.top[0], 0, -10))
        #expect(close(box.top[2], 0, 0))
        #expect(close(box.left[3], -8.66, 5))
        #expect(close(box.right[3], 8.66, 5))
        #expect(box.material == .cream)
        #expect(box.outlined)
    }

    @Test func aMovedBoxKeepsItsSize() {
        let box = Cuboid(1, 2, 3, 4, 5, 6, .dark, outlined: false).moved(x: 10, y: 20, z: 30)
        #expect(box == Cuboid(11, 22, 33, 4, 5, 6, .dark, outlined: false))
    }

    @Test func aMarkOnTheLeftFaceLandsOnThatFace() {
        let face = FaceMark(face: .left, box: Cuboid(0, 0, 0, 10, 10, 10), marks: [])
        #expect(close(face.point(0, 0), -8.66, -5))
        #expect(close(face.point(1, 0), 0, 0))
        #expect(close(face.point(1, 1), 0, 10))
        #expect(close(face.point(0, 1), -8.66, 5))
    }

    @Test func aMarkOnTheRightFaceLandsOnThatFace() {
        let face = FaceMark(face: .right, box: Cuboid(0, 0, 0, 10, 10, 10), marks: [])
        #expect(close(face.point(0, 0), 0, 0))
        #expect(close(face.point(1, 0), 8.66, -5))
        #expect(close(face.point(1, 1), 8.66, 5))
    }

    @Test func aMarkOnTheTopFaceLandsOnThatFace() {
        let face = FaceMark(face: .top, box: Cuboid(0, 0, 0, 10, 10, 10), marks: [])
        #expect(close(face.point(0, 0), 0, -10))
        #expect(close(face.point(1, 1), 0, 0))
    }

    @Test func drawingInstructionsAreReadFromTheCanvasNotation() {
        #expect(Mark.steps("M0.2 0.3H0.8") == [.move(0.2, 0.3), .line(0.8, 0.3)])
        #expect(Mark.steps("M0.45 0.36L0.57 0.49L0.45 0.62Z") == [.move(0.45, 0.36), .line(0.57, 0.49), .line(0.45, 0.62), .close])
        #expect(Mark.steps("M0.1 1V0.2H0.9V1") == [.move(0.1, 1), .line(0.1, 0.2), .line(0.9, 0.2), .line(0.9, 1)])
        #expect(Mark.steps("M0.36 0.38Q0.36 0.24 0.5 0.24V0.6") == [.move(0.36, 0.38), .quad(0.36, 0.24, 0.5, 0.24), .line(0.5, 0.6)])
        #expect(Mark.steps("M0.2 0.3L0.32 0.42L0.2 0.54M0.38 0.56H0.52").count == 5)
    }
}

@Suite struct MachineTests {
    private static let everyKind: [DeviceKind] = DeviceKind.choices + [.unknown]

    private func boxes(_ shape: MachineShape) -> [Cuboid] {
        shape.parts.compactMap { if case .box(let box) = $0 { box } else { nil } }
    }

    private func marks(_ shape: MachineShape) -> [Mark] {
        shape.parts.flatMap { if case .mark(let face) = $0 { face.marks } else { [Mark]() } }
    }

    @Test func everyKindOfDeviceHasItsOwnMachine() {
        #expect(Self.everyKind.count == 31)
        var seen: [[MachineShape.Part]] = []
        for kind in Self.everyKind {
            let shape = MachineShape.of(kind)
            #expect(!boxes(shape).isEmpty, "\(kind) has no boxes")
            #expect(!seen.contains(shape.parts), "\(kind) looks exactly like another kind")
            seen.append(shape.parts)
        }
    }

    @Test func everyMachineStartsAtItsLowestCornerAndKnowsItsSize() {
        for kind in Self.everyKind {
            let shape = MachineShape.of(kind)
            let all = boxes(shape)
            #expect(abs((all.map(\.x).min() ?? 1)) < 0.0001, "\(kind) x")
            #expect(abs((all.map(\.y).min() ?? 1)) < 0.0001, "\(kind) y")
            #expect(abs((all.map(\.z).min() ?? 1)) < 0.0001, "\(kind) z")
            #expect(abs(shape.width - (all.map { $0.x + $0.w }.max() ?? 0)) < 0.0001, "\(kind) width")
            #expect(abs(shape.depth - (all.map { $0.y + $0.d }.max() ?? 0)) < 0.0001, "\(kind) depth")
            #expect(abs(shape.height - (all.map { $0.z + $0.h }.max() ?? 0)) < 0.0001, "\(kind) height")
            #expect(shape.width <= 30 && shape.depth <= 30 && shape.height <= 30, "\(kind) is too big for a tray")
        }
    }

    @Test func aMachineIsAFewBoxesNotAModel() {
        for kind in Self.everyKind where kind != .laptop {
            #expect(boxes(MachineShape.of(kind)).count <= 8, "\(kind) has too many boxes")
        }
    }

    @Test func theRouterIsTheTallTowerFromTheCanvas() {
        let shape = MachineShape.of(.router)
        #expect(shape.width == 8)
        #expect(shape.depth == 8)
        #expect(abs(shape.height - 22.7) < 0.0001)
    }

    @Test func machinesAreTurnedToFaceTheLowerLeft() {
        let television = MachineShape.of(.television)
        #expect(television.width == 28)
        #expect(television.depth == 4)
        let faces = MachineShape.of(.oven).parts.compactMap { if case .mark(let face) = $0 { face.face } else { nil } }
        #expect(faces == [.left])
    }

    @Test func aDeviceOfUnknownKindIsABoxWithAQuestionMark() {
        let shape = MachineShape.of(.unknown)
        #expect(boxes(shape).count == 1)
        let strokes = marks(shape).filter { $0.stroke == .ink }
        #expect(strokes.count == 1)
        if case .path(let steps) = strokes.first?.shape {
            #expect(steps.contains { if case .quad = $0 { true } else { false } })
        } else {
            Issue.record("the question mark is not a stroked path")
        }
    }

    @Test func screensLightsAndTheLampAreMarkedSoTheyCanGoDark() {
        #expect(marks(MachineShape.of(.laptop)).contains { $0.fill == .screen })
        #expect(marks(MachineShape.of(.television)).contains { $0.fill == .screen })
        #expect(marks(MachineShape.of(.router)).contains { $0.fill == .light })
        #expect(boxes(MachineShape.of(.bulb)).contains { $0.material == .lamp })
    }

    @Test func softPartsHaveNoOutline() {
        for kind in Self.everyKind {
            for box in boxes(MachineShape.of(kind)) where box.material == .dark || box.material == .mint {
                #expect(!box.outlined, "\(kind) outlines a soft part")
            }
        }
    }

    @Test func noMachineWearsTwoGoldParts() {
        for kind in Self.everyKind {
            let shape = MachineShape.of(kind)
            let gold = boxes(shape).filter { $0.material == .gold || $0.material == .lamp }.count
                + marks(shape).filter { $0.fill == .gold }.count
            #expect(gold <= 1, "\(kind) has \(gold) gold parts")
        }
    }
}
