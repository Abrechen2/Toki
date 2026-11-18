import SwiftData

/// The one SwiftData container: the app and the Shortcuts action open the same store.
enum AppPersistence {
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        try ModelContainer(for: DayModel.self, EntryModel.self, SettingsModel.self, VisitModel.self, ChangeModel.self,
                           ExportTemplateModel.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: inMemory))
    }

    /// Shared by everything that runs inside the app process, so no second container opens the file.
    @MainActor static let shared = Result { try makeContainer() }
}
