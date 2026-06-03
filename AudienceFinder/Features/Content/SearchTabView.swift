import SwiftUI
import AppKit

/// The Search tab — Discovery + Extraction + Quote-selection results.
/// Hosts a platform picker (Reddit / Hacker News). Reddit is the only
/// platform currently wired; Hacker News shows an "under development"
/// placeholder. The chosen platform persists across launches via
/// `@AppStorage`.
struct SearchTabView: View {
    let project: ProjectRecord
    let container: AppContainer
    let onProjectChanged: () -> Void

    @StateObject private var viewModel: SearchStageViewModel
    @StateObject private var phrasesStore: ProjectPhrasesStore
    @ObservedObject private var redditAuth: RedditAuthService
    /// Which quote's "Select phrases" popover is currently open. Only one
    /// popover at a time — keeps the answer area uncluttered.
    @State private var openPhrasePickerQuoteID: UUID?
    @AppStorage("audiencefinder.search.lastPlatform") private var selectedPlatformRaw: String = SearchPlatform.reddit.rawValue
    @Environment(\.openSettings) private var openSettings

    /// Per-thread "Your replies" section collapsed state (default expanded).
    @State private var collapsedReplyPostIDs: Set<String> = []
    @State private var showingMyCommentsSheet = false
    @State private var showingFavoritesSheet = false
    @State private var showingDetails = false
    @AppStorage("audiencefinder.search.hideResolved") private var hideResolved: Bool = false
    @AppStorage("audiencefinder.search.currentTimeRange") private var currentTimeRangeRaw: String = TimeRange.week.rawValue
    @AppStorage("audiencefinder.search.pastTimeRange") private var pastTimeRangeRaw: String = TimeRange.all.rawValue

    /// Time-range options for the per-section picker.
    ///
    /// For the **current** section the value is passed as the Reddit `t`
    /// search parameter — `redditT` maps rawValue directly. No post-fetch
    /// time filter is applied; Reddit already scoped the results.
    ///
    /// For the **past** section the value drives a post-fetch filter on stored
    /// `SearchResultRecord` rows (their timestamps may span multiple prior
    /// searches with different time windows).
    enum TimeRange: String, CaseIterable, Identifiable {
        case day
        case week
        case month
        case year
        case all

        var id: String { rawValue }
        var title: String {
            switch self {
            case .day:   return "1d"
            case .week:  return "1w"
            case .month: return "1m"
            case .year:  return "1y"
            case .all:   return "All"
            }
        }
        /// Reddit `t` parameter value (rawValue is already the right string).
        var redditT: String { rawValue }
        /// Cutoff in seconds for the past-section post-fetch filter, or nil (.all).
        var cutoffSeconds: TimeInterval? {
            switch self {
            case .day:   return 86_400
            case .week:  return 7 * 86_400
            case .month: return 30 * 86_400
            case .year:  return 365 * 86_400
            case .all:   return nil
            }
        }
    }

    private var currentTimeRange: TimeRange { TimeRange(rawValue: currentTimeRangeRaw) ?? .week }
    private var pastTimeRange:    TimeRange { TimeRange(rawValue: pastTimeRangeRaw)    ?? .all }

    private var currentTimeRangeBinding: Binding<TimeRange> {
        Binding(get: { TimeRange(rawValue: currentTimeRangeRaw) ?? .week },
                set: { currentTimeRangeRaw = $0.rawValue })
    }
    private var pastTimeRangeBinding: Binding<TimeRange> {
        Binding(get: { TimeRange(rawValue: pastTimeRangeRaw) ?? .all },
                set: { pastTimeRangeRaw = $0.rawValue })
    }

    /// Sort current results by virality descending, applying the hide-resolved
    /// filter only. No time filter — the search was already scoped at the
    /// Reddit query level via `t=<timeWindow>`.
    private func sortedCurrentResults(_ results: [SearchResultRecord]) -> [SearchResultRecord] {
        let resolvedFiltered = hideResolved
            ? results.filter { !viewModel.isResolved($0) }
            : results
        return resolvedFiltered.sorted(by: { a, b in
            let aOwn = viewModel.userReplies(in: a).count
            let bOwn = viewModel.userReplies(in: b).count
            return Self.viralityScore(a, excludingUserReplies: aOwn)
                 > Self.viralityScore(b, excludingUserReplies: bOwn)
        })
    }

    /// Apply (a) Hide-resolved, (b) the past-section time-range filter, then
    /// sort by virality descending. Freshness is measured by the newest
    /// qualified activity on the thread — see `latestActivityDate(for:)` — so
    /// an old post that's still attracting selected comments stays in a tight
    /// time window. Items with no usable timestamp are dropped when a range is
    /// active; "All" preserves them.
    private func filteredSortedPastResults(_ results: [SearchResultRecord], timeRange: TimeRange) -> [SearchResultRecord] {
        let resolvedFiltered = hideResolved
            ? results.filter { !viewModel.isResolved($0) }
            : results
        let timeFiltered: [SearchResultRecord]
        if let cutoff = timeRange.cutoffSeconds {
            let now = Date()
            timeFiltered = resolvedFiltered.filter {
                guard let fresh = Self.latestActivityDate(for: $0) else { return false }
                return now.timeIntervalSince(fresh) <= cutoff
            }
        } else {
            timeFiltered = resolvedFiltered
        }
        return timeFiltered.sorted(by: { a, b in
            let aOwn = viewModel.userReplies(in: a).count
            let bOwn = viewModel.userReplies(in: b).count
            return Self.viralityScore(a, excludingUserReplies: aOwn)
                 > Self.viralityScore(b, excludingUserReplies: bOwn)
        })
    }

    /// Newest qualified activity on the thread: the latest `createdUTC` across
    /// all of Claude's selected quotes, fallback to the post's own timestamp.
    /// This lets an old viral post with a fresh qualified comment survive a
    /// tight time window — the filter tracks "is there new audience voice
    /// here?" rather than "when was the post written?".
    static func latestActivityDate(for r: SearchResultRecord) -> Date? {
        var candidates: [Date] = []
        if let d = r.postCreatedUTC { candidates.append(d) }
        for q in r.quotes {
            if let d = q.createdUTC { candidates.append(d) }
        }
        return candidates.max()
    }

    /// Heuristic for "if I reply now, how many eyeballs will see my comment?"
    /// Three multiplicative components:
    ///   1. Engagement velocity — score/hr + 5·comments/hr (active discussion
    ///      = active readers; comments worth more than upvotes for reach). The
    ///      user's own replies are subtracted from the comment count first so
    ///      your own engagement doesn't game the score.
    ///   2. Recency multiplier — peaks 6–48h. Brand-new posts haven't proven
    ///      themselves; old posts are off the front page.
    ///   3. Sweet-spot multiplier — peaks at 50–500 score. Below that there's
    ///      no audience; above that your comment is buried in the noise.
    static func viralityScore(_ r: SearchResultRecord, excludingUserReplies userReplyCount: Int) -> Double {
        let ageHours: Double
        if let date = r.postCreatedUTC {
            ageHours = max(1, Date().timeIntervalSince(date) / 3600)
        } else {
            ageHours = 168 // 7d fallback for older runs that don't have a date
        }

        let othersComments  = max(0, r.numComments - userReplyCount)
        let scorePerHour    = Double(r.score) / ageHours
        let commentsPerHour = Double(othersComments) / ageHours
        let velocity        = scorePerHour + commentsPerHour * 5.0

        let recencyMult: Double
        switch ageHours {
        case ..<1:    recencyMult = 0.30
        case ..<6:    recencyMult = 0.70
        case ..<24:   recencyMult = 1.00
        case ..<72:   recencyMult = 0.70
        case ..<168:  recencyMult = 0.40
        default:      recencyMult = 0.15
        }

        let scoreSpotMult: Double
        switch r.score {
        case ..<10:      scoreSpotMult = 0.40
        case 10..<50:    scoreSpotMult = 0.70
        case 50..<500:   scoreSpotMult = 1.00
        case 500..<2000: scoreSpotMult = 0.70
        default:         scoreSpotMult = 0.40
        }

        return velocity * recencyMult * scoreSpotMult
    }

    init(project: ProjectRecord,
         container: AppContainer,
         onProjectChanged: @escaping () -> Void) {
        self.project = project
        self.container = container
        self.onProjectChanged = onProjectChanged
        _viewModel = StateObject(wrappedValue: SearchStageViewModel(projectID: project.id, container: container))
        _phrasesStore = StateObject(wrappedValue: ProjectPhrasesStore(projectID: project.id))
        _redditAuth = ObservedObject(wrappedValue: container.redditAuth)
    }

    private var selectedPlatform: SearchPlatform {
        get { SearchPlatform(rawValue: selectedPlatformRaw) ?? .reddit }
    }

    private var platformBinding: Binding<SearchPlatform> {
        Binding(
            get: { SearchPlatform(rawValue: selectedPlatformRaw) ?? .reddit },
            set: { selectedPlatformRaw = $0.rawValue }
        )
    }

    var body: some View {
        let _ = AppLog.ui.info("SearchTabView.body — platform=\(selectedPlatformRaw, privacy: .public) busy=\(viewModel.isBusy, privacy: .public) runResults=\(viewModel.run?.results.count ?? 0, privacy: .public) past=\(viewModel.pastResults.count, privacy: .public)")
        VStack(alignment: .leading, spacing: Theme.sectionGap) {
            PlatformPicker(selected: platformBinding)
            platformContent
        }
        .padding(Theme.paneInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task {
            AppLog.ui.info("SearchTabView.task — load()")
            // Pick up any phrases added in the Settings sheet while we were
            // away — the @StateObject only init'd once with the original list.
            phrasesStore.reload()
            await viewModel.load()
            redditAuth.refresh()
            // Auto-fetch the user feed on appearance so we already know which
            // threads have been answered when the tab paints. This drives the
            // checkmark badge AND the default-collapsed state of answered quotes.
            if viewModel.feedFetchedAt == nil, viewModel.canRefreshActivity {
                AppLog.ui.info("SearchTabView.task — auto-loading user activity (platform-aware)")
                await viewModel.loadUserActivity()
            }
        }
    }

    // MARK: - Platform content pane (shared for Reddit and Hacker News)

    @ViewBuilder
    private var platformContent: some View {
        let currentResults = (viewModel.run?.results ?? []).filter { $0.platform == selectedPlatform }
        let pastResultsFiltered = viewModel.pastResults.filter { $0.platform == selectedPlatform }
        let hasCurrent = !currentResults.isEmpty
        let hasPast    = !pastResultsFiltered.isEmpty
        VStack(alignment: .leading, spacing: Theme.sectionGap) {
            header

            Group {
                if viewModel.isBusy {
                    running
                } else if !hasCurrent && !hasPast {
                    empty
                } else {
                    resultsList(current: currentResults, past: pastResultsFiltered)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let err = viewModel.errorText {
                VStack(alignment: .leading, spacing: 6) {
                    Text(err)
                        .font(.callout)
                        .foregroundStyle(.red)
                    if viewModel.canRetryLLMStage {
                        Button {
                            Task { await viewModel.retryLLMStage() }
                        } label: {
                            Label("Retry audience selection", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .help("Re-run the audience-selection step against the cached results already fetched.")
                    }
                }
                .padding(.vertical, 4)
            }

            Divider()
            bottomToolbar
        }
    }

    @ViewBuilder
    private var bottomToolbar: some View {
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            myCommentsButton
            if viewModel.feedFetchedAt != nil {
                Button {
                    showingMyCommentsSheet = true
                } label: {
                    Label("My last comments", systemImage: "list.bullet.rectangle")
                }
                .controlSize(.large)
            }
            Button {
                showingFavoritesSheet = true
            } label: {
                Label("Favourites\(viewModel.favorites.isEmpty ? "" : " (\(viewModel.favorites.count))")",
                      systemImage: "star")
            }
            .controlSize(.large)
            Button {
                hideResolved.toggle()
            } label: {
                Label(hideResolved ? "Show resolved" : "Hide resolved",
                      systemImage: hideResolved ? "eye" : "eye.slash")
            }
            .controlSize(.large)
            .help(hideResolved
                  ? "Currently hiding threads where every quote has been answered."
                  : "Hide threads where every quote has been answered.")
        }
    }

    // MARK: - Header

    private var header: some View {
        let currentResultsFiltered = (viewModel.run?.results ?? []).filter { $0.platform == selectedPlatform }
        let pastResultsFiltered = viewModel.pastResults.filter { $0.platform == selectedPlatform }
        let isTwoSection = !pastResultsFiltered.isEmpty
        let currentCount = currentResultsFiltered.count
        let currentCollapsed = isTwoSection && viewModel.isSectionCollapsed(Self.currentSectionID)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                platformSearchSectionTitle(
                    isTwoSection: isTwoSection,
                    count: currentCount,
                    isCollapsed: currentCollapsed
                )
                Spacer()
                timeRangePicker(binding: currentTimeRangeBinding,
                                helpText: "\(selectedPlatform.title) search time window.")
                runSearchButton
                Button {
                    showingDetails = true
                } label: {
                    Label("See Details", systemImage: "doc.text.magnifyingglass")
                }
                .controlSize(.large)
                .disabled(viewModel.lastWireCapture == nil)
                .help("Inspect the raw requests and responses from the most recent search.")
            }

            HStack(spacing: 10) {
                if let run = viewModel.run {
                    let platformResults = run.results.filter { $0.platform == selectedPlatform }
                    let quoteCount = platformResults.reduce(0) { $0 + $1.quotes.count }
                    Text("Last run \(run.ranAt.formatted(date: .abbreviated, time: .shortened)) · \(quoteCount) quote\(quoteCount == 1 ? "" : "s") across \(platformResults.count) thread\(platformResults.count == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if !viewModel.isBusy {
                    Text("Nothing yet — run a search to surface audience voice.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
        .sheet(isPresented: $showingMyCommentsSheet) {
            MyCommentsSheet(
                comments: viewModel.allCachedUserComments,
                username: viewModel.feedUsername,
                fetchedAt: viewModel.feedFetchedAt
            )
        }
        .sheet(isPresented: $showingFavoritesSheet) {
            FavoritesSheet(
                favorites: viewModel.favorites,
                onRemove: { postID in viewModel.removeFavorite(postID: postID) }
            )
        }
        .sheet(isPresented: $showingDetails) {
            if let capture = viewModel.lastWireCapture {
                SearchDetailsSheet(capture: capture)
            }
        }
    }

    /// The page-level search title doubles as the section header for the current
    /// results when past results exist. Adds a chevron + count and becomes
    /// click-to-toggle in that case. When past is empty, falls back to the
    /// original plain title — no chevron, no count.
    @ViewBuilder
    private func platformSearchSectionTitle(isTwoSection: Bool, count: Int, isCollapsed: Bool) -> some View {
        let titleText = "\(selectedPlatform.title) search"
        if isTwoSection {
            Button {
                viewModel.toggleSectionCollapsed(Self.currentSectionID)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .imageScale(.medium)
                        .foregroundStyle(.tertiary)
                    Text(titleText)
                        .font(.title3)
                        .fontWeight(.semibold)
                    Text("· \(count)")
                        .font(.title3)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isCollapsed ? "Expand current results" : "Collapse current results")
        } else {
            Text(titleText)
                .font(.title3)
                .fontWeight(.semibold)
        }
    }

    /// True when no prior run exists, OR the user re-approved Topics after
    /// the most recent run (meaning the existing results are stale and
    /// 'Re-run' would be misleading — there's nothing to re-run on the
    /// current Topics list).
    private var searchLooksFresh: Bool {
        guard let run = viewModel.run else { return true }
        guard let topicsApprovedAt = project.topicsApprovedAt else { return true }
        return topicsApprovedAt > run.ranAt
    }

    @ViewBuilder
    private var runSearchButton: some View {
        Button {
            let platform = selectedPlatform
            Task {
                await viewModel.runSearch(timeWindow: currentTimeRange.redditT, platform: platform)
                onProjectChanged()
            }
        } label: {
            Label(searchLooksFresh ? "Search" : "Re-run",
                  systemImage: "magnifyingglass")
        }
        .controlSize(.large)
        .disabled(viewModel.isBusy)
        .keyboardShortcut(.return, modifiers: [.command])
    }

    /// Help text for the "Load / Refresh my comments" button. Explains exactly
    /// which platform credential is missing when the button is disabled.
    private var activityRefreshHelpText: String {
        if viewModel.canRefreshActivity {
            return "Fetch your recent comments from connected platforms to mark threads you've already replied to."
        }
        let platforms = viewModel.platformsInProjectHistory()
        var missing: [String] = []
        if platforms.contains(.reddit), container.redditAuth.effectiveUsername == nil {
            missing.append("Reddit username (Settings → Connections → Reddit)")
        }
        if platforms.contains(.hackerNews), container.hnAccountStore.username == nil {
            missing.append("Hacker News username (Settings → Connections → Hacker News)")
        }
        if missing.isEmpty {
            return "No search history yet — run a search first."
        }
        return "Set your \(missing.joined(separator: " and ")) to enable this."
    }

    @ViewBuilder
    private var myCommentsButton: some View {
        Button {
            Task { await viewModel.loadUserActivity() }
        } label: {
            if viewModel.isLoadingUserActivity {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Loading…")
                }
            } else {
                Label(viewModel.feedFetchedAt == nil ? "Load my comments" : "Refresh my comments",
                      systemImage: viewModel.feedFetchedAt == nil ? "person.crop.circle.badge.questionmark" : "arrow.clockwise")
            }
        }
        .controlSize(.large)
        .disabled(viewModel.isLoadingUserActivity || !viewModel.canRefreshActivity)
        .help(activityRefreshHelpText)
    }

    // MARK: - Modes

    private var running: some View {
        VStack(spacing: 14) {
            ProgressView()
                .scaleEffect(0.9)
            Text(viewModel.progressNote.isEmpty ? "Working…" : viewModel.progressNote)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.tertiary)
            Text("Nothing here yet")
                .font(.title3)
                .fontWeight(.medium)
            Text("Click **Search** to pull \(selectedPlatform.title) posts matching your approved topics, then have Claude pick the genuine audience voice.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 480)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func resultsList(current: [SearchResultRecord], past: [SearchResultRecord]) -> some View {
        // Two-section world (past non-empty): both sections get a clickable
        // header with chevron + count, collapsed state persisted per project.
        // Single-section world (past empty): no headers — same UX as before.
        let isTwoSection = !past.isEmpty
        let currentCollapsed = isTwoSection && viewModel.isSectionCollapsed(Self.currentSectionID)
        let pastCollapsed    = viewModel.isSectionCollapsed(Self.pastSectionID)

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                // Current section: header lives up in `header` (the page title
                // "Reddit search" doubles as the section header + collapse
                // toggle when past is non-empty). So here we just render the
                // cards — or nothing, if the user collapsed the section.
                if !currentCollapsed {
                    ForEach(sortedCurrentResults(current)) { result in
                        threadCard(result: result)
                    }
                }
                if isTwoSection {
                    // Compute once so the header's count matches exactly what
                    // we render below — the time-range picker + hide-resolved
                    // toggle both shrink the list, and a stale total count
                    // misleads when filters are active.
                    let visiblePast = filteredSortedPastResults(past, timeRange: pastTimeRange)
                    sectionHeader(title: "PAST SEARCH RESULTS",
                                  count: visiblePast.count,
                                  isCollapsed: pastCollapsed,
                                  sectionID: Self.pastSectionID,
                                  topDivider: true,
                                  rangeBinding: pastTimeRangeBinding)
                    if !pastCollapsed {
                        ForEach(visiblePast) { result in
                            threadCard(result: result)
                        }
                    }
                }
            }
            .padding(.bottom, 24)
        }
    }

    private static let currentSectionID = "current"
    private static let pastSectionID    = "past"

    /// Clickable section header with chevron + count. Top-divider draws a
    /// subtle horizontal rule above the label — used to separate the past
    /// section from the current one.
    @ViewBuilder
    private func sectionHeader(title: String,
                                count: Int,
                                isCollapsed: Bool,
                                sectionID: String,
                                topDivider: Bool,
                                rangeBinding: Binding<TimeRange>? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if topDivider {
                Divider()
            }
            HStack(spacing: 8) {
                Button {
                    viewModel.toggleSectionCollapsed(sectionID)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .imageScale(.small)
                            .foregroundStyle(.tertiary)
                            .frame(width: 14)
                        Text("\(title) · \(count)")
                            .font(.caption2.weight(.semibold))
                            .tracking(0.8)
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isCollapsed ? "Expand \(title.lowercased())" : "Collapse \(title.lowercased())")
                Spacer(minLength: 0)
                if let rangeBinding {
                    timeRangePicker(binding: rangeBinding,
                                    helpText: "Filter \(title.lowercased()) to threads posted within this window.")
                }
            }
        }
        .padding(.top, topDivider ? 8 : 0)
    }

    /// Segmented time-range picker shared by the Current and Past sections.
    /// Sort is locked to virality descending; this is the only filter knob.
    @ViewBuilder
    private func timeRangePicker(binding: Binding<TimeRange>, helpText: String) -> some View {
        HStack(spacing: 4) {
            Text("Last").font(.caption2).foregroundStyle(.tertiary)
            Picker("Time range", selection: binding) {
                ForEach(TimeRange.allCases) { range in
                    Text(range.title).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 240)
            .tint(Theme.controlTint)
            .help(helpText)
        }
    }

    // MARK: - Cards

    @ViewBuilder
    private func threadCard(result: SearchResultRecord) -> some View {
        let isCollapsed = viewModel.isThreadCollapsed(result)
        VStack(alignment: .leading, spacing: 12) {
            metaRow(result: result)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Button {
                    viewModel.toggleThreadCollapsed(result)
                } label: {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .imageScale(.medium)
                        .foregroundStyle(.tertiary)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isCollapsed ? "Expand thread" : "Collapse thread")

                if viewModel.allQuotesAnswered(in: result) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                        .help("You've replied to every selected quote in this thread")
                }
                Text(result.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }

            if !isCollapsed {
                let quotesToRender = quotesIncludingSyntheticPost(for: result)
                if !quotesToRender.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(quotesToRender.enumerated()), id: \.element.id) { idx, quote in
                            if idx > 0 {
                                Divider().padding(.vertical, 10)
                            }
                            HStack(alignment: .top, spacing: 0) {
                                Rectangle()
                                    .fill(Theme.nestingRule)
                                    .frame(width: 2)
                                quoteRow(quote, result: result)
                                    .padding(.leading, 12)
                            }
                        }
                    }
                }
            }

            if !isCollapsed {
                let orphans = viewModel.orphanedUserReplies(in: result)
                if !orphans.isEmpty {
                    let grouped = Dictionary(grouping: orphans, by: { $0.parentID ?? "" })
                    ForEach(Array(grouped.keys), id: \.self) { parentID in
                        let replies = (grouped[parentID] ?? []).sorted(by: { $0.createdUTC > $1.createdUTC })
                        Divider().padding(.vertical, 10)
                        syntheticQuoteSection(parentID: parentID, replies: replies, result: result)
                    }
                }
            }
        }
        .themedCard(done: viewModel.isResolved(result))
    }

    /// Renders a parent comment (looked up in the loaded thread context) as a
    /// compact quote-style row, with the user's replies nested under it the
    /// same way replies-to-real-quotes are shown. When the parent is the post
    /// itself (top-level reply), the card header already shows the post title
    /// so we just render the reply rows.
    @ViewBuilder
    private func syntheticQuoteSection(parentID: String, replies: [Comment], result: SearchResultRecord) -> some View {
        if parentID == result.postID {
            // Top-level replies to the post — header already shows the title,
            // so just hand straight to the reply rows under the existing
            // nesting rule.
            HStack(alignment: .top, spacing: 0) {
                Rectangle().fill(Theme.nestingRule).frame(width: 2)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(replies) { reply in userReplyRow(reply) }
                }
                .padding(.leading, 12)
            }
        } else if let parent = viewModel.findComment(id: parentID, in: result) {
            // Synthetic parent: defaults collapsed since you've already replied
            // here. Override (chevron click) is persisted same as for real
            // quotes.
            let collapsed = viewModel.isCollapsed(quoteKey: parentID, defaultCollapsed: true)
            HStack(alignment: .top, spacing: 0) {
                Rectangle().fill(Theme.nestingRule).frame(width: 2)
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        viewModel.toggleCollapse(for: parentID, defaultCollapsed: true)
                    } label: {
                        syntheticParentHeader(parent: parent, isCollapsed: collapsed)
                    }
                    .buttonStyle(.plain)

                    if !collapsed {
                        Text(parent.body)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(replies) { reply in userReplyRow(reply) }
                }
                .padding(.leading, 12)
            }
        } else {
            // Parent comment not in our cache yet — hint the user to load thread
            // context, and show the reply alone so it's not silently dropped.
            HStack(alignment: .top, spacing: 0) {
                Rectangle().fill(Theme.nestingRule).frame(width: 2)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Reply to a comment that isn't loaded yet")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.tertiary)
                    Text("Click 'Load thread context' to bring it in.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    ForEach(replies) { reply in userReplyRow(reply) }
                }
                .padding(.leading, 12)
            }
        }
    }

    @ViewBuilder
    private func syntheticParentHeader(parent: Comment, isCollapsed: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                .imageScale(.small)
                .foregroundStyle(.tertiary)
                .frame(width: 12)
            // Synthetic-parent sections only exist because the user replied to
            // this comment, so the "you've replied" badge is always applicable
            // — mirrors the checkmark on real Claude-selected quotes.
            Image(systemName: "checkmark.seal.fill")
                .imageScale(.small)
                .foregroundStyle(.green)
                .help("You've replied to this specific quote")
            Image(systemName: "arrow.turn.down.right")
                .imageScale(.small)
                .foregroundStyle(.tertiary)
            if let author = parent.author {
                Text("u/\(author)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Text("·").font(.caption).foregroundStyle(.tertiary)
            }
            Text("score \(parent.score)")
                .font(.caption)
                .foregroundStyle(.tertiary)
            Text("·").font(.caption).foregroundStyle(.tertiary)
            Text(parent.createdUTC, format: .relative(presentation: .named))
                .font(.caption)
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
            if let perma = parent.permalink,
               let url = PermalinkURL.absolute(platform: parent.platform, permalink: perma).flatMap(URL.init(string:)) {
                Link(destination: url) {
                    Image(systemName: "arrow.up.right.square")
                        .imageScale(.small)
                        .foregroundStyle(Theme.chipForeground)
                }
                .buttonStyle(.borderless)
                .help("Open this comment on \(parent.platform.hostLabel)")
            }
        }
    }

    @ViewBuilder
    private func metaRow(result: SearchResultRecord) -> some View {
        HStack(spacing: 8) {
            subredditChip(result)
            scorePill(result.score)
            commentsPill(result.numComments, platform: result.platform)
            if let topic = result.matchedTopic {
                Text("via \u{201C}\(topic)\u{201D}")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
            Button {
                viewModel.toggleResolved(result)
            } label: {
                Image(systemName: viewModel.isResolved(result) ? "checkmark.square.fill" : "square")
                    .imageScale(.medium)
                    .foregroundStyle(viewModel.isResolved(result) ? Theme.chipForeground : Color.secondary)
            }
            .buttonStyle(.borderless)
            .help(viewModel.isResolved(result) ? "Mark as unresolved" : "Mark as resolved")

            Button {
                viewModel.toggleFavorite(result)
            } label: {
                Image(systemName: viewModel.isFavorited(result) ? "star.fill" : "star")
                    .imageScale(.medium)
                    .foregroundStyle(viewModel.isFavorited(result) ? Theme.chipForeground : Color.secondary)
            }
            .buttonStyle(.borderless)
            .help(viewModel.isFavorited(result) ? "Remove from favourites" : "Save to favourites")

            if result.platform == .reddit {
                threadContextButton(for: result)
            }
        }
    }

    @ViewBuilder
    private func quoteRow(_ quote: SelectedQuote, result: SearchResultRecord) -> some View {
        let isCollapsed = isQuoteCollapsed(quote, in: result)
        let userHasRepliedToThisQuote = !viewModel.userReplies(replyingTo: quote.itemID, in: result).isEmpty
        VStack(alignment: .leading, spacing: 8) {
            Button {
                toggleQuote(quote, in: result)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .imageScale(.small)
                        .foregroundStyle(.tertiary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                    if userHasRepliedToThisQuote {
                        Image(systemName: "checkmark.seal.fill")
                            .imageScale(.small)
                            .foregroundStyle(.green)
                            .help("You've replied to this specific quote")
                    }
                    Image(systemName: quote.kind == .post ? "bubble.left" : "arrow.turn.down.right")
                        .imageScale(.small)
                        .foregroundStyle(.tertiary)
                    if let author = quote.author {
                        Text("u/\(author)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    if quote.author != nil {
                        Text("·").font(.caption).foregroundStyle(.tertiary)
                    }
                    Text("score \(quote.score)")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    if let created = quote.createdUTC {
                        Text("·").font(.caption).foregroundStyle(.tertiary)
                        Text(created, format: .relative(presentation: .named))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 0)
                    if let perma = quote.permalink,
                       let url = PermalinkURL.absolute(platform: result.platform, permalink: perma).flatMap(URL.init(string:)) {
                        Link(destination: url) {
                            Image(systemName: "arrow.up.right.square")
                                .imageScale(.small)
                                .foregroundStyle(Theme.chipForeground)
                        }
                        .buttonStyle(.borderless)
                        .help(quote.kind == .post
                              ? "Open thread on \(result.platform.hostLabel)"
                              : "Open this comment on \(result.platform.hostLabel)")
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            let inlineReplies = viewModel.userReplies(replyingTo: quote.itemID, in: result)

            if !isCollapsed {
                Text(quote.body)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                rationaleCallout(quote: quote)

                // Once the user has posted a reply to this specific quote, hide
                // the draft-and-copy UI — the actual reply lives in the green
                // card below; no need to keep the staged answer around.
                if inlineReplies.isEmpty {
                    answerSection(quote: quote, result: result)
                }
            }

            if !inlineReplies.isEmpty {
                ForEach(inlineReplies) { reply in
                    userReplyRow(reply)
                }
            }
        }
    }

    /// Prepends a synthetic post-quote to the thread's selected-quote list when
    /// Claude didn't already pick the post. The synthetic quote gets a stable
    /// id derived from postID so its per-quote state (collapse, generated
    /// answer, length/tone) survives re-renders and launches.
    private func quotesIncludingSyntheticPost(for result: SearchResultRecord) -> [SelectedQuote] {
        let alreadyHasPost = result.quotes.contains { $0.kind == .post && $0.itemID == result.postID }
        if alreadyHasPost { return result.quotes }
        return [viewModel.syntheticPostQuote(for: result)] + result.quotes
    }

    private func defaultCollapsed(for quote: SelectedQuote, in result: SearchResultRecord) -> Bool {
        // Quotes you replied to directly default collapsed — you've handled
        // them, hide the body to declutter. The override (persisted on the VM)
        // lets you keep one expanded if you want to compare with your reply.
        !viewModel.userReplies(replyingTo: quote.itemID, in: result).isEmpty
    }

    private func isQuoteCollapsed(_ quote: SelectedQuote, in result: SearchResultRecord) -> Bool {
        viewModel.isCollapsed(quoteKey: quote.id.uuidString,
                               defaultCollapsed: defaultCollapsed(for: quote, in: result))
    }

    private func toggleQuote(_ quote: SelectedQuote, in result: SearchResultRecord) {
        viewModel.toggleCollapse(for: quote.id.uuidString,
                                  defaultCollapsed: defaultCollapsed(for: quote, in: result))
    }

    @ViewBuilder
    private func rationaleCallout(quote: SelectedQuote) -> some View {
        // No rationale for synthetic post-quotes (Claude didn't pick them), so
        // skip the callout entirely rather than render an empty box.
        if !quote.rationale.isEmpty {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "sparkle")
                    .imageScale(.small)
                    .foregroundStyle(Theme.chipForeground)
                Text(quote.rationale)
                    .font(.caption)
                    .italic()
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.calloutBackground, in: RoundedRectangle(cornerRadius: Theme.cornerRadiusS))
        }
    }

    @ViewBuilder
    private func answerSection(quote: SelectedQuote, result: SearchResultRecord) -> some View {
        let isGenerating = viewModel.generatingAnswerIDs.contains(quote.id)
        let existing = viewModel.generatedAnswers[quote.id]
        let mentionBinding = Binding<Bool>(
            get: { viewModel.mentionProduct(for: quote) },
            set: { viewModel.setMentionProduct($0, for: quote) }
        )
        let lengthBinding = Binding<AnswerLength>(
            get: { viewModel.length(for: quote) },
            set: { viewModel.setLength($0, for: quote) }
        )
        let toneBinding = Binding<AnswerTone>(
            get: { viewModel.tone(for: quote) },
            set: { viewModel.setTone($0, for: quote) }
        )

        VStack(alignment: .leading, spacing: 8) {
            // Controls row
            HStack(spacing: 14) {
                lengthPicker(binding: lengthBinding)
                tonePicker(binding: toneBinding)
                Toggle(isOn: mentionBinding) {
                    Text("Mention product").font(.caption)
                }
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .help("Off = reach-only reply that builds credibility without pitching the product.")
                Spacer(minLength: 0)
            }

            // Action row (matches Search-header button treatment)
            HStack(spacing: 10) {
                Button {
                    let phrases = selectedPhraseTexts(for: quote)
                    Task { await viewModel.generateAnswer(for: quote, in: result, phrases: phrases) }
                } label: {
                    if isGenerating {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Generating…")
                        }
                    } else {
                        Label(existing == nil ? "Generate answer" : "Regenerate",
                              systemImage: existing == nil ? "wand.and.stars" : "arrow.clockwise")
                    }
                }
                .controlSize(.large)
                .disabled(isGenerating)

                if let answer = existing, !answer.isEmpty {
                    Button {
                        copyToPasteboard(answer)
                    } label: {
                        Label("Copy answer", systemImage: "doc.on.doc")
                    }
                    .controlSize(.large)
                }

                if result.platform == .reddit {
                    refreshThreadButtonLarge(for: result)
                }

                selectPhrasesButton(for: quote)

                replyOnRedditButton(for: quote, result: result)

                Spacer(minLength: 0)
            }

            if let answer = existing, !answer.isEmpty {
                Text(answer)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.green.opacity(0.07), in: RoundedRectangle(cornerRadius: Theme.cornerRadiusS))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.cornerRadiusS)
                            .strokeBorder(Color.green.opacity(0.25), lineWidth: 1)
                    )
            }
        }
    }

    @ViewBuilder
    private func userRepliesSection(replies: [Comment],
                                     postID: String,
                                     title: String) -> some View {
        let isCollapsed = collapsedReplyPostIDs.contains(postID)
        VStack(alignment: .leading, spacing: 8) {
            Button {
                toggleReplies(postID)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .imageScale(.small)
                        .foregroundStyle(.tertiary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                    Image(systemName: "checkmark.seal.fill")
                        .imageScale(.small)
                        .foregroundStyle(.green)
                    Text("\(title) (\(replies.count))")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !isCollapsed {
                ForEach(replies) { reply in
                    userReplyRow(reply)
                }
            }
        }
    }

    @ViewBuilder
    private func userReplyRow(_ comment: Comment) -> some View {
        let scoreIsTraction = comment.score >= 2
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if let author = comment.author {
                    Text("u/\(author)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Text("·").font(.caption).foregroundStyle(.tertiary)
                if scoreIsTraction {
                    Text("score \(comment.score)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.18), in: Capsule())
                        .help("Got real traction — \(comment.score - 1) upvote\(comment.score - 1 == 1 ? "" : "s") beyond your own")
                } else {
                    Text("score \(comment.score)")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Text("·").font(.caption).foregroundStyle(.tertiary)
                // TimelineView ticks every 30s so the "just now / 1 minute ago"
                // label stays fresh and also recomputes immediately after any
                // refresh — Text(date, format: .relative) on its own evaluates
                // once and goes stale.
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    Text(comment.createdUTC, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
                if let perma = comment.permalink,
                   let url = PermalinkURL.absolute(platform: comment.platform, permalink: perma).flatMap(URL.init(string:)) {
                    Link(destination: url) {
                        Image(systemName: "arrow.up.right.square")
                            .imageScale(.small)
                            .foregroundStyle(Theme.chipForeground)
                    }
                    .buttonStyle(.borderless)
                    .help("Open this reply on \(comment.platform.hostLabel)")
                }
            }
            Text(comment.body)
                .font(.callout)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.green.opacity(0.07), in: RoundedRectangle(cornerRadius: Theme.cornerRadiusS))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cornerRadiusS)
                .strokeBorder(Color.green.opacity(0.25), lineWidth: 1)
        )
    }

    private func toggleReplies(_ postID: String) {
        if collapsedReplyPostIDs.contains(postID) {
            collapsedReplyPostIDs.remove(postID)
        } else {
            collapsedReplyPostIDs.insert(postID)
        }
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Texts (in the order the user picked them) for the phrases currently
    /// selected against `quote`. Lookup goes through the fresh PhrasesStore
    /// snapshot so a phrase deleted after selection silently drops out.
    private func selectedPhraseTexts(for quote: SelectedQuote) -> [String] {
        let ids = viewModel.selectedPhraseIDs(for: quote)
        guard !ids.isEmpty else { return [] }
        return phrasesStore.phrases
            .filter { ids.contains($0.id) }
            .map(\.text)
    }

    /// Final button in the action row — sends the user straight to the post or
    /// comment on the source platform to actually post their reply. Same URL as the
    /// per-quote arrow icon in the row header, surfaced as a large labeled
    /// action because copy-paste + open is the natural next step after Generate.
    @ViewBuilder
    private func replyOnRedditButton(for quote: SelectedQuote, result: SearchResultRecord) -> some View {
        if let perma = quote.permalink,
           let url = PermalinkURL.absolute(platform: result.platform, permalink: perma).flatMap(URL.init(string:)) {
            Link(destination: url) {
                Label("Reply", systemImage: "arrowshape.turn.up.left")
            }
            .controlSize(.large)
            .help(quote.kind == .post
                  ? "Open the thread on \(result.platform.hostLabel) to post your reply."
                  : "Open this comment on \(result.platform.hostLabel) to post your reply.")
        }
    }

    /// Fourth button in the answer-section action row. Only renders when the
    /// project has at least one saved phrase; click toggles a popover with a
    /// checkbox per phrase. Selection clears automatically after Generate.
    @ViewBuilder
    private func selectPhrasesButton(for quote: SelectedQuote) -> some View {
        if !phrasesStore.phrases.isEmpty {
            let count = viewModel.selectedPhraseIDs(for: quote).count
            Button {
                openPhrasePickerQuoteID = (openPhrasePickerQuoteID == quote.id) ? nil : quote.id
            } label: {
                Label("Select phrases (\(count))", systemImage: "text.badge.plus")
            }
            .controlSize(.large)
            .popover(isPresented: Binding(
                get: { openPhrasePickerQuoteID == quote.id },
                set: { isOn in if !isOn, openPhrasePickerQuoteID == quote.id { openPhrasePickerQuoteID = nil } }
            ), arrowEdge: .top) {
                phrasePickerPopover(for: quote)
            }
            .help("Pick saved phrases to weave into the next generated reply. Selection clears after Generate.")
        }
    }

    @ViewBuilder
    private func phrasePickerPopover(for quote: SelectedQuote) -> some View {
        let selected = viewModel.selectedPhraseIDs(for: quote)
        VStack(alignment: .leading, spacing: 8) {
            Text("Weave into the next reply")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            ForEach(phrasesStore.phrases) { phrase in
                Button {
                    viewModel.togglePhrase(phrase.id, for: quote)
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: selected.contains(phrase.id) ? "checkmark.square.fill" : "square")
                            .imageScale(.medium)
                            .foregroundStyle(selected.contains(phrase.id) ? Theme.chipForeground : Color.secondary)
                        Text(phrase.text)
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(minWidth: 280, idealWidth: 360, maxWidth: 440, alignment: .topLeading)
    }

    /// Same action as the threadContextButton in the card header, but styled to
    /// match the .controlSize(.large) "Copy answer" sibling. Useful inline after
    /// the user copied their reply and posted it on reddit — one click here and
    /// the green checkmark + Your-replies section update.
    @ViewBuilder
    private func refreshThreadButtonLarge(for result: SearchResultRecord) -> some View {
        let isLoading = viewModel.loadingThreadIDs.contains(result.postID)
        let hasContext = viewModel.threadContexts[result.postID] != nil
        Button {
            Task { await viewModel.loadThreadContext(for: result) }
        } label: {
            if isLoading {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Refreshing…")
                }
            } else {
                Label(hasContext ? "Refresh thread" : "Load thread",
                      systemImage: "arrow.clockwise")
            }
        }
        .controlSize(.large)
        .disabled(isLoading)
        .help("Re-fetch the full thread. Use after posting your reply on reddit.com — the green checkmark + Your-replies section update.")
    }

    @ViewBuilder
    private func lengthPicker(binding: Binding<AnswerLength>) -> some View {
        Picker("Length", selection: binding) {
            ForEach(AnswerLength.allCases) { length in
                Text("\(length.title) ~\(length.charTarget)")
                    .tag(length)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 280)
        .tint(Theme.controlTint)
        .help("Target length (characters). Claude usually lands within ~20%.")
    }

    @ViewBuilder
    private func tonePicker(binding: Binding<AnswerTone>) -> some View {
        Picker("Tone", selection: binding) {
            ForEach(AnswerTone.allCases) { tone in
                Text(tone.title).tag(tone)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 300)
        .tint(Theme.controlTint)
        .help("Banter = snappy/witty · Conversational = friendly default · Considered = measured/substantive")
    }

    // MARK: - Chips

    private func subredditChip(_ result: SearchResultRecord) -> some View {
        HStack(spacing: 4) {
            Image(systemName: result.platform.systemImage)
                .font(.caption)
            Text(result.displaySourceLabel)
                .font(.caption.weight(.medium))
        }
        .foregroundStyle(Theme.chipForeground)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Theme.chipBackground, in: Capsule())
    }

    private func scorePill(_ score: Int) -> some View {
        HStack(spacing: 3) {
            Image(systemName: "arrow.up")
                .imageScale(.small)
            Text("\(score)")
                .font(.caption.weight(.medium))
        }
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func commentsPill(_ count: Int, platform: SearchPlatform = .reddit) -> some View {
        if count > 0 {
            HStack(spacing: 3) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .imageScale(.small)
                Text("\(count)")
                    .font(.caption.weight(.medium))
            }
            .foregroundStyle(.secondary)
            .help("\(count) comment\(count == 1 ? "" : "s") on \(platform.hostLabel)")
        }
    }

    private func totalQuotes(_ run: SearchRunRecord) -> Int {
        run.results.reduce(0) { $0 + $1.quotes.count }
    }

    @ViewBuilder
    private func threadContextButton(for result: SearchResultRecord) -> some View {
        let isLoading = viewModel.loadingThreadIDs.contains(result.postID)
        let hasContext = viewModel.threadContexts[result.postID] != nil
        Button {
            Task { await viewModel.loadThreadContext(for: result) }
        } label: {
            if isLoading {
                HStack(spacing: 4) {
                    ProgressView().controlSize(.small)
                    Text("Loading…").font(.caption)
                }
            } else {
                HStack(spacing: 4) {
                    Image(systemName: hasContext ? "arrow.clockwise" : "text.bubble")
                        .imageScale(.small)
                    Text(hasContext ? "Refresh thread" : "Load thread context")
                        .font(.caption)
                }
            }
        }
        .buttonStyle(.borderless)
        .disabled(isLoading)
        .help("Fetch the full comment tree to detect deep replies and additional context.")
    }
}
