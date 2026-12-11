# VirtualLock

**English** | [日本語](README.ja.md)

A tiny macOS app that locks your screen the moment someone touches your Mac — unless they know your secret gesture.

<img src="docs/screenshot-en.png" width="360" alt="VirtualLock main window">

## Why

Sometimes you have to step away while your Mac is doing something you want to keep visible: a long build, a render, a dashboard, a presentation. Locking the screen hides it, and leaving it unlocked is risky.

VirtualLock keeps the screen on and unlocked, but watches for input. If anyone presses a key, clicks, scrolls, or moves the mouse, the screen locks right away. When you come back, you do your secret gesture and carry on without locking.

## Features

- **One-button ON/OFF.** After you press ON, a short countdown gives you time to take your hands off.
- **Two kinds of unlock gesture.**
  - **Secret keys:** type a short alphanumeric code.
  - **Corner trace:** move the pointer to the screen corners in a set order, for example top-left → top-right → bottom-right.
- **Input is blocked while armed.** Keystrokes and clicks do not reach the app in front, so your code is never typed into your document.
- **Keeps the display awake** while armed, so whatever is on screen stays visible.
- **Practice mode** checks your gesture without locking the screen.
- **Lock history** shows when and why the screen was locked.
- **English and Japanese UI.** The app follows your macOS language setting.

## Requirements

- macOS 14 Sonoma or later
- Xcode or the Xcode Command Line Tools, to build from source

## Build and install

```sh
git clone https://github.com/sean9061/virtual-lock.git
cd virtual-lock
./build.sh            # builds build/VirtualLock.app
./build.sh install    # also copies it to /Applications
```

`build.sh` signs the app with your "Apple Development" certificate if you have one, and ad-hoc otherwise. With ad-hoc signing, macOS may ask you to grant Accessibility access again after each rebuild.

## First launch

VirtualLock needs **Accessibility** access to watch and block input.

1. Open VirtualLock and click **Allow**.
2. In **System Settings › Privacy & Security › Accessibility**, turn VirtualLock on.

## Usage

1. Choose an unlock gesture and set it up.
2. Press the big **OFF** button. It counts down (5 seconds by default), then turns **ON**.
3. Step away.
4. When you come back, do your gesture. VirtualLock turns off and your screen stays as it was.

Anything else locks the screen. This includes a wrong key, a click, a scroll, mouse movement beyond the tolerance, or not finishing the gesture within the time limit.

> Tip: try **Practice mode** first to get used to your gesture.

### Settings

| Setting | Default | Description |
| --- | --- | --- |
| Gesture type | Secret keys | Secret keys or corner trace |
| Secret keys | (none) | At least 2 letters or digits; not case-sensitive |
| Mouse tolerance | 40 px | Mouse movement allowed in secret-keys mode (for desk bumps) |
| Time limit | 6 s | Time allowed to finish the gesture after the first input |
| Countdown | 5 s | Delay between pressing ON and starting to watch |
| Keep display awake | On | Prevents display sleep while armed |
| Sound | On | Plays a sound when unlocked, or in practice mode when a lock would have happened |
| Practice mode | Off | Checks the gesture without locking the screen |

## How it works

- A session-level `CGEventTap` sees every keyboard, mouse and trackpad event while armed and drops them, so they never reach other apps.
- On a wrong input, VirtualLock stops the event tap first and then locks the screen. Even if locking fails, you can still use your Mac.
- The screen is locked with `SACLockScreenImmediate` from the private `login.framework`. This is the same action as **Lock Screen** (⌃⌘Q). If that symbol is not available, VirtualLock sends ⌃⌘Q.
- An `IOPMAssertion` keeps the display awake while armed.

## Limitations

- **Secure input:** while a password field has focus, macOS hides keystrokes from all apps, including VirtualLock. Do not arm VirtualLock while a password field is focused.
- **It does not replace a real lock.** It cannot react to someone closing the lid, pressing the power button, or forcing a restart.
- The secret code is stored as plain text in the app's preferences (`~/Library/Preferences/io.github.sean9061.VirtualLock.plist`). Do not reuse a real password.
- It uses a private macOS API, so a future macOS update could break the instant lock. The ⌃⌘Q fallback still works in that case.

## Privacy

VirtualLock makes no network connections and collects no data. Settings and the lock history stay on your Mac. The lock history is kept only in memory.

## License

[MIT](LICENSE)
