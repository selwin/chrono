# chrono

A small Mac app for creating Google Calendar meetings with a Meet link and joining the ones you're invited to. Right now it connects Google accounts, creates meetings from them, suggests guests you've invited recently or often together and, as you type, anyone you've invited before or, if you allow it, have in Apple Contacts, lists the events in your primary calendars, and answers invitations; `IMPLEMENTATION_PLAN.md` has what comes next. chrono doesn't edit meetings or create repeating ones; each meeting has an **Open in Google Calendar** link for that.

## Setup

You need macOS 27, Xcode 27 and `brew install xcodegen`.

### 1. Google client

In the [Google Cloud console](https://console.cloud.google.com/), once per developer:

1. Create a project and enable the **Google Calendar API**.
2. Under **Audience**, choose **External** and add each Google account you'll connect under **Test users**. Don't choose Personal: it allows only one Google account and can't be changed later. Sign-ins expire after 7 days while the app is in Testing, and chrono then offers **Reconnect**. To avoid that, publish the app, which needs a public home page, privacy policy and terms of service. Until Google verifies it, only 100 new users can ever sign in.
3. Under **Data Access**, add the scopes `openid`, `email` and `https://www.googleapis.com/auth/calendar.events.owned`.
4. Under **Clients**, create a client of type **Desktop app**.
5. Copy `Config/Local.example.xcconfig` to `Config/Local.xcconfig` and paste in the client ID and secret. Git ignores that file.

Google warns that the app is unverified when you sign in. Choose **Advanced** to continue.

### 2. Signing

Without a certificate, macOS treats every rebuild as a different app, so it can stop chrono from removing accounts that an earlier build saved.

In Xcode, open Settings > Accounts, add your Apple ID and create an **Apple Development** certificate. Then, in `Config/Local.xcconfig`, uncomment `CODE_SIGN_IDENTITY` and add `DEVELOPMENT_TEAM` with your team ID. The build fails without the team.

## Commands

- `make run` builds and opens the app
- `make test` runs the tests
- `make open` opens the project in Xcode
- `make format` formats the code
- `make lint` runs SwiftLint
- `make hooks` installs the git hooks; `make hooks-all` runs them over every file

## Git hooks

After cloning, run this once:

```bash
brew install prek swiftlint && make hooks
```

Each commit then formats and lints the staged files. When a hook rewrites a file, the commit stops: re-stage the file and commit again.

Pull requests run the same hooks and `make test` on GitHub (`.github/workflows/ci.yml`).

## How it works

chrono talks to Google directly, with no server in between. Google Calendar is the source of truth, and chrono keeps a copy of your meetings so it can show them quickly and offline.

### Signing in

- Sign-in runs in your default browser and returns to chrono through a local port. chrono asks to manage events only on calendars you own.
- Google lets you untick the calendar permission. chrono then refuses the account and says why.
- If a Workspace blocks chrono, Google may say so only in the browser. The waiting screen has the client ID to give an admin.
- Accounts are checked when Settings opens and whenever a request needs a new token. **Reconnect** appears once Google refuses a sign-in, and the info icon beside a problem shows the reason. Being offline changes nothing.

### Creating a meeting

- One request creates the event, asks for a Meet link and emails the guests. Nothing is sent until you click Create or press ⌘Return.
- **No duplicates**: a draft keeps one event ID. If Google may already have the meeting, such as after a timeout, the draft is locked, and **Try again** looks for that ID before sending it again.
- Google makes the Meet link after it replies, so chrono asks again after 1, 2, 4 and 8 seconds. Later refreshes pick up a slower one.
- Closing the form keeps the draft, until chrono quits.

### Typing a prompt

Typing "Design sync tomorrow at 14" in the first field fills in the title, start and end. A prompt can also set the time zone when it names one. English only.

| Part | Examples |
|---|---|
| Day | today, tomorrow, friday, next friday, in 3 days, a week from friday, 5 jan, jan 5, the 15th, 2027-01-08 |
| Time | 14:00, 2pm, at 3, friday 3, noon, tonight at 8 |
| Range or length | 15:00-16:00, 3-4pm, 10 to 11, between 2 and 4pm, 45 min, for an hour and a half |
| Time zone | 9am pst, 9am singapore time |

- **Weekdays**: "thursday" is the next one to come, and never today. "Next thursday" is in the following week, and weeks start on Monday. On Monday, 28 Dec 2026, they are 31 Dec and 7 Jan.
- **Dates without a year** are the next time that date comes. "Tomorrow" is counted where you are, even if you type another time zone.
- **Hours**: 1 to 7 without am or pm means afternoon. "3am", "07:00" and "15:00" are taken literally.
- **Length** is 60 minutes unless you type one.
- **Unclear words are left alone**, because a wrong guess emails real people: "3/15", "next week", "in 2 hours", "friday 3 people", "release 7.30".
- **Guests are never read from the prompt**, for the same reason. Names and addresses stay in the title.
- **The title** is what remains without the words that filled in another field, and without joining words such as "at" beside them. Once you edit it, the prompt no longer changes it. If you clear it, the title from the prompt comes back when you leave the field.
- **For the other fields, the latest change wins** between the prompt and what you set yourself. Reopening the form doesn't read the prompt again, so "tomorrow" keeps its day.

`EventTitleTests`, `PhraseTests`, `DateResolverTests` and `RegexEventParserTests` cover prompt parsing and title extraction.

### Choosing a time zone

Each offset has one row with up to two cities, such as "Berlin/Paris +1". Picking it picks the first city. The Mac's offset comes first, then the selected one and those of the last four time zones picked. The other common offsets follow, from west to east, with their best-known cities. The rarest, such as Eucla's +8:45, are found only by typing.

Offsets are those on the meeting's day, so clock changes can change which cities share a row.

- **Any city in macOS's time zone list is found by typing** its name, a country or region that has its own time, such as "Germany" or "Pacific", or an abbreviation, such as "PST". A country with several time zones, such as the United States, has no single match.
- **The keyboard works throughout**: the arrow keys move, Return picks, and Escape closes only the list.

### Adding guests

Guests are listed below the Guests field, with their name if Apple Contacts has it. The × removes one, and so does Backspace in the empty field for the last one.

- **To add someone**, click a suggestion, or press Return or Tab on a match. A typed address is added by Return, a comma, a semicolon, a space, or leaving the field.
- **Several can be pasted at once**, separated by commas, semicolons, spaces or line breaks. `Name <address>` works too, but only the address is kept.
- **Only email addresses are added.** Anything else stays in the field with an error, and Create is disabled until the field is empty.

### Suggesting guests

| Guests field | Who is offered |
|---|---|
| Blank | Up to four past guests, below the field: the ones most often invited together with the guests already added |
| Part of a name or address | Up to five matches, in a list over the guests: past guests, then people in Apple Contacts |

- **The sending account's guests come first.** Within each group, matches are ordered by most recent invite. Suggestions below the field are ordered by how many past invites they share with the guests already added, and the most recent invite breaks ties. Each address is offered once, and never if it is already a guest.
- **Return and Tab add the highlighted match**, which is the first one until you use the arrow keys. A full address stands for itself: `ana@example.co` never becomes `ana@example.com` unless you pick it.
- **People you've invited before** are matched by the start of their address or, if Apple Contacts has it, by name. chrono remembers a guest only when it creates a meeting with them.
- **People in Apple Contacts** fill the places that are left, but only as you type, because they have no invite date. chrono reads Contacts only if you allow it in Settings, and saves only the addresses you invite.
- **Labels**: a button below the field shows the first name if Apple Contacts has it, and the address if it doesn't or if two buttons would look the same. Its tooltip always has the address. Long addresses in a small window can leave room for fewer buttons.
- **Forgetting**: the × on a match, or **Forget** in a button's right-click menu (Delete on the keyboard), removes an address from the contacts and saved guest lists of every account. Inviting it again brings it back. Someone who is also in Apple Contacts can still be offered as you type, and a saved title can still contain the address.

### Listing events

- chrono asks Google every 60 seconds while its window is open, when you switch to it, and after creating a meeting or answering for a whole series. See [Syncing events](#syncing-events).
- It loads and lists each account's primary calendar, from 24 hours ago to a year ahead. One-off meetings made in chrono are also loaded beyond that, or a sync would remove one just created for two years ahead.
- It lists every event except cancelled ones and your own that you declined. An event leaves the list as soon as a sync finds that it was cancelled or deleted. Only links that Google supplies can be joined.
- **Each event is one of three kinds**:

  | `CalendarEvent.Kind` | What it covers |
  |---|---|
  | `meeting` | Someone else is invited, or there is a link to join, even one Google is still making, or it was created in chrono |
  | `birthday` | Google marks it as a birthday |
  | `other` | Everything else, such as an appointment, a flight or focus time |

- **Four buttons choose what the list shows**: All, Meetings, Other Events or Birthdays. chrono always opens on All.
- **The choice changes only the list.** The open event stays open even if the list no longer shows it, and Up next stays the same. Creating a meeting doesn't change the choice, so Other Events and Birthdays don't show the new one.
- **Up next is always a meeting with a time.** Other kinds and all-day events can run for days, and would hide the next meeting to join.
- **An all-day event** comes before the day's other events. One that lasts several days is listed once, under its first day and then under Today until it ends. After a sync, it keeps its day when the Mac's time zone changes. Until then, one saved by an older version can show on the wrong day.
- **The same all-day event in several accounts** is one row that says "2 calendars", and the details name the accounts. Events are the same if they have the same title, ignoring upper and lower case, and the same first and last day, because Google gives the copies of a birthday no ID in common.
- **Replying and deleting work on the copy that is open.** Clicking the row opens one you can delete, or else the first. Every copy stays saved, so removing an account doesn't lose the other's.
- An invitation you haven't answered is marked **Reply** until it ends, if Google identifies you as one of its guests. It doesn't when only a group was invited. One you declined stays listed as **Declined**, but is never Up next.
- An account that fails to load keeps its saved meetings, and the problem shows below the list.

- A meeting that several of your accounts are invited to is listed once for each, with its own answer.
- Invitations that Google keeps off your calendar aren't listed. It can do that for unknown senders, until you answer by email.

### Listing public holidays

- The sidebar switches between Events and Holidays. chrono always opens on Events, which stays as you left it while Holidays is showing.
- **Holidays appear only in Holidays**, never in Events. Nothing in the list can be selected.
- It lists every saved holiday of the countries chosen in Settings until its day has passed. chrono saves them up to two years ahead, or less if the source lists less.
- **Settings chooses the source**, Vacanza (the default) or Google, for every country. Changing it deletes the saved holidays and downloads them again at once, so the list never mixes the two.
- **The refresh button in Settings** downloads every chosen country at once, without waiting for the daily refresh. If one fails, its saved holidays stay, and the button shows an exclamation mark with the countries that failed in its tooltip. Beside it is the time of the last sync, which is the oldest one if the countries differ.
- **One row** covers the same name on the same days in several countries. Capital letters and the style of apostrophes don't matter, but other differences do, so "Idul Fitri" and "Hari Raya Puasa" each have a row.
- **Longer holidays have a row for each day**, because Google and vacanza list each day separately. A saved holiday therefore has one `day`.

### Replying to invitations

An invitation you haven't answered shows a picture and "Are you attending?" with **Yes**, **No** and **Maybe**. Your answer then takes their place, with a pencil to change it. The question and the answer both go once the meeting ends.

- **Only the organizer is emailed**, as far as we could test. See [Sending replies](#sending-replies).
- **For a repeating meeting**, chrono asks whether the answer is for only this meeting or for every one. Answering for every meeting replaces the answers you gave to single ones, and deletes their comments.
- **If a reply fails**, your previous answer, or the question, comes back with the reason below it. After a timeout or a server error, Google may still have the reply, so the message says that trying again can send another email.
- **You can be invited to only some meetings of a series.** "Every event" then fails, and the message suggests "Only this event".
- **The picture** is one of 14, chosen from the meeting's `iCalUID`, so a meeting or series has the same one on every launch and every Mac.

### Guests, notes and attachments

- The details show up to ten guests and six lines of notes. **Show all** opens the rest in a second card. Done, Escape, a click on the edge behind it, choosing a meeting or opening the form closes it.
- You come first in the guests. The organizer is shown separately.
- A meeting's Google Calendar description is shown as **Notes**, below its attached files. Files the notes already link to aren't listed again.
- Notes keep their text, lists and links, but not bold text, images or other formatting.
- Anyone who invites you can write these, so notes link only to `https`, `http` and `mailto` addresses, and only attachments with an `https` address are listed.

### Deleting a meeting

- Only the organizer can delete, and the guests get a cancellation email. For a repeating meeting, only that occurrence goes.
- The meeting stays listed until Google confirms.

### What is stored

| Where | What |
|---|---|
| `~/Library/Application Support/com.selwin.chrono/chrono.store` | Accounts, public holidays, meetings with their notes and links to attachments, the addresses each account has invited, and an invite history. The addresses and the history exist only on this Mac |
| Keychain | Each account's sign-in tokens. Never in the file above, because it isn't encrypted |
| App preferences | The last account used to create a meeting, the last four time zones picked, the app chosen for joining video calls, the codes of the countries whose holidays are shown, and where the holidays come from |

**The invite history** has the title, guests, start time and confirmation time of each meeting chrono created with guests. The confirmation time is when chrono first knew the meeting exists, which can be later than Google created it. It shows who is often invited together. It is kept for a year, even if the meeting is deleted, and goes when its account is removed. Older entries are deleted when chrono opens and after it saves a new meeting. The limit covers only this history, so someone you last invited longer ago can still be suggested.

## Code

One SwiftUI app for macOS 27, in Swift 6, with saved data in SwiftData. AppAuth, which handles sign-in, is the only dependency. `AGENTS.md` has the architecture rules.

`Shared` holds nearly everything. `Mac` holds the app's entry point, browser sign-in, the clipboard, the Contacts icon, `NotesText` and `MeetingLinkOpener`, and only it may import AppKit, so an iPhone app stays possible. Views use `Clipboard`, `Image.contactsApp`, `NotesText` and `MeetingLinkOpener` directly, so an iPhone app would need its own version of each.

| Type | What it does |
|---|---|
| `Account`, `CalendarEvent`, `Contact`, `PastInvite` | The saved data: accounts, their meetings, the people they have invited, and who was invited to each meeting |
| `PublicHoliday` | A saved public holiday, with its country or region as an ISO code, such as "GB" |
| `GoogleAuth`, `BrowserSignIn` | Connect, check and reconnect accounts, and supply access tokens |
| `AccountService`, `AccountKeychain` | Keep saved accounts in step with their tokens |
| `CalendarAPI`, `ProviderEvent` | Google Calendar's requests, and its events as Google sends them |
| `CalendarSyncService` | Saves what Google returns, removes what is gone, and sends replies to invitations. See [Syncing events](#syncing-events) |
| `Country` | A country or region that Google has public holidays for, and the list of all of them |
| `PublicHolidayAPI`, `ProviderHoliday` | What every source of public holidays does, and the holidays it returns |
| `GoogleHolidayAPI`, `VacanzaHolidayAPI` | Download and read the public holidays of Google, and of [vacanza/holidays](https://github.com/vacanza/holidays) |
| `PublicHolidaySource` | Which of the two is chosen in Settings. Vacanza is the default |
| `PublicHolidayService` | Keeps the list of selected countries and the source, saves their upcoming public holidays for two years ahead, and refreshes their public holidays while chrono is open, even without a window. The Mac's region is used only on first launch, as the first selected country. It checks every 15 minutes, and downloads a country's holidays if the last successful download was at least 24 hours ago. If one fails or can't be read, the saved holidays stay, and chrono tries again at the next check or when you switch to it. A failure shows only for a country without upcoming holidays |
| `EventParser`, `RegexEventParser`, `DateResolver` | Find the words for a day or time in a prompt, then turn them into values. `EventParts` works out the title from the rest |
| `EventDraft`, `NewMeetingViewModel` | The meeting being written, and creating it |
| `TimeZoneList` | Decides which time zones are listed, and finds the others |
| `CountryList` | Decides which countries are listed in Settings, and in which order |
| `AddressBook` | Reads Apple Contacts |
| `GuestSuggester` | Decides who to offer as a guest, and in which order |
| `MeetingLinkOpener` | Opens meeting links in the app chosen in Settings, or in the default browser if none is chosen or it can't be opened. Other links use SwiftUI's `openURL` |
| `MeetingsView`, `MeetingsScreen` | Load the meetings, and draw the window. They are separate so previews can show every state |
| `PlainDay` | A day without a time or time zone, for all-day events |
| `AppSection`, `SectionButtons` | The sections of the window, and the icons that switch between them |
| `HolidaysView`, `HolidaysScreen` | Load the public holidays, and draw their section |
| `RefreshButton` | The button beside "Public holidays" in Settings, whose arrow turns while they download |
| `HolidayList` | Groups the public holidays into rows and months, and picks Up next or the reason there is none |
| `EventFilter` | The choices for what the list shows |
| `EventList` | Applies the filter, groups the events by day, puts copies of an all-day event in one row, and picks Up next |
| `Invitation.swift` | When to ask for an answer, and which picture to show |
| `ShowAll`, `ShowAllCard` | What the details leave out, and the card that shows all of it |
| `MeetingsViewModel` | Deletes meetings |
| `SettingsView`, `SettingsScreen` | `SettingsView` loads data and handles actions. `SettingsScreen` draws the window |

- **The parser can be replaced.** Write another `EventParser` and pass it to `NewMeetingViewModel`. The date rules and the check that no words were invented still apply. Apple's on-device model was tried: it took about 0.8 seconds a prompt and sometimes invented a day.
- **`CalendarEvent`, not `Meeting`**, because to Google a meeting is an event with guests and a link. The screens say "event" for any kind, and the third kind is `other` because every `CalendarEvent` is an event. Google's own `eventType` can't replace `Kind`: it is "default" for meetings and for most other events.
- **All-day events have `firstDay` and `lastDay`, and no `start` or `end`.** A `Date` is a moment, so a saved midnight falls on another day in some time zones. The days are text such as "2026-12-31", which means the same everywhere and sorts in date order. `lastDay` is the last day itself, although Google sends the day after. `startDate(in:)` and `endDate(in:)` work for every event, including all-day events from older versions, which have a `start` and `end` until the next sync.
- **The filter applies before copies of an all-day event are grouped**, because someone can add guests to only one of them, which makes the copies different kinds.
- **All-day events aren't a model of their own**, because they come from the same place as other events, can have guests, replies and links too, and keep their ID when someone gives them a time in Google Calendar.
- **Google's holiday calendars have their own names**, which it doesn't document. Most are the region's code, such as `en.th`, but 47 aren't, such as `en.uk`. Beware of `en.sa`: it is South Africa, not Saudi Arabia. `Country.all` lists the 232 regions whose calendars had public holidays on 1 January 2027.
- **Only public holidays are saved**, not observances such as Halloween. Google marks them only in the English description, so chrono always downloads the English calendar. Addresses with `.official` leave observances out, which makes the files smaller. chrono still checks the description, because Google doesn't document this.
- **vacanza's main files leave out holidays in only part of a country**, such as Easter Monday in the UK. Those are in a file for each region, which chrono doesn't download.
- **Indonesia needs two of vacanza's files**, because the joint holidays (cuti bersama) are in `government`. Together they match the government's list for 2027. Other countries use only `public`, because `government` can mean days off only for state workers.
- **The Mac's region is chosen only the first time.** After that, an empty list of countries is a choice too, so removed countries don't come back.
- **`firstDay` has no index.** chrono loads every saved event and groups them in memory, so nothing searches by day.
- **SwiftUI can redraw a view after its model is deleted**, and reading that model crashes. Check `modelContext != nil` first.
- **Never rename** the bundle ID, the Keychain service or the event tag `meeting-invite-app`. That would sign everyone out or hide existing meetings.
- **App Sandbox is off.** Turning it on needs incoming and outgoing connections, and access to Contacts.
- **Debug builds have a Debug menu** with sample meetings and a lost reply from Google, to see rare states without emailing anyone.

### Syncing events

- **A full sync** loads the events in the sync window, which is from 24 hours ago to a year ahead, and the one-off meetings made in chrono after it. It removes the saved events that Google leaves out. It runs on an account's first sync, at the first check a day after the last one, and when Google no longer accepts the sync token (error 410).
- **Every other sync** loads only what changed, with the sync token from the previous one. An event that Google leaves out is unchanged, so it stays.
- **chrono checks the window again for changes**, because the token doesn't keep it. All-day events are checked in the calendar's time zone, as Google does, not the Mac's. In a test on 2 January 2027, making an event weekly without an end brought 730 occurrences, up to 2040. A changed event outside the window is removed, or not saved.
- **An event that starts to repeat is removed**, because each occurrence gets a new ID, and Google doesn't say the old one is gone.
- **When a whole series moves**, each occurrence gets a new ID, and Google sends the old ones as cancelled. It does the same with the later ones when a series ends early. Showing cancelled events would leave about 50 such rows after moving a weekly meeting. `chronoTests/Fixtures/Sync` has a real reply, shortened and with personal details replaced.
- **The year moves on once a day**, with the full sync. Until then, an event that is now less than a year away can be missing.
- **The token comes only from the request for the year**, because Google allows no `privateExtendedProperty` with one.
- **Lists ask for only the fields that `ProviderEvent` reads**, because a change to a series can bring hundreds of events. Google allows no end date with a token.
- **The token is saved together with the events**, so quitting halfway repeats changes instead of losing them.
- **Only what differs is saved**, because the screens reload after every save, and saving thousands of events again takes seconds. A sync for which Google sends no events is saved at most every 10 minutes. Until then, the older token works just as well, and "Last loaded" can be that much too early.
- **The list draws only the rows near the visible ones.** With 3,000 events, drawing all of them took 4 seconds.

### Sending replies

- **The request** changes only your own entry: a `PATCH` with `attendeesOmitted` and one attendee, you. The event is read first, because Google deletes your comment unless it is sent back. The `calendar.events.owned` permission is enough for this.
- **`sendUpdates` is `all`.** In tests with real accounts on 31 December 2026, it was the only value that emailed an organizer on Google, and it emailed no other guest, although Google documents it as notifying all of them. An organizer outside Google is untested.
- **Saved answers are only what Google confirmed.** `CalendarSyncService` keeps a reply in memory until then, and the screen shows it over the saved one. A sync can't undo an answer on screen, and quitting halfway leaves nothing wrong.
- **One reply at a time for each series**, because an answer to one meeting and one to all of them can conflict.
- **After Google confirms**, a reply to one meeting waits for any running sync, which may have read the old answer, and is then saved. A reply to a series syncs the account again, because the other meetings changed too. If that sync fails, the reply still counts as sent, and the old answers show until the next one.
- **A sync that shows the answer clears its error**, except for a series, because one meeting's answer doesn't show what happened to the rest.
- **`chronoTests/Fixtures/Replies`** has real requests and responses, with personal details replaced.

### Design

- **Cards float over the lake**: the sidebar and the list on the left, as one card, and one card beside it for the details or the form. They are Liquid Glass, or solid white with Reduce Transparency. The app is always light, because the lake has no dark version.
- **The smallest window is 1006 x 600.** In a short window, the guests, attachments and notes scroll together, and the rest of the details stay in place.
- **Buttons are quiet**: pine text on a pale tint, or gray for the less important one. Buttons and one-line fields are 28 points high.
- **The guest matches and time zones are drawn over the form**, not in a popover, because a Mac popover has an arrow. The date and time pickers still use one, and so does the list of countries in Settings, because it reaches past the bottom of the window.
- **The Show all card fades in over the details**, which stay solid for the first 0.12 seconds. With both fading at once, they seemed to vanish and come back. Then they go, or their text would show through the glass.
- **Your answer is the label of the button you clicked**, which slides into place. The picture folds away only after that.
- **Notes are one `NSTextView`**, because SwiftUI's text can't change the pointer over a link, and selection couldn't cross separate paragraphs.
- **The invitation pictures are HEIC**, at 1x and 2x. They can't be SVG, because macOS ignores the blur, which turns the mist into hard-edged shapes. Changing their order or number changes the picture of existing meetings.

### Changing saved data

Before merging, open a database saved by the previous version and read every record from it.

- A new field must be optional or have a default value. For an enum, use an optional: on macOS 27.3, reading a new non-optional one from an old record crashed even with a default.
- A new `#Index` is added to an existing database only when a field, or its `hashModifier`, changes too.
- SwiftData doesn't allow a field named `description`.
- A sync changes only the fields set in `ProviderEvent.update`, so a new field that comes from Google must be added there.
