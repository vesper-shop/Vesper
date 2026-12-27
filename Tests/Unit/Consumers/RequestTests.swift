import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Consumers

extension Network {
    struct RequestTests {
        private let account: SignedIn

        init() async throws {
            account = try await SignedIn()
        }

        @Test("A list asks for its shelf, tag, day and page; Public keeps only public entries") func list() async throws {
            Server.answer { _ in
                (200, #"{"documents":[\#(document("1", visibility: "public")),\#(document("2"))],"next":"c2"}"#)
            }
            var filters = EntryFilters()
            filters.display = .public
            filters.tag = "trip"
            filters.day = Calendar.current.date(from: DateComponents(year: 2026, month: 5, day: 12))
            let page = try await Entries.list(cursor: "c1", filters: filters)
            #expect(page.entries.map(\.id) == ["1"] && page.nextCursor == "c2")
            let call = try #require(Server.calls.first)
            #expect(call.path == "/api/entries/documents")
            #expect(call.query == ["in": "all", "before": "c1", "tag": "trip", "day": "2026-05-12"])
            #expect(call.headers["Authorization"] == "Bearer a1")
        }

        @Test("A search reads every match and keeps the server's order") func search() async throws {
            Server.answer { call in
                call.path == "/api/entries"
                    ? (200, #"{"entries":[{"id":"3","occurredAt":1},{"id":"1","occurredAt":3},{"id":"2","occurredAt":2}],"next":null}"#)
                    : (200, document(String(call.path.split(separator: "/").last!)))
            }
            var filters = EntryFilters()
            filters.display = .archived
            filters.search = "tea"
            let page = try await Entries.list(filters: filters)
            #expect(page.entries.map(\.id) == ["3", "1", "2"] && page.nextCursor == nil)
            #expect(Server.calls.first?.query == ["in": "archive", "q": "tea"])
        }

        @Test("A photo's original goes up first, then the entry with its copies and metadata") func create() async throws {
            Server.answer { call in
                call.method == "GET" ? (200, document("9")) : (201, #"{"id":"9"}"#)
            }
            let entry = try await Entries.create(content: "Tea\n\n#Rain", visibility: .private, photos: [png()], located: true)
            #expect(entry.id == "9")
            let calls = Server.calls
            #expect(calls.map { "\($0.method) \($0.path)" } == ["PUT /api/photos", "POST /api/entries", "GET /api/entries/9"])
            let digest = SHA256.hash(data: calls[0].body).map { String(format: "%02x", $0) }.joined()
            #expect(calls[0].headers["x-content-sha256"] == digest && calls[0].headers["Content-Type"] == "image/png")
            let form = String(decoding: calls[1].body, as: UTF8.self)
            #expect(calls[1].headers["Content-Type"]!.hasPrefix("multipart/form-data; boundary=vesper-"))
            #expect(form.contains(digest))
            #expect(form.contains(#"name="large"; filename="large.jpg""#) && form.contains(#"name="thumb"; filename="thumb.jpg""#))
            #expect(form.contains(#""tags":["rain"]"#) && form.contains(#""body":"Tea""#))
        }

        @Test("An entry of words alone is sent as JSON") func createText() async throws {
            Server.answer { call in
                call.method == "GET" ? (200, document("9")) : (201, #"{"id":"9"}"#)
            }
            _ = try await Entries.create(content: "Tea", visibility: .public, photos: [], located: false)
            #expect(Server.calls[0].json == ["body": "Tea", "tags": [], "visibility": "public"])
        }

        @Test("An update sends only what changed") func update() async throws {
            Server.answer { call in (200, call.method == "GET" ? document("1", pinned: true) : "") }
            #expect(try await Entries.update("1", EntryUpdate(pinned: true)).pinned)
            _ = try await Entries.update("1", EntryUpdate(content: "Tea #a\n\n#b", visibility: .public))
            let sent = Server.calls.filter { $0.method == "PATCH" }.map(\.json)
            #expect(sent == [["pinned": true], ["body": "Tea #a", "tags": ["a", "b"], "visibility": "public"]])
        }

        @Test("A refused token fails the request, and the next one asks for a new token") func unauthorized() async throws {
            Server.answer { _ in (401, "") }
            await #expect(throws: ConsumerError.self) { try await Entries.delete("1") }
            #expect(Stub.state.withLock { $0.requests } == 1)
            Server.answer { _ in (204, "") }
            try await Entries.delete("1")
            #expect(Stub.state.withLock { $0.requests } == 2)
            #expect(Server.calls.map(\.method) == ["DELETE"])
        }

        @Test("Dates and photos are read to the last page") func pages() async throws {
            Server.answer { call in
                let last = call.query["before"] != nil
                return call.path == "/api/entries"
                    ? (200, #"{"entries":[{"id":"1","occurredAt":\#(last ? 2000 : 1000)}],"next":\#(last ? "null" : #""c""#)}"#)
                    : (200, #"{"photos":[\#(photo(last ? "b" : "a"))],"next":\#(last ? "null" : #""c""#)}"#)
            }
            #expect(try await Entries.dates() == [Date(timeIntervalSince1970: 1), Date(timeIntervalSince1970: 2)])
            #expect(try await Photos.all().map(\.id) == ["a", "b"])
        }

        @Test("One day of photos is asked for as a day, several as a range") func days() async throws {
            Server.answer { _ in (200, #"{"photos":[],"next":null}"#) }
            let start = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 5, day: 1)))
            let end = try #require(Calendar.current.date(byAdding: .day, value: 2, to: start))
            _ = try await Photos.list(days: start...start)
            _ = try await Photos.list(tag: "trip", days: start...end)
            #expect(Server.calls.map(\.query) == [
                ["day": "2026-05-01"],
                ["tag": "trip", "fromDate": "2026-05-01", "toDate": "2026-05-03"],
            ])
        }

        @Test("Tags of the wall and of the timeline are asked for apart") func tags() async throws {
            Server.answer { _ in (200, #"{"tags":[{"name":"trip","count":2}]}"#) }
            #expect(try await Entries.tags() == [TagCount(name: "trip", count: 2)])
            #expect(try await Photos.tags().map(\.name) == ["trip"])
            #expect(Server.calls.map(\.query) == [[:], ["on": "photos"]])
        }

        @Test("The wall shows the thumbnail and the detail page the large copy") func sizes() async {
            Server.answer { _ in (200, "text") }
            for thumbnail in [true, false] { _ = try? await Photos.image(.sample, thumbnail: thumbnail) }
            #expect(Server.calls.map(\.query) == [["size": "thumb"], ["size": "large"]])
        }

        @Test("A photo that is not an image is reported") func unreadable() async throws {
            Server.answer { _ in (200, "not an image") }
            await #expect(throws: ConsumerError.self) { try await Photos.image(.sample, thumbnail: true) }
            #expect(Server.calls.first?.query == ["size": "thumb"])
        }

        private func png() -> Data {
            let context = CGContext(
                data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            let data = NSMutableData()
            let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(destination, context.makeImage()!, nil)
            CGImageDestinationFinalize(destination)
            return data as Data
        }
    }
}
