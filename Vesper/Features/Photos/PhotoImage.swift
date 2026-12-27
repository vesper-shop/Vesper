import Consumers
import os
import SwiftUI
import VesperUI

struct PhotoImage: View {
    let photo: Photo
    let thumbnail: Bool
    let mode: ContentMode

    @State private var image: CGImage?

    /// A large copy decodes to about twenty megabytes, so the cache is bounded by size.
    nonisolated(unsafe) private static let cache = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 256 << 20
        return cache
    }()
    nonisolated private static let log = Logger(subsystem: "me.youfind.vesper", category: "photos")

    /// A photo seen before shows at once, without decoding its placeholder first.
    init(photo: Photo, thumbnail: Bool, mode: ContentMode) {
        self.photo = photo
        self.thumbnail = thumbnail
        self.mode = mode
        _image = State(initialValue: Self.cache.object(forKey: Self.key(photo, thumbnail)))
    }

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: mode)
            } else if let placeholder = photo.placeholder {
                Image(decorative: placeholder, scale: 1).resizable().aspectRatio(contentMode: mode)
            } else {
                Theme.muted
            }
        }
        .animation(Theme.Motion.gentle, value: image)
        .task(id: Self.key(photo, thumbnail)) {
            if !thumbnail, Self.cache.object(forKey: Self.key(photo, false)) == nil,
               let loaded = await Self.load(photo, thumbnail: true) { image = loaded }
            if let loaded = await Self.load(photo, thumbnail: thumbnail) { image = loaded }
        }
    }

    nonisolated private static func key(_ photo: Photo, _ thumbnail: Bool) -> NSString {
        "\(photo.id)-\(photo.version)-\(thumbnail)" as NSString
    }

    /// Nil when cancelled or after logging the failure, leaving the placeholder in place.
    nonisolated static func load(_ photo: Photo, thumbnail: Bool) async -> CGImage? {
        let key = key(photo, thumbnail)
        if let cached = cache.object(forKey: key) { return cached }
        do {
            let image = try await Photos.image(photo, thumbnail: thumbnail)
            cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
            return image
        } catch {
            if LoadProblem(error) != nil {
                log.error("Photo \(photo.id, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            }
            return nil
        }
    }
}
