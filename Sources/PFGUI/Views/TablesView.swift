import PFKit
import SwiftUI

struct TablesView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: Set<AddressTable.ID> = []
    @State private var editing: AddressTable?

    var body: some View {
        Group {
            if model.config.tables.isEmpty {
                ContentUnavailableView {
                    Label("No Address Lists", systemImage: "tray.full")
                } description: {
                    Text("Collect addresses in a list, then use the list in as many rules as you like.")
                } actions: {
                    Button("New Address List…") { editing = model.newTable() }
                }
            } else {
                List(selection: $selection) {
                    Section {
                        ForEach(model.config.tables) { table in
                            TableRow(table: table, hasProblems: !table.problems(in: model.config.tables).isEmpty)
                                .tag(table.id)
                        }
                    } footer: {
                        Text("Double-click a list to change it. Rules can use a list as their source or destination.")
                    }
                }
                .contextMenu(forSelectionType: AddressTable.ID.self) { ids in
                    if ids.count == 1 {
                        Button("Edit…") { edit(ids) }
                    }
                    if !ids.isEmpty {
                        Divider()
                        Button("Delete", role: .destructive) { delete(ids) }
                    }
                } primaryAction: { ids in
                    edit(ids)
                }
                .onDeleteCommand { delete(selection) }
            }
        }
        .toolbar {
            ToolbarItem {
                Button("New Address List", systemImage: "plus") { editing = model.newTable() }
            }
        }
        .sheet(item: $editing) { table in
            TableEditor(
                table: table,
                isNew: !model.config.tables.contains { $0.id == table.id },
                others: model.config.tables.filter { $0.id != table.id }
            ) { saved in
                model.saveTable(saved)
                selection = [saved.id]
            }
        }
    }

    private func edit(_ ids: Set<AddressTable.ID>) {
        editing = model.config.tables.first { ids.contains($0.id) }
    }

    private func delete(_ ids: Set<AddressTable.ID>) {
        model.config.tables.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
    }
}

private struct TableRow: View {
    var table: AddressTable
    var hasProblems: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "tray.full.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Color.blue.gradient, in: .rect(cornerRadius: 7))

            VStack(alignment: .leading, spacing: 2) {
                Text(table.name)
                Text(summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if hasProblems {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help("This list has a problem. Double-click to fix it.")
            }
        }
        .padding(.vertical, 3)
    }

    private var summary: String {
        if table.addresses.isEmpty { return "Empty" }
        let shown = table.addresses.prefix(3).joined(separator: ", ")
        let more = table.addresses.count - 3
        return more > 0 ? "\(shown) and \(more) more" : shown
    }
}

private struct TableEditor: View {
    @State var table: AddressTable
    var isNew: Bool
    var others: [AddressTable]
    var onSave: (AddressTable) -> Void

    /// The addresses as typed, one per line.
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let problems = table.problems(in: others + [table])
        Form {
            Section {
                TextField("Name", text: $table.name)
            }

            Section {
                TextEditor(text: $text)
                    .font(.body.monospaced())
                    .frame(height: 180)
                    .onChange(of: text) { _, newValue in
                        table.addresses = newValue
                            .split(whereSeparator: { $0.isNewline || $0 == "," })
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty }
                    }
            } header: {
                Text("Addresses")
            } footer: {
                Text("One IP address or network per line, e.g. 203.0.113.7 or 10.0.0.0/8.")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !problems.isEmpty {
                Section {
                    ForEach(problems, id: \.self) { problem in
                        Label(problem, systemImage: "exclamationmark.triangle.fill")
                            .symbolRenderingMode(.multicolor)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { text = table.addresses.joined(separator: "\n") }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(isNew ? "Add" : "Done") {
                    onSave(table)
                    dismiss()
                }
                .disabled(!problems.isEmpty)
            }
        }
    }
}
