// Uses Debug-only sample data (DemoData, demoMode).
#if DEBUG
import Foundation
import Observation
import Testing
@testable import PastportKit

private struct AlwaysUnlocked: Authenticating {
    func unlock(reason: String, graceMinutes: Int) async -> UnlockResult { .unlocked }
    func relock() {}
}

private struct NoPhotos: PhotoLibraryReading {
    func records(since: Date, limit: Int) async throws -> [PhotoRecord] { throw PhotoLibraryError.empty }
}

/// Streams the given updates, then either finishes or waits until it is cancelled.
private struct ScriptedAnswerer: TimelineAnswering {
    let updates: [TimelineAnswerProgress]
    var hangs = false

    func answer(_ question: String, evidence: TimelineEvidence) -> AsyncThrowingStream<TimelineAnswerProgress, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                for update in updates { continuation.yield(update) }
                if hangs {
                    while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
                    continuation.finish(throwing: CancellationError())
                } else {
                    continuation.finish()
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var raised = false
    func set() { lock.lock(); raised = true; lock.unlock() }
    var value: Bool { lock.lock(); defer { lock.unlock() }; return raised }
}

/// Holds callers until `open()`; lets a test pause a source mid-read.
private actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

private struct GatedPhotos: PhotoLibraryReading {
    let gate: Gate
    func records(since: Date, limit: Int) async throws -> [PhotoRecord] {
        await gate.wait()
        return [PhotoRecord(time: Date(), isScreenshot: false, labels: [])]
    }
}

@MainActor
private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(5)
    while !condition() {
        guard ContinuousClock.now < deadline else { Issue.record("Timed out"); return }
        try await Task.sleep(for: .milliseconds(5))
    }
}

/// Records the order of authenticate, access request and read.
private final class CallLog: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func add(_ item: String) { lock.lock(); items.append(item); lock.unlock() }
    var value: [String] { lock.lock(); defer { lock.unlock() }; return items }
}

private struct LoggedAuth: Authenticating {
    let log: CallLog
    var result: UnlockResult = .unlocked
    func unlock(reason: String, graceMinutes: Int) async -> UnlockResult { log.add("authenticate"); return result }
    func relock() {}
}

private struct LoggedPhotos: PhotoLibraryReading {
    let log: CallLog
    var failure: PhotoLibraryError?
    func records(since: Date, limit: Int) async throws -> [PhotoRecord] {
        log.add("read")
        if let failure { throw failure }
        return [PhotoRecord(time: Date(), isScreenshot: false, labels: [])]
    }
    func requestAccess() async { log.add("access") }
}

@MainActor
@Suite("Timeline model", .timeLimit(.minutes(1)))
struct TimelineModelTests {
    @Test func starterQuestionsOnlyOfferWhatTheDataCanAnswer() throws {
        let model = TimelineModel(history: DemoHistorySource(), authenticator: AlwaysUnlocked(),
                                  timelineAnswerer: ScriptedAnswerer(updates: []), appleIntelligenceReady: { false })
        #expect(model.starterQuestions.isEmpty)
        #expect(!model.hasContent)
        model.demoMode = true
        model.start()
        #expect(model.hasContent)
        #expect(model.starterQuestions.count == 4)
        #expect(model.starterQuestions.contains("How many booking pages did I visit?"))
        #expect(model.focusCards.map(\.focus).contains(.travel))
        // Counts agree with their nouns and never show raw inflection markup.
        let headlines = model.focusCards.map(\.headline)
        #expect(headlines.contains("2 booking pages"))
        #expect(headlines.allSatisfy { !$0.contains("^[") && !$0.contains("inflect") })
    }

    @Test func aSensitiveTopicIsNeverNamedOrCountedOnTheHomeCards() {
        let model = TimelineModel(history: DemoHistorySource(), authenticator: AlwaysUnlocked(),
                                  timelineAnswerer: ScriptedAnswerer(updates: []), appleIntelligenceReady: { false })
        let when = Date()
        func thread(_ term: String) -> IntentThread {
            IntentThread(term: term, related: [], queries: ["\(term) near me"], started: when, destinations: [], searchCount: 3)
        }
        model.threads = [thread("clinic"), thread("kyoto")]
        let research = model.focusCards.first { $0.focus == .research }
        #expect(research?.headline == "Kyoto")
        #expect(research?.detail.isEmpty == true)
        model.threads = [thread("clinic")]
        #expect(model.focusCards.contains { $0.focus == .research } == false)
    }

    private func phoneModel(_ answerer: ScriptedAnswerer) -> TimelineModel {
        TimelineModel(history: nil, photos: NoPhotos(), authenticator: AlwaysUnlocked(),
                      timelineAnswerer: answerer, appleIntelligenceReady: { false })
    }

    @Test func lockClearsEvidenceAndAnswersAndCanReloadOnlyFictionalData() async throws {
        let model = TimelineModel(history: DemoHistorySource(), screenshotReader: ScreenshotReader { _ in ["Receipt"] },
                                  authenticator: AlwaysUnlocked(),
                                  timelineAnswerer: ScriptedAnswerer(updates: []),
                                  appleIntelligenceReady: { false })
        model.demoMode = true
        model.start()
        #expect(!model.movements.isEmpty)
        model.readPhotos()
        #expect(model.photoEvents.count == 1)
        #expect(model.photoEvents.first?.photoCount == 1)
        #expect(model.photoEvents.first?.screenshotCount == 1)
        model.input = "Which sites do I visit most?"
        model.ask()
        try await waitUntil { model.turns.first?.status == .answered && !model.busy }
        #expect(model.turns.count == 1)
        #expect(model.turns.first?.answer.contains("guide.example (3)") == true)
        #expect(model.historyLoaded)
        #expect(!model.sites.isEmpty)
        model.selectFocus(.travel)
        #expect(model.historyFocus == .travel)
        model.addScreenshot(data: Data([0x1]), name: "Receipt")
        try await waitUntil { model.screenshots.count == 1 }
        let beforeLock = model.contentID
        model.lockAndClear()
        #expect(model.contentID != beforeLock)
        #expect(model.movements.isEmpty && model.threads.isEmpty && model.travel.isEmpty)
        #expect(model.photoEvents.isEmpty && model.themes.isEmpty && model.screenshots.isEmpty)
        #expect(model.turns.isEmpty && model.input.isEmpty)
        #expect(!model.busy)
        #expect(!model.historyLoaded && model.sites.isEmpty && model.trackerSignals.isEmpty)
        #expect(model.journeyReceipt == nil && model.suggestedQuestions.isEmpty)
        model.start() // Reappearing window must not repopulate cleared evidence.
        #expect(model.movements.isEmpty && model.photoEvents.isEmpty)
        model.loadTrail()
        #expect(!model.movements.isEmpty)
        #expect(model.status == "Demo data · no history read")
    }

    @Test func openingTheTimelineFromAnIntentOnAColdLaunchStaysLockedAndReadsNothing() async throws {
        let log = CallLog()
        let model = TimelineModel(history: nil, photos: LoggedPhotos(log: log), authenticator: LoggedAuth(log: log),
                                  timelineAnswerer: ScriptedAnswerer(updates: []), appleIntelligenceReady: { false })
        model.openTimeline() // The intent runs before the window appears.
        model.start()        // The window then appears.
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.isLocked && model.tab == .trail)
        #expect(model.photoEvents.isEmpty && model.screenshots.isEmpty && model.turns.isEmpty)
        #expect(!log.value.contains("authenticate") && !log.value.contains("read") && !log.value.contains("access"))
    }

    @Test func openingTheTimelineFromAnIntentClearsAnUnlockedSession() async throws {
        let log = CallLog()
        let model = TimelineModel(history: nil, photos: LoggedPhotos(log: log), authenticator: LoggedAuth(log: log),
                                  timelineAnswerer: ScriptedAnswerer(updates: []), appleIntelligenceReady: { false })
        model.start()
        model.readPhotos()
        try await waitUntil { !model.isLocked && !model.photoEvents.isEmpty }
        model.tab = .ask
        model.openTimeline()
        #expect(model.isLocked && model.tab == .trail)
        #expect(model.photoEvents.isEmpty && model.input.isEmpty)
    }

    @Test func askingFromSiriOnAColdLaunchStaysLockedAndReadsNothing() async throws {
        let (model, log) = lockedModel()
        model.openAsk(question: "  When was my last trip? ") // The intent runs before the window appears.
        model.start()
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.isLocked && model.tab == .ask)
        #expect(model.pendingQuestion == "When was my last trip?")
        #expect(model.turns.isEmpty && model.photoEvents.isEmpty)
        #expect(log.value.isEmpty, "nothing is authenticated, read or answered before the person unlocks")
    }

    @Test func askingFromSiriClearsAnUnlockedSession() async throws {
        let (model, _) = lockedModel()
        model.unlock()
        try await waitUntil { !model.isLocked && !model.photoEvents.isEmpty }
        model.openAsk(question: "How many photos?")
        #expect(model.isLocked && model.tab == .ask)
        #expect(model.photoEvents.isEmpty && model.turns.isEmpty)
        #expect(model.pendingQuestion == "How many photos?")
    }

    @Test func unlockingAsksTheWaitingQuestionOnce() async throws {
        let (model, log) = lockedModel()
        model.openAsk(question: "When was my last trip?")
        model.unlock()
        try await waitUntil { model.turns.count == 1 && !model.busy }
        #expect(log.value == ["authenticate", "access", "read"])
        #expect(model.turns.first?.prompt == "When was my last trip?")
        #expect(model.pendingQuestion == nil && model.input.isEmpty)
    }

    @Test func aFailedUnlockKeepsTheQuestionWaitingAndAnswersNothing() async throws {
        let (model, log) = lockedModel(auth: .cancelled)
        model.openAsk(question: "When was my last trip?")
        model.unlock()
        try await waitUntil { !model.busy && log.value.contains("authenticate") }
        #expect(model.isLocked && model.turns.isEmpty)
        #expect(model.pendingQuestion == "When was my last trip?")
        model.lockAndClear()
        #expect(model.pendingQuestion == nil, "lock clears the waiting question")
    }

    @Test func anEmptySiriQuestionWaitsForNothing() {
        let (model, _) = lockedModel()
        model.openAsk(question: "   ")
        #expect(model.pendingQuestion == nil && model.tab == .ask)
    }

    @Test func phoneHasNoHistoryAndOffersTimelineQuestions() {
        let model = phoneModel(ScriptedAnswerer(updates: []))
        model.start()
        #expect(!model.canReadHistory)
        #expect(model.evidenceSourceTitle == "Timeline")
        model.loadTrail()
        #expect(!model.historyLoaded && !model.busy)
        #expect(model.questions(for: .overview).allSatisfy { !$0.lowercased().contains("site") })
    }

    @Test func streamedAnswerShowsToolsUsed() async throws {
        let model = phoneModel(ScriptedAnswerer(updates: [
            TimelineAnswerProgress(text: "Photos show", toolsUsed: ["photo_activity"], source: .model),
            TimelineAnswerProgress(text: "Photos show one burst.", toolsUsed: ["photo_activity", "timeline_counts"], source: .model),
        ]))
        model.input = "What happened?"
        model.ask()
        try await waitUntil { model.turns.first?.status == .answered }
        let turn = try #require(model.turns.first)
        #expect(turn.answer == "Photos show one burst.")
        #expect(turn.toolsUsed == ["photo_activity", "timeline_counts"])
        #expect(turn.note == nil)
        #expect(!model.busy && !model.isAnswering)
    }

    @Test func stopKeepsPartialAnswerAndIgnoresLateUpdates() async throws {
        let model = phoneModel(ScriptedAnswerer(updates: [
            TimelineAnswerProgress(text: "Partial", toolsUsed: ["photo_activity"], source: .model),
        ], hangs: true))
        model.input = "What happened?"
        model.ask()
        try await waitUntil { model.turns.first?.answer == "Partial" }
        #expect(model.isAnswering)
        model.stopAnswer()
        #expect(model.turns.first?.status == .stopped)
        #expect(model.turns.first?.answer == "Partial")
        #expect(!model.busy && !model.isAnswering)
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.turns.first?.status == .stopped)
        #expect(model.turns.first?.answer == "Partial")
    }

    /// The composer shows Stop while `isAnswering`; a view reading it must hear when it ends.
    @Test func finishingAnAnswerNotifiesObserversOfIsAnswering() async throws {
        let model = phoneModel(ScriptedAnswerer(updates: [
            TimelineAnswerProgress(text: "Done.", source: .facts(reason: "Apple Intelligence is still downloading.")),
        ]))
        model.input = "What happened?"
        let changed = Flag()
        model.ask()
        #expect(model.isAnswering)
        withObservationTracking { _ = model.isAnswering } onChange: { changed.set() }
        try await waitUntil { model.turns.first?.status == .answered }
        #expect(!model.isAnswering)
        #expect(changed.value)
    }

    @Test func staleStoppedTaskDoesNotClearBusyForTheNextRead() async throws {
        let gate = Gate()
        let model = TimelineModel(history: nil, photos: GatedPhotos(gate: gate), authenticator: AlwaysUnlocked(),
                                  timelineAnswerer: ScriptedAnswerer(updates: [
                                      TimelineAnswerProgress(text: "Partial", source: .model),
                                  ], hangs: true),
                                  appleIntelligenceReady: { false })
        model.input = "What happened?"
        model.ask()
        try await waitUntil { model.turns.first?.answer == "Partial" }
        model.stopAnswer()
        model.readPhotos()
        #expect(model.busy)
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.busy, "the stopped answer's task must not end the photo read's busy state")
        await gate.open()
        try await waitUntil { !model.busy }
        #expect(model.photoEvents.count == 1)
    }

    @Test func photoStatusSaysScenesAreCheckedOnThePhoneAndNeverClaimsPhotosAreUnopened() async throws {
        let gate = Gate()
        await gate.open()
        let model = TimelineModel(history: nil, photos: GatedPhotos(gate: gate), authenticator: AlwaysUnlocked(),
                                  timelineAnswerer: ScriptedAnswerer(updates: []), appleIntelligenceReady: { false })
        model.readPhotos()
        try await waitUntil { !model.busy && !model.photoEvents.isEmpty }
        #expect(model.photoStatus.contains("scene labels"))
        #expect(!model.photoStatus.lowercased().contains("never"))
        #expect(!model.photoStatus.lowercased().contains("not inspected"))
    }

    // MARK: Unlock (slice 4)

    private func lockedModel(auth: UnlockResult = .unlocked, failure: PhotoLibraryError? = nil,
                             reader: ScreenshotReader = ScreenshotReader()) -> (TimelineModel, CallLog) {
        let log = CallLog()
        let model = TimelineModel(history: nil, photos: LoggedPhotos(log: log, failure: failure), screenshotReader: reader,
                                  authenticator: LoggedAuth(log: log, result: auth),
                                  timelineAnswerer: ScriptedAnswerer(updates: []), appleIntelligenceReady: { false })
        return (model, log)
    }

    @Test func launchIsLocked() {
        let (model, log) = lockedModel()
        #expect(model.isLocked)
        #expect(model.photoEvents.isEmpty)
        #expect(log.value.isEmpty, "nothing is authenticated or read before the person unlocks")
    }

    @Test func unlockAuthenticatesThenRequestsAccessThenReads() async throws {
        let (model, log) = lockedModel()
        model.unlock()
        try await waitUntil { !model.isLocked }
        #expect(log.value == ["authenticate", "access", "read"])
        #expect(model.photoEvents.count == 1)
    }

    @Test func cancelledAuthenticationStaysLockedWithNoEvidence() async throws {
        let (model, log) = lockedModel(auth: .cancelled)
        model.unlock()
        try await waitUntil { !model.busy && log.value.contains("authenticate") }
        #expect(model.isLocked)
        #expect(model.photoEvents.isEmpty)
        #expect(log.value == ["authenticate"], "no Photos access is requested after a failed unlock")
    }

    @Test func deniedPhotoReadStillUnlocksWithTheDeniedStatus() async throws {
        let (model, _) = lockedModel(failure: .denied)
        model.unlock()
        try await waitUntil { !model.isLocked }
        #expect(model.photoEvents.isEmpty)
        #expect(model.photoStatus == PhotoEvents.statusLine(for: .denied))
    }

    @Test func screenshotAddedWhileLockedIsKeptUntilLockAndClear() async throws {
        let (model, _) = lockedModel(reader: ScreenshotReader { _ in ["Ferry ticket"] })
        model.addScreenshot(data: Data([0x1]), name: "Ticket")
        try await waitUntil { model.screenshots.count == 1 }
        #expect(model.isLocked, "adding a screenshot does not unlock the timeline")
        model.lockAndClear()
        #expect(model.screenshots.isEmpty)
        #expect(model.isLocked)
    }

    @Test func changingTheWindowRelocks() async throws {
        let (model, _) = lockedModel()
        model.unlock()
        try await waitUntil { !model.isLocked }
        model.days = 7
        #expect(model.isLocked)
        #expect(model.photoEvents.isEmpty)
    }

    // MARK: Locked screen (slice 5)

    @Test func iPhoneWindowsAreTheFourChipsWithoutAll() {
        #expect(TimelineModel.iPhoneWindows == [7, 30, 90, 365])
        let (model, _) = lockedModel()
        #expect(model.days == 90, "the Mac default is unchanged")
        let phone = TimelineModel(history: nil, photos: NoPhotos(), authenticator: AlwaysUnlocked(),
                                  timelineAnswerer: ScriptedAnswerer(updates: []), appleIntelligenceReady: { false }, days: 30)
        #expect(phone.days == 30)
        #expect(phone.isLocked)
    }

    // MARK: Add tab (slice 11)

    @Test func iPhoneTabsAreTimelineAskAddPrivacy() {
        #expect(TimelineModel.Tab.allCases == [.trail, .ask, .add, .privacy])
        #expect(TimelineModel.Tab.macTabs == [.trail, .ask])
    }

    @Test func aScreenshotWithNoTextSaysNoTextFound() async throws {
        let (model, _) = lockedModel(reader: ScreenshotReader { _ in [] })
        model.addScreenshot(data: Data([0x1]), name: "Blank")
        try await waitUntil { model.screenshotStatus == TimelineModel.noTextFound }
        #expect(model.screenshotStatus == "No text found. Try a clearer screenshot.")
    }

    @Test func screenshotFinishingAfterALockIsDropped() async throws {
        let gate = Gate()
        let reader = ScreenshotReader { _ in ["Receipt"] }
        let model = TimelineModel(history: nil, photos: NoPhotos(), screenshotReader: reader,
                                  authenticator: AlwaysUnlocked(), timelineAnswerer: ScriptedAnswerer(updates: []),
                                  appleIntelligenceReady: { false })
        let closedStatus = model.screenshotStatus
        model.addScreenshot(name: "Receipt") {
            await gate.wait()
            return Data([0x1])
        }
        model.lockAndClear()
        await gate.open()
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.screenshots.isEmpty)
        #expect(model.screenshotStatus == closedStatus)
    }

    @Test func lockResetsTheScreenshotStatus() async throws {
        let reader = ScreenshotReader { _ in ["Receipt", "guest@example.com"] }
        let model = TimelineModel(history: nil, photos: NoPhotos(), screenshotReader: reader,
                                  authenticator: AlwaysUnlocked(), timelineAnswerer: ScriptedAnswerer(updates: []),
                                  appleIntelligenceReady: { false })
        let closedStatus = model.screenshotStatus
        model.addScreenshot(data: Data([0x1]), name: "Receipt")
        try await waitUntil { model.screenshots.count == 1 }
        #expect(model.screenshotStatus != closedStatus)
        model.lockAndClear()
        #expect(model.screenshotStatus == closedStatus)
    }

    @Test func macAsksTheTimelineWhenOnlyPhotosOrScreenshotsWereRead() async throws {
        let reader = ScreenshotReader { _ in ["Booking reference 42"] }
        let model = TimelineModel(history: DemoHistorySource(), photos: NoPhotos(), screenshotReader: reader,
                                  authenticator: AlwaysUnlocked(),
                                  timelineAnswerer: ScriptedAnswerer(updates: [
                                      TimelineAnswerProgress(text: "One screenshot was added.", toolsUsed: ["added_screenshots"], source: .model),
                                  ]),
                                  appleIntelligenceReady: { false })
        model.addScreenshot(data: Data([0x1]), name: "Booking")
        try await waitUntil { model.screenshots.count == 1 }
        model.input = "What did I add?"
        model.ask()
        try await waitUntil { model.turns.first?.status == .answered }
        #expect(model.turns.first?.answer == "One screenshot was added.")
        #expect(model.turns.first?.toolsUsed == ["added_screenshots"])
        #expect(model.coverage.isEmpty, "no Safari history was read")
    }

    @Test func factsAnswerCarriesTheReason() async throws {
        let model = phoneModel(ScriptedAnswerer(updates: [
            TimelineAnswerProgress(text: "Nothing has been read yet.",
                                   source: .facts(reason: "Apple Intelligence is turned off in Settings.")),
        ]))
        model.input = "What happened?"
        model.ask()
        try await waitUntil { model.turns.first?.status == .answered }
        #expect(model.turns.first?.note == "Apple Intelligence is turned off in Settings.")
    }

    @Test func historyWithoutAnyModelAnswersFromRecordedFacts() async throws {
        let model = TimelineModel(history: DemoHistorySource(), authenticator: AlwaysUnlocked(),
                                  timelineAnswerer: ScriptedAnswerer(updates: []),
                                  appleIntelligenceReady: { false })
        model.start()
        model.input = "Which travel pages appear?"
        model.ask()
        try await waitUntil { model.turns.first?.status == .answered }
        let turn = try #require(model.turns.first)
        #expect(!turn.answer.isEmpty)
        #expect(turn.note == "Apple Intelligence is unavailable, so these are the recorded facts.")
    }

    @Test func addedScreenshotKeepsOnlyScrubbedTextAndLockRemovesIt() async throws {
        let reader = ScreenshotReader { _ in ["Receipt", "Mail guest@example.com"] }
        let withReader = TimelineModel(history: nil, photos: NoPhotos(), screenshotReader: reader,
                                       authenticator: AlwaysUnlocked(), timelineAnswerer: ScriptedAnswerer(updates: []),
                                       appleIntelligenceReady: { false })
        withReader.addScreenshot(data: Data([0x1]), name: "Receipt")
        try await waitUntil { withReader.screenshots.count == 1 }
        let shot = try #require(withReader.screenshots.first)
        #expect(shot.evidence.scrubbedLines.joined().contains("[EMAIL]"))
        #expect(!shot.evidence.scrubbedLines.joined().contains("guest@example.com"))
        #expect(withReader.timelineEvidence.screenshots.count == 1)
        withReader.lockAndClear()
        #expect(withReader.screenshots.isEmpty)
    }

    @Test func changingWindowLocksAndClears() {
        let model = TimelineModel(history: DemoHistorySource(), authenticator: AlwaysUnlocked(),
                                  timelineAnswerer: ScriptedAnswerer(updates: []),
                                  appleIntelligenceReady: { false })
        model.demoMode = true
        model.start()
        #expect(model.historyLoaded)
        model.days = 30
        #expect(!model.historyLoaded && model.movements.isEmpty)
        #expect(model.status.hasPrefix("Window changed"))
    }
}
#endif

@Suite("Home search and card order")
@MainActor
struct HomeSearchTests {
    private func demoModel() -> TimelineModel {
        let model = TimelineModel(history: DemoHistorySource(), authenticator: AlwaysUnlocked(),
                                  timelineAnswerer: ScriptedAnswerer(updates: []), appleIntelligenceReady: { false })
        model.demoMode = true
        model.start()
        return model
    }

    @Test func searchFindsPagesByEveryWordNewestFirst() {
        let model = demoModel()
        let found = model.search("food guide")
        #expect(found.count == 2)
        #expect(found.first?.time ?? .distantPast >= found.last?.time ?? .distantFuture)
        #expect(model.search("food zzzz").isEmpty)
        #expect(model.search("   ").isEmpty)
    }

    @Test func generalJobsComeBeforeTripsOnTheHomeScreen() {
        let order = demoModel().focusCards.map(\.focus)
        #expect(order.first == .research)
        #expect(order.contains(.privacy))
        #expect(order.last == .travel)
    }

    // MARK: Safari export import (iPhone)

    private func exportZip(rows: Int = 3) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "pastport-model-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let base = Int64(Date.now.timeIntervalSince1970 - 86_400 * 5) * 1_000_000
        let items = (0..<rows).map {
            "{\"url\":\"https://example.com/p\($0)?q=private\",\"title\":\"Page \($0)\",\"time_usec\":\(base + Int64($0) * 1_000_000),\"visits_count\":1}"
        }.joined(separator: ",")
        let json = "{\"metadata\":{\"browser_name\":\"Safari\",\"data_type\":\"history\"},\"history\":[\(items)]}"
        try Data(json.utf8).write(to: dir.appending(path: "History.json"))
        let zip = Process()
        zip.executableURL = URL(filePath: "/usr/bin/zip")
        zip.currentDirectoryURL = dir
        zip.arguments = ["-q", "export.zip", "History.json"]
        try zip.run(); zip.waitUntilExit()
        return dir.appending(path: "export.zip")
    }

    private func importModel(auth: UnlockResult = .unlocked) -> (TimelineModel, ImportedHistorySource, CallLog) {
        let log = CallLog()
        let source = ImportedHistorySource()
        let model = TimelineModel(history: nil, importedHistory: source, photos: LoggedPhotos(log: log),
                                  authenticator: LoggedAuth(log: log, result: auth),
                                  timelineAnswerer: ScriptedAnswerer(updates: []), appleIntelligenceReady: { false })
        return (model, source, log)
    }

    @Test func importedExportBecomesAScrubbedSessionTimelineAfterAuthentication() async throws {
        let (model, source, log) = importModel()
        #expect(model.canImportHistory && !model.canReadHistory)
        #expect(model.safariLine == TimelineModel.safariCopy)
        model.importSafariExport(from: try exportZip())
        try await waitUntil { model.historyLoaded }
        #expect(log.value.first == "authenticate")
        #expect(model.importedHistoryActive && model.canReadHistory && !model.isLocked)
        #expect(model.safariLine == TimelineModel.importedSafariCopy)
        #expect(model.coverage.contains("Safari export · imported on this device"))
        #expect(model.visits.map(\.url).allSatisfy { !$0.contains("?") })
        #expect(model.visits.count == 3 && source.isLoaded)
    }

    @Test func selectedFileCanSkipExtraAuthentication() async throws {
        let (model, _, log) = importModel(auth: .cancelled)
        model.importSafariExport(from: try exportZip(), requireAuthentication: false)
        try await waitUntil { !model.busy }
        #expect(model.historyLoaded && model.importedHistoryActive)
        #expect(!log.value.contains("authenticate"))
        model.keepUnlockedWhileSwitching = true
        model.enteredBackground()
        #expect(!model.isLocked && !model.recentHistory.isEmpty)
        model.lockAndClear()
        #expect(!model.keepUnlockedWhileSwitching)
        #expect(model.recentHistory.isEmpty)
    }

    @Test func onlySelectedLabelsReachIdeaPrompt() throws {
        let visit = Visit(time: Date(), title: "Roads \"and\" trees", url: "https://map.example/private?q=secret")
        let item = IdeaReference(visit)
        let json = try item.prompt("Make a sketch")
        let decoded = try JSONDecoder().decode([String: String].self, from: Data(json.utf8))
        #expect(decoded == ["title": visit.title, "source": "map.example", "request": "Make a sketch"])
        #expect(item.url?.absoluteString == "https://map.example/private")
    }

    @Test func suggestedPagesAndActivities() {
        let now = Date.now
        let visits = ["javascript:foo", "https://u:p@a.example", "https://a.example/p?q=secret", "https://a.example/p#x"]
            .map { Visit(time: now, title: "Maps", url: $0) }
        #expect(Visit.revisitSuggestions(visits).compactMap(\.revisitURL).map(\.absoluteString) == ["https://a.example/p"])
        for kind in ["visit", "take", "journal", "listening", "unknown"] {
            let text = #"{"version":1,"at":100,"title":"Test","kind":"\#(kind)","id":"one"}"#
            #expect((SelectedActivity.review(text) != nil) == ["visit", "take", "journal"].contains(kind))
            let timed = String(text.dropLast()) + #","seconds":12}"#
            #expect((SelectedActivity.review(timed) != nil) == (kind == "listening"))
        }
    }

    @Test func deniedAuthenticationNeverOpensTheFile() async throws {
        let (model, source, _) = importModel(auth: .cancelled)
        // The file does not exist: reading it would give a different message than the unlock failure.
        model.importSafariExport(from: URL(filePath: "/nonexistent/export.zip"))
        try await waitUntil { !model.busy }
        #expect(model.importStatus == TimelineModel.unlockFailed)
        #expect(!model.importedHistoryActive && !source.isLoaded)
    }

    @Test func aBadExportLeavesTheEarlierImportInPlace() async throws {
        let (model, source, _) = importModel()
        model.importSafariExport(from: try exportZip(rows: 2))
        try await waitUntil { model.historyLoaded }
        let notZip = FileManager.default.temporaryDirectory.appending(path: "pastport-\(UUID().uuidString).zip")
        try Data("not a zip".utf8).write(to: notZip)
        defer { try? FileManager.default.removeItem(at: notZip) }
        model.importSafariExport(from: notZip)
        try await waitUntil { !model.busy && model.importStatus == SafariExportError.notAnArchive.description }
        #expect(model.importedHistoryActive && source.isLoaded)
        #expect(model.visits.count == 2)
    }

    @Test func lockClearsTheImportedHistoryAndItsStatus() async throws {
        let (model, source, _) = importModel()
        model.importSafariExport(from: try exportZip())
        try await waitUntil { model.historyLoaded }
        model.lockAndClear()
        #expect(!model.importedHistoryActive && !source.isLoaded && model.isLocked)
        #expect(model.visits.isEmpty && model.importStatus.isEmpty && model.coverage.isEmpty)
        #expect(!model.canReadHistory)
        #expect(model.safariLine == TimelineModel.safariCopy)
    }
}
