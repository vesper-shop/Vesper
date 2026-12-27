import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Consumers

struct MediaTests {
    nonisolated(unsafe) private static let camera: [CFString: Any] = [
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Apple", kCGImagePropertyTIFFModel: "iPhone 17"],
        kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifDateTimeOriginal: "2026:06:04 11:52:07",
            kCGImagePropertyExifOffsetTimeOriginal: "+01:00",
            kCGImagePropertyExifLensModel: "back dual wide camera",
            kCGImagePropertyExifFocalLength: 5.96,
            kCGImagePropertyExifFocalLenIn35mmFilm: 26,
            kCGImagePropertyExifFNumber: 1.6,
            kCGImagePropertyExifExposureTime: 0.005,
            kCGImagePropertyExifExposureBiasValue: 0,
            kCGImagePropertyExifISOSpeedRatings: [64],
        ],
        kCGImagePropertyGPSDictionary: [
            kCGImagePropertyGPSLatitude: 54.486, kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 0.614, kCGImagePropertyGPSLongitudeRef: "W",
            kCGImagePropertyGPSAltitude: 12.5, kCGImagePropertyGPSAltitudeRef: 0,
        ],
    ]

    private func photo(_ type: UTType, _ properties: [CFString: Any] = [:]) -> Data {
        var rgba = [UInt8](repeating: 255, count: 1200 * 800 * 4)
        for y in 0..<800 {
            for x in 0..<1200 {
                rgba[(y * 1200 + x) * 4] = UInt8(x * 255 / 1199)
                rgba[(y * 1200 + x) * 4 + 1] = UInt8(y * 255 / 799)
                rgba[(y * 1200 + x) * 4 + 2] = 128
            }
        }
        let context = CGContext(
            data: &rgba, width: 1200, height: 800, bitsPerComponent: 8, bytesPerRow: 4800,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, properties as CFDictionary)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    private func properties(_ data: Data) -> [CFString: Any] {
        CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(data as CFData, nil)!, 0, nil) as! [CFString: Any]
    }

    @Test("The file goes up untouched, next to two copies without its metadata", arguments: [(UTType.heic, "image/heic"), (.jpeg, "image/jpeg")])
    func prepare(type: UTType, mime: String) throws {
        let source = photo(type, Self.camera)
        let prepared = try Media.prepare(source, located: true)
        #expect(prepared.original == source && prepared.type == mime)
        #expect((prepared.meta.width, prepared.meta.height) == (1200, 800))
        for (copy, width) in [(prepared.large, 1200), (prepared.thumbnail, 960)] {
            let found = properties(copy)
            #expect(found[kCGImagePropertyPixelWidth] as? Int == width)
            #expect(found[kCGImagePropertyGPSDictionary] == nil && found[kCGImagePropertyTIFFDictionary] == nil)
        }
        #expect((20...64).contains(prepared.meta.thumbHash.count))
    }

    @Test("Camera, time zone and place come from the file") func metadata() throws {
        let found = try Media.metadata(photo(.heic, Self.camera))
        #expect(found.takenAt == 1_780_570_327_000 && found.offset == 60)
        let geo = try #require(found.geo)
        #expect(abs(geo.lat - 54.486) < 0.0001 && abs(geo.lng + 0.614) < 0.0001)
        #expect(found.altitude == 12.5)
        #expect(found.exif.camera == "Apple iPhone 17" && found.exif.lens == "back dual wide camera")
        #expect(found.exif.marks == ["26mm", "f/1.6", "1/200s", "ISO 64"])
    }

    @Test("Details the file lacks stay empty") func bare() throws {
        let found = try Media.metadata(photo(.png))
        #expect(found.takenAt == nil && found.offset == nil && found.geo == nil && found.altitude == nil)
        #expect(found.exif.camera == nil && found.exif.marks.isEmpty)
    }

    @Test("A location left out is gone from the file too", arguments: [UTType.heic, .jpeg, .png]) func hidden(type: UTType) throws {
        let prepared = try Media.prepare(photo(type, Self.camera), located: false)
        #expect(prepared.type == type.preferredMIMEType)
        #expect(prepared.meta.details.geo == nil && prepared.meta.details.altitude == nil)
        let kept = try Media.metadata(prepared.original)
        #expect(properties(prepared.original)[kCGImagePropertyGPSDictionary] == nil)
        #expect(kept.takenAt == 1_780_570_327_000 && kept.exif.camera == "Apple iPhone 17")
    }

    @Test("A format Vesper does not store becomes a JPEG with its details") func converted() throws {
        let prepared = try Media.prepare(photo(.tiff, Self.camera), located: true)
        #expect(prepared.type == "image/jpeg")
        let kept = try Media.metadata(prepared.original)
        #expect(kept.exif.camera == "Apple iPhone 17" && kept.geo != nil)
    }

    @Test("A photo held upright is measured upright") func turned() throws {
        let prepared = try Media.prepare(photo(.jpeg, [kCGImagePropertyOrientation: 6]), located: true)
        #expect((prepared.meta.width, prepared.meta.height) == (800, 1200))
        #expect(properties(prepared.large)[kCGImagePropertyPixelWidth] as? Int == 800)
    }

    @Test("Reject non-images") func reject() {
        #expect(throws: ConsumerError.self) { try Media.prepare(Data("not an image".utf8), located: true) }
    }
}
