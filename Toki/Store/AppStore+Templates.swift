import Foundation
import SwiftData
import TokiCore

/// An imported employer template with its decoded mapping.
struct ExportTemplate: Identifiable, Hashable {
    var id: UUID
    var name: String
    var fileData: Data
    var mapping: TemplateMapping
    var createdAt: Date

    static func == (lhs: ExportTemplate, rhs: ExportTemplate) -> Bool { lhs.id == rhs.id && lhs.mapping == rhs.mapping && lhs.name == rhs.name }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension AppStore {
    /// Stored templates, newest first. A template whose mapping cannot be read is left out.
    func exportTemplates() -> [ExportTemplate] {
        let models = (try? context.fetch(FetchDescriptor<ExportTemplateModel>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
        return models.compactMap { model in
            guard let mapping = try? JSONDecoder().decode(TemplateMapping.self, from: model.mappingJSON) else { return nil }
            return ExportTemplate(id: model.id, name: model.name, fileData: model.fileData, mapping: mapping, createdAt: model.createdAt)
        }
    }

    func saveTemplate(_ template: ExportTemplate) {
        let json: Data
        do { json = try JSONEncoder().encode(template.mapping) } catch { fail(error); return }
        let id = template.id
        transaction {
            if let model = try context.fetch(FetchDescriptor<ExportTemplateModel>(predicate: #Predicate { $0.id == id })).first {
                model.name = template.name
                model.mappingJSON = json
            } else {
                context.insert(ExportTemplateModel(id: id, name: template.name, fileData: template.fileData,
                                                   mappingJSON: json, createdAt: template.createdAt))
            }
        }
    }

    func deleteTemplate(_ id: UUID) {
        transaction {
            try context.fetch(FetchDescriptor<ExportTemplateModel>(predicate: #Predicate { $0.id == id })).forEach(context.delete)
        }
    }
}
