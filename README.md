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

## Features

- **Any two languages.** Pick them from the menu bar (`EN⇄HE`), from the keyboards you have
  added in System Settings › Keyboard › Input Sources.
- **Works everywhere**, including Terminal, SSH sessions, and terminal apps such as Claude Code:
  it deletes what you just typed and types the fix, so it doesn't need to select anything.
- **Older text:** select it and press the shortcut.
- **Automatic direction.** It detects which language the text was typed in.
- **Your shortcut, your choice.** ⌥⌘R by default; pick **Change Shortcut…** in the menu and
  press any combination you like (with ⌘, ⌃ or ⌥, or a function key F1–F20 on its own).
- Universal app (Apple Silicon + Intel), macOS 13 or later. No network access, no tracking.

## Install

1. Download **`LayoutSwap.dmg`** from the [latest release](../../releases/latest).
2. Open it and drag **LayoutSwap** into **Applications**.
3. Open LayoutSwap. macOS will say it can't verify the developer (the app isn't notarized).
   Click **Done**, then go to **System Settings › Privacy & Security**, scroll down, click
   **Open Anyway** next to LayoutSwap, and confirm.
4. Allow **Accessibility** access when asked
   (System Settings › Privacy & Security › Accessibility › LayoutSwap). LayoutSwap needs it to
   read the keys you type and re-type the text. After updating LayoutSwap, macOS asks for this
   permission again (the app is not signed with an Apple Developer ID).
5. Click the `⇄` icon in the menu bar and choose your two languages.

> The examples use the default shortcut, ⌥⌘R. To use another one, choose **Change Shortcut…**
> in the menu and press the combination you want. The shortcut is reserved for LayoutSwap
> while it runs, so pick one your other apps don't need.

> **Can't see the icon?** A full menu bar hides icons behind the camera notch, and menu bar
> organizers (Bartender, Ice, Hidden Bar…) put new icons in their hidden section. Open
> LayoutSwap again from Applications or Spotlight and its menu appears next to your pointer.

## How it works

- **Right after typing:** LayoutSwap remembers the keys typed since your last click, Enter,
  arrow key or shortcut. On the shortcut it sends Backspace for each of them and types the converted text.
- **Nothing typed recently:** it copies the selection (or the line up to the cursor), converts
  it, pastes it back, and restores your clipboard.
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

Everything is in one file, [`main.swift`](main.swift). Logs (events only, never text)
go to `~/Library/Logs/LayoutSwap.log`.

## License

[MIT](LICENSE)
