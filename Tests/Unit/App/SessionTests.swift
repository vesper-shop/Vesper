import Consumers
import Foundation
import Testing
@testable import Vesper

extension Network {
    @MainActor
    struct SessionTests {
        private let account: SignedIn

        init() async throws {
            account = try await SignedIn()
        }

        @Test("The timeline grows page by page without repeats, pinned entries apart") func timeline() async {
            Server.answer { call in
                call.query["before"] == nil
                    ? (200, #"{"documents":[\#(document("1", day: 3)),\#(document("2", pinned: true, day: 2))],"next":"c"}"#)
                    : (200, #"{"documents":[\#(document("2", pinned: true, day: 2)),\#(document("3", day: 1))],"next":null}"#)
            }
            let session = TimelineSession()
            await session.load()
            #expect(session.items.map(\.id) == ["1", "2"] && !session.loading)
            await session.paginate()
            await session.paginate()
            #expect(session.sections.pinned.map(\.id) == ["2"])
            #expect(session.sections.timeline.map(\.id) == ["1", "3"])
            #expect(Server.calls.count == 2)
        }

        @Test("An archived entry leaves the timeline; a failed change stays and is reported") func change() async throws {
            Server.answer { _ in (200, #"{"documents":[\#(document("1")),\#(document("2"))],"next":null}"#) }
            let session = TimelineSession()
            await session.load()
            let first = try #require(session.items.first).entry

            Server.answer { call in (200, call.method == "GET" ? document("1", archived: true) : "") }
            let updated = await session.toggle(.archived, of: first)
            #expect(updated?.archived == true)
            #expect(session.items.map(\.id) == ["2"])

            Server.answer { _ in (500, "") }
            await session.delete(try #require(session.items.first).entry)
            #expect(session.items.map(\.id) == ["2"] && session.busy.isEmpty)
            #expect(session.notice == "Delete entry returned 500.")
        }

        @Test("An expired sign-in empties every feature and says so") func signedOut() async {
            Server.answer { call in
                switch call.path {
                case "/api/photos": (200, #"{"photos":[\#(photo("a"))],"next":null}"#)
                case "/api/entries": (200, #"{"entries":[],"next":null}"#)
                default: (200, #"{"documents":[\#(document("1"))],"next":null}"#)
                }
            }
            let (timeline, photos, atlas) = (TimelineSession(), PhotosSession(), AtlasSession())
            await timeline.load()
            await photos.load()
            await atlas.load()
            #expect(timeline.items.count == 1 && photos.photos.count == 1 && atlas.photos.count == 1)

            Server.answer { _ in (401, "") }
            Stub.state.withLock { $0 = (0, 400, Data(#"{"error": "invalid_grant"}"#.utf8)) }
            await timeline.load()
            #expect(timeline.problem == .failed("List entries returned 401."))
            await timeline.load()
            await photos.load()
            await atlas.load()
            #expect(timeline.problem == .signedOut && photos.problem == .signedOut && atlas.problem == .signedOut)
            #expect(timeline.items.isEmpty && photos.photos.isEmpty && atlas.photos.isEmpty)
        }

        @Test("The wall pages and filters by tag") func photos() async {
            Server.answer { call in
                call.path == "/api/tags"
                    ? (200, #"{"tags":[{"name":"trip","count":2}]}"#)
                    : (200, #"{"photos":[\#(photo(call.query["before"] ?? "a"))],"next":\#(call.query["before"] == nil ? #""b""# : "null")}"#)
            }
            let session = PhotosSession()
            session.tag = "trip"
            await session.load()
            await session.paginate()
            await session.syncTags()
            #expect(session.photos.map(\.id) == ["a", "b"] && session.cursor == nil)
            #expect(session.tags.map(\.name) == ["trip"])
            #expect(Server.calls.first?.query == ["tag": "trip"])
        }

        @Test("The atlas groups the journal by month and always has this one") func atlas() async throws {
            Server.answer { call in
                call.path == "/api/photos"
                    ? (200, #"{"photos":[\#(photo("late", day: 2)),\#(photo("early", day: 1))],"next":null}"#)
                    : (200, #"{"entries":[{"id":"1","occurredAt":1777622400000},{"id":"2","occurredAt":1777626000000}],"next":null}"#)
            }
            let session = AtlasSession()
            #expect(session.months.count == 1)
            await session.load()
            let may = try #require(session.months.last)
            #expect(session.months.count == 2)
            #expect(may.days.count == 2 && may.entries.values.reduce(0, +) == 2)
        }
    }
}
