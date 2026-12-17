import SwiftUI

// Semantic colors resolve to a near-black page and #1C1C1E surfaces in dark
// mode, with their native grouped-form equivalents in light mode.
enum AppFormStyle {
    static let pageBackground = Color(uiColor: .systemGroupedBackground)
    // Sheets elevate UIKit's grouped colors. Keep the dark input surface the
    // same #1C1C1E on pushed pages and presented sheets.
    static let inputBackground = Color(uiColor: UIColor { traits in
        if traits.userInterfaceStyle == .dark {
            return UIColor(red: 28 / 255, green: 28 / 255, blue: 30 / 255, alpha: 1)
        }
        return UIColor.secondarySystemGroupedBackground.resolvedColor(with: traits)
    })
    static let accent = AppTheme.accentBlue
    static let cornerRadius: CGFloat = 12
    static let labelSpacing: CGFloat = 8
    static let fieldSpacing: CGFloat = 24
    static let labelFont = Font.footnote.weight(.medium)
    static let navigationTitleFont = Font.title3.weight(.semibold)
    static let inputFont = Font.body
    static let helperFont = Font.caption
}

struct AppFormSection<Content: View>: View {
    let title: String
    var footer: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: AppFormStyle.labelSpacing) {
            if !title.isEmpty {
                Text(title)
                    .font(AppFormStyle.labelFont)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0, content: content)
                .background(AppFormStyle.inputBackground, in: RoundedRectangle(cornerRadius: AppFormStyle.cornerRadius))
                .clipShape(RoundedRectangle(cornerRadius: AppFormStyle.cornerRadius))
            if let footer {
                Text(footer)
                    .font(AppFormStyle.helperFont)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

}

// A standalone field with its label above the input surface.
struct AppFormField<Content: View>: View {
    let title: String
    var helper: String? = nil
    @ViewBuilder let content: () -> Content
    @ScaledMetric(relativeTo: .body) private var minimumHeight = 56

    var body: some View {
        VStack(alignment: .leading, spacing: AppFormStyle.labelSpacing) {
            Text(title)
                .font(AppFormStyle.labelFont)
                .foregroundStyle(.secondary)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 4)
                .frame(minHeight: minimumHeight - 16)
                .appFormInput()
            if let helper {
                Text(helper)
                    .font(AppFormStyle.helperFont)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AppFormRow<Content: View>: View {
    let title: String
    var isFocused = false
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var minimumHeight = 56

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: AppFormStyle.labelSpacing) {
                    label
                    content()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                HStack(spacing: 16) {
                    label
                        .layoutPriority(1)
                    content()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
        .font(AppFormStyle.inputFont)
        .foregroundStyle(.primary)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: minimumHeight)
        .tint(AppFormStyle.accent)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var label: some View {
        if !title.isEmpty {
            Text(title)
                .font(AppFormStyle.labelFont)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct AppFormSelectionRow: View {
    let title: String
    let value: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            AppFormRow(title: title) {
                HStack(spacing: 8) {
                    Text(value)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

struct AppFormSeparator: View {
    var body: some View {
        Divider()
            .padding(.leading, 16)
            .accessibilityHidden(true)
    }
}

private struct AppFormInputModifier: ViewModifier {
    let isFocused: Bool
    @ScaledMetric(relativeTo: .body) private var minimumHeight = 56

    func body(content: Content) -> some View {
        content
            .font(AppFormStyle.inputFont)
            .foregroundStyle(.primary)
            .tint(AppFormStyle.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: minimumHeight)
            .background(AppFormStyle.inputBackground, in: RoundedRectangle(cornerRadius: AppFormStyle.cornerRadius))
            .overlay {
                if isFocused {
                    RoundedRectangle(cornerRadius: AppFormStyle.cornerRadius)
                        .strokeBorder(AppFormStyle.accent, lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
    }
}

extension View {
    func appFormInput(isFocused: Bool = false) -> some View {
        modifier(AppFormInputModifier(isFocused: isFocused))
    }
}
