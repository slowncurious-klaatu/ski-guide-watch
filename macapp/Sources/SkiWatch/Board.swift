import SwiftUI

// The window: a coverage strip on top, the status pane on the left, shops on the right.

struct MainView: View {
    var body: some View {
        Board(scrolls: true)
            .frame(minWidth: 1040, idealWidth: 1240, minHeight: 640, idealHeight: 920)
            .background(T.ground)
            .preferredColorScheme(.dark)
    }
}

struct Board: View {
    /// False only when the window is drawn into an image, where nothing can scroll.
    let scrolls: Bool

    var body: some View {
        VStack(spacing: 16) {
            CoverageStrip()
            HStack(alignment: .top, spacing: 20) {
                if scrolls {
                    ScrollView { Sidebar() }
                        .frame(width: 340)
                        .background(RoundedRectangle(cornerRadius: 16).fill(T.panel))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(T.line))
                    ScrollView { MainColumn() }
                } else {
                    Sidebar()
                        .frame(width: 340)
                        .background(RoundedRectangle(cornerRadius: 16).fill(T.panel))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(T.line))
                    MainColumn()
                }
            }
        }
        .padding(24)
        .foregroundStyle(T.text)
    }
}

// MARK: Coverage

struct CoverageStrip: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let cells = store.coverage
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
                VStack(alignment: .leading, spacing: 4) {
                    BoardLabel(text: cell.title)
                    HStack(spacing: 9) {
                        Circle()
                            .fill(cell.good ? T.text : Color.clear)
                            .overlay(Circle().strokeBorder(cell.good ? Color.clear : T.accent, lineWidth: 2))
                            .frame(width: 10, height: 10)
                        Text(cell.state.uppercased())
                            .font(F.board(21))
                            .tracking(1.2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(cell.good ? T.text : T.accent)
                    }
                    Text(cell.detail)
                        .font(F.body(12))
                        .foregroundStyle(T.muted)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .leading) {
                    if index > 0 { Rectangle().fill(T.line).frame(width: 1) }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(RoundedRectangle(cornerRadius: 16).fill(T.panel))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(T.line))
    }
}

// MARK: Left pane

struct Sidebar: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 10) {
                Image(systemName: "mountain.2.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(T.accent)
                Text("SKI WATCH").font(F.board(21)).tracking(2.6)
                Spacer()
                Text("MEN'S M")
                    .font(F.board(13, .semibold))
                    .tracking(1.4)
                    .foregroundStyle(T.muted)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(T.edge))
            }

            VStack(alignment: .leading, spacing: 8) {
                BoardLabel(text: "Status")
                Text(store.headline.uppercased())
                    .font(F.board(46))
                    .tracking(0.4)
                    .lineSpacing(-6)
                    .foregroundStyle(store.inStock.isEmpty ? T.text : T.accent)
                    .fixedSize(horizontal: false, vertical: true)
                Text(store.subline)
                    .font(F.body(14))
                    .foregroundStyle(store.inStock.isEmpty ? T.muted : T.text)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    BoardLabel(text: "Next check")
                    Spacer()
                    Menu {
                        Picker("Check", selection: Binding(
                            get: { store.interval },
                            set: { store.setInterval($0) })) {
                            ForEach(Store.intervalChoices, id: \.self) { seconds in
                                Text("Every \(Store.intervalName(seconds))").tag(seconds)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } label: {
                        Text(store.intervalText.uppercased())
                            .font(F.board(13, .semibold))
                            .tracking(1.2)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(!store.installed)
                    .help("Change how often the shops are checked")
                }
                Text(store.countdownText.uppercased())
                    .font(F.board(88, .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(height: 84, alignment: .leading)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(T.line)
                        Capsule().fill(T.accent)
                            .frame(width: max(6, geo.size.width * store.progress))
                            .animation(.linear(duration: 0.5), value: store.progress)
                    }
                }
                .frame(height: 6)
                if let perHour = store.requestsPerHour {
                    Text("About \(perHour) page requests an hour to the shops.")
                        .font(F.body(12))
                        .foregroundStyle(T.muted)
                }
            }

            HStack(spacing: 10) {
                Button("Check now") { store.checkNow() }
                    .buttonStyle(BoardButton(primary: true))
                    .disabled(!store.installed || store.isChecking || store.paused)
                    .frame(width: 124)
                Button(store.paused ? "Resume" : "Pause") { store.togglePause() }
                    .buttonStyle(BoardButton())
                    .disabled(!store.installed)
                Button("Test") { store.sendTestAlert() }
                    .buttonStyle(BoardButton())
                    .disabled(!store.installed)
                    .help("Send a test alert to this Mac and your phone")
            }

            RulesSummary(editing: $store.editingRules)

            HStack {
                Text("Show my size only").font(F.body(14))
                Spacer()
                Toggle("Show my size only", isOn: $store.mySizeOnly)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(T.accent)
            }
            .padding(.top, 14)
            .overlay(alignment: .top) { Rectangle().fill(T.line).frame(height: 1) }
        }
        .padding(24)
        .sheet(isPresented: $store.editingRules) {
            RulesSheet(rules: store.rules).environmentObject(store)
        }
    }
}

struct RulesSummary: View {
    @EnvironmentObject var store: Store
    @Binding var editing: Bool

    var body: some View {
        let rules = store.rules
        let excluded = rules.excludedColours?.count ?? 0
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                BoardLabel(text: "Alert rules")
                Spacer()
                Text("alert me only when").font(F.body(12)).foregroundStyle(T.muted)
            }
            .padding(.bottom, 10)
            row("Price is at most", rules.maxPrice.map { price($0) } ?? "Any")
            row("Condition is at least", (rules.minCondition ?? "any").capitalized)
            row("Colour is", excluded == 0 ? "Any" : "All but \(excluded)")
            HStack {
                Text(store.wantedTotal == 0
                     ? "No Medium listings yet"
                     : "\(store.wantedAlerting) of \(store.wantedTotal) Medium listings would alert")
                    .font(F.body(13))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Edit rules") { editing = true }
                    .buttonStyle(BoardButton(height: 38))
                    .frame(width: 112)
                    .disabled(!store.installed)
            }
            .padding(.top, 12)
            .overlay(alignment: .top) { Rectangle().fill(T.line).frame(height: 1) }
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).font(F.body(14))
            Spacer()
            Text(value.uppercased())
                .font(F.board(16))
                .tracking(0.8)
                .padding(.horizontal, 11)
                .padding(.vertical, 3)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(T.buttonEdge))
        }
        .padding(.vertical, 9)
        .overlay(alignment: .top) { Rectangle().fill(T.line).frame(height: 1) }
    }
}

// MARK: Rules editor

final class RulesDraft: ObservableObject {
    @Published var priceText: String
    @Published var condition: String
    @Published var excluded: Set<String>

    init(_ rules: Rules) {
        priceText = rules.maxPrice.map { String(format: "%.0f", $0) } ?? ""
        condition = (rules.minCondition ?? "any").lowercased()
        excluded = Set(rules.excludedColours ?? [])
    }

    var rules: Rules {
        let number = Double(priceText.filter { "0123456789.".contains($0) })
        return Rules(maxPrice: (number ?? 0) > 0 ? number : nil,
                     minCondition: condition == "any" ? nil : condition,
                     excludedColours: excluded.isEmpty ? nil : excluded.sorted())
    }
}

struct RulesSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    // The values being edited. (Plain @State needs full Xcode to build; this does not.)
    @StateObject private var draft: RulesDraft

    init(rules: Rules) {
        _draft = StateObject(wrappedValue: RulesDraft(rules))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("ALERT RULES").font(F.board(26)).tracking(1.6)
                Text("A Medium that breaks a rule still shows on the board, but it does not alert you or open a checkout.")
                    .font(F.body(13))
                    .foregroundStyle(T.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 8) {
                BoardLabel(text: "Price is at most")
                HStack(spacing: 8) {
                    Text("$").font(F.board(20)).foregroundStyle(T.muted)
                    TextField("No limit", text: $draft.priceText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 120)
                    Text("Leave empty for no limit.").font(F.body(12)).foregroundStyle(T.muted)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                BoardLabel(text: "Condition is at least")
                Picker("Condition", selection: $draft.condition) {
                    Text("Any").tag("any")
                    Text("Great").tag("great")
                    Text("Excellent").tag("excellent")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text("Only second-hand listings have a condition. New stock always passes.")
                    .font(F.body(12))
                    .foregroundStyle(T.muted)
            }

            VStack(alignment: .leading, spacing: 8) {
                BoardLabel(text: "Alert for these colours")
                if store.knownColours.isEmpty {
                    Text("No colours seen yet.").font(F.body(13)).foregroundStyle(T.muted)
                }
                ForEach(store.knownColours, id: \.self) { colour in
                    Toggle(colour, isOn: Binding(
                        get: { !draft.excluded.contains(colour) },
                        set: { wanted in
                            if wanted { draft.excluded.remove(colour) } else { draft.excluded.insert(colour) }
                        }))
                        .toggleStyle(.checkbox)
                        .font(F.body(14))
                }
            }

            HStack(spacing: 10) {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(BoardButton())
                    .frame(width: 110)
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    store.save(draft.rules)
                    dismiss()
                }
                .buttonStyle(BoardButton(primary: true))
                .frame(width: 110)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(26)
        .frame(width: 440)
        .foregroundStyle(T.text)
        .background(T.panel)
        .preferredColorScheme(.dark)
    }
}
