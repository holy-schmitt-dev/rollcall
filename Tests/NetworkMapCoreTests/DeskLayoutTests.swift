import Testing
@testable import NetworkMapCore

@Suite struct DeskLayoutTests {
    private static func item(_ n: Int, _ maker: String?, _ kind: DeviceKind, new: Bool = false) -> DeskItem {
        DeskItem(id: "d\(n)", maker: maker, kind: kind, isNew: new, order: UInt32(n))
    }

    /// The mix found on the network this was built against.
    private static let home: [DeskItem] = {
        var items: [DeskItem] = []
        var n = 0
        func add(_ maker: String?, _ kinds: [DeviceKind]) {
            for kind in kinds {
                n += 1
                items.append(item(n, maker, kind))
            }
        }
        add("Linksys", Array(repeating: .router, count: 5))
        add("Wyze", [.camera, .plug, .bulb, .chime])
        add("Bosch", [.oven, .fridge, .dishwasher])
        add("Apple", [.setTopBox, .tablet, .phone, .laptop])
        add("Sony", [.television])
        add("Ting", [.sensor])
        add("myQ", [.garage])
        add(nil, Array(repeating: .unknown, count: 23) + [.phone, .doorbell])
        return items
    }()

    /// A full home subnet: every kind, many makers.
    private static let crowd: [DeskItem] = (0..<250).map { n in
        let kinds = DeviceKind.choices + [.unknown, .unknown, .unknown]
        let makers: [String?] = ["Acme", "Globex", "Initech", nil, "Umbrella", "Hooli", nil, "Stark", "Wonka", "Tyrell", "Soylent"]
        return item(n, makers[(n * 7) % makers.count], kinds[(n * 13) % kinds.count], new: n % 41 == 0)
    }

    private func footprint(_ spot: DeskScene.Spot) -> (x0: Double, y0: Double, x1: Double, y1: Double) {
        let shape = MachineShape.of(spot.kind)
        return (spot.x, spot.y, spot.x + shape.width, spot.y + shape.depth)
    }

    private func checkSound(_ items: [DeskItem], _ scene: DeskScene) {
        #expect(Set(scene.spots.map(\.id)) == Set(items.map(\.id)))
        #expect(scene.spots.count == items.count)
        let trays = Dictionary(uniqueKeysWithValues: scene.trays.map { ($0.id, $0) })
        for tray in scene.trays {
            #expect(tray.x >= DeskLayout.margin - 0.001 && tray.y >= DeskLayout.margin - 0.001, "\(tray.id) starts off the desk")
            #expect(tray.x + tray.w <= scene.width - DeskLayout.margin + 0.001, "\(tray.id) is too wide for the desk")
            #expect(tray.y + tray.d <= scene.depth - DeskLayout.margin + 0.001, "\(tray.id) is too deep for the desk")
            #expect(tray.count == scene.spots.filter { $0.tray == tray.id }.count)
        }
        for (index, a) in scene.trays.enumerated() {
            for b in scene.trays[(index + 1)...] {
                let apart = a.x + a.w <= b.x + 0.001 || b.x + b.w <= a.x + 0.001 || a.y + a.d <= b.y + 0.001 || b.y + b.d <= a.y + 0.001
                #expect(apart, "\(a.id) and \(b.id) overlap")
            }
        }
        for spot in scene.spots {
            guard let tray = trays[spot.tray] else {
                Issue.record("\(spot.id) stands on no tray")
                continue
            }
            let f = footprint(spot)
            #expect(f.x0 >= tray.x + DeskLayout.padding - 0.001 && f.x1 <= tray.x + tray.w - DeskLayout.padding + 0.001, "\(spot.id) hangs off \(tray.id) sideways")
            #expect(f.y0 >= tray.y + DeskLayout.padding - 0.001, "\(spot.id) hangs off the back of \(tray.id)")
            #expect(f.y1 <= tray.y + tray.d - DeskLayout.padding - DeskLayout.labelStrip + 0.001, "\(spot.id) stands on the label of \(tray.id)")
        }
        for (index, a) in scene.spots.enumerated() {
            let fa = footprint(a)
            for b in scene.spots[(index + 1)...] {
                let fb = footprint(b)
                let apart = fa.x1 <= fb.x0 + 0.001 || fb.x1 <= fa.x0 + 0.001 || fa.y1 <= fb.y0 + 0.001 || fb.y1 <= fa.y0 + 0.001
                #expect(apart, "\(a.id) and \(b.id) stand on each other")
                // b is drawn after a, so b must never be strictly behind a.
                let bBehindA = fb.x1 <= fa.x0 + 0.001 || fb.y1 <= fa.y0 + 0.001
                let aBehindB = fa.x1 <= fb.x0 + 0.001 || fa.y1 <= fb.y0 + 0.001
                #expect(!(bBehindA && !aBehindB), "\(b.id) is drawn over \(a.id) but stands behind it")
            }
        }
    }

    @Test func anEmptyNetworkStillHasADeskAndANewTray() {
        let scene = DeskLayout.scene(for: [])
        #expect(scene.spots.isEmpty)
        #expect(scene.trays.map(\.id) == ["new"])
        #expect(scene.trays[0].count == 0)
        #expect(scene.width > 0 && scene.depth > 0)
        checkSound([], scene)
    }

    @Test func oneDeviceStandsOnOneTray() {
        let items = [Self.item(1, "Acme", .laptop)]
        let scene = DeskLayout.scene(for: items)
        #expect(scene.trays.map(\.id) == ["others", "new"])
        #expect(scene.trays.map(\.count) == [1, 0])
        checkSound(items, scene)
    }

    @Test func theHomeNetworkGetsATrayForEachBigMaker() {
        let scene = DeskLayout.scene(for: Self.home)
        #expect(scene.trays.map(\.id) == ["maker:linksys", "maker:apple", "maker:wyze", "maker:bosch", "others", "unknown", "new"])
        #expect(scene.trays.map(\.title) == ["LINKSYS", "APPLE", "WYZE", "BOSCH", "OTHERS", "UNKNOWN", "NEW"])
        #expect(scene.trays.map(\.count) == [5, 4, 4, 3, 3, 25, 0])
        #expect(scene.trays.last?.isNew == true)
        checkSound(Self.home, scene)
    }

    @Test func aFullSubnetFitsWithNothingOverlapping() {
        let scene = DeskLayout.scene(for: Self.crowd)
        checkSound(Self.crowd, scene)
        // Roughly square, so it fills a window instead of running off as a strip.
        #expect(scene.width / scene.depth > 0.6 && scene.width / scene.depth < 1.7)
    }

    @Test func aFullSubnetIsLaidOutQuickly() {
        _ = DeskLayout.scene(for: Self.crowd)
        let clock = ContinuousClock()
        let best = (0..<5).map { _ in clock.measure { _ = DeskLayout.scene(for: Self.crowd) } }.min() ?? .zero
        // Every picture of the network is laid out on the main thread, in a debug build too.
        #expect(best < .milliseconds(40))
    }

    @Test func theSameDevicesAlwaysGiveTheSameDesk() {
        let scene = DeskLayout.scene(for: Self.home)
        #expect(DeskLayout.scene(for: Self.home.reversed()) == scene)
        var shuffled = Self.home
        shuffled.swapAt(0, 30)
        shuffled.swapAt(7, 19)
        #expect(DeskLayout.scene(for: shuffled) == scene)
    }

    @Test func onlyTheSixBiggestMakersGetTheirOwnTray() {
        var items: [DeskItem] = []
        for (index, maker) in ["A", "B", "C", "D", "E", "F", "G"].enumerated() {
            for copy in 0..<(9 - index) { items.append(Self.item(index * 10 + copy, maker, .plug)) }
        }
        let scene = DeskLayout.scene(for: items)
        #expect(scene.trays.map(\.id) == ["maker:a", "maker:b", "maker:c", "maker:d", "maker:e", "maker:f", "others", "new"])
        #expect(scene.trays.first { $0.id == "others" }?.count == 3)
        checkSound(items, scene)
    }

    @Test func aMakerWithOneDeviceSharesTheOthersTray() {
        let items = [Self.item(1, "Acme", .plug), Self.item(2, "Acme", .plug), Self.item(3, "Solo", .camera)]
        let scene = DeskLayout.scene(for: items)
        #expect(scene.trays.map(\.id) == ["maker:acme", "others", "new"])
        #expect(scene.spots.first { $0.id == "d3" }?.tray == "others")
    }

    @Test func makerNamesThatDifferOnlyInCaseShareATray() {
        let items = [Self.item(1, "Acme", .plug), Self.item(2, "ACME", .plug), Self.item(3, " ", .plug)]
        let scene = DeskLayout.scene(for: items)
        #expect(scene.trays.map(\.id) == ["maker:acme", "unknown", "new"])
    }

    @Test func aNewDeviceStandsOnTheNewTrayWhoeverMadeIt() {
        let items = [Self.item(1, "Acme", .plug), Self.item(2, "Acme", .plug), Self.item(3, "Acme", .camera, new: true), Self.item(4, nil, .unknown, new: true)]
        let scene = DeskLayout.scene(for: items)
        #expect(scene.trays.map(\.id) == ["maker:acme", "new"])
        #expect(scene.trays.map(\.count) == [2, 2])
        #expect(scene.spots.filter { $0.tray == "new" }.map(\.id).sorted() == ["d3", "d4"])
        checkSound(items, scene)
    }

    /// From the first run of the desk: the television on one tray hid the name of the tray behind it.
    @Test func noMachineStandsOverATraysName() {
        for items in [Self.home, Self.crowd] {
            let scene = DeskLayout.scene(for: items)
            for tray in scene.trays {
                let long = Double("\(tray.title) · \(tray.count)".count) * 2.3
                for across in [0.0, 0.25, 0.5, 0.75, 1.0] {
                    for up in [1.7, 4.9] {
                        let point = Iso.point(tray.x + 2.6 + long * across, tray.y + tray.d - up, DeskLayout.trayTop)
                        let over = scene.spot(at: point)
                        #expect(over == nil, "\(over?.id ?? "") (\(over.map { "\($0.kind)" } ?? "")) on \(over?.tray ?? "") covers the name of \(tray.id)")
                    }
                }
            }
        }
    }

    @Test func aLongMakerNameIsCutToFitItsTray() {
        let items = [Self.item(1, "Shenzhen Extremely Long Name Electronics", .plug), Self.item(2, "Shenzhen Extremely Long Name Electronics", .plug)]
        let scene = DeskLayout.scene(for: items)
        #expect(scene.trays[0].title == "SHENZHEN EXTREME…")
        checkSound(items, scene)
    }

    @Test func tallMachinesStandAtTheBackOfTheirTray() {
        let items = [Self.item(1, nil, .unknown), Self.item(2, nil, .fridge), Self.item(3, nil, .plug)]
        let scene = DeskLayout.scene(for: items)
        #expect(scene.spots.map(\.id).first == "d2")
    }

    @Test(arguments: [(520.0, 300.0), (1728.0, 900.0), (900.0, 380.0)])
    func theWholeDeskFitsInsideTheView(width: Double, height: Double) {
        for items in [[], Self.home, Self.crowd] {
            let scene = DeskLayout.scene(for: items)
            let fit = DeskFit.fitting(scene, width: width, height: height)
            var points = Cuboid(0, 0, -DeskLayout.slab, scene.width, scene.depth, DeskLayout.slab).outline
            for spot in scene.spots { points += spot.bounds.outline }
            for point in points.map(fit.point) {
                #expect(point.x >= -0.001 && point.x <= width + 0.001, "x \(point.x) is outside \(width)")
                #expect(point.y >= -0.001 && point.y <= height + 0.001, "y \(point.y) is outside \(height)")
            }
            #expect(fit.scale > 0)
        }
    }

    @Test func aFitCanBeReadBackwards() {
        let fit = DeskFit(scale: 3, x: 40, y: -12)
        let there = fit.point(DeskPoint(7, 9))
        #expect(there == DeskPoint(61, 15))
        #expect(fit.desk(there) == DeskPoint(7, 9))
    }

    @Test func aSmallDeskIsNotBlownUpPastAComfortableSize() {
        let fit = DeskFit.fitting(DeskLayout.scene(for: []), width: 4000, height: 3000)
        #expect(fit.scale == DeskFit.most)
    }

    @Test func pointingAtAMachinePicksTheOneInFront() {
        let back = DeskScene.Spot(id: "back", kind: .fridge, tray: "t", x: 0, y: 0)
        let front = DeskScene.Spot(id: "front", kind: .fridge, tray: "t", x: 0, y: 13)
        let scene = DeskScene(width: 60, depth: 60, top: -30, trays: [], spots: [back, front])
        // A point on the front fridge's top that also lies on the back fridge's front face.
        #expect(scene.spot(at: Iso.point(10, 14, DeskLayout.trayTop + 26)) == front)
        #expect(scene.spot(at: Iso.point(6, 6, DeskLayout.trayTop + 26)) == back)
        #expect(scene.spot(at: Iso.point(50, 50, 0)) == nil)
    }
}
