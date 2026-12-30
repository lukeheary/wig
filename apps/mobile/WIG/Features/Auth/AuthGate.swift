import ClerkKit
import SwiftUI

private enum OnboardingInputField: Hashable {
    case firstName
    case lastName
    case username
}

enum MobileProfileFormMode {
    case onboarding
    case editing

    var title: String {
        switch self {
        case .onboarding: "Complete Your Profile"
        case .editing: "Edit Profile"
        }
    }
}

struct AuthGate: View {
    let onReady: () -> Void

    @Environment(Clerk.self) private var clerk
    @Environment(\.apiClient) private var apiClient
    @EnvironmentObject private var appSession: AppSession
    @StateObject private var viewModel = MobileAuthGateViewModel()

    var body: some View {
        Group {
            if requiresOnboardingGate, viewModel.isResolving {
                LaunchLoadingView()
                    .background(AppTheme.background.ignoresSafeArea())
            } else if requiresOnboardingGate,
               case .failed(let message) = viewModel.state
            {
                MobileOnboardingGateErrorView(message: message) {
                    Task {
                        await viewModel.load(using: apiClient)
                    }
                }
            } else if requiresOnboardingGate,
                      case .loaded(let onboardingState) = viewModel.state,
                      onboardingState.isOnboarding
            {
                MobileOnboardingView(initialState: onboardingState) {
                    ProfileViewModel.invalidateCache()
                    UserProfileViewModel.invalidateAllCaches()
                    viewModel.markCompleted()
                }
            } else {
                MainTabView()
            }
        }
        .task(id: gateTaskID) {
            let restoredCompletion = viewModel.restoreCompletion(for: onboardingCacheIdentity)
            if !requiresOnboardingGate || restoredCompletion {
                onReady()
            }

            async let homePreload: Void = preloadHome()

            if requiresOnboardingGate {
                await viewModel.load(using: apiClient)
            }

            guard !Task.isCancelled else { return }
            await Task.yield()
            onReady()

            await homePreload
        }
        .onChange(of: requiresOnboardingGate) { _, requiresOnboardingGate in
            if !requiresOnboardingGate {
                viewModel.reset()
            }
        }
        .onChange(of: clerk.user?.id) { previousUserID, userID in
            guard previousUserID != userID else {
                return
            }

            appSession.selectedCityContext = nil
            appSession.resetPartner()
            ProfileViewModel.invalidateCache()
            UserProfileViewModel.invalidateAllCaches()
        }
    }

    private var requiresOnboardingGate: Bool {
        !appSession.isAuthBypassed && clerk.user != nil
    }

    private var gateTaskID: String {
        "\(clerk.user?.id ?? "guest")-\(appSession.isAuthBypassed)"
    }

    private var onboardingCacheIdentity: String? {
        guard requiresOnboardingGate, let userID = clerk.user?.id else { return nil }
        return [
            AppConfig.shared.apiBaseURL.absoluteString,
            AppConfig.shared.clerkPublishableKey,
            userID,
        ].joined(separator: "|")
    }

    private var eventFeedCacheIdentity: String {
        appSession.isAuthBypassed ? "bypass" : clerk.user?.id ?? "guest"
    }

    private func preloadHome() async {
        await EventFeedViewModel.preload(
            using: apiClient,
            cacheIdentity: eventFeedCacheIdentity
        )
        guard !Task.isCancelled else { return }

        // Warm visible artwork as soon as the feed arrives, independently of
        // onboarding revalidation and without holding the launch screen open.
        async let artwork: Void = EventFeedViewModel.prefetchInitialArtwork(
            cacheIdentity: eventFeedCacheIdentity
        )
        async let recentActivity: Void = preloadRecentActivity()
        _ = await (artwork, recentActivity)
    }

    private func preloadRecentActivity() async {
        guard clerk.user != nil || appSession.isAuthBypassed else {
            return
        }

        await HomeRecentActivityViewModel.preload(
            using: apiClient,
            cacheIdentity: eventFeedCacheIdentity
        )
    }
}

private struct DeleteAccountVerificationSheet: View {
    @Environment(Clerk.self) private var clerk
    @Environment(\.apiClient) private var apiClient
    @Environment(\.dismiss) private var dismiss
    @State private var confirmationText = ""
    @State private var isDeleting = false
    @State private var errorMessage: String?
    @FocusState private var isConfirmationFocused: Bool

    private var isConfirmed: Bool {
        confirmationText == "DELETE"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.red)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("This is permanent")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)

                        Text("Your profile, personal information, RSVPs, friendships, follows, notifications, and content you created will be permanently deleted. You will not be able to recover this account.")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.62))
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Type DELETE to confirm")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.78))

                        TextField("DELETE", text: $confirmationText)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 16)
                            .frame(height: 50)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color.white.opacity(0.07))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                            )
                            .focused($isConfirmationFocused)
                            .disabled(isDeleting)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.red.opacity(0.92))
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        Task {
                            await deleteAccount()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if isDeleting {
                                ProgressView()
                                    .tint(.white)
                            }

                            Text(isDeleting ? "Deleting Account…" : "Permanently Delete Account")
                                .font(.system(size: 15, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.red)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!isConfirmed || isDeleting)
                    .opacity(isConfirmed && !isDeleting ? 1 : 0.34)
                }
                .padding(24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("Delete Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetActionButton(kind: .cancel) {
                        dismiss()
                    }
                    .foregroundStyle(.white)
                    .disabled(isDeleting)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDragIndicator(.visible)
        .presentationDetents([.large])
        .interactiveDismissDisabled(isDeleting)
        .task {
            await Task.yield()
            isConfirmationFocused = true
        }
    }

    @MainActor
    private func deleteAccount() async {
        guard isConfirmed, !isDeleting else {
            return
        }

        guard let user = clerk.user else {
            errorMessage = "We couldn't verify your signed-in account. Please close this screen and try again."
            return
        }

        isConfirmationFocused = false
        isDeleting = true
        errorMessage = nil

        do {
            _ = try await apiClient.send(APIClient.mobileDeleteAccount())
            try await user.delete()
            ProfileViewModel.invalidateCache()
            UserProfileViewModel.invalidateAllCaches()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            isDeleting = false
        }
    }
}

@MainActor
private final class MobileAuthGateViewModel: ObservableObject {
    enum State {
        case idle
        case loading
        case loaded(MobileOnboardingState)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    private var completionCacheKey: String?
    private var hasConfirmedCompletion = false
    private var loadGeneration = UUID()

    var isResolving: Bool {
        switch state {
        case .idle, .loading: true
        case .loaded, .failed: false
        }
    }

    // Cache only the routing decision, scoped to the user and backend. API requests
    // still authenticate normally, and every launch revalidates with the server.
    @discardableResult
    func restoreCompletion(for identity: String?) -> Bool {
        loadGeneration = UUID()
        completionCacheKey = identity.map { "wig.onboarding-completed.v1.\($0)" }
        hasConfirmedCompletion = completionCacheKey.map {
            UserDefaults.standard.bool(forKey: $0)
        } ?? false
        if hasConfirmedCompletion {
            state = .loaded(Self.completedState)
        } else {
            state = .idle
        }
        return hasConfirmedCompletion
    }

    func load(using apiClient: APIClient) async {
        if case .loading = state { return }
        let generation = loadGeneration
        if !hasConfirmedCompletion { state = .loading }

        do {
            let response = try await apiClient.send(APIClient.mobileOnboardingState())
            guard !Task.isCancelled, generation == loadGeneration else { return }
            hasConfirmedCompletion = !response.isOnboarding
            if let completionCacheKey {
                UserDefaults.standard.set(hasConfirmedCompletion, forKey: completionCacheKey)
            }
            state = .loaded(response)
        } catch {
            guard !Task.isCancelled, generation == loadGeneration else { return }
            // A failed refresh must not block a previously confirmed account.
            if !hasConfirmedCompletion { state = .failed(error.localizedDescription) }
        }
    }

    func markCompleted() {
        hasConfirmedCompletion = true
        if let completionCacheKey {
            UserDefaults.standard.set(true, forKey: completionCacheKey)
        }
        state = .loaded(Self.completedState)
    }

    private static var completedState: MobileOnboardingState {
        MobileOnboardingState(
            isOnboarding: false,
            firstName: "",
            lastName: "",
            username: "",
            city: "",
            state: "",
            gender: nil,
            dateOfBirth: nil,
            avatarImageURL: nil,
            debug: nil
        )
    }

    func reset() {
        loadGeneration = UUID()
        completionCacheKey = nil
        hasConfirmedCompletion = false
        state = .idle
    }
}

private struct MobileOnboardingGateErrorView: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text("Couldn't Load Account")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(.white)

            Text(message)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.64))
                .multilineTextAlignment(.center)

            Button(action: onRetry) {
                Text("Try Again")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 140, height: 50)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.background)
    }
}

struct MobileOnboardingView: View {
    let initialState: MobileOnboardingState
    let mode: MobileProfileFormMode
    let avatarEditor: AnyView?
    let onComplete: () -> Void

    @Environment(\.apiClient) private var apiClient
    @Environment(Clerk.self) private var clerk
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel: MobileOnboardingViewModel
    @State private var firstName: String
    @State private var lastName: String
    @State private var username: String
    @State private var city: String
    @State private var state: String
    @State private var selectedMetroArea: MobileMetroAreaOption?
    @State private var didCheckMetroArea = false
    @State private var gender: UserGender?
    @State private var dateOfBirth: Date?
    @State private var birthdayPickerDate: Date
    @State private var didSelectBirthday: Bool
    @State private var didValidateUsername = false
    @State private var errorMessage: String?
    @State private var isCitySearchPresented = false
    @State private var isBirthdayPickerPresented = false
    @State private var isEmailEditorPresented = false
    @State private var isDeleteAccountWarningPresented = false
    @State private var isDeleteAccountVerificationPresented = false
    @State private var headerOpacity: CGFloat = 1
    @State private var analyticsStartDate: Date?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var focusedInput: OnboardingInputField?

    private var normalizedUsername: String {
        username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var usernameValidationMessage: String? {
        didValidateUsername && !Self.isValidUsername(normalizedUsername)
            ? "Use 3–20 characters: letters, numbers, and underscores."
            : nil
    }

    private var canSubmit: Bool {
        !firstName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !lastName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            (mode == .editing ? Self.isValidUsername(normalizedUsername) : !normalizedUsername.isEmpty) &&
            !city.isEmpty &&
            state.count == 2 &&
            gender != nil &&
            dateOfBirth != nil &&
            !isUnderMinimumAge &&
            !viewModel.isSubmitting &&
            (mode != .editing || hasProfileChanges) &&
            (mode == .editing || selectedMetroArea != nil)
    }

    private var isUnderMinimumAge: Bool {
        dateOfBirth.map { $0 > Self.maximumDateOfBirth } ?? false
    }

    private var hasProfileChanges: Bool {
        firstName.trimmingCharacters(in: .whitespacesAndNewlines) != initialState.firstName.trimmingCharacters(in: .whitespacesAndNewlines) ||
            lastName.trimmingCharacters(in: .whitespacesAndNewlines) != initialState.lastName.trimmingCharacters(in: .whitespacesAndNewlines) ||
            normalizedUsername != initialState.username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ||
            city != initialState.city ||
            state != initialState.state ||
            gender != initialState.gender ||
            dateOfBirth.map { Self.serverDateFormatter.string(from: $0) } != initialState.dateOfBirth
    }

    init(
        initialState: MobileOnboardingState,
        mode: MobileProfileFormMode = .onboarding,
        avatarEditor: AnyView? = nil,
        onComplete: @escaping () -> Void
    ) {
        self.initialState = initialState
        self.mode = mode
        self.avatarEditor = avatarEditor
        self.onComplete = onComplete

        let initialDate = Self.date(from: initialState.dateOfBirth)
        _viewModel = StateObject(wrappedValue: MobileOnboardingViewModel())
        _firstName = State(initialValue: initialState.firstName)
        _lastName = State(initialValue: initialState.lastName)
        _username = State(initialValue: initialState.username)
        _city = State(initialValue: initialState.city)
        _state = State(initialValue: initialState.state)
        _selectedMetroArea = State(initialValue: nil)
        _gender = State(initialValue: initialState.gender)
        _dateOfBirth = State(initialValue: initialDate)
        _birthdayPickerDate = State(initialValue: initialDate ?? Self.defaultDateOfBirth)
        _didSelectBirthday = State(initialValue: initialDate != nil)
    }

    var body: some View {
        Group {
            if mode == .editing {
                editProfileForm
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: AppFormStyle.fieldSpacing) {
                        profileFields
                        if !city.isEmpty { locationSection }
                        submitButton
                        if let errorMessage {
                            Text(errorMessage)
                                .font(AppFormStyle.helperFont)
                                .foregroundStyle(.red)
                        }
                        signOutButton
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 24)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .scrollIndicators(.hidden)
        .modifier(ScrollableHeaderFadeTrackingModifier(opacity: $headerOpacity))
        .background(profilePageBackground.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            guard mode == .onboarding, analyticsStartDate == nil else { return }
            analyticsStartDate = .now
            logSignUpIfNeeded()
            AppAnalytics.log(.onboardingStart)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            profileNavigationBar
                .padding(.vertical, 8)
                .background(profilePageBackground)
        }
        .sheet(isPresented: $isCitySearchPresented) {
            GooglePlaceSearchSheet(
                title: "Search Cities",
                placeholder: "Search for your city",
                emptyPrompt: "Search for the city where you live.",
                iconSystemName: "mappin.and.ellipse",
                searchType: .cities
            ) { detail in
                let resolvedCity = detail.city.trimmingCharacters(in: .whitespacesAndNewlines)
                city = resolvedCity.isEmpty ? detail.name : resolvedCity
                state = detail.state.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                selectedMetroArea = nil
                didCheckMetroArea = false
                if let latitude = detail.latitude, let longitude = detail.longitude {
                    Task {
                        await loadMetroAreas(latitude: latitude, longitude: longitude)
                    }
                } else {
                    Task { await loadMetroAreas() }
                }
            }
        }
        .sheet(isPresented: $isBirthdayPickerPresented) {
            birthdayPickerSheet
        }
        .sheet(isPresented: $isEmailEditorPresented) {
            ProfileEmailEditorView()
        }
        .appAlert("Delete your account?", isPresented: $isDeleteAccountWarningPresented) {
            Button("Cancel", role: .cancel) {}
            Button("Continue", role: .destructive) {
                isDeleteAccountVerificationPresented = true
            }
        } message: {
            Text("This permanently deletes your profile, RSVPs, friendships, follows, notifications, and content you created. This cannot be undone.")
        }
        .tint(AppFormStyle.accent)
        .sheet(isPresented: $isDeleteAccountVerificationPresented) {
            DeleteAccountVerificationSheet()
        }
    }

    private var profilePageBackground: Color {
        .black
    }

    private var profileFields: some View {
        VStack(alignment: .leading, spacing: AppFormStyle.fieldSpacing) {
            if mode == .editing, let avatarEditor {
                avatarEditor
                    .frame(maxWidth: .infinity, alignment: .center)
                profileNameFields
            } else if dynamicTypeSize.isAccessibilitySize {
                profileNameFields
            } else {
                HStack(alignment: .top, spacing: 12) { profileNameFields }
            }
            AppFormField(title: "Username", helper: usernameValidationMessage) {
                profileTextInput("Username", text: $username, field: .username,
                                 contentType: .username, capitalization: .never, keyboardType: .asciiCapable)
            }
            profileSelectionField("City", value: city.isEmpty ? "Select city" : "\(city), \(state)") {
                focusedInput = nil
                isCitySearchPresented = true
            }
            if dynamicTypeSize.isAccessibilitySize {
                profileGenderAndBirthdayFields
            } else {
                HStack(alignment: .top, spacing: 12) { profileGenderAndBirthdayFields }
            }
        }
    }

    @ViewBuilder
    private var profileGenderAndBirthdayFields: some View {
        AppFormField(title: "Gender") { profileGenderPicker }
        profileSelectionField(
            "Birthday",
            value: dateOfBirth?.formatted(.dateTime.month(.abbreviated).day().year()) ?? "Select birthday",
            helper: isUnderMinimumAge ? "You must be at least 13 years old to use WIG." : nil
        ) {
            focusedInput = nil
            birthdayPickerDate = dateOfBirth ?? Self.defaultDateOfBirth
            didSelectBirthday = dateOfBirth != nil
            isBirthdayPickerPresented = true
        }
    }

    @ViewBuilder
    private var profileNameFields: some View {
        AppFormField(title: "First name") {
            profileTextInput("First name", text: $firstName, field: .firstName, contentType: .givenName)
        }
        AppFormField(title: "Last name") {
            profileTextInput("Last name", text: $lastName, field: .lastName, contentType: .familyName)
        }
    }

    private func profileSelectionField(
        _ title: String,
        value: String,
        helper: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        AppFormField(title: title, helper: helper) {
            Button(action: action) {
                HStack {
                    Text(value)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(value)
        }
    }

    private var profileGenderPicker: some View {
        Menu {
            Picker("Gender", selection: $gender) {
                Text("Select").tag(nil as UserGender?)
                ForEach(UserGender.allCases, id: \.self) { option in
                    Text(option.onboardingLabel).tag(Optional(option))
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(gender?.onboardingLabel ?? "Select")
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Gender")
        .accessibilityValue(gender?.onboardingLabel ?? "Select")
        .tint(.primary)
        .onChange(of: gender) { _, _ in focusedInput = nil }
    }

    private var editProfileForm: some View {
        ScrollView {
            VStack(spacing: AppFormStyle.fieldSpacing) {
                profileFields

                profileSelectionField(
                    "Email",
                    value: clerk.user?.primaryEmailAddress?.emailAddress ?? "Add email address",
                    helper: "Used to sign in and receive account emails."
                ) {
                    focusedInput = nil
                    isEmailEditorPresented = true
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(AppFormStyle.helperFont)
                        .foregroundStyle(.red)
                        .accessibilityLabel("Error: \(errorMessage)")
                }

                AppFormSection(title: "", footer: "Permanently removes your account and all associated data. This action cannot be reversed.") {
                    Button(role: .destructive) {
                        focusedInput = nil
                        isDeleteAccountWarningPresented = true
                    } label: {
                        AppFormRow(title: "") {
                            Text("Delete Account")
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red)
                    .accessibilityHint("Begins the permanent account deletion process")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func profileTextInput(
        _ label: String,
        text: Binding<String>,
        field: OnboardingInputField,
        contentType: UITextContentType? = nil,
        capitalization: TextInputAutocapitalization = .words,
        keyboardType: UIKeyboardType = .default
    ) -> some View {
        TextField("Required", text: text)
            .textContentType(contentType)
            .textInputAutocapitalization(capitalization)
            .autocorrectionDisabled()
            .keyboardType(keyboardType)
            .focused($focusedInput, equals: field)
            .accessibilityLabel(label)
            .onChange(of: text.wrappedValue) { _, value in
                if field == .username, value != value.lowercased() {
                    text.wrappedValue = value.lowercased()
                }
            }
    }

    private var profileNavigationBar: some View {
        ZStack {
            Text(mode.title)
                .font(AppFormStyle.navigationTitleFont)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 56)
                .accessibilityAddTraits(.isHeader)
                .opacity(headerOpacity)
                .frame(minHeight: 46)
                .allowsHitTesting(false)

            HStack {
                if mode == .editing {
                    FloatingGlassIconButton(systemImage: "chevron.left") { dismiss() }
                        .accessibilityLabel("Back")
                }
                Spacer()
                if mode == .editing {
                    SheetActionButton(kind: .confirm, presentation: .header) {
                        focusedInput = nil
                        submit()
                    }
                    .disabled(!canSubmit)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 0)
    }

    private var locationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Choose a location")
                .font(AppFormStyle.labelFont)
                .foregroundStyle(.secondary)

            if viewModel.isLoadingMetroAreas {
                HStack(spacing: 10) {
                    ProgressView().tint(.white)
                    Text("Checking availability near you…")
                }
                .font(AppFormStyle.helperFont)
                .foregroundStyle(.secondary)
                .frame(height: 44)
            } else {
                if didCheckMetroArea {
                    Text(locationAvailabilityMessage)
                        .font(AppFormStyle.helperFont)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                ForEach(viewModel.metroAreas) { metroArea in
                    Button {
                        selectedMetroArea = metroArea
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: selectedMetroArea?.id == metroArea.id ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(selectedMetroArea?.id == metroArea.id ? AppTheme.accentBlue : .white.opacity(0.34))

                            Text("\(metroArea.name), \(metroArea.state)")
                                .font(AppFormStyle.inputFont)
                                .foregroundStyle(.primary)

                            Spacer()
                        }
                        .appFormInput()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var locationAvailabilityMessage: String {
        if let selectedMetroArea,
           viewModel.matchedMetroArea?.id == selectedMetroArea.id {
            return "You're in the \(selectedMetroArea.name) area."
        }
        return "WIG isn't available near \(city) yet. We'll let you know when WIG comes to your area. Choose a location to explore for now."
    }

    private func loadMetroAreas(latitude: Double? = nil, longitude: Double? = nil) async {
        do {
            let response = try await viewModel.loadMetroAreas(
                latitude: latitude,
                longitude: longitude,
                using: apiClient
            )
            selectedMetroArea = response.matchedMetroArea
            didCheckMetroArea = true
        } catch {
            errorMessage = error.localizedDescription
            didCheckMetroArea = true
        }
    }

    private var birthdayPickerSheet: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("Birthday")
                    .font(AppFormStyle.navigationTitleFont)
                    .foregroundStyle(.white)

                HStack {
                    Spacer()

                    SheetActionButton(kind: .confirm, title: "Done", presentation: .header) {
                        dateOfBirth = birthdayPickerDate
                        isBirthdayPickerPresented = false
                    }
                    .disabled(!didSelectBirthday)
                }
            }
            .padding(.horizontal, 16)

            Spacer(minLength: 10)

            DatePicker(
                "Date of birth",
                selection: $birthdayPickerDate,
                in: Self.minimumDateOfBirth...Date.now,
                displayedComponents: .date
            )
            .datePickerStyle(.wheel)
            .labelsHidden()
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 28)
            .onChange(of: birthdayPickerDate) { _, _ in
                guard isBirthdayPickerPresented else {
                    return
                }

                didSelectBirthday = true
            }

            Spacer(minLength: 14)
        }
        .padding(.top, 16)
        .padding(.bottom, 10)
        .presentationDetents([.height(330)])
        .presentationDragIndicator(.visible)
        .presentationBackground(.clear)
        .preferredColorScheme(.dark)
    }

    private var submitButton: some View {
        Button {
            submit()
        } label: {
            HStack(spacing: 10) {
                if viewModel.isSubmitting {
                    ProgressView()
                        .tint(.black)
                }

                Text("Continue")
                    .font(.body.weight(.semibold))
            }
            .foregroundStyle(canSubmit ? Color.black : Color.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .frame(minHeight: 48)
            .background(
                RoundedRectangle(cornerRadius: AppFormStyle.cornerRadius, style: .continuous)
                    .fill(canSubmit ? AppFormStyle.accent : AppFormStyle.inputBackground)
            )
        }
        .buttonStyle(.plain)
        .disabled(!canSubmit)
        .padding(.top, 2)
    }

    private var signOutButton: some View {
        Button {
            Task {
                try? await clerk.auth.signOut(sessionId: clerk.session?.id)
            }
        } label: {
            Text("Sign out")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.50))
                .frame(maxWidth: .infinity)
                .frame(height: 38)
        }
        .buttonStyle(.plain)
    }

    private func submit() {
        let normalizedFirstName = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedLastName = lastName.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !normalizedFirstName.isEmpty, !normalizedLastName.isEmpty else {
            errorMessage = "Please enter your first and last name."
            return
        }

        guard Self.isValidUsername(normalizedUsername) else {
            if mode == .onboarding {
                didValidateUsername = true
                errorMessage = nil
                focusedInput = .username
            } else {
                errorMessage = "Username must be 3-20 characters and use only letters, numbers, or underscores."
            }
            return
        }

        guard let gender else {
            errorMessage = "Please select your gender."
            return
        }

        let normalizedCity = city.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedState = state.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        guard !normalizedCity.isEmpty, normalizedState.count == 2 else {
            errorMessage = "Please select your city."
            return
        }

        guard let dateOfBirth else {
            errorMessage = "Please select your birthday."
            return
        }

        guard dateOfBirth <= Self.maximumDateOfBirth else {
            errorMessage = "You must be at least 13 years old to use WIG."
            return
        }

        let formattedDateOfBirth = Self.serverDateFormatter.string(from: dateOfBirth)
        errorMessage = nil

        Task {
            do {
                guard mode == .editing || selectedMetroArea != nil else {
                    errorMessage = "Please choose a location."
                    return
                }
                _ = try await viewModel.save(
                    mode: mode,
                    firstName: normalizedFirstName,
                    lastName: normalizedLastName,
                    username: normalizedUsername,
                    city: normalizedCity,
                    state: normalizedState,
                    metroAreaID: selectedMetroArea?.id,
                    gender: gender,
                    dateOfBirth: formattedDateOfBirth,
                    using: apiClient
                )
                if mode == .onboarding {
                    let duration = Date.now.timeIntervalSince(analyticsStartDate ?? .now)
                    AppAnalytics.log(.onboardingComplete, [
                        "duration_bucket": Self.durationBucket(duration),
                        "avatar_added": initialState.avatarImageURL != nil,
                    ])
                }
                onComplete()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private static func isValidUsername(_ value: String) -> Bool {
        value.range(of: #"^[a-zA-Z0-9_]{3,20}$"#, options: .regularExpression) != nil
    }

    private static func durationBucket(_ seconds: TimeInterval) -> String {
        switch seconds {
        case ..<60: "under_1_min"
        case ..<180: "1_3_min"
        case ..<600: "3_10_min"
        default: "10_plus_min"
        }
    }

    private func logSignUpIfNeeded() {
        guard AppAnalytics.isConfigured, let userID = clerk.user?.id else { return }
        let key = "wig.analytics.signup-logged-user-ids"
        var loggedUserIDs = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        guard loggedUserIDs.insert(userID).inserted else { return }
        UserDefaults.standard.set(Array(loggedUserIDs), forKey: key)
        AppAnalytics.log(.signUp, ["method": "clerk"])
    }

    private static func date(from value: String?) -> Date? {
        guard let value else {
            return nil
        }

        return serverDateFormatter.date(from: value)
    }

    private static let serverDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        // A birthday is a calendar date, not a UTC instant. Parsing at UTC midnight
        // displays the previous day in time zones west of Greenwich.
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let defaultDateOfBirth: Date = {
        Calendar(identifier: .gregorian).date(byAdding: .year, value: -24, to: .now) ?? .now
    }()

    private static var maximumDateOfBirth: Date {
        Calendar(identifier: .gregorian).date(
            byAdding: .year,
            value: -13,
            to: .now
        ) ?? .now
    }

    private static let minimumDateOfBirth: Date = {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: 1900, month: 1, day: 1)) ?? .distantPast
    }()
}

@MainActor
private final class MobileOnboardingViewModel: ObservableObject {
    @Published private(set) var isSubmitting = false
    @Published private(set) var isLoadingMetroAreas = false
    @Published private(set) var metroAreas: [MobileMetroAreaOption] = []
    @Published private(set) var matchedMetroArea: MobileMetroAreaOption?

    func loadMetroAreas(
        latitude: Double? = nil,
        longitude: Double? = nil,
        using apiClient: APIClient
    ) async throws -> MobileMetroAreasResponse {
        isLoadingMetroAreas = true
        defer { isLoadingMetroAreas = false }
        let response = try await apiClient.send(
            APIClient.mobileMetroAreas(latitude: latitude, longitude: longitude)
        )
        metroAreas = response.metroAreas
        matchedMetroArea = response.matchedMetroArea
        return response
    }

    func save(
        mode: MobileProfileFormMode,
        firstName: String,
        lastName: String,
        username: String,
        city: String,
        state: String,
        metroAreaID: UUID?,
        gender: UserGender,
        dateOfBirth: String,
        using apiClient: APIClient
    ) async throws -> MobileOnboardingState {
        guard !isSubmitting else {
            throw APIClient.APIError.invalidResponse
        }

        isSubmitting = true
        defer { isSubmitting = false }

        let endpoint: APIClient.Endpoint<MobileOnboardingState>
        switch mode {
        case .onboarding:
            guard let metroAreaID else {
                throw APIClient.APIError.invalidResponse
            }
            endpoint = try APIClient.completeMobileOnboarding(
                firstName: firstName,
                lastName: lastName,
                username: username,
                city: city,
                state: state,
                metroAreaID: metroAreaID,
                gender: gender,
                dateOfBirth: dateOfBirth
            )
        case .editing:
            endpoint = try APIClient.updateMobileProfile(
                firstName: firstName,
                lastName: lastName,
                username: username,
                city: city,
                state: state,
                gender: gender,
                dateOfBirth: dateOfBirth
            )
        }
        return try await apiClient.send(endpoint)
    }
}

private extension UserGender {
    var onboardingLabel: String {
        switch self {
        case .male:
            return "Male"
        case .female:
            return "Female"
        case .other:
            return "Other"
        }
    }
}

private extension View {
    @ViewBuilder
    func profileFormLiquidGlass<S: InsettableShape>(in shape: S) -> some View {
        if #available(iOS 26.1, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else if #available(iOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.white.opacity(0.08), in: shape)
                .background(.ultraThinMaterial, in: shape)
        }
    }
}
