import SwiftUI
import TokiCore

/// Searchable list of all time zones.
struct ZonePickerView: View {
    @Environment(\.dismiss) private var dismiss
    let selected: String
    let onPick: (TimeZone) -> Void
    @State private var query = ""

    var body: some View {
        List(matches, id: \.self) { identifier in
            Button {
                if let zone = TimeZone(identifier: identifier) { onPick(zone) }
                dismiss()
            } label: {
                HStack {
                    Text(identifier)
                    Spacer()
                    if let zone = TimeZone(identifier: identifier) {
                        Text(ZoneText.short(zone)).foregroundStyle(Theme.secondaryText)
                    }
                    if identifier == selected { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                }
                .foregroundStyle(.primary)
            }
            .accessibilityIdentifier("zone-\(identifier)")
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Stadt oder Region")
        .navigationTitle("Zeitzone")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The home zone first, then every zone whose identifier contains the query.
    private var matches: [String] {
        let all = TimeZone.knownTimeZoneIdentifiers
        let text = query.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "_")
        guard !text.isEmpty else { return [TimeZone.current.identifier] + all.filter { $0 != TimeZone.current.identifier } }
        return all.filter { $0.localizedCaseInsensitiveContains(text) }
    }
}
