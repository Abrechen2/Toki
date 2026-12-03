import SwiftUI
import UniformTypeIdentifiers
import TokiCore

struct MoreView: View {
    @Environment(AppStore.self) private var store
    @Environment(AutoBackup.self) private var autoBackup

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { SettingsView() } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Wochenplan und Konten")
                                Text(jobSummary).font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        } icon: {
                            Image(systemName: "calendar")
                        }
                    }
                    .accessibilityIdentifier("editJob")
                    NavigationLink { AutomaticSettingsView() } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Automatik")
                                if let office = store.settings.office {
                                    Text("Ort an · \(office.name)").font(.caption).foregroundStyle(Theme.positiveText)
                                } else {
                                    Text("Ort aus").font(.caption).foregroundStyle(Theme.secondaryText)
                                }
                            }
                        } icon: {
                            Image(systemName: "location.circle")
                        }
                    }
                    .accessibilityIdentifier("automatic")
                } header: {
                    Text(store.settings.jobName.isEmpty ? String(localized: "Job") : store.settings.jobName)
                }
                Section {
                    NavigationLink { CategoriesView() } label: { Label("Kategorien", systemImage: "tag") }
                        .accessibilityIdentifier("categories")
                    NavigationLink { JobsView() } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Weitere Jobs")
                                Text(jobsSummary).font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        } icon: {
                            Image(systemName: "briefcase")
                        }
                    }
                    .accessibilityIdentifier("jobs")
                    NavigationLink { PresetsView() } label: { Label("Vorlagen", systemImage: "square.stack") }
                        .accessibilityIdentifier("presets")
                    NavigationLink { BlocksSettingsView() } label: {
                        Label("Zusammenhängende Tage", systemImage: "rectangle.split.1x2")
                    }
                    .accessibilityIdentifier("blocks")
                    NavigationLink { ExportDesignView() } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Export und Design")
                                Text("PDF-Design, Excel-Vorlagen").font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        } icon: {
                            Image(systemName: "paintpalette")
                        }
                    }
                    .accessibilityIdentifier("pdfDesign")
                }
                Section {
                    NavigationLink { DataBackupView() } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Daten und Sicherung")
                                Text(backupSummary).font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        } icon: {
                            Image(systemName: "externaldrive")
                        }
                    }
                    .accessibilityIdentifier("dataBackup")
                } header: {
                    Text("Für die ganze App")
                }
                creditSection
            }
            .navigationTitle("Mehr")
        }
    }

    private var jobSummary: String {
        let hours = Hours.plain(store.settings.schedule.weeklyTargetSeconds, clock: store.settings.compliance?.isOn == true)
        return String(localized: "\(hours) h pro Woche · Überstunden, Urlaub")
    }

    private var jobsSummary: String {
        let names = store.settings.categories.filter(\.isJob).map(\.name)
        return names.isEmpty ? String(localized: "z. B. ein Nebenjob mit eigenem Export") : names.joined(separator: ", ")
    }

    private var backupSummary: String {
        guard autoBackup.folderName != nil else { return String(localized: "Automatische Sicherung aus") }
        if let last = autoBackup.lastBackup {
            return String(localized: "Zuletzt gesichert \(last.formatted(date: .abbreviated, time: .shortened))")
        }
        return String(localized: "Noch nicht gesichert")
    }

    /// Publisher credit at the bottom of the list. The wordmark is the outlined vector asset
    /// from the brand guide (never typeset); the link target is localised (DE / EN site).
    private var creditSection: some View {
        Section {
            if let url = URL(string: String(localized: "https://www.abrechen2.de/")) {
                Link(destination: url) {
                    VStack(spacing: 6) {
                        Text("Ein Projekt von")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                        Image("Abrechen2Wordmark")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 128)
                            .accessibilityLabel(Text(verbatim: "abrechen2"))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
                .accessibilityIdentifier("abrechen2Credit")
            }
        }
        .listRowBackground(Color.clear)
    }
}
