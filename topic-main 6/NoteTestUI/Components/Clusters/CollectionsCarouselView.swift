import SwiftUI
import Foundation
import FirebaseFirestore
import FirebaseAuth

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
                        let imageURL = notes.compactMap { $0.photoURL }.compactMap(URL.init).first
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
    @Binding var shortlist: [NoteEntry]
    var onToggleFavorite: (NoteEntry) -> Void
    var onShareCollection: (_ title: String, _ noteIds: [String]) -> Void = { _, _ in }

    private var orderedFolders: [ShortListItem] {
        folders.filter { !($0.id ?? "").isEmpty }
            .filter { !firestoreManager.resolvedOrderedNotes(for: $0, sortMode: sortMode).isEmpty }
            .sorted { $0.createdAt.dateValue() > $1.createdAt.dateValue() }
    }

    var body: some View {
        ForEach(orderedFolders) { folder in
            UserSavedCollectionCarouselRow(
                title: folder.id ?? "Collection",
                notes: firestoreManager.resolvedOrderedNotes(for: folder, sortMode: sortMode),
                shortlist: $shortlist,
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
    }
}

private struct UserSavedCollectionCarouselRow: View {
    let title: String
    let notes: [NoteEntry]
    @Binding var shortlist: [NoteEntry]
    var onToggleFavorite: (NoteEntry) -> Void
    var onShare: () -> Void = {}

    var body: some View {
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
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(notes, id: \.id) { entry in
                        NavigationLink(
                            destination: NoteDetailView(isShortListItem: true, title: title, entry: entry)
                                .navigationBarHidden(true)
                        ) {
                            StoryCard(entry: entry, isFavorited: shortlist.contains { $0.id == entry.id }) {
                                onToggleFavorite(entry)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 4)
                .padding([.leading, .top, .bottom])
            }
        }
        .background(Color.white)
        .cornerRadius(8)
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

                            ForEach(orderedNotes, id: \.id) { note in
                                NavigationLink(destination: NoteDetailView(entry: note).navigationBarHidden(true)) {
                                    CollectionPostCard(note: note)
                                        .frame(width: contentWidth, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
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
                    Image(systemName: (isConfirmed || didConfirm) ? "checkmark.circle.fill" : "checkmark.circle")
                        .foregroundColor(.black)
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
            let url = URL(string: note.photoURL ?? "")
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
                let url = URL(string: note.photoURL ?? "")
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

