# RambleBoard — Gboard Rambler for iPhone (iOS)

RambleBoard is a native iOS **QWERTY custom keyboard + companion app** that brings a **Gboard Rambler**-style experience powered by **Google Gemini** to your iPhone.

## What It Does
- **Natural Ramble -> Clean Text**: Speak naturally without pausing for punctuation or worrying about *"um"*, *"uh"*, *"like"*, or mid-sentence self-corrections (*"let's meet at 2, wait no 3:30"* -> *"Let's meet at 3:30."*).
- **Conversational Voice Editing**: When text is already in the text field, tap the glowing **Voice Edit** mic button and speak naturally — *"make it more professional"*, *"shorten it"*, *"change Tuesday to Friday"*, *"add a friendly emoji"*, or *"translate to Spanish"*.
- **In-Keyboard Live Ramble Session**: Because Apple restricts iOS keyboard extensions from directly opening the microphone, RambleBoard uses a sanctioned **Background Audio Session** in its companion app. Start a session once (or via your iPhone's **Action Button**), return to Messages/WhatsApp/Mail/Notes, and tap the glowing mic button right inside the keyboard with a live waveform — no app-switching per message!
- **One-Tap Inline AI Polish**: Tap **Polish** on the keyboard toolbar to clean up or change the tone of typed text silently without using the microphone.
- **One-Tap Undo AI**: Instant undo right on the toolbar if you want to revert an AI insert or voice edit.
- **Full Daily-Driver QWERTY Keyboard**: Adaptive Light/Dark mode, `123` & `#+=` pages, auto-capitalization, double-space for period, double-tap Shift for Caps Lock, repeating Backspace (accelerates to word delete), and **Spacebar Trackpad** cursor sliding.
- **Custom Vocabulary & Tone Styles**: Cycle between **Natural**, **Casual**, **Concise**, **Pro**, and **Bullets** right from the keyboard, and add custom names/jargon in Settings.

---

## Install on Your iPhone (via Mac & Xcode)

### 1. Open the Project in Xcode
1. Copy the `RambleBoard` folder to your Mac.
2. Double-click **`RambleBoard.xcodeproj`** to open it in Xcode (Xcode 15/16+, iOS 17+ target).
3. *(Optional)* Edit **`Config.xcconfig`** first to set a unique `BUNDLE_ID_PREFIX` (for example `com.yourname`). `APP_GROUP_ID` updates automatically across both targets.

### 2. Configure Signing & Capabilities
Select the **RambleBoard** project in the left sidebar and update **Signing & Capabilities** for **BOTH** targets (`RambleBoard` AND `RambleBoardKeyboard`):
1. Check **Automatically manage signing** and select your **Team** (Apple ID).
2. **If you have a paid Apple Developer account ($99/yr)**:
   - Keep the **App Groups** capability enabled on both targets with the same group ID (`group.<BUNDLE_ID_PREFIX>.rambleboard`).
   - This unlocks **In-Keyboard Live Ramble Session** (live waveform + dictating directly inside the keyboard without leaving your app).
3. **If you are using a free Personal Team Apple ID**:
   - Remove the **App Groups** capability from both targets if Xcode shows an App Groups provisioning error.
   - RambleBoard automatically detects this and switches to **Quick Record Handoff mode** (tapping the keyboard mic opens the Quick Record sheet, polishes your speech with Gemini, and auto-inserts when you swipe back to your app).

### 3. Build & Run on Your iPhone
1. Connect your iPhone to your Mac (enable **Developer Mode** on iPhone under *Settings -> Privacy & Security -> Developer Mode* if prompted).
2. Select your iPhone in Xcode's destination bar and press **⌘R (Run)** with the `RambleBoard` scheme selected.
3. On your iPhone, if prompted for an untrusted developer certificate, go to *Settings -> General -> VPN & Device Management* and tap **Trust**.

### 4. First-Time Setup on Your iPhone
1. Open **RambleBoard** -> **Settings**:
   - Paste your **Gemini API key** (get one at [Google AI Studio](https://aistudio.google.com/apikey)).
   - Tap **Test Gemini Connection** to confirm it works.
2. On the **Ramble** (Home) tab:
   - Tap **Allow** to grant Microphone access.
   - Open iOS **Settings -> General -> Keyboard -> Keyboards -> Add New Keyboard -> RambleBoard**.
   - Tap **RambleBoard** in the keyboards list and turn ON **Allow Full Access** (required for Gemini API calls, shared settings, and live session IPC).

---

## How to Use It Like Gboard Rambler

### In-Keyboard Dictation (Paid Apple Developer / App Groups Enabled)
1. Open **RambleBoard** and tap **Start Ramble Session** (or bind **Start Ramble Session** to your iPhone's **Action Button** in *Settings -> Action Button -> Shortcut -> RambleBoard*).
2. Switch to any app (Messages, WhatsApp, Mail, Notes) and switch to **RambleBoard** via the Globe key.
3. Notice the **green dot** on the glowing **Ramble** button. Tap it, speak naturally, and tap **Done ✓** — clean text appears directly in your text box!
4. To **voice-edit** what's already in the box, tap **Voice Edit** and say *"make it friendlier"*, *"change 4pm to 5pm"*, or *"turn this into bullets"*.

### Quick Record Handoff (Works on Free Personal Team Too)
- If no background session is active, tapping **Ramble** opens the Quick Record sheet immediately, records your voice, cleans it with Gemini, and auto-inserts it as soon as you swipe back to your app.

---

## Project Structure
- `Config.xcconfig` — Single-place Bundle ID prefix & App Group configuration
- `project.yml` — XcodeGen specification (optional alternative to regenerate `.xcodeproj`)
- `Shared/` — Compiled into both app & keyboard targets:
  - `AppConfig.swift`, `RambleModels.swift`, `DarwinNotificationBridge.swift`, `SharedStore.swift`, `GeminiRamblerClient.swift`
- `RambleBoard/` — Companion iOS app (`AVAudioEngine` 16 kHz WAV capture, background session coordinator, Action Button `AppIntents`, SwiftUI views)
- `RambleBoardKeyboard/` — Custom iOS Keyboard Extension (`UIInputViewController`, QWERTY + `123` + `#+=`, spacebar trackpad, Rambler toolbar, live waveform overlay, inline AI polish, Undo AI)
