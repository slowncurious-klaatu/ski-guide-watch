import SwiftUI

// The right-hand column: restock banner, timeline, one card per shop, legend.

struct MainColumn: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(spacing: 16) {
            ForEach(store.inStock) { item in
                RestockBanner(item: item)
            }
            TimelineCard()
            ForEach(store.shops) { shop in
                ShopCard(shop: shop)
            }
            if !store.shops.isEmpty {
                Legend()
            }
        }
    }
}

// MARK: Restock

struct RestockBanner: View {
    @EnvironmentObject var store: Store
    let item: StockItem

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text("IN STOCK NOW").font(F.board(13)).tracking(1.8)
                Text("\(item.variant ?? "Medium") · \(price(item.price))".uppercased())
                    .font(F.board(30))
                    .tracking(0.6)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(item.product ?? "Ski Guide Jacket") at \(item.shop ?? "the shop")")
                    .font(F.body(14, .medium))
            }
            Spacer(minLength: 12)
            Button {
                store.open(item.cart ?? item.url)
            } label: {
                Text("OPEN CHECKOUT")
                    .font(F.board(18))
                    .tracking(1.6)
                    .padding(.horizontal, 24)
                    .frame(minHeight: 50)
                    .foregroundStyle(T.text)
                    .background(RoundedRectangle(cornerRadius: 12).fill(T.ground))
            }
            .buttonStyle(.plain)
        }
        .padding(22)
        .foregroundStyle(T.ground)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(T.accent))
    }
}

// MARK: Timeline

struct TimelineCard: View {
    @EnvironmentObject var store: Store

    private let ranges: [(label: String, hours: Double)] = [("2 H", 2), ("24 H", 24), ("7 D", 168)]

    var body: some View {
        let line = store.timeline(hours: store.timelineHours)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("TIMELINE").font(F.board(24)).tracking(1.4)
                Spacer()
                HStack(spacing: 0) {
                    ForEach(Array(ranges.enumerated()), id: \.offset) { index, range in
                        Button {
                            store.timelineHours = range.hours
                        } label: {
                            Text(range.label)
                                .font(F.board(14, store.timelineHours == range.hours ? .bold : .semibold))
                                .tracking(1.2)
                                .frame(width: 54, height: 34)
                                .foregroundStyle(store.timelineHours == range.hours ? T.ground : T.text)
                                .background(store.timelineHours == range.hours ? T.text : Color.clear)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .leading) {
                            if index > 0 { Rectangle().fill(T.buttonEdge).frame(width: 1) }
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(T.buttonEdge))
            }

            TimelineStrip(line: line)
                .frame(height: 32)

            HStack {
                Text(axis(line.from))
                Spacer()
                Text(axis((line.from + line.to) / 2))
                Spacer()
                Text("\(axis(line.to)), now")
            }
            .font(F.body(12))
            .monospacedDigit()
            .foregroundStyle(T.muted)

            HStack(alignment: .top, spacing: 16) {
                Text(summary(line))
                    .font(F.body(13))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                HStack(spacing: 14) {
                    LegendSwatch(fill: T.bar, text: "Checked")
                    LegendSwatch(edge: T.accent, width: 2, text: "Gap")
                    LegendSwatch(edge: T.buttonEdge, dashed: true, text: "Before history")
                    HStack(spacing: 7) {
                        Capsule().fill(T.accent).frame(width: 4, height: 15)
                        Text("Restock").font(F.body(12)).foregroundStyle(T.muted)
                    }
                }
            }
            .padding(.top, 12)
            .overlay(alignment: .top) { Rectangle().fill(T.line).frame(height: 1) }
        }
        .panel()
    }

    private func axis(_ time: Double) -> String {
        let date = Date(timeIntervalSince1970: time)
        if store.timelineHours > 24 { return date.formatted(.dateTime.weekday(.abbreviated).hour()) }
        return date.formatted(date: .omitted, time: .shortened)
    }

    private func summary(_ line: Timeline) -> String {
        guard line.checks > 0, let first = line.firstCheck else { return "No checks in this period." }
        var text = "\(line.checks) \(line.checks == 1 ? "check" : "checks") since \(axis(first))."
        switch line.gaps {
        case 0: text += " No gaps."
        case 1: text += " One gap of \(Store.span(line.longestGap))."
        default: text += " \(line.gaps) gaps, the longest \(Store.span(line.longestGap))."
        }
        switch line.restocks.count {
        case 0: text += " No restocks."
        case 1: text += " One restock."
        default: text += " \(line.restocks.count) restocks."
        }
        return text
    }
}

struct TimelineStrip: View {
    let line: Timeline

    var body: some View {
        GeometryReader { geo in
            let total = max(line.to - line.from, 1)
            ZStack(alignment: .leading) {
                ForEach(line.segments) { segment in
                    let x = (segment.start - line.from) / total * geo.size.width
                    let width = max((segment.end - segment.start) / total * geo.size.width - 3, 2)
                    shape(segment.kind)
                        .frame(width: width, height: geo.size.height)
                        .offset(x: x)
                }
                ForEach(line.restocks, id: \.self) { time in
                    Capsule().fill(T.accent)
                        .frame(width: 4, height: geo.size.height + 8)
                        .offset(x: (time - line.from) / total * geo.size.width - 2, y: -4)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Timeline of checks, gaps and restocks")
    }

    @ViewBuilder
    private func shape(_ kind: Segment.Kind) -> some View {
        switch kind {
        case .checked:
            RoundedRectangle(cornerRadius: 5).fill(T.bar)
        case .gap:
            RoundedRectangle(cornerRadius: 5).strokeBorder(T.accent, lineWidth: 2)
        case .before:
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(T.buttonEdge, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
    }
}

// MARK: Shops

struct ShopCard: View {
    @EnvironmentObject var store: Store
    let shop: Shop

    var body: some View {
        let all = shop.products ?? []
        let shown = store.mySizeOnly ? all.filter { !$0.wanted.isEmpty } : all
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(shop.name.uppercased()).font(F.board(24)).tracking(1.4)
                Button { store.open(shop.site) } label: {
                    Text(host(shop.site)).font(F.body(12)).foregroundStyle(T.muted).underline()
                }
                .buttonStyle(.plain)
                .help("Open the shop")
                Spacer()
                badge(listed: !all.isEmpty)
            }
            if let problem = shop.problems?.first {
                Text(problem)
                    .font(F.body(12))
                    .foregroundStyle(T.accent)
                    .lineLimit(2)
                    .padding(.top, 8)
            }
            if all.isEmpty {
                Text("No Ski Guide Jacket is listed here right now. The shop's search is checked every time.")
                    .font(F.body(14))
                    .foregroundStyle(T.muted)
                    .padding(.top, 10)
            } else if shown.isEmpty {
                Text("No listing here offers a Medium.")
                    .font(F.body(14))
                    .foregroundStyle(T.muted)
                    .padding(.top, 10)
            }
            ForEach(Array(shown.enumerated()), id: \.offset) { _, product in
                ProductRow(product: product)
                    .padding(.top, 12)
                    .overlay(alignment: .top) { Rectangle().fill(T.line).frame(height: 1) }
                    .padding(.top, 12)
            }
        }
        .panel()
    }

    @ViewBuilder
    private func badge(listed: Bool) -> some View {
        if shop.state == "checking" {
            HStack(spacing: 7) {
                ProgressView().controlSize(.mini)
                Badge(text: "Checking", colour: T.accent)
            }
        } else if shop.state == "problem" {
            Badge(text: "Problem", colour: T.accent)
        } else if (shop.mediums ?? 0) > 0 {
            Badge(text: "Medium in stock", filled: true)
        } else {
            Badge(text: listed ? "No Medium" : "Not listed")
        }
    }

    private func host(_ site: String?) -> String {
        guard let site, let host = URL(string: site)?.host else { return "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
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

    private var shownPrice: String {
        price(product.wanted.first?.price ?? product.variants?.first?.price)
    }

    var body: some View {
        let quiet = product.wanted.isEmpty || product.mutedReason != nil
        if (product.variants ?? []).count <= 3 {
            // A short listing fits on one line: name, sizes, price.
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    name(quiet: quiet)
                    note
                }
                .frame(width: 250, alignment: .leading)
                HStack(spacing: 14) {
                    ForEach(Array((product.variants ?? []).enumerated()), id: \.offset) { _, variant in
                        HStack(spacing: 8) {
                            SizeChip(variant: variant)
                            Text(variant.group ?? "").font(F.body(13)).foregroundStyle(T.muted)
                        }
                    }
                }
                Spacer(minLength: 8)
                Text(shownPrice).font(F.body(14)).monospacedDigit().foregroundStyle(T.muted)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    name(quiet: quiet)
                    Spacer()
                    Text(shownPrice).font(F.body(14)).monospacedDigit().foregroundStyle(T.muted)
                }
                note
                ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                    HStack(spacing: 6) {
                        Text(group.name)
                            .font(F.body(14))
                            .foregroundStyle(T.muted)
                            .lineLimit(1)
                            .frame(width: 110, alignment: .leading)
                        ForEach(Array(group.variants.enumerated()), id: \.offset) { _, variant in
                            SizeChip(variant: variant)
                        }
                    }
                }
            }
        }
    }

    private func name(quiet: Bool) -> some View {
        let detail = product.detail ?? ""
        return Button { store.open(product.url) } label: {
            Text(detail.isEmpty ? (product.title ?? "Listing") : detail)
                .font(F.body(15, .semibold))
                .foregroundStyle(quiet ? T.muted : T.text)
                .lineLimit(1)
        }
        .buttonStyle(.plain)
        .help("\(product.title ?? "Listing"). Click to open the product page.")
    }

    @ViewBuilder
    private var note: some View {
        if let reason = product.mutedReason {
            Text("MUTED · \(reason.uppercased())")
                .font(F.board(12, .semibold))
                .tracking(1.3)
                .foregroundStyle(T.muted)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(T.edge))
        } else {
            Text(store.historyLine(product))
                .font(F.body(12))
                .foregroundStyle(T.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct Legend: View {
    var body: some View {
        HStack(spacing: 16) {
            LegendSwatch(fill: T.text, text: "In stock")
            LegendSwatch(edge: T.edge, text: "Sold out")
            LegendSwatch(edge: T.accent, width: 2, text: "Your size, would alert")
            LegendSwatch(edge: T.dashed, dashed: true, text: "Your size, muted by a rule")
            LegendSwatch(fill: T.accent, text: "Your size, in stock")
            Spacer()
        }
        .padding(.horizontal, 4)
    }
}
