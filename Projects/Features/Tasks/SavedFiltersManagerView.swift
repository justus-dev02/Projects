import SwiftUI
import ProjectsData

/// Renames, reorders and deletes saved filters.
struct SavedFiltersManagerView: View {
    @Environment(\.dismiss) private var dismiss
    let model: TaskListModel
    let savedFilters: [SavedFilter]

    @State private var renamed: SavedFilter?
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(savedFilters) { saved in
                    Button {
                        newName = saved.name
                        renamed = saved
                    } label: {
                        Label(saved.name, systemImage: saved.symbolName)
                    }
                    .foregroundStyle(.primary)
                }
                .onDelete { model.deleteSavedFilters(at: $0, in: savedFilters) }
                .onMove { model.moveSavedFilters(fromOffsets: $0, toOffset: $1) }
            }
            .navigationTitle("Saved Filters")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
                #endif
            }
            .alert("Rename Filter", isPresented: Binding(get: { renamed != nil }, set: { if !$0 { renamed = nil } })) {
                TextField("Filter name", text: $newName)
                Button("Cancel", role: .cancel) { renamed = nil }
                Button("Save") {
                    if let renamed { model.renameSavedFilter(renamed, to: newName) }
                    renamed = nil
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 320)
        #endif
    }
}
