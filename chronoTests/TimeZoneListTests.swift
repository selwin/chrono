import Foundation
import Testing

struct TimeZoneListTests {
    private static func list(
        selected: String = "Asia/Jakarta", recent: [String] = [], date: Date = winter
    ) -> TimeZoneList {
        TimeZoneList(
            local: TimeZone(identifier: "Asia/Jakarta")!, selected: TimeZone(identifier: selected)!,
            recent: recent.compactMap(TimeZone.init(identifier:)), date: date)
    }

    private static let winter = Date(timeIntervalSince1970: 1_798_527_600)
    private static let summer = winter.addingTimeInterval(182 * 86400)

    private static func names(_ rows: [TimeZoneList.Row]) -> [String] {
        rows.map { $0.cities.map(\.cityName).joined(separator: "/") }
    }

    @Test func theUsersOwnComeFirst() {
        let list = Self.list(selected: "Asia/Seoul", recent: ["Europe/London", "Asia/Seoul", "Europe/Madrid"])
        #expect(Self.names(list.own) == ["Jakarta/Bangkok", "Seoul/Tokyo", "London/Lisbon", "Madrid/Berlin"])
        #expect(list.matches(for: " ") == list.own + list.others)
        // Picking its row must not change the selected one, even at the Mac's own offset.
        #expect(Self.names(Self.list(selected: "Asia/Bangkok").own) == ["Bangkok/Jakarta"])
    }

    @Test(arguments: [winter, summer])
    func eachOffsetHasOneRow(date: Date) {
        let list = Self.list(recent: ["Europe/Paris", "Europe/Berlin", "Europe/Madrid"], date: date)
        let others = list.others.map { $0.timeZone.secondsFromGMT(for: date) }
        let all = list.own.map { $0.timeZone.secondsFromGMT(for: date) } + others
        #expect(others == others.sorted())
        #expect(Set(all).count == all.count)
    }

    @Test func rowsFollowTheClockChanges() {
        func row(at hours: Int, on date: Date) -> [String] {
            Self.names(Self.list(date: date).others.filter { $0.timeZone.secondsFromGMT(for: date) == hours * 3600 })
        }
        #expect(row(at: 1, on: Self.winter) == ["Berlin/Paris"])
        #expect(row(at: 1, on: Self.summer) == ["London/Lisbon"])
    }

    @Test(arguments: [
        ("new y", "New York"), ("york", "New York"), ("são", "Sao Paulo"), ("kolkata", "Kolkata"),
        // By country or region. "India" also starts Indianapolis.
        ("germany", "Berlin"), ("india", "Kolkata"), ("pacific", "Los Angeles"),
        ("PST", "Los Angeles"), ("utc", "GMT"),
        // A city that starts with the text is better than one in Pacific time.
        ("pa", "Paris"),
    ])
    func theBestMatchIsFirst(text: String, city: String) {
        #expect(Self.list().matches(for: text).first?.cities.map(\.cityName) == [city])
    }

    @Test func listedCitiesWinTies() {
        #expect(
            Self.names(Array(Self.list().matches(for: "s").prefix(4))) == [
                "St Johns", "Sao Paulo", "Singapore", "Seoul",
            ])
        #expect(Self.list(recent: ["Asia/Seoul"]).matches(for: "s").first?.timeZone.cityName == "Seoul")
        #expect(Self.list().matches(for: "nowhere").isEmpty)
    }
}
