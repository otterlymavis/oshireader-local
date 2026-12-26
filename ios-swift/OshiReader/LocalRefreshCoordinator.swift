import Foundation
import UIKit

enum LocalRefreshRequest: Equatable {
    case foreground
    case background
    case platform(String)

    static let backgroundMaximumAliases = 1

    var maxConcurrentTerms: Int {
        switch self {
        case .background: return 2
        case .foreground, .platform: return 3
        }
    }

    var maximumAliases: Int? {
        switch self {
        case .background: return Self.backgroundMaximumAliases
        case .foreground, .platform: return nil
        }
    }

    func platforms(subscribedPlatforms: [String]) -> Set<String> {
        switch self {
        case .platform(let platform):
            return Set(PlatformRegistry.normalizeIDs([platform]).filter { $0 != "custom" })
        case .foreground, .background:
            return Set(PlatformRegistry.normalizeIDs(subscribedPlatforms).filter { $0 != "custom" })
        }
    }

    func refreshesCustomURLs() -> Bool {
        switch self {
        case .platform(let platform):
            return PlatformRegistry.normalizeID(platform) == "custom"
        case .foreground, .background:
            return true
        }
    }
}

enum BackgroundRefreshUnit: Hashable {
    case source(term: WatchTerm, platform: String)
    case custom(CustomUrl)

    var traceLabel: String {
        switch self {
        case .source(_, let platform): return platform
        case .custom: return "custom"
        }
    }

    var stableID: String {
        switch self {
        case .source(let term, let platform): return "source|\(term.id)|\(platform)"
        case .custom(let url): return "custom|\(url.id)"
        }
    }
}

struct BackgroundRefreshPlan: Equatable {
    let units: [BackgroundRefreshUnit]
    let totalWorkCount: Int

    /// Builds a stable, rotating queue. Callers checkpoint one unit at a time
    /// and persist the cursor only after that unit's data and health status.
    static func make(
        terms: [WatchTerm],
        subscribedPlatforms: [String],
        customURLs: [CustomUrl] = [],
        lastCompletedUnitID: String? = nil,
        legacyCursor: Int = 0
    ) -> BackgroundRefreshPlan {
        let orderedPlatformIDs = PlatformRegistry.normalizeIDs(subscribedPlatforms)
            .filter { $0 != "custom" }
            .sorted()
        let availablePlatforms = Set(orderedPlatformIDs)
        let sourcesByTerm = terms.sorted { $0.id < $1.id }.map { term -> (WatchTerm, [String]) in
            let effective = IngestionService.effectivePlatforms(for: term, available: availablePlatforms)
            return (term, orderedPlatformIDs.filter(effective.contains))
        }
        let maximumSourceCount = sourcesByTerm.map { $0.1.count }.max() ?? 0
        let sourceUnits = (0..<maximumSourceCount).flatMap { sourceIndex in
            sourcesByTerm.compactMap { pair -> BackgroundRefreshUnit? in
                let (term, sources) = pair
                guard sourceIndex < sources.count else { return nil }
                return BackgroundRefreshUnit.source(term: term, platform: sources[sourceIndex])
            }
        }
        let customUnits = customURLs.sorted { $0.id < $1.id }.map(BackgroundRefreshUnit.custom)
        var units = [BackgroundRefreshUnit]()
        for index in 0..<max(sourceUnits.count, customUnits.count) {
            if index < sourceUnits.count { units.append(sourceUnits[index]) }
            if index < customUnits.count { units.append(customUnits[index]) }
        }
        guard !units.isEmpty else {
            return BackgroundRefreshPlan(units: [], totalWorkCount: 0)
        }
        let start: Int
        if let lastCompletedUnitID,
           let completedIndex = units.firstIndex(where: { $0.stableID == lastCompletedUnitID }) {
            start = (completedIndex + 1) % units.count
        } else {
            start = max(0, legacyCursor) % units.count
        }
        units = Array(units[start...]) + Array(units[..<start])
        return BackgroundRefreshPlan(units: units, totalWorkCount: units.count)
    }
}

enum BackgroundRefreshCheckpoint {
    // Only a store change invalidates a chunk. Lateness doesn't: the time is
    // already spent and the items are still good, while discarding them kept
    // the checkpoint on the same chunk so every later wake retried it and
    // fetched nothing (Oct 23–28 2026 with no slack; again Nov 2 with a
    // source 1.5s over). The run's budget check bounds the total time.
    static func isValid(sourceRevision: Int, currentRevision: Int) -> Bool {
        sourceRevision == currentRevision
    }
}

struct BackgroundRefreshNotificationBatch {
    private let suppressesNotifications: Bool
    private var candidateKeys: [String] = []
    private var candidateKeySet = Set<String>()

    init(feedWasEmptyAtStart: Bool) {
        suppressesNotifications = feedWasEmptyAtStart
    }

    mutating func capture(_ items: [FeedItem]) {
        guard !suppressesNotifications else { return }
        for item in items {
            let key = Self.key(for: item)
            if candidateKeySet.insert(key).inserted {
                candidateKeys.append(key)
            }
        }
    }

    func survivingItems(in finalFeed: [FeedItem]) -> [FeedItem] {
        guard !suppressesNotifications, !candidateKeys.isEmpty else { return [] }
        var finalItemsByKey = [String: FeedItem]()
        for item in finalFeed {
            finalItemsByKey[Self.key(for: item)] = item
        }
        return candidateKeys.compactMap { finalItemsByKey[$0] }
    }

    private static func key(for item: FeedItem) -> String {
        "\(item.id)::\(item.watch_term_keyword)"
    }
}

enum LocalRefreshCompletion: Equatable {
    case completed
    case cancelled
    case expired
    case failed
}

struct LocalRefreshResult: Equatable {
    let completion: LocalRefreshCompletion
    let addedCount: Int
    let sourceStatuses: [SourceRefreshStatus]
    let customRefreshCompleted: Bool
    let cappedWorkCount: Int

    init(
        completion: LocalRefreshCompletion,
        addedCount: Int,
        sourceStatuses: [SourceRefreshStatus],
        customRefreshCompleted: Bool,
        cappedWorkCount: Int = 0
    ) {
        self.completion = completion
        self.addedCount = addedCount
        self.sourceStatuses = sourceStatuses
        self.customRefreshCompleted = customRefreshCompleted
        self.cappedWorkCount = cappedWorkCount
    }

    var succeeded: Bool {
        completion == .completed && customRefreshCompleted
    }

    var wasPartial: Bool {
        completion != .completed || !customRefreshCompleted || hasSourceFailures || cappedWorkCount > 0
    }

    var hasSourceFailures: Bool { sourceStatuses.hasFailures }
}

/// Single owner for foreground and background local ingestion. A second
/// caller coalesces onto the active task instead of starting duplicate work.
@MainActor
final class LocalRefreshCoordinator: ObservableObject {
    static let shared = LocalRefreshCoordinator()

    @Published private(set) var isRefreshing = false
    private var activeTask: Task<LocalRefreshResult, Never>?
    private var activeRequest: LocalRefreshRequest?
    /// When the active refresh started; `BackgroundRefreshManager` uses it to
    /// tell a stranded refresh from one that is genuinely still running.
    private(set) var activeStartedAt: Date?
    /// Held for a foreground refresh so leaving the app mid-refresh gives it
    /// iOS's ~30s of background time to finish instead of being suspended
    /// half-done — a suspended refresh keeps `isRefreshing` set and makes
    /// every later background wake skip as "already covered".
    private var backgroundAssertion: UIBackgroundTaskIdentifier = .invalid
    private var generation = 0
    // A background wake is rare and the OS only grants ~30s total; leave
    // headroom under `BackgroundRefreshManager.operationDeadline` (25s) for
    // this loop, merging and alert scheduling; `maintainFiveChIndex` only
    // uses what's left of the budget afterwards. The loop's own continuation check below only starts a
    // chunk when the remaining budget can fit one more `backgroundUnitDeadline`,
    // so its wall time is bounded by `backgroundWorkBudget` itself, not
    // `backgroundWorkBudget + backgroundUnitDeadline`.
    // The budget is measured from the start of the whole background run —
    // measuring from after the (then up-front) 5ch maintenance let a run
    // spend 7s + 16s before merging and scheduling alerts even began,
    // overrunning the 25s operation deadline.
    private static let backgroundWorkBudget: TimeInterval = 16
    private static let backgroundUnitDeadline: TimeInterval = 7
    // Units normally return a few ms past the deadline; report only real overruns.
    private static let reportedUnitOverrun: TimeInterval = 0.25
    // Leftover-time 5ch index maintenance: skipped when less than this is
    // left, and one `fiveChSubjectLimiter` round (4 boards) when it runs.
    private static let minimumFiveChMaintenanceWindow: TimeInterval = 2
    private static let backgroundFiveChBoardCount = 4
    // Units are independent network fetches (one term+platform, or one custom
    // URL) — running several concurrently covers more of the rotation per
    // wake instead of serializing it, without changing the per-unit timeout
    // or the checkpointing granularity by more than a chunk. 4 is an upper
    // bound on units per chunk (so a run of zero-weight custom-URL units,
    // see `keywordWeight`, can't grow a chunk unbounded); the actual chunk
    // width is capped below by `IngestionService.sourceRequestLimiter`'s
    // capacity so this doesn't add real network concurrency beyond what the
    // app already allows elsewhere — it just stops a background wake from
    // leaving those slots idle. At ~2 chunks per wake (`backgroundWorkBudget`
    // / `backgroundUnitDeadline`), that's up to 8 rotation units checked per
    // wake instead of 4 (fewer when units carry keyword aliases).
    private static let backgroundConcurrentUnits = 4

    // How many `sourceRequestLimiter` acquisitions a unit's `ingestReport`
    // call can make at once: one task per search keyword (primary + up to
    // `LocalRefreshRequest.background.maximumAliases` aliases), all issued
    // concurrently (IngestionService.ingestReport's task group). `.custom`
    // units fetch via `NetworkManager` directly and never touch
    // `sourceRequestLimiter`, so they carry no weight here.
    // Internal and `nonisolated` (not `private`) — pure function of its
    // arguments, no actor-isolated state — so unit tests can call it
    // directly via `@testable import` without hopping onto the main actor.
    nonisolated static func keywordWeight(for unit: BackgroundRefreshUnit) -> Int {
        switch unit {
        case .source(let term, _):
            return IngestionService.searchKeywords(
                for: term,
                maximumAliases: LocalRefreshRequest.background.maximumAliases
            ).count
        case .custom:
            return 0
        }
    }

    /// End index (exclusive) of the next chunk starting at `unitIndex`: at
    /// most `backgroundConcurrentUnits` units, and no more than fit under
    /// `IngestionService.sourceRequestLimiter`'s capacity in total keyword
    /// weight — otherwise a chunk of alias-bearing terms can ask the shared
    /// limiter for more concurrent slots than it has, queue past
    /// `unitDeadline`, and bail out empty instead of ever attempting the
    /// request. Always admits at least one unit so a single unit heavier
    /// than the cap still makes progress.
    /// Internal and `nonisolated` (not `private`) — see `keywordWeight`.
    nonisolated static func chunkEnd(startingAt unitIndex: Int, in units: [BackgroundRefreshUnit]) -> Int {
        var end = unitIndex
        var weight = 0
        while end < units.count, end - unitIndex < backgroundConcurrentUnits {
            let unitWeight = keywordWeight(for: units[end])
            if end > unitIndex, weight + unitWeight > IngestionService.sourceRequestLimiter.capacity {
                break
            }
            weight += unitWeight
            end += 1
        }
        return end
    }

    private init() {}

    func refresh(_ request: LocalRefreshRequest = .foreground) async -> LocalRefreshResult {
        if let activeTask {
            if activeRequest == .background, request != .background {
                activeTask.cancel()
                _ = await activeTask.value
                return await refresh(request)
            }
            // A single-source (.platform) tap must actually fetch that source.
            // Coalescing it onto an unrelated in-flight refresh silently drops
            // it — the user taps a chip and nothing ever loads for it. Wait for
            // the active work to finish, then run this request's own pass.
            if case .platform = request, activeRequest != request {
                _ = await activeTask.value
                return await refresh(request)
            }
            return await activeTask.value
        }

        // A background run imports after its fetch loop instead: nothing may
        // run ahead of the loop or outside its budget.
        if request != .background { LocalDB.shared.importWidgetFeedItems() }
        isRefreshing = true
        activeStartedAt = Date()
        if request != .background { beginBackgroundAssertion() }
        RefreshDiagnostics.shared.begin()
        RefreshDiagnostics.shared.resetSourceStatuses()
        generation &+= 1
        let refreshGeneration = generation
        let profileID = LocalDB.shared.activeProfile.id

        let task = Task { @MainActor [weak self] in
            guard let self else {
                return LocalRefreshResult(completion: .failed, addedCount: 0, sourceStatuses: [], customRefreshCompleted: false)
            }
            let result = await self.perform(
                request,
                generation: refreshGeneration,
                profileID: profileID
            )
            let isCurrent = self.isCurrent(generation: refreshGeneration, profileID: profileID)
            let isSameProfile = LocalDB.shared.activeProfile.id == profileID
            // Cancellation intentionally invalidates the generation so stale
            // results cannot merge, but the task still owns the coordinator's
            // loading state. Always clear that state when this task exits.
            // A cancelled task on the same profile must finish diagnostics;
            // after a profile switch, the new profile's diagnostics must win.
            if isCurrent || isSameProfile {
                RefreshDiagnostics.shared.finish(
                    succeeded: result.succeeded,
                    addedCount: result.addedCount,
                    partial: result.wasPartial
                )
            }
            self.isRefreshing = false
            self.activeRequest = nil
            self.activeTask = nil
            self.activeStartedAt = nil
            self.endBackgroundAssertion()
            return result
        }
        activeTask = task
        activeRequest = request
        return await task.value
    }

    /// Starts only when no refresh is active. This closes the check/start
    /// race for background execution without allowing its deadline to attach
    /// to a foreground refresh that begins concurrently.
    func refreshIfIdle(_ request: LocalRefreshRequest) async -> LocalRefreshResult? {
        guard activeTask == nil else { return nil }
        return await refresh(request)
    }

    func cancel() {
        generation &+= 1
        activeTask?.cancel()
    }

    /// Cancels the active refresh and waits up to `seconds` for it to clear.
    /// For a refresh left over from before the app was suspended: it can only
    /// finish while the process runs, and a background wake that skips
    /// because of it ends before it gets that time. Returns whether the
    /// coordinator is idle afterwards.
    func cancelStrandedRefresh(waitingUpTo seconds: TimeInterval) async -> Bool {
        guard activeTask != nil else { return true }
        cancel()
        let giveUpAt = Date().addingTimeInterval(seconds)
        while activeTask != nil, Date() < giveUpAt {
            try? await Task.sleep(for: .milliseconds(100))
        }
        return activeTask == nil
    }

    private func beginBackgroundAssertion() {
        guard backgroundAssertion == .invalid else { return }
        backgroundAssertion = UIApplication.shared.beginBackgroundTask(withName: "LocalRefresh") { [weak self] in
            // iOS requires the assertion to end here; the cancelled refresh
            // then clears its state on its own.
            MainActor.assumeIsolated {
                self?.cancel()
                self?.endBackgroundAssertion()
            }
        }
    }

    private func endBackgroundAssertion() {
        guard backgroundAssertion != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundAssertion)
        backgroundAssertion = .invalid
    }

    private func perform(
        _ request: LocalRefreshRequest,
        generation: Int,
        profileID: UUID
    ) async -> LocalRefreshResult {
        if request == .background {
            return await performBackground(generation: generation, profileID: profileID)
        }
        let db = LocalDB.shared
        let activeTerms = db.terms.filter(\.is_active)
        let orderedTerms = RecentTermUsageStore.shared.priorityOrdered(activeTerms)
        let platforms = request.platforms(subscribedPlatforms: db.subscribedPlatforms)
        let refreshesCustomURLs = request.refreshesCustomURLs()
        let sourceRevision = db.dataRevision

        guard !orderedTerms.isEmpty, !platforms.isEmpty else {
            let customCompleted: Bool
            let customStatuses: [SourceRefreshStatus]
            let customAddedCount: Int
            var cappedWorkCount = 0
            if refreshesCustomURLs, !db.customUrls.isEmpty, isCurrent(generation: generation, profileID: profileID) {
                let custom = await refreshCustomURLs(
                    db: db,
                    sourceRevision: sourceRevision,
                    generation: generation,
                    profileID: profileID,
                    customURLs: db.customUrls
                )
                customCompleted = custom.completed
                customStatuses = custom.statuses
                customAddedCount = custom.addedCount
                cappedWorkCount += custom.cappedWorkCount
            } else {
                customCompleted = true
                customStatuses = []
                customAddedCount = 0
            }
            let aggregatedCustomStatuses: [SourceRefreshStatus]
            if !customStatuses.isEmpty, isCurrent(generation: generation, profileID: profileID) {
                RefreshDiagnostics.shared.recordSourceStatuses(customStatuses)
                aggregatedCustomStatuses = RefreshDiagnostics.shared.sourceStatuses
                RefreshDiagnostics.shared.recordCompletedSourceStatuses(aggregatedCustomStatuses)
            } else {
                aggregatedCustomStatuses = customStatuses
            }
            return LocalRefreshResult(
                completion: Task.isCancelled ? .cancelled : .completed,
                addedCount: customAddedCount,
                sourceStatuses: aggregatedCustomStatuses,
                customRefreshCompleted: customCompleted,
                cappedWorkCount: cappedWorkCount
            )
        }

        let reports = await ingest(
            terms: orderedTerms,
            platforms: platforms,
            sourceRevision: sourceRevision,
            request: request,
            db: db,
            generation: generation,
            profileID: profileID
        )
        var addedCount = reports.addedCount
        var sourceStatuses = reports.statuses
        var customCompleted = true
        var cappedWorkCount = 0
        if refreshesCustomURLs {
            if !Task.isCancelled, isCurrent(generation: generation, profileID: profileID) {
                let custom = await refreshCustomURLs(
                    db: db,
                    sourceRevision: sourceRevision,
                    generation: generation,
                    profileID: profileID,
                    customURLs: db.customUrls
                )
                customCompleted = custom.completed
                addedCount += custom.addedCount
                sourceStatuses.append(contentsOf: custom.statuses)
                cappedWorkCount += custom.cappedWorkCount
            } else {
                customCompleted = false
            }
        }

        guard isCurrent(generation: generation, profileID: profileID) else {
            return LocalRefreshResult(
                completion: .cancelled,
                addedCount: 0,
                sourceStatuses: sourceStatuses,
                customRefreshCompleted: false,
                cappedWorkCount: cappedWorkCount
            )
        }
        RefreshDiagnostics.shared.recordSourceStatuses(sourceStatuses)
        let aggregatedSourceStatuses = RefreshDiagnostics.shared.sourceStatuses
        RefreshDiagnostics.shared.recordCompletedSourceStatuses(aggregatedSourceStatuses)
        let completion: LocalRefreshCompletion = Task.isCancelled ? .cancelled : .completed
        return LocalRefreshResult(
            completion: completion,
            addedCount: addedCount,
            sourceStatuses: aggregatedSourceStatuses,
            customRefreshCompleted: customCompleted,
            cappedWorkCount: cappedWorkCount
        )
    }

    private func performBackground(generation: Int, profileID: UUID) async -> LocalRefreshResult {
        let runStartedAt = Date()
        let db = LocalDB.shared
        let sourceRevision = db.dataRevision
        let completedUnitKey = LocalProfileStore.defaultsKey("background_refresh.last_completed_unit_id", profileID: profileID)
        let legacyCursorKey = LocalProfileStore.defaultsKey("background_refresh.selection_cursor", profileID: profileID)
        let terms = RecentTermUsageStore.shared.priorityOrdered(db.terms.filter(\.is_active))
        let plan = BackgroundRefreshPlan.make(
            terms: terms,
            subscribedPlatforms: db.subscribedPlatforms,
            customURLs: db.customUrls,
            lastCompletedUnitID: UserDefaults.standard.string(forKey: completedUnitKey),
            legacyCursor: UserDefaults.standard.integer(forKey: legacyCursorKey)
        )
        guard !plan.units.isEmpty else {
            return LocalRefreshResult(completion: .completed, addedCount: 0, sourceStatuses: [], customRefreshCompleted: true)
        }

        let startedAt = Date()
        var completedCount = 0
        var addedCount = 0
        var customCompleted = true
        var didRecordSourceStatuses = false
        let cooldown = RefreshDiagnostics.shared.sourcesInCooldown()
        var notificationBatch = BackgroundRefreshNotificationBatch(feedWasEmptyAtStart: db.feedItems.isEmpty)

        var unitIndex = 0
        backgroundLoop: while unitIndex < plan.units.count {
            guard !Task.isCancelled,
                  isCurrent(generation: generation, profileID: profileID),
                  Date().timeIntervalSince(runStartedAt) + Self.backgroundUnitDeadline <= Self.backgroundWorkBudget
            else { break }

            let chunkEnd = Self.chunkEnd(startingAt: unitIndex, in: plan.units)
            let chunk = Array(plan.units[unitIndex..<chunkEnd])
            // Shared across the chunk: every member starts at the same instant,
            // so they share one fetch deadline rather than each getting its own
            // clock re-based on however long its predecessor took.
            let unitDeadline = Date(timeIntervalSinceNow: Self.backgroundUnitDeadline)
            let fetchStartedAt = BackgroundRunTrace.startPhase("fetch")

            let fetchResults: [Int: (items: [FeedItem], statuses: [SourceRefreshStatus], customCompleted: Bool)] =
                await withTaskGroup(
                    of: (offset: Int, items: [FeedItem], statuses: [SourceRefreshStatus], customCompleted: Bool).self
                ) { group in
                    for (offset, unit) in chunk.enumerated() {
                        group.addTask {
                            let result = await self.fetchBackgroundUnit(unit, db: db, cooldown: cooldown, unitDeadline: unitDeadline)
                            return (offset, result.items, result.statuses, result.customCompleted)
                        }
                    }
                    var collected: [Int: (items: [FeedItem], statuses: [SourceRefreshStatus], customCompleted: Bool)] = [:]
                    for await outcome in group {
                        collected[outcome.offset] = (outcome.items, outcome.statuses, outcome.customCompleted)
                        // Names a source that doesn't honour the deadline.
                        let overrun = Date().timeIntervalSince(unitDeadline)
                        if overrun > Self.reportedUnitOverrun {
                            BackgroundRunTrace.count("late_ms.\(chunk[outcome.offset].traceLabel)", Int(overrun * 1000))
                        }
                    }
                    return collected
                }
            BackgroundRunTrace.record("fetch", since: fetchStartedAt)

            // One combined check for the whole chunk in place of the former
            // per-unit checks — if it fails, nothing in this chunk merges and
            // the checkpoint doesn't advance past the last fully-committed chunk.
            guard !Task.isCancelled,
                  isCurrent(generation: generation, profileID: profileID),
                  BackgroundRefreshCheckpoint.isValid(
                      sourceRevision: sourceRevision,
                      currentRevision: db.dataRevision
                  )
            else { break backgroundLoop }

            let mergeStartedAt = BackgroundRunTrace.startPhase("merge_save")
            // One merge (and one feed-file write) per chunk, not per unit:
            // each merge re-sorts and re-caps the whole feed and the flush
            // encodes it synchronously, which on device cost ~0.5s per unit.
            // The checkpoint is chunk-granular already (see above).
            let unitResults = chunk.indices.compactMap { offset in
                fetchResults[offset].map { (unit: chunk[offset], result: $0) }
            }
            let itemBatches = unitResults.map(\.result.items).filter { !$0.isEmpty }
            let mergeResult = itemBatches.isEmpty
                ? LocalDB.FeedMergeResult(addedCount: 0, didMutate: false)
                : db.mergeItemsBatchedResult(
                    newItemsBatches: itemBatches,
                    sourceRevision: sourceRevision,
                    notificationHandler: { items, _ in
                        notificationBatch.capture(items)
                    }
                )
            if mergeResult.didMutate {
                db.flushPendingFeedItemsSave()
            }
            addedCount += mergeResult.addedCount
            customCompleted = customCompleted && unitResults.allSatisfy(\.result.customCompleted)
            let chunkStatuses = unitResults.flatMap(\.result.statuses)
            if !chunkStatuses.isEmpty {
                RefreshDiagnostics.shared.recordSourceStatuses(chunkStatuses)
                // `persist: false` — the health history is re-encoded and
                // written to UserDefaults once after the loop
                // (`flushPendingHealthRecords`) rather than on every chunk (O6).
                // `replacingRecordsSince: startedAt` makes each call rewrite
                // this refresh's records for the seen sources, so the final
                // in-memory state equals what a single end-of-loop call
                // produces.
                RefreshDiagnostics.shared.recordCompletedSourceStatuses(
                    RefreshDiagnostics.shared.sourceStatuses,
                    replacingRecordsSince: startedAt,
                    persist: false
                )
                didRecordSourceStatuses = true
            }
            completedCount += unitResults.count
            if let lastUnit = unitResults.last?.unit {
                UserDefaults.standard.set(lastUnit.stableID, forKey: completedUnitKey)
                UserDefaults.standard.removeObject(forKey: legacyCursorKey)
            }
            BackgroundRunTrace.record("merge_save", since: mergeStartedAt)
            unitIndex = chunkEnd
        }
        BackgroundRunTrace.count("units_completed", completedCount)
        BackgroundRunTrace.count("units_planned", plan.units.count)

        // O6: single end-of-refresh write of the health history, covering both
        // normal completion and an early `break` (deadline / cancellation).
        if didRecordSourceStatuses {
            RefreshDiagnostics.shared.flushPendingHealthRecords()
        }

        if !Task.isCancelled, isCurrent(generation: generation, profileID: profileID) {
            let importStartedAt = BackgroundRunTrace.startPhase("widget_import")
            let imported = db.importWidgetFeedItems { items, _ in notificationBatch.capture(items) }
            if imported > 0 { db.flushPendingFeedItemsSave() }
            addedCount += imported
            BackgroundRunTrace.record("widget_import", since: importStartedAt)
        }

        let notificationItems = notificationBatch.survivingItems(in: db.feedItems)
        if !Task.isCancelled,
           isCurrent(generation: generation, profileID: profileID),
           !notificationItems.isEmpty {
            let notifyStartedAt = BackgroundRunTrace.startPhase("notify")
            await NotificationManager.shared.notifyForNewItems(
                notificationItems,
                terms: db.terms,
                includeAttachments: false
            )
            BackgroundRunTrace.record("notify", since: notifyStartedAt)
        }
        BackgroundRunTrace.count("notification_items", notificationItems.count)

        // Local work only (no request), so a reminder can still be set for an
        // announcement this run found.
        if !Task.isCancelled, isCurrent(generation: generation, profileID: profileID) {
            let scheduleStartedAt = BackgroundRunTrace.startPhase("schedule")
            await db.updateSchedule()
            BackgroundRunTrace.record("schedule", since: scheduleStartedAt)
        }

        // The 5ch subject index is disposable cache maintenance, kept outside
        // source ingestion/status accounting. Background 5ch units search
        // Google News, not this index — it only pre-warms the next foreground
        // scan — so it gets whatever budget the fetches and alerts left over
        // instead of running first and crowding out source units.
        let fiveChDeadline = runStartedAt.addingTimeInterval(Self.backgroundWorkBudget)
        if !Task.isCancelled,
           isCurrent(generation: generation, profileID: profileID),
           fiveChDeadline.timeIntervalSinceNow >= Self.minimumFiveChMaintenanceWindow {
            let fiveChStartedAt = BackgroundRunTrace.startPhase("five_ch_index")
            await IngestionService.shared.maintainFiveChIndex(
                profileID: profileID,
                deadline: fiveChDeadline,
                boardCount: Self.backgroundFiveChBoardCount
            )
            BackgroundRunTrace.record("five_ch_index", since: fiveChStartedAt)
        }

        let completion: LocalRefreshCompletion = Task.isCancelled || !isCurrent(generation: generation, profileID: profileID)
            ? .cancelled
            : .completed
        return LocalRefreshResult(
            completion: completion,
            addedCount: addedCount,
            sourceStatuses: RefreshDiagnostics.shared.sourceStatuses,
            customRefreshCompleted: customCompleted,
            cappedWorkCount: max(0, plan.totalWorkCount - completedCount)
        )
    }

    private func ingest(
        terms: [WatchTerm],
        platforms: Set<String>,
        sourceRevision: Int,
        request: LocalRefreshRequest,
        db: LocalDB,
        generation: Int,
        profileID: UUID
    ) async -> (addedCount: Int, statuses: [SourceRefreshStatus]) {
        // Cooldown only applies to routine (foreground/background) refreshes.
        // .platform is the user explicitly tapping a source to fetch it now
        // — honor that override rather than silently no-op-ing for up to
        // cooldownDuration with no feedback.
        let skippedSourceIDs: Set<String>
        if case .platform = request {
            skippedSourceIDs = []
        } else {
            skippedSourceIDs = RefreshDiagnostics.shared.sourcesInCooldown()
        }
        return await withTaskGroup(of: IngestionReport.self, returning: (Int, [SourceRefreshStatus]).self) { group in
            var iterator = terms.makeIterator()
            var running = 0
            var batches = [[FeedItem]]()
            var statuses = [SourceRefreshStatus]()

            func add(_ term: WatchTerm) {
                group.addTask {
                    await IngestionService.shared.ingestReport(
                        term: term,
                        platforms: platforms,
                        maximumAliases: request.maximumAliases,
                        skippedSourceIDs: skippedSourceIDs,
                        fetchScope: request == .background ? .background : .foreground
                    )
                }
            }

            while running < request.maxConcurrentTerms, let term = iterator.next() {
                add(term)
                running += 1
            }

            for await report in group {
                if !report.items.isEmpty { batches.append(report.items) }
                statuses.append(contentsOf: report.sourceStatuses)
                running -= 1
                if !Task.isCancelled, let term = iterator.next() {
                    add(term)
                    running += 1
                }
            }

            let added: Int
            if isCurrent(generation: generation, profileID: profileID), !Task.isCancelled {
                added = batches.isEmpty ? 0 : db.mergeItemsBatched(newItemsBatches: batches, sourceRevision: sourceRevision)
            } else {
                added = 0
            }
            // Surface cooldown as its own status instead of the source
            // silently having no entry this cycle — recordSourceStatuses
            // below folds these into the diagnostics the export reads, so
            // "why isn't source X updating" shows a deliberate skip rather
            // than a stale leftover from before cooldown started.
            let cooldownStatuses = skippedSourceIDs.intersection(platforms).map {
                SourceRefreshStatus(id: $0, outcome: .cooldown, itemCount: 0, queryCount: 0)
            }
            return (added, statuses + cooldownStatuses)
        }
    }

    private func refreshCustomURLs(
        db: LocalDB,
        sourceRevision: Int,
        generation: Int,
        profileID: UUID,
        customURLs: [CustomUrl],
        requestTimeout: TimeInterval = 12
    ) async -> (completed: Bool, addedCount: Int, statuses: [SourceRefreshStatus], cappedWorkCount: Int) {
        guard !Task.isCancelled, isCurrent(generation: generation, profileID: profileID) else { return (false, 0, [], 0) }
        let fetched = await fetchCustomURLs(db: db, customURLs: customURLs, requestTimeout: requestTimeout)
        guard !Task.isCancelled, isCurrent(generation: generation, profileID: profileID) else { return (false, 0, [], 0) }
        let addedCount = fetched.items.isEmpty ? 0 : db.mergeItems(newItems: fetched.items, sourceRevision: sourceRevision)
        return (fetched.completed, addedCount, fetched.statuses, fetched.cappedWorkCount)
    }

    /// Fetches one background rotation unit. Called concurrently (one child
    /// task per chunk member) from `performBackground`'s task group — the
    /// `.source` branch calls `IngestionService.shared` directly with no
    /// actor-isolated state, and `.custom` awaits `self.fetchCustomURLs`,
    /// which briefly hops back onto the main actor around its own network
    /// await; either way the actual network wait happens off the main actor,
    /// so running several of these concurrently overlaps their real latency
    /// instead of serializing it.
    private func fetchBackgroundUnit(
        _ unit: BackgroundRefreshUnit,
        db: LocalDB,
        cooldown: Set<String>,
        unitDeadline: Date
    ) async -> (items: [FeedItem], statuses: [SourceRefreshStatus], customCompleted: Bool) {
        switch unit {
        case .source(let term, let platform):
            if cooldown.contains(platform) {
                return ([], [SourceRefreshStatus(id: platform, outcome: .cooldown, itemCount: 0, queryCount: 0)], true)
            }
            let report = await IngestionService.shared.ingestReport(
                term: term,
                platforms: [platform],
                maximumAliases: LocalRefreshRequest.background.maximumAliases,
                fetchScope: .background,
                transportAttemptLimit: 1,
                requestTimeoutCap: Self.backgroundUnitDeadline,
                requestDeadline: unitDeadline
            )
            return (report.items, report.sourceStatuses, true)
        case .custom(let customURL):
            let custom = await fetchCustomURLs(
                db: db,
                customURLs: [customURL],
                requestTimeout: max(0.1, unitDeadline.timeIntervalSinceNow)
            )
            return (custom.items, custom.statuses, custom.completed)
        }
    }

    private func fetchCustomURLs(
        db: LocalDB,
        customURLs: [CustomUrl],
        requestTimeout: TimeInterval
    ) async -> (completed: Bool, items: [FeedItem], statuses: [SourceRefreshStatus], cappedWorkCount: Int) {
        let allCustomUrlsCount = db.customUrls.count
        let wasCapped = customURLs.count < allCustomUrlsCount
        let customReport = await NetworkManager.shared.scrapeCustomUrlsReport(customURLs, requestTimeout: requestTimeout)
        let currentItems = db.currentCustomFeedItems(customReport.items)
        let outcome: SourceRefreshOutcome
        if !customReport.completed {
            outcome = .failed(.httpFailure)
        } else if !currentItems.isEmpty {
            outcome = .received
        } else {
            outcome = .noResults
        }
        let status = SourceRefreshStatus(
            id: "custom",
            outcome: outcome,
            itemCount: currentItems.count,
            queryCount: customURLs.count
        )
        return (
            customReport.completed,
            currentItems,
            [status],
            wasCapped ? max(0, allCustomUrlsCount - customURLs.count) : 0
        )
    }

    private func isCurrent(generation: Int, profileID: UUID) -> Bool {
        self.generation == generation && LocalDB.shared.activeProfile.id == profileID
    }
}
