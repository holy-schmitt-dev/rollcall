/// Gets every device described, one at a time: the picked device first, nothing asked twice for the same
/// evidence, and nothing asked at all for a device that announced nothing worth putting into words.
public actor Narrator {
    /// Device id to description: the whole map, each time it changes.
    public nonisolated let tellings: AsyncStream<[String: Telling]>
    private nonisolated let feed: AsyncStream<[String: Telling]>.Continuation

    private let cache: TellingCache
    /// Marks which instructions an answer was written under, so changed instructions ask again.
    private let stamp: String
    private var writer: (any DeviceWriter)?
    /// Goes up when the writer changes, so an answer from the old one is dropped when it arrives.
    private var epoch = 0
    private var waiting: [(id: String, brief: DeviceBrief)] = []
    /// The brief already dealt with for each device, shown or not, under this writer.
    private var settled: [String: String] = [:]
    /// Devices left alone until the network is next looked over, by brief: the answer did not arrive, or
    /// the writer has stopped answering and nothing it wrote before is on file for them.
    private var passedOver: [String: String] = [:]
    /// How many times the answer for a brief failed to arrive. Twice is enough for one run.
    private var misses: [String: Int] = [:]
    private var remember = false
    private var failures = 0
    private var worker: Task<Void, Never>?

    public private(set) var shown: [String: Telling] = [:]
    /// The writer failed three times running. Nothing more is asked of it until a writer is chosen
    /// again; what it wrote before is still shown.
    public private(set) var isStalled = false

    static let patience = 3
    static let triesEach = 2

    public init(cache: TellingCache = TellingCache(file: nil), stamp: String = WriterPrompt.stamp) {
        self.cache = cache
        self.stamp = stamp
        (tellings, feed) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    /// Chooses who writes. What the last writer wrote is taken down; nil leaves the app's own wording.
    public func use(_ writer: (any DeviceWriter)?) {
        self.writer = writer
        epoch += 1
        settled = [:]
        passedOver = [:]
        misses = [:]
        failures = 0
        isStalled = false
        publish([:])
        start()
    }

    /// The devices there are now. `first` is described before the rest; `remember` says whether answers
    /// may be saved to disk (only on a network the app can tell apart from others).
    public func describe(_ devices: [Device], first: String?, remember: Bool) {
        self.remember = remember
        var briefs: [(id: String, brief: DeviceBrief)] = []
        for device in devices {
            let brief = DeviceBrief(device)
            if brief.isWorthAsking { briefs.append((device.id, brief)) }
        }
        if let first, let at = briefs.firstIndex(where: { $0.id == first }) { briefs.insert(briefs.remove(at: at), at: 0) }
        waiting = briefs
        // A new look at the network is a new chance for an answer that did not arrive.
        passedOver = [:]

        // A description goes as soon as its device leaves or says something new.
        let current = Dictionary(briefs.map { ($0.id, $0.brief.fingerprint) }, uniquingKeysWith: { first, _ in first })
        settled = settled.filter { current[$0.key] == $0.value }
        let still = shown.filter { settled[$0.key] != nil }
        if still != shown { publish(still) }
        start()
    }

    /// Returns once nothing is being asked and nothing is waiting to be.
    public func settle() async {
        while let worker { await worker.value }
    }

    private func start() {
        guard worker == nil, writer != nil else { return }
        worker = Task { await self.work() }
    }

    private func isDue(_ item: (id: String, brief: DeviceBrief)) -> Bool {
        settled[item.id] != item.brief.fingerprint && passedOver[item.id] != item.brief.fingerprint
    }

    private func work() async {
        while let writer, let next = waiting.first(where: isDue) {
            let asked = epoch
            let brief = next.brief
            let author = "\(writer.id)#\(stamp)"
            var answer = await cache.telling(writer: author, fingerprint: brief.fingerprint)
            if answer == .never, isStalled {
                // Nothing is asked of a writer that has stopped answering.
                if asked == epoch { passedOver[next.id] = brief.fingerprint }
                continue
            }
            if answer == .never {
                do {
                    let raw = try await writer.tell(brief)
                    guard asked == epoch else { continue }
                    let telling = TellingCheck.accept(raw, for: brief, writer: writer.label)
                    await cache.keep(telling, writer: author, fingerprint: brief.fingerprint, onDisk: remember)
                    answer = telling.map { .kept($0) } ?? .refused
                    failures = 0
                } catch {
                    guard asked == epoch else { continue }
                    // Not remembered beyond this run: the writer may only have been busy or switched off.
                    failures += 1
                    if failures >= Self.patience { isStalled = true }
                    misses[brief.fingerprint, default: 0] += 1
                    if misses[brief.fingerprint, default: 0] < Self.triesEach {
                        passedOver[next.id] = brief.fingerprint
                        continue
                    }
                    answer = .refused
                }
            }
            // While that was awaited the writer may have changed, or the device left or said something new.
            guard asked == epoch, waiting.contains(where: { $0.id == next.id && $0.brief.fingerprint == brief.fingerprint }) else { continue }
            settled[next.id] = brief.fingerprint
            if case .kept(let telling) = answer {
                var map = shown
                map[next.id] = telling
                publish(map)
            }
        }
        worker = nil
    }

    private func publish(_ map: [String: Telling]) {
        shown = map
        feed.yield(map)
    }
}
