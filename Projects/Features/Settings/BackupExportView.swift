import SwiftUI
import ProjectsCore
import ProjectsDesignSystem
import UniformTypeIdentifiers

/// Options for a backup (attachments, password) and the export itself.
struct BackupExportView: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.dismiss) private var dismiss

    @State private var includesAttachments = true
    @State private var isEncrypted = true
    @State private var password = ""
    @State private var confirmation = ""
    @State private var isWorking = false
    @State private var export: PendingExport?

    private var options: BackupOptions {
        BackupOptions(includesAttachments: includesAttachments, isEncrypted: isEncrypted, password: password, confirmation: confirmation)
    }

    var body: some View {
        NavigationStack {
            PageScrollView {
                CardSection(title: nil, footer: Text("Attachments can make the file large. The trash is not included.")) {
                    Toggle("Include Attachments", isOn: $includesAttachments)
                        .cardRow()
                }
                CardSection(title: nil, footer: passwordFooter) {
                    CardRows {
                        Toggle("Protect with Password", isOn: $isEncrypted)
                            .cardRow()
                            .accessibilityIdentifier("backup.encrypt")
                        if isEncrypted {
                            SecureField("Password", text: $password)
                                .textContentType(.newPassword)
                                .cardTextField()
                                .cardRow()
                                .accessibilityIdentifier("backup.password")
                            SecureField("Repeat Password", text: $confirmation)
                                .textContentType(.newPassword)
                                .cardTextField()
                                .cardRow()
                                .accessibilityIdentifier("backup.confirmation")
                        }
                    }
                }
            }
            .sheetPage()
            .navigationTitle("Export Backup")
            .toolbar {
                EditorToolbar(
                    saveTitle: "Export",
                    canSave: options.isValid && !isWorking,
                    onCancel: { dismiss() },
                    onSave: createBackup
                )
            }
            .disabled(isWorking)
            .overlay {
                if isWorking {
                    ProgressView()
                        .accessibilityLabel(Text("Working…"))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .fileExporter(
            isPresented: Binding(get: { export != nil }, set: { if !$0 { export = nil } }),
            document: export?.document,
            contentType: export?.type ?? .json,
            defaultFilename: export?.name
        ) { result in
            switch result {
            case .success:
                dependencies.toasts.show(String(localized: "Export saved"))
                dismiss()
            case .failure(let error):
                dismiss()
                dependencies.errors.present(error)
            }
        }
    }

    private var passwordFooter: Text {
        guard isEncrypted else { return Text("Anyone who has the file can read your tasks.") }
        if options.hasMismatch { return Text("The passwords do not match.").foregroundStyle(TFColor.danger) }
        return Text("At least \(BackupArchive.minimumPasswordLength) characters. Without the password the backup cannot be restored, and nobody can reset it.")
    }

    private func createBackup() {
        let options = options
        Task {
            isWorking = true
            defer { isWorking = false }
            guard let data = await dependencies.backgroundWork.exportBackup(
                includingAttachments: options.includesAttachments, password: options.effectivePassword
            ) else {
                dismiss()
                return
            }
            let date = Date.now.formatted(.iso8601.year().month().day())
            let fileExtension = options.isEncrypted ? BackupArchive.fileExtension : "json"
            export = PendingExport(
                document: ExportDocument(data: data),
                type: options.isEncrypted ? .projectsBackup : .json,
                name: "Projects-Backup-\(date).\(fileExtension)"
            )
        }
    }
}

/// The rules of the backup form.
struct BackupOptions: Equatable {
    var includesAttachments: Bool
    var isEncrypted: Bool
    var password: String
    var confirmation: String

    var hasMismatch: Bool { !confirmation.isEmpty && password != confirmation }
    var isValid: Bool { !isEncrypted || (password.count >= BackupArchive.minimumPasswordLength && password == confirmation) }
    var effectivePassword: String? { isEncrypted ? password : nil }
}
