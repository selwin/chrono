# chrono

A small Mac app for creating Google Calendar meetings with a Meet link and joining the ones you're invited to. Right now it connects Google accounts, creates meetings from them, suggests guests you've invited recently or often together and, as you type, anyone you've invited before or, if you allow it, have in Apple Contacts, and lists the online meetings in your primary calendars when Google supplies the link; `IMPLEMENTATION_PLAN.md` has what comes next. chrono doesn't edit meetings or create repeating ones; each meeting has an **Open in Google Calendar** link for that.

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

### Listing meetings

- chrono asks Google every 60 seconds while its window is open, when you switch to it, and after creating a meeting.
- It loads each account's primary calendar, from 24 hours ago to 30 days ahead. Meetings made in chrono are also loaded beyond that, or a sync would remove one just created for two months ahead.
- It lists meetings with a link from Google, and all of chrono's own. It leaves out other people's all-day events, and your own meetings if you declined them.
- An invitation you haven't answered is marked **Reply** until it ends, if Google identifies you as one of its guests. It doesn't when only a group was invited. One you declined stays listed as **Declined**, but is never Up next.
- An account that fails to load keeps its saved meetings, and the problem shows below the list.

### Notes and attachments

- A meeting's details show its Google Calendar description as **Notes**, and its attached files. Files the notes already link to aren't listed again.
- Notes keep their text, lists and links, but not bold text, images or other formatting.
- Anyone who invites you can write these, so notes link only to `https`, `http` and `mailto` addresses, and only attachments with an `https` address are listed.

### Deleting a meeting

- Only the organizer can delete, and the guests get a cancellation email. For a repeating meeting, only that occurrence goes.
- The meeting stays listed until Google confirms.

### What is stored

| Where | What |
|---|---|
| `~/Library/Application Support/com.selwin.chrono/chrono.store` | Accounts, meetings with their notes and links to attachments, the addresses each account has invited, and an invite history. The addresses and the history exist only on this Mac |
| Keychain | Each account's sign-in tokens. Never in the file above, because it isn't encrypted |
| App preferences | The last account used to create a meeting, the last four time zones picked, and the app chosen for joining video calls |

**The invite history** has the title, guests, start time and confirmation time of each meeting chrono created with guests. The confirmation time is when chrono first knew the meeting exists, which can be later than Google created it. It shows who is often invited together. It is kept for a year, even if the meeting is deleted, and goes when its account is removed. Older entries are deleted when chrono opens and after it saves a new meeting. The limit covers only this history, so someone you last invited longer ago can still be suggested.

## Code

One SwiftUI app for macOS 27, in Swift 6, with saved data in SwiftData. AppAuth, which handles sign-in, is the only dependency. `AGENTS.md` has the architecture rules.

`Shared` holds nearly everything. `Mac` holds the app's entry point, browser sign-in, the clipboard, the Contacts icon and `MeetingLinkOpener`, and only it may import AppKit, so an iPhone app stays possible. Views call `Clipboard`, `Image.contactsApp` and `MeetingLinkOpener` directly, so an iPhone app would need its own version of each.

| Type | What it does |
|---|---|
| `Account`, `CalendarEvent`, `Contact`, `PastInvite` | The saved data: accounts, their meetings, the people they have invited, and who was invited to each meeting |
| `GoogleAuth`, `BrowserSignIn` | Connect, check and reconnect accounts, and supply access tokens |
| `AccountService`, `AccountKeychain` | Keep saved accounts in step with their tokens |
| `CalendarAPI`, `ProviderEvent` | Google Calendar's requests, and its events as Google sends them |
| `CalendarSyncService` | Saves what Google returns, and removes what is gone |
| `EventParser`, `RegexEventParser`, `DateResolver` | Find the words for a day or time in a prompt, then turn them into values. `EventParts` works out the title from the rest |
| `EventDraft`, `NewMeetingViewModel` | The meeting being written, and creating it |
| `TimeZoneList` | Decides which time zones are listed, and finds the others |
| `AddressBook` | Reads Apple Contacts |
| `GuestSuggester` | Decides who to offer as a guest, and in which order |
| `MeetingLinkOpener` | Opens meeting links in the app chosen in Settings, or in the default browser if none is chosen or it can't be opened. Other links use SwiftUI's `openURL` |
| `MeetingsView`, `MeetingsScreen` | Load the meetings, and draw the window. They are separate so previews can show every state |
| `MeetingsViewModel` | Deletes meetings |
| `SettingsView`, `SettingsScreen` | `SettingsView` loads data and handles actions. `SettingsScreen` draws the window |

- **The parser can be replaced.** Write another `EventParser` and pass it to `NewMeetingViewModel`. The date rules and the check that no words were invented still apply. Apple's on-device model was tried: it took about 0.8 seconds a prompt and sometimes invented a day.
- **`CalendarEvent`, not `Meeting`**, because to Google a meeting is an event with guests and a link. The screens say "meeting".
- **SwiftUI can redraw a view after its model is deleted**, and reading that model crashes. Check `modelContext != nil` first.
- **Never rename** the bundle ID, the Keychain service or the event tag `meeting-invite-app`. That would sign everyone out or hide existing meetings.
- **App Sandbox is off.** Turning it on needs incoming and outgoing connections, and access to Contacts.
- **Debug builds have a Debug menu** with sample meetings and a lost reply from Google, to see rare states without emailing anyone.

### Changing saved data

Before merging, open a database saved by the previous version and read every record from it.

- A new field must be optional or have a default value. For an enum, use an optional: on macOS 27.3, reading a new non-optional one from an old record crashed even with a default.
- A new `#Index` is added to an existing database only when a field, or its `hashModifier`, changes too.
- SwiftData doesn't allow a field named `description`.
- A sync replaces every field of a `CalendarEvent`. If one ever holds something that doesn't come from Google, update the record instead.
