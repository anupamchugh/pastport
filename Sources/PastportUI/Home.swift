import PastportKit
import SwiftUI

/// First run: one sentence about what Pastport is and one action.
public struct WelcomeView: View {
    let model: TimelineModel

    public init(model: TimelineModel) { self.model = model }

    private var sentence: LocalizedStringKey {
        model.canReadHistory
            ? "Find anything you have seen before. Search your Safari history in plain words, privately on your Mac."
            : "Turn your photos and screenshots into a private timeline, then ask it questions."
    }

    private var action: LocalizedStringKey { model.canReadHistory ? "Read my history" : "Read my photos" }

    private var footnote: LocalizedStringKey {
        model.canReadHistory
            ? "Read on this Mac and never uploaded. Touch ID keeps it closed until you say so."
            : "Read on this iPhone and never uploaded. Screenshots are used only when you add them."
    }

    public var body: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 24)
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Pastport").font(.largeTitle.bold())
            Text(sentence)
                .font(.title3).multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 420)
            Button {
                if model.canReadHistory { model.loadTrail() } else { model.readPhotos() }
            } label: {
                HStack(spacing: 8) {
                    if model.busy { ProgressView().controlSize(.small) }
                    Text(action)
                }.frame(minWidth: 180)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            .disabled(model.busy)
            Text(footnote)
                .font(.footnote).multilineTextAlignment(.center)
                .foregroundStyle(.secondary).frame(maxWidth: 360)
            if model.busy || model.attentionStatus != nil {
                if model.busy { ProgressView().controlSize(.small) }
                Text(model.status.isEmpty ? "Working…" : model.status)
                    .font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).frame(maxWidth: 360)
            }
            if !model.canReadHistory {
                // The screenshot route is useful before any photo is read.
                ScreenshotAdder(model: model)
            }
            Spacer(minLength: 24)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
    }
}

/// What was found, as a few plain cards. Tapping one shows the evidence behind it.
public struct HomeView: View {
    let model: TimelineModel
    @State private var detail: HistoryFocus?
    @State private var query = HomeView.initialQuery
    #if os(macOS)
    @State private var selectedVisit: Visit?
    private struct HistoryDay: Identifiable {
        let date: Date
        let visits: [Visit]
        var id: Date { date }
    }

    private var recentDays: [HistoryDay] {
        let grouped = Dictionary(grouping: model.recentHistory) { Calendar.current.startOfDay(for: $0.time) }
        return grouped.keys.sorted(by: >).map { HistoryDay(date: $0, visits: grouped[$0] ?? []) }
    }
    #endif

    public init(model: TimelineModel) { self.model = model }

    /// Debug builds only: `--search <words>` opens Home with a search typed, for screenshots.
    private static var initialQuery: String {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let i = arguments.firstIndex(of: "--search"), arguments.indices.contains(i + 1) { return arguments[i + 1] }
        #endif
        return ""
    }

    public var body: some View {
        Group {
            if !model.hasContent {
                ScrollView { WelcomeView(model: model).frame(minHeight: 460) }
            } else if model.historyLoaded {
                if let detail {
                    FindingDetail(model: model, focus: detail) { self.detail = nil }
                } else {
                    ScrollView { findings.padding(16) }
                }
            } else {
                ScrollView { timeline.padding(16) }.contentMargins(.bottom, 24, for: .scrollContent)
            }
        }
        #if os(macOS)
        .onChange(of: model.historyLoaded) { _, loaded in
            if !loaded { selectedVisit = nil }
        }
        #endif
    }

    // MARK: Mac: findings from Safari history

    private var findings: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Find it again").font(.title2.bold())
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise") { model.loadTrail() }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).disabled(model.busy)
                    .help("Read your history again")
            }
            HistorySearch(model: model, query: $query)
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                #if os(macOS)
                if !model.recentHistory.isEmpty {
                    recentTimeline
                }
                MacSourceLists(model: model)
                AgentTrailSection(model: model)
                Text("Explore your history").font(.headline).padding(.top, 8)
                #endif
                ForEach(model.focusCards) { card in
                    Button { detail = card.focus } label: { FindingCard(card: card) }
                        .buttonStyle(.plain).disabled(model.busy)
                }
                DisclosureGroup("Photos and screenshots") {
                    VStack(alignment: .leading, spacing: 14) {
                        PhotoActivitySection(model: model)
                        ScreenshotsSection(model: model)
                    }.padding(.top, 8)
                }
                if !model.coverage.isEmpty {
                    Text(model.coverage).font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
                }
            }
        }
    }

    #if os(macOS)
    private var recentTimeline: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recent pages").font(.headline)
                Spacer()
                Text("Up to 80 from your selected window").font(.caption).foregroundStyle(.secondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    pageList.frame(minWidth: 300, maxWidth: .infinity)
                    pageDetail.frame(width: 280)
                }.frame(minWidth: 640)
                VStack(alignment: .leading, spacing: 12) {
                    if selectedVisit != nil { pageDetail }
                    pageList
                }
            }
        }
        .padding(.top, 8)
    }

    private var pageList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(recentDays) { day in
                    Text(day.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary).padding(.vertical, 6)
                    ForEach(day.visits) { visit in
                        Button { selectedVisit = visit } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "globe").foregroundStyle(.secondary)
                                    .frame(width: 30, height: 30).background(.quaternary, in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(visit.title.isEmpty ? visit.host : visit.title).lineLimit(1).font(.callout.weight(.medium))
                                    Text(visit.host).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                Text(visit.time.formatted(date: .omitted, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(9).contentShape(Rectangle())
                            .background(selectedVisit?.id == visit.id ? Color.accentColor.opacity(0.16) : .clear,
                                        in: RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }.frame(height: 330)
    }

    private var pageDetail: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let visit = selectedVisit {
                Image(systemName: "doc.text.magnifyingglass").font(.title2).foregroundStyle(.tint)
                Text(visit.title.isEmpty ? visit.host : visit.title).font(.headline).textSelection(.enabled)
                Text(visit.host).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                Label(visit.time.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                    .font(.caption).foregroundStyle(.secondary)
                Text("This page appears in your Safari history. Its contents have not been read.")
                    .font(.caption).foregroundStyle(.secondary)
                if let source = HistoryPageMatch.matching([visit]).first {
                    HistoryPageRow(source: source)
                    Button("Find more pages from this site", systemImage: "sparkles") {
                        model.askSuggested("Which pages did I visit on \(visit.host)?")
                    }
                    .disabled(model.busy)
                }
            } else {
                Image(systemName: "sidebar.right").font(.title2).foregroundStyle(.secondary)
                Text("Select a page").font(.headline)
                Text("See its details here, then choose whether to open it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16).frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
    }
    #endif

    // MARK: iPhone and iPad: photos and screenshots

    @State private var phoneDetail: PhoneDetail?
    enum PhoneDetail { case photos, screenshots }

    @ViewBuilder private var timeline: some View {
        if let phoneDetail {
            VStack(alignment: .leading, spacing: 12) {
                Button { self.phoneDetail = nil } label: { Label("What I found", systemImage: "chevron.backward") }
                    .buttonStyle(.borderless)
                if phoneDetail == .photos { PhotoActivitySection(model: model) } else { ScreenshotsSection(model: model) }
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                if model.canReadHistory {
                    Button("Read my history", systemImage: "safari") { model.loadTrail() }.disabled(model.busy)
                } else {
                    Text("What I found").font(.title2.bold())
                }
                Button { phoneDetail = .photos } label: { FindingCard(
                    symbol: "photo.on.rectangle", tint: .pink, title: "Photo activity",
                    headline: photoHeadline, detail: photoDetail) }.buttonStyle(.plain)
                Button { phoneDetail = .screenshots } label: { FindingCard(
                    symbol: "text.viewfinder", tint: .teal, title: "Screenshots you added",
                    headline: screenshotHeadline, detail: screenshotDetail) }.buttonStyle(.plain)
                if !model.canReadHistory {
                    Label("Safari history stays on your Mac.", systemImage: "safari")
                        .font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
                }
            }
        }
    }

    private var photoHeadline: String {
        let n = model.photoEvents.count
        return n == 0 ? "Not read yet" : String(AttributedString(localized: "^[\(n) photo moment](inflect: true)").characters)
    }

    private var photoDetail: String {
        guard let latest = model.photoEvents.max(by: { $0.start < $1.start }) else { return "Tap to read photo activity from this device." }
        let labels = latest.labels.prefix(3).joined(separator: ", ")
        return "Latest: " + latest.start.formatted(.dateTime.month(.abbreviated).day()) + (labels.isEmpty ? "" : ", " + labels)
    }

    private var screenshotHeadline: String {
        let n = model.screenshots.count
        return n == 0 ? "None yet" : String(AttributedString(localized: "^[\(n) screenshot](inflect: true)").characters)
    }

    private var screenshotDetail: String {
        guard let first = model.screenshots.first else { return "Add a booking or receipt to include it." }
        return first.evidence.kind == .unknown ? "Text read on this device" : first.evidence.kind.title + ", read on this device"
    }
}

#if os(macOS)
private struct MacSourceLists: View {
    let model: TimelineModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        if model.historyLoaded {
            VStack(alignment: .leading, spacing: 12) {
                Text("Reading List").font(.headline)
                if model.safariReadingList.isEmpty {
                    Text(model.readingListNote.isEmpty ? "No Reading List pages were readable." : model.readingListNote)
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(model.safariReadingList.prefix(12)) { item in
                        Button { open(item.url) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).font(.callout).lineLimit(1)
                                Text(item.host).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain)
                    }
                }
                Text("Open tabs").font(.headline)
                if model.openTabs.isEmpty {
                    Text(model.openTabsStatus.isEmpty ? "Safari tabs appear here after a read." : model.openTabsStatus)
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(Array(model.openTabs.prefix(20).enumerated()), id: \.offset) { _, tab in
                        Button { open(tab.url) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tab.title.isEmpty ? tab.url : tab.title).font(.callout).lineLimit(1)
                                Text(tab.url).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain)
                    }
                }
            }
            .padding(.top, 8)
        }
    }

    private func open(_ address: String) {
        guard let url = URL(string: address) else { return }
        openURL(url)
    }
}

private struct AgentTrailSection: View {
    @Bindable var model: TimelineModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Agent Trail").font(.headline)
            Text("Plan a few stops, then check each against your retained Safari history on this Mac.")
                .font(.caption).foregroundStyle(.secondary)
            if model.agentTrailRunning {
                Button("Stop trail", systemImage: "stop.circle") { model.stopAgentTrail() }
            } else {
                Button(model.agentTrailStops.isEmpty ? "Build a trail" : "Build another trail", systemImage: "sparkles") {
                    model.buildAgentTrail()
                }.disabled(model.busy)
            }
            Button("Which sites do I visit regularly?") {
                model.askSuggested("Which sites do I visit regularly?")
            }.disabled(model.busy)
            if !model.agentTrailStatus.isEmpty {
                Text(model.agentTrailStatus).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(model.agentTrailStops) { stop in
                VStack(alignment: .leading, spacing: 6) {
                    Text(stop.focus.title).font(.subheadline.bold())
                    Text(stop.answer.text).font(.callout).textSelection(.enabled)
                    Text(stop.answer.origin == .model ? "Apple Intelligence · evidence checks applied" : "Recorded facts")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(stop.answer.matchingSources) { source in
                        HistoryPageRow(source: source)
                    }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(.vertical, 8)
    }
}
#endif

/// One finding: what it is, the headline fact, and one supporting line.
struct FindingCard: View {
    let symbol: String
    let tint: Color
    let title: String
    let headline: String
    let detail: String

    init(card: TimelineModel.FocusCard) {
        self.init(symbol: card.symbol, tint: card.tint, title: card.title, headline: card.headline, detail: card.detail)
    }

    init(symbol: String, tint: Color, title: String, headline: String, detail: String) {
        self.symbol = symbol; self.tint = tint; self.title = title; self.headline = headline; self.detail = detail
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3).foregroundStyle(tint).frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Text(headline).font(.title3.weight(.semibold)).lineLimit(2)
                if !detail.isEmpty {
                    Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

/// The evidence behind one finding, with a way back.
struct FindingDetail: View {
    let model: TimelineModel
    let focus: HistoryFocus
    let back: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Button(action: back) { Label("What I found", systemImage: "chevron.backward") }
                    .buttonStyle(.borderless)
                switch focus {
                case .research:
                    SelectedEvidence(model: model, focus: .research)
                    Divider().padding(.vertical, 4)
                    SelectedEvidence(model: model, focus: .overview)
                case .privacy:
                    SelectedEvidence(model: model, focus: .privacy)
                    if !model.movements.isEmpty {
                        Divider().padding(.vertical, 4)
                        SelectedEvidence(model: model, focus: .places)
                    }
                default:
                    SelectedEvidence(model: model, focus: focus)
                }
                let starters = model.questions(for: focus)
                if !starters.isEmpty {
                    Divider().padding(.vertical, 4)
                    Text("Ask about this").font(.headline)
                    ForEach(starters.prefix(3), id: \.self) { question in
                        Button { model.askSuggested(question) } label: {
                            Label(question, systemImage: "bubble.left.and.text.bubble.right")
                                .multilineTextAlignment(.leading)
                        }.buttonStyle(.borderless).disabled(model.busy)
                    }
                }
            }.padding(16)
        }
    }
}

/// "Find it again": search the history that was read, in plain words.
struct HistorySearch: View {
    let model: TimelineModel
    @Binding var query: String
    @State private var showGitHub = false

    private var results: [Visit] { model.search(query) }
    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Find a page you have seen before", text: $query)
                    .textFieldStyle(.plain)
                if searching {
                    Button("Clear", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            if let summary = model.githubSummary {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("GitHub trail").font(.subheadline.weight(.medium))
                        Text(summary + ". These are links found in your retained Safari history.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button(showGitHub ? "Hide" : "Show") { showGitHub.toggle() }
                        .buttonStyle(.borderless)
                }
                .padding(.vertical, 2)
            }
            if showGitHub {
                if model.githubRepositories.isEmpty {
                    Text("No GitHub repository pages found in the loaded history.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text("Up to 20 repositories inferred from visited GitHub pages.")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(model.githubRepositories) { repository in
                        Link(destination: repository.url) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(repository.name).font(.callout.weight(.medium))
                                Text("Visited " + repository.lastVisited.formatted(.dateTime.month(.abbreviated).day().year()))
                                    .font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                        }.buttonStyle(.plain)
                    }
                }
            }
            if searching {
                if results.isEmpty {
                    Text("No page in your history matches \u{201C}\(query)\u{201D}.")
                        .font(.callout).foregroundStyle(.secondary).padding(.top, 4)
                } else {
                    ForEach(results) { visit in
                        if let url = URL(string: visit.url) {
                            Link(destination: url) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(visit.title.isEmpty ? visit.host : visit.title).font(.callout.weight(.medium)).lineLimit(2)
                                    Text(visit.host + " · " + visit.time.formatted(.dateTime.month(.abbreviated).day().year()))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}
