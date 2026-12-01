import SwiftUI
import TokiCore

/// "Export und Design": how the PDFs look and which employer Excel templates exist.
struct ExportDesignView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        List {
            Section {
                NavigationLink { StatementDesignView() } label: { Label("PDF-Design", systemImage: "paintpalette") }
                    .accessibilityIdentifier("statementDesign")
                NavigationLink { TemplateListView() } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Excel-Vorlagen")
                            Text(templateSummary).font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                    } icon: {
                        Image(systemName: "doc.badge.gearshape")
                    }
                }
                .accessibilityIdentifier("templates")
            } footer: {
                Text("Ausfüllen kannst du eine Vorlage im Tab Export.")
            }
        }
        .navigationTitle("Export und Design")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var templateSummary: String {
        let count = store.exportTemplates().count
        return count == 0 ? String(localized: "noch keine") : String(localized: "\(count) hinterlegt")
    }
}
