import SwiftUI

/// How the shelf is arranged on this phone: CD order and CDs taken off it.
/// Kept locally; removing a CD from the shelf never deletes it for the sender.
struct CDShelfArrangement: Codable, Equatable {
    var order: [String] = []
    var hidden: Set<String> = []

    static let key = "cd-shelf-arrangement"

    static func load(_ defaults: UserDefaults = .standard) -> CDShelfArrangement {
        guard let data = defaults.data(forKey: key),
              let value = try? JSONDecoder().decode(CDShelfArrangement.self, from: data) else { return CDShelfArrangement() }
        return value
    }

    func save(_ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    /// Visible CDs in shelf order: arranged ones first, then new ones (newest first).
    func arranged(_ tapes: [Mixtape]) -> [Mixtape] {
        let visible = tapes.filter { !hidden.contains($0.id) }
        let position = Dictionary(order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { a, _ in a })
        let placed = visible.filter { position[$0.id] != nil }.sorted { position[$0.id]! < position[$1.id]! }
        let fresh = visible.filter { position[$0.id] == nil }.sorted { $0.createdAt > $1.createdAt }
        return fresh + placed
    }

    mutating func move(_ id: String, by step: Int, in shelf: [Mixtape]) {
        var ids = shelf.map(\.id)
        guard let i = ids.firstIndex(of: id) else { return }
        let j = max(0, min(ids.count - 1, i + step))
        guard i != j else { return }
        ids.swapAt(i, j)
        order = ids
    }
}

extension Mixtape {
    /// Burned CDs (and CD-format mixtapes) live on the shelf.
    var isCD: Bool { design.isCD }
}

/// "My CDs": jewel cases on a glossy shelf. Tap one to replay it; long-press
/// to move it or take it off the shelf.
struct CDShelfView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Side: String, CaseIterable, Identifiable {
        case received, made
        var id: String { rawValue }
        var title: String { self == .received ? "Received" : "Made by me" }
    }

    @State private var side: Side = .received
    @State private var arrangement = CDShelfArrangement.load()
    @State private var playing: Mixtape?
    @State private var burning = false

    private var tapes: [Mixtape] {
        let source = side == .received ? app.social.receivedMixtapes : app.social.sentMixtapes
        return arrangement.arranged(source.filter(\.isCD))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Picker("Shelf", selection: $side) {
                    ForEach(Side.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("shelf.side")

                let list = tapes
                if list.isEmpty {
                    empty
                } else {
                    ForEach(Array(stride(from: 0, to: list.count, by: 3)), id: \.self) { start in
                        shelfRow(Array(list[start..<min(start + 3, list.count)]), all: list)
                    }
                }
            }
            .padding(20)
        }
        .fullScreenCover(item: $playing) { tape in CDRevealView(mixtape: tape).environment(app) }
        .sheet(isPresented: $burning) { CDStudioView(initialRecipientID: nil).environment(app) }
        .onChange(of: arrangement) { _, value in value.save() }
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Image("cd_case_closed").resizable().interpolation(.high).scaledToFit()
                .frame(width: 130).opacity(0.45)
                .accessibilityHidden(true)
            Text(side == .received ? "No CDs yet." : "You haven't burned a CD yet.")
                .font(.headline)
            Text(side == .received ? "When someone burns you one, it waits in your drawer." : "Burn one for a friend: a song, a playlist or your memories.")
                .font(.subheadline).foregroundStyle(Theme.softInk).multilineTextAlignment(.center)
            if side == .made {
                Button("Burn a CD") { burning = true }
                    .buttonStyle(.kitPrimary)
                    .frame(maxWidth: 240)
                    .disabled(app.social.connections.isEmpty)
                    .accessibilityIdentifier("shelf.burn")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private func shelfRow(_ row: [Mixtape], all: [Mixtape]) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 14) {
                ForEach(row) { tape in
                    caseButton(tape, all: all)
                }
                ForEach(0..<(3 - row.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity) }
            }
            .padding(.horizontal, 10)
            // The glossy shelf board.
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.98), Color(white: 0.78)], startPoint: .top, endPoint: .bottom))
                .frame(height: 12)
                .overlay(alignment: .top) { Rectangle().fill(.white).frame(height: 1) }
                .shadow(color: .black.opacity(0.18), radius: 8, y: 6)
                .accessibilityHidden(true)
        }
    }

    private func caseButton(_ tape: Mixtape, all: [Mixtape]) -> some View {
        let incoming = side == .received
        let sealed = incoming && !tape.isOpened
        return Button { playing = tape } label: {
            VStack(spacing: 6) {
                JewelCaseView(design: tape.design, title: sealed ? "" : tape.title)
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 4)
                Text(sealed ? "Sealed" : (tape.title.isEmpty ? "Untitled" : tape.title))
                    .font(.caption.weight(.semibold)).lineLimit(1)
                Text(incoming ? tape.sender.displayName : "to \(tape.recipient.displayName)")
                    .font(.caption2).foregroundStyle(Theme.softInk).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(sealed ? "Sealed CD from \(tape.sender.displayName)"
                            : "\(tape.title), \(incoming ? "from \(tape.sender.displayName)" : "to \(tape.recipient.displayName)")")
        .accessibilityIdentifier("shelf.cd.\(tape.sender.displayName)")
        .contextMenu {
            Button { move(tape, -1, all) } label: { Label("Move left", systemImage: "arrow.left") }
            Button { move(tape, 1, all) } label: { Label("Move right", systemImage: "arrow.right") }
            Button(role: .destructive) {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { _ = arrangement.hidden.insert(tape.id) }
            } label: { Label("Take off shelf", systemImage: "tray.and.arrow.up") }
        }
        .accessibilityAction(named: "Move left") { move(tape, -1, all) }
        .accessibilityAction(named: "Move right") { move(tape, 1, all) }
    }

    private func move(_ tape: Mixtape, _ step: Int, _ all: [Mixtape]) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.8)) {
            arrangement.move(tape.id, by: step, in: all)
        }
    }
}
