import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The system share sheet (Save to Files, AirDrop, Mail and so on).
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Creates a backup file and opens the share sheet for it.
struct ExportBackupButton: View {
    @Environment(\.modelContext) private var context
    @State private var fileURL: URL?
    @State private var errorMessage: String?

    var body: some View {
        Button {
            do {
                fileURL = try Backup.exportFile(context)
            } catch {
                errorMessage = error.localizedDescription
            }
        } label: {
            SettingsRow(icon: "square.and.arrow.up", color: Palette.color(1), title: "Export a backup")
        }
        .foregroundStyle(.primary)
        .sheet(item: Binding(get: { fileURL.map(IdentifiedURL.init) }, set: { fileURL = $0?.url })) { file in
            ShareSheet(items: [file.url])
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
        }
        .alert("Couldn't create the backup", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }
}

private struct IdentifiedURL: Identifiable {
    let url: URL
    var id: URL { url }
}

extension View {
    /// Lets someone pick a backup file, shows what's in it, and restores it after they confirm.
    func backupImporter(isPresented: Binding<Bool>, onRestored: @escaping () -> Void = {}) -> some View {
        modifier(BackupImporter(isPresented: isPresented, onRestored: onRestored))
    }
}

private struct BackupImporter: ViewModifier {
    @Binding var isPresented: Bool
    let onRestored: () -> Void
    @Environment(\.modelContext) private var context
    @State private var pending: BackupFile?
    @State private var errorMessage: String?
    @State private var restored = false

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPresented, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    do {
                        pending = try Backup.read(Data(contentsOf: url))
                    } catch {
                        errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    }
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
            .alert("Replace your data with this backup?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
                Button("Replace my data", role: .destructive) {
                    if let pending { Backup.restoreKeepingSafetyCopy(pending, into: context) }
                    pending = nil
                    restored = true
                    onRestored()
                }
                Button("Cancel", role: .cancel) { pending = nil }
            } message: {
                Text(confirmMessage)
            }
            .alert("Backup restored", isPresented: $restored) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Everything from the backup is back, including your settings.")
            }
            .alert("Couldn't import", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
    }

    private var confirmMessage: String {
        guard let pending else { return "" }
        var text = ""
        if let date = pending.exportedAt {
            text += "Made \(date.formatted(date: .abbreviated, time: .shortened)). "
        }
        text += "It has \(pending.summary).\n\nEverything currently in the app will be replaced."
        if !SafetyCopies.isBlank(context) {
            text += " A copy of what's here now is kept in Recently Deleted for 30 days, in case you need it back."
        }
        if pending.isNewerThanApp {
            text += "\n\nThis backup is from a newer version of Your Budget. Update the app to make sure nothing is left out."
        }
        return text
    }
}
