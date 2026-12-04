import SwiftUI
import TokiCore

/// Soll / Gutschrift / Saldo of the month, the split of the credit and the account before and after.
struct MonthCloseSummary: View {
    let statement: MonthStatement
    /// Overdue months say so in the header instead of the due date.
    var status: CloseStatus? = nil

    var body: some View {
        let totals = statement.totals
        Section {
            HStack {
                StatTile(title: "Soll", value: StatementFormat.hours(totals.target))
                StatTile(title: "Gutschrift", value: StatementFormat.hours(totals.credit))
                StatTile(title: "Saldo", value: StatementFormat.signed(statement.monthBalanceSeconds),
                         color: statement.monthBalanceSeconds < 0 ? Theme.negativeText : Theme.positiveText)
            }
            // The split of the credit as small tiles: values never break inside a word.
            HStack(alignment: .top) {
                CreditPart(title: "Arbeit", value: StatementFormat.hours(totals.legalWork))
                CreditPart(title: "Reise passiv", value: StatementFormat.hours(totals.travel))
                CreditPart(title: "Mindestgutschrift",
                           value: totals.other < 0 ? StatementFormat.signed(totals.other) : StatementFormat.hours(totals.other))
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("closeCreditSplit")
            LabeledContent("Zeitkonto") {
                HStack(spacing: 4) {
                    Text("\(StatementFormat.signed(statement.openingBalanceSeconds)) →")
                    Text(StatementFormat.signed(statement.closingBalanceSeconds))
                        .fontWeight(.semibold)
                        .foregroundStyle(statement.closingBalanceSeconds < 0 ? Theme.negativeText : Theme.positiveText)
                }
                .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("closeAccount")
            if let taken = statement.vacationTaken, let remaining = statement.vacationRemaining {
                LabeledContent("Urlaub") {
                    Text("\(HoursFormat.days(taken)) d genommen · \(HoursFormat.days(remaining)) d Rest")
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("closeVacation")
            }
        } header: {
            if case .overdue(_, let since)? = status {
                Text("\(DateText.monthYear(statement.month)) · überfällig seit \(DateText.dayMonth(since))")
                    .foregroundStyle(Theme.negativeText)
                    .accessibilityIdentifier("closeOverdue")
            } else {
                Text("\(DateText.monthYear(statement.month)) · fällig bis \(DateText.dayMonth(statement.dueDate))")
            }
        }
    }
}

/// One part of the month's credit: a caption over its value, each on one line.
private struct CreditPart: View {
    let title: LocalizedStringKey
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.secondaryText).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Violations, open replacement rest days and the days without findings.
struct MonthCloseCheck: View {
    let statement: MonthStatement

    var body: some View {
        Section {
            let violations = statement.violations
            if !violations.isEmpty {
                row(violations.count == 1 ? String(localized: "1 Verstoß") : String(localized: "\(violations.count) Verstöße"),
                    violations.map(Self.line).joined(separator: "\n"), Severity.violation.badgeFill, .white)
            }
            let open = statement.openObligations ?? []
            if !open.isEmpty {
                row(String(localized: "\(open.count) offen"),
                    String(localized: "Ersatzruhetag: \(open.map { "\(DateText.dayMonth($0.workDate)) bis \(DateText.dayMonth($0.due))" }.joined(separator: ", "))"),
                    Severity.warning.badgeFill, Severity.warning.badgeText)
            }
            row(String(localized: "ok"), String(localized: "Ruhezeiten, Pausen an \(statement.okWorkdays) Arbeitstagen"), Theme.positiveText, Theme.positiveBackground)
        } header: {
            Text("Prüfung ArbZG")
        } footer: {
            Text(LegalNotice.text)
        }
    }

    /// "10.05. Kunde · begründet, Arbeitgeber informiert"; date and place only for statements
    /// frozen before the status was kept.
    static func line(_ violation: StatementViolation) -> String {
        let day = [DateText.dayMonth(violation.date), violation.place].filter { !$0.isEmpty }.joined(separator: " ")
        guard let review = violation.review else { return day }
        var status = [review.reasoned ? String(localized: "begründet") : String(localized: "ohne Begründung")]
        if review.informed { status.append(String(localized: "Arbeitgeber informiert")) }
        return "\(day) · \(status.joined(separator: ", "))"
    }

    /// The badge sits on the first line of its text, also when the text runs over many lines.
    private func row(_ badge: String, _ text: String, _ fill: Color, _ textColor: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(badge)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(fill, in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(textColor)
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A done step: check mark, title, date; tapping edits the date.
struct StepRow: View {
    let title: String
    let date: Date
    let id: String
    var note = ""
    var edit: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.positive)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if !note.isEmpty { Text(note).font(.caption).foregroundStyle(Theme.secondaryText) }
            }
            Spacer()
            Text(DateText.dayMonth(LocalDate(date: date, calendar: .current)))
                .foregroundStyle(Theme.secondaryText)
                .monospacedDigit()
                .accessibilityIdentifier(id)
            if let edit {
                Button(action: edit) { Image(systemName: "pencil") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Datum ändern")
                    .accessibilityIdentifier(id + "Edit")
            }
        }
    }
}

/// An open step with its action button.
struct StepButton: View {
    let title: String
    let action: String
    let id: String
    let perform: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "circle").foregroundStyle(Theme.secondaryText)
            Text(title)
            Spacer()
            Button(action, action: perform)
                .buttonStyle(.bordered)
                .accessibilityIdentifier(id)
        }
    }
}

struct CorrectionRow: View {
    let correction: (LocalDate, String, String)
    let id: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(DateText.long(correction.0)).font(.subheadline.bold())
            Text("\(correction.1.isEmpty ? "–" : correction.1) → \(correction.2.isEmpty ? "–" : correction.2)")
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier(id)
    }
}

enum CloseStep: String, Identifiable {
    case sent, confirmed
    var id: String { rawValue }
}

/// Date (and for the confirmation a note) of a step; "Zurücksetzen" removes it again.
struct CloseStepSheet: View {
    @Environment(\.dismiss) private var dismiss
    let step: CloseStep
    let statement: MonthStatement?
    let save: (Date?, String) -> Void
    @State private var date = Date()
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                DatePicker(step == .sent ? "Gesendet am" : "Bestätigt am", selection: $date, displayedComponents: .date)
                    .accessibilityIdentifier("stepDate")
                if step == .confirmed {
                    TextField("Notiz, z. B. per E-Mail", text: $note)
                        .accessibilityIdentifier("confirmationNote")
                }
                if current != nil {
                    Button("Zurücksetzen", role: .destructive) {
                        save(nil, "")
                        dismiss()
                    }
                }
            }
            .navigationTitle(step == .sent ? "Gesendet" : "Bestätigt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        save(date, note)
                        dismiss()
                    }
                    .accessibilityIdentifier("stepSave")
                }
            }
            .onAppear {
                date = current ?? Date()
                note = statement?.confirmationNote ?? ""
            }
        }
        .presentationDetents([.medium])
    }

    private var current: Date? { step == .sent ? statement?.sentAt : statement?.confirmedAt }
}
