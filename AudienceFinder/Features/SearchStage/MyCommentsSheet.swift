import SwiftUI

/// Modal sheet listing the user's recent Reddit comments — reads from the
/// unified user-comment cache on the view model, so it stays current whether
/// the cache was last updated by "Refresh my comments" or by a per-thread
/// "Refresh thread".
struct MyCommentsSheet: View {
    let comments: [Comment]
    let username: String?
    let fetchedAt: Date?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if comments.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(comments) { commentRow($0) }
                    }
                    .padding(16)
                }
            }
        }
        .frame(width: 720, height: 560)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("My recent comments").font(.headline)
            if let username, let fetchedAt {
                Text("u/\(username) · \(comments.count) comment\(comments.count == 1 ? "" : "s") · updated \(fetchedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.tertiary)
            Text("Nothing loaded yet").font(.title3).fontWeight(.medium)
            Text("Hit \"Load my comments\" in the Search header first.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func commentRow(_ c: Comment) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if c.platform == .reddit, let sub = subreddit(from: c.permalink) {
                    Text("r/\(sub)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.chipForeground)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.chipBackground, in: Capsule())
                } else if c.platform == .hackerNews {
                    Text("HN")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.chipForeground)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.chipBackground, in: Capsule())
                }
                Text("score \(c.score)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("·").font(.caption).foregroundStyle(.tertiary)
                Text(c.createdUTC, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Spacer(minLength: 0)
                if let perma = c.permalink,
                   let url = PermalinkURL.absolute(platform: c.platform, permalink: perma).flatMap(URL.init(string:)) {
                    Link(destination: url) {
                        Image(systemName: "arrow.up.right.square")
                            .imageScale(.medium)
                            .foregroundStyle(Theme.chipForeground)
                    }
                    .buttonStyle(.borderless)
                    .help("Open this comment on \(c.platform.hostLabel)")
                }
            }
            Text(c.body)
                .font(.callout)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .themedCard()
    }

    private func subreddit(from permalink: String?) -> String? {
        guard let permalink else { return nil }
        let parts = permalink.split(separator: "/")
        guard let rIdx = parts.firstIndex(of: "r"),
              parts.indices.contains(rIdx + 1) else { return nil }
        return String(parts[rIdx + 1])
    }
}
