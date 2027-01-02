# chrono: implementation plan

What is left to build. `README.md` explains how chrono works now and why, and Git has the finished stages.

## How we work

- Each stage is split into small steps. Every step ends with something to try on screen.
- Start each stage on a fresh branch off an up-to-date `main`, in this checkout rather than a git worktree.
- One commit per step, one pull request per stage. A step starts only after you have smoke tested the previous one.
- When a step is built and smoke tested, move the decisions worth keeping to `README.md` in the same pull request, and remove the step from this file.
- Stages are in the order to build them, and keep their first numbers.
- The designs are outside this repository, in `~/dev/screenshots`. Where `README.md` differs from a design, `README.md` is right.

## Stage 20: All-day events
**Goal**: An all-day event stays on its own day when the Mac's time zone changes, and is listed once when it is in several calendars.
**Success Criteria**: After a time zone change, birthdays and trips keep their days in the list and in the details. A birthday in two accounts is one row that says "2 calendars".
**Tests**: The right day far ahead of UTC and far behind it, the end date not included, all-day events still first in their day, and a record from the previous version still opens and shows its old dates. Grouping: the same title in different cases, a different title, first day or last day, and two in one calendar.
**Status**: In Progress (built, and waits for its smoke tests)

| Step | Build | Smoke test |
|---|---|---|
| 20.1 Dates | `firstDay` and `lastDay` replace `start` and `end` for all-day events. `README.md` has the reasons | Sync, quit, go offline, change the Mac's time zone and reopen: a birthday is still on its day. |
| 20.2 Grouping | `EventList` groups all-day events with the same title and dates into one row, which says "2 calendars" on the right. Rows become a plain struct instead of a `CalendarEvent`. The details list the address of each account under "Calendars" | Add the same all-day event to two accounts: there is one row, and the details name both accounts. Rename one: there are two rows. |

- **The label is text, not an icon**, because every icon in a row is something to click.

## Stage 19: Event filter
**Goal**: Four buttons above the list choose what it shows: All, Meetings, Other Events or Birthdays.
**Success Criteria**: The checklist at the end of `event-filter.md` passes, except for holidays, events with only your other accounts, and switching to All after creating a meeting.
**Tests**: The rules for each kind, working locations, the list for each choice, and that Up next and the open event don't depend on the choice.
**Design**: `chrono-event-filter`
**Status**: In Progress (the filter and its buttons are built, and wait for their smoke test. Kinds, all-day events and Up next were already built)

| Step | Build | Smoke test |
|---|---|---|
| 19.1 Kinds | An invitation with a hidden guest list and a failed link count as meetings, as anything made in chrono already does. Only meetings can be deleted | An event made in Google Calendar without guests or a link has no Delete. |
| 19.2 Fetching | Leave out working locations. Save the location | A working location in Google Calendar isn't in the list. |
| 19.3 Rows | Any event still running is under Today. Rows lose "Reply" and "Declined", which VoiceOver still reads | A declined meeting is gray, without icons or a label. |
| 19.4 Buttons | The buttons, the header and the empty texts. Creating a meeting doesn't change the choice, unlike in the design | Switch with the mouse and the keyboard, with Reduce Motion, and in the smallest window. The open event stays. |
| 19.5 Details | Place for other events and birthdays, and Place for a meeting without a link | Open one of each kind. |
| 19.6 Final check | A preview for each state, compared with its picture | Go through the checklist with a real account. |

- **Holidays have their own section**, which is Stage 21, because they come from a separate public calendar.
- **Your other accounts count as guests**, like anyone else, to keep the rule simple.

## Stage 21: Public holidays
**Goal**: A Holidays section, opened from a slim sidebar, lists the upcoming public holidays of the countries you choose, without another permission.
**Success Criteria**: Holidays appear only in their own section, and can be scrolled but not selected. Adding a country adds its holidays, and removing it removes only those.
**Tests**: Reading a calendar file (long lines split in two, escaped commas, the end date not included), leaving out observances, refreshing only after a day, replacing one country's saved holidays without touching another's, and keeping them when its download fails or can't be read. Which holidays are listed, their rows, and the empty states.
**Design**: `holidays.md` in `chrono-holidays`, with the app's own text sizes, row heights and button heights instead of the design's. Settings is `holiday-countries.md` in `chrono-holiday-countries`.
**Status**: In Progress (built, and waits for its smoke tests)

| Step | Build | Smoke test |
|---|---|---|
| 21.1 Load | Each country's holidays are downloaded once a day, and saved for two years ahead. | The next public holiday is in the list, also after reopening chrono offline. |
| 21.2 Settings | A "Public holidays" section with one setting, "Show holidays in", that opens a searchable list where you check countries. It starts with the Mac's region, or empty if Google has no calendar for it. A new country downloads at once | Add a second country, then remove both: the list follows each time. Reopen chrono: none come back. |
| 21.3 Holidays | A sidebar with two icons switches between Events and Holidays. Holidays has Up next, a list by month, and a text when there is nothing to show. | Switch to Holidays and back: the same event is open. Scroll to the last holiday. Click a row: nothing happens. |
| 21.4 vacanza | A second source of holidays, `VacanzaHolidayAPI`, which returns the same `ProviderHoliday` as Google's. | Covered by 21.5. |
| 21.5 Source | One setting chooses vacanza, the default, or Google for every country. Changing it downloads them all again at once, without waiting a day. | With Indonesia chosen, 26 December 2027 is listed. Switch to Google: it goes. Switch back: it appears. |

- **Google's public calendar files need no sign-in**, such as `https://calendar.google.com/calendar/ical/en.uk.official%23holiday%40group.v.calendar.google.com/public/basic.ics`. The holiday calendars people chose in Google Calendar would need another permission, so everyone would have to sign in again.
- **Google doesn't seem to document these addresses**, so chrono has its own list of countries, `Country.all`. If an address stops working, the saved holidays stay and nothing else is affected.
- **Only public holidays.** Observances such as Pancake Day would fill the list. Holidays in only part of a country are included, with the name Google gives them, such as "Easter Monday (regional holiday)".
- **Holidays have their own model** because `CalendarEvent` is built around an account: its key, sync and removal all depend on one. Most of its fields, such as guests, replies and links, mean nothing for a holiday.
- **Needs Stage 20**, for its plain days.
- **A holiday in several countries** is one row, such as "2 countries" for Christmas Day. Countries that name a holiday differently get a row each.

## Stage 23: Incremental sync
**Goal**: Events lists a year, and the sync every minute loads only what changed.
**Success Criteria**: A change in Google Calendar shows within a minute, and events that didn't change stay. The list scrolls smoothly with a year of events.
**Tests**: A token is used after a full sync, an event that Google leaves out stays, cancelled and moved events, a refused token, a full sync after a day, and a sync without changes that saves nothing.
**Status**: In Progress (built, and waits for its smoke test. `README.md` has the reasons)

| Step | Build | Smoke test |
|---|---|---|
| 23.1 Sync | `CalendarSyncService` loads everything once a day and only the changes in between, with Google's sync token. The list draws only the rows near the visible ones | Scroll to next December. Rename, move and delete an event in Google Calendar, then one and all events of a series without an end: each change shows within a minute, and deleted events leave the list. Reopen chrono the next day: nothing is missing. |

## Stage 17: Show all notes and guests
**Goal**: Finish the card that shows all notes or guests.
**Success Criteria**: The checklist at the end of `show-all.md` passes, except that Done replaces the round close button, and closing the card doesn't focus the link, so no focus ring appears.
**Design**: `chrono-show-all.zip`
**Status**: In Progress (the card, its links and its animation are built)

| Step | Build | Smoke test |
|---|---|---|
| 17.3 Keyboard | Page Up, Page Down, Home and End scroll the card, and the arrow keys don't change the meeting behind it. Closing it gives the keyboard back to the list of meetings | Open, scroll and close it with only the keyboard, then with VoiceOver. |
| 17.4 Final check | Compare each picture, also in the smallest window and with Reduce Motion and Reduce Transparency | Go through the checklist. |

## Stage 18: Reply to invitations
**Goal**: Finish replying to invitations.
**Success Criteria**: The checklists at the end of `invitations.md` and `reply.md` pass. Where they differ, `reply.md` is right.
**Design**: `chrono-invitations` and `chrono-reply`
**Status**: In Progress (everything but the final check is built)

| Step | Build | Smoke test |
|---|---|---|
| 18.5 Final check | The missing previews: changing your answer, and the question about a repeating meeting. Compare each screen, and check the keyboard, VoiceOver and Reduce Motion | Go through the checklists. |

- **Still untested**: whether an organizer outside Google, such as on iCloud, gets an email about the reply. Check the calendar and the inbox separately.

## New Meeting redesign (Stages 10 and 11)

The design is `2-new-meeting.md` in `chrono-design`. Its pictures are in `screens/2-new-meeting/`.

**Different from the design**, besides what `README.md` describes:
- **Cancel keeps the draft.** Once the meeting is sent, the button says Close, because it can't stop the request.
- **The guest field has no plus icon.** The suggestions below it keep theirs.
- **The footer doesn't list missing fields**, such as "Add a title, date and time".

## Stage 10: Card and prompt box
**Goal**: Finish the form's card and prompt.
**Success Criteria**: A field edited by hand survives later changes to the prompt, and the form can't be opened without an account to send from.
**Tests**: Fields edited by hand survive later changes to the prompt.
**Pictures**: `17-no-account.jpg`
**Status**: In Progress (the card, prompt, title and footer are built)

| Step | Build | Smoke test |
|---|---|---|
| 10.1 No account | A card that says to connect an account, with a button that opens Settings, where sign-in shows its progress | Remove every account and press ⌘N. |
| 10.2 Edited fields | The title's rule for the other fields: what you set by hand stays. This replaces "the latest change wins" | Type "Design sync tomorrow at 14", change the time by hand and keep typing: your time stays. |

- **The no-account card** also shows when every account is signed out. An unconfirmed draft always keeps the form.

## Stage 11: Pickers
**Goal**: The sender, date and time lists look and work as designed. The time zone list already does.
**Success Criteria**: Each list matches its picture, and works with only the keyboard.
**Tests**: Only signed-in accounts are offered.
**Pictures**:
- `05-changing-the-sender.jpg`
- `06-choosing-a-date.jpg`
- `07-choosing-the-start-time.jpg`
- `08-choosing-the-end-time.jpg`

**Status**: In Progress (the time zone list is built)

| Step | Build | Smoke test |
|---|---|---|
| 11.1 Date and time | One dropdown that every picker shares, instead of a popover. The month calendar, and the time lists with Exact | Open each one, choose with the arrow keys and Return, and close it with Escape: the form stays open. |
| 11.2 Sender | The same dropdown, with only signed-in accounts | Revoke chrono's access for one account at myaccount.google.com/connections. Once Settings says "Needs reconnecting", it isn't offered. |

## Stage 15: Frecency
**Goal**: Rank past guests by how often and how recently they were invited. Each past invite counts for half as much every 30 days, and a person's invites are added up.
**Status**: Not Started

## Stage 16: Context
**Goal**: Rank past guests for the meeting being written. The sum is the same, but a past invite counts more if it shares guests or title words with the draft. This replaces the current count of past invites that share a guest.
**Status**: Not Started

## Stage 5: Menu bar window
**Goal**: See, join and create meetings from the menu bar.
**Success Criteria**: A meeting can be created start to finish from the menu bar, and at least 18 of 20 of **your own** real phrases need no correction.
**Tests**: Your phrases, in `PhraseTests`.
**Design**: `4-menu-bar-window.md` in `chrono-design`, with its pictures in `screens/4-menu-bar-window/`
**Status**: Not Started, except that 5.3 passes with 20 stand-in phrases

| Step | Build | Smoke test |
|---|---|---|
| 5.3 Phrase check | Replace the stand-in phrases in `PhraseTests` with 20 you really typed, and fix the misses | Type them yourself and count how many need a correction. |
| 5.4 Menu bar window | A menu bar icon whose window shows the same meeting list | Change a meeting in Google Calendar, then open the menu: the change shows up. Do this three times, because every opening must refresh. |
| 5.5 Create from the menu bar | The same form inside the menu bar window, sharing `NewMeetingViewModel` so both windows show one draft | Type a prompt, click another app, open the menu again: the draft is still there. Create it: the meeting appears in both windows. |

- **Not yet proven**: whether SwiftUI reports every opening of a menu bar window. An automated test couldn't open one.
- **Keep the Dock icon.** Menu bar apps without one are reported to have trouble opening other windows.

## Stage 8: Every online meeting
**Goal**: Every online meeting in the list can be joined, whichever service it uses.
**Success Criteria**: Zoom and Teams invites appear and can be joined, and a meeting in several accounts is listed once.
**Tests**: Links accepted and rejected; duplicates, including an occurrence moved in one account; nobody else's meeting is deleted.
**Status**: In Progress (every event is listed, and links from Google can be joined)

| Step | Build | Smoke test |
|---|---|---|
| 8.2 Other services | `MeetingLink` finds Zoom, Teams, Webex, GoTo, Slack, Whereby and Jitsi links in the location and description | Zoom and Teams invites have a link, and Join opens the right meeting. |
| 8.3 Merge duplicates | Show a meeting once if it is in several accounts, as all-day events already are. `reply.md` suggests one reply row for each invited account, which all-day meetings need too | Invite your second account: the meeting is listed once, with Delete. |
| 8.4 Speed | Debug > Add Many Sample Meetings | Scroll the long list and move through it with the arrow keys. |

## Later, if needed

An iPhone app, editing, repeating meetings, secondary calendars, guest suggestions from Google contacts, a global shortcut, hiding the Dock icon, typed input in Indonesian, a license file, signed public builds and Google verification.

**For an iPhone app**: it needs its own target, its own Google client (type "iOS", with no secret) and another sign-in redirect, because Google has deprecated the local port there. `openSettings` exists only on the Mac.
