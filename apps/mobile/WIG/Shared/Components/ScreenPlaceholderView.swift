import SwiftUI

struct ScreenPlaceholderView: View {
    let title: String
    let systemImage: String
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(message)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.background.ignoresSafeArea())
        .navigationTitle(title)
        .toolbarBackground(AppTheme.background, for: .navigationBar)
    }
}

struct NativeLoadingView: View {
    var fillsAvailableSpace = true

    var body: some View {
        Group {
            if fillsAvailableSpace {
                indicator
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // Center page loading against the whole presentation, even
                    // when navigation or tab bars reserve different safe areas.
                    .ignoresSafeArea(.container)
            } else {
                indicator
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var indicator: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.regular)
                .tint(.white)

            Text("Loading…")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.64))
        }
    }
}

#Preview {
    NavigationStack {
        ScreenPlaceholderView(
            title: "Preview",
            systemImage: "square.and.pencil",
            message: "Reusable placeholder content appears here."
        )
    }
}
