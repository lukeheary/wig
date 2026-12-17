import ClerkKit
import SwiftUI
import UIKit
import UserNotifications

enum NotificationPreferenceKey: String, CaseIterable, Identifiable {
    case pushEnabled, friendsGoing, friendsInterested, friendRequests, friendRequestAccepted
    case partnerRequests, partnerRequestAccepted, partnerRsvps, eventChanges, supportUpdates
    case goingReminders, interestedReminders
    var id: String { rawValue }

    var title: String {
        switch self {
        case .pushEnabled: "Push Notifications"
        case .friendsGoing: "Going"
        case .friendsInterested: "Interested"
        case .friendRequests: "New Requests"
        case .friendRequestAccepted: "Accepted Requests"
        case .partnerRequests: "New Requests"
        case .partnerRequestAccepted: "Accepted Requests"
        case .partnerRsvps: "Shared RSVPs"
        case .goingReminders: "Events You’re Going To"
        case .interestedReminders: "Events You’re Interested In"
        case .eventChanges: "Event Changes"
        case .supportUpdates: "Support Updates"
        }
    }

    var detail: String? {
        switch self {
        case .pushEnabled: "Activity stays in the app when alerts are off."
        case .friendsGoing: "When friends say they’re going."
        case .friendsInterested: "When friends are interested in an event."
        case .friendRequests: "Someone sends you a friend request."
        case .friendRequestAccepted: "Someone accepts your friend request."
        case .partnerRequests: "Someone sends you a partner request."
        case .partnerRequestAccepted: "Someone accepts your partner request."
        case .partnerRsvps: "Your partner RSVPs for both of you."
        case .goingReminders, .interestedReminders: nil
        case .eventChanges: "Changes or cancellations for your events."
        case .supportUpdates: "Updates to your support requests."
        }
    }
}

struct MobileNotificationPreferences: Codable {
    var pushEnabled = true
    var friendsGoing = true
    var friendsInterested = true
    var friendRequests = true
    var friendRequestAccepted = true
    var partnerRequests = true
    var partnerRequestAccepted = true
    var partnerRsvps = true
    var goingReminders = true
    var interestedReminders = true
    var eventChanges = true
    var supportUpdates = true

    init() {}

    enum CodingKeys: String, CodingKey {
        case pushEnabled, friendsGoing, friendsInterested, friendRequests, friendRequestAccepted, partnerRequests, partnerRequestAccepted, partnerRsvps, goingReminders, interestedReminders, eventChanges, supportUpdates
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        pushEnabled = try values.decodeIfPresent(Bool.self, forKey: .pushEnabled) ?? true
        friendsGoing = try values.decodeIfPresent(Bool.self, forKey: .friendsGoing) ?? true
        friendsInterested = try values.decodeIfPresent(Bool.self, forKey: .friendsInterested) ?? true
        friendRequests = try values.decodeIfPresent(Bool.self, forKey: .friendRequests) ?? true
        friendRequestAccepted = try values.decodeIfPresent(Bool.self, forKey: .friendRequestAccepted) ?? true
        partnerRequests = try values.decodeIfPresent(Bool.self, forKey: .partnerRequests) ?? true
        partnerRequestAccepted = try values.decodeIfPresent(Bool.self, forKey: .partnerRequestAccepted) ?? true
        partnerRsvps = try values.decodeIfPresent(Bool.self, forKey: .partnerRsvps) ?? true
        goingReminders = try values.decodeIfPresent(Bool.self, forKey: .goingReminders) ?? true
        interestedReminders = try values.decodeIfPresent(Bool.self, forKey: .interestedReminders) ?? true
        eventChanges = try values.decodeIfPresent(Bool.self, forKey: .eventChanges) ?? true
        supportUpdates = try values.decodeIfPresent(Bool.self, forKey: .supportUpdates) ?? true
    }

    subscript(key: NotificationPreferenceKey) -> Bool {
        get {
            switch key {
            case .pushEnabled: pushEnabled
            case .friendsGoing: friendsGoing
            case .friendsInterested: friendsInterested
            case .friendRequests: friendRequests
            case .friendRequestAccepted: friendRequestAccepted
            case .partnerRequests: partnerRequests
            case .partnerRequestAccepted: partnerRequestAccepted
            case .partnerRsvps: partnerRsvps
            case .goingReminders: goingReminders
            case .interestedReminders: interestedReminders
            case .eventChanges: eventChanges
            case .supportUpdates: supportUpdates
            }
        }
        set {
            switch key {
            case .pushEnabled: pushEnabled = newValue
            case .friendsGoing: friendsGoing = newValue
            case .friendsInterested: friendsInterested = newValue
            case .friendRequests: friendRequests = newValue
            case .friendRequestAccepted: friendRequestAccepted = newValue
            case .partnerRequests: partnerRequests = newValue
            case .partnerRequestAccepted: partnerRequestAccepted = newValue
            case .partnerRsvps: partnerRsvps = newValue
            case .goingReminders: goingReminders = newValue
            case .interestedReminders: interestedReminders = newValue
            case .eventChanges: eventChanges = newValue
            case .supportUpdates: supportUpdates = newValue
            }
        }
    }
}

struct MobileNotificationSettingsResponse: Decodable {
    let preferences: MobileNotificationPreferences
}

struct MobileMutedPerson: Decodable, Identifiable {
    let id: String
    let name: String
    let username: String
    let avatarImageUrl: URL?
}

struct MobileMutedPeopleResponse: Decodable {
    let users: [MobileMutedPerson]
}

@MainActor
private final class NotificationSettingsViewModel: ObservableObject {
    @Published var preferences: MobileNotificationPreferences?
    @Published var isSaving = false
    @Published var isLoading = true
    @Published var errorMessage: String?
    private var loadToken = UUID()

    func load(using apiClient: APIClient) async {
        guard !isSaving else { return }
        let token = UUID()
        loadToken = token
        isLoading = preferences == nil
        defer { if loadToken == token { isLoading = false } }
        do {
            let response = try await apiClient.send(APIClient.mobileNotificationSettings())
            guard !Task.isCancelled, loadToken == token else { return }
            preferences = response.preferences
        } catch {
            guard !Task.isCancelled, loadToken == token else { return }
            errorMessage = "Your notification settings couldn’t be loaded. Please try again."
        }
    }

    func update(_ key: NotificationPreferenceKey, enabled: Bool, using apiClient: APIClient) async {
        guard !isSaving, let previous = preferences else { return }
        loadToken = UUID()
        isLoading = false
        isSaving = true
        defer { isSaving = false }
        var updated = previous
        updated[key] = enabled
        preferences = updated
        do {
            let response = try await apiClient.send(APIClient.updateMobileNotificationSettings(key: key, enabled: enabled))
            preferences = response.preferences
        } catch {
            preferences = previous
            errorMessage = "That change couldn’t be saved. Your previous setting has been restored."
        }
    }
}

struct NotificationSettingsView: View {
    @Environment(\.apiClient) private var apiClient
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var viewModel = NotificationSettingsViewModel()
    @State private var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @State private var hasLoadedAuthorization = false

    var body: some View {
        Group {
            if viewModel.preferences == nil && viewModel.isLoading {
                NativeLoadingView()
            } else {
                Form {
                    if let preferences = viewModel.preferences {
                        Section {
                            preferenceToggle(.pushEnabled)
                            if viewModel.isSaving {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text("Saving…").foregroundStyle(.secondary)
                                }
                            }
                        } footer: {
                            Text("Applies to all your devices.")
                        }
                        Section("On This iPhone") {
                            if hasLoadedAuthorization {
                                Text(authorizationStatus == .denied ? "Notifications are off." :
                                    authorizationStatus == .notDetermined ? "Notifications aren’t enabled yet." : "Notifications are allowed.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                if authorizationStatus == .notDetermined {
                                    Button("Enable Notifications") { Task { await requestPermission() } }
                                } else {
                                    Button("Open iPhone Settings") {
                                        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                                        UIApplication.shared.open(url)
                                    }
                                }
                            } else {
                                ProgressView()
                            }
                        }
                        Section("Event Reminders") {
                            preferenceToggle(.goingReminders)
                            preferenceToggle(.interestedReminders)
                            DisclosureGroup("When reminders arrive") {
                                Text("Events starting at 5 PM or later: 1 PM that day. Earlier events: 8 PM the night before. Times follow the event’s time zone.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .disabled(!preferences.pushEnabled)
                        Section("Friends") {
                            ForEach([NotificationPreferenceKey.friendsGoing, .friendsInterested, .friendRequests, .friendRequestAccepted]) {
                                preferenceToggle($0)
                            }
                        }
                        .disabled(!preferences.pushEnabled)
                        Section("Partner") {
                            ForEach([NotificationPreferenceKey.partnerRequests, .partnerRequestAccepted, .partnerRsvps]) {
                                preferenceToggle($0)
                            }
                        }
                        .disabled(!preferences.pushEnabled)
                        Section {
                            NavigationLink {
                                MutedPeopleView()
                            } label: {
                                Text("Muted People")
                            }
                        }
                        Section {
                            forActivityOnly(.eventChanges)
                            forActivityOnly(.supportUpdates)
                        } header: {
                            Text("Activity Only")
                        } footer: {
                            Text("These appear in Activity, without push alerts.")
                        }
                    } else {
                        Button("Try Again") { Task { await viewModel.load(using: apiClient) } }
                    }
                }
            }
        }
        .modifier(ProfileSettingsPageChrome(title: "Notification Settings"))
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            async let settings: Void = viewModel.load(using: apiClient)
            await loadAuthorization()
            await settings
        }
        .appAlert("Notification Settings", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(viewModel.errorMessage ?? "Please try again.") }
    }

    private func preferenceToggle(_ key: NotificationPreferenceKey) -> some View {
        Toggle(isOn: Binding(
            get: { viewModel.preferences?[key] ?? true },
            set: { enabled in Task { await viewModel.update(key, enabled: enabled, using: apiClient) } }
        )) {
            VStack(alignment: .leading, spacing: 4) {
                Text(key.title)
                if let detail = key.detail {
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .tint(AppTheme.accentBlue)
        .disabled(viewModel.isSaving)
    }

    private func forActivityOnly(_ key: NotificationPreferenceKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(key.title)
            if let detail = key.detail {
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @MainActor private func loadAuthorization() async {
        authorizationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        hasLoadedAuthorization = true
    }

    @MainActor private func requestPermission() async {
        do {
            let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
            if allowed { UIApplication.shared.registerForRemoteNotifications() }
            await loadAuthorization()
        } catch {
            viewModel.errorMessage = "Notification permission couldn’t be requested. Please try again."
        }
    }
}

private struct MutedPeopleView: View {
    @Environment(\.apiClient) private var apiClient
    @Environment(\.scenePhase) private var scenePhase
    @State private var users: [MobileMutedPerson] = []
    @State private var hasLoaded = false
    @State private var isLoading = true
    @State private var unmutingID: String?
    @State private var errorMessage: String?
    @State private var loadToken = UUID()

    var body: some View {
        Group {
            if isLoading && !hasLoaded {
                NativeLoadingView()
            } else {
                Form {
                    Section {
                        Text("No RSVP alerts from these people. You’ll still see their activity.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Section {
                        if users.isEmpty && hasLoaded {
                            Text("No muted people").foregroundStyle(.secondary)
                        } else if !hasLoaded {
                            Button("Try Again") { Task { await load() } }
                        }
                        ForEach(users) { user in
                            HStack(spacing: 12) {
                                UserAvatarView(imageURL: user.avatarImageUrl, name: user.name, size: 40, identityKey: user.id)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(user.name)
                                    Text("@\(user.username)").font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(unmutingID == user.id ? "Unmuting…" : "Unmute") {
                                    Task { await unmute(user) }
                                }
                                .buttonStyle(.borderless)
                                .disabled(unmutingID != nil)
                            }
                        }
                    }
                }
            }
        }
        .modifier(ProfileSettingsPageChrome(title: "Muted People"))
        .task(id: scenePhase) { if scenePhase == .active { await load() } }
        .refreshable { await load() }
        .appAlert("Muted People", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(errorMessage ?? "Please try again.") }
    }

    @MainActor private func load() async {
        guard unmutingID == nil else { return }
        let token = UUID()
        loadToken = token
        isLoading = true
        defer { isLoading = false }
        do {
            let response = try await apiClient.send(APIClient.mobileMutedPeople())
            guard !Task.isCancelled, unmutingID == nil, loadToken == token else { return }
            users = response.users
            hasLoaded = true
        } catch {
            if !Task.isCancelled { errorMessage = "Muted people couldn’t be loaded. Please try again." }
        }
    }

    @MainActor private func unmute(_ user: MobileMutedPerson) async {
        guard unmutingID == nil else { return }
        unmutingID = user.id
        loadToken = UUID()
        defer { unmutingID = nil }
        do {
            _ = try await apiClient.send(APIClient.setMobileFriendNotificationsMuted(friendUserID: user.id, muted: false))
            users.removeAll { $0.id == user.id }
        } catch {
            errorMessage = "That person couldn’t be unmuted. Please try again."
        }
    }
}

struct ProfileSettingsPageChrome: ViewModifier {
    let title: String
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .contentMargins(.bottom, 24, for: .scrollContent)
            .background(Color.black.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden()
            .background(SwipeBackEnabler())
            .safeAreaInset(edge: .top) {
                ZStack {
                    Text(title).font(.system(size: 17, weight: .semibold))
                    HStack {
                        FloatingGlassIconButton(systemImage: "chevron.left") { dismiss() }
                        Spacer()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.black)
            }
    }
}
