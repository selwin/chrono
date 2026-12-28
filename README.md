# chrono

A small Mac app for creating Google Calendar meetings with a Meet link and joining the ones you're invited to. Right now it connects Google accounts, creates meetings from them, suggests guests you've invited before or, if you allow it, have in Apple Contacts, and lists the online meetings in your primary calendars when Google supplies the link; `IMPLEMENTATION_PLAN.md` has the rest.

## Setup

You need macOS 27, Xcode 27 and `brew install xcodegen`.

### 1. Google client

In the [Google Cloud console](https://console.cloud.google.com/), once per developer:

1. Create a project and enable the **Google Calendar API**.
2. Under **Audience**, choose **External** and add each Google account you'll connect under **Test users**. Don't choose Personal: it allows only one Google account and can't be changed later. Sign-ins expire after 7 days while the app is in Testing, and chrono then offers **Reconnect**. To avoid that, publish the app, which needs a public home page and privacy policy.
3. Under **Data Access**, add the scopes `openid`, `email` and `https://www.googleapis.com/auth/calendar.events.owned`.
4. Under **Clients**, create a client of type **Desktop app**.
5. Copy `Config/Local.example.xcconfig` to `Config/Local.xcconfig` and paste in the client ID and secret. Git ignores that file.

Google warns that the app is unverified when you sign in. Choose **Advanced** to continue.

### 2. Signing

Without a certificate, macOS treats every rebuild as a different app, so it can stop chrono from removing accounts that an earlier build saved.

In Xcode, open Settings > Accounts, add your Apple ID and create an **Apple Development** certificate. Then uncomment `CODE_SIGN_IDENTITY` in `Config/Local.xcconfig`.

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
