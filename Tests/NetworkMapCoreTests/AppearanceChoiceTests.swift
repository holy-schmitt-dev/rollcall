import Testing
@testable import NetworkMapCore

@Suite struct AppearanceChoiceTests {
    /// These words are what Settings saves, so they must stay as they are.
    @Test func theSavedWordsNeverChange() {
        #expect(AppearanceChoice.allCases.map(\.rawValue) == ["system", "light", "dark"])
    }

    @Test func anythingElseSavedMeansFollowTheMac() {
        #expect(AppearanceChoice(saved: "dark") == .dark)
        #expect(AppearanceChoice(saved: "light") == .light)
        #expect(AppearanceChoice(saved: "sepia") == .system)
        #expect(AppearanceChoice(saved: nil) == .system)
    }

    @Test func eachChoiceIsNamedInPlainWords() {
        #expect(AppearanceChoice.allCases.map(\.title) == ["Match this Mac", "Light", "Dark"])
        #expect(AppearanceChoice.allCases.allSatisfy { !$0.detail.isEmpty })
    }
}
