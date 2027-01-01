import Foundation
import Testing

struct PlainDayTests {
    @Test func aDayBeginsAtItsFirstMomentInTheTimeZone() throws {
        func startOfDay(_ day: String, _ zone: String) throws -> Date? {
            PlainDay.startOfDay(day, in: try #require(TimeZone(identifier: zone)))
        }
        #expect(try startOfDay("2026-12-31", "Pacific/Kiritimati") == Date("2026-12-30T10:00:00Z", strategy: .iso8601))
        #expect(try startOfDay("2026-12-31", "Pacific/Pago_Pago") == Date("2026-12-31T11:00:00Z", strategy: .iso8601))
        // Santiago's clocks go from 00:00 to 01:00 that day, so it has no midnight.
        #expect(try startOfDay("2026-09-06", "America/Santiago") == Date("2026-09-06T04:00:00Z", strategy: .iso8601))
        #expect(PlainDay.startOfDay("tomorrow", in: .gmt) == nil)
    }

    @Test func addingDaysCrossesMonthsAndYears() {
        #expect(PlainDay.adding(-1, to: "2027-01-01") == "2026-12-31")
        #expect(PlainDay.adding(1, to: "2028-02-28") == "2028-02-29")
    }
}
