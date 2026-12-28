import Contacts
import Testing

struct AddressBookTests {
    @Test(arguments: [
        ("jos", true), ("SAN", true), ("José san", true), ("santos j", true), ("luc", true), ("jl@ex", true),
        ("ose", false), ("jose budi", false), ("example", false), (" ", false),
    ])
    func matchesTheStartOfAnyWordInTheNameOrOfTheEmail(typed: String, isMatch: Bool) {
        let person = AddressBook.Person(name: "José-Luc Santoso", email: "jl@example.com")
        #expect(person.matches(typed) == isMatch)
    }

    @Test func aCardGivesOnePersonPerUsableAddress() {
        let card = CNMutableContact()
        card.givenName = "Budi"
        card.familyName = "Santoso"
        card.emailAddresses = ["Budi@Example.com ", "budi at work", "budi@work.example"].map {
            CNLabeledValue(label: nil, value: $0 as NSString)
        }
        #expect(
            AddressBook.people(from: card) == [
                AddressBook.Person(name: "Budi Santoso", email: "budi@example.com"),
                AddressBook.Person(name: "Budi Santoso", email: "budi@work.example"),
            ])
    }
}
