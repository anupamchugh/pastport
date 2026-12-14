import AppKit
import Charts
import MusicKit
import PastportConnected
import PastportKit
import PastportUI
import SwiftUI

/// The Mac window from the vision: closed until Read, then a system sidebar, the pages,
/// the Reading List, open tabs, and the hour counts Swift already computed.
struct MacHistoryShell: View {
    @Bindable var model: TimelineModel
    @State private var section: MacSection = .pages
    @State private var selectedVisit: Visit.ID?
    @State private var query = ""
    @State private var nights: [DailyNightMetric] = []
    @State private var nightNote = ""
    @State private var nightBusy = false
    @State private var musicDays: [DailyMusicActivity] = []
    @State private var musicNote = ""
    @State private var musicBusy = false
    @State private var musicRequestID: UUID?
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if model.historyLoaded {
                split
            } else {
                MacLockedScreen(model: model)
            }
        }
        .background(Palette.background)
        .onChange(of: model.historyLoaded) { _, loaded in
            if !loaded {
                selectedVisit = nil; query = ""; section = .pages
                nights = []; nightNote = ""
                musicDays = []; musicNote = ""; musicBusy = false; musicRequestID = nil
            }
        }
    }

    private var split: some View {
        NavigationSplitView {
            List(selection: $section) {
                Section("History") {
                    Label("Pages", systemImage: "clock").tag(MacSection.pages)
                    Label("Reading List", systemImage: "eyeglasses").tag(MacSection.reading)
                    Label("Open tabs", systemImage: "macwindow").tag(MacSection.tabs)
                }
                Section("Ask") {
                    Label("Ask", systemImage: "bubble.left.and.text.bubble.right").tag(MacSection.ask)
                    Label("Night", systemImage: "moon.stars").tag(MacSection.night)
                    Label("My day", systemImage: "calendar.day.timeline.left").tag(MacSection.activity)
                    Label("Music", systemImage: "music.note.list").tag(MacSection.music)
                    Label("Alfred", systemImage: "link").tag(MacSection.alfred)
                    Label("Codex", systemImage: "terminal").tag(MacSection.codex)
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 240)
            .navigationTitle("Pastport")
        } detail: {
            switch section {
            case .pages: pages
            case .reading: readingList
            case .tabs: openTabs
            case .ask: EvidenceAskView(model: model)
            case .night: night
            case .activity: ActivityReview(model: model)
            case .music: music
            case .alfred: AlfredReferencesView(model: model)
            case .codex: CodexConnectionView(model: model)
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var pages: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 12) {
                VisitCharts(hours: model.hours, sites: model.sites)
                WeekGridChart(visits: model.recentHistory)
                TextField("Find a page", text: $query)
                    .textFieldStyle(.roundedBorder)
                List(shownVisits, selection: $selectedVisit) { visit in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(visit.title.isEmpty ? visit.host : visit.title).font(.callout).lineLimit(1)
                        Text(visit.host).font(.caption).foregroundStyle(Palette.muted).lineLimit(1)
                    }
                    .tag(visit.id)
                }
            }
            .padding(12)
            .frame(minWidth: 280)
            pageDetail
                .frame(minWidth: 240, idealWidth: 300)
        }
        .background(Palette.background)
    }

    private var shownVisits: [Visit] {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? model.recentHistory : model.search(words)
    }

    @ViewBuilder private var pageDetail: some View {
        if let visit = shownVisits.first(where: { $0.id == selectedVisit }) ?? shownVisits.first {
            VStack(alignment: .leading, spacing: 12) {
                SourceLabel("SAFARI HISTORY")
                Text(visit.title.isEmpty ? visit.host : visit.title)
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .textSelection(.enabled)
                Text(visit.host).font(.callout).foregroundStyle(Palette.muted).textSelection(.enabled)
                Text(visit.time.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption.monospacedDigit()).foregroundStyle(Palette.muted)
                Text("This page is in the Safari history copied for this session. Its contents were not read. A visit is not proof you bought, booked, or went anywhere.")
                    .font(.footnote).foregroundStyle(Palette.muted)
                Button("Open page") { open(visit.cleanURL) }
                    .buttonStyle(.bordered)
                if let link = PageLink(visit: visit) {
                    Button("Copy link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(link.line, forType: .string)
                    }
                    .buttonStyle(.bordered)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.card)
        } else {
            ContentUnavailableView("No pages in this window", systemImage: "clock",
                                   description: Text(model.status.isEmpty ? "Read history again for another range." : model.status))
        }
    }

    private var night: some View {
        NightCompareView(nights: nights, note: nightNote, busy: nightBusy) {
            nightBusy = true
            let visits = model.recentHistory
            Task {
                let calendar = Calendar.current
                let now = Date()
                let today = calendar.startOfDay(for: now)
                let start = calendar.date(byAdding: .day, value: -8, to: today) ?? today
                let end = calendar.date(byAdding: .hour, value: 12, to: today) ?? now
                let read = await HealthSleepReader.read(from: start, to: end)
                nights = NightJoin.nights(visits: visits, sleep: read.spans, daysBack: 7, now: now, calendar: calendar)
                if read.note.isEmpty && read.spans.isEmpty {
                    nightNote = "Health returned no sleep samples for these nights. The page counts still use the history you unlocked."
                } else if read.note.isEmpty {
                    nightNote = "Sleep hours are Health samples. Page counts are Safari visits in this session."
                } else {
                    nightNote = read.note + " The page counts still use the history you unlocked."
                }
                nightBusy = false
            }
        }
    }

    private var music: some View {
        RecentMusicView(days: musicDays, note: musicNote, busy: musicBusy, review: reviewRecentMusic)
    }

    private func reviewRecentMusic() {
        let requestID = UUID()
        musicRequestID = requestID
        musicBusy = true
        musicNote = ""
        musicDays = []

        Task { @MainActor in
            defer {
                if musicRequestID == requestID { musicBusy = false }
            }
            var status = MusicAuthorization.currentStatus
            if status == .notDetermined { status = await MusicAuthorization.request() }
            guard musicRequestID == requestID, model.historyLoaded else { return }
            guard status == .authorized else {
                musicNote = "Music access is off. Allow it in System Settings, then try again."
                return
            }

            do {
                var request = MusicRecentlyPlayedRequest<Song>()
                request.limit = 100
                let response = try await request.response()
                guard musicRequestID == requestID, model.historyLoaded else { return }
                let dates = response.items.compactMap(\.lastPlayedDate)
                musicDays = MusicActivitySummary.days(from: dates, daysBack: 7)
                musicNote = dates.isEmpty
                    ? "Apple Music returned no recent items with a last-played date."
                    : "The chart counts recent response items by their last-played date."
            } catch {
                guard musicRequestID == requestID, model.historyLoaded else { return }
                musicNote = "Apple Music could not return recent tracks. Try again later."
            }
        }
    }

    private var readingList: some View {
        List {
            if model.safariReadingList.isEmpty {
                Text(model.readingListNote.isEmpty ? "No Reading List pages were readable." : model.readingListNote)
                    .font(.callout).foregroundStyle(Palette.muted)
            } else {
                ForEach(model.safariReadingList) { item in
                    Button { open(item.url) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.callout).foregroundStyle(Palette.ink).lineLimit(2)
                            Text(item.host).font(.caption).foregroundStyle(Palette.muted).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Reading List")
    }

    private var openTabs: some View {
        List {
            if model.openTabs.isEmpty {
                Text(model.openTabsStatus.isEmpty ? "Safari tabs appear here after a read." : model.openTabsStatus)
                    .font(.callout).foregroundStyle(Palette.muted)
            } else {
                ForEach(Array(model.openTabs.enumerated()), id: \.offset) { _, tab in
                    Button { open(tab.url) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tab.title.isEmpty ? tab.url : tab.title).font(.callout).foregroundStyle(Palette.ink).lineLimit(2)
                            Text(tab.url).font(.caption).foregroundStyle(Palette.muted).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Open tabs")
    }

    private func open(_ address: String) {
        guard let url = URL(string: address) else { return }
        openURL(url)
    }
}

private enum MacSection: Hashable {
    case pages, reading, tabs, ask, night, music, alfred, codex, activity
}

/// Sleep hours from Health beside pages opened from 11 p.m. to 4 a.m. Cleared on lock.
private struct NightCompareView: View {
    let nights: [DailyNightMetric]
    let note: String
    let busy: Bool
    let compare: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Night").font(.system(.title2, design: .serif).weight(.semibold)).foregroundStyle(Palette.ink)
                Text("This compares sleep samples in Health with pages opened from 11 p.m. to 4 a.m. in the history you already unlocked. A page opened is not time awake. These numbers do not say why a night went the way it did. Focus hours are not stored. Lock clears this.")
                    .font(.footnote).foregroundStyle(Palette.muted)
                Button(busy ? "Reading Health…" : "Compare the last 7 nights", systemImage: "heart.text.square") {
                    compare()
                }
                .buttonStyle(.borderedProminent).tint(Palette.accent)
                .disabled(busy)
                .frame(minHeight: 44)
                if !note.isEmpty {
                    Text(note).font(.footnote).foregroundStyle(Palette.ink).textSelection(.enabled)
                }
                if !nights.isEmpty {
                    Chart(nights) { night in
                        BarMark(
                            x: .value("Morning", night.day, unit: .day),
                            y: .value("Pages", night.lateVisitCount)
                        )
                    }
                    .frame(height: 140)
                    .accessibilityLabel("Pages opened from 11 p.m. to 4 a.m.")
                    ForEach(nights, id: \.day) { night in
                        Text(night.sentence)
                            .font(.callout)
                            .foregroundStyle(Palette.ink)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 640, alignment: .leading)
        }
        .background(Palette.background)
    }
}

private struct RecentMusicView: View {
    let days: [DailyMusicActivity]
    let note: String
    let busy: Bool
    let review: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Music").font(.system(.title2, design: .serif).weight(.semibold)).foregroundStyle(Palette.ink)
                Text("This counts up to 100 recent MusicKit items by each track’s last-played date. It does not measure listening minutes or a complete play count. MusicKit may contact Apple Music; no Safari history is included. Lock clears this summary.")
                    .font(.footnote).foregroundStyle(Palette.muted)
                Button(busy ? "Checking Apple Music…" : "Check the last 7 days", systemImage: "music.note.list", action: review)
                    .buttonStyle(.borderedProminent).tint(Palette.accent)
                    .disabled(busy)
                    .frame(minHeight: 44)
                if busy { ProgressView().controlSize(.small) }
                if !note.isEmpty {
                    Text(note).font(.footnote).foregroundStyle(Palette.ink).textSelection(.enabled)
                }
                if days.contains(where: { $0.itemCount > 0 }) {
                    Chart(days) { day in
                        BarMark(
                            x: .value("Last played", day.day, unit: .day),
                            y: .value("Returned items", day.itemCount)
                        )
                    }
                    .frame(height: 150)
                    .accessibilityLabel("Recent MusicKit items by last-played day")
                    ForEach(days.filter { $0.itemCount > 0 }) { day in
                        HStack {
                            Text(day.day.formatted(date: .abbreviated, time: .omitted))
                            Spacer()
                            Text("\(day.itemCount) returned items")
                        }
                        .font(.callout).foregroundStyle(Palette.ink)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 640, alignment: .leading)
        }
        .background(Palette.background)
    }
}

/// Hour and site counts from the unlocked snapshot. The bars are visits, not time spent.
private struct VisitCharts: View {
    let hours: [HourStat]
    let sites: [HostStat]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Visits by hour").font(.headline).foregroundStyle(Palette.ink)
            Text("Counts are pages opened in this window, not time spent.")
                .font(.caption).foregroundStyle(Palette.muted)
            Chart(hours) { bucket in
                BarMark(
                    x: .value("Hour", bucket.hour),
                    y: .value("Visits", bucket.visits)
                )
            }
            .chartXScale(domain: 0...23)
            .frame(height: 120)
            .accessibilityLabel("Visits by hour of day")
            if !sites.isEmpty {
                Text("Sites").font(.headline).foregroundStyle(Palette.ink)
                Chart(sites.prefix(8)) { site in
                    BarMark(
                        x: .value("Visits", site.visits),
                        y: .value("Site", site.host)
                    )
                }
                .frame(height: 160)
                .accessibilityLabel("Most opened sites")
            }
        }
    }
}

/// Welcome from the vision: one action, Touch ID, nothing read until it succeeds.
/// Why the history copy stopped, and the control that opens the system switch.
private struct FullDiskAccessCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Needs Full Disk Access", systemImage: "externaldrive.badge.exclamationmark")
                .font(.headline).foregroundStyle(Palette.ink)
            Text("macOS keeps Safari’s history in a protected file. Pastport copies that file into a temporary folder and reads the copy. It never opens the live database. Without Full Disk Access, macOS refuses the copy, so pages, the Reading List, and open tabs stay empty.")
                .font(.footnote).foregroundStyle(Palette.ink)
            Text("Touch ID only unlocks Pastport. It does not grant this permission. A newly installed Pastport is a new app to macOS, so an older switch does not carry over. Turn Pastport on, then come back and press Read my history.")
                .font(.footnote).foregroundStyle(Palette.muted)
            Button("Open Full Disk Access", systemImage: "gear") {
                let settings = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles")
                if let settings { NSWorkspace.shared.open(settings) }
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
        }
        .paperCard()
    }
}

private struct MacLockedScreen: View {
    @Bindable var model: TimelineModel

    private var windows: [Int] { TimelineModel.iPhoneWindows + [0] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "lock.fill").font(.title2).foregroundStyle(Palette.accent)
                        .accessibilityHidden(true)
                    Text("History is closed").font(.system(.largeTitle, design: .serif).bold())
                        .foregroundStyle(Palette.ink)
                    Text("Nothing has been read yet.").font(.title3).foregroundStyle(Palette.muted)
                }
                .accessibilityElement(children: .combine)

                VStack(alignment: .leading, spacing: 6) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { chips }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], alignment: .leading, spacing: 8) { chips }
                    }
                    Text("Changing the window locks the timeline.")
                        .font(.caption).foregroundStyle(Palette.muted)
                }

                if model.needsFullDiskAccess {
                    FullDiskAccessCard()
                } else if model.busy || model.attentionStatus != nil {
                    NoticeBanner(model.status.isEmpty ? "Working…" : model.status,
                                 symbol: model.busy ? "touchid" : "exclamationmark.triangle")
                }

                Button { model.loadTrail() } label: {
                    HStack(spacing: 8) {
                        if model.busy { ProgressView().controlSize(.small) }
                        Label(model.busy ? "Waiting…" : "Read my history", systemImage: "touchid")
                    }
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent).tint(Palette.accent)
                .disabled(model.busy)

                Text("Read on this Mac and never uploaded. Touch ID keeps it closed until you say so.")
                    .font(.footnote).foregroundStyle(Palette.muted)
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var chips: some View {
        ForEach(windows, id: \.self) { value in
            let selected = value == model.days
            Button { model.days = value } label: {
                Text(value == 0 ? "All retained" : (value == 365 ? "1 year" : "\(value) days"))
                    .font(.subheadline.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? AnyShapeStyle(Palette.onAccent) : AnyShapeStyle(Palette.ink))
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(selected ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(Palette.card2), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}
