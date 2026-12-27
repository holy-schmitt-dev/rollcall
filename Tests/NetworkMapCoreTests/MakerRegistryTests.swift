import Testing
@testable import NetworkMapCore

@Suite struct MakerRegistryTests {
    let registry = MakerRegistry(
        makers: "d0:3f:27\tWyze Labs Inc\n00:1a:2b\tExample Widgets Co., Ltd.\n\nnot a line\n",
        names: "Wyze Labs\tWyze\n")

    @Test func tidyDropsCompanySuffixes() {
        #expect(MakerRegistry.tidy("Apple, Inc.") == "Apple")
        #expect(MakerRegistry.tidy("Sony Corporation") == "Sony")
        #expect(MakerRegistry.tidy("Example Widgets Co., Ltd.") == "Example Widgets")
    }

    @Test func tidyDropsSuffixesThatAreRunTogether() {
        #expect(MakerRegistry.tidy("Nintendo Co.,Ltd") == "Nintendo")
        #expect(MakerRegistry.tidy("Hui Zhou Gaoshengda Technology Co.,LTD") == "Hui Zhou Gaoshengda Technology")
    }

    @Test func aRegistrantThatKeepsItsNamePrivateIsNoMaker() throws {
        let registry = MakerRegistry(makers: "00:1a:2b\tPrivate\n", names: "")
        #expect(registry.maker(for: try #require(HardwareAddress("00:1a:2b:00:00:01"))) == nil)
    }

    @Test func aCompanyThatMakesRadiosForOtherBrandsIsNotTheMaker() throws {
        let registry = MakerRegistry(
            makers: "a0:b1:c4\tHui Zhou Gaoshengda Technology Co.,LTD\n10:20:30\tEspressif Inc.\n40:50:60\tIntelbras\n",
            names: "Hui Zhou Gaoshengda\tGaoshengda\nEspressif\tEspressif\n")
        let module = try #require(HardwareAddress("a0:b1:c4:00:00:01"))
        #expect(registry.maker(for: module) == nil)
        #expect(registry.partMaker(for: module) == "Gaoshengda")
        let chip = try #require(HardwareAddress("10:20:30:00:00:01"))
        #expect(registry.maker(for: chip) == nil && registry.partMaker(for: chip) == "Espressif")
        // A brand whose name only starts like a chip maker's is still a brand.
        let brand = try #require(HardwareAddress("40:50:60:00:00:01"))
        #expect(registry.maker(for: brand) == "Intelbras" && registry.partMaker(for: brand) == nil)
    }

    @Test func theBundledRegistryKnowsBrandsFromRadioMakers() throws {
        func address(_ prefix: String) throws -> HardwareAddress { try #require(HardwareAddress(prefix + ":00:00:01")) }
        let bundled = MakerRegistry.bundled
        #expect(bundled.maker(for: try address("00:bf:af")) == nil)
        #expect(bundled.partMaker(for: try address("00:bf:af")) == "Gaoshengda")
        #expect(bundled.partMaker(for: try address("00:4b:12")) == "Espressif")
        #expect(bundled.partMaker(for: try address("00:33:7a")) == "Tuya")
        #expect(bundled.partMaker(for: try address("00:12:f0")) == "Intel")
        #expect(bundled.maker(for: try address("00:01:01")) == nil)
        #expect(bundled.maker(for: try address("00:09:bf")) == "Nintendo")
        #expect(bundled.maker(for: try address("24:9e:7d")) == "Roborock")
        #expect(bundled.maker(for: try address("ec:71:db")) == "Reolink")
    }

    @Test func aNamesEntryGivesTheBrand() throws {
        #expect(registry.maker(for: try #require(HardwareAddress("d0:3f:27:01:0a:ff"))) == "Wyze")
    }

    @Test func otherRegistrantsAreTidied() throws {
        #expect(registry.maker(for: try #require(HardwareAddress("00:1A:2B:00:00:01"))) == "Example Widgets")
    }

    @Test func privateAddressesHaveNoMaker() throws {
        let registry = MakerRegistry(makers: "f2:11:22\tShould Not Match\n", names: "")
        #expect(registry.maker(for: try #require(HardwareAddress("f2:11:22:33:44:55"))) == nil)
    }

    @Test func unknownPrefixesHaveNoMaker() throws {
        #expect(registry.maker(for: try #require(HardwareAddress("00:00:5e:00:00:01"))) == nil)
    }

    @Test func theBundledRegistryIsTheWholePublicRegistry() {
        #expect(MakerRegistry.bundled.prefixCount > 35_000)
    }

    @Test func theBundledRegistryKnowsAMakerThisProjectNeverMet() throws {
        #expect(MakerRegistry.bundled.maker(for: try #require(HardwareAddress("28:6f:b9:00:00:01"))) == "Nokia Shanghai Bell")
    }

    @Test(arguments: [
        ("14:91:82", "Linksys"), ("58:ef:68", "Linksys"), ("38:b4:d3", "Bosch"), ("68:a4:0e", "Bosch"),
        ("7c:78:b2", "Wyze"), ("80:48:2c", "Wyze"), ("d0:3f:27", "Wyze"), ("f0:c8:8b", "Wyze"), ("a8:51:ab", "Apple"),
    ])
    func theBundledRegistryStillNamesTheBrandsSeenOnARealNetwork(prefix: String, brand: String) throws {
        #expect(MakerRegistry.bundled.maker(for: try #require(HardwareAddress(prefix + ":00:00:01"))) == brand)
    }
}
