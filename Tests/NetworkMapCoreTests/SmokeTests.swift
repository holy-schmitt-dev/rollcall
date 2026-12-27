import Testing
@testable import NetworkMapCore

@Test func versionIsSet() {
    #expect(!NetworkMapCore.version.isEmpty)
}
