import Contacts
import ContactsUI
import MessageUI
import SwiftData
import SwiftUI

struct PeopleListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Person.firstName) private var allPeople: [Person]
    @State private var adding = false
    @State private var importing = false

    private var people: [Person] { allPeople.filter { !$0.isTrashed } }

    var body: some View {
        List {
            Section {
                if people.isEmpty {
                    Text("No people yet.").foregroundStyle(Theme.secondaryText)
                }
                ForEach(people) { person in
                    NavigationLink { PersonDetailView(person: person) } label: {
                        HStack(spacing: 12) {
                            Avatar(name: person.firstName)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(person.firstName).font(.body.weight(.medium))
                                if !person.phone.isEmpty {
                                    Text(person.phone).font(.footnote).foregroundStyle(Theme.secondaryText)
                                }
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    for index in offsets { Store.trashLong(people[index]) }
                    Store.save(context)
                }
            } footer: {
                Text("Save people who pay you, like a roommate, so you can quickly add what they owe and text them a reminder.")
            }

            Section {
                Button { adding = true } label: { Label("Add someone", systemImage: "person.badge.plus") }
                Button { importing = true } label: { Label("Choose from Contacts", systemImage: "person.crop.circle.badge.plus") }
            } footer: {
                Text("Only the first name and phone number of the people you pick are saved. The app can't see the rest of your contacts.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("People")
        .sheet(isPresented: $adding) { PersonEditor(person: nil) }
        .sheet(isPresented: $importing) {
            ContactPicker { picked in
                for contact in picked {
                    let name = contact.givenName.isEmpty ? contact.familyName : contact.givenName
                    let phone = contact.phoneNumbers.first?.value.stringValue ?? ""
                    guard !name.isEmpty else { continue }
                    context.insert(Person(firstName: name, phone: phone))
                }
                try? context.save()
            }
            .ignoresSafeArea()
        }
    }
}

struct Avatar: View {
    @Environment(\.accent) private var accent
    let name: String
    var size: CGFloat = 36

    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(accent.color)
            .frame(width: size, height: size)
            .background(accent.soft, in: Circle())
    }
}

struct PersonDetailView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    @Environment(\.accent) private var accent
    let person: Person
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var budgets: [Budget]
    @Query private var items: [RecurringItem]
    @AppStorage(SettingsKey.messageTemplate) private var template = MessageTemplate.defaultText
    @AppStorage(SettingsKey.featureOwed) private var owedOn = false
    @State private var editing = false
    @State private var addingOneTime = false
    @State private var addingOwed = false
    @State private var loggingPayment = false
    @State private var editingItem: RecurringItem?
    @State private var checkingOff: Occurrence?
    @State private var messageBody: String?

    var body: some View {
        let ledger = ledgerStore.ledger
        let owed = ledger.items.filter { $0.activePerson?.id == person.id && !$0.isOneTime }
        let waiting = MoneyOwed.open(ledger).filter { $0.item.activePerson?.id == person.id }
        let history = ledger.entriesNewestFirst.filter { $0.activePerson?.id == person.id }
        List {
            Section {
                HStack(spacing: 14) {
                    Avatar(name: person.firstName, size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(person.firstName).font(Theme.display(26))
                        if !person.phone.isEmpty {
                            Text(person.phone).foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
                .listRowBackground(Color.clear)
            }

            Section {
                if owedOn {
                    Button { addingOneTime = true } label: { Label("Add one-time money owed", systemImage: "arrow.left.arrow.right") }
                }
                Button { addingOwed = true } label: { Label("Add repeating money \(person.firstName) owes you", systemImage: "calendar.badge.plus") }
                Button { loggingPayment = true } label: { Label("Log a payment", systemImage: "plus.circle") }
            }

            if !waiting.isEmpty {
                Section("Not paid yet") {
                    ForEach(waiting) { occurrence in
                        Button { checkingOff = occurrence } label: { OccurrenceRow(occurrence: occurrence, ledger: ledger) }
                            .buttonStyle(.plain)
                            .swipeActions {
                                if occurrence.item.isIncome && MessageComposer.canSend && !person.phone.isEmpty {
                                    Button {
                                        let remaining = max(0, ledger.expectedAmount(occurrence.item, on: occurrence.date) - ledger.paidSoFar(occurrence.item, on: occurrence.date))
                                        messageBody = MessageTemplate.fill(template, name: person.firstName, amount: Money.format(remaining), reason: occurrence.item.name, date: occurrence.date)
                                    } label: { Label("Text", systemImage: "message.fill") }
                                    .tint(accent.color)
                                }
                            }
                    }
                }
            }

            if !owed.isEmpty {
                Section("Repeating") {
                    ForEach(owed) { item in
                        Button { editingItem = item } label: { RecurringRow(item: item, ledger: ledger) }
                            .buttonStyle(.plain)
                    }
                }
            }

            Section("History") {
                if history.isEmpty { Text("Nothing yet.").foregroundStyle(Theme.secondaryText) }
                ForEach(history) { EntryRowLink(entry: $0, showBudget: ledger.budgets.count > 1) }
            }

            Section {
                Button("Delete \(person.firstName)", role: .destructive) {
                    Store.trashLong(person)
                    Store.save(context)
                    dismiss()
                }
            } footer: {
                Text("Their past payments stay in your history. You can restore them from Recently Deleted for 30 days.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } }
        }
        .sheet(isPresented: $editing) { PersonEditor(person: person) }
        .sheet(isPresented: $addingOwed) { RecurringEditor(kind: .income, person: person) }
        .sheet(isPresented: $addingOneTime) { MoneyOwedEditor(person: person) }
        .sheet(isPresented: $loggingPayment) { EntryEditor(kind: .income, person: person) }
        .sheet(item: $editingItem) { ItemEditor(item: $0) }
        .sheet(item: $checkingOff) { CheckOffSheet(occurrence: $0) }
        .sheet(item: Binding(get: { messageBody.map(MessageBox.init) }, set: { messageBody = $0?.body })) { box in
            MessageComposer(recipients: [person.phone], body: box.body).ignoresSafeArea()
        }
    }
}

private struct MessageBox: Identifiable {
    let body: String
    var id: String { body }
}

struct PersonEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    private let existing: Person?
    @State private var name: String
    @State private var phone: String

    init(person: Person?) {
        existing = person
        _name = State(initialValue: person?.firstName ?? "")
        _phone = State(initialValue: person?.phone ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("First name", text: $name)
                        .textInputAutocapitalization(.words)
                        .textContentType(.givenName)
                    TextField("Phone number (optional)", text: $phone)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                } footer: {
                    Text("The phone number is used to send reminder texts. Messages opens with the text ready, and you tap Send.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(existing == nil ? "New person" : "Edit person")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let person = existing ?? Person(firstName: name, phone: phone)
                        person.firstName = name.trimmingCharacters(in: .whitespaces)
                        person.phone = phone.trimmingCharacters(in: .whitespaces)
                        if existing == nil { context.insert(person) }
                        try? context.save()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: - System pickers

/// Apple's contact picker. The app only receives the contacts the user taps,
/// so it never needs permission to read the whole address book.
struct ContactPicker: UIViewControllerRepresentable {
    let onPick: ([CNContact]) -> Void

    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.displayedPropertyKeys = [CNContactGivenNameKey, CNContactPhoneNumbersKey]
        return picker
    }

    func updateUIViewController(_ controller: CNContactPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        let onPick: ([CNContact]) -> Void
        init(onPick: @escaping ([CNContact]) -> Void) { self.onPick = onPick }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contacts: [CNContact]) {
            onPick(contacts)
        }
    }
}

/// Opens Messages with the recipient and text filled in. The user taps Send themselves.
struct MessageComposer: UIViewControllerRepresentable {
    let recipients: [String]
    let body: String
    @Environment(\.dismiss) private var dismiss

    static var canSend: Bool { MFMessageComposeViewController.canSendText() }

    func makeUIViewController(context: Context) -> UIViewController {
        guard Self.canSend else {
            let alert = UIViewController()
            let host = UIHostingController(rootView: CannotTextView(message: body, close: { dismiss() }))
            alert.addChild(host)
            host.view.frame = alert.view.bounds
            host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            alert.view.addSubview(host.view)
            return alert
        }
        let controller = MFMessageComposeViewController()
        controller.recipients = recipients
        controller.body = body
        controller.messageComposeDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: { dismiss() }) }

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let dismiss: () -> Void
        init(dismiss: @escaping () -> Void) { self.dismiss = dismiss }

        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            dismiss()
        }
    }
}

/// Shown on devices that can't send texts (like the Simulator), so the message can still be copied.
private struct CannotTextView: View {
    let message: String
    let close: () -> Void
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("This device can't send texts, but you can copy the message and send it another way.")
                    .foregroundStyle(Theme.secondaryText)
                Text(message)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.cardRaised, in: RoundedRectangle(cornerRadius: Theme.smallRadius))
                Button(copied ? "Copied" : "Copy message") {
                    UIPasteboard.general.string = message
                    copied = true
                }
                .buttonStyle(.borderedProminent)
                Spacer()
            }
            .padding()
            .navigationTitle("Can't send texts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } }
        }
    }
}
