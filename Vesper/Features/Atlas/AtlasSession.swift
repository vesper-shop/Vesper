import Consumers
import Foundation
import Observation

/// Every photo and when every entry happened, unfiltered: the calendar and the map cover the
/// whole journal, independently of the other tabs' filters.
@Observable
final class AtlasSession {
    private(set) var photos: [Photo] = []
    private(set) var dates: [Date] = []
    /// Grouped once per load, because the views read it on every update.
    private(set) var months = AtlasMonth.group([], [])
    private(set) var loading = true
    private(set) var problem: LoadProblem?

    private var generation = 0

    /// Reads every page before publishing, so the views never show a partial stream.
    func load() async {
        generation += 1
        let current = generation
        loading = true
        defer { if current == generation { loading = false } }
        do {
            async let dates = Entries.dates()
            let photos = try await Photos.all()
            let loaded = try await dates
            guard current == generation else { return }
            show(photos, loaded)
            problem = nil
        } catch {
            guard current == generation, let problem = LoadProblem(error) else { return }
            self.problem = problem
            if problem == .signedOut { show([], []) }
        }
    }

    private func show(_ photos: [Photo], _ dates: [Date]) {
        self.photos = photos
        self.dates = dates
        months = AtlasMonth.group(photos, dates)
    }
}
