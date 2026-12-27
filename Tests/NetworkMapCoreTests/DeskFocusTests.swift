import Testing
@testable import NetworkMapCore

@Suite struct DeskFocusTests {
    private let width = 800.0, height = 600.0

    /// Where a spot of the whole desk is drawn once the camera is on it.
    private func drawn(_ point: DeskPoint, by camera: DeskCamera) -> DeskPoint {
        camera.applied(to: DeskFit(scale: 1, x: 0, y: 0), width: width, height: height).point(point)
    }

    private func close(_ one: DeskPoint, _ other: DeskPoint) -> Bool {
        abs(one.x - other.x) < 0.001 && abs(one.y - other.y) < 0.001
    }

    @Test func pickingAMachineBringsTheDeskInOnItALittle() {
        var focus = DeskFocus()
        let camera = focus.pick(at: DeskPoint(500, 320), from: DeskCamera(), width: width, height: height)
        #expect(camera.zoom == DeskFocus.closeness)
        #expect(DeskFocus.closeness > 1 && DeskFocus.closeness <= 2)
        #expect(close(drawn(DeskPoint(500, 320), by: camera), DeskPoint(width / 2, height / 2)))
    }

    @Test func pickingAnotherGlidesAcrossAndLettingGoPutsTheDeskBack() {
        var focus = DeskFocus()
        var mine = DeskCamera()
        mine.zoom(by: 1.2, at: DeskPoint(100, 100), width: width, height: height)
        let near = focus.pick(at: DeskPoint(500, 320), from: mine, width: width, height: height)
        let other = focus.pick(at: DeskPoint(300, 350), from: near, width: width, height: height)
        #expect(other.zoom == DeskFocus.closeness)
        #expect(close(drawn(DeskPoint(300, 350), by: other), DeskPoint(width / 2, height / 2)))
        #expect(focus.release(from: other, width: width, height: height) == mine)
    }

    @Test func aDeskTheUserBroughtCloserStaysThatClose() {
        var focus = DeskFocus()
        var mine = DeskCamera()
        mine.zoom(by: 3, at: DeskPoint(400, 300), width: width, height: height)
        #expect(focus.pick(at: DeskPoint(500, 320), from: mine, width: width, height: height).zoom == 3)
    }

    @Test func aDeskTheUserMovedSinceIsLeftWhereTheyPutIt() {
        var focus = DeskFocus()
        var camera = focus.pick(at: DeskPoint(500, 320), from: DeskCamera(), width: width, height: height)
        camera.pan(x: 40, y: 0, width: width, height: height)
        #expect(focus.release(from: camera, width: width, height: height) == camera)
        // The next pick starts from where they left it, and goes back there.
        let near = focus.pick(at: DeskPoint(300, 350), from: camera, width: width, height: height)
        #expect(near != camera)
        #expect(focus.release(from: near, width: width, height: height) == camera)
    }

    @Test func aTurnOrANewSizeKeepsThePickedMachineInTheMiddle() {
        var focus = DeskFocus()
        var camera = focus.pick(at: DeskPoint(500, 320), from: DeskCamera(), width: width, height: height)
        camera.turn(by: 1)
        let followed = focus.follow(to: DeskPoint(300, 250), from: camera, width: width, height: height)
        #expect(followed.turns == 1 && followed.zoom == DeskFocus.closeness)
        #expect(close(drawn(DeskPoint(300, 250), by: followed), DeskPoint(width / 2, height / 2)))
        // Letting go still shows the whole desk, the way it is now turned.
        let back = focus.release(from: followed, width: width, height: height)
        #expect(back.zoom == 1 && back.x == 0 && back.y == 0 && back.turns == 1)
    }

    @Test func aDeskTheUserMovedIsNotFollowed() {
        var focus = DeskFocus()
        var camera = focus.pick(at: DeskPoint(500, 320), from: DeskCamera(), width: width, height: height)
        camera.pan(x: 30, y: 0, width: width, height: height)
        camera.turn(by: 1)
        #expect(focus.follow(to: DeskPoint(300, 250), from: camera, width: width, height: height) == camera)
    }

    @Test func withNothingPickedTheDeskIsLeftAlone() {
        var focus = DeskFocus()
        var mine = DeskCamera()
        mine.zoom(by: 2, at: DeskPoint(100, 100), width: width, height: height)
        #expect(focus.release(from: mine, width: width, height: height) == mine)
        #expect(focus.follow(to: DeskPoint(300, 250), from: mine, width: width, height: height) == mine)
    }
}
