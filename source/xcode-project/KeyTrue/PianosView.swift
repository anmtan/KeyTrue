import SwiftUI
import UniformTypeIdentifiers

struct PianosView: View {
    @EnvironmentObject var model: AppModel
    @State private var naming = false
    @State private var newName = ""
    @State private var importing = false
    @State private var toDelete: Piano?

    var body: some View {
        NavigationStack {
            List {
                Section("Open now") {
                    TextField("Name", text: $model.piano.name)
                    TextField("Notes (make, serial, place)", text: $model.piano.notes, axis: .vertical)
                    LabeledContent("Strings measured", value: "\(model.piano.measuredCount) of 88")
                    LabeledContent("Keys tuned", value: "\(model.piano.tunedCount) of 88")
                }
                Section("Saved") {
                    ForEach(model.library) { row($0) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.back.ignoresSafeArea())
            .navigationTitle("Pianos")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button { importing = true } label: { Image(systemName: "square.and.arrow.down") }
                        .accessibilityLabel("Import a piano")
                    Button { newName = ""; naming = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("New piano")
                }
            }
            .alert("New piano", isPresented: $naming) {
                TextField("Name", text: $newName)
                Button("Create") { model.newPiano(named: newName) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("File problem", isPresented: hasFileError) {
                Button("OK", role: .cancel) {}
            } message: { Text(model.fileError ?? "") }
            .confirmationDialog("Delete \(toDelete?.name ?? "this piano")?", isPresented: isDeleting, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let p = toDelete { model.delete(p) }
                    toDelete = nil
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result { model.importFile(url) }
            }
        }
    }

    private var hasFileError: Binding<Bool> {
        Binding(get: { model.fileError != nil }, set: { if !$0 { model.fileError = nil } })
    }

    private var isDeleting: Binding<Bool> {
        Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } })
    }

    private func row(_ p: Piano) -> some View {
        Button { model.open(p) } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(p.name).foregroundColor(Theme.ivory)
                    Text(p.modified, style: .date).font(.caption).foregroundColor(Theme.muted)
                }
                Spacer()
                if p.id == model.piano.id { Image(systemName: "checkmark").foregroundColor(Theme.brass) }
            }
        }
        .swipeActions(edge: .trailing) {
            Button("Delete") { toDelete = p }.tint(.red)
            Button("Copy") { model.duplicate(p) }.tint(.gray)
        }
        .contextMenu {
            ShareLink("Export", item: PianoStore.url(p))
            Button("Duplicate") { model.duplicate(p) }
            Button("Delete", role: .destructive) { toDelete = p }
        }
    }
}
