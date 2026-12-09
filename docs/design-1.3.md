# LayoutSwap 1.3 — notch island, thinking orb, redesigned app

The direction was approved by the owner in chat on 2026-12-08 ("yes, everything together").
Details he has not seen yet are marked **(builder's call)**.

## Why

The 1.2 translate UI is a small spinner square and a popover next to the pointer, and every
other screen is an `NSAlert` with controls squeezed in. It works, but it does not look or
move like macOS. The owner wants the app to feel native and "cool": the status of a
translation should live in the notch, with the thinking-orb animation he already uses.

Second, Translate only replaced text in place when LayoutSwap had recorded the keystrokes.
After a click, an arrow key or an app switch it remembered nothing and fell back to
"select something first". The owner wants: cursor in a text field, nothing selected, press
the shortcut, the text is replaced by its translation.

## Goals

1. A notch "island": a black shape that grows out of the camera notch with a spring, shows
   what LayoutSwap is doing, and shrinks back. On a screen without a notch the same island
   floats under the menu bar.
2. The thinking orb (a Swift port of `thinking-orbs` 0.3.2, MIT, by Jakub Antalik) as the
   activity indicator everywhere: island, settings, welcome screen.
3. Translate replaces the text in the focused field when nothing is selected and nothing
   was recorded: the whole field up to the cursor, or only the current paragraph when the
   field is a long document.
4. One Settings window in the System Settings style (sidebar: General, Shortcuts,
   Translation, About) replaces the alerts; shortcuts are recorded inline.
5. A dark welcome window with the large orb and three steps (Accessibility, languages,
   API key) replaces the welcome alert.
6. A short, tidy menu bar menu with SF Symbols.
7. Errors appear in the island, with an "Open Settings" button when settings can fix them.

## Non-goals

- No change to how Convert decides what to fix, or to the translation requests.
- No new provider, no streaming.
- No full Hebrew localization. Only the island's few status words follow the system
  language (English or Hebrew).

## Anti-goals

- The island must never take keyboard focus away from the app the user is typing in.
- No web view, no JavaScript runtime, no new dependency: everything is native Swift.
- No code copied from Waft (GPL-3.0). The island is written from scratch.

## Approaches considered

- **A. Native SwiftUI + AppKit panel (chosen).** Island and orb drawn with SwiftUI
  (`Canvas`, springs) inside a borderless non-activating `NSPanel` at status-bar level.
  Settings use `NavigationSplitView` + grouped `Form`, which is the System Settings look
  for free. Small binary, matches the OS, macOS 13+.
- **B. WKWebView running the original JavaScript orb.** Pixel-identical orb with no port,
  but a web view in the notch costs memory, starts slowly, and cannot be themed like the
  rest of the app.
- **C. Pure AppKit + Core Animation.** No SwiftUI. Springs, blur transitions and the
  settings layout would all be hand-built; several times the code for the same result.

## Design

### Orb (`Orb.swift`)
Port of the nine thinking-orbs frame functions (orbits, globe, rubik, wave, web, braid,
ribbon, ring, morph) with their per-size tuning (64 / 32 / 20) to Swift. `OrbView` draws one
state; `OrbCycleView` shuffles through all nine with the library's crossfade (opacity,
scale, blur). Reduced Motion draws a single still frame.

### Island (`Island.swift`)
`IslandController` owns the panel and an observable model. Contents:

| Content | Shape | Shown when |
|---|---|---|
| working(stage, label) | drops below the notch: orb + label | reading the text, waiting for the model |
| done(label) | one row across the notch: green ✓ … label | text was replaced; closes after ~1.2 s |
| result(header, text) | drops down: header, translation, Copy / Replace / Close | selected text that was not replaced |
| message(text, action?) | drops down: ⚠︎ text and an optional button | errors, hints |

Stage → orb: reading = `listening`, translating = `composing` and, after 2 s, a shuffle of
the other shapes; converting never shows the island (it is instant).
While a result is shown the panel never becomes key, so the user keeps typing in their app.
Esc closes it (taken in the existing event tap); a click outside closes it; every other key
goes to the app untouched. Copy and Replace are buttons only — Return is never intercepted.

### Translate without a selection (in `main.swift`)
Order when the shortcut is pressed: recorded keystrokes (as before) → selection (island
result) → focused field.

The field path never counts Backspaces: text that LayoutSwap did not record may hold
mentions, emoji or attachments, so a character count is not safe. Instead it **selects the
exact text, checks the selection, and pastes over it**:

1. The focused element must have a text role (text field, text area, combo box, search
   field). Password fields (`AXSecureTextField`) and anything else are refused. Terminals
   are never touched.
2. Read value + cursor through Accessibility. Scope **(builder's call)**: fields up to
   1,200 characters are taken whole up to the cursor; longer ones only from the start of
   the current paragraph; more than 4,000 characters is refused. Text containing an
   attachment character (U+FFFC) is never replaced.
3. Set the selected range to that text and read the selection back; it must equal the text.
4. If Accessibility cannot read the field (but the role is a text role): select back with
   ⌘⇧↑ and copy. Over 1,200 characters: collapse, select the paragraph (⌥⇧↑), copy again.
   Still over the cap: collapse and stop. Nothing over the cap is sent to the provider.
5. After the answer arrives: same app in front and the selection still equals the text →
   paste the sanitized translation over it. Otherwise nothing is pasted, the selection is
   collapsed, and the island shows the translation with Copy.

### Settings, welcome, menu (`SettingsUI.swift`)
As in the goals. **(builder's calls)** Settings save immediately (no Save button), like
System Settings; the API key has its own Save / Remove; a "Test" button translates one word
and shows the result. The settings screens only ask the Keychain whether a key exists, never
read it. ⌘V/⌘C/⌘X/⌘A/⌘Z work by key position, so pasting a key works under a Hebrew layout.

## Build order

1. Field path, with the 1.2 popup still in place; test in TextEdit and a Chrome text area.
2. Orb port; compare all nine shapes with the original.
3. Island; replace the popup, the spinner and the error alert.
4. Settings window, welcome window, menu.
5. README, credits (thinking-orbs MIT notice), version 1.3.

## Left to the builder

Exact sizes, spring parameters, copy, and which orb shape sits on which settings page.

## As built — what changed after this plan was written

Asked for by the user while it was being built:

- **App icon.** A dark rounded square with the ring orb around two swap arrows (⇄). The app
  draws it itself (`LayoutSwap --icon DIR`, called by `build.sh`), so it uses the same orb code.
  `make_icon.swift` is gone.
- **Updates** (`Updater.swift`). Once a day (and on "Check Now") the app asks
  `api.github.com/repos/odedsabah/LayoutSwap/releases/latest` for the newest version. A newer
  one is announced once in the island and shown in the menu and in Settings › About.
  "Update" downloads the release's zip, and replaces the running app only if the download
  (1) is signed and meets the running copy's own designated requirement (same bundle id, same
  signing certificate), (2) passes strict validation of every file, and (3) has a higher
  version. A copy signed ad hoc, a non-writable or translocated bundle, a release without a
  zip, or any failed check opens the release page instead; nothing is replaced. There is no
  switch that skips the checks. The automatic check can be turned off.
- **Homebrew** (`Casks/layoutswap.rb`). The repository is its own tap:
  `brew tap odedsabah/layoutswap https://github.com/odedsabah/LayoutSwap`, then
  `brew install --cask layoutswap`. `./build.sh dmg` writes the version and the zip's checksum
  into the cask. Homebrew (7.x) quarantines the download and the app is not notarized, so the
  first launch needs "Open Anyway"; the cask says so.
- **Orb.** Faster (1.6×, a new figure every 1.5 s) and each appearance starts on a random
  figure; all nine come up before one repeats.
- **Opening the app** (Finder, Spotlight, the Dock) opens the Settings window, not the menu —
  whether or not it was already running. Only a start at login, a restart after an update and
  `./build.sh install` stay silent (`--quiet`, or the launch event marked as a login item).
- **English only.** The interface has no Hebrew wording.

Decided during the build:

- **Writing the translation into a field.** In a native text view the translation is written
  straight over the selected range through Accessibility (`kAXSelectedTextAttribute`), then read
  back: no clipboard, no key presses, one ⌘Z undoes it. Inside web content (any `AXWebArea`
  ancestor: browsers, Electron apps) that write is not reliable, so the app pastes, then checks
  that the field's value changed; if it did not, the cursor is put back and the translation is
  shown in the island with Copy.
- **Selected text in a field you can type in is replaced, not shown.** The user's rule is: text
  in a text field is replaced with its translation; text that can only be read is shown in the
  island. So a selection inside an editable field is replaced in place, after checking that it
  is still exactly what is selected (read through Accessibility, or by copy where the app only
  gives it that way). ⌘Z brings the original back. A selection anywhere else goes to the island.
- **Fields that take no selection through Accessibility.** Some web editors report their text
  and cursor but ignore a selection set from outside. When that happens (and the field itself is
  unchanged), the same text is selected with the keyboard (⇧⌘↑, as for a field that cannot be
  read at all), copied, compared with what was translated, and pasted over only if it matches;
  otherwise the cursor goes back and the translation is shown in the island.
- **Closing the last window gives the focus back** to the app that was in front before it
  opened, instead of hiding LayoutSwap.
- **Windows are not modal.** Settings and Welcome are ordinary windows; shortcuts keep working
  while they are open. Recording a shortcut stops on Esc, on a valid combination, when the
  window closes or loses focus, when another pane is chosen and when the app is no longer in
  front: a recording left on would switch both shortcuts off.
- **Keychain.** The settings screens only ask whether a key exists. Reading it (a translation,
  or the Test button) happens off the main thread, because after an update macOS may show a
  password prompt for it. That prompt cannot be avoided without an Apple Developer ID: macOS
  ties a saved key to the exact build of a self-signed app.
- **Test hooks are not in the released app.** Signals that act like the two shortcuts, a canned
  translation, a background target app and island snapshots exist only in a test build
  (`./build.sh test`, which compiles with `DEBUG` and is neither installed nor packaged). They
  let a test act on another app without a key press, so in a shared build any program could
  borrow LayoutSwap's Accessibility permission through them; `build.sh` refuses to continue if
  it finds them in a release binary. The same goes for two command-line modes: `--translate`
  (it would translate for any caller with the user's saved key) and `--install-update`.
  Still in every build: the previews (`--orb-sheet`, `--island-sheet`, `--window-shots`,
  `--icon-choices`, `--icon`), `--convert`, `--layouts`, `--check-update` and `--verify-update`.

### 1.3.1

- **A selection next to an empty field.** The terminal pane of an editor (VS Code and other
  apps built on xterm.js) keeps keyboard focus in a hidden, empty text field, while the text
  the user selects is drawn outside it. Translate used to stop at "nothing before the cursor".
  Now, when the focused field has nothing before the cursor, it looks for a selection by
  copying, and shows the translation in the island with Copy only: the selection is not in
  the field, so there is nothing to replace.
- **The answer comes between tags, not as JSON.** The text is sent between `<text>` tags and
  the model answers `<translation>…</translation>`. With JSON output a model that forgot to
  escape a quote (מנכ"ל, `"name": value`) ended the JSON text there and the rest of the
  translation was silently lost. An answer without the tags is not a translation (the model
  answered the text instead): it is asked for once more and then reported as an error, never
  typed into a field.
- **The instructions say more plainly what to translate.** A notice that mentions a setting or
  a file name was often given back untranslated because it looked like code.
- **The log is written under a lock.** Lines from two threads could overwrite each other.

### 1.3.2

- **The island stuttered after Settings had been opened once.** A closed or minimized window
  keeps its SwiftUI views, and the orb in it went on asking to be drawn. With no surface to
  draw into, SwiftUI waited on the main thread for one, frame after frame: the island's own
  animation fell to about 22 frames a second and the app used a few percent of a processor
  while idle, until it was quit. Two changes: a window that closes is let go of (opening it
  again builds a new one, at the place the old one was), and an orb in a window that cannot
  be seen stands still (the window's occlusion state pauses its timeline).
- **The log says how the orb ran.** After each run: frames drawn, the longest gap between two
  frames, and the longest the main thread was held up. `--island-demo SECONDS` shows the
  working island and prints the same line; with `--closed-settings` (and `--minimize`,
  `--keep-open`, `--reopen`, `--pane NAME`) or `--closed-welcome` it first opens and closes
  that window, which is how the stutter was reproduced.

### 1.4 — Dictate

Speak instead of typing: hold a shortcut, say something in one of the two languages, and the
translation into the other one is written where the cursor is.

- **Which language was spoken** is decided by the recognizers themselves. The plan was to run
  both languages on the microphone at once; tried on recordings, macOS serves only one
  on-device recognizer at a time (the other reports "No speech detected"). So the likelier
  language — the one spoken last time, else the keyboard's — listens live, the sound is kept in
  memory, and after the key is let go the first six seconds are played to the other language.
  Each final answer carries a confidence per word; the higher average wins. Within 0.1 of each
  other (a Hebrew sentence full of English terms), a language with its own alphabet wins if its
  recognizer wrote at least 70% in that alphabet; otherwise the live language keeps it. If the
  second language wins and the recording is longer than six seconds, it hears all of it.
  On 21 synthesized recordings (one word to 20 seconds, Hebrew, English, mixed, with pauses and
  with silence first), in both
  orders, the right language was picked every time speech was recognized at all; the second
  pass answered within 0.1–2.6 s. With a real voice it is less sure: in two of the first eight
  dictations the Hebrew recognizer reported "No speech detected" (also when played the
  recording again) and English won with one to three words at 0.24–0.30. Whether those were
  wrong picks or not is not known — the log records each language's word count and confidence
  and the pick, never the words. So when every other language heard nothing and the winner's
  confidence is under 0.4, the translation is shown in the island with Paste instead of being
  typed into what the user is writing, and the language is not remembered as the last spoken.
- **Pauses.** After a silence of a second or two the on-device recognizer closes the sentence
  (a result that carries `speechRecognitionMetadata`, and the only kind before the final one
  that carries confidences) and starts its transcript again from nothing. Keeping only the
  latest transcript lost everything said before a pause, so closed sentences are collected and
  their confidences averaged together. For the same reason the six-second sample for the other
  language starts where the sound first rises above room noise, not at the start of the
  recording — otherwise someone who taps, thinks, and then speaks gives it six seconds of silence.
  The microphone stays on for a quarter of a second after the key comes up, for the last syllable.
- **Engine:** `SFSpeechRecognizer`, forced on-device wherever the Mac supports the language
  there (`requiresOnDeviceRecognition`); other languages go to Apple. Settings › General
  lists the two chosen languages with where each is recognized; one that goes through Apple
  has a button to System Settings › Keyboard, where macOS downloads a language added to
  Dictation (an app cannot start that download on macOS 15; the newer speech API of macOS 26
  is left for later; no speech model of our own is bundled — the user ruled that out). When a
  recognizer fails outright rather than hearing silence, the island says so and offers the
  same button. None of this was tried with a language that is not on this Mac.
  No recording is written to disk.
- **The key:** matched with its modifiers on the way down, by key code alone on the way up and
  for repeats, because ⌃ or ⌥ is often let go first. Held 0.4 s or more: letting go ends the
  dictation. A shorter tap leaves it listening until the next press. Esc cancels; two minutes
  is the cap, so a lost key-up cannot leave the microphone on. The first use only asks macOS
  for access and says "Ready" — it does not start listening after the key was let go.
- **Where the words go:** the same rule as Translate. A text field (or a terminal) in the app
  that was in front when the key was let go: pasted, always as one line. Anything else, or
  another app in front by then: the island, with Copy and Paste. A password field: Copy only.
- **The island** has a `listening` state of fixed width: the figure reads the microphone level
  once per frame and the words are a published string, so neither re-springs the shape. The
  figure is a dotted equalizer in the orb's style (three were drawn — `--listen-sheet` — and
  the bars were chosen). `--island-demo N --listening` shows it with a made-up voice.
- **Test-only:** `--speech-test FOLDER --out FILE --languages he,en` runs recordings through
  the same recognition path; it exists only in test builds (`build.sh` refuses a release that
  contains it), so no other program can borrow LayoutSwap's speech permission from the
  command line.
- **Writing into Slack, Claude and other Electron apps.** The first dictations were translated
  and then never arrived in Claude's and Slack's message boxes: a ⌘V pressed by LayoutSwap did
  nothing there (the same was already known for ⌘C in Slack). Dictated text is therefore typed, as Convert types (up to 400 characters;
  longer text is pasted). Translate had the same weakness wherever it pasted — its log shows
  "the paste did not reach the field" from before 1.4 — so in an Electron app (recognized by
  `Electron Framework.framework` in its bundle) it now types a single line of up to 400
  characters and sends anything else through the app's own Edit › Paste menu item; in every
  other app it pastes as before. Typing into Claude's message box was seen to work for
  dictation; the Translate and Convert side of this change, and the menu route, had not run
  once when 1.4 was released. Where the field can be read, both check that the text arrived
  and otherwise show it in the island. Typed text is seen by the app as typing, so a chat app
  may react to it (":)" becoming an emoji, "@" opening a list).
- **A selection the terminal does not know about (after 1.4).** Claude Code in its full-screen
  mode (`"tui": "fullscreen"`) takes the mouse for itself: what is selected exists inside the
  program, the terminal has nothing selected, and a ⌘C pressed in VS Code's terminal pane copies
  nothing — Translate found "nothing before the cursor" nine times in a row. Such programs copy
  the selection themselves when the mouse is let go (so do tmux and terminals set to copy on
  select). The key recorder now also sees the mouse being released: a clipboard that changes
  within 0.6 s of it is remembered as what was just selected, until the next click or key or
  until the clipboard changes again, and only for the app that was in front. Translate uses it
  when copying gives nothing. LayoutSwap's own clipboard changes are never taken for it.

