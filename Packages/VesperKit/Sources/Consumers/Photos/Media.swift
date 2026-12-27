import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum Media {
    private static let dimensionLimit = 16_384
    private static let pixelLimit = 100_000_000
    private static let stored: Set = ["image/jpeg", "image/png", "image/webp", "image/gif", "image/avif", "image/heic", "image/heif"]

    static func prepare(_ source: Data, located: Bool) throws -> PreparedPhoto {
        let image = try open(source)
        let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as! [CFString: Any]
        let width = properties[kCGImagePropertyPixelWidth] as! Int
        let height = properties[kCGImagePropertyPixelHeight] as! Int
        guard max(width, height) <= dimensionLimit, width * height <= pixelLimit else {
            throw ConsumerError.media("larger than \(dimensionLimit) px or \(pixelLimit / 1_000_000) megapixels")
        }
        let render = { (size: Int) -> CGImage in
            CGImageSourceCreateThumbnailAtIndex(image, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: size,
            ] as CFDictionary)!
        }
        let encode = { (image: CGImage) -> Data in
            let data = NSMutableData()
            let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
            CGImageDestinationFinalize(destination)
            return data as Data
        }

        let placeholder = render(100)
        var rgba = [UInt8](repeating: 0, count: placeholder.width * placeholder.height * 4)
        let context = CGContext(
            data: &rgba,
            width: placeholder.width,
            height: placeholder.height,
            bitsPerComponent: 8,
            bytesPerRow: placeholder.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(placeholder, in: CGRect(x: 0, y: 0, width: placeholder.width, height: placeholder.height))

        let found = metadata(properties)
        let hidden = !located && found.geo != nil
        var type = UTType(CGImageSourceGetType(image)! as String)!
        var original = source
        if hidden || !stored.contains(type.preferredMIMEType!) {
            type = [.heic, .png].contains(type) ? type : .jpeg
            original = try rewrite(image, as: type, located: located)
        }
        let turned = if let orientation = properties[kCGImagePropertyOrientation] as? Int { orientation > 4 } else { false }
        return PreparedPhoto(
            original: original,
            type: type.preferredMIMEType!,
            large: encode(render(2560)),
            thumbnail: encode(render(960)),
            meta: PhotoMeta(
                width: turned ? height : width,
                height: turned ? width : height,
                thumbHash: Photo.base64URL(ThumbHash.encode(width: placeholder.width, height: placeholder.height, rgba: rgba)),
                details: PhotoMetadata(
                    takenAt: found.takenAt,
                    offset: found.offset,
                    geo: hidden ? nil : found.geo,
                    altitude: hidden ? nil : found.altitude,
                    exif: found.exif
                )
            )
        )
    }

    static func metadata(_ source: Data) throws -> PhotoMetadata {
        metadata(CGImageSourceCopyPropertiesAtIndex(try open(source), 0, nil) as! [CFString: Any])
    }

    private static func open(_ source: Data) throws -> CGImageSource {
        guard let image = CGImageSourceCreateWithData(source as CFData, nil), CGImageSourceGetCount(image) > 0 else {
            throw ConsumerError.media("the file is not a supported image")
        }
        return image
    }

    /// `CGImageDestinationCopyImageSource` keeps the location in HEIC files, so the photo is encoded again.
    private static func rewrite(_ image: CGImageSource, as type: UTType, located: Bool) throws -> Data {
        var options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.95,
            kCGImageDestinationPreserveGainMap: true,
        ]
        if !located { options[kCGImagePropertyGPSDictionary] = kCFNull }
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImageFromSource(destination, image, 0, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ConsumerError.media("it could not be encoded again")
        }
        return data as Data
    }

    /// Cameras write 0 for a setting they do not know.
    private static func metadata(_ properties: [CFString: Any]) -> PhotoMetadata {
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any]
        let text = { (value: Any?) -> String? in
            guard let trimmed = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
            return trimmed
        }
        let positive = { (key: CFString) -> Double? in
            guard let value = exif?[key] as? Double, value > 0 else { return nil }
            return value
        }

        var offset: Int?
        if let match = text(exif?[kCGImagePropertyExifOffsetTimeOriginal])?.wholeMatch(of: /([+-])(\d{2}):(\d{2})/) {
            let minutes = Int(match.2)! * 60 + Int(match.3)!
            offset = match.1 == "-" ? -minutes : minutes
        }
        var takenAt: Int?
        if let original = text(exif?[kCGImagePropertyExifDateTimeOriginal]) {
            let zone = if let offset { TimeZone(secondsFromGMT: offset * 60)! } else { TimeZone.current }
            let style = Date.ISO8601FormatStyle(dateTimeSeparator: .space, timeZone: zone)
                .year().month().day().time(includingFractionalSeconds: false)
            let text = String(original.prefix(10).replacing(":", with: "-") + original.dropFirst(10))
            takenAt = (try? style.parse(text)).map { Int($0.timeIntervalSince1970 * 1000) }
        }

        var geo: Photo.Geo?
        var altitude: Double?
        if let gps, let lat = gps[kCGImagePropertyGPSLatitude] as? Double, let lng = gps[kCGImagePropertyGPSLongitude] as? Double,
           lat != 0 || lng != 0 {
            geo = Photo.Geo(
                lat: gps[kCGImagePropertyGPSLatitudeRef] as? String == "S" ? -lat : lat,
                lng: gps[kCGImagePropertyGPSLongitudeRef] as? String == "W" ? -lng : lng
            )
            altitude = (gps[kCGImagePropertyGPSAltitude] as? Double).map {
                gps[kCGImagePropertyGPSAltitudeRef] as? Int == 1 ? -$0 : $0
            }
        }

        var camera = text(tiff?[kCGImagePropertyTIFFModel])
        if let model = camera, let make = text(tiff?[kCGImagePropertyTIFFMake]),
           !model.lowercased().hasPrefix(make.split(separator: " ")[0].lowercased()) {
            camera = "\(make) \(model)"
        }
        return PhotoMetadata(
            takenAt: takenAt,
            offset: offset,
            geo: geo,
            altitude: altitude,
            exif: Photo.Exif(
                camera: camera,
                lens: text(exif?[kCGImagePropertyExifLensModel]),
                focalLength: positive(kCGImagePropertyExifFocalLength),
                focalLength35: positive(kCGImagePropertyExifFocalLenIn35mmFilm),
                fNumber: positive(kCGImagePropertyExifFNumber),
                exposure: positive(kCGImagePropertyExifExposureTime),
                exposureBias: exif?[kCGImagePropertyExifExposureBiasValue] as? Double,
                iso: (exif?[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first { $0 > 0 },
                film: nil
            )
        )
    }
}
