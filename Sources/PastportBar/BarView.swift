import AppKit
import PastportConnected
import PastportKit
import PastportMac
import PastportUI
import SwiftUI
import UniformTypeIdentifiers

/// The Mac window and menu-bar panel. All state lives in `TimelineModel`; this view only
/// lays it out and adds the Mac-only menu items.
struct BarView: View {
    @Bindable var m: TimelineModel
    @State private var exporting = false
    @State private var exportDocument: ExperimentDocument?

    var body: some View {
        MacHistoryShell(model: m)
            .frame(minWidth: 420, minHeight: 560)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Lock and clear", systemImage: "lock") { m.lockAndClear() }
                            .disabled(!m.historyLoaded)
                        Divider()
                        if !m.models.isEmpty {
                            Picker("Model", selection: $m.model) {
                                ForEach(m.models, id: \.self) { Text($0).tag($0) }
                            }
                        }
                        Button("Export summary for Foundation Lab…") {
                            exportDocument = m.experimentData().map(ExperimentDocument.init(data:))
                            exporting = exportDocument != nil
                        }
                        .disabled(!m.canExport)
                        Divider()
                        Button("Quit Pastport") { NSApplication.shared.terminate(nil) }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .help("More")
                    .accessibilityLabel("More")
                }
            }
            .onAppear { m.start() }
        .fileExporter(
            isPresented: $exporting,
            document: exportDocument,
            contentType: .json,
            defaultFilename: "Pastport-experiment.json"
        ) { m.exportFinished($0); exportDocument = nil }
        // A lock while the save panel is open cancels the export.
        .onChange(of: m.contentID) { exporting = false; exportDocument = nil }
    }

}

#if DEBUG
/// Starts locked; reading Safari still requires the normal user action and permissions.
#Preview("Pastport Mac — history access") {
    BarView(m: TimelineModel(history: SafariHistorySource()))
        .frame(width: 1000, height: 700)
}
#endif
