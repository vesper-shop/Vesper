import CoreGraphics
import Foundation
import Identity

// MARK: - Services

public enum ConsumerError: LocalizedError, Sendable {
    case status(operation: String, code: Int)
    case media(String)

    public var errorDescription: String? {
        switch self {
        case .status(let operation, let code): "\(operation) returned \(code)."
        case .media(let message): "The photo could not be processed: \(message)."
        }
    }
}

public struct TagCount: Decodable, Hashable, Sendable {
    public let name: String
    public let count: Int
}

struct TagList: Decodable {
    let tags: [TagCount]
}

enum RequestBody {
    case json(any Encodable)
    case form(Multipart)
    case raw(Data, type: String, headers: [String: String])
}

struct Multipart {
    let boundary = "vesper-\(UUID().uuidString)"
    private var parts = Data()

    mutating func field(_ name: String, _ value: String) {
        parts.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
    }

    mutating func file(_ name: String, filename: String, type: String, _ content: Data) {
        parts.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\nContent-Type: \(type)\r\n\r\n".utf8))
        parts.append(content)
        parts.append(Data("\r\n".utf8))
    }

    var body: Data {
        parts + Data("--\(boundary)--\r\n".utf8)
    }
}

// MARK: - Entries

public struct Entry: Identifiable, Hashable, Sendable {
    public enum Visibility: String, Codable, CaseIterable, Sendable {
        case `public`
        case `private`
    }

    public static let photoLimit = 4

    public let id: String
    public let content: String
    public let tags: [String]
    public let occurred: Date
    public let visibility: Visibility
    public let pinned: Bool
    public let favorite: Bool
    public let archived: Bool
    public let photos: [Photo]
}

public struct EntryPage: Sendable {
    public let entries: [Entry]
    public let nextCursor: String?
}

struct EntryDocument: Decodable {
    struct Meta: Decodable {
        let id: String
        let occurred: Date
        let visibility: Entry.Visibility
        let pinned: String?
        let favorite: String?
        let archived: String?
        let tags: [String]
    }

    let meta: Meta
    let body: String
    let photos: [EntryPhoto]?

    var entry: Entry {
        let line = meta.tags.map { "#\($0)" }.joined(separator: " ")
        let trimmed = body.replacing(/\s+$/, with: "")
        return Entry(
            id: meta.id,
            content: line.isEmpty ? trimmed : "\(trimmed)\n\n\(line)",
            tags: meta.tags,
            occurred: meta.occurred,
            visibility: meta.visibility,
            pinned: meta.pinned != nil,
            favorite: meta.favorite != nil,
            archived: meta.archived != nil,
            photos: (photos ?? []).map { photo in
                Photo(photo, entryId: meta.id, caption: body, tags: meta.tags, occurredAt: meta.occurred.timeIntervalSince1970 * 1000)
            }
        )
    }
}

struct EntryPhoto: Decodable {
    let id: String
    let version: String
    let width: Int
    let height: Int
    let takenAt: Double?
    let offset: Int?
    let geo: Photo.Geo?
    let place: String?
    let exif: Photo.Exif
    let thumbHash: String
}

struct DocumentPage: Decodable {
    let documents: [EntryDocument]
    let next: String?
}

struct EntrySummaries: Decodable {
    struct Summary: Decodable {
        let id: String
        let occurredAt: Double
    }

    let entries: [Summary]
    let next: String?
}

struct Created: Decodable {
    let id: String
}

/// Which slice of the timeline a list reads; the API excludes archived entries unless asked.
public enum EntryDisplay: String, CaseIterable, Identifiable, Sendable {
    case all
    case `public`
    case favorites
    case archived

    public var id: Self { self }

    public func contains(_ entry: Entry) -> Bool {
        switch self {
        case .all: !entry.archived
        case .public: entry.visibility == .public && !entry.archived
        case .favorites: entry.favorite && !entry.archived
        case .archived: entry.archived
        }
    }
}

public struct EntryFilters: Hashable, Sendable {
    public var display = EntryDisplay.all
    public var search = ""
    public var tag: String?
    public var day: Date?

    public init() {}

    public var active: Bool {
        display != .all || tag != nil || day != nil || !search.isEmpty
    }
}

public struct EntryUpdate: Sendable {
    public var content: String?
    public var visibility: Entry.Visibility?
    public var pinned: Bool?
    public var favorite: Bool?
    public var archived: Bool?

    public init(
        content: String? = nil,
        visibility: Entry.Visibility? = nil,
        pinned: Bool? = nil,
        favorite: Bool? = nil,
        archived: Bool? = nil
    ) {
        self.content = content
        self.visibility = visibility
        self.pinned = pinned
        self.favorite = favorite
        self.archived = archived
    }
}

/// Nil fields are omitted, so PATCH leaves them unchanged.
struct EntryPatch: Encodable {
    let body: String?
    let tags: [String]?
    let visibility: Entry.Visibility?
    let pinned: Bool?
    let favorite: Bool?
    let archived: Bool?
}

/// A new entry; `occurredAt` nil lets Vesper use the time it arrives.
struct EntryDraft: Encodable {
    let body: String
    let tags: [String]
    let visibility: Entry.Visibility
    let occurredAt: Int?
}

// MARK: - Photos

/// Vesper's schema requires every field, null when unknown.
struct PhotoMeta: Encodable {
    let width: Int
    let height: Int
    let thumbHash: String
    let details: PhotoMetadata

    func encode(to encoder: any Encoder) throws {
        var meta = encoder.container(keyedBy: Key.self)
        try meta.encode(width, forKey: .width)
        try meta.encode(height, forKey: .height)
        try meta.encode(thumbHash, forKey: .thumbHash)
        try meta.encode(details.takenAt, forKey: .takenAt)
        try meta.encode(details.offset, forKey: .offset)
        try meta.encode(details.geo, forKey: .geo)
        try meta.encode(details.altitude, forKey: .altitude)
        try meta.encodeNil(forKey: .place)
        var exif = meta.nestedContainer(keyedBy: Photo.Exif.CodingKeys.self, forKey: .exif)
        try exif.encode(details.exif.camera, forKey: .camera)
        try exif.encode(details.exif.lens, forKey: .lens)
        try exif.encode(details.exif.focalLength, forKey: .focalLength)
        try exif.encode(details.exif.focalLength35, forKey: .focalLength35)
        try exif.encode(details.exif.fNumber, forKey: .fNumber)
        try exif.encode(details.exif.exposure, forKey: .exposure)
        try exif.encode(details.exif.exposureBias, forKey: .exposureBias)
        try exif.encode(details.exif.iso, forKey: .iso)
        try exif.encode(details.exif.film, forKey: .film)
    }

    enum Key: String, CodingKey {
        case width, height, thumbHash, takenAt, offset, geo, altitude, place, exif
    }
}

public struct Photo: Decodable, Identifiable, Hashable, Sendable {
    public struct Geo: Codable, Hashable, Sendable {
        public let lat: Double
        public let lng: Double

        public init(lat: Double, lng: Double) {
            self.lat = lat
            self.lng = lng
        }
    }

    public struct Exif: Decodable, Hashable, Sendable {
        public let camera: String?
        public let lens: String?
        public let focalLength: Double?
        public let focalLength35: Double?
        public let fNumber: Double?
        public let exposure: Double?
        public let exposureBias: Double?
        public let iso: Int?
        public let film: String?

        enum CodingKeys: String, CodingKey {
            case camera, lens, focalLength, focalLength35, fNumber, exposure, exposureBias, iso, film
        }

        public var marks: [String] {
            let decimal = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1))
            var marks: [String] = []
            if let focal = focalLength35 == nil ? focalLength : focalLength35 { marks.append("\(Int(focal.rounded()))mm") }
            if let fNumber { marks.append("f/\(fNumber.formatted(decimal))") }
            if let exposure {
                marks.append(exposure >= 1 ? "\(exposure.formatted(decimal))s" : "1/\(Int((1 / exposure).rounded()))s")
            }
            if let exposureBias, exposureBias != 0 {
                marks.append("\(exposureBias > 0 ? "+" : "−")\(abs(exposureBias).formatted(decimal)) EV")
            }
            if let iso { marks.append("ISO \(iso)") }
            return marks
        }
    }

    public let id: String
    public let version: String
    public let entryId: String
    public let thumbHash: String?
    /// The first paragraph of the entry's text, empty when the entry has none.
    public let title: String
    public let width: Int
    public let height: Int
    public let tags: [String]
    public let date: Date?
    public let description: String?
    public let zone: TimeZone
    public let geo: Geo?
    public let place: String?
    public let exif: Exif

    /// The public entry page; it opens only for entries shared from a Pro workspace.
    public var shareURL: URL { Identity.origin.appending(path: "e/\(entryId)") }
    public var ratio: Double { Double(width) / Double(height) }
    public var placeholder: CGImage? { thumbHash.map(ThumbHash.image) }

    init(_ photo: EntryPhoto, entryId: String, caption: String, tags: [String], occurredAt: Double) {
        id = photo.id
        version = photo.version
        self.entryId = entryId
        if let gap = caption.range(of: "\n\n") {
            let rest = caption[gap.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            self.title = String(caption[..<gap.lowerBound])
            self.description = rest.isEmpty ? nil : rest
        } else {
            self.title = caption
            self.description = nil
        }
        self.tags = tags
        width = photo.width
        height = photo.height
        let milliseconds = if let takenAt = photo.takenAt { takenAt } else { occurredAt }
        date = Date(timeIntervalSince1970: milliseconds / 1000)
        zone = if let offset = photo.offset { TimeZone(secondsFromGMT: offset * 60)! } else { .current }
        geo = photo.geo
        place = photo.place
        exif = photo.exif
        thumbHash = Photo.hex(base64URL: photo.thumbHash)
    }

    public init(from decoder: any Decoder) throws {
        let item = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            EntryPhoto(from: decoder),
            entryId: item.decode(String.self, forKey: .entryId),
            caption: item.decode(String.self, forKey: .caption),
            tags: item.decode([String].self, forKey: .tags),
            occurredAt: item.decode(Double.self, forKey: .occurredAt)
        )
    }

    enum CodingKeys: String, CodingKey {
        case entryId, caption, tags, occurredAt
    }

    static func hex(base64URL value: String) -> String? {
        var base64 = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return Data(base64Encoded: base64).map { $0.map { String(format: "%02x", $0) }.joined() }
    }

    static func base64URL(_ bytes: [UInt8]) -> String {
        Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

public struct PhotoPage: Decodable, Sendable {
    public let photos: [Photo]
    public let nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case photos
        case nextCursor = "next"
    }
}

public struct PhotoMetadata: Hashable, Sendable {
    public let takenAt: Int?
    public let offset: Int?
    public let geo: Photo.Geo?
    public let altitude: Double?
    public let exif: Photo.Exif
}

struct PreparedPhoto {
    let original: Data
    let type: String
    let large: Data
    let thumbnail: Data
    let meta: PhotoMeta
}
