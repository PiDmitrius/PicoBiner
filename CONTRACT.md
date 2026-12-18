# PicoBiner contract

PicoBiner is a minimal macOS utility that remaps key combinations and, optionally, mouse buttons by rules from the user's configuration. This document sets the requirements; acceptance establishes compliance with them.

## Composition and environment

- Language: Swift; only the Apple SDK and Command Line Tools (`swiftc`, `codesign`). No third-party dependencies, package managers or Xcode project.
- Delivery: `PicoBiner.app` with `Info.plist` and one universal executable (arm64, x86_64; macOS 15 or later), with a fixed bundle identifier, signed locally by `codesign`: ad-hoc or with an identity chosen at build time. The build needs no network.
- One process in the user session, started at login by a user LaunchAgent; a second instance refuses to run. The service restarts after a crash. No GUI or Dock icon, no root, drivers, system or driver extensions, no network, telemetry or recording of input to files or logs; the only output of input events is diagnostics to a terminal.
- The executable contains no user rules: all rules are in the configuration.
- The service log has only status lines: start, configuration, Caps Lock, mouse devices, errors and exit. It has no input events, applications or layouts.
- If the configuration uses Caps Lock, it is remapped to F18 while running through the standard HID property `UserKeyMapping` of each keyboard, including keyboards connected later and after wake. A value that cannot be read is not overwritten; Caps Lock on that keyboard is then not remapped. The original values are kept on disk while F18 is in place. On exit, or after a crash at the next start, the original Caps Lock mapping is restored and changes made externally while running are kept; a restore error is reported, and what was not restored stays in the saved state for another attempt. A corrupt state is not overwritten: until it is removed, Caps Lock is not remapped. In a fully excluded application the mapping is removed. The Caps Lock LED is not managed. While Caps Lock is locked on, remapping is deferred until it is off.
- F18 is taken by the remapping: while it is in place, a physical F18 acts as Caps Lock, and a rule with `f18` when `caps_lock` is used is a configuration error.

## Design

- Event-driven only, no polling or periodic timers: keys and mouse buttons via `CGEventTap`, the active application, sleep and wake via `NSWorkspace` notifications, the layout via the TIS input source change notification.
- The configuration is reread on a file change event, without polling: in-place write, atomic replacement, deletion and re-creation. Held keys live until release under the previous rule.
- Matching and output use physical keys (key codes), not characters. Left and right modifiers are distinct.
- A rule declares input modifiers either as any or as exactly the given ones: an extra or missing modifier means no match; a modifier without a side allows left, right or both. Flags the system sets on the key itself (keypad, Fn on navigation keys) are not modifiers.
- An unmatched event passes unchanged. A generated event carries exactly the modifiers given in the rule and is not processed again.
- Press, autorepeat and release are consistent: the decision is made on press and holds until that key or button is released, even if focus or layout changes in between. Release releases everything the rule pressed; no keys or modifiers stay stuck.
- On sleep, wake and when the system disables the tap (timeout, user input), everything held by rules (modifiers, output keys and buttons) is released, and the tap is restored.
- Secure input (password fields, Secure Keyboard Entry) is not bypassed. If the tap is unavailable (no permission, secure input, system refusal), input goes through normally and unchanged; the utility does not block it.
- Permissions are minimal: Accessibility and Input Monitoring; without either, the active tap is not created, the service reports this and exits without touching input.
- Mouse handling exists only while there are mouse rules or a remapped button is held: without them, mouse HID devices are not opened and mouse events are not intercepted. A mouse button is remapped only for the device with the given VID and PID: a CGEvent carries no source, so on press the state of that button on the device is read through IOHIDManager.

## Configuration

Rules are set in one file, `~/.config/picobiner/config.json`.

- Minimalism: the JSON is simple and declarative, one rule is one specific operation. No scripts, commands, expressions or sequence programming in the JSON. The behavior of a new entity is implemented in Swift, and the JSON keeps a specific declaration of its use.
- A rule is an input combination, conditions and one action.
- Key names: the [KEYS.md](KEYS.md) reference, generated from the Core key table; it also lists unsupported keys with the reason.
- Actions: `key` is a key, a combination or modifiers only; `input_source` selects a layout.
- Conditions: the active application (bundle ID) is or is not in a list; the language of the current layout. A rule without conditions applies everywhere except fully excluded applications.
- A mouse button remap is an optional separate declaration (`mouse_buttons`): device (VID, PID), source and target button among the middle and extra buttons (left and right are not intercepted); it does not apply in fully excluded applications. A missing section means no mouse rules.
- Fully disabling interception is a separate declaration, a list of applications: in them all events, including Caps Lock, pass unchanged. Skipping individual combinations in an application is expressed by an active application condition on those rules.
- An event matches at most one rule; overlapping rules are a configuration error.
- Validation is strict: unknown fields, values, keys, layouts and overlaps are errors. The message names the file, the place in it and the reason.
- An error or a missing file at start means no rules apply and input goes through normally; a fixed file is applied without restart. An error or deletion on reread keeps the previous configuration in effect.
- The file is loaded at start, on reread, in diagnostics and in the check, including by an explicit path, only if it is a regular file owned by the current user or root; otherwise it is an error with the reason. The check and the read use one open file; opening does not block on a FIFO.
- Installation does not overwrite an existing user file or change its mode; the directory and file it creates get modes 700 and 600.

## Diagnostics

Brief diagnostics are required; they are off in normal mode.

- Started only manually from an interactive terminal with an explicit finite duration from 1 to 600 seconds, for example `picobiner --debug 5`. Without a duration, above the limit or not from an interactive terminal it is an error.
- When the duration expires it exits by itself, even if there were no events.
- Normal operation continues during diagnostics. Diagnostics run in the same instance with the same handler: the service is paused for that time and then resumed; there is no second interception or double remapping.
- Output goes only to that terminal: no files or system logs. Key presses are not converted to text. Secure input and fully excluded applications are not bypassed.
- For each test press: relative time, phase (down, repeat, up), physical name and key code, modifiers with sides, layout, bundle ID of the active application, the matched rule and the result of the transformation, or a pass.

## Installation

- The build is one Command Line Tools script; it checks the signature, architectures and system dependencies of the result.
- Placement: the bundle in `~/Applications`, a user LaunchAgent, the configuration only if it is absent; the previous bundle and a differing LaunchAgent are kept next to them. Placement does not enable the service.
- Enabling is a separate step after granting permissions; disabling stops the service, restoring Caps Lock, and removes autostart; rollback restores the previous bundle. User data is not deleted.

## Reference rules

The configuration expressing these rules is the acceptance reference. Below, "Option", "Shift", "Command", "Ctrl" without a side are the left ones. The EN or RU layout is the current input source.

### Windows App (`com.microsoft.rdc.macos`)

| Input | Output |
|---|---|
| Caps Lock | Option + Shift |

The other rules do not apply in this application.

### All applications except Windows App

| Input | Output |
|---|---|
| Caps Lock in EN (any modifiers) | select Russian |
| Caps Lock in RU (any modifiers) | select U.S. |
| Home | Command + ← |
| End | Command + → |
| Shift + End | Shift + Command + → |
| Page Up | Option + Page Up |
| Page Down | Option + Page Down |
| Ctrl + C, V, S, F, H, Z, A, X | Command + the same letter |
| Ctrl + Y | Command + Shift + Z |
| left or right Shift + Delete (forward delete) | Command + X |
| left or right Shift + Insert (Help, code 114) | Command + V |

Caps Lock does not lock the case, including on repeated presses.

In Terminal (`com.apple.Terminal`) and iTerm2 (`com.googlecode.iterm2`) Ctrl + C, Ctrl + Z, Ctrl + X and Shift + Delete pass unchanged; the other rules apply.

### EN layout

`grave_accent_and_tilde` is unchanged.

### RU layout

| Input | Output |
|---|---|
| `slash` | right Shift + 7 |
| right Shift + `slash` | right Shift + 6 |
| right Shift + 7 | right Shift + `slash` |
| `grave_accent_and_tilde` | `non_us_pound` |
| left or right Shift + 3 | Option + 3 |

### Mouse

The reference configuration has no mouse rules. The optional mouse support is accepted on separate test data: on a device with the given VID and PID, one button is replaced by another on press, drag and release; on other devices it is unchanged.

## Acceptance

- Automated tests of the reference configuration: every rule, no match on an extra or missing modifier, Caps Lock with modifiers and repeated presses, exclusions by application and layout.
- Mouse automated tests on separate data: a missing, empty and invalid `mouse_buttons` section; a button of the given device and of another device; adding and removing mouse rules on reread while a button is held.
- Configuration: an error in each validation class with a clear message; on a start error, normal input; on an error or deletion on reread, the previous rules; applying a fixed, atomically replaced and re-created file without restart, including after fixing the owner with the same bytes; refusal for another owner, a directory and a FIFO; a held key does not get stuck on reread.
- Dictionary: every key of the Apple SDK kVK table is named or listed as unsupported; the reference matches the table.
- Diagnostics: start only from an interactive terminal with a finite duration, an error without it; exit without events; rules apply without double remapping; the full content of the line per press; nothing outside the terminal; secure input and excluded applications are not visible; off in normal mode.
- Physical keyboard: every rule in EN and RU, fast typing, autorepeat, changing focus and layout while holding.
- Windows App over RDP, Terminal, iTerm2, games, secure input.
- Caps Lock: switching without locking the case and LED; restoring `UserKeyMapping` after exit and after a crash at the next start; mapping a keyboard connected while running; deferred mapping while Caps Lock is locked on.
- Service: a second instance refuses; without permissions, normal input; disabling and rollback restore the original state.
- Mouse with a configured rule: the remapped button of the given device works as the target button on press and drag, another mouse is unchanged; without mouse rules, no mouse devices are opened.
- Sleep and wake, logging in again, reboot: autostart, rules working, nothing stuck.
- Permissions: the actually required minimum; behavior without a permission is normal input.
- Dependencies: the executable links only to system libraries and frameworks.
- Bundle size, CPU and memory at rest and while typing are measured and stated in the report; at rest the process does not wake up.
