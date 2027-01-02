import Foundation

/// A source of public holidays. Each one turns its own format into `ProviderHoliday`.
protocol PublicHolidayAPI: Sendable {
    /// The public holidays of a country or region, which can include past ones. Throws unless all of them could be read,
    /// because the result replaces the saved holidays.
    func listHolidays(in country: Country) async throws -> [ProviderHoliday]
}

extension URLSession {
    /// Throws for any status but 200.
    func file(at url: URL) async throws -> Data {
        let (data, response) = try await data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}
