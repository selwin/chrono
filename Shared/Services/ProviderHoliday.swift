import Foundation

/// A public holiday as a source lists it. Every `PublicHolidayAPI` returns these, whatever its own format.
struct ProviderHoliday: Equatable {
    /// Stays the same between downloads. Unique within a country.
    let id: String
    let title: String
    /// As in `PlainDay`. A longer holiday is one `ProviderHoliday` for each day.
    let date: String
    /// Empty if the source has none.
    let notes: String
}
