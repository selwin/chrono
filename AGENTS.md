# Architecture

chrono uses lightweight MVVM: SwiftUI views, a few `@Observable` view models, and services.

| Layer | What goes there | Examples |
|---|---|---|
| View | Layout, and small state only that view needs, in `@State` | `NewMeetingView`, `MeetingsView` |
| View model | Validation, async work, or state that must outlive the view | `NewMeetingViewModel` |
| Service | Google, the Keychain, writes that involve more than SwiftData, and understanding typed events | `CalendarAPI`, `GoogleAuth`, `AccountService`, `AddressBook`, `GuestSuggester`, `DateResolver` |
| Model | Saved data, as SwiftData `@Model` classes | `Account`, `CalendarEvent` |

`Shared` has a folder for each kind of file:

- `Views`: screens, each next to its view model. `Helpers` holds the structs and enums that work out what a view shows, such as `EventList`. Only views use them, and they don't draw anything
- `Models`: saved data, plain data such as `EventDraft`, and SwiftData helpers
- `Fixtures`: sample data for the Debug menu and the tests, in debug builds only
- `Services`: the services and their helpers, such as `GoogleClient` and `AccessToken`. `EventParsing` holds the ones that understand a typed title

## Rules

- **Add a view model only when a view needs one**, not one per view. Name it after its view, with the `ViewModel` suffix.
- **View models are `@MainActor @Observable` classes.** Don't use `ObservableObject`, `@Published` or `@StateObject`.
- **Whatever must outlive a view can't be owned by it.** `ChronoApp` owns `NewMeetingViewModel`, so closing the form loses neither the draft nor a request in progress.
- **Views read saved data with `@Query`**, not through a view model.
- **Services don't know about views or view models.** `CalendarAPI` returns plain structs, never SwiftData models.
- **Pass dependencies through initializers.** Use `@Environment` only for what SwiftUI provides, such as `dismiss`. `MeetingLinkOpener`, `Clipboard` and `Image.contactsApp` are exceptions: views call them directly, so the views above don't have to pass them down.
- **Use async/await**, not Combine.

`GoogleAuth` is an exception: it is a service that also holds the accounts screen's state, which is shown in Settings. `CalendarSyncService` also keeps which accounts failed to sync, and the replies that are being sent or failed, which the meetings screen shows.

`README.md` has the commands, how the app works and what the main types do. `IMPLEMENTATION_PLAN.md` has the work that remains.
