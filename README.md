# <img src="Resources/PicoBiner.svg" alt="" width="32" height="32"> PicoBiner

A macOS utility that remaps key combinations and, optionally, mouse buttons by rules from a configuration file. It runs in the user session without administrator rights, drivers or network.

- [CONTRACT.md](CONTRACT.md): requirements and behavior.
- [KEYS.md](KEYS.md): valid key names.
- [config.json](config.json): example configuration and the acceptance reference. It needs the U.S. (`com.apple.keylayout.US`) and Russian (`com.apple.keylayout.Russian`) input sources enabled; replace the application and input source identifiers with your own.

## Requirements

- macOS 15 or later, on Apple silicon or Intel.
- Apple Command Line Tools: `xcode-select --install`. Xcode and third-party packages are not needed.

## Build

```sh
scripts/build.sh
```

The result is `build/PicoBiner.app`: a universal executable (arm64 and x86_64) with a local signature without a certificate (ad-hoc) and the icon from `Resources/`. The script checks the signature and system dependencies and prints the architectures, signature, SHA-256 and size. To sign with an identity from the keychain: `scripts/build.sh "NAME"`.

## Install

```sh
scripts/picobiner.sh place
```

`place` requires the service to be disabled and first disables autostart:

- copies the app to `~/Applications/PicoBiner.app` and keeps the previous one next to it as `PicoBiner.app.prev-DATE`;
- writes the user launch agent `~/Library/LaunchAgents/io.github.pidmitrius.picobiner.plist` and keeps a differing previous one as `.prev-DATE`;
- if `~/.config/picobiner/config.json` is absent, creates it from `config.json` with mode 600 in a directory with mode 700; an existing file is neither read nor changed; refuses if the directory is a symlink.

Quit Karabiner-Elements before enabling: two interceptors at once apply the rules twice.

## Permissions

Both are required, only for `~/Applications/PicoBiner.app`:

- **Accessibility**, to replace keyboard and mouse events. In Russian macOS 27.3 this item is named «Обход защиты системы и приложений», in other versions «Универсальный доступ»;
- **Input Monitoring** (Russian: «Мониторинг ввода»), to receive these events.

A person at the Mac grants them: System Settings → Privacy & Security → Accessibility (see above) and Input Monitoring → "+" → `~/Applications/PicoBiner.app`. Without either one PicoBiner does not touch input: the service logs the reason and exits.

macOS binds permissions to the signature. After every replacement of an ad-hoc signed app, remove the old entries and grant the permissions again:

```sh
tccutil reset Accessibility io.github.pidmitrius.picobiner
tccutil reset ListenEvent io.github.pidmitrius.picobiner
```

## Check and enable

```sh
scripts/picobiner.sh check
```

It runs from a terminal and intercepts nothing. Before enabling, it must show:

- `Accessibility (AXIsProcessTrusted): yes` and `Input Monitoring (CGPreflightListenEventAccess): yes`;
- `Active event tap: available (created and closed at once)`: event interception is available;
- `Configuration …: keyboard rules N, mouse rules M, excluded apps K`: the file is accepted, with no `Configuration error` line.

```sh
scripts/picobiner.sh enable    # enable the service and autostart at login
scripts/picobiner.sh status    # state and the end of the log
```

After `enable`, `status` shows `service: running`, and the log has the configuration line and, if the rules use Caps Lock, `Caps Lock remapped to F18`.

## Operation

- **Configuration**: `~/.config/picobiner/config.json`. Changes apply on save, including when the whole file is replaced. Only a regular file owned by the current user or by root is accepted. On an error or deletion the previous rules stay in effect, and the log has the reason.
- **Log**: `~/Library/Logs/PicoBiner.log`: only start, configuration, Caps Lock, mouse devices, errors and exit. It has no key presses.
- **Caps Lock**, if the rules use it, is remapped to F18 while running through the keyboards' standard `UserKeyMapping` property, so it does not lock the case. Meanwhile a physical F18 works as Caps Lock. On stop, or after a crash at the next start, the previous mapping is restored.

## Mouse buttons

Mouse rules are optional; `config.json` has none. Without the `mouse_buttons` section PicoBiner opens no mouse devices and intercepts no mouse events, except to release a button held when the rules were removed. A rule remaps a middle or extra button (`button3` to `button32`) of one device, identified by its vendor and product IDs:

```json
"mouse_buttons": [
  { "vendor_id": 1133, "product_id": 45083, "from": "button5", "to": "button3" }
]
```

The IDs above are an example; take your device's values from System Information → USB or Bluetooth.

## Diagnostics

```sh
scripts/picobiner.sh debug 5
```

The service is paused, and for 5 seconds (at most 600) PicoBiner prints every press to this terminal: time, phase, key and code, modifiers, input source, application, the matched rule and the result. Then the service resumes; Ctrl+C ends earlier. The output goes to no files or log; password fields and excluded applications are not shown. What you type is visible on screen, so do not type secrets.

## Stop, update, rollback

```sh
scripts/picobiner.sh disable   # stop, restoring Caps Lock, and disable autostart
```

- **Update:** `scripts/build.sh`, `disable`, `place`, grant permissions again, `check`, `enable`.
- **Rollback:** `disable`, `scripts/picobiner.sh rollback` (restores the latest `PicoBiner.app.prev-DATE`), grant permissions again, `check`, `enable`.

No command deletes the configuration or the log.

## Development

```sh
scripts/test.sh                                           # Core, key dictionary, KEYS.md and config.json in Docker (swift:6.0)
scripts/karabiner-check.sh PATH/karabiner.json [CONFIG]   # compare a config with a Karabiner-Elements profile; needs jq
```

`scripts/test.sh` prints the expected `KEYS.md` on mismatch. `scripts/karabiner-check.sh` checks `config.json` by default and reports the profile's device modifications as excluded, since mouse rules are optional; pass a config with `mouse_buttons` to check the full profile.

Without installing: `open -n -W --stdout "$(tty)" --stderr "$(tty)" build/PicoBiner.app --args --check --config "$PWD/config.json"`. Options: `--check`, `--debug SECONDS`, `--config ABSOLUTE_PATH`; without options it runs as the service.

### Continuous integration

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs on pushes to `dev` and `main` and on pull requests to `main`, with read-only repository access and no secrets:

- **Linux**: `scripts/test.sh`, the Core tests in Docker.
- **macOS**: `scripts/build.sh`, a universal ad-hoc signed build; then it checks both architectures, the version, the icon and the signature, and runs the built app with `--check` on a valid and an invalid temporary configuration.

CI does not grant permissions, intercept input or install the service. Before a release, check manually on a Mac: `scripts/picobiner.sh place`, permissions, `check`, `enable`, the rules on a physical keyboard, diagnostics, `disable` and `rollback`.
