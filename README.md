# WealthWise AI: My Personal Finance Advisor

A native iOS app (Swift, SwiftUI, SwiftData, Swift Charts, App Intents, Vision) for one user.
No login, no cloud, no paid APIs. All financial data stays on the iPhone.

## Honest status

- All source code, tests and project configuration are written.
- **The code has not been compiled or run.** It was written on a Windows machine with no Swift
  toolchain or Xcode. Expect to fix a few compile errors on first build.
- This repository is **not** a signed `.ipa`. iOS apps can only be built and signed with Xcode on a Mac.
  Follow the steps below to install it on your own iPhone.
## No Mac? Build in the cloud and install from Windows

You can do this without owning a Mac, using only free tools:

1. **Build on GitHub's Mac servers.** Create a GitHub account and a new repository. Upload the
   contents of this `WealthWise` folder so that `project.yml` and `.github` are at the repository root
   (hidden folders must be included). Open the repository's Actions tab and run
   "Build unsigned iOS IPA" (it also runs on every push). Free accounts get limited macOS minutes;
   a public repository is free. Your finance data is not in the repository, only source code.
2. **Read the result.** If the run fails, open the `build-log` artifact (or the job log) and send me the
   errors so I can fix them. This is expected on a first build because the code has not been compiled yet.
3. **Download the artifact** `WealthWise-unsigned-ipa` and unzip it to get `WealthWise-unsigned.ipa`.
4. **Install with Sideloadly** (free, Windows): install iTunes and iCloud from apple.com (not the
   Microsoft Store versions), install Sideloadly, connect the iPhone, drag in the `.ipa`, and enter your
   Apple ID. Sideloadly signs the app and installs it. Then enable Developer Mode on the iPhone and trust the
   profile (Settings, General, VPN & Device Management).
5. Free Apple ID limits: the app expires after 7 days and must be re-installed the same way.
   Use a dedicated Apple ID if you are cautious about entering credentials into third-party tools.

I have not been able to run this pipeline or Sideloadly here, so some steps may need adjusting.
Siri shortcuts and Face ID should work with sideloaded apps, but I have not verified this on a device.

The sections below describe the Mac and Xcode route.



## Requirements

- A Mac with **Xcode 15 or later** (iOS 17 SDK).
- An iPhone running **iOS 17 or later**, with a USB cable.
- A free Apple ID (paid Developer Program membership is not required).

## 1. Create the Xcode project

### Option A: XcodeGen (recommended)

```bash
brew install xcodegen
cd WealthWise
xcodegen generate
open WealthWise.xcodeproj
```

`project.yml` defines the app target, the unit-test target and the UI-test target.

### Option B: Manual

1. Xcode, File, New, Project, iOS, App. Name it `WealthWise`, Interface SwiftUI, Storage None.
2. Delete the generated `ContentView.swift` and app file.
3. Drag the `WealthWise/WealthWise` folder into the project (copy items, create groups).
   Use `WealthWise/Info.plist` as the target's Info.plist, or copy its keys into the target's Info tab:
   - `NSFaceIDUsageDescription`
   - `NSMicrophoneUsageDescription`
   - `NSSpeechRecognitionUsageDescription`
   - `NSCameraUsageDescription`
4. Set the deployment target to iOS 17.0.
5. Add test targets and drag in `WealthWiseTests` and `WealthWiseUITests`.

## 2. Bundle identifier and signing

1. Select the project, then the `WealthWise` target, then Signing & Capabilities.
2. Change the bundle identifier from `com.selvin.wealthwise` to something unique,
   for example `com.yourname.wealthwise`. Update `project.yml` if you use XcodeGen.
3. Tick "Automatically manage signing" and choose your Apple ID team (Xcode, Settings, Accounts).
4. Do the same for the test targets, or skip them if you do not run tests.

## 3. Install on your iPhone

1. On the iPhone: Settings, Privacy & Security, **Developer Mode**, turn on, then restart.
2. Connect the iPhone by cable and tap Trust.
3. Pick your iPhone as the run destination in Xcode and press Run (Cmd+R).
4. First launch of a developer-signed app: Settings, General, VPN & Device Management,
   tap your Apple ID, Trust.

Free Apple ID notes: the app stops launching after **7 days**. Connect and press Run again to renew it.
A paid Developer Program membership extends this to a year.

## 4. Permissions

The app asks only when you use the related feature:

| Permission | Used for |
|---|---|
| Face ID | Locking the app (Settings, Security) |
| Notifications | Local reminders and summaries (no amounts are ever shown in them) |
| Microphone and Speech Recognition | Voice expense entry |
| Camera | Receipt scanning (Vision text recognition runs on device) |

## 5. Test Siri and Shortcuts

Siri uses App Intents. Open the app once after installing so iOS registers the shortcuts.

- "Add an expense in WealthWise AI" (Siri asks how much and which category, then confirms)
- "Add a Groceries expense in WealthWise AI"
- "Record my salary in WealthWise AI"
- "How much did I spend today in WealthWise AI"
- "Show my monthly expenses in WealthWise AI"
- "How much have I saved this month in WealthWise AI"
- "Open my financial dashboard in WealthWise AI"

You can also run them from the Shortcuts app.

Limitation: Apple does not allow numeric amounts inside Siri phrases, so you cannot say
"add 500 rupees for groceries" in one sentence. Siri asks "How much?" and you answer.
Siri's private knowledge is not accessible to third-party apps, and the app does not claim it is.
All intents require the phone to be unlocked.

## 6. Test offline behaviour

1. Turn on Airplane Mode.
2. Add income and expenses, view the dashboard, Insights, Advisor, Goals and Simulator.
   Everything works because all analysis is local.
3. Only the Knowledge section (Advisor tab) needs internet. Offline, it shows cached items labelled
   with their fetch date, or says nothing is available.

## 7. Run the tests

In Xcode press **Cmd+U**. Unit tests cover money arithmetic, savings rates, month and year edges,
recurring detection, health score, insights, advisor, simulator, quick-entry parsing, search,
RSS parsing, backup round trip and wrong password, CSV, and data deletion. The UI test launches with
`-UITesting` (lock disabled, in-memory store).

## Privacy and security design

- Data lives in SwiftData in Application Support, with iOS file protection `completeUnlessOpen`
  applied in code. No entitlement file is needed, which avoids free-account signing problems.
- Face ID / passcode lock with automatic re-lock when the app goes to the background.
- Encrypted backup: `WWB1` header, random salt, PBKDF2-SHA256 (200k iterations), AES-GCM.
  If you forget the backup password it cannot be recovered.
- Knowledge fetches send no financial data. They only download public RSS feeds
  (RBI and SEBI built in; you can add your own https feed in Settings).
- Complete deletion is in Settings.

## Known limitations

- Not compiled here (see top). Please report or fix compile errors you meet on first build.
- No built-in US or Australian knowledge feed: the Investor.gov feed URL I tried returned 404.
  Add a verified https feed in Settings if you want one.
- Receipt OCR is heuristic. It always asks you to confirm merchant, date, amount and category.
- Import supports the app's own encrypted backup only, not CSV import.
- Goal progress is updated by contributions you record, not by bank connections.
- Currency conversion is not performed, since no verified exchange-rate source is built in.
- Simulator returns are hypothetical and not guaranteed. The advisor gives educational guidance only
  and is not a licensed financial professional.

## Project layout

```
WealthWise/
  project.yml
  WealthWise/
    App/        entry point, SwiftData container, settings
    Models/     SwiftData models, categories
    Engine/     deterministic Decimal-based finance, health score, insights, advisor, parser, search, review
    Services/   security, notifications, knowledge, receipts, speech, backup, export, Siri commands
    Intents/    App Intents and App Shortcuts
    Views/      SwiftUI screens (Home, Expenses, Insights, Advisor, Goals, Settings)
    Assets.xcassets/
  WealthWiseTests/
  WealthWiseUITests/
```
