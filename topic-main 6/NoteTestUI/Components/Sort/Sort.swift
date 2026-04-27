//
//  Sort.swift
//  Upto
//
//  Created by Elliot Gilford on 01/03/2024.
//

import Foundation

/// How notes are ordered in View tab carousels (category rows, collections).
enum ViewNotesSortOption: String, CaseIterable {
    case boosted
    case chronological

    var menuLabel: String {
        switch self {
        case .boosted: return "Boosted"
        case .chronological: return "Chronological"
        }
    }

    /// SF Symbol shown beside the sort name in the View notes options popover.
    var menuIconName: String {
        switch self {
        case .boosted: return "bolt.fill"
        case .chronological: return "clock"
        }
    }

    static let appStorageKey = "viewNotesSortOption"
}

/// When false, notes imported from a share link are hidden on the View tab.
enum ViewNotesIncludeSharedPreference {
    static let appStorageKey = "viewNotesIncludeShared"
}

/// When false, notes in saved collections are not stacked on the View tab — each note appears as its own card.
enum ViewNotesIncludeCollectionsPreference {
    static let appStorageKey = "viewNotesGroupCollections"
}

func sortedNoteEntries(_ entries: [NoteEntry], mode: ViewNotesSortOption) -> [NoteEntry] {
    switch mode {
    case .chronological:
        return entries.sorted { $0.createdAt.dateValue() > $1.createdAt.dateValue() }
    case .boosted:
        let scores = Dictionary(uniqueKeysWithValues: entries.map { entry in
            (entry.id ?? UUID().uuidString, calculateScore(for: entry))
        })
        return entries.sorted {
            let left = scores[$0.id ?? ""] ?? 0
            let right = scores[$1.id ?? ""] ?? 0
            return left > right
        }
    }
}

/// One cell in a View-tab category carousel: either a lone note or a user collection stack.
enum ViewTabCarouselItem: Identifiable {
    case single(NoteEntry)
    case collectionGroup(collectionName: String, entries: [NoteEntry])

    var id: String {
        switch self {
        case .single(let e):
            return "single-\(e.id ?? UUID().uuidString)"
        case .collectionGroup(let name, _):
            return "collection-\(NoteEntry.normalizedSavedCollectionKey(name))"
        }
    }
}

/// Groups notes by each saved collection title (`resolvedSavedCollectionTitles()`). A note can appear in
/// **multiple** stacks if it belongs to more than one collection. Only stacks with **two or more** notes in
/// this category become `.collectionGroup`; otherwise the note appears as `.single`.
///
/// `sortedEntries` is limited to one View category. The stack appears where the **leader** (first in
/// `ranked` among that group’s members) is encountered.
func viewTabCarouselItems(from sortedEntries: [NoteEntry], mode: ViewNotesSortOption, groupCollections: Bool = true) -> [ViewTabCarouselItem] {
    let ranked = sortedNoteEntries(sortedEntries, mode: mode)
    if !groupCollections {
        return ranked.map { .single($0) }
    }

    var bucketEntries: [String: [NoteEntry]] = [:]
    var displayForNorm: [String: String] = [:]

    for e in ranked {
        for raw in e.resolvedSavedCollectionTitles() {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            let norm = NoteEntry.normalizedSavedCollectionKey(trimmed)
            if displayForNorm[norm] == nil {
                displayForNorm[norm] = trimmed
            }
            var arr = bucketEntries[norm] ?? []
            if !arr.contains(where: { $0.id == e.id }) {
                arr.append(e)
            }
            bucketEntries[norm] = arr
        }
    }

    func isLeader(note: NoteEntry, group: [NoteEntry]) -> Bool {
        let indices = group.compactMap { m -> Int? in ranked.firstIndex { $0.id == m.id } }
        guard let minIdx = indices.min(),
              let noteIdx = ranked.firstIndex(where: { $0.id == note.id }) else { return false }
        return noteIdx == minIdx
    }

    var emittedMultiNorms = Set<String>()
    var idsInMultiStacks = Set<String>()
    var items: [ViewTabCarouselItem] = []

    for e in ranked {
        for raw in e.resolvedSavedCollectionTitles() {
            let norm = NoteEntry.normalizedSavedCollectionKey(raw)
            if emittedMultiNorms.contains(norm) { continue }
            guard let group = bucketEntries[norm], group.count > 1 else { continue }
            guard isLeader(note: e, group: group) else { continue }
            emittedMultiNorms.insert(norm)
            let display = displayForNorm[norm] ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let sortedGroup = sortedNoteEntries(group, mode: mode)
            items.append(.collectionGroup(collectionName: display, entries: sortedGroup))
            for m in sortedGroup {
                if let id = m.id { idsInMultiStacks.insert(id) }
            }
        }

        let eid = e.id ?? ""
        if eid.isEmpty || !idsInMultiStacks.contains(eid) {
            items.append(.single(e))
        }
    }

    return items
}

// Assuming BoostDuration is defined as:
enum BoostDuration: String {
    case Week = "Week"
    case Month = "Month"
    case Year = "Year"
    
    // Custom initializer that can handle multiple input variations
    init?(variant: String) {
        switch variant.lowercased() {
            case "week", "one week":
                self = .Week
            case "month", "one month":
                self = .Month
            case "year", "one year":
                self = .Year
            default:
                return nil
        }
    }
}

func calculateScore(for note: NoteEntry, currentDate: Date = Date()) -> Double {
    let elapsedDays = Calendar.current.dateComponents([.day], from: note.createdAt.dateValue(), to: currentDate).day ?? 0
    guard let boostDuration = BoostDuration(rawValue: note.timeFrame) else {
        print("Unrecognized time frame: \(note.timeFrame)")
        return 0
    }
    
    print("Evaluating Note ID: \(note.field1), Time Frame: \(note.timeFrame), Elapsed Days: \(elapsedDays)")


    switch boostDuration {
    case .Week:
        switch elapsedDays {
        case 0: return 9
        case 1: return 6
        case 2...4: return 5
        case 5...6: return 3
        case 7...12: return 1
        default: return 0
        }
    case .Month:
        switch elapsedDays {
        case 0: return 10
        case 1: return 7
        case 2...4: return 6
        case 5...6: return 5
        case 7...12: return 4
        case 13...28: return 3
        case 29: return 2
        case 30: return 1
        case 31...178: return 0.5
        default: return 0
        }
    case .Year:
        switch elapsedDays {
        case 0: return 11
        case 1: return 8
        case 2...4: return 7
        case 5...6: return 6
        case 7...12: return 5
        case 13...28: return 5  // Notice this is the same as the previous case
        case 29...178: return 4  // Adjusted based on your logic; change if needed
        case 179...363: return 3
        case 364: return 1
        default: return 0
        }
    }
}
