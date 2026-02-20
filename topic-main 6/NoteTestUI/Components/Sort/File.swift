//
//  File.swift
//  Upto
//
//  Created by Elliot Gilford on 01/03/2024.
//

import Foundation

// Assuming BoostDuration is defined as:
enum BoostDuration: String {
    case week = "1 week"
    case month = "1 month"
    case year = "1 year"
}

func calculateScore(for note: NoteEntry, currentDate: Date = Date()) -> Double {
    let elapsedDays = Calendar.current.dateComponents([.day], from: note.createdAt.dateValue(), to: currentDate).day ?? 0
    guard let boostDuration = BoostDuration(rawValue: note.timeFrame) else { return 0 }

    switch boostDuration {
    case .week:
        switch elapsedDays {
        case 0: return 9
        case 1: return 6
        case 2...4: return 5
        case 5...6: return 3
        case 7...12: return 1
        default: return 0
        }
    case .month:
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
    case .year:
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
