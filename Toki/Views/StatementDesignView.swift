import SwiftUI
import TokiCore

/// Mehr → PDF-Design: wordmark, accent colour, footer line and whether the statement shows the ArbZG check column.
struct StatementDesignView: View {
    @Environment(AppStore.self) private var store

    private var design: StatementDesign { store.settings.statementDesign }

    private func change(_ edit: (inout StatementDesign) -> Void) {
        var new = store.settings
        edit(&new.statementDesign)
        store.saveSettings(new)
    }

    private var accent: Binding<Color> {
        Binding(
            get: { design.accentHex.flatMap { Self.color(hex: $0) } ?? Color(white: 0.1) },
            set: { value in change { $0.accentHex = Self.hex(of: value) } })
    }

    var body: some View {
        Form {
            Section {
                TextField("Firmenname oder Logo-Text", text: Binding(
                    get: { design.brandName }, set: { value in change { $0.brandName = value } }))
                    .accessibilityIdentifier("brandName")
                ColorPicker("Akzentfarbe", selection: accent, supportsOpacity: false)
                if design.accentHex != nil {
                    Button("Auf Schwarz zurücksetzen") { change { $0.accentHex = nil } }
                }
                TextField("Fußzeile, z. B. Adresse", text: Binding(
                    get: { design.footerLine }, set: { value in change { $0.footerLine = value } }), axis: .vertical)
            } header: {
                Text("Kopf und Fuß")
            } footer: {
                Text("Der Name steht oben links auf jeder Seite des Arbeitszeitnachweises, die Farbe färbt Linie und Tabellenkopf, die Fußzeile steht unten auf jeder Seite.")
            }
            Section {
                Picker("Spalte „Prüfung ArbZG“", selection: Binding(
                    get: { design.checkColumn }, set: { value in change { $0.checkColumn = value } })) {
                    Text("Automatisch (nur bei Verstoß)").tag(StatementDesign.CheckColumn.automatic)
                    Text("Immer").tag(StatementDesign.CheckColumn.always)
                    Text("Nie").tag(StatementDesign.CheckColumn.never)
                }
                .accessibilityIdentifier("checkColumn")
            } footer: {
                Text("„Automatisch“ zeigt die Spalte nur, wenn ein Tag eine rote Überschreitung hat. Hinweise und offene Ersatzruhetage stehen in der Bemerkung. Beim Export kannst du die Spalte von Fall zu Fall ein- oder ausschalten.")
            }
        }
        .navigationTitle("PDF-Design")
        .navigationBarTitleDisplayMode(.inline)
    }

    private static func color(hex: String) -> Color? {
        guard let rgb = StatementDesign.rgb(fromHex: hex) else { return nil }
        return Color(red: Double(rgb[0]) / 255, green: Double(rgb[1]) / 255, blue: Double(rgb[2]) / 255)
    }

    private static func hex(of color: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }
}

/// The check column of one export, chosen where the PDF is made; nil follows Mehr → PDF-Design.
struct CheckColumnPicker: View {
    @Environment(AppStore.self) private var store
    @Binding var choice: StatementDesign.CheckColumn?

    var body: some View {
        Picker("Spalte „Prüfung ArbZG“", selection: Binding(
            get: { choice ?? store.settings.statementDesign.checkColumn }, set: { choice = $0 })) {
            Text("Automatisch (nur bei Verstoß)").tag(StatementDesign.CheckColumn.automatic)
            Text("Immer").tag(StatementDesign.CheckColumn.always)
            Text("Nie").tag(StatementDesign.CheckColumn.never)
        }
        .accessibilityIdentifier("exportCheckColumn")
    }
}

extension Settings {
    /// These settings with the check column of one export; nil keeps the saved choice.
    func withCheckColumn(_ column: StatementDesign.CheckColumn?) -> Settings {
        var copy = self
        if let column { copy.statementDesign.checkColumn = column }
        return copy
    }
}
