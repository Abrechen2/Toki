import Foundation

/// The legal basis of the checks, shown wherever the ArbZG mode is explained or its result is read.
/// Update the date when the checks are reviewed against the law again.
enum LegalNotice {
    static var text: String {
        String(localized: "Die Prüfungen folgen dem deutschen Arbeitszeitgesetz (ArbZG), Stand Dezember 2026. Sie sind Hinweise und keine Rechtsberatung. Für spätere Gesetzesänderungen wird keine Gewähr übernommen.")
    }
}
