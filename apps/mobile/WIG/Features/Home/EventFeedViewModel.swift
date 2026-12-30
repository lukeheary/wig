import SwiftUI

extension Notification.Name {
    static let eventRSVPDidChange = Notification.Name("eventRSVPDidChange")
    static let mobileEventDidChange = Notification.Name("mobileEventDidChange")
    static let mobileEventDidDelete = Notification.Name("mobileEventDidDelete")
    static let mobilePlaceDidChange = Notification.Name("mobilePlaceDidChange")
    static let homeFeedVisibilityDidChange = Notification.Name("homeFeedVisibilityDidChange")
    static let friendRequestDidChange = Notification.Name("friendRequestDidChange")
    static let activationDidChange = Notification.Name("activationDidChange")
}

@MainActor
final class EventFeedViewModel: ObservableObject {
    enum State {
        case idle
        case loading
        case loaded(MobileEventsResponse)
        case failed(String)
    }

    private struct LoadKey: Hashable {
        let weekStart: Date
        let cacheIdentity: String
    }

    private static let diskCache = EventFeedDiskCache()
    private static var cacheGeneration = UUID()
    private var activeCacheIdentity: String?

    private static var preloadedResponses = [LoadKey: MobileEventsResponse]()
    private static var fetchedAt = [LoadKey: Date]()
    private static var inFlightLoads = [LoadKey: Task<MobileEventsResponse, Error>]()
    private static var loadGenerations = [LoadKey: UUID]()

    @Published private(set) var state: State
    @Published private(set) var responsesByWeek = [Date: MobileEventsResponse]()
    @Published private(set) var loadingWeekStarts = Set<Date>()
    @Published private(set) var currentUserLocation: EventCity?
    @Published private(set) var feedTimeZoneIdentifier: String?

    init() {
        state = .idle
    }

    static func preload(using apiClient: APIClient, cacheIdentity: String) async {
        let viewModel = EventFeedViewModel()
        let weekStart = Self.startOfWeek(for: PreviewClock.now)
        await viewModel.load(
            weekStart: weekStart,
            using: apiClient,
            cacheIdentity: cacheIdentity
        )
    }

    static func prefetchInitialArtwork(cacheIdentity: String) async {
        let weekStart = Self.startOfWeek(for: PreviewClock.now)
        let loadKey = LoadKey(weekStart: Self.cacheKey(for: weekStart), cacheIdentity: cacheIdentity)

        // Future events can appear only in What's New, so warm its initially visible
        // artwork after Home is on screen. Keeping image download and decode outside
        // the launch gate makes cold starts faster without removing the warm cache.
        if let response = Self.preloadedResponses[loadKey],
           let updates = response.latestFromPlaces ?? response.latestFromFollows
        {
            await EventArtworkPrefetcher.prefetch(events: Array(updates.prefix(4)))
        }
    }

    static func invalidateSharedCache() {
        cacheGeneration = UUID()
        diskCache.remove()
        preloadedResponses.removeAll()
        fetchedAt.removeAll()
        inFlightLoads.values.forEach { $0.cancel() }
        inFlightLoads.removeAll()
        loadGenerations.removeAll()
    }

    func invalidateAllResponses() {
        responsesByWeek.removeAll()
    }

    func invalidateResponses(keeping weekStart: Date) {
        let retainedKey = Self.cacheKey(for: weekStart)
        let retainedResponse = responsesByWeek[retainedKey]

        responsesByWeek.removeAll()
        if let retainedResponse {
            responsesByWeek[retainedKey] = retainedResponse
        }
    }

    func load(
        using apiClient: APIClient,
        cacheIdentity: String = "guest",
        forceRefresh: Bool = false
    ) async {
        await load(
            weekStart: Self.startOfWeek(for: PreviewClock.now),
            using: apiClient,
            cacheIdentity: cacheIdentity,
            forceRefresh: forceRefresh
        )
    }

    func load(
        weekStart: Date,
        using apiClient: APIClient,
        cacheIdentity: String = "guest",
        timeZone: TimeZone = .autoupdatingCurrent,
        forceRefresh: Bool = false
    ) async {
        let cacheKey = Self.cacheKey(for: weekStart)
        let loadKey = LoadKey(weekStart: cacheKey, cacheIdentity: cacheIdentity)
        let generation = Self.cacheGeneration
        let diskIdentity = [
            AppConfig.shared.apiBaseURL.absoluteString,
            AppConfig.shared.clerkPublishableKey,
            PreviewClock.cacheIdentity,
            cacheIdentity,
        ].joined(separator: "|")
        if activeCacheIdentity != diskIdentity {
            responsesByWeek.removeAll()
            currentUserLocation = nil
            feedTimeZoneIdentifier = nil
            state = .idle
            activeCacheIdentity = diskIdentity
        }

        // Restore on a background queue before waiting on the network. A disk
        // snapshot is deliberately never marked fresh: every launch revalidates.
        if responsesByWeek[cacheKey] == nil, Self.preloadedResponses[loadKey] == nil,
           let snapshot = await Self.diskCache.read(identity: diskIdentity, weekStart: cacheKey) {
            guard generation == Self.cacheGeneration, activeCacheIdentity == diskIdentity,
                  !Task.isCancelled else { return }
            let restored = Self.preloadedResponses[loadKey] ?? snapshot
            responsesByWeek[cacheKey] = restored
            rememberCurrentUserLocation(from: restored)
            state = .loaded(restored)
        }
        guard generation == Self.cacheGeneration, activeCacheIdentity == diskIdentity,
              !Task.isCancelled else { return }

        if !forceRefresh, Self.fetchedAt[loadKey] != nil, let cachedResponse = responsesByWeek[cacheKey] {
            rememberCurrentUserLocation(from: cachedResponse)
            state = .loaded(cachedResponse)
            return
        }

        if !forceRefresh, let preloadedResponse = Self.preloadedResponses[loadKey] {
            responsesByWeek[cacheKey] = preloadedResponse
            rememberCurrentUserLocation(from: preloadedResponse)
            state = .loaded(preloadedResponse)
            return
        }

        if !forceRefresh, let inFlightLoad = Self.inFlightLoads[loadKey] {
            let inFlightToken = Self.loadGenerations[loadKey]
            loadingWeekStarts.insert(cacheKey)
            defer {
                loadingWeekStarts.remove(cacheKey)
            }

            if responsesByWeek.isEmpty {
                state = .loading
            }

            do {
                let response = retainingLatestWhilePending(try await inFlightLoad.value, for: cacheKey)
                guard Self.loadGenerations[loadKey] == inFlightToken,
                      activeCacheIdentity == diskIdentity else {
                    return
                }

                responsesByWeek[cacheKey] = response
                Self.preloadedResponses[loadKey] = response
                rememberCurrentUserLocation(from: response)
                state = .loaded(response)
            } catch {
                if responsesByWeek.isEmpty, activeCacheIdentity == diskIdentity,
                   generation == Self.cacheGeneration {
                    state = .failed(error.localizedDescription)
                }
            }

            return
        }

        let token = UUID()
        let shouldShowFullScreenLoading = responsesByWeek.isEmpty

        do {
            loadingWeekStarts.insert(cacheKey)

            if shouldShowFullScreenLoading {
                state = .loading
            }

            let requestStartDate = Self.displayRangeStartDate(for: cacheKey, timeZone: timeZone)
            guard let weekEnd = Self.weekEndDate(for: cacheKey, timeZone: timeZone) else {
                throw EventFeedError.invalidWeekRange
            }

            let loadTask = Task {
                try await apiClient.send(
                    APIClient.mobileEventsPreview(
                        startDate: requestStartDate,
                        endDate: weekEnd,
                        limit: 500,
                        scope: .week
                    )
                )
            }
            Self.inFlightLoads[loadKey] = loadTask
            Self.loadGenerations[loadKey] = token

            let response = retainingLatestWhilePending(try await loadTask.value, for: cacheKey)
            guard Self.loadGenerations[loadKey] == token,
                  activeCacheIdentity == diskIdentity else {
                return
            }

            responsesByWeek[cacheKey] = response
            Self.preloadedResponses[loadKey] = response
            Self.fetchedAt[loadKey] = .now
            if cacheKey == Self.cacheKey(for: Self.startOfWeek(for: PreviewClock.now)) {
                Self.diskCache.write(response, identity: diskIdentity, weekStart: cacheKey)
            }
            rememberCurrentUserLocation(from: response)
            state = .loaded(response)
        } catch {
            if shouldShowFullScreenLoading, activeCacheIdentity == diskIdentity,
               Self.loadGenerations[loadKey] == token {
                state = .failed(error.localizedDescription)
            }
        }

        loadingWeekStarts.remove(cacheKey)

        if Self.loadGenerations[loadKey] == token {
            Self.inFlightLoads[loadKey] = nil
            // Keep the generation after completion: other consumers of the same
            // task may resume after its creator has removed the in-flight task.
        }
    }

    // Week responses omit the supplemental collection while it refreshes.
    // Preserve the last successful collection until its replacement arrives,
    // including when the replacement is authoritatively empty.
    private func retainingLatestWhilePending(
        _ response: MobileEventsResponse,
        for key: Date
    ) -> MobileEventsResponse {
        guard response.latestFromPlacesPending == true,
              response.latestFromPlaces == nil,
              let previous = responsesByWeek[key],
              previous.latestFromPlaces != nil else { return response }

        return MobileEventsResponse(
            events: response.events,
            latestFromFollows: previous.latestFromFollows,
            latestFromPlaces: previous.latestFromPlaces,
            hasFollowedPlaces: response.hasFollowedPlaces ?? previous.hasFollowedPlaces,
            availableCities: response.availableCities,
            currentUserLocation: response.currentUserLocation,
            feedTimeZone: response.feedTimeZone,
            latestFromPlacesPending: true
        )
    }

    // Keep the full carousel in the next launch's disk snapshot, without making
    // the first weekly response wait for it. Ignore updates for a replaced feed.
    func mergeLatest(
        from updates: MobileEventsResponse,
        into expected: MobileEventsResponse,
        weekStart: Date,
        cacheIdentity: String
    ) {
        let key = Self.cacheKey(for: weekStart)
        let loadKey = LoadKey(weekStart: key, cacheIdentity: cacheIdentity)
        let identity = [AppConfig.shared.apiBaseURL.absoluteString,
                        AppConfig.shared.clerkPublishableKey, PreviewClock.cacheIdentity, cacheIdentity].joined(separator: "|")
        guard activeCacheIdentity == identity,
              responsesByWeek[key] == expected,
              Self.preloadedResponses[loadKey] == expected,
              let latest = updates.latestFromPlaces else { return }
        let merged = MobileEventsResponse(
            events: expected.events,
            latestFromFollows: updates.latestFromFollows,
            latestFromPlaces: latest,
            hasFollowedPlaces: updates.hasFollowedPlaces,
            availableCities: expected.availableCities,
            currentUserLocation: expected.currentUserLocation,
            feedTimeZone: expected.feedTimeZone,
            latestFromPlacesPending: false
        )
        responsesByWeek[key] = merged
        Self.preloadedResponses[loadKey] = merged
        state = .loaded(merged)
        if key == Self.cacheKey(for: Self.startOfWeek(for: PreviewClock.now)) {
            Self.diskCache.write(merged, identity: identity, weekStart: key)
        }
    }

    func hasInFlightResponse(for weekStart: Date, cacheIdentity: String) -> Bool {
        let key = LoadKey(weekStart: Self.cacheKey(for: weekStart), cacheIdentity: cacheIdentity)
        return Self.inFlightLoads[key] != nil
    }

    // A quick return to Home should reuse the feed, while social screens refresh separately.
    func hasFreshResponse(for weekStart: Date, cacheIdentity: String, now: Date = .now) -> Bool {
        let key = LoadKey(weekStart: Self.cacheKey(for: weekStart), cacheIdentity: cacheIdentity)
        guard let fetchedAt = Self.fetchedAt[key], Self.preloadedResponses[key] != nil else {
            return false
        }
        return now.timeIntervalSince(fetchedAt) < 10 * 60
    }

    func response(for weekStart: Date) -> MobileEventsResponse? {
        responsesByWeek[Self.cacheKey(for: weekStart)]
    }

    func isLoading(weekStart: Date) -> Bool {
        loadingWeekStarts.contains(Self.cacheKey(for: weekStart))
    }

    private func rememberCurrentUserLocation(from response: MobileEventsResponse) {
        feedTimeZoneIdentifier = response.feedTimeZone

        guard let location = response.currentUserLocation else {
            return
        }

        currentUserLocation = location
    }

    private static func cacheKey(for date: Date) -> Date {
        weekCalendar.startOfDay(for: date)
    }

    static func displayRangeStartDate(
        for weekStart: Date,
        now: Date = PreviewClock.now,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> Date {
        let calendar = calendar(timeZone: timeZone)
        let currentWeekStart = startOfWeek(for: now, timeZone: timeZone)
        let startOfToday = calendar.startOfDay(for: now)
        let requestedWeekStart = date(placingLogicalDay: weekStart, in: calendar)

        if requestedWeekStart > currentWeekStart {
            return requestedWeekStart
        }

        if calendar.component(.hour, from: now) < 6 {
            return calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday
        }

        return startOfToday
    }

    static func weekEndDate(
        for weekStart: Date,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> Date? {
        let calendar = calendar(timeZone: timeZone)
        let requestedWeekStart = date(placingLogicalDay: weekStart, in: calendar)
        return calendar.date(byAdding: .day, value: 7, to: requestedWeekStart)
    }

    static func startOfWeek(
        for date: Date,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> Date {
        let calendar = calendar(timeZone: timeZone)
        let startOfDay = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: startOfDay)
        let daysFromMonday = (weekday - calendar.firstWeekday + 7) % 7

        return calendar.date(byAdding: .day, value: -daysFromMonday, to: startOfDay) ?? startOfDay
    }

    private static func date(placingLogicalDay date: Date, in calendar: Calendar) -> Date {
        let components = weekCalendar.dateComponents([.year, .month, .day], from: date)
        return calendar.date(from: components) ?? calendar.startOfDay(for: date)
    }

    private static func calendar(timeZone: TimeZone) -> Calendar {
        var calendar = weekCalendar
        calendar.timeZone = timeZone
        return calendar
    }

    private static var weekCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        return calendar
    }
}

private enum EventFeedError: LocalizedError {
    case invalidWeekRange

    var errorDescription: String? {
        "Couldn't calculate the selected week."
    }
}

// One bounded snapshot, scoped to the account and environment. All file access
// and Codable work runs off the main actor; serial ordering prevents a pending
// write from resurrecting data after a visibility/settings invalidation.
private final class EventFeedDiskCache: @unchecked Sendable {
    private struct Snapshot: Codable {
        let identity: String
        let weekStart: Date
        let savedAt: Date
        let response: MobileEventsResponse
    }

    private let queue = DispatchQueue(label: "wig.event-feed-cache", qos: .userInitiated)
    private let fileURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
        .first?.appendingPathComponent("event-feed-v1.json")

    func read(identity: String, weekStart: Date) async -> MobileEventsResponse? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                guard let fileURL,
                      let data = try? Data(contentsOf: fileURL),
                      let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
                      snapshot.identity == identity,
                      snapshot.weekStart == weekStart,
                      (0..<86_400).contains(Date.now.timeIntervalSince(snapshot.savedAt)) else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: snapshot.response)
            }
        }
    }

    func write(_ response: MobileEventsResponse, identity: String, weekStart: Date) {
        let snapshot = Snapshot(identity: identity, weekStart: weekStart, savedAt: .now, response: response)
        queue.async { [self] in
            guard let fileURL, let data = try? JSONEncoder().encode(snapshot) else { return }
            try? FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func remove() {
        queue.async { [self] in
            guard let fileURL else { return }
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
}
