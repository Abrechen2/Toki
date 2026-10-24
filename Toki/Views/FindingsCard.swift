import SwiftUI
import TokiCore

/// The text field of the findings card that a button can focus.
enum FindingsField: Hashable { case reason, basis }

/// ArbZG findings of a documented day: violations (red), warnings (orange), hints (grey). With a
/// violation the user can attach a reason, the § 14 flag and when the employer was informed; this
/// never removes the violation. Nothing here blocks saving.
struct FindingsCard: View {
    let findings: [Finding]
    let legalWorkSeconds: Int
    @Binding var review: DayReview
    var focus: FocusState<FindingsField?>.Binding
    let markTravel: () -> Void

    private var violations: [Finding] { findings.filter { $0.severity == .violation } }
    private var needsBasis: Bool {
        findings.contains { [.sundayWork, .holidayWork, .missingLegalBasis].contains($0.code) }
    }

    var body: some View {
        Section {
            VStack(spacing: 10) {
                if !violations.isEmpty {
                    group(violations, .violation, violations.count == 1
                          ? String(localized: "1 Verstoß gegen das ArbZG")
                          : String(localized: "\(violations.count) Verstöße gegen das ArbZG"))
                }
                let warnings = findings.filter { $0.severity == .warning }
                if !warnings.isEmpty { group(warnings, .warning, String(localized: "Bitte prüfen")) }
                let hints = findings.filter { $0.severity == .hint }
                if !hints.isEmpty { group(hints, .hint, String(localized: "Hinweise")) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("findingsCard")
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowBackground(Color.clear)
            if !violations.isEmpty { reasonRows }
            if needsBasis {
                TextField("Grundlage, z. B. Montage im Ausland, § 10", text: $review.workBasis)
                    .focused(focus, equals: .basis)
                    .accessibilityIdentifier("workBasis")
                    .listRowBackground(Severity.warning.color.opacity(0.12))
            }
        }
    }

    @ViewBuilder private var reasonRows: some View {
        let tint = Severity.violation.color.opacity(0.12)
        TextField("Begründung", text: $review.reason)
            .focused(focus, equals: .reason)
            .accessibilityIdentifier("violationReason")
            .listRowBackground(tint)
        Toggle(isOn: $review.emergency14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Ausnahme nach § 14 (Notfall)")
                Text("Nur für Notfälle und außergewöhnliche Fälle, die nicht vorhersehbar waren – keine Freigabe.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
        }
        .accessibilityIdentifier("emergency14")
        .listRowBackground(tint)
        Toggle("Arbeitgeber informiert", isOn: informedBinding)
            .accessibilityIdentifier("employerInformed")
            .listRowBackground(tint)
        if review.employerInformedOn != nil {
            DatePicker("am", selection: informedDateBinding, displayedComponents: .date)
                .accessibilityIdentifier("employerInformedDate")
                .listRowBackground(tint)
        }
    }

    private func group(_ items: [Finding], _ severity: Severity, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: severity == .hint ? "info.circle" : "exclamationmark.triangle.fill")
                .font(.subheadline.bold())
                .foregroundStyle(severity.textColor)
            ForEach(items, id: \.self) { finding in
                if finding.code == .travelQuestion {
                    travelPrompt(finding)
                } else {
                    Text(finding.code.localizedTitle(finding, legalWorkSeconds: legalWorkSeconds))
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(severity.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            if severity != .hint {
                RoundedRectangle(cornerRadius: 12).stroke(severity.color, lineWidth: 1.5)
            }
        }
    }

    /// Asks whether part of a long day was passive travel; either answer ends the question.
    private func travelPrompt(_ finding: Finding) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(finding.code.localizedTitle(finding)).font(.subheadline.bold())
                .fixedSize(horizontal: false, vertical: true)
            Text("Passive Reise wird nach den Regeln des Arbeitgebers gutgeschrieben, zählt aber nicht als Arbeitszeit nach ArbZG.")
                .font(.caption).foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Button("Reiseabschnitt markieren", action: markTravel)
                .buttonStyle(.borderedProminent)
                .tint(Severity.warning.color)
                .accessibilityIdentifier("markTravel")
            Button("Nein, war Arbeit – Begründung angeben") {
                review.travelAnswered = true
                let field: FindingsField? = !violations.isEmpty ? .reason : (needsBasis ? .basis : nil)
                DispatchQueue.main.async { focus.wrappedValue = field }
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("notTravel")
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
