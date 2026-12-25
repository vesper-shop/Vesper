import Consumers
import Foundation
import VesperUI

/// The map is iOS-only: MapLibre ships no macOS binary.
/// The first case is the default.
enum AtlasMode: String, CaseIterable, Identifiable {
    #if os(iOS)
    case map
    #endif
    case calendar

    var id: Self { self }

    var title: String {
        switch self {
        #if os(iOS)
        case .map: "Map"
        #endif
        case .calendar: "Calendar"
        }
    }

    var symbol: String {
        switch self {
        #if os(iOS)
        case .map: "map"
        #endif
        case .calendar: "calendar"
        }
    }
}

/// `days` are each day's photos; `entries` count every entry a day has, with photos or not.
struct AtlasMonth: Identifiable {
    let month: Date
    let days: [Date: [Photo]]
    let entries: [Date: Int]

    var id: Date { month }

    static func group(_ photos: [Photo], _ dates: [Date]) -> [AtlasMonth] {
        let calendar = Calendar.current
        // The current month always shows, so today has a place even before its first entry.
        var days: [Date: [Date: [Photo]]] = [calendar.dateInterval(of: .month, for: .now)!.start: [:]]
        var entries: [Date: [Date: Int]] = [:]
        for photo in photos {
            guard let date = photo.date else { continue }
            days[calendar.dateInterval(of: .month, for: date)!.start, default: [:]][calendar.startOfDay(for: date), default: []].append(photo)
        }
        for date in dates {
            entries[calendar.dateInterval(of: .month, for: date)!.start, default: [:]][calendar.startOfDay(for: date), default: 0] += 1
        }
        return Set(days.keys).union(entries.keys).sorted(by: >).map { month in
            AtlasMonth(
                month: month,
                days: (days[month] ?? [:]).mapValues { $0.sorted { $0.date! < $1.date! } },
                entries: entries[month] ?? [:]
            )
        }
    }
}

enum AtlasRoute: Hashable {
    case day(Date)
}

extension MapCamera {
    static let britain = MapCamera(latitude: 54.4, longitude: -3.2, zoom: 4.6)
}
