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

    static let appStorageKey = "viewNotesSortOption"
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
