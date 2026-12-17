import PhotosUI
import SwiftUI
import UIKit

struct MobileEventCreationView: View {
    enum Mode {
        case create
        case edit(EventFeedItem)
        case editSeries(MobileEventSeriesDetail)
    }

    enum CreationKind {
        case event
        case eventSeries
    }

    @Environment(\.apiClient) private var apiClient
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = MobileEventCreationViewModel()

    private let mode: Mode
    private let creationKind: CreationKind
    private let onSeriesCompleted: (() -> Void)?
    private let onCompleted: ((EventFeedItem) -> Void)?
    private let placeIconSize: CGFloat = 42
    private let placeIconSpacing: CGFloat = 12
    private let placeClearButtonWidth: CGFloat = 44
    private let placeControlSpacing: CGFloat = 4
    private let placeChevronWidth: CGFloat = 16
    private let cardRowInsets = EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20)

    @State private var activePlacePicker: PlacePickerKind?
    @State private var selectedCoverImageItem: PhotosPickerItem?
    @State private var isCoverImagePickerPresented = false
    @State private var isLoadingCoverImage = false
    @State private var coverImageLoadToken = UUID()
    @State private var selectedCoverImageData: Data?
    @State private var selectedCoverImage: UIImage?
    @State private var existingCoverImageURL: URL?
    @State private var isCoverImageViewerPresented = false
    @State private var title = ""
    @State private var shouldAutoApplyVenueHours = true
    @State private var isApplyingTitleSuggestion = false
    @State private var descriptionText = ""
    @State private var eventURLText = ""
    @State private var address = ""
    @State private var city = ""
    @State private var state = ""
    @State private var startAt = Date()
    @State private var endAt: Date
    @State private var hasEndAt = true
    @State private var selectedStatus: EventStatus = .active
    @State private var selectedVenue: PlaceDetail?
    @State private var selectedOrganizer: PlaceDetail?
    @State private var selectedCategoryKeys = Set<String>()
    @State private var recurrenceFrequency: MobileEventSeriesFrequency = .weekly
    @State private var recurrenceInterval = 1
    @State private var recurrenceDaysOfWeek = Set<Int>()
    @State private var hasSeriesEndDate = false
    @State private var seriesEndDate = Calendar.current.date(byAdding: .month, value: 3, to: .now) ?? .now
    @State private var isSubmitting = false
    @State private var alertMessage: String?
    @State private var activeAlert: ActiveAlert?

    init(
        mode: Mode = .create,
        creationKind: CreationKind = .event,
        preselectedPlace: PlaceDetail? = nil,
        onSeriesCompleted: (() -> Void)? = nil,
        onCompleted: ((EventFeedItem) -> Void)? = nil
    ) {
        self.mode = mode
        self.creationKind = creationKind
        self.onSeriesCompleted = onSeriesCompleted
        self.onCompleted = onCompleted

        switch mode {
        case .create:
            let defaultEndDate = Calendar.current.date(byAdding: .hour, value: 2, to: .now) ?? .now
            _endAt = State(initialValue: defaultEndDate)
            _existingCoverImageURL = State(initialValue: nil)
            if let preselectedPlace {
                switch preselectedPlace.type {
                case .venue:
                    _selectedVenue = State(initialValue: preselectedPlace)
                case .organizer:
                    _selectedOrganizer = State(initialValue: preselectedPlace)
                }

                _address = State(initialValue: preselectedPlace.address ?? "")
                _city = State(initialValue: preselectedPlace.city ?? "")
                _state = State(initialValue: preselectedPlace.state ?? "")
                _selectedCategoryKeys = State(initialValue: Set(preselectedPlace.categories))
            }

        case .edit(let event):
            _title = State(initialValue: event.title)
            _descriptionText = State(initialValue: event.description ?? "")
            _eventURLText = State(initialValue: event.eventURL?.absoluteString ?? "")
            _address = State(initialValue: event.address ?? "")
            _city = State(initialValue: event.city)
            _state = State(initialValue: event.state)
            _startAt = State(initialValue: event.startAt)
            _endAt = State(initialValue: event.endAt ?? event.startAt.addingTimeInterval(2 * 60 * 60))
            _hasEndAt = State(initialValue: event.endAt != nil)
            _selectedStatus = State(initialValue: event.status)
            _selectedVenue = State(initialValue: Self.prefilledPlace(from: event, kind: .venue))
            _selectedOrganizer = State(initialValue: Self.prefilledPlace(from: event, kind: .organizer))
            _selectedCategoryKeys = State(initialValue: Set(event.categories))
            _existingCoverImageURL = State(initialValue: event.posterImageURL)

        case .editSeries(let series):
            _title = State(initialValue: series.title)
            _descriptionText = State(initialValue: series.description ?? "")
            _eventURLText = State(initialValue: series.eventURL?.absoluteString ?? "")
            _address = State(initialValue: series.address ?? "")
            _city = State(initialValue: series.city)
            _state = State(initialValue: series.state)
            _startAt = State(initialValue: series.startAt)
            _endAt = State(initialValue: series.endAt ?? series.startAt.addingTimeInterval(2 * 60 * 60))
            _hasEndAt = State(initialValue: series.endAt != nil)
            _selectedStatus = State(initialValue: series.status)
            _selectedVenue = State(initialValue: Self.prefilledPlace(from: series, kind: .venue))
            _selectedOrganizer = State(initialValue: Self.prefilledPlace(from: series, kind: .organizer))
            _selectedCategoryKeys = State(initialValue: Set(series.categories))
            _existingCoverImageURL = State(initialValue: series.coverImageURL)
            _recurrenceFrequency = State(initialValue: series.frequency)
            _recurrenceInterval = State(initialValue: series.interval)
            _recurrenceDaysOfWeek = State(initialValue: Set(series.daysOfWeek))
            _hasSeriesEndDate = State(initialValue: series.untilDate != nil)
            _seriesEndDate = State(initialValue: series.untilDate ?? Calendar.current.date(byAdding: .month, value: 3, to: .now) ?? .now)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                coverImageSection
                detailsSection
                dateTimeSection
                if isEditingEventSeries || isCreatingEventSeries {
                    recurrenceSection
                }
                placeSections
                categoriesSection
                publishingSection
                deleteSection
            }
            .environment(\.timeZone, scheduleTimeZone)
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
                    SheetActionButton(kind: .confirm, title: submitButtonTitle) {
                        Task { await submit() }
                    }
                    .disabled(!canSubmit)
                }
            }
            .task {
                if viewModel.categories.isEmpty && !viewModel.isLoadingCategories {
                    await viewModel.loadCategories(using: apiClient)
                }

                await PlaceLookupViewModel.preload(using: apiClient)
            }
            .task(id: titleSuggestionsQueryKey) {
                await loadTitleSuggestions()
            }
            .sheet(item: $activePlacePicker) { kind in
                PlaceLookupSheet(kind: kind) { place in
                    handleSelectedPlace(place, for: kind)
                }
            }
            .photosPicker(
                isPresented: $isCoverImagePickerPresented,
                selection: $selectedCoverImageItem,
                matching: .images,
                preferredItemEncoding: .current
            )
            .fullScreenCover(isPresented: $isCoverImageViewerPresented) {
                if let selectedCoverImage {
                    EventArtworkViewer(image: selectedCoverImage)
                } else if let existingCoverImageURL {
                    EventArtworkViewer(imageURL: existingCoverImageURL)
                }
            }
            .task(id: selectedCoverImageItem) {
                guard let item = selectedCoverImageItem else { return }
                await handleSelectedCoverImage(item)
            }
            .onChange(of: alertMessage) { _, message in
                if let message {
                    activeAlert = .error(message)
                } else if case .error = activeAlert {
                    activeAlert = nil
                }
            }
            .onChange(of: selectedVenue?.id) { _, _ in
                applyVenueScheduleDefaults()
            }
            .onChange(of: scheduleDateKey) { _, _ in
                applyVenueScheduleDefaults()
            }
            .onChange(of: recurrenceFrequency) { _, frequency in
                if (isEditingEventSeries || isCreatingEventSeries) && frequency != .daily {
                    applyDefaultRecurrenceDayIfNeeded()
                }
            }
            .appAlert(item: $activeAlert) { alert in
                switch alert {
                case .error(let message):
                    return Alert(
                        title: Text(failureAlertTitle),
                        message: Text(message),
                        dismissButton: .cancel(Text("OK")) {
                            alertMessage = nil
                        }
                    )
                case .deleteConfirmation:
                    return Alert(
                        title: Text("Delete Event?"),
                        message: Text("This action cannot be undone."),
                        primaryButton: .destructive(Text("Delete")) {
                            Task {
                                await deleteEvent()
                            }
                        },
                        secondaryButton: .cancel()
                    )
                case .deleteSeriesConfirmation:
                    return Alert(
                        title: Text("Delete Event Series?"),
                        message: Text("This will delete the series and all upcoming events in it. This action cannot be undone."),
                        primaryButton: .destructive(Text("Delete")) {
                            Task {
                                await deleteEventSeries()
                            }
                        },
                        secondaryButton: .cancel()
                    )
                }
            }
        }
    }

    private var coverImageSection: some View {
        Section("Cover Image") {
            ZStack(alignment: .bottomLeading) {
                // Keep the picker trigger and image viewer as sibling buttons.
                // A PhotosPicker with an overlaid button can attempt competing
                // presentations from the same Form row.
                Button(action: openCoverImagePicker) {
                    coverImagePreview
                }
                .buttonStyle(.plain)
                .disabled(isSubmitting || isLoadingCoverImage)
                .accessibilityLabel(hasCoverImage
                    ? "Change cover image" : "Add cover image")

                if hasCoverImage {
                    FloatingGlassIconButton(
                        systemImage: "arrow.up.left.and.arrow.down.right",
                        foregroundColor: .white,
                        size: 42
                    ) {
                        guard !isCoverImagePickerPresented, !isLoadingCoverImage else { return }
                        isCoverImageViewerPresented = true
                    }
                    .accessibilityLabel("Preview cover image")
                    .disabled(isSubmitting || isLoadingCoverImage)
                    .padding(12)
                }
            }
            .overlay(alignment: .topTrailing) {
                if hasCoverImage {
                    Menu {
                        Button {
                            openCoverImagePicker()
                        } label: {
                            Label {
                                Text("Change Image")
                            } icon: {
                                coverImageMenuIcon("photo", color: .white)
                            }
                        }
                        Button(role: .destructive) {
                            removeCoverImage()
                        } label: {
                            Label {
                                Text("Remove Image")
                            } icon: {
                                coverImageMenuIcon("trash", color: .systemRed)
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .contentShape(Circle())
                            .floatingGlassCircle()
                    }
                    .tint(.white)
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cover image options")
                    .disabled(isSubmitting || isLoadingCoverImage)
                    .padding(12)
                }
            }
            .overlay {
                if isLoadingCoverImage {
                    ProgressView("Loading image…")
                        .padding(16)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                        .allowsHitTesting(false)
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    private var hasCoverImage: Bool {
        selectedCoverImage != nil || existingCoverImageURL != nil
    }

    private func coverImageMenuIcon(_ name: String, color: UIColor) -> Image {
        // Menu actions bridge to UIKit; preserve the symbol's explicit color
        // instead of letting the menu apply the app's accent tint.
        let symbol = UIImage(systemName: name) ?? UIImage()
        return Image(uiImage: symbol.withTintColor(color, renderingMode: .alwaysOriginal))
    }

    private func removeCoverImage() {
        coverImageLoadToken = UUID()
        selectedCoverImageItem = nil
        isLoadingCoverImage = false
        selectedCoverImage = nil
        selectedCoverImageData = nil
        existingCoverImageURL = nil
        isCoverImageViewerPresented = false
    }

    private var coverImagePreview: some View {
        // Preview artwork in the same square crop as the event page. Keep the
        // empty picker compact so it doesn't push the form fields offscreen.
        Color(uiColor: .secondarySystemGroupedBackground)
            .aspectRatio(hasCoverImage ? 1 : 2, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    Group {
                        if let selectedCoverImage {
                            Image(uiImage: selectedCoverImage)
                                .resizable()
                                .scaledToFill()
                        } else if let existingCoverImageURL {
                            RemoteImageView(url: existingCoverImageURL) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                coverImagePlaceholder
                            }
                        } else {
                            coverImagePlaceholder
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(.white.opacity(0.10), lineWidth: 1)
            }
    }

    @MainActor
    private func openCoverImagePicker() {
        guard !isSubmitting, !isLoadingCoverImage, !isCoverImagePickerPresented,
              !isCoverImageViewerPresented, activePlacePicker == nil else { return }
        // Clear only before a new presentation. Clearing during an active import
        // cancels its lifecycle task and can race Photos' selection/dismissal.
        selectedCoverImageItem = nil
        isCoverImagePickerPresented = true
    }

    private var placeSections: some View {
        Section("Place & Organizer") {
            placeSelectionSection(
                selection: selectedVenue,
                title: "Venue",
                placeholderTitle: "Choose a venue",
                systemImage: "building.2"
            ) {
                activePlacePicker = .venue
            } clearAction: {
                selectedVenue = nil
            }

            placeSelectionSection(
                selection: selectedOrganizer,
                title: "Organizer",
                placeholderTitle: "Choose an organizer (optional)",
                systemImage: "person.badge.plus"
            ) {
                activePlacePicker = .organizer
            } clearAction: {
                selectedOrganizer = nil
            }

            if locationSource == nil {
                locationFields
            }
        }
        .disabled(isSubmitting)
    }

    private var locationSource: PlaceDetail? {
        selectedVenue ?? selectedOrganizer
    }

    private var locationFields: some View {
        Group {
            ClearableInputField("Address", text: $address, rowInsets: cardRowInsets)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()

            ClearableInputField("City", text: $city, rowInsets: cardRowInsets)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()

            ClearableInputField("State", text: $state, rowInsets: cardRowInsets)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
        }
    }

    private var scheduleTimeZone: TimeZone {
        switch mode {
        case .edit(let event):
            return event.displayTimeZone
        case .editSeries(let series):
            if let identifier = series.timeZone,
               let timeZone = TimeZone(identifier: identifier)
            {
                return timeZone
            }

            return TimeZone.usStateFallback(for: series.state) ?? .autoupdatingCurrent
        case .create:
            let selectedState = selectedVenue?.state ?? selectedOrganizer?.state ?? state
            return TimeZone.usStateFallback(for: selectedState) ?? .autoupdatingCurrent
        }
    }

    private var scheduleCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = scheduleTimeZone
        return calendar
    }

    private var detailsSection: some View {
        Section("Event Details") {
            VStack(alignment: .leading, spacing: 8) {
                ClearableInputField(
                    isSeriesForm ? "Series Title" : "Event Title",
                    text: titleBinding,
                    placeholder: "Give it a name"
                )
                    .textInputAutocapitalization(.words)

                titleSuggestionsView
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 4)

            PersistentFormField("Description") {
                TextField("What should people know? (Optional)", text: $descriptionText, axis: .vertical)
                    .lineLimit(3...)
                    .accessibilityLabel("Description")
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 4)

            ClearableInputField("Event URL", text: $eventURLText, placeholder: "https://… (optional)")
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.top, 6)
                .padding(.bottom, 14)
                .padding(.horizontal, 4)
        }
    }

    private var dateTimeSection: some View {
        Section(isSeriesForm ? "Date & Time · First Event" : "Date & Time") {
            scheduleRow("Starts", date: startDateBinding, time: $startAt)

            Toggle("Add End Time", isOn: $hasEndAt)
                .tint(AppTheme.accentBlue)

            if hasEndAt {
                scheduleRow("Ends", date: endDateBinding, time: $endAt)
            }
        }
    }

    private func scheduleRow(_ label: String, date: Binding<Date>, time: Binding<Date>) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Text(label)
                    .fixedSize()
                Spacer(minLength: 0)
                schedulePickers(label, date: date, time: time)
                    .fixedSize()
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(label)
                schedulePickers(label, date: date, time: time)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private func schedulePickers(_ label: String, date: Binding<Date>, time: Binding<Date>) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                DatePicker("\(label) date", selection: date, displayedComponents: [.date])
                    .labelsHidden()
                DatePicker("\(label) time", selection: time, displayedComponents: [.hourAndMinute])
                    .labelsHidden()
            }
            .fixedSize()

            VStack(alignment: .trailing, spacing: 6) {
                DatePicker("\(label) date", selection: date, displayedComponents: [.date])
                    .labelsHidden()
                DatePicker("\(label) time", selection: time, displayedComponents: [.hourAndMinute])
                    .labelsHidden()
            }
        }
    }

    private var publishingSection: some View {
        Section("Publishing") {
            Picker("Status", selection: $selectedStatus) {
                ForEach(EventStatus.allCases, id: \.self) { status in
                    Text(status.title).tag(status)
                }
            }
        }
    }

    private var recurrenceSection: some View {
        Section("Repeat") {
            Picker("Repeat", selection: $recurrenceFrequency) {
                ForEach(MobileEventSeriesFrequency.allCases, id: \.self) { frequency in
                    Text(frequency.title).tag(frequency)
                }
            }

            Stepper(
                recurrenceIntervalLabel,
                value: $recurrenceInterval,
                in: 1...12
            )

            if recurrenceFrequency == .weekly {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Days of Week")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)

                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4),
                        alignment: .leading,
                        spacing: 10
                    ) {
                        ForEach(Self.weekdayOptions, id: \.index) { option in
                            Button {
                                toggleRecurrenceDay(option.index)
                            } label: {
                                Text(option.shortLabel)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(recurrenceDaysOfWeek.contains(option.index) ? .black : .primary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(recurrenceDaysOfWeek.contains(option.index) ? AppTheme.accentBlue : Color.white.opacity(0.06))
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(recurrenceDaysOfWeek.contains(option.index) ? .isSelected : [])
                        }
                    }
                }
                .listRowInsets(cardRowInsets)
            } else if recurrenceFrequency == .monthly {
                Text(monthlyRecurrenceSummary)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
            } else {
                Text(dailyRecurrenceSummary)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            Toggle("Set Series End Date", isOn: $hasSeriesEndDate)
                .tint(AppTheme.accentBlue)

            if hasSeriesEndDate {
                DatePicker(
                    "End Date",
                    selection: $seriesEndDate,
                    displayedComponents: [.date]
                )
            }
        }
    }

    private var categoriesSection: some View {
        Group {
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
                                            .fill(selectedCategoryKeys.contains(category.key) ? AppTheme.accentBlue : Color.white.opacity(0.06))
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selectedCategoryKeys.contains(category.key) ? .isSelected : [])
                        }
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 20, leading: 20, bottom: 12, trailing: 20))
        }
    }

    @ViewBuilder
    private var deleteSection: some View {
        switch mode {
        case .edit:
            Section {
                Button("Delete Event", role: .destructive) {
                    activeAlert = .deleteConfirmation
                }

                if let createdAt = eventCreatedAt {
                    Text("Created on \(createdAt.formatted(date: .long, time: .omitted))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        case .editSeries:
            Section {
                Button("Delete Event Series", role: .destructive) {
                    activeAlert = .deleteSeriesConfirmation
                }
            }
        case .create:
            EmptyView()
        }
    }

    private var eventCreatedAt: Date? {
        guard case .edit(let event) = mode else {
            return nil
        }

        return event.createdAt
    }

    private func placeSelectionSection(
        selection: PlaceDetail?,
        title: String,
        placeholderTitle: String,
        systemImage: String,
        onSelect: @escaping () -> Void,
        clearAction: @escaping () -> Void
    ) -> some View {
        HStack(spacing: placeControlSpacing) {
            Button(action: onSelect) {
                HStack(spacing: placeIconSpacing) {
                    placeIcon(selection: selection, placeholderSystemImage: systemImage)

                    Text(selection?.name ?? placeholderTitle)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(selection == nil ? .secondary : .primary)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 0)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .frame(width: placeChevronWidth)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if selection != nil {
                Button(action: clearAction) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.tertiary)
                        .frame(width: placeClearButtonWidth, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(title.lowercased())")
            } else {
                Color.clear
                    .frame(width: placeClearButtonWidth, height: 44)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .listRowInsets(cardRowInsets)
    }

    private func placeIcon(selection: PlaceDetail?, placeholderSystemImage: String) -> some View {
        Group {
            if let url = selection?.displayLogoURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        placeholderPlaceIcon(systemImage: placeholderSystemImage)
                    }
                }
            } else {
                placeholderPlaceIcon(systemImage: placeholderSystemImage)
            }
        }
        .frame(width: placeIconSize, height: placeIconSize)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private func placeholderPlaceIcon(systemImage: String) -> some View {
        RoundedRectangle(cornerRadius: 13, style: .continuous)
            .fill(Color(uiColor: .secondarySystemGroupedBackground))
            .overlay {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
    }

    private func handleSelectedPlace(_ place: PlaceDetail, for kind: PlacePickerKind) {
        switch kind {
        case .venue:
            selectedVenue = place

            applyDefaultCategories(from: place)

            if let address = cleaned(place.address) {
                self.address = address
            }
            if let city = cleaned(place.city) {
                self.city = city
            }
            if let state = cleaned(place.state) {
                self.state = state
            }

        case .organizer:
            selectedOrganizer = place

            if selectedVenue == nil {
                applyDefaultCategories(from: place)
            }

            if selectedVenue == nil {
                if cleaned(address) == nil, let placeAddress = cleaned(place.address) {
                    address = placeAddress
                }

                if cleaned(city) == nil, let placeCity = cleaned(place.city) {
                    city = placeCity
                }

                if cleaned(state) == nil, let placeState = cleaned(place.state) {
                    state = placeState
                }
            }
        }
    }

    private func applyDefaultCategories(from place: PlaceDetail) {
        guard !place.categories.isEmpty else {
            return
        }

        selectedCategoryKeys = Set(place.categories)
    }

    private func handleSelectedPlace(_ place: PlaceListItem, for kind: PlacePickerKind) {
        handleSelectedPlace(PlaceDetail(listItem: place), for: kind)

        Task {
            do {
                let detail = try await apiClient.send(
                    APIClient.mobilePlaceDetail(slug: place.slug)
                )

                await MainActor.run {
                    switch kind {
                    case .venue:
                        guard selectedVenue?.id == place.id else { return }
                    case .organizer:
                        guard selectedOrganizer?.id == place.id else { return }
                    }

                    handleSelectedPlace(detail, for: kind)
                }
            } catch {
                // Keep the instant local selection if the detail refresh fails.
            }
        }
    }

    @MainActor
    private func handleSelectedCoverImage(_ item: PhotosPickerItem) async {
        let token = UUID()
        coverImageLoadToken = token
        isLoadingCoverImage = true
        defer {
            if coverImageLoadToken == token { isLoadingCoverImage = false }
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                if !Task.isCancelled { alertMessage = "That image couldn’t be loaded." }
                return
            }
            try Task.checkCancellation()
            let prepared = await EventCoverImageProcessor.shared.prepare(data: data)
            guard !Task.isCancelled, coverImageLoadToken == token else { return }
            guard let prepared else {
                alertMessage = "That image couldn’t be prepared. Please choose another photo."
                return
            }
            selectedCoverImage = prepared.image
            selectedCoverImageData = prepared.jpegData
            existingCoverImageURL = nil
        } catch {
            guard !Task.isCancelled, coverImageLoadToken == token,
                  !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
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

    private func toggleRecurrenceDay(_ day: Int) {
        if recurrenceDaysOfWeek.contains(day) {
            recurrenceDaysOfWeek.remove(day)
        } else {
            recurrenceDaysOfWeek.insert(day)
        }
    }

    private var canSubmit: Bool {
        guard !isSubmitting, !isLoadingCoverImage, !isCoverImagePickerPresented,
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (cleaned(locationSource?.city) ?? cleaned(city)) != nil,
              let finalState = cleaned(locationSource?.state) ?? cleaned(state),
              finalState.count == 2,
              !hasEndAt || endAt > startAt else { return false }

        if isSeriesForm {
            if recurrenceFrequency == .weekly && recurrenceDaysOfWeek.isEmpty { return false }
            if hasSeriesEndDate && scheduleCalendar.startOfDay(for: seriesEndDate)
                < scheduleCalendar.startOfDay(for: startAt) { return false }
        }
        let eventURL = eventURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        return eventURL.isEmpty || URL(string: eventURL) != nil
    }

    private func submit() async {
        guard !isSubmitting, !isLoadingCoverImage, !isCoverImagePickerPresented else {
            return
        }

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDescription = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEventURL = eventURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalVenueID = selectedVenue?.id
        let finalOrganizerID = selectedOrganizer?.id
        let finalAddress = cleaned(locationSource?.address) ?? cleaned(address)
        let finalCity = cleaned(locationSource?.city) ?? cleaned(city)
        let finalState = cleaned(locationSource?.state) ?? cleaned(state)?.uppercased()

        guard !trimmedTitle.isEmpty else {
            alertMessage = isSeriesForm
                ? "Please enter a series title."
                : "Please enter an event title."
            return
        }

        guard let finalCity, !finalCity.isEmpty else {
            alertMessage = "Please enter a city."
            return
        }

        guard let finalState, !finalState.isEmpty else {
            alertMessage = "Please enter a state."
            return
        }

        let endDate = hasEndAt ? endAt : nil
        if let endDate, endDate <= startAt {
            alertMessage = "End time must be after the start time."
            return
        }

        if isEditingEventSeries || isCreatingEventSeries {
            applyDefaultRecurrenceDayIfNeeded()

            if recurrenceFrequency == .weekly && recurrenceDaysOfWeek.isEmpty {
                alertMessage = "Select at least one weekday for a weekly recurrence."
                return
            }

            if hasSeriesEndDate && scheduleCalendar.startOfDay(for: seriesEndDate) < scheduleCalendar.startOfDay(for: startAt) {
                alertMessage = "Series end date must be on or after the first event date."
                return
            }
        }

        var eventURLValue: URL?
        if !trimmedEventURL.isEmpty {
            guard let url = URL(string: trimmedEventURL) else {
                alertMessage = "Please enter a valid event URL."
                return
            }

            eventURLValue = url
        }

        isSubmitting = true
        defer {
            isSubmitting = false
        }

        do {
            let uploadedCoverURL = try await uploadedCoverImageURLIfNeeded()

            switch mode {
            case .create:
                if isCreatingEventSeries {
                    let createdSeries = try await apiClient.send(
                        APIClient.mobileCreateEventSeries(
                            venueID: finalVenueID,
                            organizerID: finalOrganizerID,
                            title: trimmedTitle,
                            description: trimmedDescription.isEmpty ? nil : trimmedDescription,
                            coverImageURL: uploadedCoverURL,
                            eventURL: eventURLValue,
                            startAt: startAt,
                            endAt: endDate,
                            address: finalAddress,
                            city: finalCity,
                            state: finalState,
                            categories: orderedSelectedCategories,
                            status: selectedStatus,
                            recurrence: eventSeriesRecurrenceRequest
                        )
                    )

                    if let imageData = selectedCoverImageData {
                        do {
                            let uploadedImage = try await apiClient.send(
                                APIClient.mobileUploadImage(
                                    imageData: imageData,
                                    folder: "event-series/\(createdSeries.seriesId.uuidString.lowercased())/cover-images",
                                    fileName: "cover-image.jpg"
                                )
                            )

                            try await apiClient.send(
                                APIClient.mobileSetEventSeriesCoverImage(
                                    seriesID: createdSeries.seriesId,
                                    coverImageURL: uploadedImage.url
                                )
                            )
                        } catch {
                            // Keep the series creation success even if the cover image upload fails.
                        }
                    }

                    NotificationCenter.default.post(name: .mobileEventDidChange, object: createdSeries.firstEventId)
                    onSeriesCompleted?()
                    dismiss()
                    return
                }

                let createdEvent = try await apiClient.send(
                    APIClient.mobileCreateEvent(
                        venueID: finalVenueID,
                        organizerID: finalOrganizerID,
                        title: trimmedTitle,
                        description: trimmedDescription.isEmpty ? nil : trimmedDescription,
                        coverImageURL: uploadedCoverURL,
                        eventURL: eventURLValue,
                        startAt: startAt,
                        endAt: endDate,
                        address: finalAddress,
                        city: finalCity,
                        state: finalState,
                        categories: orderedSelectedCategories,
                        status: selectedStatus
                    )
                )

                if uploadedCoverURL == nil, let imageData = selectedCoverImageData {
                    do {
                        let uploadedImage = try await apiClient.send(
                            APIClient.mobileUploadImage(
                                imageData: imageData,
                                folder: "events/\(createdEvent.id.uuidString.lowercased())/cover-images",
                                fileName: "cover-image.jpg"
                            )
                        )

                        try await apiClient.send(
                            APIClient.mobileSetEventCoverImage(
                                eventID: createdEvent.id,
                                coverImageURL: uploadedImage.url
                            )
                        )
                    } catch {
                        // Keep the event creation success even if the cover image upload fails.
                    }
                }

                NotificationCenter.default.post(name: .mobileEventDidChange, object: createdEvent.id)
                dismiss()

            case .edit(let event):
                let updatedEvent = try await apiClient.send(
                    APIClient.mobileUpdateEvent(
                        eventID: event.id,
                        venueID: finalVenueID,
                        organizerID: finalOrganizerID,
                        title: trimmedTitle,
                        description: trimmedDescription.isEmpty ? nil : trimmedDescription,
                        coverImageURL: uploadedCoverURL ?? existingCoverImageURL,
                        removeCoverImage: uploadedCoverURL == nil && existingCoverImageURL == nil,
                        eventURL: eventURLValue,
                        startAt: startAt,
                        endAt: endDate,
                        address: finalAddress,
                        city: finalCity,
                        state: finalState,
                        categories: orderedSelectedCategories,
                        status: selectedStatus
                    )
                )

                NotificationCenter.default.post(name: .mobileEventDidChange, object: updatedEvent.id)
                onCompleted?(updatedEvent)
                dismiss()

            case .editSeries(let series):
                let updatedSeries = try await apiClient.send(
                    APIClient.mobileUpdateEventSeries(
                        seriesID: series.id,
                        venueID: finalVenueID,
                        organizerID: finalOrganizerID,
                        title: trimmedTitle,
                        description: trimmedDescription.isEmpty ? nil : trimmedDescription,
                        coverImageURL: uploadedCoverURL ?? existingCoverImageURL,
                        removeCoverImage: uploadedCoverURL == nil && existingCoverImageURL == nil,
                        eventURL: eventURLValue,
                        startAt: startAt,
                        endAt: endDate,
                        address: finalAddress,
                        city: finalCity,
                        state: finalState,
                        categories: orderedSelectedCategories,
                        status: selectedStatus,
                        recurrence: eventSeriesRecurrenceRequest
                    )
                )

                NotificationCenter.default.post(name: .mobileEventDidChange, object: updatedSeries.firstEventId)
                onSeriesCompleted?()
                dismiss()
            }
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func uploadedCoverImageURLIfNeeded() async throws -> URL? {
        guard let imageData = selectedCoverImageData else { return nil }

        let folder: String
        switch mode {
        case .create:
            // Creation uploads after the event or series has its permanent ID.
            return nil
        case .edit(let event):
            folder = "events/\(event.id.uuidString.lowercased())/cover-images"
        case .editSeries(let series):
            folder = "event-series/\(series.id.uuidString.lowercased())/cover-images"
        }

        let uploadedImage = try await apiClient.send(
            APIClient.mobileUploadImage(
                imageData: imageData,
                folder: folder,
                fileName: "cover-image.jpg"
            )
        )

        return uploadedImage.url
    }

    private var navigationTitle: String {
        switch mode {
        case .create:
            return isCreatingEventSeries ? "Create Event Series" : "Create Event"
        case .edit:
            return "Edit Event"
        case .editSeries:
            return "Edit Event Series"
        }
    }

    private var submitButtonTitle: String {
        switch mode {
        case .create:
            return isCreatingEventSeries ? "Create Series" : "Create"
        case .edit, .editSeries:
            return "Save"
        }
    }

    private var failureAlertTitle: String {
        switch mode {
        case .create:
            return isCreatingEventSeries ? "Couldn't Create Event Series" : "Couldn't Create Event"
        case .edit:
            return "Couldn't Save Event"
        case .editSeries:
            return "Couldn't Save Event Series"
        }
    }

    private var isCreatingEventSeries: Bool {
        if case .create = mode {
            return creationKind == .eventSeries
        }

        return false
    }

    private var isEditingEventSeries: Bool {
        if case .editSeries = mode {
            return true
        }

        return false
    }

    private var isSeriesForm: Bool {
        isCreatingEventSeries || isEditingEventSeries
    }

    private var coverImagePlaceholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.secondary)

            Text("Add a cover image")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)

            Text("JPG or PNG up to 4 MB")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
    }

    private static func prefilledPlace(
        from event: EventFeedItem,
        kind: PlacePickerKind
    ) -> PlaceDetail? {
        switch kind {
        case .venue:
            guard
                let id = event.venueID,
                let slug = event.venueSlug,
                let name = event.venueName
            else {
                return nil
            }

            return PlaceDetail(
                id: id,
                type: .venue,
                slug: slug,
                name: name,
                aliases: [],
                description: nil,
                logoImageURL: event.venueLogoImageURL,
                coverImageURL: nil,
                address: event.address,
                city: event.city,
                state: event.state,
                website: nil,
                instagram: nil,
                hours: nil,
                categories: event.categories,
                categoryLabels: event.categoryLabels,
                updatedAt: event.updatedAt,
                isFollowed: event.isFollowed,
                events: [],
                pastEvents: []
            )

        case .organizer:
            guard
                let id = event.organizerID,
                let slug = event.organizerSlug,
                let name = event.organizerName
            else {
                return nil
            }

            return PlaceDetail(
                id: id,
                type: .organizer,
                slug: slug,
                name: name,
                aliases: [],
                description: nil,
                logoImageURL: event.organizerLogoImageURL,
                coverImageURL: nil,
                address: event.address,
                city: event.city,
                state: event.state,
                website: nil,
                instagram: nil,
                hours: nil,
                categories: event.categories,
                categoryLabels: event.categoryLabels,
                updatedAt: event.updatedAt,
                isFollowed: event.isFollowed,
                events: [],
                pastEvents: []
            )
        }
    }

    private static func prefilledPlace(
        from series: MobileEventSeriesDetail,
        kind: PlacePickerKind
    ) -> PlaceDetail? {
        switch kind {
        case .venue:
            guard
                let id = series.venueID,
                let slug = series.venueSlug,
                let name = series.venueName
            else {
                return nil
            }

            return PlaceDetail(
                id: id,
                type: .venue,
                slug: slug,
                name: name,
                aliases: [],
                description: nil,
                logoImageURL: series.venueLogoImageURL,
                coverImageURL: nil,
                address: series.address,
                city: series.city,
                state: series.state,
                website: nil,
                instagram: nil,
                hours: nil,
                categories: series.categories,
                categoryLabels: series.categoryLabels,
                updatedAt: nil,
                events: [],
                pastEvents: []
            )

        case .organizer:
            guard
                let id = series.organizerID,
                let slug = series.organizerSlug,
                let name = series.organizerName
            else {
                return nil
            }

            return PlaceDetail(
                id: id,
                type: .organizer,
                slug: slug,
                name: name,
                aliases: [],
                description: nil,
                logoImageURL: series.organizerLogoImageURL,
                coverImageURL: nil,
                address: series.address,
                city: series.city,
                state: series.state,
                website: nil,
                instagram: nil,
                hours: nil,
                categories: series.categories,
                categoryLabels: series.categoryLabels,
                updatedAt: nil,
                events: [],
                pastEvents: []
            )
        }
    }

    private var orderedSelectedCategories: [String] {
        viewModel.categories
            .map(\.key)
            .filter { selectedCategoryKeys.contains($0) }
    }

    private var eventSeriesRecurrenceRequest: MobileEventSeriesRecurrenceRequest {
        let daysOfWeek: [Int]?
        switch recurrenceFrequency {
        case .daily:
            daysOfWeek = nil
        case .weekly:
            daysOfWeek = recurrenceDaysOfWeek.sorted()
        case .monthly:
            daysOfWeek = [weekdayIndex(for: startAt)]
        }

        return MobileEventSeriesRecurrenceRequest(
            frequency: recurrenceFrequency,
            interval: recurrenceInterval,
            daysOfWeek: daysOfWeek,
            untilDate: hasSeriesEndDate
                ? Self.iso8601FractionalFormatter.string(from: endOfDay(seriesEndDate))
                : nil
        )
    }

    private var titleSuggestionsQueryKey: String {
        [
            selectedVenue?.id.uuidString ?? "no-venue",
            title.trimmingCharacters(in: .whitespacesAndNewlines),
        ].joined(separator: "|")
    }

    @ViewBuilder
    private var titleSuggestionsView: some View {
        let titleQuery = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let visibleSuggestions = viewModel.titleSuggestions.filter {
            $0.title.caseInsensitiveCompare(titleQuery) != .orderedSame
        }

        if selectedVenue != nil && !titleQuery.isEmpty {
            if viewModel.isLoadingTitleSuggestions {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(AppTheme.accentBlue)
                    Text("Looking up previous event names...")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } else if !visibleSuggestions.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(visibleSuggestions) { suggestion in
                        Button {
                            applyTitleSuggestion(suggestion)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(AppTheme.accentBlue)

                                Text(suggestion.title)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Spacer(minLength: 8)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func loadTitleSuggestions() async {
        guard let venueID = selectedVenue?.id else {
            viewModel.clearTitleSuggestions()
            return
        }

        let query = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            viewModel.clearTitleSuggestions()
            return
        }

        try? await Task.sleep(for: .milliseconds(180))

        guard !Task.isCancelled,
              selectedVenue?.id == venueID,
              title.trimmingCharacters(in: .whitespacesAndNewlines) == query
        else {
            return
        }

        await viewModel.loadTitleSuggestions(
            venueID: venueID,
            query: query,
            using: apiClient
        )
    }

    private func applyTitleSuggestion(_ suggestion: MobileEventTitleSuggestion) {
        isApplyingTitleSuggestion = true
        title = suggestion.title
        isApplyingTitleSuggestion = false
        applySuggestedTimes(startAt: suggestion.startAt, endAt: suggestion.endAt)
        shouldAutoApplyVenueHours = false
        viewModel.clearTitleSuggestions()
    }

    private func applySuggestedTimes(startAt suggestedStartAt: Date, endAt suggestedEndAt: Date?) {
        let calendar = scheduleCalendar
        let selectedDateComponents = calendar.dateComponents([.year, .month, .day], from: startAt)
        let suggestedStartTimeComponents = calendar.dateComponents([.hour, .minute, .second], from: suggestedStartAt)

        var nextStartComponents = DateComponents()
        nextStartComponents.year = selectedDateComponents.year
        nextStartComponents.month = selectedDateComponents.month
        nextStartComponents.day = selectedDateComponents.day
        nextStartComponents.hour = suggestedStartTimeComponents.hour
        nextStartComponents.minute = suggestedStartTimeComponents.minute
        nextStartComponents.second = suggestedStartTimeComponents.second

        guard let nextStartAt = calendar.date(from: nextStartComponents) else {
            return
        }

        startAt = nextStartAt

        if let suggestedEndAt {
            let dayOffset = calendar.dateComponents(
                [.day],
                from: calendar.startOfDay(for: suggestedStartAt),
                to: calendar.startOfDay(for: suggestedEndAt)
            ).day ?? 0
            let suggestedEndTimeComponents = calendar.dateComponents([.hour, .minute, .second], from: suggestedEndAt)
            let endDate = calendar.date(byAdding: .day, value: dayOffset, to: nextStartAt) ?? nextStartAt
            let selectedEndDateComponents = calendar.dateComponents([.year, .month, .day], from: endDate)

            var nextEndComponents = DateComponents()
            nextEndComponents.year = selectedEndDateComponents.year
            nextEndComponents.month = selectedEndDateComponents.month
            nextEndComponents.day = selectedEndDateComponents.day
            nextEndComponents.hour = suggestedEndTimeComponents.hour
            nextEndComponents.minute = suggestedEndTimeComponents.minute
            nextEndComponents.second = suggestedEndTimeComponents.second

            if let nextEndAt = calendar.date(from: nextEndComponents), nextEndAt > nextStartAt {
                endAt = nextEndAt
                hasEndAt = true
            }
        } else {
            hasEndAt = false
        }
    }

    private var recurrenceIntervalLabel: String {
        let unit: String
        switch recurrenceFrequency {
        case .daily:
            unit = recurrenceInterval == 1 ? "day" : "days"
        case .weekly:
            unit = recurrenceInterval == 1 ? "week" : "weeks"
        case .monthly:
            unit = recurrenceInterval == 1 ? "month" : "months"
        }

        return "Every \(recurrenceInterval) \(unit)"
    }

    private var dailyRecurrenceSummary: String {
        "Repeats \(recurrenceInterval == 1 ? "every day" : "every \(recurrenceInterval) days")."
    }

    private var monthlyRecurrenceSummary: String {
        "Repeats on the \(monthlyPatternLabel(for: startAt)) of every \(recurrenceInterval == 1 ? "month" : "\(recurrenceInterval) months")."
    }

    private func applyDefaultRecurrenceDayIfNeeded() {
        guard recurrenceFrequency != .daily, recurrenceDaysOfWeek.isEmpty else {
            return
        }

        recurrenceDaysOfWeek = [weekdayIndex(for: startAt)]
    }
    private func cleaned(_ value: String?) -> String? {
        guard let value else {
            return nil
        }

        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var scheduleDateKey: Date {
        scheduleCalendar.startOfDay(for: startAt)
    }

    private var titleBinding: Binding<String> {
        Binding(
            get: { title },
            set: { newValue in
                title = newValue

                if !isApplyingTitleSuggestion {
                    shouldAutoApplyVenueHours = true
                }
            }
        )
    }

    private var startDateBinding: Binding<Date> {
        Binding(
            get: { startAt },
            set: { newDate in
                let previousStartAt = startAt
                let previousEndAt = endAt

                startAt = combineDate(newDate, withTimeFrom: previousStartAt)

                if hasEndAt && !shouldAutoApplyVenueHours {
                    let calendar = scheduleCalendar
                    let dayOffset = calendar.dateComponents(
                        [.day],
                        from: calendar.startOfDay(for: previousStartAt),
                        to: calendar.startOfDay(for: previousEndAt)
                    ).day ?? 0
                    let shiftedEndBaseDate = calendar.date(byAdding: .day, value: dayOffset, to: startAt) ?? startAt
                    endAt = combineDate(shiftedEndBaseDate, withTimeFrom: previousEndAt)
                }

                if isSeriesForm && recurrenceFrequency != .daily {
                    recurrenceDaysOfWeek = [weekdayIndex(for: startAt)]
                }

                if endAt < startAt {
                    endAt = startAt.addingTimeInterval(2 * 60 * 60)
                }
            }
        )
    }

    private var endDateBinding: Binding<Date> {
        Binding(
            get: { endAt },
            set: { newDate in
                endAt = combineDate(newDate, withTimeFrom: endAt)
            }
        )
    }

    private func applyVenueScheduleDefaults() {
        guard shouldAutoApplyVenueHours else {
            return
        }

        guard let dayHours = selectedVenue?.hours?.hours(for: startAt),
              !dayHours.closed
        else {
            return
        }

        if let openDate = date(for: dayHours.open, on: startAt) {
            startAt = openDate
        }

        if let closeDate = date(for: dayHours.close, on: startAt) {
            hasEndAt = true

            if closeDate >= startAt {
                endAt = closeDate
            } else if let nextDayClose = scheduleCalendar.date(byAdding: .day, value: 1, to: closeDate) {
                endAt = nextDayClose
            }
        }
    }

    private func date(for time: String, on baseDate: Date) -> Date? {
        let parts = time.split(separator: ":")
        guard parts.count == 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1])
        else {
            return nil
        }

        var components = scheduleCalendar.dateComponents([.year, .month, .day], from: baseDate)
        components.hour = hour
        components.minute = minute
        components.second = 0
        return scheduleCalendar.date(from: components)
    }

    private func combineDate(_ date: Date, withTimeFrom timeSource: Date) -> Date {
        let calendar = scheduleCalendar
        var dateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        let timeComponents = calendar.dateComponents([.hour, .minute, .second], from: timeSource)
        dateComponents.hour = timeComponents.hour
        dateComponents.minute = timeComponents.minute
        dateComponents.second = timeComponents.second
        return calendar.date(from: dateComponents) ?? date
    }

    private static let weekdayOptions: [(index: Int, shortLabel: String, fullLabel: String)] = [
        (0, "Sun", "Sunday"),
        (1, "Mon", "Monday"),
        (2, "Tue", "Tuesday"),
        (3, "Wed", "Wednesday"),
        (4, "Thu", "Thursday"),
        (5, "Fri", "Friday"),
        (6, "Sat", "Saturday"),
    ]

    private static let iso8601FractionalFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let ordinalLabels = ["First", "Second", "Third", "Fourth", "Fifth"]

    private func weekdayIndex(for date: Date) -> Int {
        scheduleCalendar.component(.weekday, from: date) - 1
    }

    private func monthlyPatternLabel(for date: Date) -> String {
        let weekday = weekdayIndex(for: date)
        let day = scheduleCalendar.component(.day, from: date)
        let ordinalIndex = min(max((day - 1) / 7, 0), Self.ordinalLabels.count - 1)
        let ordinal = Self.ordinalLabels[ordinalIndex]
        let weekdayLabel = Self.weekdayOptions.first { $0.index == weekday }?.fullLabel ?? "Day"
        return "\(ordinal) \(weekdayLabel)"
    }

    private func endOfDay(_ date: Date) -> Date {
        let calendar = scheduleCalendar
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: DateComponents(day: 1, second: -1), to: start) ?? date
    }

    private func deleteEvent() async {
        guard !isSubmitting else {
            return
        }

        guard case .edit(let event) = mode else {
            return
        }

        isSubmitting = true
        defer {
            isSubmitting = false
        }

        do {
            try await apiClient.send(APIClient.deleteMobileEvent(eventID: event.id))
            NotificationCenter.default.post(name: .mobileEventDidDelete, object: event.id)
            NotificationCenter.default.post(name: .mobileEventDidChange, object: event.id)
            dismiss()
        } catch {
            alertMessage = error.localizedDescription
            activeAlert = .error(error.localizedDescription)
        }
    }

    private func deleteEventSeries() async {
        guard !isSubmitting else {
            return
        }

        guard case .editSeries(let series) = mode else {
            return
        }

        isSubmitting = true
        defer {
            isSubmitting = false
        }

        do {
            _ = try await apiClient.send(APIClient.deleteMobileEventSeries(seriesID: series.id))
            NotificationCenter.default.post(name: .mobileEventDidChange, object: series.id)
            onSeriesCompleted?()
            dismiss()
        } catch {
            alertMessage = error.localizedDescription
            activeAlert = .error(error.localizedDescription)
        }
    }
}

private enum ActiveAlert: Identifiable {
    case error(String)
    case deleteConfirmation
    case deleteSeriesConfirmation

    var id: String {
        switch self {
        case .error(let message):
            return "error-\(message)"
        case .deleteConfirmation:
            return "deleteConfirmation"
        case .deleteSeriesConfirmation:
            return "deleteSeriesConfirmation"
        }
    }
}

struct PersistentFormField<Content: View>: View {
    let title: String
    let rowInsets: EdgeInsets
    @ViewBuilder let content: () -> Content

    init(
        _ title: String,
        rowInsets: EdgeInsets = EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16),
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.rowInsets = rowInsets
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            content()
        }
        .listRowInsets(rowInsets)
    }
}

struct ClearableInputField: View {
    let title: String
    let placeholder: String
    let rowInsets: EdgeInsets
    @Binding var text: String

    init(
        _ title: String,
        text: Binding<String>,
        placeholder: String = "",
        rowInsets: EdgeInsets = EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16)
    ) {
        self.title = title
        self.placeholder = placeholder
        self.rowInsets = rowInsets
        _text = text
    }

    var body: some View {
        PersistentFormField(title, rowInsets: rowInsets) {
            HStack(spacing: 8) {
                TextField(placeholder, text: $text)
                    .accessibilityLabel(title)

                if !text.isEmpty {
                    Button {
                        text = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear \(title.lowercased())")
                }
            }
        }
    }
}

@MainActor
private final class MobileEventCreationViewModel: ObservableObject {
    @Published private(set) var categories: [MobileCategoryOption] = []
    @Published private(set) var isLoadingCategories = false
    @Published private(set) var titleSuggestions: [MobileEventTitleSuggestion] = []
    @Published private(set) var isLoadingTitleSuggestions = false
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

    func loadTitleSuggestions(
        venueID: UUID,
        query: String,
        using apiClient: APIClient
    ) async {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            clearTitleSuggestions()
            return
        }

        isLoadingTitleSuggestions = true
        defer {
            isLoadingTitleSuggestions = false
        }

        do {
            let response = try await apiClient.send(
                APIClient.mobileEventTitleSuggestions(
                    venueID: venueID,
                    query: query
                )
            )
            titleSuggestions = response.suggestions
        } catch {
            titleSuggestions = []
        }
    }

    func clearTitleSuggestions() {
        titleSuggestions = []
        isLoadingTitleSuggestions = false
    }
}

private enum PlacePickerKind: String, Identifiable {
    case venue
    case organizer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .venue:
            return "Select Venue"
        case .organizer:
            return "Select Organizer"
        }
    }

    var type: PlaceListItem.PlaceType {
        switch self {
        case .venue:
            return .venue
        case .organizer:
            return .organizer
        }
    }

    var placeholderQuery: String {
        switch self {
        case .venue:
            return "Search venues"
        case .organizer:
            return "Search organizers"
        }
    }
}

private struct PlaceLookupSheet: View {
    let kind: PlacePickerKind
    let onSelect: (PlaceListItem) -> Void

    @Environment(\.apiClient) private var apiClient
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel: PlaceLookupViewModel
    @State private var query = ""

    init(kind: PlacePickerKind, onSelect: @escaping (PlaceListItem) -> Void) {
        self.kind = kind
        self.onSelect = onSelect
        _viewModel = StateObject(wrappedValue: PlaceLookupViewModel(type: kind.type))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(.white.opacity(0.65))

                            TextField(kind.placeholderQuery, text: $query)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(.white)
                                .textInputAutocapitalization(.words)
                                .autocorrectionDisabled()

                            if !query.isEmpty {
                                Button {
                                    query = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.4))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 50)
                        .background(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Color.white.opacity(0.08))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                        )
                        .padding(.horizontal, 16)
                        .padding(.top, 12)

                        content
                            .padding(.horizontal, 16)
                    }
                    .padding(.bottom, 10)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetActionButton(kind: .cancel) {
                        dismiss()
                    }
                }
            }
            .task(id: normalizedQuery) {
                await viewModel.load(
                    query: normalizedQuery,
                    using: apiClient
                )
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.isLoading && viewModel.places.isEmpty {
            NativeLoadingView(fillsAvailableSpace: false)
                .frame(maxWidth: .infinity, minHeight: 220)
        } else if viewModel.places.isEmpty {
            ContentUnavailableView {
                Label(kind.title, systemImage: kind.type == .venue ? "building.2" : "person.badge.plus")
            } description: {
                Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                     ? "Type to search for a place."
                     : "No results matched your search.")
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 240)
        } else {
            LazyVStack(spacing: 2) {
                ForEach(viewModel.places, id: \.listRowID) { place in
                    Button {
                        select(place)
                    } label: {
                        PlaceRowView(place: place, style: .plain)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var normalizedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func select(_ place: PlaceListItem) {
        onSelect(place)
        dismiss()
    }
}

@MainActor
private final class PlaceLookupViewModel: ObservableObject {
    enum Phase {
        case idle
        case loading
        case loaded
    }

    private static var cachedResponse: MobilePlacesResponse?
    private static var inFlightLoad: Task<MobilePlacesResponse, Error>?

    let type: PlaceListItem.PlaceType
    @Published private(set) var places: [PlaceListItem] = []
    @Published private(set) var phase: Phase = .idle
    private var activeQuery = ""

    var isLoading: Bool {
        phase == .loading
    }

    init(type: PlaceListItem.PlaceType) {
        self.type = type
    }

    func load(query: String, using apiClient: APIClient) async {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        activeQuery = normalizedQuery
        phase = .loading

        do {
            if normalizedQuery.isEmpty {
                let response: MobilePlacesResponse

                if let cachedResponse = Self.cachedResponse {
                    response = cachedResponse
                } else if let inFlightLoad = Self.inFlightLoad {
                    response = try await inFlightLoad.value
                    Self.cachedResponse = response
                } else {
                    let loadTask = Task {
                        try await apiClient.send(APIClient.mobilePlaces(limit: 50))
                    }
                    Self.inFlightLoad = loadTask
                    do {
                        response = try await loadTask.value
                        Self.cachedResponse = response
                    } catch {
                        Self.inFlightLoad = nil
                        throw error
                    }
                    Self.inFlightLoad = nil
                }

                guard activeQuery == normalizedQuery else {
                    return
                }

                places = response.places.filter { $0.type == type }
            } else {
                let response = try await apiClient.send(
                    APIClient.mobileSearch(query: normalizedQuery, limit: 20)
                )

                guard activeQuery == normalizedQuery else {
                    return
                }

                places = response.places.filter { $0.type == type }
            }
        } catch {
            guard activeQuery == normalizedQuery else {
                return
            }

            places = []
        }

        if activeQuery == normalizedQuery {
            phase = .loaded
        }
    }

    static func preload(using apiClient: APIClient) async {
        if cachedResponse != nil {
            return
        }

        if let inFlightLoad {
            _ = try? await inFlightLoad.value
            return
        }

        let loadTask = Task {
            try await apiClient.send(
                APIClient.mobilePlaces(limit: 50)
            )
        }
        inFlightLoad = loadTask

        do {
            cachedResponse = try await loadTask.value
        } catch {
            // Ignore preload failures; the picker can still load normally later.
        }

        inFlightLoad = nil
    }
}
