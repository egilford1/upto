import SwiftUI
import Foundation
import UIKit
import FirebaseFirestore
import FirebaseAuth

enum CollectionsDisplayMode: String, CaseIterable {
    case collections
    case people
}

/// Clusters that still have at least one note in `entries` (confirmed vs auto-semantic id).
func uptoClustersHavingNotes(_ clusters: [UptoCluster], entries: [NoteEntry]) -> [UptoCluster] {
    clusters.filter { cluster in
        let clusterId = cluster.id ?? ""
        guard !clusterId.isEmpty else { return false }
        if cluster.type == "confirmed" {
            return entries.contains { $0.confirmedClusterId == clusterId }
        }
        return entries.contains { $0.autoSemanticClusterId == clusterId }
    }
}

struct CollectionsCarouselView: View {
    let title: String
    let clusters: [UptoCluster]
    let entries: [NoteEntry]
    let firestoreManager: FirestoreManager
    @AppStorage(ViewNotesSortOption.appStorageKey) private var sortOptionRaw: String = ViewNotesSortOption.boosted.rawValue
    private var sortMode: ViewNotesSortOption {
        ViewNotesSortOption(rawValue: sortOptionRaw) ?? .boosted
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("| \(title)")
                .font(.headline)
                .padding(.leading)
                .padding(.top, 8)
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(clusters, id: \.id) { cluster in
                        let clusterId = cluster.id ?? ""
                        let notes = notesForCluster(cluster, clusterId: clusterId, entries: entries)
                        let imageURL = notes.compactMap { $0.resolvedPhotoURLs().first }.compactMap { URL(string: $0) }.first
                        NavigationLink(
                            destination: CollectionNotesView(
                                cluster: cluster,
                                notes: notes,
                                firestoreManager: firestoreManager
                            )
                        ) {
                            CollectionPill(cluster: cluster, imageURL: imageURL, noteCount: notes.count)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
        }
        .background(Color.white)
        .cornerRadius(8)
    }
    
    private func notesForCluster(_ cluster: UptoCluster, clusterId: String, entries: [NoteEntry]) -> [NoteEntry] {
        let filtered: [NoteEntry]
        if cluster.type == "confirmed" {
            filtered = entries.filter { $0.confirmedClusterId == clusterId }
        } else {
            filtered = entries.filter { $0.autoSemanticClusterId == clusterId }
        }
        return sortedNoteEntries(filtered, mode: sortMode)
    }
}

// MARK: - User-saved collections (Firestore `Collections/{uid}/Name/*`)

struct UserSavedCollectionsCarouselsView: View {
    let folders: [ShortListItem]
    @ObservedObject var firestoreManager: FirestoreManager
    var sortMode: ViewNotesSortOption
    var displayMode: CollectionsDisplayMode = .collections
    @Binding var shortlist: [NoteEntry]
    var onToggleFavorite: (NoteEntry) -> Void
    var onShareCollection: (_ title: String, _ noteIds: [String]) -> Void = { _, _ in }

    private var orderedFolders: [ShortListItem] {
        folders.filter { !($0.id ?? "").isEmpty }
            .filter { !firestoreManager.resolvedOrderedNotes(for: $0, sortMode: sortMode).isEmpty }
            .sorted { $0.createdAt.dateValue() > $1.createdAt.dateValue() }
    }
    
    private struct PersonRow: Identifiable {
        let id: String
        let title: String
        let notes: [NoteEntry]
    }
    
    private var groupedByPersonRows: [PersonRow] {
        var buckets: [String: [NoteEntry]] = [:]
        
        for folder in orderedFolders {
            let resolved = firestoreManager.resolvedOrderedNotes(for: folder, sortMode: sortMode)
            for note in resolved {
                let raw = note.resolvedContactNames().first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let label = raw.isEmpty ? "Unknown person" : raw
                buckets[label, default: []].append(note)
            }
        }
        
        return buckets.keys
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .compactMap { person in
                let notes = buckets[person] ?? []
                var seen = Set<String>()
                let deduped = notes.filter { note in
                    let key = note.id ?? "\(note.field1)|\(note.createdAt.dateValue().timeIntervalSince1970)"
                    if seen.contains(key) { return false }
                    seen.insert(key)
                    return true
                }
                let ordered = sortedNoteEntries(deduped, mode: sortMode)
                guard !ordered.isEmpty else { return nil }
                return PersonRow(id: person, title: person, notes: ordered)
            }
    }

    var body: some View {
        Group {
            if displayMode == .collections {
                ForEach(orderedFolders) { folder in
                    UserSavedCollectionCarouselRow(
                        title: folder.id ?? "Collection",
                        notes: firestoreManager.resolvedOrderedNotes(for: folder, sortMode: sortMode),
                        shortlist: $shortlist,
                        displayMode: displayMode,
                        firestoreManager: firestoreManager,
                        onToggleFavorite: onToggleFavorite,
                        onShare: {
                            let fromDoc = folder.noteIds ?? []
                            let resolved = fromDoc.isEmpty
                                ? firestoreManager.resolvedOrderedNotes(for: folder, sortMode: sortMode).compactMap(\.id)
                                : fromDoc
                            onShareCollection(folder.id ?? "Collection", resolved)
                        }
                    )
                }
            } else {
                ForEach(groupedByPersonRows) { row in
                    UserSavedCollectionCarouselRow(
                        title: row.title,
                        notes: row.notes,
                        shortlist: $shortlist,
                        displayMode: displayMode,
                        firestoreManager: firestoreManager,
                        onToggleFavorite: onToggleFavorite,
                        onShare: {
                            onShareCollection(row.title, row.notes.compactMap(\.id))
                        }
                    )
                }
            }
        }
    }
}

private struct UserSavedCollectionCarouselRow: View {
    let title: String
    let notes: [NoteEntry]
    @Binding var shortlist: [NoteEntry]
    var displayMode: CollectionsDisplayMode
    @ObservedObject var firestoreManager: FirestoreManager
    var onToggleFavorite: (NoteEntry) -> Void
    var onShare: () -> Void = {}

    @EnvironmentObject private var carouselDeleteMode: CarouselDeleteModeStore
    @State private var pressingVisualKey: String?
    /// Programmatic push — `NavigationLink` as label swallows long-press; tap sets this instead.
    @State private var navigationDetailNote: NoteEntry?

    private var rowNotesIdSignature: String {
        notes.map { $0.id ?? "" }.joined(separator: "|")
    }

    private func completeRowDeleteModeLongPress() {
        carouselDeleteMode.toggleWithHaptics()
        pressingVisualKey = nil
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            rowChrome
            rowHiddenNavigationLink
        }
    }

    private var rowChrome: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("| \(title)")
                    .font(.headline)
                Spacer()
                Button(action: onShare) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.black.opacity(0.55))
                }
            }
            .padding([.leading, .top])
            .padding(.trailing)

            if notes.count <= 1, let only = notes.first {
                let pressKey = only.carouselLongPressVisualKey
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        StoryCard(entry: only, isFavorited: shortlist.contains { $0.id == only.id }) {
                            onToggleFavorite(only)
                        }
                        .scaleEffect(pressingVisualKey == pressKey ? 0.97 : 1)
                        .animation(.easeInOut(duration: 0.12), value: pressingVisualKey == pressKey)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard !carouselDeleteMode.isActive else { return }
                            navigationDetailNote = only
                        }
                        .carouselCardDeleteOverlay(isActive: carouselDeleteMode.isActive) {
                            firestoreManager.deleteNoteEntry(only)
                        }
                        .onLongPressGesture(
                            minimumDuration: 1.0,
                            maximumDistance: 160,
                            pressing: { pressing in
                                withAnimation(.easeInOut(duration: 0.12)) {
                                    pressingVisualKey = pressing ? pressKey : nil
                                }
                            },
                            perform: { completeRowDeleteModeLongPress() }
                        )
                    }
                    .animation(CarouselDeleteLayoutAnimation.deleteReflowSpring, value: rowNotesIdSignature)
                    .padding(.top, 4)
                    .padding(.bottom, 4)
                    .padding([.leading, .top, .bottom])
                    .background(HorizontalScrollDelaysContentTouchesFix())
                }
            } else {
                let leadKey = "lead:\(title.hashValue)"
                HStack(alignment: .top, spacing: 8) {
                    StoryCard(
                        entry: notes[0],
                        isFavorited: shortlist.contains { $0.id == notes[0].id },
                        onFavorite: { onToggleFavorite(notes[0]) },
                        titleOverride: title,
                        carouselLayout: .full,
                        collectionIconVariant: .multipleCards
                    )
                    .scaleEffect(pressingVisualKey == leadKey ? 0.97 : 1)
                    .animation(.easeInOut(duration: 0.12), value: pressingVisualKey == leadKey)
                    .contentShape(Rectangle())
                    .carouselCardDeleteOverlay(isActive: carouselDeleteMode.isActive) {
                        if displayMode == .collections {
                            firestoreManager.deleteUserSavedCollectionNamed(title)
                        } else {
                            firestoreManager.deleteNoteEntry(notes[0])
                        }
                    }
                    .onLongPressGesture(
                        minimumDuration: 1.0,
                        maximumDistance: 160,
                        pressing: { pressing in
                            withAnimation(.easeInOut(duration: 0.12)) {
                                pressingVisualKey = pressing ? leadKey : nil
                            }
                        },
                        perform: { completeRowDeleteModeLongPress() }
                    )

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(Array(notes.dropFirst()), id: \.id) { entry in
                                let memberKey = entry.carouselLongPressVisualKey
                                StoryCard(
                                    entry: entry,
                                    isFavorited: shortlist.contains { $0.id == entry.id },
                                    onFavorite: { onToggleFavorite(entry) },
                                    carouselLayout: .compactExpanded,
                                    collectionIconVariant: .multipleCards
                                )
                                .scaleEffect(pressingVisualKey == memberKey ? 0.97 : 1)
                                .animation(.easeInOut(duration: 0.12), value: pressingVisualKey == memberKey)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    guard !carouselDeleteMode.isActive else { return }
                                    navigationDetailNote = entry
                                }
                                .carouselCardDeleteOverlay(isActive: carouselDeleteMode.isActive) {
                                    firestoreManager.deleteNoteEntry(entry)
                                }
                                .onLongPressGesture(
                                    minimumDuration: 1.0,
                                    maximumDistance: 160,
                                    pressing: { pressing in
                                        withAnimation(.easeInOut(duration: 0.12)) {
                                            pressingVisualKey = pressing ? memberKey : nil
                                        }
                                    },
                                    perform: { completeRowDeleteModeLongPress() }
                                )
                            }
                        }
                        .padding(.bottom, 6)
                        .background(HorizontalScrollDelaysContentTouchesFix())
                    }
                }
                .animation(CarouselDeleteLayoutAnimation.deleteReflowSpring, value: rowNotesIdSignature)
                .padding(.top, 4)
                .padding(.bottom, 4)
                .padding([.leading, .top, .bottom])
            }
        }
        .background(Color.white)
        .cornerRadius(8)
    }

    private var rowHiddenNavigationLink: some View {
        NavigationLink(
            destination: Group {
                if let note = navigationDetailNote {
                    NoteDetailView(isShortListItem: true, title: title, entry: note)
                        .navigationBarHidden(true)
                }
            },
            isActive: Binding(
                get: { navigationDetailNote != nil },
                set: { if !$0 { navigationDetailNote = nil } }
            ),
            label: { EmptyView() }
        )
        .frame(width: 0, height: 0)
        .opacity(0)
        .allowsHitTesting(false)
    }
}

private struct CollectionPill: View {
    let cluster: UptoCluster
    let imageURL: URL?
    let noteCount: Int
    
    private var isUnconfirmed: Bool { cluster.type != "confirmed" }
    private let cardWidth: CGFloat = 180
    private let insetX: CGFloat = 12
    
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                LocalCachedImage(url: imageURL) { image in
                    image.resizable()
                } placeholder: {
                    Color.black.opacity(0.06)
                }
                .aspectRatio(contentMode: .fill)
                .frame(width: cardWidth - (insetX * 2), height: 80)
                .clipped()
                .cornerRadius(12)
                
                if isUnconfirmed {
                    Image(systemName: "circle.dashed")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.black.opacity(0.35))
                        .padding(8)
                }
            }
            
            Text(normalizedLabel(cluster.label) ?? "Collection")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.black)
                .lineLimit(2)
            
            let count = cluster.noteCount ?? noteCount
            Text("\(count) notes")
                .font(.system(size: 12))
                .foregroundColor(.gray)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, insetX)
        .frame(width: cardWidth, alignment: .leading)
        .background(Color.white)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.12), lineWidth: 1)
        )
        .cornerRadius(14)
        .shadow(color: Color.black.opacity(0.06), radius: 3, x: 1, y: 1)
    }
}

struct CollectionNotesView: View {
    let cluster: UptoCluster
    let notes: [NoteEntry]
    let firestoreManager: FirestoreManager
    @AppStorage(ViewNotesSortOption.appStorageKey) private var sortOptionRaw: String = ViewNotesSortOption.boosted.rawValue
    private var sortMode: ViewNotesSortOption {
        ViewNotesSortOption(rawValue: sortOptionRaw) ?? .boosted
    }

    private enum Mode: Hashable {
        case browse
        case reorder
    }
    
    @State private var isEditingName = false
    @State private var nameDraft: String = ""
    @FocusState private var nameFocused: Bool

    @State private var errorText: String?
    @State private var showDeleteConfirm = false
    @Environment(\.presentationMode) private var presentationMode
    
    private var isConfirmed: Bool { cluster.type == "confirmed" }
    @State private var isConfirming = false
    @State private var didConfirm = false

    @State private var orderedNotes: [NoteEntry] = []
    @State private var pendingOrderSave: DispatchWorkItem?
    @State private var mode: Mode = .browse
    
    private var isMovableBinding: Binding<Bool> {
        Binding(
            get: { mode == .reorder },
            set: { mode = $0 ? .reorder : .browse }
        )
    }
    
    var body: some View {
        Group {
            if mode == .reorder {
                List {
                    headerBlock
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 6, trailing: 16))
                        .listRowBackground(Color.white)

                    ForEach(orderedNotes, id: \.id) { note in
                        NavigationLink(destination: NoteDetailView(entry: note).navigationBarHidden(true)) {
                            CollectionNoteRow(note: note, isConfirmed: isConfirmed)
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, 6)
                        .listRowSeparator(.hidden)
                    }
                    .onMove(perform: moveNotes)
                }
                .listStyle(.plain)
                .environment(\.editMode, .constant(.active))
            } else {
                GeometryReader { proxy in
                    let contentWidth = max(0, proxy.size.width - 32) // 16pt inset each side
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            headerBlock
                                .padding(.top, 10)
                                .frame(width: contentWidth, alignment: .leading)

                            collectionBrowseOverlappingCards(contentWidth: contentWidth)
                        }
                        .padding(.bottom, 18)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(.horizontal, 16)
                        .clipped()
                    }
                }
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .background(Color.white)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Group {
                    if isEditingName {
                        TextField("Collection name", text: $nameDraft)
                            .font(.headline)
                            .multilineTextAlignment(.center)
                            .focused($nameFocused)
                            .submitLabel(.done)
                            .onSubmit(saveNameIfNeeded)
                            .frame(maxWidth: 260)
                    } else {
                        Text(nameDraft.isEmpty ? (normalizedLabel(cluster.label) ?? "Collection") : nameDraft)
                            .font(.headline)
                            .foregroundColor(.black)
                            .lineLimit(1)
                            .onTapGesture {
                                isEditingName = true
                                nameFocused = true
                            }
                    }
                }
            }
            
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    guard !isConfirmed, !isConfirming, !didConfirm else { return }
                    confirmNow()
                } label: {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black)
                        .background(Color.white.opacity(0.9))
                        .clipShape(Circle())
                }
                .disabled(isConfirmed || isConfirming || didConfirm)
                .opacity(isConfirmed ? 0.55 : 1)
                
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Image(systemName: "trash")
                }
            }
        }
        .alert("Delete this collection?", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) {
                firestoreManager.deleteCollection(cluster: cluster, notes: notes) { result in
                    DispatchQueue.main.async {
                        switch result {
                        case .success:
                            presentationMode.wrappedValue.dismiss()
                        case .failure(let err):
                            errorText = err.localizedDescription
                        }
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will remove the collection. Notes will remain.")
        }
        .onAppear {
            nameDraft = normalizedLabel(cluster.label) ?? ""
            orderedNotes = applyOrder(noteOrder: cluster.noteOrder, notes: notes, sortMode: sortMode)
        }
        .onChange(of: notes) { newNotes in
            orderedNotes = applyOrder(noteOrder: cluster.noteOrder, notes: newNotes, sortMode: sortMode)
        }
        .onChange(of: sortOptionRaw) { _ in
            orderedNotes = applyOrder(noteOrder: cluster.noteOrder, notes: notes, sortMode: sortMode)
        }
        .onDisappear {
            flushPendingOrderSave()
        }
    }

    private var headerBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Spacer()
                Toggle("Movable", isOn: isMovableBinding)
                    .toggleStyle(SwitchToggleStyle(tint: .black))
                    .labelsHidden()
                Text(mode == .reorder ? "Movable" : "Full view")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.black.opacity(0.75))
            }

            if let summary = normalizedSummary(cluster.summary), !summary.isEmpty {
                Text(summary)
                    .font(.system(size: 14))
                    .foregroundColor(.black)
            }

            if let errorText {
                Text(errorText)
                    .font(.system(size: 12))
                    .foregroundColor(.red)
            }
        }
    }

    /// Full-width leading card unchanged; following cards overlap with a small strip visible on the right.
    @ViewBuilder
    private func collectionBrowseOverlappingCards(contentWidth: CGFloat) -> some View {
        if orderedNotes.isEmpty {
            EmptyView()
        } else if orderedNotes.count == 1, let note = orderedNotes.first {
            NavigationLink(destination: NoteDetailView(entry: note).navigationBarHidden(true)) {
                CollectionPostCard(note: note)
                    .frame(width: contentWidth, alignment: .leading)
            }
            .buttonStyle(.plain)
        } else {
            collectionBrowsePeekDeck(contentWidth: contentWidth)
        }
    }

    /// Deck layout: same as `CollectionStackCard` — front card full size; behind cards only sliver right edges.
    private func collectionBrowsePeekDeck(contentWidth: CGFloat) -> some View {
        let peekStep: CGFloat = 6
        let maxBehind = 4
        let behindCount = min(orderedNotes.count - 1, maxBehind)
        let footprintWidth = contentWidth + CGFloat(behindCount) * peekStep
        let frontNote = orderedNotes[0]

        return ZStack(alignment: .topLeading) {
            ForEach(1...behindCount, id: \.self) { i in
                let note = orderedNotes[i]
                NavigationLink(destination: NoteDetailView(entry: note).navigationBarHidden(true)) {
                    CollectionPostCard(note: note)
                        .frame(width: contentWidth, alignment: .leading)
                }
                .buttonStyle(.plain)
                .offset(x: CGFloat(i) * peekStep)
                .zIndex(Double(behindCount - i + 1))
            }

            NavigationLink(destination: NoteDetailView(entry: frontNote).navigationBarHidden(true)) {
                CollectionPostCard(note: frontNote)
                    .frame(width: contentWidth, alignment: .leading)
            }
            .buttonStyle(.plain)
            .zIndex(Double(behindCount + 1))
        }
        .frame(width: footprintWidth, alignment: .topLeading)
    }

    private func applyOrder(noteOrder: [String]?, notes: [NoteEntry], sortMode: ViewNotesSortOption) -> [NoteEntry] {
        var byId: [String: NoteEntry] = [:]
        byId.reserveCapacity(notes.count)
        for note in notes {
            if let id = note.id {
                byId[id] = note
            }
        }

        var result: [NoteEntry] = []
        if let noteOrder, !noteOrder.isEmpty {
            for id in noteOrder {
                if let note = byId[id] { result.append(note) }
            }
        }

        let existing = Set(result.compactMap { $0.id })
        let remaining = notes.filter { note in
            guard let id = note.id else { return true }
            return !existing.contains(id)
        }
        result.append(contentsOf: sortedNoteEntries(remaining, mode: sortMode))
        return result
    }

    private func moveNotes(from source: IndexSet, to destination: Int) {
        orderedNotes.move(fromOffsets: source, toOffset: destination)
        scheduleOrderSave()
    }

    private func scheduleOrderSave() {
        pendingOrderSave?.cancel()
        let work = DispatchWorkItem {
            let ids = orderedNotes.compactMap { $0.id }
            firestoreManager.updateCollectionOrder(cluster: cluster, orderedNoteIds: ids) { result in
                if case .failure(let err) = result {
                    DispatchQueue.main.async { self.errorText = err.localizedDescription }
                }
            }
        }
        pendingOrderSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    private func flushPendingOrderSave() {
        guard let work = pendingOrderSave else { return }
        if !work.isCancelled {
            work.perform()
        }
        pendingOrderSave = nil
    }
    
    private func saveNameIfNeeded() {
        let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            nameDraft = normalizedLabel(cluster.label) ?? ""
            isEditingName = false
            return
        }
        firestoreManager.renameCollection(cluster: cluster, newLabel: trimmed) { result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    nameDraft = trimmed
                    isEditingName = false
                case .failure(let err):
                    errorText = err.localizedDescription
                }
            }
        }
    }
    
    private func confirmNow() {
        isConfirming = true
        errorText = nil
        
        // Persist any in-progress rename first (best-effort).
        if isEditingName {
            nameFocused = false
            isEditingName = false
        }
        let name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = name.isEmpty ? (normalizedLabel(cluster.label) ?? "Collection") : name
        
        firestoreManager.confirmAutoCluster(sourceCluster: cluster, notes: notes, name: finalName) { result in
            DispatchQueue.main.async {
                self.isConfirming = false
                switch result {
                case .success:
                    self.didConfirm = true
                    // The confirmed cluster is a new doc; this auto cluster will disappear soon.
                    self.presentationMode.wrappedValue.dismiss()
                case .failure(let err):
                    self.errorText = err.localizedDescription
                }
            }
        }
    }
}

private struct CollectionPostCard: View {
    let note: NoteEntry

    private func coord(_ v: Double) -> String {
        String(format: "%.4f", v)
    }
    
    /// Prevents horizontal overflow for long unbroken strings (e.g. URLs).
    private func softWrap(_ s: String) -> String {
        let breakAfter = CharacterSet(charactersIn: "/\\-_.?&=:#%")
        var out = ""
        out.reserveCapacity(s.count + 8)
        for scalar in s.unicodeScalars {
            out.unicodeScalars.append(scalar)
            if breakAfter.contains(scalar) {
                out.unicodeScalars.append("\u{200B}") // zero-width space
            }
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let url = URL(string: note.resolvedPhotoURLs().first ?? "")
            LocalCachedImage(url: url) { image in
                image.resizable()
            } placeholder: {
                Color.black.opacity(0.06)
            }
            .aspectRatio(contentMode: .fill)
            .frame(maxWidth: .infinity)
            .frame(height: 320)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

            Text(softWrap(note.field1))
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.black)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 4) {
                Text("Saved \(note.createdAt.dateValue(), style: .date) \(note.createdAt.dateValue(), style: .time)")
                    .font(.system(size: 12))
                    .foregroundColor(.gray)

                if let locAt = note.locationRecordedAt {
                    Text("Location \(locAt.dateValue(), style: .date) \(locAt.dateValue(), style: .time)")
                        .font(.system(size: 12))
                        .foregroundColor(.gray)
                }

                if let loc = note.location {
                    let acc = note.locationAccuracyM
                    let accText = acc != nil ? " • ±\(Int(acc!))m" : ""
                    Text("\(coord(loc.latitude)), \(coord(loc.longitude))\(accText)")
                        .font(.system(size: 12))
                        .foregroundColor(.gray)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 8)
        .background(Color.white)
    }
}

private struct CollectionNoteRow: View {
    let note: NoteEntry
    let isConfirmed: Bool
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack(alignment: .topTrailing) {
                let url = URL(string: note.resolvedPhotoURLs().first ?? "")
                LocalCachedImage(url: url) { image in
                    image.resizable()
                } placeholder: {
                    Color.black.opacity(0.06)
                }
                .aspectRatio(contentMode: .fill)
                .frame(width: 86, height: 56)
                .clipped()
                .cornerRadius(14)
                
                Image(systemName: isConfirmed ? "checkmark.circle.fill" : "circle.dashed")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.black.opacity(isConfirmed ? 0.55 : 0.35))
                    .background(Color.white.opacity(0.9))
                    .clipShape(Circle())
                    .padding(6)
            }
            
            VStack(alignment: .leading, spacing: 6) {
                Text(note.field1)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.black)
                    .lineLimit(2)
                
                Text(note.createdAt.dateValue(), style: .date)
                    .font(.system(size: 12))
                    .foregroundColor(.gray)
            }
            
            Spacer()
        }
        .padding(12)
        .background(Color.white)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.10), lineWidth: 1)
        )
        .cornerRadius(14)
    }
}

private func normalizedLabel(_ raw: String?) -> String? {
    guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
    
    let lower = s.lowercased()
    if lower.hasPrefix("you've been thinking about ") {
        s = String(s.dropFirst("You've been thinking about ".count))
    } else if lower.hasPrefix("you’ve been thinking about ") {
        s = String(s.dropFirst("You’ve been thinking about ".count))
    } else if lower.hasPrefix("thinking about ") {
        s = String(s.dropFirst("Thinking about ".count))
    }
    
    s = s.trimmingCharacters(in: .whitespacesAndNewlines)
    s = s.trimmingCharacters(in: CharacterSet(charactersIn: " .?!,:;\"'"))
    s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    
    let words = s.split(separator: " ").map(String.init)
    let clamped = words.prefix(3).joined(separator: " ")
    guard !clamped.isEmpty else { return nil }
    return clamped.prefix(1).uppercased() + clamped.dropFirst()
}

private func normalizedSummary(_ raw: String?) -> String? {
    guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
    s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    if s.count > 420 {
        s = String(s.prefix(420)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
    if s.isEmpty { return nil }
    return s.prefix(1).uppercased() + s.dropFirst()
}

