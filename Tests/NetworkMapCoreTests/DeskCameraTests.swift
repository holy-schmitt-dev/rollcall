import Testing
@testable import NetworkMapCore

@Suite struct DeskCameraTests {
    private let fit = DeskFit(scale: 4, x: 400, y: 120)
    private let width = 800.0, height = 600.0

    private func close(_ one: DeskPoint, _ other: DeskPoint) -> Bool {
        abs(one.x - other.x) < 0.0001 && abs(one.y - other.y) < 0.0001
    }

    @Test func atHomeTheDeskIsShownAsItWasFitted() {
        let camera = DeskCamera()
        #expect(camera.isHome)
        #expect(camera.applied(to: fit, width: width, height: height) == fit)
    }

    @Test func zoomingKeepsWhatIsUnderThePointerWhereItIs() {
        var camera = DeskCamera()
        let pointer = DeskPoint(610, 190)
        let before = camera.applied(to: fit, width: width, height: height).desk(pointer)
        camera.zoom(by: 2.5, at: pointer, width: width, height: height)
        #expect(camera.zoom == 2.5)
        #expect(close(camera.applied(to: fit, width: width, height: height).desk(pointer), before))
        camera.zoom(by: 0.8, at: pointer, width: width, height: height)
        #expect(close(camera.applied(to: fit, width: width, height: height).desk(pointer), before))
    }

    @Test func theDeskIsNeverSmallerThanWholeNorCloserThanTheLimit() {
        var camera = DeskCamera()
        camera.zoom(by: 0.2, at: DeskPoint(100, 100), width: width, height: height)
        #expect(camera.isHome)
        camera.zoom(by: 100, at: DeskPoint(400, 300), width: width, height: height)
        #expect(camera.zoom == DeskCamera.closest)
    }

    @Test func theDeskOnlyMovesAsFarAsZoomingHasPushedItOutOfView() {
        var camera = DeskCamera()
        camera.pan(x: 300, y: -200, width: width, height: height)
        #expect(camera.isHome)
        camera.zoom(by: 2, at: DeskPoint(400, 300), width: width, height: height)
        camera.pan(x: 300, y: -200, width: width, height: height)
        #expect(camera.x == 300 && camera.y == -200)
        camera.pan(x: 900, y: -900, width: width, height: height)
        #expect(camera.x == 400 && camera.y == -300)
    }

    @Test func zoomingAllTheWayOutBringsTheDeskBackToTheMiddle() {
        var camera = DeskCamera()
        camera.zoom(by: 3, at: DeskPoint(700, 80), width: width, height: height)
        camera.pan(x: -250, y: 140, width: width, height: height)
        camera.zoom(by: 0.1, at: DeskPoint(20, 500), width: width, height: height)
        #expect(camera.isHome)
    }

    @Test func aSmallerWindowPullsTheDeskBackIntoView() {
        var camera = DeskCamera()
        camera.zoom(by: 2, at: DeskPoint(400, 300), width: width, height: height)
        camera.pan(x: 400, y: 300, width: width, height: height)
        let small = camera.applied(to: fit, width: 400, height: 300)
        // At twice the size in a 400 by 300 view the drawing can be moved 200 by 150 at most.
        #expect(small == DeskFit(scale: 8, x: 200 + (400 - 200) * 2 + 200, y: 150 + (120 - 150) * 2 + 150))
    }

    @Test func quarterTurnsGoRoundAndComeBack() {
        var camera = DeskCamera()
        camera.turn(by: 1)
        #expect(camera.turns == 1 && !camera.isHome)
        camera.turn(by: 3)
        #expect(camera.turns == 0)
        camera.turn(by: -1)
        #expect(camera.turns == 3)
    }

    @Test func homeForgetsZoomAndPlaceAndTurn() {
        var camera = DeskCamera()
        camera.zoom(by: 2, at: DeskPoint(10, 10), width: width, height: height)
        camera.turn(by: 2)
        camera.goHome()
        #expect(camera.isHome)
    }

    @Test func focusingBringsASpotToTheMiddleAsFarAsTheDeskAllows() {
        var camera = DeskCamera()
        camera.turn(by: 1)
        camera.focus(on: DeskPoint(500, 320), zoom: 1.6, width: width, height: height)
        #expect(camera.zoom == 1.6)
        #expect(camera.turns == 1)
        // The spot that was drawn at 500, 320 is now drawn in the middle of the view.
        let fit = camera.applied(to: DeskFit(scale: 1, x: 0, y: 0), width: width, height: height)
        #expect(abs(fit.x + 500 * fit.scale - width / 2) < 0.001)
        #expect(abs(fit.y + 320 * fit.scale - height / 2) < 0.001)
        // A spot at the edge comes only as far as the desk can move without leaving the view.
        camera.focus(on: DeskPoint(width - 10, 300), zoom: 1.6, width: width, height: height)
        #expect(abs(camera.x + 0.6 * width / 2) < 0.001)
        // It never comes closer than the limit, nor further than the whole desk.
        camera.focus(on: DeskPoint(400, 300), zoom: 40, width: width, height: height)
        #expect(camera.zoom == DeskCamera.closest)
    }

    @Test func steppingBackReturnsToAnEarlierViewButKeepsTheTurn() {
        var earlier = DeskCamera()
        earlier.zoom(by: 2, at: DeskPoint(100, 100), width: width, height: height)
        var camera = earlier
        camera.focus(on: DeskPoint(600, 400), zoom: 3, width: width, height: height)
        camera.turn(by: 2)
        camera.stepBack(to: earlier, width: width, height: height)
        #expect(camera.zoom == earlier.zoom && camera.x == earlier.x && camera.y == earlier.y)
        #expect(camera.turns == 2)
        // Back to the whole desk when that is where it was.
        camera.stepBack(to: DeskCamera(), width: width, height: height)
        #expect(camera.zoom == 1 && camera.x == 0 && camera.y == 0 && camera.turns == 2)
    }

    @Test func aCameraOnItsWayIsPartWayBetweenTheTwo() {
        var near = DeskCamera()
        near.zoom(by: 3, at: DeskPoint(400, 300), width: width, height: height)
        near.pan(x: 100, y: -60, width: width, height: height)
        let half = DeskCamera().towards(near, 0.5)
        #expect(half.zoom == 2 && half.x == 50 && half.y == -30)
        #expect(DeskCamera().towards(near, 1) == near)
    }
}
