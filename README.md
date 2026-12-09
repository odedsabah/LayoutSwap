# LayoutSwap

**Typed a whole sentence with the wrong keyboard language? Press one shortcut.**

LayoutSwap is a tiny macOS menu-bar app that fixes text typed with the wrong keyboard layout,
for **any pair of languages** — English ⇄ Hebrew, English ⇄ Russian, Arabic, Greek, Ukrainian,
Russian ⇄ Hebrew, and every other keyboard layout macOS has.

```
akuo nv bang      ⌥⌘R →   שלום מה נשמע
ghbdtn rfr ltkf   ⌥⌘R →   привет как дела
```

It re-types the text as if the right keyboard had been active, then switches your keyboard
so you can keep typing. Press the shortcut again to undo.

A second shortcut **translates** between your two languages. Text in a field you can type in
is replaced by its translation; text you can only read (a web page, a PDF, a message) shows its
translation in a small black island that grows out of the Mac's camera notch.

```
בוקר טוב, מה שלומך?   ⌥⌘T →   Good morning, how are you?
```

## Features

- **Any two languages.** Pick them in Settings or from the menu bar (`EN⇄HE`), from the
  keyboards you have added in System Settings › Keyboard › Input Sources.
- **Works everywhere**, including Terminal, SSH sessions, and terminal apps such as Claude Code:
  it deletes what you just typed and types the fix, so it doesn't need to select anything.
- **Only the wrong words.** Each word is checked with the macOS spelling dictionaries, so in
  `שלום tbh vukl` only `tbh vukl` is fixed (→ `שלום אני הולך`), and text that is already
  correct is left alone. Works across several lines in regular text fields.
- **Older text:** select it and press the shortcut (the whole selection is converted).
- **Automatic direction.** It detects which language the text was typed in.
- **Translate anywhere** with your own AI provider: Google Gemini, Anthropic Claude, OpenAI,
  or any OpenAI-compatible service (OpenRouter, Groq, Together, DeepSeek, Mistral, local Ollama).
  You bring the API key and choose the model; fast models are recommended in the settings.
- **Translate in place.** With the cursor in a text field and nothing selected, Translate
  replaces what you wrote there, even if you wrote it an hour ago.
- **Dictate.** Hold ⌃⌥D and speak in either of your two languages; let go, and what you said
  is written in the other one, where your cursor is. LayoutSwap works out by itself which of
  the two you spoke. (Or tap the shortcut, speak, and tap again.)
- **The island.** While LayoutSwap works, a thinking orb appears in the notch (or just under the
  menu bar on screens without one). Translations of read-only text and any problem show up
  there too, never in a window that takes the keyboard away from the app you are in.
- **Your shortcuts, your choice.** Convert is ⌥⌘R, Translate is ⌥⌘T and Dictate is ⌃⌥D by default; in
  **Settings › Shortcuts** click one and press any combination you like (with ⌘, ⌃ or ⌥, or a
  function key F1–F20 on its own).
- **Updates itself.** Once a day it asks GitHub for the newest version number; **Update**
  downloads the new version, checks that it was signed by the same developer, and restarts.
- Universal app (Apple Silicon + Intel), macOS 13 or later. No tracking. Converting never uses
  the network; translating sends only the text you translate, only to the provider you chose.
  Dictation is recognized by macOS itself — on your Mac for the languages it has on the device
  (Settings › General says which, and how to get the others), otherwise by Apple — and only the recognized words go to
  your provider. LayoutSwap keeps no recording.

## Install

**With Homebrew**

```bash
brew tap odedsabah/layoutswap https://github.com/odedsabah/LayoutSwap
brew install --cask layoutswap
```

**Or by hand**

1. Download **`LayoutSwap.dmg`** from the [latest release](../../releases/latest).
2. Open it and drag **LayoutSwap** into **Applications**.

**Then, either way**

3. Open LayoutSwap. macOS will say it can't verify the developer (the app isn't notarized).
   Click **Done**, then go to **System Settings › Privacy & Security**, scroll down, click
   **Open Anyway** next to LayoutSwap, and confirm.
4. Allow **Accessibility** access when asked
   (System Settings › Privacy & Security › Accessibility › LayoutSwap). LayoutSwap needs it to
   read the keys you type and re-type the text. Updating from 1.1 or earlier asks for this
   once more; from 1.2 on, updates keep the permission.
5. The welcome window shows your two languages; **Change…** picks others.

Opening LayoutSwap from Applications or Spotlight opens its **Settings** window.

## Updates

LayoutSwap checks for a new version once a day (turn this off in **Settings › About**). The
check asks GitHub for the latest version number and sends nothing about you or your text. When
there is one, **Update** installs it and restarts the app; the download is only accepted if it
carries the same signature as the copy you are running. With Homebrew,
`brew upgrade --cask layoutswap` does the same. After an update macOS may ask once for your
Mac password before LayoutSwap can read its saved API key: choose **Always Allow**.

## Translation

1. Open **Settings › Translation**.
2. Pick a provider, follow **Get a key** to create an API key on the provider's site, paste it
   and click **Save**. **Test** translates two words to check that it works.
3. Pick a model. Recommended fast models:

   | Provider | Fast (recommended) | Smarter, slower |
   |---|---|---|
   | Google Gemini | `gemini-4-hydrogen`, `gemini-3.5-flash-lite` | `gemini-4-neon`, `gemini-4-carbon` |
   | Anthropic Claude | `claude-haiku-5-5` | `claude-sonnet-5-5`, `claude-opus-5-5` |
   | OpenAI | `gpt-6-luna`, `gpt-6.1-terra` | `gpt-6.2-sol` |
   | Other (OpenAI-compatible) | type the service's address and model name | |

   You can type any other model name too.
4. Press ⌥⌘T:
   - **right after typing** — what you typed (since your last click, including earlier lines
     and text you fixed with Convert) is replaced by its translation, and the keyboard switches
     to the language of the result;
   - **in a text field** — the text is replaced by its translation: what you selected there,
     or with nothing selected the text before the cursor (the whole field if it is short, up
     to 1,200 characters, otherwise the paragraph the cursor is in). ⌘Z brings the original
     back. Password fields are never read;
   - **text you can only read** (a web page, a PDF, a message, Terminal output) — select it and
     the island shows the translation, with **Copy** (and **Replace**, where the app lets you
     type at that spot). Esc or a click elsewhere closes it.

   Text in your first language becomes your second, and the other way round.

Your key is stored in the macOS Keychain and usage is billed by the provider to your key. If
macOS asks for your Mac password so LayoutSwap can read the key, choose **Always Allow**.

> The examples use the default shortcuts, ⌥⌘R and ⌥⌘T. To use others, open **Settings ›
> Shortcuts**, click one and press the combination you want. The shortcuts are reserved for
> LayoutSwap while it runs, so pick ones your other apps don't need.

> **Can't see the icon?** A full menu bar hides icons behind the camera notch, and menu bar
> organizers (Bartender, Ice, Hidden Bar…) put new icons in their hidden section. Open
> LayoutSwap again from Applications or Spotlight and its Settings window opens.

## How it works

- **Right after typing:** LayoutSwap remembers the keys typed since your last click, arrow key
  or app switch (in terminals: since the last Enter). On the shortcut it checks each word with
  the macOS spelling dictionaries, sends Backspace for the part that changes and types the fix.
  Earlier lines are only touched after the app confirms (through Accessibility) that they are
  still in the field — in a chat, Enter may already have sent them. Press the shortcut again
  right away to undo. If every word is already correct it just beeps; select the text to force it.
- **Translate:** it sends that text to your provider and asks for the translation only
  (between `<translation>` tags), then replaces the text the
  same way. If you click elsewhere or keep typing while it waits, nothing is replaced.
- **Translate, nothing typed recently:** it reads the focused text field through Accessibility,
  selects exactly the text it read, and writes the translation over it (one ⌘Z undoes it). In
  web pages and Electron apps it pastes instead, then checks that the field really changed; if
  not, the translation is shown in the island with **Copy**.
- **Dictate:** the microphone is on only between pressing the shortcut and letting go (two
  minutes at most; Esc cancels). macOS's speech recognizer listens in the language you spoke
  last (the first time: your keyboard's) and shows the words in the island as they come. macOS
  runs one recognizer at a time, so when you stop, the first seconds of the recording are
  played to the recognizer of your other language; each says how sure it was of its words, and
  the surer one is the language you spoke (if that is the second one, it hears the whole
  recording). The words are translated like any other text and pasted, as one line, into the
  text field that has the cursor. With no text field in focus — or if you switched apps
  meanwhile — the translation is shown in the island with **Copy** and **Paste**. Password
  fields are never written to. macOS asks once for the microphone and for speech recognition.
- **Nothing typed recently:** it copies the selection (or the line up to the cursor), converts
  it, pastes it back, and restores your clipboard.
- **Languages without a macOS spelling dictionary** are converted as a whole, as before.
- The character mapping is read from your installed keyboard layouts (`UCKeyTranslate`), so it
  matches your exact layouts, e.g. *Hebrew* vs *Hebrew – PC*, *Russian* vs *Russian – PC*.

## Limitations

- Chinese, Japanese and Korean input methods aren't keyboard layouts, so they aren't supported.
- With two Latin layouts (e.g. English ⇄ French AZERTY), the letters are the same in both, so
  LayoutSwap assumes the text was typed with the keyboard that is active right now.

## Build from source

You need the Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh install   # build and install to ~/Applications, then launch
./build.sh dmg       # build dist/LayoutSwap.dmg and dist/LayoutSwap.zip
```

The code is plain Swift, AppKit and SwiftUI with no dependencies:
[`main.swift`](main.swift) (conversion, translation, menu), [`FieldText.swift`](FieldText.swift)
(reading and replacing text in a field), [`Island.swift`](Island.swift) (the notch island),
[`Orb.swift`](Orb.swift) (the thinking orb), [`SettingsUI.swift`](SettingsUI.swift) (Settings and
Welcome windows) and [`Updater.swift`](Updater.swift). The app draws its own icon. Logs (events
only, never text) go to `~/Library/Logs/LayoutSwap.log`.

`./build.sh dmg` also writes the new version and checksum into
[`Casks/layoutswap.rb`](Casks/layoutswap.rb), the Homebrew cask.

## Credits

The thinking orb is a Swift port of [thinking-orbs](https://www.npmjs.com/package/thinking-orbs)
by Jakub Antalik (MIT). The notch island was inspired by [Waft](https://github.com/okoflow/waft).
See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## License

[MIT](LICENSE)
