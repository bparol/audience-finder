import SwiftUI
import AppKit

/// Renders the captured request/response tree for the See Details sheet.
/// Top-level structure: a Search root (per-post buckets) + an LLM root.
struct SearchDetailsTree: View {
    let capture: WireRunCapture

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            searchSection
            llmSection
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Search section

    @ViewBuilder
    private var searchSection: some View {
        let grouped = Dictionary(grouping: capture.httpCalls, by: \.platform)
        let orderedPlatforms: [SearchPlatform] = [.reddit, .hackerNews].filter { grouped[$0] != nil }
        DisclosureGroup(isExpanded: .constant(true)) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(orderedPlatforms) { platform in
                    platformNode(platform: platform, calls: grouped[platform] ?? [])
                }
            }
            .padding(.leading, 16)
        } label: {
            Text("Search").font(.headline)
        }
    }

    private func platformNode(platform: SearchPlatform, calls: [HTTPWireCapture]) -> some View {
        let buckets = perPostBuckets(from: calls)
        let orphans = orphanedDiscoveryCalls(from: calls)
        return DisclosureGroup(isExpanded: .constant(true)) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(buckets) { bucket in
                    postNode(bucket)
                }
                if !orphans.isEmpty {
                    orphanedDiscoveryNode(calls: orphans)
                }
            }
            .padding(.leading, 16)
        } label: {
            Text("\(platform.title) HTTP").font(.subheadline).fontWeight(.semibold)
        }
    }

    private func postNode(_ bucket: PostBucket) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 4) {
                if let discovery = bucket.discovery {
                    discoveryCallNode(label: "Discovery · phrase: '\(displayPhrase(discovery))'", call: discovery)
                }
                if let extraction = bucket.extraction {
                    callNode(label: "Extraction", call: extraction)
                }
            }
            .padding(.leading, 12)
        } label: {
            HStack(spacing: 6) {
                Text("Post '\(bucket.postID)'").fontWeight(.medium)
                if let sub = bucket.subreddit {
                    Text("r/\(sub)").foregroundStyle(.secondary)
                }
            }
            .font(.callout)
        }
    }

    @ViewBuilder
    private func callNode(label: String, call: HTTPWireCapture) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 4) {
                requestNode(method: call.method, url: call.url)
                responseNode(statusCode: call.statusCode,
                             body: call.responseBody,
                             errorDescription: call.errorDescription)
            }
            .padding(.leading, 12)
        } label: {
            HStack(spacing: 6) {
                Text(label).font(.callout)
                StatusBadge(code: call.statusCode)
            }
        }
    }

    private func orphanedDiscoveryNode(calls: [HTTPWireCapture]) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(calls) { call in
                    discoveryCallNode(label: "Discovery · phrase: '\(displayPhrase(call))'", call: call)
                }
            }
            .padding(.leading, 12)
        } label: {
            Text("Phrase searches (no posts kept)")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    /// Same as `callNode` but Discovery responses get an additional Summary
    /// subsection listing the post titles Reddit returned (with subreddit and
    /// score), parsed out of the response JSON. Summary is hidden when the
    /// response isn't valid JSON or contains no posts (e.g., on 4xx/5xx).
    @ViewBuilder
    private func discoveryCallNode(label: String, call: HTTPWireCapture) -> some View {
        let summary = DiscoverySummary.parse(call.responseBody)
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 4) {
                if !summary.isEmpty {
                    DisclosureGroup("Summary · \(summary.count) post\(summary.count == 1 ? "" : "s")") {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(summary) { item in
                                discoverySummaryRow(item)
                            }
                        }
                        .padding(.leading, 12)
                    }
                }
                requestNode(method: call.method, url: call.url)
                responseNode(statusCode: call.statusCode,
                             body: call.responseBody,
                             errorDescription: call.errorDescription)
            }
            .padding(.leading, 12)
        } label: {
            HStack(spacing: 6) {
                Text(label).font(.callout)
                StatusBadge(code: call.statusCode)
            }
        }
    }

    private func discoverySummaryRow(_ item: DiscoverySummary.Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(item.title)
                .font(.caption)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            if let sub = item.subreddit {
                Text("r/\(sub)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if let score = item.score {
                Text("\(score) pts")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: - LLM section

    @ViewBuilder
    private var llmSection: some View {
        if !capture.llmCalls.isEmpty {
            DisclosureGroup(isExpanded: .constant(true)) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(capture.llmCalls) { llm in
                        llmCallNode(llm)
                    }
                }
                .padding(.leading, 16)
            } label: {
                Text(llmSectionLabel)
                    .font(.headline)
            }
        }
    }

    private var llmSectionLabel: String {
        let providers = Set(capture.llmCalls.map(\.providerID)).sorted()
        if providers.count == 1, let only = providers.first {
            return "LLM (\(capture.llmCalls.count) call\(capture.llmCalls.count == 1 ? "" : "s")) · \(only)"
        }
        return "LLM (\(capture.llmCalls.count) calls) · \(providers.joined(separator: " + "))"
    }

    private func llmCallNode(_ llm: LLMWireCapture) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                llmRequestNode(llm)
                responseNode(statusCode: llm.statusCode,
                             body: llm.responseBody,
                             errorDescription: llm.errorDescription)
            }
            .padding(.leading, 12)
        } label: {
            HStack(spacing: 6) {
                Text("\(llm.providerID) · \(llm.modelID)").font(.callout).fontWeight(.medium)
                StatusBadge(code: llm.statusCode)
            }
        }
    }

    private func llmRequestNode(_ llm: LLMWireCapture) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                Text("provider: \(llm.providerID) · model: \(llm.modelID) · maxTokens: \(llm.options.maxTokens) · temperature: \(String(format: "%.2f", llm.options.temperature))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let sys = llm.systemPrompt, !sys.isEmpty {
                    DisclosureGroup {
                        scrollableBody(sys)
                    } label: {
                        HStack(spacing: 6) {
                            Text("System prompt")
                            copyButton(sys)
                        }
                    }
                }
                ForEach(Array(llm.userMessages.enumerated()), id: \.offset) { idx, msg in
                    DisclosureGroup {
                        scrollableBody(msg)
                    } label: {
                        HStack(spacing: 6) {
                            Text("User message \(idx + 1)")
                            copyButton(msg)
                        }
                    }
                }
            }
            .padding(.leading, 12)
        } label: {
            Text("Request").font(.callout)
        }
    }

    // MARK: - Request / Response node helpers

    private func requestNode(method: String, url: URL) -> some View {
        let line = "\(method) \(url.absoluteString)"
        return DisclosureGroup {
            bodyText(line)
                .padding(.leading, 12)
        } label: {
            HStack(spacing: 6) {
                Text("Request").font(.callout)
                copyButton(line)
            }
        }
    }

    private func responseNode(statusCode: Int?, body: String, errorDescription: String?) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 4) {
                if let err = errorDescription {
                    Text("Error: \(err)")
                        .foregroundStyle(.red)
                        .font(.callout)
                }
                scrollableBody(PrettyJSON.format(body))
            }
            .padding(.leading, 12)
        } label: {
            HStack(spacing: 6) {
                Text("Response").font(.callout)
                StatusBadge(code: statusCode)
                copyButton(PrettyJSON.format(body))
            }
        }
    }

    /// Compact icon-only Copy button used on Request / Response /
    /// System-prompt / User-message labels. Writes `text` to the general
    /// pasteboard. `.buttonStyle(.borderless)` keeps the tap from toggling
    /// the surrounding DisclosureGroup.
    private func copyButton(_ text: String) -> some View {
        Button {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
        } label: {
            Image(systemName: "doc.on.doc")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help("Copy to clipboard")
    }

    /// Fixed 300pt-tall vertically scrollable container for any long body —
    /// Reddit listings, Claude responses, system prompts, or candidate
    /// user messages. Without a height cap these can run to thousands of
    /// lines and push everything else off screen. Text wraps within the
    /// view's width; selection preserved.
    private func scrollableBody(_ s: String) -> some View {
        ScrollView(.vertical, showsIndicators: true) {
            Text(s)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(nil)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
        }
        .frame(height: 300)
        .background(Color.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 4))
    }

    /// Inline monospaced body for short single-line content (request URLs).
    /// Wraps long URLs onto multiple lines rather than scrolling horizontally,
    /// so the entire URL is visible at a glance.
    private func bodyText(_ s: String) -> some View {
        Text(s)
            .font(.system(.caption, design: .monospaced))
            .textSelection(.enabled)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Grouping helpers

    struct PostBucket: Identifiable {
        let id: String              // = postID
        let postID: String
        let subreddit: String?
        let discovery: HTTPWireCapture?
        let extraction: HTTPWireCapture?
    }

    /// Pair each Extraction with the most-recent prior Discovery call. The
    /// recorder doesn't track which discovery produced which extraction
    /// (Discovery is per-phrase, 1:N posts), so this is a heuristic pairing
    /// based on call order — but it matches real flow since DiscoveryService
    /// runs each phrase to completion before ExtractionService consumes the
    /// resulting hits.
    private func perPostBuckets(from calls: [HTTPWireCapture]) -> [PostBucket] {
        var buckets: [String: PostBucket] = [:]
        var lastDiscovery: HTTPWireCapture? = nil
        for call in calls {
            switch call.kind {
            case .discovery:
                lastDiscovery = call
            case .extraction(let postID, let sourceLabel):
                buckets[postID] = PostBucket(
                    id: postID,
                    postID: postID,
                    subreddit: sourceLabel,
                    discovery: lastDiscovery,
                    extraction: call
                )
            case .userActivity, .threadContext:
                break
            }
        }
        return Array(buckets.values).sorted(by: { $0.postID < $1.postID })
    }

    /// Discovery calls that didn't produce an extraction (phrase returned 0
    /// useful posts, or maxPosts was hit first). Surfaced in their own node
    /// so nothing is silently dropped.
    private func orphanedDiscoveryCalls(from calls: [HTTPWireCapture]) -> [HTTPWireCapture] {
        var orphans: [HTTPWireCapture] = []
        var pending: HTTPWireCapture? = nil
        for call in calls {
            switch call.kind {
            case .discovery:
                if let p = pending { orphans.append(p) }
                pending = call
            case .extraction:
                pending = nil
            case .userActivity, .threadContext:
                break
            }
        }
        if let p = pending { orphans.append(p) }
        return orphans
    }

    private func displayPhrase(_ call: HTTPWireCapture) -> String {
        if case .discovery(let phrase) = call.kind { return phrase }
        return "(unknown)"
    }
}

// MARK: - StatusBadge

/// Inline pill rendering an HTTP status code with color coding.
/// Green for 2xx, orange for 3xx/4xx (including 429), red for 5xx and nil.
struct StatusBadge: View {
    let code: Int?

    var body: some View {
        Text(label)
            .font(.caption2)
            .fontWeight(.medium)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(background, in: Capsule())
            .foregroundStyle(.white)
    }

    private var label: String {
        guard let code else { return "failed" }
        let reason: String
        switch code {
        case 200: reason = "OK"
        case 201: reason = "Created"
        case 204: reason = "No Content"
        case 401: reason = "Unauthorized"
        case 403: reason = "Forbidden"
        case 404: reason = "Not Found"
        case 429: reason = "Too Many Requests"
        case 500: reason = "Internal Server Error"
        case 502: reason = "Bad Gateway"
        case 503: reason = "Service Unavailable"
        case 504: reason = "Gateway Timeout"
        default:  reason = "HTTP"
        }
        return "\(code) \(reason)"
    }

    private var background: Color {
        guard let code else { return .red }
        switch code {
        case 200..<300: return .green
        case 300..<500: return .orange
        default:        return .red
        }
    }
}
