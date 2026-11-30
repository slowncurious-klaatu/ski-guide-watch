import SwiftUI

// Ski Watch: a window and a menu bar item that show what the background checker
// (mac/mac_watch.py) is doing. The app only displays and controls it; quitting
// the app does not stop the checks.

@main
enum Main {
    static func main() {
        let arguments = CommandLine.arguments
        if let at = arguments.firstIndex(of: "--snapshot"), at + 1 < arguments.count {
            Snapshot.render(to: arguments[at + 1], arguments: arguments)
        } else {
            SkiWatchApp.main()
        }
    }
}

/// Draws the window's content into a PNG file without showing anything on screen.
///   SkiWatch --snapshot out.png [--folder <checker folder>] [--rules]
/// Used to check the layout after a change. --rules draws the rules editor instead.
enum Snapshot {
    static func render(to path: String, arguments: [String]) {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        var folder: URL?
        if let at = arguments.firstIndex(of: "--folder"), at + 1 < arguments.count {
            folder = URL(fileURLWithPath: arguments[at + 1])
        }
        let store = Store(folder: folder)
        let content: AnyView
        if arguments.contains("--rules") {
            content = AnyView(RulesSheet(rules: store.rules).environmentObject(store))
        } else {
            content = AnyView(Board(scrolls: false)
                .environmentObject(store)
                .frame(width: 1240)
                .fixedSize(horizontal: false, vertical: true)
                .background(T.ground))
        }
        let host = NSHostingView(rootView: content.preferredColorScheme(.dark))
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { exit(1) }
        host.cacheDisplay(in: host.bounds, to: image)
        guard let png = image.representation(using: .png, properties: [:]) else { exit(1) }
        do { try png.write(to: URL(fileURLWithPath: path)) } catch { exit(1) }
        exit(0)
    }
}

struct SkiWatchApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        Window("Ski Watch", id: "main") {
            MainView().environmentObject(store)
        }
        .defaultSize(width: 1240, height: 920)

        MenuBarExtra {
            MenuContent().environmentObject(store)
        } label: {
            Image(systemName: store.inStock.isEmpty ? "mountain.2.fill" : "bag.fill")
        }
    }
}

struct MenuContent: View {
    @EnvironmentObject var store: Store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(store.headline)
        Text(store.subline)
        Divider()
        ForEach(store.inStock) { item in
            Button("Open checkout: \(item.shop ?? "shop")") { store.open(item.cart ?? item.url) }
        }
        Button("Open Ski Watch") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Check now") { store.checkNow() }
            .disabled(!store.installed || store.isChecking || store.paused)
        Button(store.paused ? "Resume checks" : "Pause checks") { store.togglePause() }
            .disabled(!store.installed)
        Divider()
        Button("Quit (checks keep running)") { NSApp.terminate(nil) }
    }
}
