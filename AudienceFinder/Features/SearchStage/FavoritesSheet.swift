import SwiftUI

/// Modal sheet listing the user's favourite/watched Reddit threads for the
/// current project. Each row has open-on-reddit + a remove button.
struct FavoritesSheet: View {
    let favorites: [SearchResultRecord]
    let onRemove: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if favorites.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(favorites) { row($0) }
                    }
                    .padding(16)
                }
            }
        }
        .frame(width: 720, height: 560)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Favourites").font(.headline)
            Text("\(favorites.count) saved thread\(favorites.count == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "star")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.tertiary)
            Text("No favourites yet").font(.title3).fontWeight(.medium)
            Text("Tap the star on any thread card to save it here.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func row(_ result: SearchResultRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: result.platform.systemImage)
                        .font(.caption)
                    Text(result.displaySourceLabel)
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(Theme.chipForeground)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Theme.chipBackground, in: Capsule())

                HStack(spacing: 3) {
                    Image(systemName: "arrow.up").imageScale(.small)
                    Text("\(result.score)").font(.caption.weight(.medium))
                }
                .foregroundStyle(.secondary)

                if result.numComments > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "bubble.left.and.bubble.right").imageScale(.small)
                        Text("\(result.numComments)").font(.caption.weight(.medium))
                    }
                    .foregroundStyle(.secondary)
                }

                if let date = result.postCreatedUTC {
                    Text("·").font(.caption).foregroundStyle(.tertiary)
                    Text(date, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                Spacer(minLength: 0)

                if let url = result.url {
                    Link(destination: url) {
                        Image(systemName: "arrow.up.right.square")
                            .imageScale(.medium)
                            .foregroundStyle(Theme.chipForeground)
                    }
                    .buttonStyle(.borderless)
                    .help("Open thread on \(result.platform.hostLabel)")
                }

                Button {
                    onRemove(result.postID)
                } label: {
                    Image(systemName: "star.slash")
                        .imageScale(.medium)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Remove from favourites")
            }

            Text(result.title)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .themedCard()
    }
}
