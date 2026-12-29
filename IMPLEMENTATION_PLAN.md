# chrono: implementation plan

What is left to build and check. `README.md` explains how chrono works now, and Git has the finished stages.

## How we work

- Each stage is split into small steps. Every step ends with something to try on screen.
- Start each stage on a fresh branch off an up-to-date `main`, in this checkout rather than a git worktree.
- One commit per step, one pull request per stage. A step starts only after you have smoke tested the previous one.
- When a stage changes something `README.md` describes, update it in the same pull request. Then remove the stage from this file.
- Stages are in the order to build them. They keep their first numbers, so 5 and 8 come last.

## New Meeting redesign (Stages 9 to 13)

The design is `2-new-meeting.md` in the `chrono-design` folder, which is outside this repository (`~/dev/screenshots/chrono-design`). Its rules, sizes, colors and messages apply unless this section says otherwise.

**For each session**, attach `2-new-meeting.md` and the pictures its stage lists. They are in `screens/2-new-meeting/`, unless another folder is given. Don't attach `18-naming-a-guest-in-the-sentence.jpg`, because that state isn't built.

**Different from the design**
- **The parser doesn't change.** `EventParser`, `RegexEventParser` and `DateResolver` keep the [typed sentence rules](README.md#typing-a-sentence), even where the design differs: "next friday" is in the following week, "in 20 minutes" isn't understood, and "Look at 14 designs" still means 14:00.
- **Guests are never read from the sentence.** Ignore the highlighted name in the pictures. "Design sync with Budi tomorrow at 14" gives the title "Design sync with Budi", and an email address stays in the title too. The placeholder is "Design sync tomorrow at 14".
- **Meetings last 60 minutes** when no length is given, not 30.
- **The × on a past guest stays**, because it already works. It looks like the one in `5-forget-a-guest.md`.
- **Cancel, not Close**, while the draft can be edited. It still keeps the draft. Once the meeting is sent, the button says Close, because it can't stop the request.
- **The guest field has no plus icon.**
- **The footer doesn't list missing fields**, such as "Add a title, date and time". Its other notes stay.
- **Buttons are 36 points high**, as in the pictures and HTML. The text says 38.

## Stage 9: Start and end
**Goal**: The current form has a start and an end, each with a date and time, instead of Day, Time and Duration.
**Success Criteria**: A meeting can end at any later time, including on another day, and moving its start keeps its length.
**Tests**: The length is kept when the start moves, including past midnight; an end before or at the start is refused; a start or end in the hour skipped by a clock change is refused; a typed range or length still sets the end; Google is sent the chosen end.
**Pictures**, for the choices and messages, not the look:
- `06-choosing-a-date.jpg`
- `07-choosing-the-start-time.jpg`
- `08-choosing-the-end-time.jpg`
- `11-time-already-passed.jpg`
- `12-ends-before-it-starts.jpg`
- `13-time-skipped-by-the-clocks.jpg`

**Status**: In Progress (both steps built, not yet smoke tested)

| Step | Build | Smoke test |
|---|---|---|
| 9.1 End in the draft | `EventDraft` can set its end day and time, and reports an end that isn't after the start. `Length` stays, because the parser fills it in | Through step 9.2 |
| 9.2 Fields | Starts and Ends rows in the current form, with the length beside the end. The end is disabled until there is a start. Past days, and end days before the start, can't be picked. End times are listed with their lengths | Type "Sync tomorrow 14:00-15:00": it ends at 15:00. Move the start to 16:00: it ends at 17:00. Type 13:00 as the end: the form says the end must be after the start, and Create is disabled. |

## Stage 10: Card and sentence box
**Goal**: The form is a card over the lake, and a sentence fills in its fields.
**Success Criteria**: "Design sync tomorrow at 14" gives the title "Design sync", tomorrow, 14:00 - 15:00. Closing and reopening keeps the draft.
**Tests**: The title left after removing what was found, including "Phase 3 review at 3" and a sentence with no day or time; fields edited by hand survive later changes to the sentence, and a cleared title is filled again; the footer note for every situation.
**Pictures**:
- `01-just-opened.jpg`
- `02-filled-in.jpg`
- `11-time-already-passed.jpg`, for where errors go
- `17-no-account.jpg`

**Status**: In Progress (the card, sentence, title and footer are built, and not yet smoke tested)

| Step | Build | Smoke test |
|---|---|---|
| 10.1 Card | Built: the card replaces the sheet, in the place of the details card, with its colors and rows. The current pickers and guest field moved in unchanged. Left: the no-account card | Press ⌘N, type, close and reopen: the draft is still there. Click a meeting while the form is open: its details show, and the draft is kept. |
| 10.2 Sentence and title | Built: a sentence box, and a separate Title field that guests see and that keeps an edit made by hand. Left: the same rule for the other fields, which replaces "the latest change wins" | Type "Design sync tomorrow at 14", then change the title by hand and keep typing in the sentence: your title stays. |
| 10.3 Footer | Built: the note about what Create will do or what to fix, and ⌘↩ from any field | Fill in every field: the note says how many guests get an email. Choose a time that has passed: it says to choose another. |

- **The title is worked out outside the parser**, by taking the words it returned out of the sentence, at the places where it found them. So "Phase 3 review at 3" keeps its first 3. Joining words go too, but only beside a removed part, so "On call handover" keeps its first word.
- **The no-account card** also shows when every account is signed out. Its button opens Settings, where sign-in shows its progress. An unconfirmed draft always keeps the form.

## Stage 11: Pickers
**Goal**: The sender, date, time and time zone lists look and work as designed.
**Success Criteria**: Each list matches its picture, and works with only the keyboard.
**Tests**: The offset on the chosen date, including half hours; the order of time zones; day text for this year and another one; which start and end times are offered.
**Pictures**:
- `05-changing-the-sender.jpg`
- `06-choosing-a-date.jpg`
- `07-choosing-the-start-time.jpg`
- `08-choosing-the-end-time.jpg`
- `09-changing-the-time-zone.jpg`

**Status**: Not Started

| Step | Build | Smoke test |
|---|---|---|
| 11.1 Date and time | One dropdown that every picker shares, because a Mac popover has an arrow the design doesn't. The month calendar, and the time lists with Exact | Open each one, choose with the arrow keys and Return, and close it with Escape: the form stays open. |
| 11.2 Sender and time zone | Only signed-in accounts. The Mac's time zone first, then recently used ones, then the rest, with type-to-select | Pick London: both times are in London, and the offset is right for that date. Reopen the list: London is near the top. |

## Stage 12: Guests
**Goal**: Add a guest from a suggestion with one click, and remove one with one click.
**Success Criteria**: Suggestions are visible as soon as the form opens. Pasted addresses become guests, with wrong ones marked.
**Tests**: Pasting commas, semicolons, line breaks and `Name <address>`, with duplicates and one wrong address; matching by name and address; which quick suggestions are offered, with and without guests; a forgotten address isn't suggested.
**Pictures**:
- `01-just-opened.jpg`
- `02-filled-in.jpg`
- `03-adding-a-guest.jpg`
- `04-suggestions-from-contacts.jpg`
- `10-address-to-fix.jpg`
- `screens/5-forget-a-guest/01-forget-a-suggestion.jpg`, for the ×

**Status**: Not Started

| Step | Build | Smoke test |
|---|---|---|
| 12.1 Guest list | The draft holds a list of guests, plus the text still being typed. First check that Backspace, Tab and pasting several lines work in a SwiftUI field. If not, use a small AppKit one | Paste three addresses on separate lines, one of them wrong: all are listed, and Edit puts the wrong one back in the field. Press Backspace in the empty field: the last guest goes. |
| 12.2 Matches | Up to five under the field, with the arrow keys, Return, Tab and × | Type part of a surname: the person is offered. Click ×: the list stays open without them. |
| 12.3 Quick suggestions | Up to four first names below the field | Open the form and click one: the guest is added and another name takes its place. |

- **Names come from Apple Contacts**, looked up by address and not saved. Without access, a past guest shows only an address, and a quick suggestion shows the part before the @.
- **"Often invited with"** is counted from the saved meetings you organize, because chrono keeps no longer history. Only past guests are offered, most recently invited first when the counts are equal.

## Stage 13: Sending
**Goal**: Creating, failing and an unconfirmed meeting look as designed, and the new meeting opens afterwards.
**Success Criteria**: Nothing can be changed while creating or unconfirmed. Every state has a preview that matches its picture.
**Tests**: The message for each kind of failure; editing clears it; only a created meeting is selected.
**Pictures**:
- `14-creating.jpg`
- `15-failed.jpg`
- `16-unconfirmed.jpg`
- For the final comparison, all the others except 18

**Status**: Not Started

| Step | Build | Smoke test |
|---|---|---|
| 13.1 States | Locked fields, the spinner, boxed messages, Discard draft and Try again | Turn off Wi-Fi and click Create: the reason shows and the draft can be edited. Turn on Debug > Lose Next Response and create: the fields lock. Try again: there is one event. |
| 13.2 After creating | Close the form, select the new meeting and show its details | Create a meeting: its details show "Creating link…", then the link. |
| 13.3 Final check | A preview for each state, VoiceOver labels and announcements, Reduce Transparency and Increase Contrast. Compare each picture and go through the design's checklist | Create a meeting with only the keyboard, then with VoiceOver. |

- **Retrying needs no networking change.** A draft keeps one event ID, and Try again looks for the event before sending it.
- **Keep a specific message** when the account was removed or chrono couldn't save the meeting. "Google didn't answer in time" would be wrong there.

## Stage 5: Menu bar window
**Goal**: See, join and create meetings from the menu bar.
**Success Criteria**: A meeting can be created start to finish from the menu bar, and at least 18 of 20 of **your own** real phrases need no correction.
**Tests**: Your phrases, in `PhraseTests`.
**Pictures**, in `screens/4-menu-bar-window/`. Attach `4-menu-bar-window.md` too:
- `01-meetings.jpg`
- `02-new-meeting.jpg`

**Status**: Not Started, except that 5.3 passes with 20 stand-in phrases

| Step | Build | Smoke test |
|---|---|---|
| 5.3 Phrase check | Replace the stand-in phrases in `PhraseTests` with 20 you really typed, and fix the misses | Type them yourself and count how many need a correction. |
| 5.4 Menu bar window | A menu bar icon whose window shows the same meeting list | Change a meeting in Google Calendar, then open the menu: the change shows up. Do this three times, because every opening must refresh. |
| 5.5 Create from the menu bar | The same form inside the menu bar window, sharing `NewMeetingViewModel` so both windows show one draft | Type a sentence, click another app, open the menu again: the draft is still there. Create it: the meeting appears in both windows. |

- **Not yet proven**: whether SwiftUI reports every opening of a menu bar window. An automated test couldn't open one.
- **Keep the Dock icon.** Menu bar apps without one are reported to have trouble opening other windows.

## Stage 8: Every online meeting
**Goal**: The list shows every online meeting in your Google calendars, whichever service it uses.
**Success Criteria**: Zoom and Teams invites appear and can be joined, and a meeting in several accounts is listed once.
**Tests**: Links accepted and rejected; duplicates, including an occurrence moved in one account; nobody else's meeting is deleted.
**Status**: In Progress (8.1, meetings with a link from Google, is built)

| Step | Build | Smoke test |
|---|---|---|
| 8.2 Other services | `MeetingLink` finds Zoom, Teams, Webex, GoTo, Slack, Whereby and Jitsi links in the location and description | Zoom and Teams invites appear, and Join opens the right meeting. |
| 8.3 Merge duplicates | Show a meeting once if it is in several accounts | Invite your second account: the meeting is listed once, with Delete. |
| 8.4 Samples and speed | Sample meetings from other people, and Debug > Add Many Sample Meetings | Scroll the long list and move through it with the arrow keys. |

## Built, but not yet checked by hand

Delete each line once you have tried it.

- **Several accounts**: connect a second one and a Workspace one, then restart. Both are still listed. Remove one: it stays gone.
- **Missing permission**: connect and leave the Calendar box unticked. chrono explains what is missing.
- **Revoked access**: revoke chrono at myaccount.google.com/connections, then open Settings. Only that account says "Needs reconnecting", and reconnecting as a different account is refused. The tests use a stand-in for Google, so its real reply is unproven.
- **A real invite**: invite your own second address. The email arrives, the Meet link appears by itself and Join opens the call.
- **Delete**: the guest gets a cancellation email. With Wi-Fi off, the meeting stays and the reason shows.
- **Changes in Google Calendar**: move a meeting, reply as the guest, then cancel it. Each shows within 60 seconds.
- **Offline**: quit, turn off Wi-Fi and reopen. The meetings are still listed.
- **Other people's meetings**: an invite from someone else has no Delete, a weekly meeting appears once per occurrence, and declining one removes it.
- **Suggestions after a restart**: a past guest is still offered, and a forgotten one isn't.
- **Contacts refused**: Settings says how to allow it, and past guests are still offered.

## Later, if needed

An iPhone app, editing, repeating meetings, secondary calendars, guest suggestions from Google contacts, a global shortcut, hiding the Dock icon, typed input in Indonesian, a license file, signed public builds and Google verification.

**For an iPhone app**: it needs its own target, its own Google client (type "iOS", with no secret) and another sign-in redirect, because Google has deprecated the local port there. `textInputSuggestions` and `openSettings` exist only on the Mac.
