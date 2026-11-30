import SwiftUI

enum Palette {
    static let navy = Color(red: 0.043, green: 0.133, blue: 0.224)
    static let navyLight = Color(red: 0.09, green: 0.22, blue: 0.36)
    static let orange = Color(red: 1.0, green: 0.54, blue: 0.24)
    static let green = Color(red: 0.16, green: 0.66, blue: 0.42)
    static let yellow = Color(red: 0.90, green: 0.68, blue: 0.10)
}

struct Card: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08)))
    }
}

extension View {
    func card() -> some View { modifier(Card()) }
}

// MARK: Main window

struct MainView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        ScrollView {
            MainContent()
        }
        .frame(minWidth: 620, idealWidth: 720, minHeight: 520, idealHeight: 780)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct MainContent: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(spacing: 14) {
            HeroCard()
            ForEach(store.inStock) { item in
                InStockRow(item: item)
            }
            ForEach(store.shops) { shop in
                ShopCard(shop: shop)
            }
            if !store.shops.isEmpty {
                Legend()
            }
            ActivityCard()
        }
        .padding(20)
    }
}

// MARK: Hero

struct HeroCard: View {
    @EnvironmentObject var store: Store

    var body: some View {
        HStack(spacing: 22) {
            CountdownRing()
            VStack(alignment: .leading, spacing: 6) {
                Text(store.headline)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(store.inStock.isEmpty ? Color.white : Palette.orange)
                Text(store.subline)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.75))
                HStack(spacing: 8) {
                    Button("Check now") { store.checkNow() }
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.orange)
                        .disabled(!store.installed || store.isChecking || store.paused)
                    Button(store.paused ? "Resume" : "Pause") { store.togglePause() }
                        .disabled(!store.installed)
                    Button("Test alert") { store.sendTestAlert() }
                        .disabled(!store.installed)
                }
                .padding(.top, 8)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 6) {
                Tag(text: "Every \(Int(store.interval / 60)) min", symbol: "clock")
                Tag(text: store.status?.phoneAlerts == true ? "Phone alerts on" : "Phone alerts off",
                    symbol: "iphone")
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(LinearGradient(colors: [Palette.navy, Palette.navyLight],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .environment(\.colorScheme, .dark)
    }
}

struct Tag: View {
    let text: String
    let symbol: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Capsule().fill(.white.opacity(0.12)))
    }
}

struct CountdownRing: View {
    @EnvironmentObject var store: Store

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.14), lineWidth: 9)
            Circle()
                .trim(from: 0, to: store.isChecking ? 1 : store.progress)
                .stroke(Palette.orange, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.5), value: store.progress)
            VStack(spacing: 2) {
                if store.isChecking {
                    ProgressView().controlSize(.small)
                } else {
                    Text(store.countdownText)
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                Text(store.isChecking ? "checking" : (store.paused ? "no checks" : "next check"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .frame(width: 104, height: 104)
    }
}

// MARK: In stock

struct InStockRow: View {
    @EnvironmentObject var store: Store
    let item: StockItem

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "bag.fill")
                .font(.system(size: 20))
                .foregroundStyle(Palette.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(item.product ?? "Ski Guide Jacket") (\(item.variant ?? "Medium"))")
                    .font(.headline)
                Text("\(item.shop ?? "") · \(price(item.price))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Open checkout") { store.open(item.cart ?? item.url) }
                .buttonStyle(.borderedProminent)
                .tint(Palette.green)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.green.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.green.opacity(0.5)))
    }
}

func price(_ value: Double?) -> String {
    guard let value, value > 0 else { return "" }
    return value == value.rounded() ? String(format: "$%.0f", value) : String(format: "$%.2f", value)
}

// MARK: Shops

struct ShopCard: View {
    @EnvironmentObject var store: Store
    let shop: Shop

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(shop.name).font(.headline)
                Button { store.open(shop.site) } label: {
                    Image(systemName: "arrow.up.right.square")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Open the shop")
                Spacer()
                StatusPill(shop: shop)
            }
            if let problem = shop.problems?.first {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Palette.yellow)
                    .lineLimit(2)
            }
            let products = shop.products ?? []
            if products.isEmpty {
                Text("No Ski Guide Jacket listed here right now.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(products.enumerated()), id: \.offset) { _, product in
                ProductRow(product: product)
            }
            if let checked = shop.checkedAt {
                Text("Checked \(Store.ago(checked, now: store.now))")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .card()
    }
}

struct StatusPill: View {
    let shop: Shop

    var body: some View {
        let (text, colour): (String, Color) = {
            switch shop.state {
            case "checking": return ("Checking…", Palette.orange)
            case "waiting": return ("Waiting", .secondary)
            case "problem": return ("Problem", Palette.yellow)
            default: return (shop.mediums ?? 0) > 0 ? ("Medium in stock", Palette.green) : ("No Medium", .secondary)
            }
        }()
        HStack(spacing: 6) {
            if shop.state == "checking" {
                ProgressView().controlSize(.mini)
            }
            Text(text).font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(colour)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Capsule().fill(colour.opacity(0.14)))
    }
}

struct ProductRow: View {
    @EnvironmentObject var store: Store
    let product: Product

    /// Variants grouped by colour or condition, in the order the shop lists them.
    private var groups: [(name: String, variants: [Variant])] {
        var order: [String] = []
        var byName: [String: [Variant]] = [:]
        for variant in product.variants ?? [] {
            let name = variant.group ?? ""
            if byName[name] == nil { order.append(name) }
            byName[name, default: []].append(variant)
        }
        return order.map { (name: $0, variants: byName[$0] ?? []) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button { store.open(product.url) } label: {
                    Text(product.title ?? "Product").font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(.plain)
                .help("Open the product page")
                if let detail = product.detail, !detail.isEmpty {
                    Text(detail).font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Spacer()
                Text(price(product.variants?.first(where: { $0.wanted == true })?.price
                           ?? product.variants?.first?.price))
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                HStack(spacing: 5) {
                    if !group.name.isEmpty {
                        Text(group.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 84, alignment: .leading)
                            .lineLimit(1)
                    }
                    ForEach(Array(group.variants.enumerated()), id: \.offset) { _, variant in
                        SizeChip(variant: variant)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

struct SizeChip: View {
    @EnvironmentObject var store: Store
    let variant: Variant

    var body: some View {
        let available = variant.available == true
        let wanted = variant.wanted == true
        Button {
            if available { store.open(variant.cart) }
        } label: {
            Text(variant.size ?? "?")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .frame(minWidth: 26)
                .padding(.horizontal, 5)
                .padding(.vertical, 4)
                .foregroundStyle(available ? Color.white : Color.secondary)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(available ? Palette.green : Color.primary.opacity(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(wanted ? Palette.orange : Color.clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .help(available ? "In stock. Click to open the checkout." : "Sold out")
    }
}

struct Legend: View {
    var body: some View {
        HStack(spacing: 14) {
            legendItem(fill: Palette.green, stroke: .clear, text: "In stock")
            legendItem(fill: Color.primary.opacity(0.07), stroke: .clear, text: "Sold out")
            legendItem(fill: Color.primary.opacity(0.07), stroke: Palette.orange, text: "Your size")
            Spacer()
        }
        .padding(.horizontal, 4)
    }

    private func legendItem(fill: Color, stroke: Color, text: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 4)
                .fill(fill)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(stroke, lineWidth: 2))
                .frame(width: 18, height: 14)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: Activity

struct ActivityCard: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let runs = Array(store.history.suffix(70))
        let lastHour = store.history.filter { store.now.timeIntervalSince1970 - $0.at < 3600 }.count
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Activity").font(.headline)
                Spacer()
                Text("\(lastHour) \(lastHour == 1 ? "check" : "checks") in the last hour")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if runs.isEmpty {
                Text("Checks will appear here as they happen.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(runs, id: \.at) { run in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(colour(run))
                            .frame(width: 5, height: 8 + min(run.seconds ?? 1, 8) / 8 * 30)
                            .help(tip(run))
                    }
                }
                .frame(height: 40, alignment: .bottom)
                Text("One bar per check; taller bars took longer. Green found nothing, orange found a Medium, yellow had a shop problem.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .card()
    }

    private func colour(_ run: Run) -> Color {
        if (run.mediums ?? 0) > 0 { return Palette.orange }
        if (run.problems ?? 0) > 0 { return Palette.yellow }
        return Palette.green.opacity(0.75)
    }

    private func tip(_ run: Run) -> String {
        let time = Date(timeIntervalSince1970: run.at).formatted(date: .omitted, time: .shortened)
        return "\(time) · \(String(format: "%.1f", run.seconds ?? 0)) s"
    }
}
