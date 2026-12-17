import SwiftUI

/// Settings → Your data → "Export to a spreadsheet": opens the choices below.
struct SpreadsheetExportButton: View {
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            SettingsRow(icon: "tablecells", color: Palette.color(8), title: "Export to a spreadsheet")
        }
        .foregroundStyle(.primary)
        .sheet(isPresented: $showing) { SpreadsheetExportView() }
    }
}

/// Pick which dates to include, then share a CSV file of activity.
struct SpreadsheetExportView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    @Environment(\.dismiss) private var dismiss

    enum Range: String, CaseIterable, Identifiable {
        case all, thisYear, lastYear, custom
        var id: String { rawValue }
        var label: String {
            switch self {
            case .all: "Everything"
            case .thisYear: "This year"
            case .lastYear: "Last year"
            case .custom: "Choose dates"
            }
        }
    }

    @State private var range: Range = .all
    @State private var start = Calendar.current.date(byAdding: .month, value: -1, to: Calendar.current.startOfDay(for: .now))!
    @State private var end = Calendar.current.startOfDay(for: .now)
    @State private var fileURL: URL?
    @State private var errorMessage: String?

    private var interval: DateInterval? {
        let cal = Calendar.current
        let now = ledgerStore.ledger.now
        switch range {
        case .all: return nil
        case .thisYear: return cal.dateInterval(of: .year, for: now)
        case .lastYear: return cal.dateInterval(of: .year, for: cal.date(byAdding: .year, value: -1, to: now)!)
        case .custom:
            let from = cal.startOfDay(for: min(start, end))
            return DateInterval(start: from, end: cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: max(start, end)))!)
        }
    }

    var body: some View {
        let ledger = ledgerStore.ledger
        let count = interval.map { ledger.rows(ledger.rows, in: $0).count } ?? ledger.rows.count
        NavigationStack {
            Form {
                Section {
                    Picker("Include", selection: $range) {
                        ForEach(Range.allCases) { Text($0.label).tag($0) }
                    }
                    if range == .custom {
                        DatePicker("From", selection: $start, displayedComponents: .date)
                        DatePicker("To", selection: $end, displayedComponents: .date)
                    }
                } footer: {
                    Text(count == 1 ? "1 entry will be included." : "\(count) entries will be included.")
                }

                Section {
                    Button {
                        do {
                            fileURL = try SpreadsheetExport.file(ledger, range: interval, name: fileName)
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    } label: {
                        Text("Export").font(.headline).frame(maxWidth: .infinity)
                    }
                    .disabled(count == 0)
                } footer: {
                    Text("Makes a CSV file with every purchase, income and transfer: date, type, amount, tax, category, item, budget, note and who it was with. It opens in Numbers, Excel and Google Sheets.\n\nThis is a copy for reading, not a backup. It can't be imported back into the app. To keep all your data safe, use \"Export a backup\".")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Export to a spreadsheet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: Binding(get: { fileURL.map(SharedFile.init) }, set: { fileURL = $0?.url })) { file in
                ShareSheet(items: [file.url])
                    .presentationDetents([.medium, .large])
                    .ignoresSafeArea()
            }
            .alert("Couldn't create the file", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var fileName: String {
        let today = Date.now.formatted(.iso8601.year().month().day())
        return "Your Budget activity \(today).csv"
    }
}

private struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}
