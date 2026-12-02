import SwiftUI

enum RemoteImagePreferences {
    static let key = "inkdown.load-remote-images"
}

/// Remote images are opt-in so opening a shared note cannot silently reveal
/// the reader's IP address (or confirm that the note was opened).
struct RemoteImagePlaceholder: View {
    let width: CGFloat
    let height: CGFloat
    let onLoad: () -> Void

    var body: some View {
        Button(action: onLoad) {
            VStack(spacing: 5) {
                Image(systemName: "photo.badge.arrow.down")
                    .font(.system(size: 17, weight: .light))
                Text("Load remote image")
                    .font(.system(size: 10))
            }
            .foregroundStyle(Theme.secondaryInk)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(Theme.hairline.opacity(0.7), lineWidth: 0.7)
            )
        }
        .buttonStyle(.plain)
        .frame(width: max(60, width), height: max(44, height))
        .help("Remote images are not loaded automatically")
        .accessibilityLabel("Load remote image")
    }
}
