import Charts
import SwiftUI
import TokiCore

/// Year overview like myTime's "Übersicht": hours, overtime, counts per day type, monthly chart.
struct OverviewView: View {
    @Environment(AppStore.self) private var store
    @State private var year = LocalDate.today().year

    private struct MonthValue: Identifiable {
        let month: Int
        let overtime: Double
        var id: Int { month }
    }

    var body: some View {
        let days = store.storedDays(year: year)
        // Every calendar day, so days the documentation mode counts without a record are included;
        // without the mode such days add nothing.
        let calendarDays = (1...12).map { store.days(in: LocalDate(year, $0, 1)) }
        let overtime = calendarDays.reduce(0) { $0 + store.overtimeSum($1) }
        let target = calendarDays.joined().reduce(0) { $0 + store.target($1) }
        let months = (1...12).map { month in
            MonthValue(month: month, overtime: Double(store.overtimeSum(calendarDays[month - 1])) / 3600)
        }
        NavigationStack {
            List {
                Section {
                    HStack {
                        StatTile(hours: store.actualHours(days), title: "Ist", clock: clock)
                        StatTile(title: "Soll", value: Hours.plain(target, clock: clock))
                        StatTile(title: "Überstunden", value: Hours.signed(overtime, clock: clock),
                                 color: Theme.overtimeColor(overtime))
                    }
                }
                Section("Überstunden je Monat") {
                    Chart(months) { value in
                        BarMark(x: .value("Monat", value.month), y: .value("Stunden", value.overtime))
                            .foregroundStyle(value.overtime >= 0 ? Theme.positiveText : Theme.negativeText)
                    }
                    .chartXScale(domain: 0.5...12.5)
                    .chartXAxis {
                        AxisMarks(values: Array(1...12)) { value in
                            AxisValueLabel {
                                if let month = value.as(Int.self) {
                                    Text(LocalDate(year, month, 1).date().formatted(.dateTime.month(.narrow)))
                                }
                            }
                        }
                    }
                    .frame(height: 180)
                }
                Section("Tage") {
                    countRow("Arbeitstage", days.filter { store.actualHours([$0]).actualSeconds > 0 }.count)
                    countRow("Urlaub", Calculator.count(.vacation, in: days))
                    countRow("Gutschriften", days.filter { $0.credit != nil }.count)
                    countRow("Krankheit", Calculator.count(.sick, in: days))
                    countRow("Kind krank", Calculator.count(.childSick, in: days))
                    countRow("Feiertage", Calculator.count(.publicHoliday, in: days))
                    countRow("Sonderurlaub", Calculator.count(.specialLeave, in: days))
                    // Already localized: "Ausgleichstag" in a documented year.
                    LabeledContent(EntryKind.overtimeReduction.name(documented: documented),
                                   value: "\(Calculator.count(.overtimeReduction, in: days))")
                }
            }
            .navigationTitle("Übersicht")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    YearStepper(year: $year)
                }
            }
        }
    }

    /// Hours as clock values ("1192:03") while the documentation mode is on, like the month card.
    private var clock: Bool { store.settings.compliance?.isOn == true }

    /// The shown year uses the documentation mode's names when the mode documents any day of it.
    private var documented: Bool {
        store.settings.compliance?.documentsAny(in: LocalDate(year, 1, 1)...LocalDate(year, 12, 31)) ?? false
    }

    private func countRow(_ title: LocalizedStringKey, _ count: Int) -> some View {
        LabeledContent(title, value: "\(count)")
    }
}

struct YearStepper: View {
    @Binding var year: Int

    var body: some View {
        HStack(spacing: 12) {
            Button { year -= 1 } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Vorheriges Jahr")
            Text(String(year)).monospacedDigit()
            Button { year += 1 } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel("Nächstes Jahr")
        }
    }
}
