import AppKit
import Foundation

// What mac_watch.py writes to status.json. Every field is optional so an older
// or half-finished file never stops the app from showing what it can.

struct Variant: Codable, Hashable {
    var size: String?
    var group: String?
    var available: Bool?
    var wanted: Bool?
    var price: Double?
    var cart: String?
}

struct Product: Codable, Hashable {
    var title: String?
    var detail: String?
    var url: String?
    var variants: [Variant]?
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
}

struct Run: Codable, Hashable {
    var at: Double
    var seconds: Double?
    var mediums: Int?
    var problems: Int?
}

/// Reads the checker's files twice a second and exposes them to the views.
final class Store: ObservableObject {
    static let jobLabel = "com.skiwatch.checker"

    let folder: URL

    @Published var status: Status?
    @Published var history: [Run] = []
    @Published var paused = false
    @Published var installed = false
    @Published var now = Date()

    private var statusStamp: Date?
    private var historyStamp: Date?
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

    private func stamp(_ name: String) -> Date? {
        let path = folder.appendingPathComponent(name).path
        return (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    func refresh() {
        now = Date()
        let files = FileManager.default
        installed = files.fileExists(atPath: folder.appendingPathComponent("mac_watch.py").path)
        let isPaused = files.fileExists(atPath: folder.appendingPathComponent("paused").path)
        if isPaused != paused { paused = isPaused }

        let newStatusStamp = stamp("status.json")
        if newStatusStamp != statusStamp {
            statusStamp = newStatusStamp
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            if let data = try? Data(contentsOf: folder.appendingPathComponent("status.json")),
               let decoded = try? decoder.decode(Status.self, from: data) {
                status = decoded
            }
        }

        let newHistoryStamp = stamp("history.jsonl")
        if newHistoryStamp != historyStamp {
            historyStamp = newHistoryStamp
            let text = (try? String(contentsOf: folder.appendingPathComponent("history.jsonl"), encoding: .utf8)) ?? ""
            let decoder = JSONDecoder()
            history = text.split(separator: "\n").compactMap {
                try? decoder.decode(Run.self, from: Data($0.utf8))
            }
        }
    }

    // MARK: What the views ask

    var isChecking: Bool { status?.state == "checking" }
    var inStock: [StockItem] { status?.inStock ?? [] }
    var shops: [Shop] { status?.shops ?? [] }
    var interval: Double { max(status?.interval ?? 120, 10) }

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
        case 1: return "1 Medium in stock"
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
        return "Last checked \(Self.ago(finished, now: now))"
    }

    var countdownText: String {
        if paused { return "Paused" }
        if isChecking { return "Checking" }
        guard let left = secondsToNext else { return "–" }
        if left <= 0 { return "Due" }
        let whole = Int(left.rounded(.up))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    /// 0 just after a check, 1 when the next one is due.
    var progress: Double {
        guard let left = secondsToNext else { return 0 }
        return min(max(1 - left / interval, 0), 1)
    }

    static func ago(_ time: Double, now: Date) -> String {
        let seconds = Int(now.timeIntervalSince1970 - time)
        if seconds < 5 { return "just now" }
        if seconds < 60 { return "\(seconds) seconds ago" }
        if seconds < 3600 { return seconds < 120 ? "1 minute ago" : "\(seconds / 60) minutes ago" }
        if seconds < 86400 { return seconds < 7200 ? "1 hour ago" : "\(seconds / 3600) hours ago" }
        return "\(seconds / 86400) days ago"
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
        launch("/bin/launchctl", ["kickstart", "gui/\(getuid())/\(Self.jobLabel)"])
    }

    func togglePause() {
        let flag = folder.appendingPathComponent("paused")
        if paused {
            try? FileManager.default.removeItem(at: flag)
            checkNow()
        } else {
            FileManager.default.createFile(atPath: flag.path, contents: nil)
        }
        refresh()
    }

    func sendTestAlert() {
        launch(folder.appendingPathComponent("venv/bin/python").path,
               [folder.appendingPathComponent("mac_watch.py").path, "--test"])
    }

    func open(_ link: String?) {
        guard let link, link.hasPrefix("https://"), let url = URL(string: link) else { return }
        NSWorkspace.shared.open(url)
    }
}
