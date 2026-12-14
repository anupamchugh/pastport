import PastportKit
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import SafariServices
import WebKit
#endif

/// iPhone and iPad: choose the ZIP that Safari's "Export Browsing Data" made. Nothing is read until the
/// person chooses a file. The result stays in memory until the next lock.
public struct SafariImportSection: View {
    @Bindable var model: TimelineModel
    @State private var choosing = false
    @State private var requireAuthentication = true

    public init(model: TimelineModel) { self.model = model }

    public var body: some View {
        if model.canImportHistory {
            VStack(alignment: .leading, spacing: 10) {
                Label("Safari export", systemImage: "square.and.arrow.down")
                    .font(.headline).foregroundStyle(Palette.ink)
                Text("Export from Safari, then choose the ZIP here. Pastport reads only the history and the Reading List. Passwords, cards and other bookmarks in the file are never opened.")
                    .font(.footnote).foregroundStyle(Palette.muted)
                #if os(iOS)
                Button {
                    Task {
                        do { try await SFSafariSettings.openExportBrowsingDataSettings() } catch { model.exportSheetFailed() }
                    }
                } label: {
                    Label("Export from Safari", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityHint("Opens Safari's export sheet. You choose what to export and where to save it.")
                #endif
                Toggle("Require Face ID for this import", isOn: $requireAuthentication)
                Button { choosing = true } label: {
                    Label(model.importedHistoryActive ? "Choose another export" : "Choose Safari export",
                          systemImage: "doc.zipper")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(model.busy)
                .accessibilityHint("Choose the Safari ZIP to read on this device")
                if !model.importedHistoryActive {
                    Button { model.trySampleHistory() } label: {
                        Label("Try with sample history", systemImage: "sparkles")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.busy)
                    .accessibilityHint("Loads fictional pages so you can look around. Reads nothing from Safari or this device.")
                }
                if !model.importStatus.isEmpty {
                    Text(model.importStatus).font(.footnote).foregroundStyle(Palette.ink)
                }
            }
            .paperCard()
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.zip], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first { model.importSafariExport(from: url, requireAuthentication: requireAuthentication); requireAuthentication = true }
                case .failure(let error):
                    if (error as? CocoaError)?.code == .userCancelled { model.importCancelled() } else {
                        model.importFailed()
                    }
                }
            }
        }
    }
}

/// What an imported export shows: the source, its coverage and the most visited sites. Visibly not live history.
public struct ImportedHistoryCard: View {
    @State private var search = ""
    #if os(iOS)
    @State private var preview: Visit?
    #endif
    let model: TimelineModel

    public init(model: TimelineModel) { self.model = model }

    public var body: some View {
        if model.importedHistoryActive {
            VStack(alignment: .leading, spacing: 8) {
                Label(SafariExport.sourceLabel, systemImage: "safari")
                    .font(.headline).foregroundStyle(Palette.ink)
                if !model.coverage.isEmpty {
                    // The heading already names the source.
                    Text(model.coverage.replacingOccurrences(of: SafariExport.sourceLabel + " · ", with: ""))
                        .font(.footnote).foregroundStyle(Palette.muted)
                }
                if model.busy, !model.status.isEmpty {
                    HStack(spacing: 6) { ProgressView().controlSize(.small); Text(model.status).font(.footnote) }
                }
                ForEach(model.sites.prefix(5)) { site in
                    HStack {
                        Text(site.host).font(.callout).foregroundStyle(Palette.ink)
                        Spacer()
                        Text("\(site.visits)").font(.callout.monospacedDigit()).foregroundStyle(Palette.muted)
                    }
                    .accessibilityElement(children: .combine)
                }
                if !model.readingList.isEmpty {
                    Divider()
                    Label("Reading List · \(model.readingList.count)", systemImage: "eyeglasses")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink)
                    ForEach(model.readingList.prefix(3)) { item in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).font(.callout).foregroundStyle(Palette.ink).lineLimit(2)
                            Text(item.host).font(.caption).foregroundStyle(Palette.muted)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if model.historyLoaded {
                    Divider()
                    Text("Pick up where you left off").font(.headline)
                    TextField("Search titles and addresses", text: $search)
                        .textFieldStyle(.roundedBorder)
                    let pages = Visit.revisitSuggestions(search.isEmpty ? model.recentHistory : model.search(search))
                    if pages.isEmpty { Text("No matching pages").foregroundStyle(.secondary) }
                    ForEach(pages) { page in
                        if let url = page.revisitURL {
                            DisclosureGroup {
                                Text(verbatim: url.absoluteString).font(.caption)
                                #if os(iOS)
                                Button("Preview in Pastport") { preview = page }
                                #endif
                                Link("Open in browser", destination: url)
                                Button("When did I last visit this site?") {
                                    model.askSuggested("When did I last visit \(page.host)?")
                                }.disabled(model.busy)
                                Text("Brainstorm").font(.subheadline.bold())
                                Text(verbatim: page.ideaPrompt).textSelection(.enabled)
                                ShareLink(item: page.ideaPrompt) { Label("Share prompt", systemImage: "square.and.arrow.up") }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(verbatim: page.title.isEmpty ? page.host : page.title).lineLimit(2)
                                    Text("\(page.host) · \(page.time.formatted())").font(.caption)
                                }
                            }
                        }
                    }
                }
                Text("Ask uses this export. Opening a page contacts its website.")
                    .font(.caption).foregroundStyle(Palette.muted)
            }
            .paperCard()
            #if os(iOS)
            .sheet(item: $preview) { visit in
                if let url = visit.revisitURL, model.historyLoaded {
                    PagePreview(url: url)
                }
            }
            #endif
        }
    }
}

#if os(iOS)
private struct PagePreview: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var page: WebPage = {
        var configuration = WebPage.Configuration()
        configuration.websiteDataStore = .nonPersistent()
        return WebPage(configuration: configuration)
    }()
    @State private var failed = false

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(verbatim: page.url?.host ?? url.host ?? "").lineLimit(1)
                Spacer()
                Button("Done") { dismiss() }
            }.padding(.horizontal)
            if failed {
                ContentUnavailableView("Page unavailable", systemImage: "globe")
            } else {
                WebView(page)
            }
        }
        .padding(.top)
        .task {
            do {
                for try await _ in page.load(url) { try Task.checkCancellation() }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
        .onDisappear { page.stopLoading() }
    }
}
#endif

#if DEBUG
@MainActor private func importPreviewModel(imported: Bool, refused: Bool = false) -> TimelineModel {
    let model = TimelineModel(history: nil, importedHistory: ImportedHistorySource(), days: 30)
    if imported { model.loadDemoImport() }
    if refused { model.loadDemoImportRefusal() }
    return model
}

#Preview("Locked, import offered") {
    LockedTimelineView(model: importPreviewModel(imported: false))
}

#Preview("Locked, import refused, dark") {
    LockedTimelineView(model: importPreviewModel(imported: false, refused: true))
        .preferredColorScheme(.dark)
}

#Preview("Imported") {
    TrailTimelineView(model: importPreviewModel(imported: true))
}

#Preview("Imported, dark") {
    TrailTimelineView(model: importPreviewModel(imported: true)).preferredColorScheme(.dark)
}
#endif
