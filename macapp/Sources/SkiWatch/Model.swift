import AppKit
import Foundation

// What mac_watch.py writes to status.json. Every field is optional so an older
// or half-finished file never stops the app from showing what it can.

struct Variant: Codable, Hashable {
    var size: String?
    var group: String?
    var colour: String?
    var condition: String?
    var available: Bool?
    var wanted: Bool?
    var muted: String?
    var price: Double?
    var cart: String?
    var firstSeen: Double?
    var availableSince: Double?
    var lastStart: Double?
    var lastEnd: Double?
    var pricePrevious: Double?
    var priceChangedAt: Double?
}

struct Product: Codable, Hashable {
    var title: String?
    var detail: String?
    var url: String?
    var variants: [Variant]?

    var wanted: [Variant] { (variants ?? []).filter { $0.wanted == true } }
    /// The rule that mutes every Medium in this listing, when one does.
    var mutedReason: String? {
        let mine = wanted
        guard !mine.isEmpty, mine.allSatisfy({ $0.muted != nil }) else { return nil }
        return mine.first?.muted
    }
}

struct Shop: Codable, Hashable, Identifiable {
    var name: String
    var site: String?
    var state: String?
    var checkedAt: Double?
    var problems: [String]?
    var mediums: Int?
    var products: [Product]?
    var id: String { name }
}

struct StockItem: Codable, Hashable, Identifiable {
    var shop: String?
    var product: String?
    var variant: String?
    var price: Double?
    var url: String?
    var cart: String?
    var id: String { (cart ?? url ?? "") + (variant ?? "") }
}

struct GitHubStatus: Codable {
    var scheduledRuns: Int?
    var lastScheduled: Double?
    var checkedAt: Double?
}

/// Alert rules, kept in rules.json next to the checker. Nil means "no limit".
struct Rules: Codable, Equatable {
    var maxPrice: Double?
    var minCondition: String?
    var excludedColours: [String]?
}

struct Status: Codable {
    var state: String?
    var checking: String?
    var runStarted: Double?
    var lastFinished: Double?
    var interval: Double?
    var phoneAlerts: Bool?
    var error: String?
    var shops: [Shop]?
    var inStock: [StockItem]?
    var github: GitHubStatus?
    /// Pages asked of the shops in the last check.
    var requests: Int?
}

struct Run: Codable, Hashable {
    var at: Double
    var seconds: Double?
    var mediums: Int?
    var problems: Int?
    /// Seconds between checks when this one ran.
    var every: Double?
}

/// One stretch of the timeline.
struct Segment: Identifiable {
    enum Kind { case checked, gap, before }
    let id: Int
    let kind: Kind
    let start: Double
    let end: Double
}

struct Timeline {
    var from: Double = 0
    var to: Double = 1
    var segments: [Segment] = []
    var checks = 0
    var firstCheck: Double?
    var longestGap: Double = 0
    var restocks: [Double] = []
    var gaps: Int { segments.filter { $0.kind == .gap }.count }
}

/// One cell of the coverage strip.
struct Coverage {
    let title: String
    let state: String
    let detail: String
    let good: Bool
}

/// Reads the checker's files twice a second and exposes them to the views.
final class Store: ObservableObject {
    static let jobLabel = "com.skiwatch.checker"

    let folder: URL

    @Published var status: Status?
    @Published var history: [Run] = []
    @Published var rules = Rules()
    @Published var paused = false
    @Published var editingRules = false
    /// Seconds between checks, from settings.json. Nil until the app or installer sets one.
    @Published var chosenInterval: Double?
    @Published var installed = false
    @Published var now = Date()
    @Published var mySizeOnly = UserDefaults.standard.bool(forKey: "mySizeOnly") {
        didSet { UserDefaults.standard.set(mySizeOnly, forKey: "mySizeOnly") }
    }

    @Published var timelineHours: Double = {
        let saved = UserDefaults.standard.double(forKey: "timelineHours")
        return saved > 0 ? saved : 2
    }() {
        didSet { UserDefaults.standard.set(timelineHours, forKey: "timelineHours") }
    }

    private var stamps: [String: Date] = [:]
    private var looked: Set<String> = []
    private var timer: Timer?

    init(folder: URL? = nil) {
        self.folder = folder ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/SkiWatch")
        refresh()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: Reading

    private func file(_ name: String) -> URL { folder.appendingPathComponent(name) }

    /// True when the file changed since the last look (or appeared, or vanished).
    private func changed(_ name: String) -> Bool {
        let stamp = (try? FileManager.default.attributesOfItem(atPath: file(name).path))?[.modificationDate] as? Date
        defer {
            stamps[name] = stamp
            looked.insert(name)
        }
        return !looked.contains(name) || stamp != stamps[name]
    }

    private var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    func refresh() {
        now = Date()
        let files = FileManager.default
        installed = files.fileExists(atPath: file("mac_watch.py").path)
        let isPaused = files.fileExists(atPath: file("paused").path)
        if isPaused != paused { paused = isPaused }

        if changed("status.json"),
           let data = try? Data(contentsOf: file("status.json")),
           let decoded = try? decoder.decode(Status.self, from: data) {
            status = decoded
        }
        if changed("history.jsonl") {
            let text = (try? String(contentsOf: file("history.jsonl"), encoding: .utf8)) ?? ""
            let plain = JSONDecoder()
            history = text.split(separator: "\n").compactMap { try? plain.decode(Run.self, from: Data($0.utf8)) }
        }
        if changed("settings.json") {
            let data = try? Data(contentsOf: file("settings.json"))
            let values = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            chosenInterval = (values?["interval"] as? NSNumber)?.doubleValue
        }
        if changed("rules.json") {
            let data = try? Data(contentsOf: file("rules.json"))
            rules = data.flatMap { try? decoder.decode(Rules.self, from: $0) } ?? Rules()
        }
    }

    // MARK: Status

    var isChecking: Bool { status?.state == "checking" }
    var inStock: [StockItem] { status?.inStock ?? [] }
    var shops: [Shop] { status?.shops ?? [] }
    var interval: Double { max(chosenInterval ?? status?.interval ?? 120, 30) }

    static let intervalChoices: [Double] = [30, 60, 120, 300, 600, 900]

    static func intervalName(_ seconds: Double) -> String {
        seconds < 60 ? "\(Int(seconds)) seconds" : (seconds == 60 ? "1 minute" : "\(Int(seconds / 60)) minutes")
    }

    func setInterval(_ seconds: Double) {
        let data = try? JSONSerialization.data(withJSONObject: ["interval": seconds])
        try? data?.write(to: file("settings.json"), options: .atomic)
        refresh()
    }

    /// Roughly how many pages an hour the checker asks of the shops at this interval.
    var requestsPerHour: Int? {
        guard let each = status?.requests, each > 0 else { return nil }
        return Int((Double(each) * 3600 / interval).rounded())
    }

    /// Seconds until the next automatic check, or nil when that is unknown.
    var secondsToNext: Double? {
        guard !paused, let started = status?.runStarted else { return nil }
        return started + interval - now.timeIntervalSince1970
    }

    var headline: String {
        if !installed { return "Checker not installed" }
        if status == nil { return "Waiting for the first check" }
        switch inStock.count {
        case 0: return "No Medium in stock"
        case 1: return "Medium in stock"
        default: return "\(inStock.count) Mediums in stock"
        }
    }

    var subline: String {
        if !installed { return "Run mac/install.sh in the project folder to start checking." }
        if paused { return "Paused. No checks are running." }
        if isChecking {
            if let shop = status?.checking { return "Checking \(shop)…" }
            return "Checking…"
        }
        guard let finished = status?.lastFinished else { return "The first check is on its way." }
        let problems = shops.filter { !($0.problems ?? []).isEmpty }.count
        let answered = problems == 0 ? "Every shop answered." : "\(problems) of \(shops.count) shops had a problem."
        return "Last checked \(Self.ago(finished, now: now)). \(answered)"
    }

    var countdownText: String {
        if paused { return "Paused" }
        if isChecking { return "Now" }
        guard let left = secondsToNext else { return "–" }
        if left <= 0 { return "Due" }
        let whole = Int(left.rounded(.up))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    /// 0 just after a check, 1 when the next one is due.
    var progress: Double {
        if isChecking { return 1 }
        guard let left = secondsToNext else { return 0 }
        return min(max(1 - left / interval, 0), 1)
    }

    var intervalText: String {
        interval >= 60 ? "every \(Int(interval / 60)) min" : "every \(Int(interval)) s"
    }

    // MARK: Coverage

    var githubRunning: Bool {
        guard let last = status?.github?.lastScheduled else { return false }
        return now.timeIntervalSince1970 - last < 90 * 60
    }

    var coverage: [Coverage] {
        let time = now.timeIntervalSince1970
        let mac: Coverage
        if !installed {
            mac = Coverage(title: "Mac checker", state: "Not installed", detail: "Run mac/install.sh to start it.", good: false)
        } else if paused {
            mac = Coverage(title: "Mac checker", state: "Paused", detail: "Press Resume to start checking again.", good: false)
        } else if let finished = status?.lastFinished, time - finished > max(interval * 3, 600) {
            mac = Coverage(title: "Mac checker", state: "Stalled",
                           detail: "Last check \(Self.ago(finished, now: now)).", good: false)
        } else {
            let last = status?.lastFinished.map { "Last check \(Self.clock($0))." } ?? "First check on its way."
            mac = Coverage(title: "Mac checker", state: "Running", detail: "\(intervalText.capitalizedFirst). \(last)", good: true)
        }

        let github: Coverage
        if let info = status?.github {
            if githubRunning, let last = info.lastScheduled {
                github = Coverage(title: "GitHub backup", state: "Running",
                                  detail: "Last scheduled check \(Self.clock(last)).", good: true)
            } else if let last = info.lastScheduled {
                github = Coverage(title: "GitHub backup", state: "Not running",
                                  detail: "Last scheduled check \(Self.ago(last, now: now)).", good: false)
            } else {
                github = Coverage(title: "GitHub backup", state: "Not running",
                                  detail: "Its schedule has never started.", good: false)
            }
        } else {
            github = Coverage(title: "GitHub backup", state: "Unknown", detail: "Not asked yet.", good: false)
        }

        let asleep = githubRunning
            ? Coverage(title: "While this Mac sleeps", state: "GitHub covers",
                       detail: "About every 15 minutes, with phone alerts.", good: true)
            : Coverage(title: "While this Mac sleeps", state: "Nothing checks",
                       detail: "Keep it awake, or get the GitHub backup going.", good: false)

        let phone = status?.phoneAlerts == true
        let alerts = Coverage(title: "Alerts", state: phone ? "Mac and phone" : "Mac only",
                              detail: "Checkout opens on a restock.", good: true)
        return [mac, github, asleep, alerts]
    }

    // MARK: Rules

    private var allWanted: [Variant] {
        shops.flatMap { $0.products ?? [] }.flatMap { $0.wanted }
    }

    var wantedTotal: Int { allWanted.count }
    var wantedAlerting: Int { allWanted.filter { $0.muted == nil }.count }

    /// Colours seen on Medium listings, for the rules editor.
    var knownColours: [String] {
        var seen = Set(allWanted.compactMap { $0.colour }.filter { !$0.isEmpty })
        seen.formUnion(rules.excludedColours ?? [])
        return seen.sorted()
    }

    func save(_ newRules: Rules) {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(newRules) {
            try? data.write(to: file("rules.json"), options: .atomic)
        }
        refresh()
        checkNow()  // so the board shows the new rules straight away
    }

    // MARK: Timeline

    func timeline(hours: Double) -> Timeline {
        let end = now.timeIntervalSince1970
        var line = Timeline(from: end - hours * 3600, to: end)
        guard let first = history.first else {
            line.segments = [Segment(id: 0, kind: .before, start: line.from, end: end)]
            return line
        }
        // A gap is a wait much longer than the interval in force at the time.
        func allowed(_ run: Run?) -> Double { max((run?.every ?? interval) * 2.5, 300) }

        // Stretches of back-to-back checks, over the whole history.
        var groups: [(start: Double, end: Double)] = []
        for run in history {
            if let last = groups.last, run.at - last.end <= allowed(run) {
                groups[groups.count - 1].end = run.at
            } else {
                groups.append((run.at, run.at))
            }
        }
        if let last = groups.last, end - last.end <= allowed(nil) {
            groups[groups.count - 1].end = end
        }

        var pieces: [Segment] = []
        func add(_ kind: Segment.Kind, _ start: Double, _ stop: Double) {
            let from = max(start, line.from), to = min(stop, end)
            if to - from > 0.5 { pieces.append(Segment(id: pieces.count, kind: kind, start: from, end: to)) }
        }
        var cursor = line.from
        if first.at > cursor {
            add(.before, cursor, first.at)
            cursor = first.at
        }
        for group in groups where group.end > cursor {
            if group.start > cursor {
                add(.gap, cursor, group.start)
                line.longestGap = max(line.longestGap, group.start - cursor)
            }
            add(.checked, max(group.start, cursor), group.end)
            cursor = max(cursor, group.end)
        }
        if end - cursor > 0.5 {
            add(.gap, cursor, end)
            line.longestGap = max(line.longestGap, end - cursor)
        }
        line.segments = pieces

        let inRange = history.filter { $0.at >= line.from }
        line.checks = inRange.count
        line.firstCheck = inRange.first?.at
        var before = history.last(where: { $0.at < line.from })?.mediums ?? 0
        for run in inRange {
            let found = run.mediums ?? 0
            if found > 0 && before == 0 { line.restocks.append(run.at) }
            before = found
        }
        return line
    }

    // MARK: Text helpers

    static func ago(_ time: Double, now: Date) -> String {
        let seconds = Int(now.timeIntervalSince1970 - time)
        if seconds < 5 { return "just now" }
        if seconds < 60 { return "\(seconds) seconds ago" }
        if seconds < 3600 { return seconds < 120 ? "1 minute ago" : "\(seconds / 60) minutes ago" }
        if seconds < 86400 { return seconds < 7200 ? "1 hour ago" : "\(seconds / 3600) hours ago" }
        return seconds < 172800 ? "1 day ago" : "\(seconds / 86400) days ago"
    }

    static func clock(_ time: Double) -> String {
        Date(timeIntervalSince1970: time).formatted(date: .omitted, time: .shortened)
    }

    static func span(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 1 { return "under a minute" }
        if minutes < 60 { return minutes == 1 ? "1 minute" : "\(minutes) minutes" }
        let hours = Int((seconds / 3600).rounded())
        if hours < 48 { return hours == 1 ? "1 hour" : "\(hours) hours" }
        return "\(hours / 24) days"
    }

    /// "today", "yesterday" or a date, for when tracking of something began.
    static func day(_ time: Double) -> String {
        let date = Date(timeIntervalSince1970: time)
        if Calendar.current.isDateInToday(date) { return "today" }
        if Calendar.current.isDateInYesterday(date) { return "yesterday" }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// What has been seen of the Mediums in one listing.
    func historyLine(_ product: Product) -> String {
        let mine = product.wanted
        guard !mine.isEmpty else { return "No Medium offered in this listing." }
        var text: String
        if let since = mine.compactMap({ $0.availableSince }).min() {
            text = "Medium in stock since \(Self.clock(since))."
        } else if let last = mine.filter({ $0.lastEnd != nil }).max(by: { ($0.lastEnd ?? 0) < ($1.lastEnd ?? 0) }),
                  let stop = last.lastEnd {
            text = "Medium last in stock \(Self.ago(stop, now: now)), for \(Self.span(stop - (last.lastStart ?? stop)))."
        } else if let began = mine.compactMap({ $0.firstSeen }).min() {
            text = "Medium not seen since tracking began \(Self.day(began))."
        } else {
            text = "Medium not seen yet."
        }
        if let changed = mine.first(where: { $0.pricePrevious != nil }),
           let was = changed.pricePrevious, let at = changed.priceChangedAt {
            text += " Price was \(price(was)) until \(Self.ago(at, now: now))."
        } else {
            text += " Price unchanged."
        }
        return text
    }

    // MARK: Actions

    private func launch(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    func checkNow() {
        // The flag tells the checker to run even though a check is not due yet.
        FileManager.default.createFile(atPath: file("check-now").path, contents: nil)
        launch("/bin/launchctl", ["kickstart", "gui/\(getuid())/\(Self.jobLabel)"])
    }

    func togglePause() {
        let flag = file("paused")
        if paused {
            try? FileManager.default.removeItem(at: flag)
            checkNow()
        } else {
            FileManager.default.createFile(atPath: flag.path, contents: nil)
        }
        refresh()
    }

    func sendTestAlert() {
        launch(file("venv/bin/python").path, [file("mac_watch.py").path, "--test"])
    }

    func open(_ link: String?) {
        guard let link, link.hasPrefix("https://"), let url = URL(string: link) else { return }
        NSWorkspace.shared.open(url)
    }
}

func price(_ value: Double?) -> String {
    guard let value, value > 0 else { return "" }
    return value == value.rounded() ? String(format: "$%.0f", value) : String(format: "$%.2f", value)
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
