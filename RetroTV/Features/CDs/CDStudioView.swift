import PhotosUI
import SwiftUI

/// Burn a CD: choose the kind, then design the disc and the jewel case, add
/// the songs or memories, tuck a letter inside, preview it and send it. The
/// recipient finds it in their drawer with no badge or notification.
struct CDStudioView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var initialRecipientID: String?

    @State private var draft = CDStudioView.blankDraft(.mixtape)
    @State private var chosenKind = false
    @State private var recipientID = ""
    @State private var showingCase = true
    @State private var picking = false
    @State private var previewing = false
    @State private var isSending = false
    @State private var sent = false
    @State private var error: String?
    @State private var memoryPhoto: PhotosPickerItem?
    @State private var newMemory = ""
    /// One key per CD being made: a retried send never sends twice.
    @State private var idempotencyKey = UUID().uuidString

    private let library = MediaLibrary()

    static func blankDraft(_ kind: CDKind) -> MixtapeDraft {
        var draft = MixtapeDraft()
        draft.design.format = .cd
        draft.design.cdKind = kind
        draft.design.shellColor = .white
        draft.design.labelColor = TVColor(hex: 0x111111)
        return draft
    }

    private var kind: CDKind { draft.design.cdKind ?? .mixtape }
    private var friends: [Profile] { app.social.connections.map(\.friend) }
    private var recipientName: String { friends.first { $0.id == recipientID }?.displayName ?? "a friend" }

    var body: some View {
        NavigationStack {
            Group {
                if chosenKind { studio } else { kindChooser }
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
            .sheet(isPresented: $picking) { MixtapeSongPicker(tracks: $draft.tracks).environment(app) }
            .fullScreenCover(isPresented: $previewing) { CDRevealView(mixtape: previewTape, isPreview: true).environment(app) }
            .onAppear {
                if recipientID.isEmpty {
                    recipientID = initialRecipientID.flatMap { id in friends.first { $0.id == id }?.id } ?? friends.first?.id ?? ""
                }
            }
            .onChange(of: draft.tracks) { _, tracks in
                if kind == .single, tracks.count > 1 { draft.tracks = [tracks[tracks.count - 1]] }
            }
        }
        .kitSheet()
    }

    // MARK: Step 1: kind

    private var kindChooser: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                KitHeader(title: "Burn a CD", subtitle: "Something to find in their drawer.")
                ForEach(CDKind.allCases) { option in
                    Button {
                        guard option.isAvailable else { return }
                        draft = Self.blankDraft(option)
                        withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.85)) { chosenKind = true }
                    } label: {
                        HStack(spacing: 16) {
                            Image(option.coverAssetName).resizable().interpolation(.high).scaledToFill()
                                .frame(width: 76, height: 76)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(option.displayName).font(.title3.weight(.bold))
                                    if !option.isAvailable {
                                        Text("SOON").font(.caption2.weight(.heavy)).tracking(1)
                                            .padding(.horizontal, 7).padding(.vertical, 3)
                                            .background(Capsule().fill(Theme.ink)).foregroundStyle(Theme.paper)
                                    }
                                }
                                Text(option.blurb).font(.subheadline).foregroundStyle(Theme.softInk)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").foregroundStyle(Theme.softInk)
                        }
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.fill))
                        .opacity(option.isAvailable ? 1 : 0.55)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(option.isAvailable ? "" : "Not available yet")
                    .accessibilityIdentifier("cd.kind.\(option.rawValue)")
                }
                KitNotice(text: "Original CDs (your own song or voice) need private audio storage, which isn't set up yet. Songs always play in Spotify.")
                if friends.isEmpty {
                    KitNotice(text: "Invite a friend first; CDs go to people you're connected with.")
                }
            }
            .padding(20)
        }
    }

    // MARK: Step 2: the studio

    private var studio: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.85)) { chosenKind = false }
                    } label: { Label("Type", systemImage: "chevron.left") }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("cd.back")
                    Spacer()
                    Text(kind.displayName.uppercased()).font(.caption.weight(.heavy)).tracking(2).foregroundStyle(Theme.softInk)
                }
                preview
                if !friends.isEmpty {
                    section("To") {
                        Picker("To", selection: $recipientID) {
                            ForEach(friends) { friend in
                                Text(friend.isDemo ? "\(friend.displayName) (demo)" : friend.displayName).tag(friend.id)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Theme.ink)
                        .accessibilityIdentifier("cd.recipient")
                    }
                }
                section("Title on the disc") {
                    TextField(placeholderTitle, text: $draft.title)
                        .font(draft.design.handwritten ? .custom("BradleyHandITCTT-Bold", size: 22) : .title3.weight(.bold))
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.fill))
                        .accessibilityIdentifier("cd.title")
                    Toggle("Write it by hand", isOn: $draft.design.handwritten)
                        .tint(Theme.ink)
                        .accessibilityIdentifier("cd.handwritten")
                }
                contentSection
                section("Disc") {
                    chips(CDFinish.allCases, selection: $draft.design.finish, id: "cd.finish") { $0.displayName }
                    swatches("Tint", MixtapeDesign.discTints, selection: $draft.design.shellColor)
                    swatches("Ink", Array(MixtapeDesign.colorPresets.reversed()), selection: $draft.design.labelColor)
                }
                section("Jewel case") {
                    chips(CDCaseStyle.allCases, selection: $draft.design.caseStyle, id: "cd.case") { $0.displayName }
                }
                section("Stickers · up to \(MixtapeDesign.maxStickers)") { stickerPicker }
                section("Letter inside") {
                    NotePaperView(paper: .lined) {
                        TextEditor(text: $draft.design.letter)
                            .font(.custom("BradleyHandITCTT-Bold", size: 19))
                            .foregroundStyle(Color(white: TVCanvasSpec.inkGray))
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 140)
                            .accessibilityLabel("Letter")
                            .accessibilityIdentifier("cd.letterField")
                    }
                    counter(draft.design.letter.count, MixtapeRules.maxLetter)
                }
                KitNotice(text: kind == .memory
                          ? "Photos stay on your phone for now; \(recipientName) gets your words, letter and songs."
                          : "Songs play in Spotify, not in this app. \(recipientName) opens your CD in their own Spotify.")
                if let error { KitNotice(text: error, tone: .error) }
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                Button { previewing = true } label: { Label("Preview", systemImage: "eye") }
                    .buttonStyle(.kitSecondary)
                    .disabled(validationMessage != nil)
                    .accessibilityIdentifier("cd.preview")
                Button {
                    Task { await send() }
                } label: {
                    if isSending { ProgressView().tint(Theme.paper) } else { Text(sent ? "In their drawer ✓" : "Burn & send") }
                }
                .buttonStyle(.kitPrimary)
                .disabled(!canSend)
                .accessibilityIdentifier("cd.send")
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 8)
            .background(.ultraThinMaterial)
        }
    }

    private var placeholderTitle: String {
        switch kind {
        case .single: return "for you"
        case .mixtape: return "summer '03"
        case .memory: return "us, so far"
        case .original: return "my song"
        }
    }

    private var preview: some View {
        VStack(spacing: 10) {
            ZStack {
                if showingCase {
                    JewelCaseView(design: draft.design, title: draft.title)
                        .transition(.opacity)
                } else {
                    CDDiscView(design: draft.design, title: draft.title)
                        .padding(18)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: 300, maxHeight: 300)
            .frame(maxWidth: .infinity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: showingCase)
            .accessibilityIdentifier("cd.previewArt")
            Picker("Show", selection: $showingCase) {
                Text("Case").tag(true)
                Text("Disc").tag(false)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 220)
            .accessibilityIdentifier("cd.previewToggle")
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Contents

    @ViewBuilder
    private var contentSection: some View {
        switch kind {
        case .single:
            section("The song") {
                if let track = draft.tracks.first {
                    trackRow(track)
                }
                Button(draft.tracks.isEmpty ? "Choose the song" : "Change the song") { picking = true }
                    .buttonStyle(.kitSecondary)
                    .accessibilityIdentifier("cd.addSongs")
            }
        case .mixtape:
            section("Spotify playlist link") {
                TextField("https://open.spotify.com/playlist/…", text: Binding(
                    get: { draft.design.playlistURL ?? "" },
                    set: { draft.design.playlistURL = $0.isEmpty ? nil : $0 }))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.fill))
                    .accessibilityIdentifier("cd.playlist")
                Text("Paste a playlist you made, or pick songs below.").font(.footnote).foregroundStyle(Theme.softInk)
            }
            section("Tracklist · \(draft.tracks.count)") {
                ForEach(Array(draft.tracks.enumerated()), id: \.element.id) { i, track in
                    trackRow(track, number: i + 1)
                }
                Button("Add songs") { picking = true }
                    .buttonStyle(.kitSecondary)
                    .accessibilityIdentifier("cd.addSongs")
            }
        case .memory:
            section("Memories · \(draft.design.memories.count)/\(MixtapeRules.maxMemories)") {
                ForEach(draft.design.memories) { memory in
                    memoryRow(memory)
                }
                HStack(spacing: 8) {
                    TextField("Remember when…", text: $newMemory, axis: .vertical)
                        .lineLimit(1...4)
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.fill))
                        .accessibilityIdentifier("cd.memoryField")
                    Button {
                        addMemory(text: newMemory, photo: nil)
                        newMemory = ""
                    } label: {
                        Image(systemName: "plus").font(.headline).frame(width: 48, height: 48)
                            .background(Circle().fill(Theme.ink)).foregroundStyle(Theme.paper)
                    }
                    .disabled(newMemory.trimmingCharacters(in: .whitespaces).isEmpty
                              || draft.design.memories.count >= MixtapeRules.maxMemories)
                    .accessibilityLabel("Add memory")
                    .accessibilityIdentifier("cd.addMemory")
                }
                PhotosPicker(selection: $memoryPhoto, matching: .images) {
                    Label("Add a photo memory", systemImage: "photo")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.kitSecondary)
                .disabled(draft.design.memories.count >= MixtapeRules.maxMemories)
                .onChange(of: memoryPhoto) { _, pick in
                    guard let pick else { return }
                    Task { await importMemoryPhoto(pick) }
                }
            }
            section("Song dedications · \(draft.tracks.count)") {
                ForEach(Array(draft.tracks.enumerated()), id: \.element.id) { i, track in
                    trackRow(track, number: i + 1)
                }
                Button("Dedicate songs") { picking = true }
                    .buttonStyle(.kitSecondary)
                    .accessibilityIdentifier("cd.addSongs")
            }
        case .original:
            KitNotice(text: "Original CDs are coming soon.")
        }
    }

    private func trackRow(_ track: MixtapeTrack, number: Int? = nil) -> some View {
        HStack(spacing: 12) {
            if let number {
                Text(String(format: "%02d", number)).font(.system(.subheadline, design: .monospaced)).foregroundStyle(Theme.softInk)
            }
            MixtapeTrackLabel(track: track)
            Spacer(minLength: 0)
            Button {
                draft.tracks.removeAll { $0.id == track.id }
            } label: {
                Image(systemName: "minus.circle.fill").font(.title3).foregroundStyle(Theme.softInk).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Remove \(track.title)")
        }
    }

    private func memoryRow(_ memory: CDMemory) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if let file = memory.photoFileName, let image = MediaImageCache.shared.image(file, maxPixel: 300) {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
                    .frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            TextField("Say something about it", text: Binding(
                get: { draft.design.memories.first { $0.id == memory.id }?.text ?? "" },
                set: { value in
                    if let i = draft.design.memories.firstIndex(where: { $0.id == memory.id }) { draft.design.memories[i].text = value }
                }), axis: .vertical)
                .lineLimit(1...5)
                .font(.custom("BradleyHandITCTT-Bold", size: 18))
            Button {
                draft.design.memories.removeAll { $0.id == memory.id }
            } label: {
                Image(systemName: "minus.circle.fill").font(.title3).foregroundStyle(Theme.softInk).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Remove memory")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.fill))
    }

    private func addMemory(text: String, photo: String?) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!clean.isEmpty || photo != nil), draft.design.memories.count < MixtapeRules.maxMemories else { return }
        draft.design.memories.append(CDMemory(text: String(clean.prefix(MixtapeRules.maxMemoryText)), photoFileName: photo))
    }

    private func importMemoryPhoto(_ pick: PhotosPickerItem) async {
        defer { memoryPhoto = nil }
        do {
            guard let data = try await pick.loadTransferable(type: Data.self) else { return }
            let item = try library.importPhoto(data: data)
            addMemory(text: "", photo: item.fileName)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "That photo couldn't be added."
        }
    }

    // MARK: Pieces

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content()
        }
    }

    private func counter(_ count: Int, _ max: Int) -> some View {
        Text("\(count)/\(max)")
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(count > max ? .red : Theme.softInk)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func chips<T: Hashable & Identifiable>(_ options: [T], selection: Binding<T>, id: String,
                                                   label: @escaping (T) -> String) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options) { option in
                    let on = selection.wrappedValue == option
                    Button { selection.wrappedValue = option } label: {
                        Text(label(option))
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(Capsule().fill(on ? Theme.ink : Theme.fill))
                            .foregroundStyle(on ? Theme.paper : Theme.ink)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("\(id).\(option.id)")
                }
            }
        }
    }

    private func swatches(_ title: String, _ colors: [TVColor], selection: Binding<TVColor>) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.subheadline).foregroundStyle(Theme.softInk).frame(width: 40, alignment: .leading)
            ForEach(colors, id: \.self) { color in
                let on = selection.wrappedValue == color
                Button { selection.wrappedValue = color } label: {
                    Circle().fill(color.color)
                        .overlay(Circle().stroke(Theme.hairline, lineWidth: 1))
                        .overlay(Circle().stroke(Theme.ink, lineWidth: on ? 3 : 0).padding(-4))
                        .frame(width: 28, height: 28)
                        .frame(width: 38, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title) colour")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private var stickerPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(StickerDefinition.catalog.filter { !$0.isPremium }) { def in
                    let on = draft.design.stickerIDs.contains(def.id)
                    Button {
                        if on {
                            draft.design.stickerIDs.removeAll { $0 == def.id }
                        } else if draft.design.stickerIDs.count < MixtapeDesign.maxStickers {
                            draft.design.stickerIDs.append(def.id)
                        }
                    } label: {
                        Image(def.assetName).resizable().interpolation(.high).scaledToFit()
                            .frame(width: 44, height: 44)
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? Theme.ink.opacity(0.12) : Theme.fill))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.ink, lineWidth: on ? 2 : 0))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(def.name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    // MARK: Send

    private var validationMessage: String? {
        do { _ = try MixtapeRules.validate(draft); return nil } catch {
            return (error as? LocalizedError)?.errorDescription ?? "Something is missing."
        }
    }

    private var canSend: Bool { !recipientID.isEmpty && !isSending && !sent && validationMessage == nil }

    /// The CD as the recipient would get it (for Preview).
    private var previewTape: Mixtape {
        let clean = (try? MixtapeRules.validate(draft)) ?? draft
        let me = app.social.me ?? Profile(id: "me", displayName: "You")
        let them = friends.first { $0.id == recipientID } ?? Profile(id: "them", displayName: recipientName)
        return Mixtape(id: "preview", sender: me, recipient: them, title: clean.title, dedication: "",
                       design: clean.design, tracks: clean.tracks, createdAt: Date(), openedAt: nil)
    }

    private func send() async {
        isSending = true
        defer { isSending = false }
        do {
            _ = try await app.social.sendMixtape(draft, to: recipientID, idempotencyKey: idempotencyKey)
            error = nil
            withAnimation { sent = true }
            try? await Task.sleep(nanoseconds: 900_000_000)
            dismiss()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "The CD wasn't sent. Try again."
        }
    }
}
