import Testing
@testable import NetworkMapCore

@Suite struct PanelLayoutTests {
    @Test func untilTheEdgeIsDraggedThePanelTakesAboutAThirdOfTheWindow() {
        #expect(PanelLayout.width(window: 1280, chosen: 0) == 1280 * 0.32)
        // Never narrower than its words need, nor wider than is useful on a big screen.
        #expect(PanelLayout.width(window: 940, chosen: 0) == 340)
        #expect(PanelLayout.width(window: 2400, chosen: 0) == 440)
    }

    @Test func thePanelKeepsTheWidthTheUserDraggedItTo() {
        #expect(PanelLayout.width(window: 1600, chosen: 520) == 520)
    }

    @Test func neitherThePanelNorTheDeskBesideItCanBeSqueezedAway() {
        #expect(PanelLayout.width(window: 1600, chosen: 40) == PanelLayout.least)
        // The desk and list keep 600 points, and the panel never takes more than six tenths of the window.
        #expect(PanelLayout.width(window: 1600, chosen: 5000) == 960)
        #expect(PanelLayout.width(window: 1200, chosen: 5000) == 600)
        // In a window with no room to spare the panel stays at its least.
        #expect(PanelLayout.width(window: 880, chosen: 500) == PanelLayout.least)
    }
}
