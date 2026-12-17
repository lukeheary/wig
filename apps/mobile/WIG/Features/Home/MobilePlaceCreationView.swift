import PhotosUI
import SwiftUI
import UIKit

struct MobilePlaceCreationView: View {
    enum Mode {
        case create(PlaceListItem.PlaceType)
        case edit(PlaceDetail)
    }

    @Environment(\.apiClient) private var apiClient
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = MobilePlaceCreationViewModel()

    private let mode: Mode
    private let onCompleted: (() -> Void)?
    private let onDeleted: (() -> Void)?

    @State private var selectedLogoImageItem: PhotosPickerItem?
    @State private var selectedLogoImage: UIImage?
    @State private var didRemoveExistingLogo = false
    @State private var selectedGooglePlaceName: String?
    @State private var name = ""
    @State private var slugText = ""
    @State private var aliasesText = ""
    @State private var descriptionText = ""
    @State private var address = ""
    @State private var city = ""
    @State private var state = ""
    @State private var websiteText = ""
    @State private var instagramText = ""
    @State private var hours: VenueHours?
    @State private var selectedCategoryKeys = Set<String>()
    @State private var isSubmitting = false
    @State private var isDeleteConfirmationPresented = false
    @State private var isDeleting = false
    @State private var isEnabled = true
    @State private var alertMessage: String?
    @State private var isGooglePlacePickerPresented = false
    @State private var venueScraperRows: [EditablePlaceScraperRow] = []
    @State private var savedVenueScraperRows: [EditablePlaceScraperRow] = []

    init(type: PlaceListItem.PlaceType, onCompleted: (() -> Void)? = nil) {
        self.init(mode: .create(type), onCompleted: onCompleted, onDeleted: nil)
    }

    init(mode: Mode, onCompleted: (() -> Void)? = nil, onDeleted: (() -> Void)? = nil) {
        self.mode = mode
        self.onCompleted = onCompleted
        self.onDeleted = onDeleted

        if case .edit(let place) = mode {
            _name = State(initialValue: place.name)
            _slugText = State(initialValue: place.slug)
            _aliasesText = State(initialValue: place.aliases.joined(separator: "\n"))
            _descriptionText = State(initialValue: place.description ?? "")
            _address = State(initialValue: place.address ?? "")
            _city = State(initialValue: place.city ?? "")
            _state = State(initialValue: place.state ?? "")
            _websiteText = State(initialValue: place.website?.absoluteString ?? "")
            _instagramText = State(initialValue: place.instagram ?? "")
            _hours = State(initialValue: place.hours)
            _selectedCategoryKeys = State(initialValue: Set(place.categories))
            _selectedGooglePlaceName = State(initialValue: place.name)
            _isEnabled = State(initialValue: place.isEnabled)
        }
    }

    private var type: PlaceListItem.PlaceType {
        switch mode {
        case .create(let type):
            return type
        case .edit(let place):
            return place.type
        }
    }

    // The place's current logo (edit mode only), shown until the user picks a new
    // image or removes it.
    private var existingLogoURL: URL? {
        guard case .edit(let place) = mode else {
            return nil
        }

        return place.displayLogoURL
    }

    private var hasExistingLogo: Bool {
        existingLogoURL != nil && !didRemoveExistingLogo
    }

    var body: some View {
        NavigationStack {
            Form {
                if isReadOnlyPromoter {
                    Section {
                        Label(
                            "Promoters can view place settings but can’t change them.",
                            systemImage: "eye"
                        )
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                    }
                }

                logoSection
                    .disabled(isReadOnlyPromoter)
                if isVenue {
                    locationSection
                        .disabled(isReadOnlyPromoter)
                    detailsSection
                        .disabled(isReadOnlyPromoter)
                } else {
                    detailsSection
                        .disabled(isReadOnlyPromoter)
                    locationSection
                        .disabled(isReadOnlyPromoter)
                }
                categoriesSection
                    .disabled(isReadOnlyPromoter)
                if isVenue {
                    venueAliasesSection
                        .disabled(isReadOnlyPromoter)
                }
                if showsScrapersSection {
                    placeScrapersSection
                        .disabled(isReadOnlyPromoter)
                }
                if case .edit = mode, !isReadOnlyPromoter {
                    placeActionsSection
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .listSectionSpacing(.compact)
            .scrollContentBackground(.hidden)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetActionButton(kind: .cancel) { dismiss() }
                }
                SheetConfirmationToolbarItem(placement: .confirmationAction) {
                    if !isReadOnlyPromoter {
                        SheetActionButton(kind: .confirm, title: submitButtonTitle) {
                            Task {
                                await submit()
                            }
                        }
                        .disabled(!canSubmit)
                    }
                }
            }
            .task {
                if viewModel.categories.isEmpty && !viewModel.isLoadingCategories {
                    await viewModel.loadCategories(using: apiClient)
                }

                await loadVenueScrapersIfNeeded()
            }
            .sheet(isPresented: $isGooglePlacePickerPresented) {
                GooglePlaceSearchSheet(
                    title: "Search Google Places",
                    placeholder: "Search Google Places",
                    emptyPrompt: "Search for a venue to auto-fill its details.",
                    iconSystemName: "building.2",
                    searchType: .establishments
                ) { place in
                    applyGooglePlace(place)
                }
            }
            .onChange(of: selectedLogoImageItem) { _, item in
                guard let item else {
                    return
                }

                Task {
                    await handleSelectedLogoImage(item)
                }
            }
            .appAlert(
                "Couldn't Save \(type.displayName)",
                isPresented: Binding(
                    get: { alertMessage != nil },
                    set: { isPresented in
                        if !isPresented {
                            alertMessage = nil
                        }
                    }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "Please try again.")
            }
            .appAlert("Delete \(type.displayName)?", isPresented: $isDeleteConfirmationPresented) {
                Button("Delete \(type.displayName)", role: .destructive) {
                    Task {
                        await deletePlace()
                    }
                }

                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will delete the \(type.displayName.lowercased()) and all of its upcoming events.")
            }
        }
    }

    private var isVenue: Bool {
        type == .venue
    }

    private var isReadOnlyPromoter: Bool {
        guard case .edit(let place) = mode else {
            return false
        }

        return place.currentUserRole == .promoter
    }

    private var formRowInsets: EdgeInsets {
        EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20)
    }

    private var venueAliasesSection: some View {
        Section("Alternate Venue Names") {
            PersistentFormField("Alternate names", rowInsets: formRowInsets) {
                TextField("One per line", text: $aliasesText, axis: .vertical)
                    .lineLimit(2...6)
                    .textInputAutocapitalization(.words)
            }

            Text("Scraped events using one of these names will be linked to this venue.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .listRowInsets(formRowInsets)
    }

    private var showsScrapersSection: Bool {
        true
    }

    private var navigationTitle: String {
        switch mode {
        case .create:
            return "Create \(type.displayName)"
        case .edit:
            return "Edit \(type.displayName)"
        }
    }

    private var submitButtonTitle: String {
        switch mode {
        case .create:
            return "Create"
        case .edit:
            return "Save"
        }
    }

    private var logoSection: some View {
        Section("\(type.displayName) Image") {
            HStack(alignment: .center, spacing: 16) {
                PhotosPicker(selection: $selectedLogoImageItem, matching: .images) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))

                        if let selectedLogoImage {
                            Image(uiImage: selectedLogoImage)
                                .resizable()
                                .scaledToFill()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipped()
                        } else if hasExistingLogo {
                            RemoteImageView(url: existingLogoURL) { image in
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .clipped()
                            } placeholder: {
                                logoPlaceholder
                            }
                        } else {
                            logoPlaceholder
                        }
                    }
                    .frame(width: 104, height: 104)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Color(uiColor: .separator).opacity(0.35), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                Spacer(minLength: 16)

                if selectedLogoImage != nil || hasExistingLogo {
                    InlineActionButton(title: "Remove Image", systemImage: "trash", role: .destructive) {
                        selectedLogoImageItem = nil
                        selectedLogoImage = nil
                        if existingLogoURL != nil {
                            didRemoveExistingLogo = true
                        }
                    }
                    .frame(minHeight: 44)
                }
            }
            .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
        }
    }

    @ViewBuilder
    private var detailsSection: some View {
        Section("Details") {
            PersistentFormField("\(type.displayName) name", rowInsets: formRowInsets) {
                TextField("", text: $name)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .accessibilityLabel("\(type.displayName) name")
            }

            if case .edit = mode {
                PersistentFormField("Who Is Going username", rowInsets: formRowInsets) {
                    TextField("", text: $slugText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                        .accessibilityLabel("Who Is Going username")

                    Text("Lowercase letters, numbers, periods, and underscores only.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            PersistentFormField("Description", rowInsets: formRowInsets) {
                TextField("What should people know? (Optional)", text: $descriptionText, axis: .vertical)
                    .lineLimit(3...)
                    .accessibilityLabel("Description")
            }

            PersistentFormField("Website", rowInsets: formRowInsets) {
                TextField("", text: $websiteText)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Website")
            }

            PersistentFormField("Instagram", rowInsets: formRowInsets) {
                TextField("", text: $instagramText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Instagram")
            }
        }
        .listRowInsets(formRowInsets)
    }

    @ViewBuilder
    private var locationSection: some View {
        Section("Location") {
            if isVenue {
                venueGooglePlacesButton

                PersistentFormField("Address", rowInsets: formRowInsets) {
                    TextField("", text: $address)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Address")
                }
            }

            let cityLabel = "City\(isVenue ? "" : " (optional)")"
            PersistentFormField(cityLabel, rowInsets: formRowInsets) {
                TextField("", text: $city)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .accessibilityLabel(cityLabel)
            }

            let stateLabel = "State\(isVenue ? "" : " (optional)")"
            PersistentFormField(stateLabel, rowInsets: formRowInsets) {
                TextField("", text: $state)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .accessibilityLabel(stateLabel)
                    .onChange(of: state) { _, newValue in
                        let uppercase = String(newValue.uppercased().prefix(2))
                        if uppercase != newValue {
                            state = uppercase
                        }
                    }
            }

            if isVenue {
                Text("Venues need a city and state so events can be placed correctly.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)

                if hours != nil {
                    Label("Hours will be auto-filled from Google Places.", systemImage: "clock")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Organizer location is optional, but if you enter one, include both city and state.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .listRowInsets(formRowInsets)
    }

    private var categoriesSection: some View {
        Section("Categories") {
            if viewModel.isLoadingCategories {
                NativeLoadingView(fillsAvailableSpace: false)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if viewModel.categories.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No categories are available right now.")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)

                    if let loadError = viewModel.loadError {
                        Text(loadError)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    Button("Retry") {
                        Task {
                            await viewModel.loadCategories(using: apiClient)
                        }
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.accentBlue)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.adaptive(minimum: 96), spacing: 10),
                    ],
                    alignment: .leading,
                    spacing: 10
                ) {
                    ForEach(viewModel.categories, id: \.key) { category in
                        Button {
                            toggleCategory(category.key)
                        } label: {
                            Text(category.label)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(selectedCategoryKeys.contains(category.key) ? .black : .primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(selectedCategoryKeys.contains(category.key) ? AppTheme.accentBlue : Color(uiColor: .secondarySystemGroupedBackground))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .listRowInsets(formRowInsets)
    }

    private var placeScrapersSection: some View {
        Section("\(type.displayName) Scrapers") {
            if venueScraperRows.isEmpty {
                Text("No scrapers configured.")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(venueScraperRows) { row in
                    VStack(alignment: .leading, spacing: 12) {
                        Picker(
                            "Scraper Type",
                            selection: scraperBinding(for: row.id, keyPath: \.scraper)
                        ) {
                            ForEach(MobileScraperType.allCases, id: \.self) { scraper in
                                Text(scraper.title).tag(scraper)
                            }
                        }

                        ClearableInputField(
                            row.scraper == .ticketmaster
                                ? "\(type.displayName) Name"
                                : row.scraper == .posh
                                    ? "Posh URL"
                                    : "Scraper URL",
                            text: scraperBinding(for: row.id, keyPath: \.searchString),
                            rowInsets: formRowInsets
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        if row.scraper == .ticketmaster {
                            ClearableInputField(
                                "Classification Name (Optional)",
                                text: scraperBinding(for: row.id, keyPath: \.classificationNameText)
                            )
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        }

                        InlineActionButton(title: "Remove Scraper", systemImage: "trash", role: .destructive) {
                            venueScraperRows.removeAll { $0.id == row.id }
                        }
                    }
                }
            }

            InlineActionButton(title: "Add Scraper", systemImage: "plus", role: nil) {
                venueScraperRows.append(EditablePlaceScraperRow())
            }
        }
        .listRowInsets(formRowInsets)
    }

    @ViewBuilder
    private var placeActionsSection: some View {
        Section {
            HStack(spacing: 14) {
                Toggle(isOn: Binding(
                    get: { !isEnabled },
                    set: { isEnabled = !$0 }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Disable Place")
                        Text("Hide without deleting past events")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(AppTheme.accentBlue)

                Divider()

                Button(role: .destructive) {
                    isDeleteConfirmationPresented = true
                } label: {
                    HStack(spacing: 6) {
                        if isDeleting {
                            ProgressView()
                                .tint(.red)
                        }

                        Text(isDeleting ? "Deleting..." : "Delete")
                    }
                }
                .disabled(isSubmitting || isDeleting)
            }
            .disabled(isSubmitting || isDeleting)
        }
        .listRowInsets(formRowInsets)
    }

    private var logoPlaceholder: some View {
        VStack(spacing: 10) {
            Image(systemName: isVenue ? "building.2.crop.circle" : "person.crop.circle.badge.plus")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.secondary)

            Text("Add a profile image")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)

            Text("Square JPG or PNG up to 4 MB")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
    }

    private var venueGooglePlacesButton: some View {
        Button {
            isGooglePlacePickerPresented = true
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemGroupedBackground))

                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppTheme.accentBlue)
                }
                .frame(width: 42, height: 42)

                VStack(alignment: .leading, spacing: 3) {
                    Text(selectedGooglePlaceName ?? "Search Google Places")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func handleSelectedLogoImage(_ item: PhotosPickerItem) async {
        selectedLogoImageItem = nil

        do {
            guard
                let data = try await item.loadTransferable(type: Data.self),
                let image = UIImage(data: data)
            else {
                alertMessage = "That image couldn’t be loaded."
                return
            }

            selectedLogoImage = image
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func toggleCategory(_ key: String) {
        if selectedCategoryKeys.contains(key) {
            selectedCategoryKeys.remove(key)
        } else {
            selectedCategoryKeys.insert(key)
        }
    }

    private func applyGooglePlace(_ place: MobileGooglePlaceDetail) {
        selectedGooglePlaceName = place.name
        name = place.name
        address = place.address
        city = place.city
        state = place.state
        if let website = place.website?.absoluteString {
            websiteText = website
        }
        hours = place.hours
    }

    private var canSubmit: Bool {
        guard !isSubmitting, !isReadOnlyPromoter,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let city = city.trimmingCharacters(in: .whitespacesAndNewlines)
        let state = state.trimmingCharacters(in: .whitespacesAndNewlines)
        if isVenue {
            guard !city.isEmpty, state.count == 2 else { return false }
        } else {
            guard city.isEmpty == state.isEmpty,
                  state.isEmpty || state.count == 2 else { return false }
        }
        if case .edit = mode {
            let slug = slugText.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "@", with: "")
            guard (3...100).contains(slug.count),
                  slug.range(of: #"^[a-z0-9._]+$"#, options: .regularExpression) != nil else { return false }
        }
        let website = websiteText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !website.isEmpty && URL(string: normalizedWebsiteString(website)) == nil { return false }
        return !instagramText.trimmingCharacters(in: .whitespacesAndNewlines).contains(" ")
    }

    private func submit() async {
        guard !isSubmitting, !isReadOnlyPromoter else {
            return
        }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSlug = slugText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "@", with: "")
        let trimmedDescription = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCity = city.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedState = state.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let trimmedWebsite = websiteText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedInstagram = instagramText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "@", with: "")

        guard !trimmedName.isEmpty else {
            alertMessage = "Please enter a \(type.displayName.lowercased()) name."
            return
        }

        if case .edit = mode {
            let slugPattern = #"^[a-z0-9._]+$"#
            guard (3...100).contains(trimmedSlug.count),
                  trimmedSlug.range(of: slugPattern, options: .regularExpression) != nil
            else {
                alertMessage = "Who Is Going username must be 3–100 characters using lowercase letters, numbers, periods, or underscores."
                return
            }
        }

        if isVenue {
            guard !trimmedCity.isEmpty else {
                alertMessage = "Please enter a city."
                return
            }

            guard trimmedState.count == 2 else {
                alertMessage = "Please enter a 2-letter state."
                return
            }
        } else if trimmedCity.isEmpty != trimmedState.isEmpty {
            alertMessage = "If you add a location for an organizer, include both city and state."
            return
        } else if !trimmedState.isEmpty && trimmedState.count != 2 {
            alertMessage = "Please enter a 2-letter state."
            return
        }

        var websiteURL: URL?
        if !trimmedWebsite.isEmpty {
            let normalizedWebsite = normalizedWebsiteString(trimmedWebsite)

            guard let url = URL(string: normalizedWebsite) else {
                alertMessage = "Please enter a valid website URL."
                return
            }

            websiteURL = url
        }

        if !trimmedInstagram.isEmpty && trimmedInstagram.contains(" ") {
            alertMessage = "Please enter a valid Instagram handle."
            return
        }

        isSubmitting = true
        defer {
            isSubmitting = false
        }

        do {
            let aliases = aliasesText
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let savedPlace: MobilePlaceCreateResponse
            switch mode {
            case .create:
                savedPlace = try await apiClient.send(
                    APIClient.mobileCreatePlace(
                        type: type,
                        name: trimmedName,
                        aliases: aliases,
                        description: trimmedDescription.isEmpty ? nil : trimmedDescription,
                        logoImageURL: nil,
                        address: isVenue && !trimmedAddress.isEmpty ? trimmedAddress : nil,
                        city: trimmedCity.isEmpty ? nil : trimmedCity,
                        state: trimmedState.isEmpty ? nil : trimmedState,
                        website: websiteURL,
                        instagram: trimmedInstagram.isEmpty ? nil : trimmedInstagram,
                        hours: isVenue ? hours : nil,
                        categories: orderedSelectedCategories
                    )
                )

                do {
                    if let uploadedLogoURL = try await uploadedLogoImageURLIfNeeded(
                        folder: "places/\(savedPlace.id.uuidString.lowercased())/logos"
                    ) {
                        try await apiClient.send(
                            APIClient.mobileSetPlaceLogoImage(
                                slug: savedPlace.slug,
                                logoImageURL: uploadedLogoURL
                            )
                        )
                    }
                } catch {
                    // Keep the place creation success even if its logo upload fails.
                }
            case .edit(let place):
                let uploadedLogoURL = try await uploadedLogoImageURLIfNeeded(
                    folder: "places/\(place.id.uuidString.lowercased())/logos"
                )
                savedPlace = try await apiClient.send(
                    APIClient.mobileUpdatePlace(
                        slug: place.slug,
                        updatedSlug: trimmedSlug,
                        type: type,
                        name: trimmedName,
                        aliases: aliases,
                        description: trimmedDescription.isEmpty ? nil : trimmedDescription,
                        logoImageURL: uploadedLogoURL,
                        keepExistingLogo: selectedLogoImage == nil && !didRemoveExistingLogo,
                        address: isVenue && !trimmedAddress.isEmpty ? trimmedAddress : nil,
                        city: trimmedCity.isEmpty ? nil : trimmedCity,
                        state: trimmedState.isEmpty ? nil : trimmedState,
                        website: websiteURL,
                        instagram: trimmedInstagram.isEmpty ? nil : trimmedInstagram,
                        hours: isVenue ? hours : nil,
                        categories: orderedSelectedCategories,
                        isEnabled: isEnabled
                    )
                )
            }

            try await saveVenueScrapers(slug: savedPlace.slug)
            NotificationCenter.default.post(name: .mobilePlaceDidChange, object: savedPlace.id)
            onCompleted?()
            dismiss()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func deletePlace() async {
        guard !isDeleting, !isReadOnlyPromoter else {
            return
        }

        guard case .edit(let place) = mode else {
            return
        }

        isDeleting = true
        defer {
            isDeleting = false
        }

        do {
            _ = try await apiClient.send(APIClient.mobileDeletePlace(slug: place.slug))
            NotificationCenter.default.post(name: .mobilePlaceDidChange, object: place.id)
            onDeleted?()
            dismiss()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func uploadedLogoImageURLIfNeeded(folder: String) async throws -> URL? {
        guard let selectedLogoImage else {
            return nil
        }

        guard let imageData = selectedLogoImage.placeLogoUploadJPEGData(maxBytes: 4 * 1024 * 1024) else {
            return nil
        }

        let uploadedImage = try await apiClient.send(
            APIClient.mobileUploadImage(
                imageData: imageData,
                folder: folder,
                fileName: "logo-image.png"
            )
        )

        return uploadedImage.url
    }

    private var orderedSelectedCategories: [String] {
        viewModel.categories
            .map(\.key)
            .filter { selectedCategoryKeys.contains($0) }
    }

    private func loadVenueScrapersIfNeeded() async {
        guard case .edit(let place) = mode else {
            venueScraperRows = []
            savedVenueScraperRows = []
            return
        }

        do {
            let response = try await apiClient.send(APIClient.mobilePlaceScrapers(slug: place.slug))
            let rows = response.scrapers.map(EditablePlaceScraperRow.init)
            venueScraperRows = rows
            savedVenueScraperRows = rows
        } catch {
            venueScraperRows = []
            savedVenueScraperRows = []
        }
    }

    private func saveVenueScrapers(slug: String) async throws {
        guard !isReadOnlyPromoter,
              showsScrapersSection,
              venueScraperRows != savedVenueScraperRows else {
            return
        }

        let response = try await apiClient.send(
            APIClient.replaceMobilePlaceScrapers(
                slug: slug,
                scrapers: venueScraperRows.compactMap(\.apiValue)
            )
        )
        let rows = response.scrapers.map(EditablePlaceScraperRow.init)
        venueScraperRows = rows
        savedVenueScraperRows = rows
    }

    private func scraperBinding<Value>(
        for id: UUID,
        keyPath: WritableKeyPath<EditablePlaceScraperRow, Value>
    ) -> Binding<Value> {
        Binding(
            get: {
                guard let row = venueScraperRows.first(where: { $0.id == id }) else {
                    fatalError("Missing scraper row for binding")
                }
                return row[keyPath: keyPath]
            },
            set: { newValue in
                guard let index = venueScraperRows.firstIndex(where: { $0.id == id }) else {
                    return
                }
                venueScraperRows[index][keyPath: keyPath] = newValue
            }
        )
    }

    private func normalizedWebsiteString(_ value: String) -> String {
        if value.lowercased().hasPrefix("http://") || value.lowercased().hasPrefix("https://") {
            return value
        }

        return "https://\(value)"
    }
}

@MainActor
private final class MobilePlaceCreationViewModel: ObservableObject {
    @Published private(set) var categories: [MobileCategoryOption] = []
    @Published private(set) var isLoadingCategories = false
    @Published private(set) var loadError: String?

    func loadCategories(using apiClient: APIClient) async {
        guard !isLoadingCategories else {
            return
        }

        isLoadingCategories = true
        defer {
            isLoadingCategories = false
        }

        do {
            categories = try await MobileCategoryStore.load(using: apiClient)
            loadError = nil
        } catch {
            categories = []
            loadError = error.localizedDescription
        }
    }
}

private struct InlineActionButton: View {
    let title: String
    let systemImage: String
    let role: ButtonRole?
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(backgroundColor)
                )
        }
        .buttonStyle(.plain)
        .foregroundStyle(foregroundColor)
    }

    private var foregroundColor: Color {
        role == .destructive ? .red : AppTheme.accentBlue
    }

    private var backgroundColor: Color {
        role == .destructive
            ? Color.red.opacity(0.10)
            : AppTheme.accentBlue.opacity(0.12)
    }
}

private struct EditablePlaceScraperRow: Identifiable, Hashable {
    let id: UUID
    var persistedID: UUID?
    var scraper: MobileScraperType
    var searchString: String
    var classificationNameText: String

    init(
        id: UUID = UUID(),
        persistedID: UUID? = nil,
        scraper: MobileScraperType = .dice,
        searchString: String = "",
        classificationNameText: String = ""
    ) {
        self.id = id
        self.persistedID = persistedID
        self.scraper = scraper
        self.searchString = searchString
        self.classificationNameText = classificationNameText
    }

    init(config: MobilePlaceScraperConfig) {
        self.init(
            persistedID: config.id,
            scraper: config.scraper,
            searchString: config.searchString,
            classificationNameText: config.classificationName ?? ""
        )
    }

    var apiValue: MobilePlaceScraperConfig? {
        let trimmedSearchString = searchString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSearchString.isEmpty else {
            return nil
        }

        let trimmedClassificationName = classificationNameText.trimmingCharacters(in: .whitespacesAndNewlines)
        return MobilePlaceScraperConfig(
            id: persistedID,
            scraper: scraper,
            searchString: trimmedSearchString,
            classificationName: scraper == .ticketmaster && !trimmedClassificationName.isEmpty
                ? trimmedClassificationName
                : nil
        )
    }
}

@MainActor
private final class GooglePlaceSearchViewModel: ObservableObject {
    @Published private(set) var predictions: [MobileGooglePlacePrediction] = []
    @Published private(set) var isLoading = false
    @Published private(set) var loadError: String?
    private var activeQuery = ""

    func load(
        query: String,
        searchType: MobileGooglePlaceSearchType,
        using apiClient: APIClient
    ) async {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        activeQuery = normalizedQuery

        guard normalizedQuery.count >= 2 else {
            predictions = []
            loadError = nil
            isLoading = false
            return
        }

        isLoading = true
        loadError = nil
        defer {
            if activeQuery == normalizedQuery {
                isLoading = false
            }
        }

        do {
            let response = try await apiClient.send(
                APIClient.mobileGooglePlaceSearch(
                    query: normalizedQuery,
                    searchType: searchType
                )
            )

            guard activeQuery == normalizedQuery else {
                return
            }

            predictions = response.predictions
        } catch {
            guard activeQuery == normalizedQuery else {
                return
            }

            predictions = []
            loadError = error.localizedDescription
        }
    }
}

struct GooglePlaceSearchSheet: View {
    let title: String
    let placeholder: String
    let emptyPrompt: String
    let iconSystemName: String
    let searchType: MobileGooglePlaceSearchType
    let onSelect: (MobileGooglePlaceDetail) -> Void

    @Environment(\.apiClient) private var apiClient
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = GooglePlaceSearchViewModel()
    @State private var query = ""
    @State private var selectedPlaceID: String?
    @State private var selectionErrorMessage: String?
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: AppFormStyle.fieldSpacing) {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .font(AppFormStyle.inputFont)
                                .foregroundStyle(.secondary)

                            TextField(placeholder, text: $query)
                                .font(AppFormStyle.inputFont)
                                .foregroundStyle(.primary)
                                .tint(AppTheme.accentBlue)
                                .textInputAutocapitalization(.words)
                                .autocorrectionDisabled()
                                .focused($isSearchFocused)

                            if !query.isEmpty {
                                Button {
                                    query = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .appFormInput()
                        .onTapGesture {
                            isSearchFocused = true
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 12)

                        content
                            .padding(.horizontal, 20)
                    }
                    .padding(.bottom, 10)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetActionButton(kind: .cancel) {
                        dismiss()
                    }
                }
            }
            .appAlert(
                "Couldn't Load Place",
                isPresented: Binding(
                    get: { selectionErrorMessage != nil },
                    set: { isPresented in
                        if !isPresented {
                            selectionErrorMessage = nil
                        }
                    }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(selectionErrorMessage ?? "Please try another result.")
            }
            .task(id: normalizedQuery) {
                await viewModel.load(
                    query: normalizedQuery,
                    searchType: searchType,
                    using: apiClient
                )
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.isLoading && viewModel.predictions.isEmpty {
            NativeLoadingView(fillsAvailableSpace: false)
                .frame(maxWidth: .infinity, minHeight: 220)
        } else if let loadError = viewModel.loadError, viewModel.predictions.isEmpty {
            ContentUnavailableView {
                Label(title, systemImage: "wifi.exclamationmark")
            } description: {
                Text(loadError)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: 220)
        } else if viewModel.predictions.isEmpty {
            ContentUnavailableView {
                Label(title, systemImage: iconSystemName)
            } description: {
                Text(normalizedQuery.isEmpty ? emptyPrompt : "No results matched your search.")
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: 240)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(viewModel.predictions) { prediction in
                    Button {
                        Task {
                            await select(prediction)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(prediction.primaryText)
                                    .font(AppFormStyle.inputFont)
                                    .foregroundStyle(.primary)
                                    .fixedSize(horizontal: false, vertical: true)

                                if let secondaryText = prediction.secondaryText {
                                    Text(secondaryText)
                                        .font(AppFormStyle.helperFont)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }

                            Spacer(minLength: 0)

                            if selectedPlaceID == prediction.placeID {
                                ProgressView()
                                    .tint(.white)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(selectedPlaceID != nil)
                    if prediction.id != viewModel.predictions.last?.id {
                        AppFormSeparator()
                    }
                }
            }
            .background(AppFormStyle.inputBackground, in: RoundedRectangle(cornerRadius: AppFormStyle.cornerRadius))
            .clipShape(RoundedRectangle(cornerRadius: AppFormStyle.cornerRadius))
        }
    }

    private var normalizedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func select(_ prediction: MobileGooglePlacePrediction) async {
        selectedPlaceID = prediction.placeID
        defer {
            selectedPlaceID = nil
        }

        do {
            let detail = try await apiClient.send(
                APIClient.mobileGooglePlaceDetail(
                    placeID: prediction.placeID,
                    searchType: searchType
                )
            )
            isSearchFocused = false
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil,
                from: nil,
                for: nil
            )
            try? await Task.sleep(for: .milliseconds(120))
            onSelect(detail)
            dismiss()
        } catch {
            selectionErrorMessage = error.localizedDescription
        }
    }
}
