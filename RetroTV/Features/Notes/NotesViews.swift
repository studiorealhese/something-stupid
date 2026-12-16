import SwiftUI

/// Top-left drawer: notes received, saved notes and writing a new one.
struct LettersDrawerView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var composeTarget: ComposeTarget?

    var body: some View {
        NavigationStack {
            let social = app.social
            List {
                Section {
                    KitHeader(title: "Your drawer", subtitle: "Little things worth keeping.")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                if social.inbox.isEmpty {
                    Section {
                        EmptyDrawer()
                            .listRowBackground(Color.clear)
                    }
                } else {
                    Section("Notes") {
                        ForEach(social.inbox.filter { !$0.isSaved }) { note in
                            NavigationLink(value: note) { NoteRow(note: note) }
                        }
                        .onDelete { indexSet in
                            let items = social.inbox.filter { !$0.isSaved }
                            for i in indexSet { delete(items[i]) }
                        }
                    }
                }
                Section {
                    NavigationLink {
                        SavedNotesView()
                    } label: {
                        KitRow(title: "Saved notes", subtitle: social.savedNotes.isEmpty ? "Your little collection" : "\(social.savedNotes.count) kept", showsChevron: false)
                    }
                    .accessibilityIdentifier("letters.saved")
                    if !social.sentNotes.isEmpty {
                        NavigationLink {
                            SentNotesView()
                        } label: {
                            KitRow(title: "Sent", subtitle: "\(social.sentNotes.count) note\(social.sentNotes.count == 1 ? "" : "s")", showsChevron: false)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .navigationDestination(for: Note.self) { note in NoteDetailView(note: note) }
            .sheet(item: $composeTarget) { target in ComposeNoteView(initialRecipientID: target.recipientID) }
            .safeAreaInset(edge: .bottom) {
                Button("Write a note") { composeTarget = ComposeTarget(recipientID: nil) }
                    .buttonStyle(.kitPrimary)
                    .disabled(social.connections.isEmpty)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                    .accessibilityIdentifier("letters.write")
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton(identifier: "letters.close") } }
            .refreshable { await social.refreshAll() }
        }
        .environment(\.writeNote) { composeTarget = ComposeTarget(recipientID: $0) }
        .kitSheet()
    }

    private func delete(_ note: Note) {
        Task { try? await app.social.delete(note) }
    }
}

private struct EmptyDrawer: View {
    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Theme.silver).frame(width: 140, height: 60)
                RoundedRectangle(cornerRadius: 8).stroke(Theme.ink, lineWidth: 3).frame(width: 140, height: 60)
                Capsule().fill(Theme.ink).frame(width: 46, height: 8)
            }
            .accessibilityHidden(true)
            Text("Nothing tucked away yet.").font(.system(.headline, design: .rounded))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }
}

struct NoteRow: View {
    var note: Note

    var body: some View {
        HStack(spacing: 12) {
            Image(note.isRead ? "envelope_open" : "envelope_closed")
                .resizable()
                .interpolation(.high)
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("A note from \(note.sender.displayName)")
                    .font(.system(.body, design: .rounded).weight(note.isRead ? .regular : .bold))
                Text(note.preview).font(.system(.footnote, design: .rounded)).foregroundStyle(Theme.softInk).lineLimit(1)
            }
            Spacer()
            if !note.isRead {
                Circle().fill(Theme.ink).frame(width: 9, height: 9).accessibilityLabel("Unread")
            }
        }
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
    }
}

/// "From Jules": an envelope that opens into the note.
struct NoteDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.writeNote) private var writeNote
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let note: Note
    @State private var opened = false
    @State private var saved = false
    @State private var error: String?
    @State private var confirmBlock = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            KitHeader(title: "From \(note.sender.displayName)", subtitle: "Received \(note.createdAt.formatted(.relative(presentation: .named)))")
            if opened {
                NotePaperView(paper: note.paper) {
                    Text(linkified(note.body))
                        .font(.system(size: 19, design: .serif))
                        .foregroundStyle(Color(white: TVCanvasSpec.inkGray))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .transition(.scale(scale: 0.9).combined(with: .opacity))
                .accessibilityIdentifier("note.body")
            } else {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.8)) { opened = true }
                } label: {
                    VStack(spacing: 12) {
                        Image("envelope_closed").resizable().interpolation(.high).scaledToFit().frame(maxWidth: 220)
                        Text("Tap to open").font(.system(.subheadline, design: .rounded)).foregroundStyle(Theme.softInk)
                    }
                    .frame(maxWidth: .infinity, minHeight: 260)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Envelope from \(note.sender.displayName). Open")
                .accessibilityIdentifier("note.envelope")
            }
            if let error { KitNotice(text: error, tone: .error) }
            Spacer(minLength: 0)
            Button(saved ? "Saved ✓" : "Save note") { toggleSave() }
                .buttonStyle(.kitPrimary)
                .accessibilityIdentifier("note.save")
            Button("Close") { dismiss() }
                .buttonStyle(.kitSecondary)
        }
        .padding(20)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Write back") { writeNote(note.sender.id) }
                    Button("Delete note", role: .destructive) { delete() }
                    if !note.sender.isDemo {
                        Button("Block \(note.sender.displayName)", role: .destructive) { confirmBlock = true }
                    }
                } label: { Image(systemName: "ellipsis.circle").frame(width: 44, height: 44) }
                .accessibilityLabel("More")
            }
        }
        .confirmationDialog("Block \(note.sender.displayName)? You'll stop being connected and their notes will be hidden.",
                            isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) { Task { try? await app.social.block(note.sender.id); dismiss() } }
        }
        .onAppear {
            saved = note.isSaved
            opened = note.isRead || reduceMotion
            Task { await app.social.markRead(note) }
        }
        .kitSheet()
    }

    private func toggleSave() {
        let target = !saved
        saved = target
        Task {
            do { try await app.social.setSaved(note, saved: target) } catch {
                saved = !target
                self.error = (error as? LocalizedError)?.errorDescription
            }
        }
    }

    private func delete() {
        Task {
            do { try await app.social.delete(note); dismiss() } catch { self.error = (error as? LocalizedError)?.errorDescription }
        }
    }
}

/// The kit's paper (plain, lined, grid), drawn natively so it scales.
struct NotePaperView<Content: View>: View {
    var paper: NotePaper
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, 22)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, minHeight: 260, alignment: .topLeading)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 14).fill(Color.white)
                    PaperLines(paper: paper).clipShape(RoundedRectangle(cornerRadius: 14))
                    RoundedRectangle(cornerRadius: 14).stroke(Color(white: TVCanvasSpec.inkGray), lineWidth: 3)
                }
            )
    }
}

private struct PaperLines: View {
    var paper: NotePaper
    var body: some View {
        Canvas { ctx, size in
            let color = Color(white: 0.8)
            let step: CGFloat = 28
            switch paper {
            case .plain: break
            case .lined:
                var y: CGFloat = 46
                while y < size.height - 8 {
                    ctx.fill(Path(CGRect(x: 18, y: y, width: size.width - 36, height: 1.5)), with: .color(color))
                    y += step
                }
            case .grid:
                var y: CGFloat = 14
                while y < size.height { ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(color)); y += 24 }
                var x: CGFloat = 14
                while x < size.width { ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(color)); x += 24 }
            }
        }
        .accessibilityHidden(true)
    }
}

/// "Write a note": recipient, paper, text, preview, send.
struct ComposeNoteView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var initialRecipientID: String?
    /// Prefilled after the greeting (e.g. a Spotify Jam link).
    var initialText: String? = nil
    @State private var recipientID: String = ""
    @State private var paper: NotePaper = .lined
    @State private var text = ""
    @State private var isSending = false
    @State private var error: String?
    @State private var showPreview = false
    @State private var sent = false

    var body: some View {
        NavigationStack {
            let friends = app.social.connections.map(\.friend)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    KitHeader(title: "Write a note", subtitle: "A little something for \(name(of: recipientID, in: friends)).")
                    if friends.isEmpty {
                        KitNotice(text: "Invite a friend first; notes can only go to people you're connected with.")
                    } else {
                        Picker("To", selection: $recipientID) {
                            ForEach(friends) { friend in
                                Text(friend.isDemo ? "\(friend.displayName) (demo)" : friend.displayName).tag(friend.id)
                            }
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("compose.recipient")
                    }
                    NotePaperView(paper: paper) {
                        TextEditor(text: $text)
                            .font(.system(size: 19, design: .serif))
                            .foregroundStyle(Color(white: TVCanvasSpec.inkGray))
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 220)
                            .accessibilityLabel("Note text")
                            .accessibilityIdentifier("compose.text")
                    }
                    HStack {
                        KitPillPicker(options: NotePaper.allCases, selection: $paper) { $0.displayName }
                        Spacer()
                        Text("\(text.count)/\(Note.maxLength)")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(text.count > Note.maxLength ? .red : Theme.softInk)
                    }
                    if let error { KitNotice(text: error, tone: .error) }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    Button("Preview") { showPreview = true }
                        .buttonStyle(.kitSecondary)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button {
                        Task { await send() }
                    } label: {
                        if isSending { ProgressView().tint(Theme.paper) } else { Text(sent ? "Sent ✓" : "Send note") }
                    }
                    .buttonStyle(.kitPrimary)
                    .disabled(!canSend)
                    .accessibilityIdentifier("compose.send")
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .background(Theme.paper)
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
            .sheet(isPresented: $showPreview) {
                NotePreview(text: text, paper: paper, to: name(of: recipientID, in: friends))
            }
            .onAppear {
                if recipientID.isEmpty {
                    recipientID = initialRecipientID.flatMap { id in friends.first { $0.id == id }?.id } ?? friends.first?.id ?? ""
                }
                if text.isEmpty, !recipientID.isEmpty {
                    text = "Dear \(name(of: recipientID, in: friends)),\n" + (initialText ?? "")
                }
            }
        }
        .kitSheet()
    }

    private var canSend: Bool {
        !recipientID.isEmpty && !isSending && !sent && (try? SocialRules.validateNote(text)) != nil
    }

    private func name(of id: String, in friends: [Profile]) -> String {
        friends.first { $0.id == id }?.displayName ?? "a friend"
    }

    private func send() async {
        isSending = true
        defer { isSending = false }
        do {
            try await app.social.sendNote(to: recipientID, body: text, paper: paper)
            sent = true
            error = nil
            try? await Task.sleep(nanoseconds: 700_000_000)
            dismiss()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "The note wasn't sent. Try again."
        }
    }
}

private struct NotePreview: View {
    @Environment(\.dismiss) private var dismiss
    var text: String
    var paper: NotePaper
    var to: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            KitHeader(title: "Preview", subtitle: "This is how \(to) will see it.")
            NotePaperView(paper: paper) {
                Text(text).font(.system(size: 19, design: .serif)).foregroundStyle(Color(white: TVCanvasSpec.inkGray))
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            Spacer()
            Button("Keep writing") { dismiss() }.buttonStyle(.kitPrimary)
        }
        .padding(20)
        .kitSheet()
        .presentationDetents([.large])
    }
}

struct SavedNotesView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List {
            Section {
                KitHeader(title: "Saved notes", subtitle: "Keep the things that matter.")
                    .listRowBackground(Color.clear)
            }
            if app.social.savedNotes.isEmpty {
                Text("Notes you save appear here.").foregroundStyle(Theme.softInk)
            }
            ForEach(app.social.savedNotes) { note in
                NavigationLink(value: note) {
                    KitRow(title: "From \(note.sender.displayName)", subtitle: note.preview, showsChevron: false)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .kitSheet()
    }
}

struct SentNotesView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List {
            ForEach(app.social.sentNotes) { note in
                VStack(alignment: .leading, spacing: 4) {
                    Text("To \(note.recipient.displayName)").font(.system(.body, design: .rounded).weight(.semibold))
                    Text(note.body).font(.system(.footnote, design: .serif)).foregroundStyle(Theme.softInk).lineLimit(3)
                    Text(note.isRead ? "Read" : "Delivered").font(.caption2).foregroundStyle(Theme.softInk)
                }
                .padding(.vertical, 4)
            }
        }
        .navigationTitle("Sent")
        .kitSheet()
    }
}

struct ComposeTarget: Identifiable {
    let id = UUID()
    var recipientID: String?
}

private struct WriteNoteKey: EnvironmentKey {
    static let defaultValue: (String?) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Opens the compose sheet on top of the letters drawer.
    var writeNote: (String?) -> Void {
        get { self[WriteNoteKey.self] }
        set { self[WriteNoteKey.self] = newValue }
    }
}

/// Note text with web links made tappable (Spotify Jam invites, songs…).
func linkified(_ text: String) -> AttributedString {
    var result = AttributedString(text)
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return result }
    let ns = text as NSString
    for match in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
        guard let url = match.url, ["https", "http", "spotify"].contains(url.scheme?.lowercased() ?? ""),
              let range = Range(match.range, in: text),
              let lower = AttributedString.Index(range.lowerBound, within: result),
              let upper = AttributedString.Index(range.upperBound, within: result) else { continue }
        result[lower..<upper].link = url
    }
    return result
}
