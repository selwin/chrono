import Foundation

/// Where public holidays come from, as chosen in Settings.
enum PublicHolidaySource: String {
    // Saved in UserDefaults, so renaming one would lose the choice.
    case google, vacanza

    func api(session: URLSession) -> any PublicHolidayAPI {
        switch self {
        case .google: GoogleHolidayAPI(session: session)
        case .vacanza: VacanzaHolidayAPI(session: session)
        }
    }
}
