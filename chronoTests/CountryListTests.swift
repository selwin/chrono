import Foundation
import Testing

struct CountryListTests {
    private static func countries(_ codes: String...) -> [Country] { codes.compactMap(Country.withCode) }

    private static func matches(_ text: String) -> [String] {
        CountryList(chosen: [], searchText: text).countries.map(\.name)
    }

    @Test func everyCountryHasItsOwnCodeAndCalendar() {
        #expect(!Country.all.isEmpty)
        #expect(Set(Country.all.map(\.code)).count == Country.all.count)
        #expect(Set(Country.all.map(\.googleCalendarName)).count == Country.all.count)
    }

    @Test(arguments: [
        ("uk", ["United Kingdom", "Ukraine"]), ("cote", ["Côte d’Ivoire"]), ("COTE D'IV", ["Côte d’Ivoire"]),
        ("kor", ["South Korea", "North Korea"]), ("korea", ["South Korea", "North Korea"]),
        ("st lucia", ["St. Lucia"]), ("antigua and", ["Antigua & Barbuda"]), ("bissau", ["Guinea-Bissau"]),
        // A later word of another name, here "northern ireland", comes last.
        ("ireland", ["Ireland", "United Kingdom"]),
        ("atlantis", []),
    ])
    func searchingPutsTheBestMatchFirst(text: String, names: [String]) {
        #expect(Self.matches(text) == names)
    }

    @Test func aSingleLetterFindsOnlyTheCountrysOwnName() {
        // "Holland" and "holy see" are other names.
        #expect(Self.matches("ho").contains("Netherlands"))
        #expect(!Self.matches("h").contains("Netherlands"))
    }

    @Test func chosenCountriesComeFirst() {
        let list = CountryList(chosen: Self.countries("SG", "ID"), searchText: "  ")
        #expect(!list.isSearching)
        #expect(list.sections.map(\.heading) == ["Chosen", "All countries"])
        #expect(list.sections[0].countries.map(\.name) == ["Singapore", "Indonesia"])
        let others = list.sections[1].countries.map(\.name)
        #expect(others.prefix(2) == ["Afghanistan", "Albania"])
        #expect(others.count == Country.all.count - 2)
        #expect(!others.contains("Indonesia"))

        #expect(CountryList(chosen: []).sections == [.init(heading: nil, countries: Country.all)])
        // While searching, chosen countries stay among the others.
        #expect(CountryList(chosen: Self.countries("KP"), searchText: "kor").countries == Self.countries("KR", "KP"))
    }

    @Test func theButtonNamesWhatFits() {
        #expect(CountryList.buttonTexts(for: []) == ["None"])
        #expect(CountryList.buttonTexts(for: Self.countries("ID")) == ["Indonesia"])
        #expect(
            CountryList.buttonTexts(for: Self.countries("ID", "SG")) == [
                "Indonesia, Singapore", "Indonesia and 1 more",
            ])
        #expect(CountryList.buttonTexts(for: Self.countries("ID", "SG", "JP")) == ["Indonesia and 2 more"])
    }

    @Test func aFailureNamesOneCountryOrCountsThem() {
        #expect(CountryList.failureText(for: []) == nil)
        #expect(CountryList.failureText(for: Self.countries("JP")) == "Couldn’t download holidays in Japan")
        #expect(
            CountryList.failureText(for: Self.countries("JP", "SG")) == "Couldn’t download holidays in 2 countries")
    }
}
