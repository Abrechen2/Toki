import SwiftUI
import TokiCore

/// The text field of the findings card that a button can focus.
enum FindingsField: Hashable { case reason, basis }

/// ArbZG findings of a documented day. While Toki still asks whether part of a long day was
/// passive travel, only that question shows; afterwards one red card holds the violations with
/// the reason, the § 14 flag and when and how the employer was informed (this never removes a
/// violation), followed by warnings (orange). Hints are listed with the passed checks
/// (`DayChecklistSection`). Nothing here blocks saving.
struct FindingsCard: View {
    let findings: [Finding]
    let legalWorkSeconds: Int
    @Binding var review: DayReview
    var focus: FocusState<FindingsField?>.Binding
    let markTravel: () -> Void

    private var question: Finding? { findings.first { $0.code == .travelQuestion } }
    private var violations: [Finding] { findings.filter { $0.severity == .violation } }
    private var needsBasis: Bool {
        findings.contains { [.sundayWork, .holidayWork, .missingLegalBasis].contains($0.code) }
    }

    var body: some View {
        Section {
            if let question {
                travelCard(question)
            } else {
                if !violations.isEmpty { violationCard }
                let warnings = findings.filter { $0.severity == .warning }
                if !warnings.isEmpty { card(warnings, .warning, String(localized: "Bitte prüfen")) }
            }
            if needsBasis {
                // Labelled like the PDF ("Grundlage: …"), so a filled field still says what it is.
                VStack(alignment: .leading, spacing: 2) {
                    Text("Grundlage").font(.caption2).foregroundStyle(Theme.secondaryText)
                    TextField("z. B. Montage im Ausland, § 10", text: $review.workBasis)
                        .focused(focus, equals: .basis)
                        .accessibilityIdentifier("workBasis")
                }
                .listRowBackground(Severity.warning.color.opacity(0.12))
            }
        }
    }

    // MARK: Violations

    private var violationCard: some View {
        CardFrame(severity: .violation) {
            title(violations.count == 1 ? String(localized: "1 Verstoß gegen das ArbZG")
                  : String(localized: "\(violations.count) Verstöße gegen das ArbZG"), .violation)
            lines(violations)
            VStack(alignment: .leading, spacing: 2) {
                Text("Begründung").font(.caption2).foregroundStyle(Theme.secondaryText)
                TextField("Warum war es nicht planbar?", text: $review.reason)
                    .focused(focus, equals: .reason)
                    .accessibilityIdentifier("violationReason")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            Toggle(isOn: $review.emergency14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ausnahme nach § 14 (Notfall)")
                    Text("Nur für Notfälle und außergewöhnliche Fälle, die nicht vorhersehbar waren – keine Freigabe.")
                        .font(.caption).foregroundStyle(Theme.secondaryText)
                }
            }
            .accessibilityIdentifier("emergency14")
            Toggle("Arbeitgeber informiert", isOn: informedBinding)
                .accessibilityIdentifier("employerInformed")
            if review.employerInformedOn != nil { informedRow }
        }
    }

    /// "am 11.05. per E-Mail": date and channel of the information.
    private var informedRow: some View {
        HStack(spacing: 8) {
            Text("am").foregroundStyle(Theme.secondaryText)
            // The picker stays tappable but shows the short date of the statement ("am 11.05.").
            DatePicker("am", selection: informedDateBinding, displayedComponents: .date)
                .labelsHidden()
                .opacity(0.02) // above UIKit's 0.01 hit-test limit, so it still opens
                .overlay {
                    Text(DateText.dayMonth(review.employerInformedOn ?? .today()))
                        .monospacedDigit()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.card, in: Capsule())
                        .allowsHitTesting(false)
                }
                .fixedSize()
                .accessibilityIdentifier("employerInformedDate")
            Text("per").foregroundStyle(Theme.secondaryText)
            TextField("E-Mail, Telefon …", text: $review.employerInformedVia)
                .foregroundStyle(Theme.positiveText)
                .accessibilityIdentifier("employerInformedVia")
        }
        .font(.subheadline)
    }

    // MARK: Travel question

    /// Asks whether part of a long day was passive travel; either answer ends the question.
    private func travelCard(_ finding: Finding) -> some View {
        CardFrame(severity: .warning) {
            title(legalWorkSeconds > 36_000
                  ? String(localized: "\(Hours.text(legalWorkSeconds)) Arbeit – über 10 h")
                  : String(localized: "Bitte prüfen"), .warning)
            Text(finding.code.localizedTitle(finding))
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Text("Passive Reise wird nach den Regeln des Arbeitgebers gutgeschrieben, zählt aber nicht als Arbeitszeit nach ArbZG.")
                .font(.caption).foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: markTravel) {
                Text("Reiseabschnitt markieren").font(.headline).frame(maxWidth: .infinity, minHeight: 46)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.onWarning)
            .background(Severity.warning.color, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityIdentifier("markTravel")
            Button {
                review.travelAnswered = true
                let field: FindingsField? = !violations.isEmpty ? .reason : (needsBasis ? .basis : nil)
                DispatchQueue.main.async { focus.wrappedValue = field }
            } label: {
                Text("Nein, war Arbeit – Begründung angeben").font(.subheadline).frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Severity.warning.textColor)
            .accessibilityIdentifier("notTravel")
        }
    }

    // MARK: Parts

    private func card(_ items: [Finding], _ severity: Severity, _ text: String) -> some View {
        CardFrame(severity: severity) {
            title(text, severity)
            lines(items)
        }
    }

    private func title(_ text: String, _ severity: Severity) -> some View {
        Label(text, systemImage: severity == .hint ? "info.circle" : "exclamationmark.triangle.fill")
            .font(.subheadline.bold())
            .foregroundStyle(severity.textColor)
    }

    private func lines(_ items: [Finding]) -> some View {
        ForEach(items, id: \.self) { finding in
            Text(finding.code.localizedTitle(finding, legalWorkSeconds: legalWorkSeconds))
                .font(.subheadline)
                .foregroundStyle(.primary.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var informedBinding: Binding<Bool> {
        Binding(get: { review.employerInformedOn != nil },
                set: { review.employerInformedOn = $0 ? .today() : nil })
    }

    private var informedDateBinding: Binding<Date> {
        Binding(get: { (review.employerInformedOn ?? .today()).date() },
                set: { review.employerInformedOn = LocalDate(date: $0, calendar: .current) })
    }
}

/// One card of the findings section: tinted background, a border for warnings and violations.
private struct CardFrame<Content: View>: View {
    let severity: Severity
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(severity.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
            .overlay {
                if severity != .hint {
                    RoundedRectangle(cornerRadius: 18).stroke(severity.color, lineWidth: 1.5)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("findingsCard")
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowBackground(Color.clear)
    }
}

/// Small coloured label on a month row.
struct FindingBadge: View {
    let text: String
    let color: Color
    var filled = true
    /// Text on the fill; dark by default (orange fills).
    var textColor = Theme.onWarning

    var body: some View {
        Text(text)
            .font(.caption2.bold())
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .foregroundStyle(filled ? textColor : color)
            .background(filled ? color : color.opacity(0.18), in: Capsule())
    }
}

extension FindingBadge {
    /// A filled badge in the colours of `severity`.
    init(text: String, severity: Severity) {
        self.init(text: text, color: severity.badgeFill, textColor: severity.badgeText)
    }
}
