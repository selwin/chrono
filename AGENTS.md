# Architecture

chrono uses lightweight MVVM: SwiftUI views, a few `@Observable` view models, and services.

| Layer | What goes there | Examples |
|---|---|---|
| View | Layout, and small state only that view needs, in `@State` | `NewMeetingView`, `MeetingsView` |
| View model | Validation, async work, or state that must outlive the view | `NewMeetingViewModel` |
| Service | Google, the Keychain, writes that involve more than SwiftData, and understanding typed events | `CalendarAPI`, `GoogleAuth`, `AccountService`, `AddressBook`, `GuestSuggester`, `DateResolver` |
| Model | Saved data, as SwiftData `@Model` classes | `Account`, `CalendarEvent` |

## Where files go

`Mac` holds the app's entry point and whatever works only on a Mac. Everything else goes in `Shared`, in the first folder that fits:

| Folder | What goes there | Examples |
|---|---|---|
| `Fixtures` | Sample data for the Debug menu and the tests, in debug builds only | `SampleMeetings` |
| `Services` | Services, and the types that exist to support them, such as what Google sends. Views may use these types too. `EventParsing` holds the ones that understand a typed title | `CalendarAPI`, `ProviderEvent`, `Country` |
| `Views` | Views, their view models and styles, and extensions that turn data into text to show | `MeetingsView`, `MeetingsViewModel`, `CalendarEvent+Text` |
| `Views/Helpers` | Structs and enums that work out what a view shows, without drawing it. Only views and view models use them | `EventList`, `CountryList` |
| `Models` | Only saved data and its helpers | `CalendarEvent`, `ModelContext+Chrono` |

- **Plain data that isn't saved goes by who uses it.** `Country` is in `Services` because a service needs it. `CountryList` only works out what the country picker and its setting show, so it is in `Views/Helpers`. Some older types, such as `EventDraft`, are still in `Models`.
- **Move a file when that changes**, such as when a service starts using a type from `Views/Helpers`.
- **A data file goes next to the type that reads it.**

## Rules

- **Add a view model only when a view needs one**, not one per view. Name it after its view, with the `ViewModel` suffix.
- **View models are `@MainActor @Observable` classes.** Don't use `ObservableObject`, `@Published` or `@StateObject`.
- **Whatever must outlive a view can't be owned by it.** `ChronoApp` owns `NewMeetingViewModel`, so closing the form loses neither the draft nor a request in progress.
- **Views read saved data with `@Query`**, not through a view model.
- **Services don't know about views or view models.** `CalendarAPI` returns plain structs, never SwiftData models.
- **Pass dependencies through initializers.** Use `@Environment` only for what SwiftUI provides, such as `dismiss`. `MeetingLinkOpener`, `Clipboard` and `Image.contactsApp` are exceptions: views call them directly, so the views above don't have to pass them down.
- **Use async/await**, not Combine.

`GoogleAuth` is an exception: it is a service that also holds the accounts screen's state, which is shown in Settings. `CalendarSyncService` also keeps which accounts failed to sync, and the replies that are being sent or failed, which the meetings screen shows. `PublicHolidayService` keeps the chosen countries, the source and the state of the downloads, for Settings and Holidays.

`README.md` has the commands, how the app works and what the main types do. `IMPLEMENTATION_PLAN.md` has the work that remains.
