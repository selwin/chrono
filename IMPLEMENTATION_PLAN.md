# chrono: implementation plan

A small, native, open source Mac app that creates Google Calendar meetings with a Meet link, and shows the online meetings in your Google calendars. It works with several Gmail or Google Workspace accounts. It starts as a regular app with a window, gains a menu bar window in Stage 5, and may become an iPhone app later.

## How we work

- There are 8 stages, each split into small steps. Every step ends with something to try on screen.
- Start each stage on a fresh branch off an up-to-date `main`, in this checkout rather than a git worktree.
- One commit per step, one pull request per stage. A step starts only after you have smoke tested the previous one.
- Stage 1 needs the Google setup. A signing certificate avoids macOS Keychain prompts after each rebuild. `README.md` has the steps for both.
- From Stage 2, debug builds have a **Debug** menu (sample data, forced failures) so you can see rare states without emailing anyone. Release builds leave it out.

## Scope

**Included**
- Add, remove and reconnect any number of Google accounts
- Create a meeting from a short form, or by typing a title such as "Sync next thursday at 14:00"
- Generate the Meet link, copy it and email the guests
- Suggest guests you've invited before and, if you allow it, people in Apple Contacts
- List online meetings from connected Google primary calendars that overlap the sync window, from 24 hours ago to 30 days ahead, with latest time, guest responses, link and cancelled status. Also list one-off meetings created in chrono beyond that window
- Delete a meeting you organize, which cancels it for the guests

**Not included**
- Editing in the app; each meeting has an "Open in Google Calendar" link
- Creating recurring meetings
- Calendars other than each account's primary one
- Typed input in languages other than English

---

## Stage 1: Google accounts
**Goal**: Real accounts sign in and stay signed in.
**Success Criteria**: One Workspace and one Gmail account survive a restart, and revoking one leaves the other working.
**Tests**: Missing calendar permission is rejected; signing in again updates the same account; removed accounts stay removed; cancelling recovers, even after the browser returns; a refused sign-in marks only that account; other failed checks are recorded, and being offline changes nothing; reconnecting as a different account changes nothing; an account removed during its check stays removed.
**Status**: In Progress (1.1 to 1.3 built and one real account connected; the rest of the smoke test is still to do)
**Needs first**: [Google setup](#google-setup), and ideally [signing](#project-setup)

| Step | Build | Smoke test |
|---|---|---|
| 1.1 Connect | XcodeGen project, app and test targets, window with the accounts screen, browser sign-in, "Finish signing in with your browser" with Cancel | Connect and see your email address. Try again and Cancel: the app recovers at once, even after the browser says you can return. Try again and leave the Calendar box unticked: the app explains what is missing. |
| 1.2 Remember and remove | SwiftData accounts with Keychain tokens, several accounts, remove | Add a second account, quit, reopen: both are listed. Connect the first again: still two. Remove one: it stays gone after a restart. |
| 1.3 Reconnect | Check each account with Google when the accounts screen opens, even if its saved token has time left. Save the result on the account, show any problem in its row and offer Reconnect | Revoke chrono at myaccount.google.com/connections, reopen the accounts screen: that one says "Needs reconnecting" and the other is fine. Press Reconnect but sign in as a different account: chrono refuses it and names the right one. Reconnect with the right account fixes it. |

## Stage 2: Meetings with sample data
**Goal**: The list and form can be clicked through before anything is sent to Google.
**Success Criteria**: You can read every kind of meeting row, and "create" and delete a sample meeting.
**Tests**: Form validation (guest emails, missing day or time, start in the past, a time skipped when clocks go forward); list sorting; status text for each meeting state; removing an account while its meetings are on screen.
**Status**: In Progress (2.1 done; 2.2 built, not yet smoke tested)

| Step | Build | Smoke test |
|---|---|---|
| 2.1 Meeting list | `CalendarEvent` model, list rows, and sample meetings in an in-memory container used only by the list. The list becomes the main screen, and accounts move to the Settings window (⌘,). Each row can delete its meeting, after a confirmation. Debug > Reset Sample Meetings brings them back | Your real accounts are still connected. You see one row each for: link pending, link ready, link failed, cancelled, and "last loaded 14:03". Copy link, Join and Open in Google Calendar respond. Delete a meeting: Cancel keeps it, and confirming removes only that row. |
| 2.2 New meeting form | New Meeting opens a form, and Create adds a row to the sample list | Create stays disabled until the form is valid. Close a half-filled form and reopen it: the draft is still there. Create adds the meeting to the list. |

## Stage 3: Create real meetings
**Goal**: Create sends a real invite with a working Meet link, and Delete cancels it.
**Success Criteria**: An outside guest receives the invite and can join, and a forced timeout creates only one event.
**Tests** (stubbed responses): request contents; 401, 403 and 429 rate limits, 409, timeout; Meet link pending, ready and failed; deleting a meeting, one already gone, and a failed delete.
**Status**: In Progress (all steps built, not yet smoke tested)

| Step | Build | Smoke test |
|---|---|---|
| 3.1 Create | `CalendarAPI` create call, account picker that remembers the last one used. The list switches to the real database, and sample meetings move to Debug > Sample data | Invite your own second address. The event appears in Google Calendar and the email arrives. Quit and reopen: the meeting is still listed. |
| 3.2 Meet link | Fetch the event again until the link is ready | The new row goes from "Creating link" to a link by itself. Join opens the right Meet call. |
| 3.3 Safe retry | Check for the event before creating it again | Turn on Debug > "Lose next response" and click Create: the app says it couldn't confirm. Click Try again: there is one event and one email. |
| 3.4 Delete | `CalendarAPI` delete call, then remove the row | Delete a meeting: it leaves Google Calendar and the guest gets a cancellation email. Turn off Wi-Fi and delete another: the row stays, with the reason. |

## Stage 4: Live meeting list
**Goal**: The list shows what Google Calendar says now. **This is the first version worth using daily.**
**Success Criteria**: A time change, a guest reply and a cancellation made in Google Calendar each appear within 60 seconds while the window is open.
**Tests** (stubbed responses): multiple pages; changed, cancelled and Meet-less events; one account failing while another works; loading twice adds no duplicates; events Google no longer returns are removed, but not after a failed load; a meeting deleted in chrono does not come back; removing an account removes its events; meetings leave the list 24 hours after they end.
**Status**: In Progress (all steps built, not yet smoke tested)

| Step | Build | Smoke test |
|---|---|---|
| 4.1 Load from Google | `CalendarSyncService` loads tagged events from all accounts into the database | Rename a Stage 3 meeting in Google Calendar, then quit and reopen chrono: the new name is listed once. An event made directly in Google Calendar is not listed (until Stage 8). Cancel another chrono meeting in Google Calendar, then quit and reopen: it is listed as cancelled. |
| 4.2 Stay current | Refresh when the app comes to the front, after creating, and every 60 seconds while a window is open | Keep the window open. Move a meeting, reply as the guest, then cancel it: each change appears without a click. |
| 4.3 Partial failure | Keep the saved rows for an account that fails, show the problem and Reconnect below the list, and hide meetings that ended more than 24 hours ago | Revoke one account, then switch back to chrono: its meetings stay with "last loaded" and a Reconnect button, while the other account refreshes. Turn off Wi-Fi, quit and reopen: both accounts' meetings are still listed. |

## Stage 5: Event parsing
**Goal**: Create a meeting mostly by typing its title, from the main window or the menu bar.
**Success Criteria**: All date rule tests pass, and at least 18 of 20 of **your own** real phrases need no correction. A meeting can be created start to finish from the menu bar.
**Tests**: Every rule in [Typed input rules](#typed-input-rules), plus month and year ends, daylight saving changes and other time zones; words not in the title are dropped; fields the user set are kept; a failing parser changes nothing; nothing is sent until the title is read.
**Status**: In Progress (5.1 and 5.2 built, not yet smoke tested; 5.3 passes with 20 stand-in phrases and the common ones other apps document, and still needs yours)

| Step | Build | Smoke test |
|---|---|---|
| 5.1 Understand a title | `EventParser`, `RegexEventParser` and `DateResolver` | Through step 5.2 |
| 5.2 Fill in the form | Typing in the Title field fills in the day, time, duration and time zone. The title stays as typed | Type "Sync next thursday at 14:00" on 26 Dec 2026: as you type, the form shows Thu, 31 Dec 2026 and 14:00. Pick another time, then type on: your time stays. |
| 5.3 Phrase check | Keep your 20 phrases in one test list that can run against any parser (`PhraseTests`), and fix the misses | Type them yourself and count how many need a correction. |
| 5.4 Menu bar window | Menu bar icon whose window shows the same meeting list | Change a meeting in Google Calendar, then open the menu: the change shows up. Do this three times, because every opening must refresh. |
| 5.5 Create from the menu bar | The same form inside the menu bar window | Type a title, click another app, open the menu again: the draft is still there. Create it: the meeting appears in both windows. Click the × on a guest suggestion: the list stays open without it. |

## Stage 6: Suggest past guests
**Goal**: Invite someone again without typing their whole address.
**Success Criteria**: After one meeting with a guest, typing the start of their address offers it, and picking it completes it.
**Tests**: Only a created meeting saves its guests, including one confirmed by Try again; inviting someone twice keeps one contact with the newer date; removing an account removes its contacts; which addresses match, in what order, and that ones already in the field are skipped; removing an address removes it from every account.
**Status**: In Progress (all steps built, not yet smoke tested)

| Step | Build | Smoke test |
|---|---|---|
| 6.1 Remember guests | `Contact` model, saved together with the new meeting | Through step 6.2 |
| 6.2 Suggest them | Suggestions under the Guests field | Create a meeting with your own second address, then start another and type the first letters: the address is offered. Pick it, then type another guest: the first one stays. Quit and reopen: it is still offered. |
| 6.3 Forget one | An × on each suggestion, so a mistyped address stops coming back | Click the × on an address: the list stays open without it, and what you typed doesn't change. Quit and reopen: it is still not offered. Invite it again: it is back. |

## Stage 7: Suggest from Apple Contacts
**Goal**: Invite people you haven't invited through chrono, by name or address.
**Success Criteria**: Typing a name from Apple Contacts offers that person's addresses. Without permission, Stage 6 works as before.
**Tests**: Matching by name and by address; a full name with a space; a person with several addresses; someone who is also a past guest is offered once; no permission gives past guests only.
**Status**: In Progress (all steps built, not yet smoke tested)

| Step | Build | Smoke test |
|---|---|---|
| 7.1 Ask for access | `AddressBook`, and a button on the accounts screen that asks macOS for permission | Open the form: macOS asks nothing. Click the button and refuse: the screen says how to allow it in System Settings, and past guests are still offered. |
| 7.2 Suggest people | Their names and addresses join the suggestions, after past guests | Allow access and type a first name: the person is offered with their address. Someone with two addresses is offered twice. |

## Stage 8: Every online meeting
**Goal**: The list shows every online meeting in your Google calendars, whoever created it.
**Success Criteria**: Meet, Zoom and Teams invites from other people appear and can be joined, and none of them can be deleted from chrono.
**Tests**: Both requests, their pages and an event in both; which events are saved; declining, or losing the link, removes a meeting; a cancellation with only an ID keeps the title and times; links accepted and rejected; duplicates, including an occurrence moved in one account; nobody else's meeting is deleted.
**Status**: In Progress (8.1 built, not yet smoke tested)

| Step | Build | Smoke test |
|---|---|---|
| 8.1 Meetings made anywhere | Load every event in the window, and save the ones with a link from Google. Show the real organizer, and offer Delete only to them | A Meet invite from someone else shows their address as organizer and has no Delete. A weekly meeting appears once per occurrence. Decline a meeting in Google Calendar: it leaves the list. |
| 8.2 Other services | `MeetingLink` finds Zoom, Teams, Webex, GoTo, Slack, Whereby and Jitsi links in the location and description | Zoom and Teams invites appear, and Join opens the right meeting. |
| 8.3 Merge duplicates | Show a meeting once if it is in several accounts | Invite your second account: the meeting is listed once, with Delete. |
| 8.4 Samples and speed | Sample meetings from other people, and Debug > Add Many Sample Meetings | Scroll the long list and move through it with the arrow keys. |

---

## Architecture

One SwiftUI app target and one test target, Swift 6, macOS 27 or later. No server. SwiftData stores accounts and a local copy of their meetings. AppAuth is the only third-party dependency. MIT license.

| Type | What it does | How it's tested |
|---|---|---|
| `Account` | SwiftData model: a unique key, `provider` (only Google so far), email, last sign-in time, `state`, `errorCode` and `errorDescription`. Stage 2 adds its `events` and when they were last loaded | Through `AccountService` |
| `CalendarEvent` | SwiftData model: one event as Google last reported it, with a unique key, its account, title, times, organizer, guests, `state`, link and whether chrono created it | Through `CalendarSyncService` |
| `Contact` | SwiftData model: someone an account has invited, with a unique key, the account, email, and when they were first and last invited. Email is the only detail about the person for now, even for someone picked from Apple Contacts | Through `NewMeetingViewModel` |
| `AddressBook` | Asks for access to Apple Contacts and reads names and email addresses. Returns plain structs, never `Contact`s | Matching with made-up people; access by hand |
| `AccountService` | Saves, lists and removes accounts of every provider, and records each one's `state` | A real database file under a throwaway name |
| `GoogleAuth` | The accounts screen's actions (connect, reconnect, remove) and its one error message; also checks accounts and supplies access tokens | Unit tests with a stand-in for Google, then by hand |
| `AccountKeychain` | Keeps each account's sign-in tokens | The real Keychain, under a throwaway name |
| `GoogleClient` | The Google client ID and secret, from `Config/Local.xcconfig` | By hand: without them, the app says sign-in isn't set up |
| `BrowserSignIn` | Mac only: runs sign-in in the default browser | The real local redirect, with a stand-in for Google |
| `MeetingLinkOpener` | Mac only: opens Join links in the app chosen in Settings, or in the default browser if there is none or it can't be launched. Also lists the apps to choose from | Stand-ins for finding and launching apps; the list by hand |
| `CalendarAPI` | Creates, fetches, lists and deletes events. Returns plain `Decodable` structs, never SwiftData models | `URLSession` with a stubbed `URLProtocol` |
| `ProviderEvent` | An event as Google returns it. Makes the `CalendarEvent` to save, so the model doesn't depend on Google's format | Through `CalendarAPI` and `CalendarSyncService` |
| `EventParser` | Protocol: finds the day, time, duration and time zone words in a title. **Swappable** | The phrase list runs against any parser |
| `RegexEventParser` | The first `EventParser`, using regular expressions | Plain function |
| `DateResolver` | Turns those words into `EventDetails` with real values. Shared by every parser | Plain function; the test passes in "now" and the time zone |
| `CalendarSyncService` | Loads each account's events through `CalendarAPI` and saves them as `CalendarEvent`s, and removes the ones that are gone. Also keeps which accounts failed to sync, for the meetings screen | An in-memory database, and a `CalendarAPI` using the stubbed session |
| `NewMeetingViewModel` | View model of the New Meeting form: holds the current draft, fills it in from the title, creates the meeting and saves the result | Given a parser, an in-memory database, and a `CalendarAPI` using the stubbed session |
| `MeetingsViewModel` | View model of the meeting list: deletes meetings through `CalendarAPI`, and keeps the ones in progress and the last one that failed | An in-memory database, and a `CalendarAPI` using the stubbed session |
| `MeetingList` | Groups meetings by day, and works out Up next and which meeting is selected | Plain struct; the test passes in "now" and the time zone |
| `SyncProblem` | The one problem shown below the list, signed-out accounts first | Plain struct; the test passes in "now" and the time zone |

- **Lightweight MVVM.** `AGENTS.md` has the rules.
- Use concrete types, and no dependency injection framework. The one protocol is `EventParser`, because it is the one part we expect to replace. Each type receives what it needs through its initializer.
- **Follow Apple's SwiftData samples.** Models are singular nouns with no suffix. Views read them with `@Query`, so the main window and the menu bar window show the same meetings without a class in between.
- **`CalendarEvent`, not `Meeting`.** To Google, a meeting is an event with guests and a Meet link, so one model will also fit other calendar events later. The screens still say "meeting".
- **Nest a model's enums inside it**, as in `Account.State`. Call them `State`, not `Status`, even where Google says "status". This is our convention, not a SwiftData rule.
- **Writes go through a class only when they involve more than SwiftData.** `AccountService` keeps accounts in step with the Keychain, and `CalendarSyncService`, `NewMeetingViewModel` and `MeetingsViewModel` talk to Google.
- **Rows check that their model still exists.** SwiftUI can redraw a row once more after its model is deleted, and reading a deleted model crashes.
- **One shared `NewMeetingViewModel`**, so both windows show the same draft.
- **State lives outside the views from the start.** The menu bar window will close whenever you click elsewhere, so the draft is kept in `NewMeetingViewModel` and sign-in runs in `GoogleAuth`. Moving them there in Stage 5 would mean rework.
- **The Dock icon stays** after the menu bar window is added. Menu bar apps without a Dock icon are reported to have trouble opening other windows.
- `GoogleAuth` runs on the main actor, because AppAuth's objects aren't built for Swift 6 concurrency.

**Adding another provider later**: add a case to `Account.Provider` and a type like `GoogleAuth` that signs in and calls `AccountService.save`. New details about an account become fields on `Account`.

**Changing a model**: before merging, open a database saved by the previous version and read every account and event from it. A new field needs to be optional or have a default value, but that isn't always enough: on macOS 27.3, reading a new non-optional enum from an older record crashed even with a default value, while an optional one read as nil. A new `#Index` alone isn't added to an existing database. SwiftData adds it only when a field changes too, or its `hashModifier`. SwiftData doesn't allow a field named `description`, so call Google's one `notes`.

**Stored data**
- SwiftData: one `Account` per connected account, and one `CalendarEvent` per meeting from Stage 3, in `~/Library/Application Support/com.selwin.chrono/chrono.store`. It isn't SwiftData's default file, because that one is shared by every app outside the sandbox.
- From Stage 6, SwiftData also has one `Contact` per guest of each account. These exist only on this Mac and can't be loaded again.
- Keychain: each account's sign-in tokens, under the same key as its `Account`: the provider and its permanent ID for the account, such as `google:1234`. Never put tokens in SwiftData, because its file isn't encrypted.
- UserDefaults: the last account used, and the bundle ID of the app chosen for joining video calls.
- Google Calendar is the source of truth for meetings. The saved copy is only for showing them quickly and offline, and can be loaded again at any time.

### Keeping an iPhone app possible

- Use two source folders. `Shared` holds everything by default. `Mac` holds the app's entry point and the browser step of sign-in, the clipboard and `MeetingLinkOpener`, and later the menu bar. Only `Mac` may import AppKit; check this at the end of each stage.
- Build screens from parts that work on both: `NavigationStack`, lists, forms and sheets. Open links with SwiftUI's `openURL`, except for Join, because the Mac lets you choose the app. Views call `MeetingLinkOpener` and `Clipboard` directly, so an iPhone app needs its own version of each. Two exceptions exist only on the Mac: `textInputSuggestions` on the Guests field, so an iPhone app needs its own list there, and `openSettings`, so it needs its own way to open the accounts screen.
- An iPhone app would later need its own app target, its own Google client (type "iOS", with no secret) and a different sign-in redirect, because Google has deprecated the local port method there.
- Google Calendar holds the meetings, so an iPhone app would show the same list with no syncing to build.
- Don't add an iPhone target or a shared package until that work starts.

## Project setup

- Generate the project with XcodeGen, as in `diff-viewer`. The Makefile points at Xcode itself, so `xcode-select` can stay as it is. `make run` always starts the newest build.
- **Sign with a real certificate, not ad hoc.** After a rebuild, an ad hoc build can't read its own Keychain entries without a macOS permission prompt. It may also be refused when it tries to remove an account an earlier build saved. Adding your Apple ID in Xcode gives you a free certificate. Set both `CODE_SIGN_IDENTITY` and `DEVELOPMENT_TEAM`, because the build fails without the team.
- Keep the team ID, Google client ID and client secret in an untracked `Config/Local.xcconfig`, with a committed example file.
- App Sandbox is off for now. If you turn it on, allow outgoing and incoming connections; the sign-in redirect needs incoming.
- "chrono" is a working name, so choose the bundle ID, Keychain service name and event tag once and never rename them. Changing them would sign everyone out or hide existing meetings.

## Google setup

One OAuth client serves every account. You set it up once; users only sign in.

1. Create a Cloud project and enable the Google Calendar API.
2. Set the user type to External, keep it in "Testing", and add each account you'll connect as a test user. Refresh tokens then expire after 7 days, so chrono asks you to reconnect weekly. Don't choose "Personal": it allows only one Google account and can't be changed later.
   - **Before other people use chrono**, publish it to "In production", which ends the 7-day limit. Google requires links to a home page, privacy policy and terms of service, on a domain you own if you want the app verified.
3. Add the scopes `openid`, `email` and `https://www.googleapis.com/auth/calendar.events.owned`. The last covers events on calendars the user owns, and works for creating, listing and deleting.
4. Create an OAuth client of type "Desktop app".

Unverified, the app shows a warning at sign-in and is capped at 100 new users for the project's lifetime. That is enough for now.

## Sign-in behavior

- Use AppAuth 3.1 with PKCE and a redirect to a local port. `BrowserSignIn` has its own small `OIDExternalUserAgent` that opens the default browser, because AppAuth's own Mac one now expects a window and uses `ASWebAuthenticationSession`, which is designed for custom URL schemes rather than a local port.
- Use `prompt=select_account consent`, so another account can be added each time. To reconnect, send the account's email as `login_hint` instead of `select_account`. It is only a hint, so also check that the same account came back.
- Google lets users untick the calendar permission. Check the granted scopes after sign-in and don't save the account without it.
- If a Workspace blocks the app, Google may show the error only in the browser and never tell chrono. So the waiting screen always has Cancel, plus "Blocked by your organization?" with the client ID to copy for an admin.
- Cancel must also work after the browser returns. AppAuth is then fetching tokens and can't be stopped, so chrono stops waiting and ignores the late answer.
- Access tokens are saved with the rest of the sign-in and reused until 10 minutes before they expire. If Google answers any request with a 401, chrono gets a new token and tries once more.
- Accounts are checked when the accounts screen opens, which always asks Google for a new token, and whenever another request needs one. The result is saved in the account's `state`, with the error's code and message:

| `state` | When | What the row shows |
|---|---|---|
| `connected` | Google issued a new token | The provider's name |
| `needsReconnect` | Google refused the saved sign-in, for example with `invalid_grant`, or the tokens are missing | The reason, and Reconnect |
| `checkFailed` | Anything else, such as a Google server error or a Keychain refusal | The reason |

- Being offline changes nothing. A failed check never clears `needsReconnect`; only a new token or signing in again does.
- If an account is removed or reconnected during its check, drop the result.

## Creating a meeting

One call creates the event, emails the guests, requests the Meet link and tags the event.

```
POST /calendar/v3/calendars/primary/events
  ?conferenceDataVersion=1&sendUpdates=all

{
  "id": "<lowercase UUID without dashes>",
  "summary": "Project sync",
  "start": {"dateTime": "2026-12-31T14:00:00+07:00", "timeZone": "Asia/Jakarta"},
  "end":   {"dateTime": "2026-12-31T14:30:00+07:00", "timeZone": "Asia/Jakarta"},
  "attendees": [{"email": "guest@example.com"}],
  "extendedProperties": {"private": {"createdBy": "meeting-invite-app"}},
  "conferenceData": {"createRequest": {
    "requestId": "<UUID>",
    "conferenceSolutionKey": {"type": "hangoutsMeet"}
  }}
}
```

- **One screen**: the form shows everything that will be sent: the sending account, title, guests, day, time, duration and time zone. There is no separate review step. Nothing is sent until the user clicks Create or presses ⌘Return. Plain Return does nothing in the form, so it can't send an invite by accident.
- **Times include the UTC offset**, because a local time happens twice when clocks go back.
- **No duplicates**: the draft keeps one `id`. After a timeout, or any other failure where Google may have the event, such as a server error, fetch that `id` first, and create again only if Google returns 404. Don't rely on 409 alone: Google doesn't guarantee it will notice a repeated `id`. If a 409 does arrive, fetch the event.
- **Locked while unconfirmed**: after a timeout the draft can't be edited until Try again settles it. Otherwise an edit could be lost to the version already sent. Discard Draft gives up on it, for when its account is gone.
- **Other errors**: show the reason and keep the draft, so Try again works with the same `id`.
- **Meet link**: while it is pending, fetch the event again after 1, 2, 4 and 8 seconds. If it is still pending after that, the next refresh brings it, and opening the window asks again. If it fails, say so on the meeting's card. The invite itself has still been sent.
- **Account removed meanwhile**: before sending, stop and keep the draft. After sending, say that the meeting is in Google Calendar but not in chrono.

## Deleting a meeting

```
DELETE /calendar/v3/calendars/primary/events/<id>?sendUpdates=all
```

- **Only the organizer can delete.** For anyone else, Google would just remove the meeting from their own calendar. The menu and `MeetingsViewModel` both check `CalendarEvent.canDelete`.
- **One occurrence** of a repeating meeting is deleted on its own, and the confirmation says so.
- **Confirm first**: the guests get a cancellation email, and chrono can't undo it.
- Remove the row only once Google confirms. A 404 or 410 means the event is already gone, so that counts too.
- **Other errors**: keep the row and show the reason.

## Loading meetings

```
GET /calendar/v3/calendars/primary/events
  ?privateExtendedProperty=createdBy%3Dmeeting-invite-app
  &showDeleted=true
  &timeMin=<30 days ahead, with a UTC offset>

GET /calendar/v3/calendars/primary/events
  ?singleEvents=true
  &showDeleted=true
  &timeMin=<24 hours ago>
  &timeMax=<30 days ahead>
```

- **Two requests**: the second loads everything in the window. The first loads chrono's own meetings after it, or a sync would remove a meeting just created for two months ahead. It skips repeating events, whose date is the first occurrence's, and occurrences someone changed, which Google also returns there.
- **An event can be in both answers**, because Google compares `timeMin` with an event's end and `timeMax` with its start. The second answer is used, as it is newer.
- **Which events are saved**: never one you declined. chrono's own are saved even without a link. Others need a start time and an `https` link, and can't be all-day.

- Load each request's pages until Google stops returning `nextPageToken`. Sort the saved meetings with `@Query`, because they come from several requests and accounts.
- Run one load per account at a time. A refresh during a load waits for that load, because an older answer arriving last would overwrite newer data. After creating a meeting, load its account once more when that load ends, because it may have started before the meeting existed.
- The tag means meetings also appear on another Mac signed in to the same account.
- Refreshing stops when no chrono window is open.
- Cancelled meetings are marked "Cancelled" until Google removes them or they leave the 24-hour window.
- For rate limits (403 or 429), wait for the next refresh.
- **Cancelled events**: if the meeting is saved, change only its `state`, because Google may send nothing but the ID. If it isn't saved, skip it: Google still returns meetings deleted in chrono, as cancelled, and this keeps them from coming back.
- **Saving**: insert the other events, except one deleted in chrono during the load. An event's key is the account's key plus Google's event ID, such as `google:1234:abc`, because two accounts can hold the same event. SwiftData updates the existing record when the key matches. This replaces every field, so if `CalendarEvent` ever gets a field that doesn't come from Google, update the existing record instead.
- **Missing times**: Google guarantees only the ID of a cancelled event, so `CalendarEvent.start` and `end` are optional, as they are in Google's data.
- **All-day events** have a day instead of a time. Read it as midnight in the Mac's time zone, because one unreadable event would make the account's whole load fail.
- **Removing**: once all of an account's pages have loaded, delete its saved events that Google didn't return or that no longer belong in the list. Skip events saved since the load began, such as a meeting just created. Delete nothing after a failed load.
- If an account or meeting is removed during its load, drop that result. Removing an account deletes its events through a cascade rule on `Account.events`.
- The list hides meetings that ended more than 24 hours ago, so old ones don't linger while offline.
- Reconnect below the meeting list opens the accounts screen in Settings, because that is where sign-in shows its progress, Cancel and any error.

## Meetings screen

The main window has a sidebar with Up next and the list, and a card about the selected meeting.

- `MeetingsView` loads the data and `MeetingsScreen` takes the events and accounts as inputs, so `MeetingsPreviews` can show every state at a fixed time.
- **Up next** is the first meeting that hasn't ended, so one in progress stays there. It is also in the list.
- **Selection** starts at Up next, and returns there when the selected meeting is removed.
- **The list opens at today.** Earlier days are above it. Making the window taller can still bring them into view.
- **Not a `List`**, because its selection color can't be the gray in the design. So the sidebar handles the arrow keys itself.
- **Always light**, because the lake picture has no dark version. This includes the New Meeting form, but not Settings.

## Guest suggestions

**Past guests (Stage 6)**
- **Saved separately from meetings**, because `CalendarSyncService` deletes meetings about 24 hours after they end.
- **Saved only when a meeting is created**, by `NewMeetingViewModel` in the same save as the meeting. A sync never adds contacts, or it would bring back a removed one. So chrono doesn't suggest guests from before Stage 6, from another Mac or added in Google Calendar.
- The key is the account's key plus the lowercased email, so inviting someone again finds their contact. Update it rather than inserting another, which would reset `createdAt`. A cascade rule on `Account.contacts` removes them with the account.
- **Suggestions come from every account**, each address once. People the sending account has invited come first. The full address is always shown before it is picked.
- **The × on a past guest removes that address from every account.** It doesn't ask first, because inviting the person again brings it back. Someone who is also in Apple Contacts is still suggested from there, without the ×. If removing fails, the address stays and the form says so.
- What is being typed is matched against the start of each email. Stage 7 below says where it starts. Emails are saved in lowercase, so lowercase the typed text too. Offer up to five, most recently invited first within each group, and leave out addresses already in the field.
- **The database does the matching**, with SwiftData's `starts(with:)`. It reads every row instead of using the index on `Contact.email`, but contacts are few and it is easier to read than a range.
- Plain functions on `EventDraft` find the unfinished guest, and order and limit the matches. The view reads contacts with `@Query` and shows them with SwiftUI's `textInputSuggestions`, so no new view model is needed.
- Picking one replaces the unfinished address and adds a comma. SwiftUI replaces the field's whole text, so each suggestion carries the earlier addresses too.
- An unfinished address isn't called invalid until a separator follows it or you leave the field. Create stays disabled meanwhile.

**Apple Contacts (Stage 7)**
- **Asked for only when you click the button**, never by opening the form. macOS asks once; after a refusal, only System Settings can change it.
- Read when the form opens and kept in memory. Nothing is copied into SwiftData; a person becomes a `Contact` only once invited.
- **Past guests come first.** People from Apple Contacts only fill the places left of the five, and someone who matches as both is offered once, as a past guest.
- Match the start of any word in the name, or of the address. With several typed words, each must start a word of the name. Case and accents don't matter. chrono searches the loaded list itself, because Apple's search by email is documented only for whole addresses.
- **Names contain spaces**, which the Guests field treats as separators. So match everything typed since the last comma, semicolon or complete address, and replace all of it when one is picked. Otherwise "budi san" would leave "budi" behind.
- Needs `NSContactsUsageDescription` in `Info.plist`. Turning on App Sandbox or the hardened runtime would also need the address book entitlement.
- The Contacts framework is on iPhone too, so `AddressBook` can live in `Shared`.

## Typed input rules

The first parser is plain Swift code, not Apple's on-device model ([why](#why-not-the-on-device-model)). These rules live in `DateResolver` and the shared checks, so they hold for any parser.

| Typed on | Phrase | Result |
|---|---|---|
| Sat, 26 Dec 2026 | thursday | Thu, 31 Dec 2026 |
| Sat, 26 Dec 2026 | next thursday | Thu, 31 Dec 2026 |
| Mon, 28 Dec 2026 | thursday | Thu, 31 Dec 2026 |
| Mon, 28 Dec 2026 | next thursday | Thu, 7 Jan 2027 |
| Thu, 31 Dec 2026 | thursday *(new)* | Thu, 7 Jan 2027 |

- A bare weekday means its next occurrence. "Next" means that day in the following week, with weeks starting on Monday.
- The default duration is 30 minutes. If the day or time is missing, leave it empty.
- An hour from 1 to 7 without am or pm means afternoon.
- Guests are typed only in the Guests field. Reading them from the title made it unclear who added an address, and a mistake emails the wrong person. Email addresses are taken out before any parser or the shared check sees the title, so "mon@example.com" doesn't mean Monday. "friday@14:00" isn't an address and is read as usual.

**New rules, filling gaps in the first draft**
- Typing today's weekday means a week from now. For today, type "today".
- "3am", "15:00" and "07:00" are taken literally; the afternoon rule covers only a plain "3" or "3:30".
- Also accept "today", "tomorrow", "in 3 days", "5 jan", "jan 5", "the 15th" and "2027-01-08". A date without a year is the next one to come.
- A range such as "15:00-16:00" or "10 to 11" sets the duration.
- "pst" or "singapore time" sets the time zone. Otherwise use the Mac's.

**Rules added in step 5.1**

| Case | Rule |
|---|---|
| "tomorrow 9am pst" | Tomorrow where you are, not in Los Angeles |
| "26 dec" typed on 26 Dec | Today |
| "29 feb" without a year | The next leap year |
| "30 feb" | Not a date, so the day stays empty |
| "this thursday" | Same as "thursday" |
| "friday 3", "friday 3 pst" | A bare hour is a time only after "at", or directly after the day with nothing else but another part following. "friday 3 people" and "Sprint 12 friday" have no time |
| "14.00", "07.30", "7.30pm" | A dot works like a colon after a two-digit hour or before am or pm. "7.30" isn't a time, because it looks like a version number |
| "1-1 with sam", "3pm - 3pm", "3-3pm" | The same time twice isn't a range, and neither end is read as a time |
| "25:00 to 9am", "9am to 25:00", "midnight to 1am" | If either end isn't a time chrono knows, the whole range is ignored. Half of it would give the wrong start or length |
| "9am until noon", "noon till 1pm" | Ranges too, the same as "to" |
| "0 min", "99 hours" | Not between 1 minute and 24 hours, so the default applies |
| "3-4pm 45 min" | The typed duration wins |
| "sync in 2 hours" | Not understood |

**Rules added in step 5.2**

| Case | Rule |
|---|---|
| Typing in the Title field | Fills in the other fields as you type. The title itself never changes, so guests see it as typed |
| A field you set yourself | Stays, until the title says something new for it. The latest change wins |
| Words you delete from the title | Their field goes back to empty or its default, unless you set it yourself |
| Closing and reopening the form | The title isn't read again, so "tomorrow" keeps the day it had |
| Create while the title is still being read | Does nothing, because the day and time can still be the previous title's. If the parser fails, Create works with the fields as they are |

**Rules added in step 5.3**

| Case | Rule |
|---|---|
| "2-3 people", "2-3 hours", "2-3-hour" | A range before a word that is nearly always counted isn't a time or a duration. `RegexEventParser` has the list. "10-11 interviews" is still a time |
| "5-7 jan", "5 to 7 jan" | The first day, the same as "jan 5-7", because an event here has one day. Without a year, it is the next time that day comes |
| "30-2 jan" | Not a range of days, so the day stays empty |
| "3-4 jan 5" | 5 January, 15:00-16:00 |
| "Sprint 3 - 5 jan" | 5 January, because of the spaces around the dash |

**Common phrases, also from step 5.3.** These come from the help pages of [Fantastical](https://flexibits.com/fantastical/help/adding-events-and-tasks), [Todoist](https://www.todoist.com/help/articles/introduction-to-dates-and-time-q7VobO), [Apple Calendar](https://help.apple.com/calendar/mac/10.11/en.lproj/icl61dcba67d.html) and [GNOME California](https://wiki.gnome.org/Apps/California/HowToUseQuickAdd), a [guide to Google's Quick Add](https://usecarly.com/blog/google-calendar-natural-language-quick-add/), and the tests of the [chrono](https://github.com/wanasit/chrono) date parser. A few close variants were added.

| Case | Rule |
|---|---|
| "friday evening at 8", "tonight at 8", "8 in the evening" | 20:00. "Morning" means am, except that 12 is noon. "Evening" and "night" mean pm. An exact time such as "3pm" stays as typed |
| "tonight at 12", "friday evening at 3" | The hour isn't in that part of the day, so the time stays empty |
| "friday morning" | Fills in the day and leaves the time empty |
| "tmrw", "day after tomorrow", "in two weeks", "a week from friday" | Counted from today, or from the day named |
| "friday next week", "next week friday" | Same as "next friday" |
| "5th of march" | 5 March |
| "3 p.m.", "8 o'clock", "@ 3" | Same as "3pm", "at 8" and "at 3" |
| "between 2 and 4pm", "9am through noon" | Ranges |
| "2-hour", "for an hour and a half", "half-hour" | Durations |
| "3/15", "5/6" | Not read: the order of day and month depends on the country, and "24/7" isn't a date |
| "next week", "this weekend", "end of month" | No single day, so it stays empty |

**Ranges.** A time is *exact* if it has am or pm, a leading zero, or an hour of 13 or more. "3pm", "07:00" and "16:00" are exact; "3" and "3:30" aren't.

| Typed | Rule | Result |
|---|---|---|
| "3-4pm", "11-1pm" | Only the end has am or pm, and the start isn't exact: the start takes the same half of the day if that puts it before the end, otherwise the other half | 15:00-16:00, 11:00-13:00 |
| "10 to 11", "3-4", "11pm-1" | The end isn't exact: it is the next time a clock shows that hour | 10:00-11:00, 15:00-16:00, 23:00-01:00 |
| "11pm-1am" | The end is exact but before the start: it is on the next day | 23:00-01:00 |
| "3-3pm" | Both ends are the same time: not a range, so the time stays empty | No time |
| "1am-4am pst" on 14 Mar 2027 | The end is the time on the clock, even when clocks change in between. This uses the form's day and time zone, whether they come from the title or were picked | 01:00-04:00, 120 minutes |

**Time zones.** An abbreviation counts directly after the time or before "time", and a city only before "time". Each abbreviation means a place, not a fixed offset, so "pst" in July is Los Angeles summer time. `DateResolver.abbreviations` has the list. It leaves out English words such as "art", "eat" and "wit".

### How typed input works

```
"standup 9am" -> EventParser -> EventParts -> DateResolver -> EventDetails -> EventDraft -> form
  title          finds words      words         applies rules   real values     takes what changed
```

Example, typed on Sat, 26 Dec 2026: `Design crit 5 jan 2pm singapore time dina@example.com`

| Field | `EventParts` (words) | `EventDetails` (values) |
|---|---|---|
| day | "5 jan" | 5 Jan 2027 |
| time | "2pm" | 14:00 |
| duration | *not typed* | nil, so the draft keeps 30 minutes |
| time zone | "singapore time" | Asia/Singapore |

`RegexEventParser` looks for one part at a time and takes each match out of its copy of the title: day, duration, time, then time zone. Day comes before time so that the 12 in "jan 12" isn't read as an hour.

```swift
import Foundation

protocol EventParser: Sendable {
    func parse(_ title: String) async throws -> EventParts
}

extension EventParser {
    /// What the app calls: takes out email addresses, runs `parse`, then does the shared check.
    func findParts(in title: String) async throws -> EventParts
}

/// Words copied from the title, not yet interpreted.
struct EventParts: Sendable {
    var day: String?       // "next thursday"
    var time: String?      // "14:00" or "15:00-16:00"
    var duration: String?  // "45 min"
    var timeZone: String?  // "singapore time"
}

/// What the form edits. Day and time are separate because either can be missing.
struct EventDraft: Sendable {
    let id = UUID()            // becomes the Google event ID
    var title = ""
    var guestText = ""         // as typed; `guests` splits it into addresses
    var day: DateComponents?   // year, month, day
    var time: DateComponents?  // hour, minute
    var length = Length.minutes(30)  // or a typed range; `minutes` works out its length
    var timeZone = TimeZone.current
}
```

### Swapping the parser

- **To swap**: write a new type that conforms to `EventParser`, then change the one line where the app creates `NewMeetingViewModel`.
- **Shared check**: `findParts` drops any day, time, duration or time zone that isn't in the title as whole words, so no parser can invent one. It checks the title without its email addresses, the same text the parser saw. "monthly" doesn't count as "mon".
- **Failure**: if a parser throws, the fields stay as they are.
- **Slow parsers**: `parse` is async, so a model fits. Editing the title cancels the previous task. A slow parser must cooperate with cancellation. Only the current task can change the draft. Create does nothing until it finishes, so a slow parser would also need the button to gray out.
- **Limit**: `DateResolver` understands English words only. Another language needs its words added there too, not just a new parser.

There is no setting for users to pick a parser. Add one only if two parsers are both worth keeping.

### Why not the on-device model

I ran 20 made-up phrases through both approaches on this Mac on 26 Dec 2026.

| | On-device model | Plain code |
|---|---|---|
| Accuracy | Invented a day for "standup 9am", or dropped the "5" from "5 jan", depending on the prompt | 19 of 20; missed only the Indonesian phrase |
| Speed | About 0.8 seconds a line | 35 ms for all 20, fast enough to run while typing |
| Needs | Apple Intelligence turned on | Nothing |

Code has to apply the date rules either way, and a wrong date emails real guests. The parser was written against those same 20 phrases, so step 5.3 repeats the check with yours. If it falls short, write a `ModelEventParser` and compare both on the same list. A trial version already fits the protocol.

## Not yet proven

- Whether SwiftUI reports every opening of a menu bar window. My automated test couldn't open one. Step 5.4 settles this.
- What Google really replies after you revoke access. The tests use a stand-in for Google. Step 1.3 settles this.
- A Workspace account, and several real accounts together. Connecting one real account works. Steps 1.1 and 1.2 settle the rest.
- Whether `textInputSuggestions`, and the × on each suggestion, work in the menu bar window. Step 5.5 settles this. In a sheet both work.

## Later, if needed

An iPhone app, secondary calendars, editing, guest suggestions from Google contacts, a global shortcut, hiding the Dock icon, typed input in Indonesian, signed public builds and Google verification.
