import SwiftUI
import UIKit

struct ActivityView: View {
    let resetFiltersTrigger: Int
    var showsBackButton = false
    var onBack: () -> Void = {}

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.apiClient) private var apiClient
    @EnvironmentObject private var appSession: AppSession
    @EnvironmentObject private var requestStore: ActivityRequestStore
    @StateObject private var viewModel = ActivityViewModel()
    @State private var selectedTypeFilter: ActivityTypeFilter = .all
    @State private var selectedFilter: ActivityFeedFilter = .upcoming
    @State private var selectedCityFilter: ActivityCityFilter?
    @State private var activityActionErrorMessage: String?
    @State private var visibleActivityCount = ActivityView.activityPageSize
    @State private var headerVisibility = ScrollableHeaderVisibility()

    private let background = AppTheme.background
    private static let activityPageSize = 20

    init(
        resetFiltersTrigger: Int = 0,
        showsBackButton: Bool = false,
        onBack: @escaping () -> Void = {}
    ) {
        self.resetFiltersTrigger = resetFiltersTrigger
        self.showsBackButton = showsBackButton
        self.onBack = onBack
    }

    var body: some View {
        NavigationStack {
            content
                .background(background.ignoresSafeArea())
                .topStatusBarScrim()
                .toolbar(.hidden, for: .navigationBar)
                .overlay(alignment: .top) {
                    ActivityNavigationTitle(
                        visibility: headerVisibility,
                        showsBackButton: showsBackButton,
                        onBack: onBack,
                        typeFilter: $selectedTypeFilter
                    )
                }
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    await viewModel.load(using: apiClient, forceRefresh: true)
                }
                .onChange(of: selectedTypeFilter) { _, _ in
                    resetVisibleActivityCount()
                }
                .onChange(of: selectedFilter) { _, _ in
                    resetVisibleActivityCount()
                }
                .onChange(of: selectedCityFilter) { _, _ in
                    resetVisibleActivityCount()
                }
                .onChange(of: selectedCityFilter) { _, newValue in
                    appSession.selectedCityContext = newValue?.selectedCityContext
                }
                .onChange(of: resetFiltersTrigger) { _, _ in
                    resetFilters()
                }
                .onReceive(NotificationCenter.default.publisher(for: .friendRequestDidChange)) { _ in
                    Task {
                        await viewModel.load(using: apiClient, forceRefresh: true)

                        // The settled activity can be written just after the request
                        // response, so make one short follow-up refresh to surface it
                        // in Past without requiring an app restart.
                        try? await Task.sleep(for: .milliseconds(350))
                        await viewModel.load(using: apiClient, forceRefresh: true)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .appDataDidChange)) { _ in
                    Task {
                        await viewModel.load(using: apiClient, forceRefresh: true)
                    }
                }
                .appAlert(
                    "Couldn't Update Request",
                    isPresented: Binding(
                        get: { activityActionErrorMessage != nil },
                        set: { isPresented in
                            if !isPresented {
                                activityActionErrorMessage = nil
                            }
                        }
                    )
                ) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(activityActionErrorMessage ?? "Please try again.")
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            NativeLoadingView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(background)

        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't Load Activity", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") {
                    Task {
                        await viewModel.load(using: apiClient)
                    }
                }
            }
                .background(background)

        case .loaded(let response):
            let activities = effectiveCityFilter(for: response).filtered(
                selectedFilter.filtered(
                    selectedFilter == .upcoming
                        ? response.upcomingActivities ?? response.activities
                        : response.activities
                )
                    .filter { selectedTypeFilter.matches($0.type) }
                    .filter { activity in
                        // A locally resolved request is replaced by a settled server
                        // activity item. Do not leave the original request in Upcoming
                        // during that short transition.
                        !(selectedFilter == .upcoming &&
                            activity.type.isActionableRequest &&
                            requestStore.response(for: activity.id) != nil)
                    }
            )
            let visibleActivities = Array(activities.prefix(visibleActivityCount))
            let activitySections = groupedActivities(visibleActivities)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    activityFilterBar
                        .scrollingPillFade()
                        .padding(.horizontal, 16)

                    if response.activities.isEmpty {
                        ContentUnavailableView {
                            Label("No Recent Activity", systemImage: "bolt")
                        } description: {
                            Text("Recent friend activity will show up here.")
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 48)
                    } else if activities.isEmpty {
                        ContentUnavailableView {
                            Label(selectedTypeFilter == .all ? selectedFilter.emptyTitle : "No Matching Activity", systemImage: "bolt")
                        } description: {
                            Text(selectedTypeFilter == .all
                                 ? selectedFilter.emptyMessage
                                 : "No \(selectedTypeFilter.title.lowercased()) in \(selectedFilter.title.lowercased()) activity.")
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 48)
                    } else {
                        ForEach(Array(activitySections.enumerated()), id: \.element.id) { index, section in
                            ActivitySectionView(
                                section: section,
                                topPadding: index == 0 ? 1 : 5,
                                onRespondToRequest: { activity, response in
                                    await respondToRequest(activity: activity, response: response)
                                }
                            )
                        }

                        if visibleActivityCount < activities.count {
                            Color.clear
                                .frame(height: 1)
                                .onAppear {
                                    loadMoreActivities(totalCount: activities.count)
                                }
                        }
                    }
                }
                // Match the Places page so its scope pills remain on the same
                // baseline when switching tabs. The first section compensates
                // for this inset independently to keep its first row aligned
                // with Home's Recent Activity row.
                .padding(.top, 60)
                .padding(.bottom, 18)
            }
            .scrollIndicators(.hidden)
            .modifier(ScrollableHeaderVisibilityTrackingModifier(visibility: headerVisibility))
            .background(background)
        }
    }

    private var activityFilterBar: some View {
        ScopePillBar {
            ForEach(ActivityFeedFilter.allCases) { filter in
                ScopePill(
                    title: filter.title,
                    isSelected: selectedFilter == filter
                ) {
                    selectedFilter = filter
                }
            }
        }
    }

    private func groupedActivities(_ activities: [ActivityFeedItem]) -> [ActivitySection] {
        var sections: [ActivitySection] = []

        for activity in activities.sorted(by: { $0.timestamp > $1.timestamp }) {
            let label = recencyLabel(for: activity.timestamp)

            if let index = sections.firstIndex(where: { $0.title == label }) {
                sections[index].activities.append(activity)
            } else {
                sections.append(ActivitySection(title: label, activities: [activity]))
            }
        }

        return sections
    }

    private func resetFilters() {
        selectedFilter = .upcoming
        selectedTypeFilter = .all
        selectedCityFilter = nil
        resetVisibleActivityCount()
    }

    private func recencyLabel(for date: Date) -> String {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: PreviewClock.now)
        let startOfDate = calendar.startOfDay(for: date)
        let daysAgo = max(calendar.dateComponents([.day], from: startOfDate, to: startOfToday).day ?? 0, 0)

        if daysAgo == 0 {
            return "Today"
        }

        if daysAgo == 1 {
            return "Yesterday"
        }

        if daysAgo < 7 {
            return "This Week"
        }

        let weekDifference = calendar.dateComponents([.weekOfYear], from: startOfDate, to: startOfToday).weekOfYear ?? 0
        let monthDifference = calendar.dateComponents([.month], from: startOfDate, to: startOfToday).month ?? 0
        let weeksAgo = max(abs(weekDifference), 1)
        let monthsAgo = max(abs(monthDifference), 1)

        if weeksAgo <= 3 {
            return weeksAgo == 1 ? "1 Week Ago" : "\(weeksAgo) Weeks Ago"
        }

        return monthsAgo == 1 ? "Last Month" : "\(monthsAgo) Months Ago"
    }

    private var availableCityFilters: [ActivityCityFilter] {
        guard case .loaded(let response) = viewModel.state else {
            return [.city(city: "Boston", state: "MA")]
        }

        let allActivities = response.activities + (response.upcomingActivities ?? [])
        var cities = allActivities.reduce(into: [ActivityCityFilter]()) { filters, activity in
            guard let event = activity.event else {
                return
            }

            let filter = ActivityCityFilter.city(
                city: event.metroAreaCity ?? event.city,
                state: event.metroAreaState ?? event.state
            )

            guard !filters.contains(filter) else {
                return
            }

            filters.append(filter)
        }
        .sorted { lhs, rhs in
            lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }

        let bostonFilter = ActivityCityFilter.city(city: "Boston", state: "MA")
        if !cities.contains(bostonFilter) {
            cities.append(bostonFilter)
        }

        return cities
    }

    private func effectiveCityFilter(for response: ActivityFeedResponse) -> ActivityCityFilter {
        let cities = availableCityFilters

        // Prefer the selection shared across tabs so the most recent city choice on any
        // page (Home / Places / Activity) wins here too — the tabs stay alive, so local
        // state would otherwise keep showing this page's own stale selection.
        if let sharedFilter = appSession.selectedCityContext.flatMap(ActivityCityFilter.init),
           sharedFilter == .all || cities.contains(sharedFilter)
        {
            return sharedFilter
        }

        if let selectedCityFilter, selectedCityFilter == .all || cities.contains(selectedCityFilter) {
            return selectedCityFilter
        }

        return defaultCityFilter(for: response)
    }

    private func defaultCityFilter(for response: ActivityFeedResponse) -> ActivityCityFilter {
        let cities = availableCityFilters

        if let currentUserLocation = response.currentUserLocation {
            let userFilter = ActivityCityFilter.city(
                city: currentUserLocation.city,
                state: currentUserLocation.state
            )

            if cities.contains(userFilter) {
                return userFilter
            }
        }

        return cities.first { filter in
            guard case .city(let city, _) = filter else {
                return false
            }

            return city.localizedCaseInsensitiveCompare("Boston") == .orderedSame
        } ?? .city(city: "Boston", state: "MA")
    }

    private func respondToRequest(
        activity: ActivityFeedItem,
        response: ActivityRequestResponse
    ) async {
        do {
            switch (activity.type, response) {
            case (.friendRequestReceived, .accept):
                try await apiClient.send(APIClient.acceptMobileFriendRequest(friendRequestID: activity.id.uuidString))
                AppAnalytics.log(.friendRequestResponded, ["response": "accepted", "source": "activity"])
            case (.friendRequestReceived, .decline):
                try await apiClient.send(APIClient.declineMobileFriendRequest(friendRequestID: activity.id.uuidString))
                AppAnalytics.log(.friendRequestResponded, ["response": "declined", "source": "activity"])
            case (.partnerRequestReceived, .accept):
                try await apiClient.send(APIClient.acceptMobilePartnerRequest(partnerID: activity.id.uuidString))
            case (.partnerRequestReceived, .decline):
                try await apiClient.send(APIClient.declineMobilePartnerRequest(partnerID: activity.id.uuidString))
            default:
                return
            }

            // The API replaces the actionable request with a settled activity item,
            // which belongs in Past. Refresh immediately so it does not linger in
            // Upcoming until the next app launch.
            await viewModel.load(using: apiClient, forceRefresh: true)
        } catch {
            activityActionErrorMessage = error.localizedDescription
        }
    }

    private func resetVisibleActivityCount() {
        visibleActivityCount = Self.activityPageSize
    }

    private func loadMoreActivities(totalCount: Int) {
        guard visibleActivityCount < totalCount else {
            return
        }

        visibleActivityCount = min(visibleActivityCount + Self.activityPageSize, totalCount)
    }

}

private struct ActivityNavigationTitle: View {
    let visibility: ScrollableHeaderVisibility
    let showsBackButton: Bool
    let onBack: () -> Void
    @Binding var typeFilter: ActivityTypeFilter

    var body: some View {
        ZStack {
            Text("Activity")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)

            HStack(spacing: 8) {
                if showsBackButton {
                    FloatingGlassIconButton(systemImage: "chevron.left", action: onBack)
                }
                Menu {
                    ForEach(ActivityTypeFilter.allCases) { filter in
                        filterButton(filter)
                    }
                } label: {
                    FilterControlIcon()
                        .activityLiquidGlass(in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Filter activity")
                .accessibilityValue(typeFilter.title)
                Spacer()
            }
            .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 46)
        .opacity(visibility.isVisible ? 1 : 0)
        .allowsHitTesting(visibility.isVisible)
    }

    private func filterButton(_ filter: ActivityTypeFilter) -> some View {
        Button {
            typeFilter = filter
        } label: {
            if typeFilter == filter {
                Label(filter.title, systemImage: "checkmark")
                    .foregroundStyle(.white)
            } else {
                Text(filter.title).foregroundStyle(.white)
            }
        }
        .tint(.white)
    }
}

private enum ActivityTypeFilter: String, CaseIterable, Identifiable {
    case all, eventActivity, friendRequests, partnerRequests, support

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All Activity"
        case .eventActivity: "Event RSVPs"
        case .friendRequests: "Friend Requests"
        case .partnerRequests: "Partner Requests"
        case .support: "Support Requests"
        }
    }

    func matches(_ type: ActivityType) -> Bool {
        switch self {
        case .all: true
        case .eventActivity: [.rsvpGoing, .rsvpInterested, .rsvpNotGoing].contains(type)
        case .friendRequests: type == .friendRequestReceived || type == .friendRequestAccepted
        case .partnerRequests: type == .partnerRequestReceived || type == .partnerRequestAccepted
        case .support: type == .supportTicketCreated
        }
    }
}

private extension ActivityCityFilter {
    init?(_ context: SelectedCityContext) {
        switch context {
        case .all:
            self = .all
        case .city(let city, let state):
            self = .city(city: city, state: state)
        }
    }

    var selectedCityContext: SelectedCityContext? {
        switch self {
        case .all:
            return .all
        case .city(let city, let state):
            return .city(city: city, state: state)
        }
    }
}

private struct ActivityFilterDropdown: View {
    @Binding var selection: ActivityFeedFilter
    var useCombinedStyle = false

    var body: some View {
        Menu {
            ForEach(ActivityFeedFilter.allCases) { filter in
                Button {
                    selection = filter
                } label: {
                    if filter == selection {
                        Label(filter.title, systemImage: "checkmark")
                    } else {
                        Text(filter.title)
                    }
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(selection == .upcoming ? .primary : AppTheme.accentBlue)
                .frame(width: 46, height: 46)
                .contentShape(Rectangle())
                .modifier(ActivityStandaloneControlStyle(isStandalone: !useCombinedStyle))
        }
        .buttonStyle(.plain)
    }
}

private struct ActivityCityFilterDropdown: View {
    @Binding var selection: ActivityCityFilter
    let cities: [ActivityCityFilter]
    let hasActiveSelection: Bool
    var useCombinedStyle = false

    var body: some View {
        Menu {
            ForEach(cities) { city in
                Button {
                    selection = city
                } label: {
                    if city == selection {
                        Label(city.title, systemImage: "checkmark")
                    } else {
                        Text(city.title)
                    }
                }
            }
        } label: {
            Image(systemName: "map")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(hasActiveSelection ? AppTheme.accentBlue : .primary)
                .frame(width: 46, height: 46)
                .contentShape(Rectangle())
                .modifier(ActivityStandaloneControlStyle(isStandalone: !useCombinedStyle))
        }
        .buttonStyle(.plain)
    }
}

private struct ActivityLeadingControls: View {
    @Binding var citySelection: ActivityCityFilter
    let cities: [ActivityCityFilter]
    let hasActiveCitySelection: Bool
    @Binding var selection: ActivityFeedFilter

    var body: some View {
        HStack(spacing: 0) {
            ActivityFilterDropdown(
                selection: $selection,
                useCombinedStyle: true
            )

            // Temporarily hidden while the map/city menu is being revisited.
            // ActivityCityFilterDropdown(
            //     selection: $citySelection,
            //     cities: cities,
            //     hasActiveSelection: hasActiveCitySelection,
            //     useCombinedStyle: true
            // )
        }
        .frame(height: 46)
        .clipShape(Capsule())
        .activityLiquidGlass(in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 14, x: 0, y: 8)
    }
}

private struct ActivityStandaloneControlStyle: ViewModifier {
    let isStandalone: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isStandalone {
            content.activityLiquidGlass(in: Circle())
        } else {
            content
        }
    }
}

private struct ActivityFilterPill: View {
    let title: String

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.78)

            Image(systemName: "chevron.down")
                .font(.system(size: 12, weight: .semibold))
                .opacity(0.62)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 15)
        .frame(height: 46)
        .fixedSize(horizontal: true, vertical: false)
        .contentShape(Capsule())
        .activityLiquidGlass(in: Capsule())
    }
}

private enum ActivityFeedFilter: String, CaseIterable, Identifiable {
    case upcoming
    case past

    var id: String { rawValue }

    var title: String {
        switch self {
        case .upcoming:
            return "Upcoming"
        case .past:
            return "Past"
        }
    }

    var emptyTitle: String {
        switch self {
        case .upcoming:
            return "No Upcoming Activity"
        case .past:
            return "No Past Activity"
        }
    }

    var emptyMessage: String {
        switch self {
        case .upcoming:
            return "Upcoming friend activity will show up here."
        case .past:
            return "Past friend activity will show up here."
        }
    }

    func filtered(_ activities: [ActivityFeedItem]) -> [ActivityFeedItem] {
        switch self {
        case .upcoming:
            return activities.filter { activity in
                if activity.type == .friendRequestAccepted || activity.type == .partnerRequestAccepted {
                    return false
                }

                guard let event = activity.event else { return true }
                return !event.hasEnded
            }
        case .past:
            return activities.filter { activity in
                if activity.type == .friendRequestAccepted || activity.type == .partnerRequestAccepted {
                    return true
                }

                guard let event = activity.event else { return false }
                return event.hasEnded
            }
        }
    }
}

private enum ActivityCityFilter: Hashable, Identifiable {
    case all
    case city(city: String, state: String)

    var id: String {
        switch self {
        case .all:
            return "all"
        case .city(let city, let state):
            return "\(city)|\(state)"
        }
    }

    var title: String {
        switch self {
        case .all:
            return "All Cities"
        case .city(let city, _):
            return city
        }
    }

    func filtered(_ activities: [ActivityFeedItem]) -> [ActivityFeedItem] {
        switch self {
        case .all:
            return activities
        case .city(let city, let state):
            return activities.filter { activity in
                guard let event = activity.event else {
                    return true
                }

                return (event.metroAreaCity ?? event.city).localizedCaseInsensitiveCompare(city) == .orderedSame &&
                    (event.metroAreaState ?? event.state).localizedCaseInsensitiveCompare(state) == .orderedSame
            }
        }
    }
}

private struct ActivitySummaryRow: View {
    let friendCount: Int
    let requestCount: Int

    var body: some View {
        HStack(spacing: 12) {
            ActivitySummaryPill(count: friendCount, label: "Friends")
            ActivitySummaryPill(count: requestCount, label: "Requests")
        }
    }
}

private struct ActivitySummaryPill: View {
    let count: Int
    let label: String

    var body: some View {
        HStack {
            (
                Text("\(count)")
                    .foregroundColor(.white)
                    .fontWeight(.medium)
                +
                Text(" \(label)")
                    .foregroundColor(.white.opacity(0.64))
            )
            .font(.system(size: 15, weight: .regular))

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.58))
        }
        .padding(.horizontal, 17)
        .frame(height: 52)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color.white.opacity(0.09))
        )
    }
}

private struct ActivitySectionView: View {
    let section: ActivitySection
    let topPadding: CGFloat
    let onRespondToRequest: (ActivityFeedItem, ActivityRequestResponse) async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(section.activities) { activity in
                ActivityRowView(
                    activity: activity,
                    onRespondToRequest: onRespondToRequest
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, topPadding)
    }
}

private struct ActivityRowView: View {
    let activity: ActivityFeedItem
    let onRespondToRequest: (ActivityFeedItem, ActivityRequestResponse) async -> Void
    @Environment(\.eventDetailTransitionNamespace) private var transitionNamespace
    @State private var eventTransitionSourceID = UUID()
    @EnvironmentObject private var appSession: AppSession
    @EnvironmentObject private var requestStore: ActivityRequestStore
    @State private var selectedVenue: PlaceListItem?
    @State private var selectedUserProfile: SelectedUserProfile?
    @State private var isRequestsPagePresented = false
    @State private var isSupportRequestsPresented = false

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ActivityAvatarView(activity: activity)

            if activity.type == .supportTicketCreated {
                supportRequestContent
                    .offset(y: -2)
            } else if activity.type.isRequest {
                requestContent
                    .offset(y: -2)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        InlineLinkedActivityText(
                            activity: activity,
                            now: context.date,
                            onTapEvent: {
                                if let event = activity.event?.eventFeedItem {
                                    appSession.presentEventDetail(
                                        event,
                                        transitionSourceID: transitionNamespace == nil ? nil : eventTransitionSourceID
                                    )
                                }
                            },
                            onTapVenue: { venue in
                                selectedVenue = venue
                            },
                            onTapUser: { userID in
                                selectedUserProfile = SelectedUserProfile(id: userID)
                            }
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .modifier(EventDetailTransitionSourceModifier(sourceID: eventTransitionSourceID))

                    Text(
                        Self.relativeFormatter
                            .localizedString(for: activity.timestamp, relativeTo: PreviewClock.now)
                            .capitalizingRelativeAgo()
                    )
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.42))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .offset(y: -2)
            }
        }
        .navigationDestination(item: $selectedVenue) { venue in
            PlaceDetailView(place: venue)
        }
        .navigationDestination(item: $selectedUserProfile) { selection in
            UserProfileView(userID: selection.id)
        }
        .navigationDestination(isPresented: $isRequestsPagePresented) {
            RequestsPageView()
        }
        .navigationDestination(isPresented: $isSupportRequestsPresented) {
            AdminSupportRequestsView()
        }
    }

    private var supportRequestContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            (
                Text("New support request from ")
                    .foregroundColor(.white.opacity(0.62))
                + Text(activity.actorName)
                    .fontWeight(.medium)
                    .foregroundColor(.white)
                + Text(activity.notificationBody.map { ": \($0)" } ?? "")
                    .foregroundColor(.white.opacity(0.62))
            )
            .font(.system(size: 14))
            .lineSpacing(3)

            Text(
                Self.relativeFormatter
                    .localizedString(for: activity.timestamp, relativeTo: PreviewClock.now)
                    .capitalizingRelativeAgo()
            )
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.42))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { isSupportRequestsPresented = true }
    }

    private var requestContent: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                requestText
                    .font(.system(size: 14))
                    .lineSpacing(3)

                Text(
                    Self.relativeFormatter
                        .localizedString(for: activity.timestamp, relativeTo: PreviewClock.now)
                        .capitalizingRelativeAgo()
                )
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.42))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if activity.type.isActionableRequest && requestStore.response(for: activity.id) == nil {
                Button {
                    isRequestsPagePresented = true
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white.opacity(0.66))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if activity.type.isActionableRequest && requestStore.response(for: activity.id) == nil {
                isRequestsPagePresented = true
            } else {
                selectedUserProfile = SelectedUserProfile(id: activity.actorUserID)
            }
        }
    }

    @ViewBuilder
    private var requestText: some View {
        let requestType = activity.type == .partnerRequestReceived ? "partner" : "friend"
        if let settled = requestStore.response(for: activity.id) {
            let verb = settled == .accept ? "accepted" : "declined"
            (
                Text("You \(verb) a \(requestType) request from ")
                    .foregroundColor(.white.opacity(0.62))
                + Text(activity.actorName)
                    .fontWeight(.medium)
                    .foregroundColor(.white)
                + Text(".")
                    .foregroundColor(.white.opacity(0.62))
            )
        } else if activity.type == .friendRequestAccepted || activity.type == .partnerRequestAccepted {
            let acceptedType = activity.type == .partnerRequestAccepted ? "partner" : "friend"
            (
                Text("You accepted a \(acceptedType) request from ")
                    .foregroundColor(.white.opacity(0.62))
                + Text(activity.actorName)
                    .fontWeight(.medium)
                    .foregroundColor(.white)
                + Text(".")
                    .foregroundColor(.white.opacity(0.62))
            )
        } else {
            Text("\(Text(activity.actorName).fontWeight(.medium).foregroundColor(.white)) sent you a \(requestType) request.")
                .foregroundColor(.white.opacity(0.62))
        }
    }

}

private struct SelectedUserProfile: Identifiable, Hashable {
    let id: String
}

struct InlineLinkedActivityText: UIViewRepresentable {
    let activity: ActivityFeedItem
    let now: Date
    let onTapEvent: () -> Void
    let onTapVenue: (PlaceListItem) -> Void
    let onTapUser: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.backgroundColor = .clear
        textView.isEditable = false
        textView.isScrollEnabled = false
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.delegate = context.coordinator
        textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textView.linkTextAttributes = [
            .foregroundColor: UIColor.white,
            .underlineStyle: 0,
        ]
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        let url = activity.event?.eventFeedItem.displayImageURL

        if coordinator.imageURL != url {
            coordinator.task?.cancel()
            coordinator.task = nil
            coordinator.imageURL = url
            coordinator.cachedImage = nil
        }

        // Read decoded images synchronously so recreated rows never flash a
        // placeholder while an asynchronous cache lookup is scheduled.
        if coordinator.cachedImage == nil, let url {
            coordinator.cachedImage = RemoteImagePipeline.shared.cachedImage(for: url)
        }
        textView.attributedText = attributedText(image: coordinator.cachedImage)

        guard let url, coordinator.cachedImage == nil, coordinator.task == nil else {
            return
        }
        coordinator.task = Task { @MainActor [weak coordinator, weak textView] in
            let image = await RemoteImagePipeline.shared.image(for: url)
            guard !Task.isCancelled, let coordinator, coordinator.imageURL == url else { return }
            coordinator.cachedImage = image
            coordinator.task = nil
            // Use the current row and date if either changed while loading.
            textView?.attributedText = coordinator.parent.attributedText(image: image)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? UIScreen.main.bounds.width - 100
        let size = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: size.height)
    }

    private func attributedText(image: UIImage?) -> NSAttributedString {
        let font = UIFont.systemFont(ofSize: 14, weight: .regular)
        let mediumFont = UIFont.systemFont(ofSize: 14, weight: .medium)
        let mutedColor = UIColor.white.withAlphaComponent(0.62)
        let text = NSMutableAttributedString()
        guard let event = activity.event else {
            return text
        }

        if let partnerFirstName = activity.partnerFirstName {
            text.append(linkedNameText(actorDisplayName, userID: activity.actorUserID, font: mediumFont))
            text.append(
                NSAttributedString(
                    string: " and ",
                    attributes: [.font: font, .foregroundColor: mutedColor]
                )
            )

            if let partnerUserID = activity.partnerUserID {
                text.append(linkedNameText(partnerFirstName, userID: partnerUserID, font: mediumFont))
            } else {
                text.append(
                    NSAttributedString(
                        string: partnerFirstName,
                        attributes: [.font: mediumFont, .foregroundColor: UIColor.white]
                    )
                )
            }
        } else {
            text.append(linkedNameText(activity.actorName, userID: activity.actorUserID, font: mediumFont))
        }

        text.append(
            NSAttributedString(
                string: " \(actionPhrase) \u{2009}",
                attributes: [.font: font, .foregroundColor: mutedColor]
            )
        )
        text.append(thumbnailAttachment(image: image))
        text.append(
            NSAttributedString(
                string: "\u{2009}\u{00a0}\(event.title)",
                attributes: [
                    .font: mediumFont,
                    .foregroundColor: UIColor.white,
                    .link: URL(string: "wig-event://\(event.id.uuidString)")!,
                ]
            )
        )

        if let venue = event.venue {
            text.append(
                NSAttributedString(
                    string: " at ",
                    attributes: [.font: font, .foregroundColor: mutedColor]
                )
            )
            text.append(
                NSAttributedString(
                    string: venue.name,
                    attributes: [
                        .font: mediumFont,
                        .foregroundColor: UIColor.white,
                        .link: URL(string: "wig-venue://\(venue.slug)")!,
                    ]
                )
            )
        } else {
            text.append(
                NSAttributedString(
                    string: " at \(event.primaryLocation)",
                    attributes: [.font: font, .foregroundColor: mutedColor]
                )
            )
        }

        text.append(
            NSAttributedString(
                string: " \(ActivityEventDateFormatting.phrase(startAt: event.startAt, timeZone: event.eventFeedItem.displayTimeZone, now: now))",
                attributes: [.font: font, .foregroundColor: mutedColor]
            )
        )

        if activity.type == .rsvpNotGoing,
           let reasonPhrase = activity.notGoingReason?.activityPhrase
        {
            let reasonText = activity.partnerFirstName == nil
                ? "because \(activity.actorGender.contractedBe) \(reasonPhrase)"
                : "because they're \(reasonPhrase)"
            text.append(
                NSAttributedString(
                    string: " \(reasonText)",
                    attributes: [.font: font, .foregroundColor: mutedColor]
                )
            )
        }

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 3
        paragraphStyle.lineBreakMode = .byWordWrapping
        text.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: 0, length: text.length))
        return text
    }

    private var actorDisplayName: String {
        activity.actorFirstName ?? activity.actorName.components(separatedBy: " ").first ?? activity.actorName
    }

    private func linkedNameText(_ name: String, userID: String, font: UIFont) -> NSAttributedString {
        NSAttributedString(
            string: name,
            attributes: [
                .font: font,
                .foregroundColor: UIColor.white,
                .link: URL(string: "wig-user://\(userID)")!,
            ]
        )
    }

    private func thumbnailAttachment(image: UIImage?) -> NSAttributedString {
        let attachment = NSTextAttachment()
        attachment.bounds = CGRect(x: 0, y: -4, width: 20, height: 20)
        attachment.image = image.map { Self.squareThumbnail(from: $0) } ?? Self.placeholderImage
        return NSAttributedString(attachment: attachment)
    }

    private static var placeholderImage: UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { context in
            UIColor.white.withAlphaComponent(0.12).setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 20, height: 20), cornerRadius: 5).fill()
            UIColor.white.withAlphaComponent(0.14).setStroke()
            let border = UIBezierPath(
                roundedRect: CGRect(x: 0.5, y: 0.5, width: 19, height: 19),
                cornerRadius: 4.5
            )
            border.lineWidth = 1
            border.stroke()
        }
    }

    private static func squareThumbnail(from image: UIImage) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 22, height: 22)).image { _ in
            let side = min(image.size.width, image.size.height)
            let cropRect = CGRect(
                x: (image.size.width - side) / 2,
                y: (image.size.height - side) / 2,
                width: side,
                height: side
            )

            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 22, height: 22), cornerRadius: 5).addClip()
            if let cgImage = image.cgImage?.cropping(to: cropRect) {
                UIImage(cgImage: cgImage).draw(in: CGRect(x: 0, y: 0, width: 22, height: 22))
            } else {
                image.draw(in: CGRect(x: 0, y: 0, width: 22, height: 22))
            }

            UIColor.white.withAlphaComponent(0.14).setStroke()
            let border = UIBezierPath(
                roundedRect: CGRect(x: 0.5, y: 0.5, width: 21, height: 21),
                cornerRadius: 4.5
            )
            border.lineWidth = 1
            border.stroke()
        }
    }

    private var actionPhrase: String {
        let isPluralSubject = activity.partnerFirstName != nil
        let isPastEvent = activity.event?.hasEnded == true

        switch activity.type {
        case .rsvpGoing:
            return isPastEvent
                ? "attended"
                : (isPluralSubject ? "are going to" : "is going to")
        case .rsvpInterested:
            return isPastEvent
                ? (isPluralSubject ? "were interested in" : "was interested in")
                : (isPluralSubject ? "are interested in" : "is interested in")
        case .rsvpNotGoing:
            return isPastEvent ? "couldn't go to" : "can't go to"
        case .friendRequestReceived,
             .partnerRequestReceived,
             .friendRequestAccepted,
             .partnerRequestAccepted,
             .supportTicketCreated:
            return ""
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: InlineLinkedActivityText
        var imageURL: URL?
        var cachedImage: UIImage?
        var task: Task<Void, Never>?

        init(parent: InlineLinkedActivityText) {
            self.parent = parent
        }

        @available(iOS 17.0, *)
        func textView(
            _ textView: UITextView,
            primaryActionFor textItem: UITextItem,
            defaultAction: UIAction
        ) -> UIAction? {
            switch textItem.content {
            case .link(let url):
                switch url.scheme {
                case "wig-event":
                    return UIAction { [weak self] _ in
                        self?.parent.onTapEvent()
                    }
                case "wig-venue":
                    return UIAction { [weak self] _ in
                        guard let venue = self?.parent.activity.event?.venue else {
                            return
                        }

                        self?.parent.onTapVenue(venue)
                    }
                case "wig-user":
                    return UIAction { [weak self] _ in
                        guard let userID = url.host(percentEncoded: false), !userID.isEmpty else {
                            return
                        }

                        self?.parent.onTapUser(userID)
                    }
                default:
                    return defaultAction
                }
            default:
                return defaultAction
            }
        }

        deinit {
            task?.cancel()
        }
    }
}

struct ActivityAvatarView: View {
    let activity: ActivityFeedItem

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            UserAvatarView(
                imageURL: activity.actorAvatarImageURL,
                name: activity.actorName,
                size: 42,
                identityKey: activity.actorUserID
            )

            statusBadge
                .offset(x: 3, y: 3)
        }
    }

    private var statusBadge: some View {
        ZStack {
            Circle()
                .fill(badgeColor)

            Image(systemName: badgeSystemImage)
                .font(.system(size: activity.type == .rsvpInterested ? 9 : 10, weight: badgeWeight))
                .foregroundStyle(.black)
        }
        .frame(width: badgeDiameter, height: badgeDiameter)
        .background {
            Circle()
                .fill(.black)
                .padding(-3)
        }
    }

    private var badgeDiameter: CGFloat {
        switch activity.type {
        case .rsvpGoing, .rsvpInterested, .rsvpNotGoing:
            return 17
        default:
            return 18
        }
    }

    private var badgeSystemImage: String {
        switch activity.type {
        case .rsvpGoing:
            return "checkmark"
        case .rsvpInterested:
            return "star.fill"
        case .rsvpNotGoing:
            return "xmark"
        case .friendRequestReceived:
            return "person.badge.plus"
        case .partnerRequestReceived:
            return "heart.fill"
        case .friendRequestAccepted:
            return "person.badge.checkmark"
        case .partnerRequestAccepted:
            return "heart.circle.fill"
        case .supportTicketCreated:
            return "questionmark.bubble.fill"
        }
    }

    private var badgeColor: Color {
        switch activity.type {
        case .rsvpGoing:
            return Color(red: 0.45, green: 0.76, blue: 1)
        case .rsvpInterested:
            return Color.yellow
        case .rsvpNotGoing:
            return Color.red
        case .friendRequestReceived,
             .friendRequestAccepted,
             .partnerRequestReceived,
             .partnerRequestAccepted,
             .supportTicketCreated:
            return .white
        }
    }

    private var badgeWeight: Font.Weight {
        activity.type == .rsvpGoing ? .heavy : .bold
    }
}

enum ActivityRequestResponse: Equatable {
    case accept
    case decline
}

enum ActivityRequestButtonKind {
    case primary
    case secondary
}

struct ActivityRequestButtonModifier: ViewModifier {
    let kind: ActivityRequestButtonKind
    let isDisabled: Bool

    func body(content: Content) -> some View {
        content
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(foregroundColor)
            .frame(height: 34)
            .frame(minWidth: 84)
            .padding(.horizontal, 14)
            .background(background)
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 1)
            }
            .clipShape(Capsule(style: .continuous))
            .opacity(isDisabled ? 0.55 : 1)
    }

    private var foregroundColor: Color {
        switch kind {
        case .primary:
            return .white
        case .secondary:
            return .white.opacity(0.88)
        }
    }

    private var background: some View {
        Group {
            switch kind {
            case .primary:
                Capsule(style: .continuous)
                    .fill(AppTheme.accentBlue.opacity(isDisabled ? 0.45 : 0.92))
            case .secondary:
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.08))
            }
        }
    }

    private var borderColor: Color {
        switch kind {
        case .primary:
            return AppTheme.accentBlue.opacity(0.18)
        case .secondary:
            return Color.white.opacity(0.1)
        }
    }
}

extension View {
    func activityRequestButtonStyle(
        kind: ActivityRequestButtonKind,
        isDisabled: Bool
    ) -> some View {
        modifier(ActivityRequestButtonModifier(kind: kind, isDisabled: isDisabled))
    }
}

private extension EventRSVPDeclineReason {
    var activityPhrase: String {
        switch self {
        case .busy:
            return "busy"
        case .outOfTown:
            return "out of town"
        case .working:
            return "working"
        case .layingLow:
            return "laying low"
        }
    }
}

private extension Optional where Wrapped == UserGender {
    var contractedBe: String {
        switch self {
        case .some(.male):
            return "he's"
        case .some(.female):
            return "she's"
        case .some(.other), .none:
            return "they're"
        }
    }
}

private struct ActivityEventThumbnail: View {
    let url: URL?

    var body: some View {
        RemoteImageView(url: url) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            placeholder
        }
        .frame(width: 24, height: 24)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Color.white.opacity(0.12))
    }
}

private struct ActivitySection: Identifiable {
    var id: String { title }
    let title: String
    var activities: [ActivityFeedItem]
}

#Preview {
    ActivityView()
}

private extension View {
    @ViewBuilder
    func activityLiquidGlass<S: InsettableShape>(in shape: S) -> some View {
        if #available(iOS 26.1, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else if #available(iOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.black.opacity(0.20), in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay(
                    shape.strokeBorder(.white.opacity(0.18), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.22), radius: 16, x: 0, y: 8)
        }
    }
}
