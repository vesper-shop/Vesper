import Foundation
@testable import Identity
import Synchronization
import Testing
import Vault

/// Suites that talk to the stubbed servers, whose answers are shared, so they run one at a time.
@Suite(.serialized) enum Network {}

/// Vesper's API in memory: answers every request with `answer` and remembers it.
final class Server: URLProtocol {
    struct Call {
        let method: String
        let path: String
        let query: [String: String]
        let headers: [String: String]
        let body: Data

        var json: NSDictionary? {
            try? JSONSerialization.jsonObject(with: body) as? NSDictionary
        }
    }

    typealias Answer = @Sendable (Call) -> (status: Int, body: String)

    private static let state = Mutex((calls: [Call](), answer: { _ in (404, "") } as Answer))

    static var calls: [Call] { state.withLock { $0.calls } }

    static func answer(_ answer: @escaping Answer) {
        state.withLock { $0 = ([], answer) }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host() == Identity.origin.host()
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let url = request.url!
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems
        let call = Call(
            method: request.httpMethod!,
            path: url.path(),
            query: Dictionary(uniqueKeysWithValues: (items ?? []).map { ($0.name, $0.value!) }),
            headers: request.allHTTPHeaderFields!,
            body: request.httpBodyStream.map(Self.read) ?? Data()
        )
        let answer = Self.state.withLock { state in
            state.calls.append(call)
            return state.answer
        }
        let (status, body) = answer(call)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client!.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: Data(body.utf8))
        client!.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    /// URLSession hands a protocol the body as a stream.
    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1 << 16)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
            data.append(buffer, count: count)
        }
        return data
    }
}

/// Signs the shared identity in against the stubs, and afterwards puts back what the simulator had.
final class SignedIn {
    private static let accounts = ["vesper", "vesper-client \(Identity.registration)"]
    private let before: [String?]

    init() async throws {
        before = try Self.accounts.map(Vault.read)
        URLProtocol.registerClass(Stub.self)
        URLProtocol.registerClass(Server.self)
        Stub.state.withLock { $0 = (0, 200, Data(#"{"access_token": "a1", "expires_in": 3600}"#.utf8)) }
        let session = Session(refreshToken: "r1", account: Account(handle: "@a", name: "A", picture: nil))
        try Vault.save(String(decoding: try JSONEncoder().encode(session), as: UTF8.self), for: Self.accounts[0])
        try Vault.save("test-client", for: Self.accounts[1])
        await Identity.shared.invalidate()
    }

    deinit {
        for (account, value) in zip(Self.accounts, before) {
            try! Vault.save(value ?? "", for: account)
        }
    }
}

/// An entry as `/api/entries/documents` returns it.
func document(_ id: String, visibility: String = "private", archived: Bool = false, pinned: Bool = false, day: Int = 1) -> String {
    """
    {"meta":{"id":"\(id)","occurred":"2026-05-\(day < 10 ? "0" : "")\(day)T08:00:00.000Z","visibility":"\(visibility)",
    "pinned":\(pinned ? "\"2026-05-12T00:50:00.000Z\"" : "null"),"favorite":null,
    "archived":\(archived ? "\"2026-05-12T00:50:00.000Z\"" : "null"),"tags":[]},"body":"entry \(id)","photos":null}
    """
}

/// A photo as `/api/photos` returns it.
func photo(_ id: String, day: Int = 1) -> String {
    """
    {"id":"\(id)","entryId":"e","caption":"photo \(id)","tags":[],"version":"1","width":4,"height":3,"takenAt":null,
    "occurredAt":\(1_777_622_400_000 + (day - 1) * 86_400_000),"offset":null,"geo":null,"place":null,
    "exif":{"camera":null,"lens":null,"focalLength":null,"focalLength35":null,"fNumber":null,"exposure":null,"exposureBias":null,"iso":null,"film":null},
    "thumbHash":"VRgKFQKAhcJ4h2hotWelaGHACDNb"}
    """
}
