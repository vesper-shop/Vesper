import Foundation
import Testing
@testable import Consumers

struct PhotosTests {
    @Test("A Vesper photo splits its caption and shares its entry's page") func photo() {
        #expect(Photo.sample.title == "一切都将结束")
        #expect(Photo.sample.description == "照片摄于傍晚准备回诺丁汉途中")
        #expect(Photo.sample.shareURL.absoluteString == "https://noted-this.date/e/\(Photo.sample.entryId)")
        #expect(Photo.sample.date != nil)
    }

    @Test("Camera settings read as a photographer writes them") func marks() {
        #expect(Photo.sample.exif.marks == ["26mm", "f/1.6", "1/200s", "−0.3 EV", "ISO 64"])
        #expect(Photo.sample.zone.secondsFromGMT() == 3600 && Photo.sample.place == "Manchester")
    }

    @Test("Photo metadata spells out unknown fields as null") func meta() throws {
        let unknown = Photo.Exif(
            camera: nil, lens: nil, focalLength: nil, focalLength35: nil, fNumber: nil,
            exposure: nil, exposureBias: nil, iso: nil, film: nil
        )
        #expect(unknown.marks.isEmpty)
        let meta = PhotoMeta(
            width: 4, height: 3, thumbHash: "AA",
            details: PhotoMetadata(takenAt: nil, offset: nil, geo: nil, altitude: nil, exif: unknown)
        )
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(meta)) as? [String: Any])
        #expect(Set(json.keys) == ["width", "height", "thumbHash", "takenAt", "offset", "geo", "altitude", "place", "exif"])
        #expect(json["takenAt"] is NSNull && json["place"] is NSNull)
        #expect((json["exif"] as? [String: Any])?.count == 9)
    }

    @Test("Thumb hashes convert between Vesper's base64url and hex") func thumbHash() throws {
        let hex = try #require(Photo.hex(base64URL: "1QcSHQRnh493V4dIh4eXh1h4kJUI"))
        #expect(hex == "d507121d0467878f77578748878797875878909508")
        let image = ThumbHash.image(hex)
        #expect((image.width, image.height) == (23, 32))
    }
}
