# mac-unlock

[简体中文](README.zh-CN.md)

A native, on-demand helper for unlocking your own ordinary Mac lock screen, providing JSON receipts for local automation.

Runs only inside an already logged-in, verified console session. Does not include Bluetooth, network listeners, daemons, or scheduled tasks. Does not support waking a sleeping computer, FileVault, initial login, or logged-out sessions. Display wake is opt-in per call (`--wake-display`).

## Build and install

Requires macOS and Swift from Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/Juns-g/mac-unlock.git
cd mac-unlock
sh build.sh
sh test.sh
sh install.sh
```

Installs `MacUnlock.app` to `~/Applications` and `mac-unlock` to `~/.local/bin`. Add `~/.local/bin` to your PATH or call it directly. The installer refuses to overwrite existing files. Build and test scripts accept an optional output directory.

- `sh install.sh --upgrade [App]` moves the installed App to `~/Applications/.MacUnlock.app.bak-<timestamp>` and replaces App and CLI, but only if the new App's designated requirement equals the installed one (ad-hoc builds never match; use stable signing).
- `sh install.sh --cli-only` updates only `~/.local/bin/mac-unlock`.

The CLI launches the App via LaunchServices. Executing the binary directly from an agent host may cause macOS to attribute permissions to that host instead of the App. `--app /path/MacUnlock.app` is reserved for **read-only** build validation.

## One-time local setup

1. In System Settings → Privacy & Security, grant **MacUnlock.app** Accessibility and event-posting access (category names vary by macOS version). The tool inspects permissions without prompting.
2. While your session is unlocked, double-click the installed App or run `mac-unlock setup --local-user`. Enter your login password into the local masked prompt.

The password is stored exclusively in this tool's dedicated, non-synchronizing generic Keychain item, accessible only to the installed executable. Passwords are never accepted via arguments, environment variables, pipes, clipboards, or plaintext files. Agents must never run setup or launch the App without arguments.

Builds default to an ad-hoc signature and the identifier `com.example.MacUnlock`. An ad-hoc rebuild alters the code signature: re-authorize the App in System Settings, and rerun local setup if Keychain access is refused. Keep the install path fixed.

Stable signing keeps TCC and Keychain ACLs across rebuilds:

```sh
MAC_UNLOCK_SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
MAC_UNLOCK_BUNDLE_ID=com.example.MacUnlock sh build.sh   # bundle id optional
sh install.sh --upgrade
```

The Keychain service is `<bundle id>.password`. If you change `MAC_UNLOCK_BUNDLE_ID`, export the same value when running `install.sh` and `mac-unlock`, then rerun setup. Signing uses `--timestamp=none` (no network).

## Usage

```sh
mac-unlock status
mac-unlock preflight --clear-first
mac-unlock unlock --dry-run --clear-first
# Run only with explicit user authorization for this machine action and field clearing:
mac-unlock unlock --authorize --clear-first
# Fully automated remote unlock (SSH): wake, reveal the password field, one submission:
mac-unlock unlock --authorize --wake-display --prepare-field --clear-first --wait-desktop
```

`status`, `preflight`, and `--dry-run` never read credentials; their only possible output event is the single Return keystroke of `--prepare-field` (never typing or submitting a password). An `already_unlocked` receipt is a no-op and does not verify that permissions or credentials are ready. Invoking the CLI without arguments displays help; `mac-unlock --help` documents all commands, including explicitly authorized relocking.

By default, unlock requires a verified empty password field; if macOS hides the character count, the operation blocks. When explicitly authorized, `--clear-first` dispatches Command-A/Delete to the verified field before a single password submission. Target and credential guards run first; credential read failure aborts immediately without clearing. Receipts record observed empty-field evidence without claiming independent verification of clearing.

Exit codes: `0` confirmed result or no-op; `2` blocked; `3` input attempted or completion unknown; `64` invalid arguments. Failures or receipt timeouts must not trigger automatic retries.

Flags after the command may appear in any order; unknown or duplicate flags are rejected (exit 64).

### Display readiness and wake

A focused, enabled secure field can stay accessible while the lock-screen password view is hidden (display asleep). Input then fails (`View is hidden`). Every receipt therefore reports `displayAsleep` (any online display asleep, or none online) and `lockUIVisible` (an on-screen window of the verified `loginwindow`). Unlock, preflight and dry-run block with `display_asleep` or `lock_ui_not_visible` instead of `ready`.

```sh
mac-unlock preflight --clear-first --wake-display
mac-unlock unlock --authorize --clear-first --wake-display --wait-desktop
```

- `--wake-display` (preflight, dry-run, unlock): declares user activity with `IOPMAssertionDeclareUserActivity` (no key events, no secrets), waits up to 6 s for an awake display and visible lock UI, then runs every normal check again. Receipt: `wakePerformed`. Without the flag nothing is woken. It does not resume a computer from system sleep.
- `--wait-desktop` (authorized unlock): after `unlocked_confirmed`, waits up to 5 s for the lock UI to leave the screen. Receipt: `desktopReady` (`false` does not change exit code 0).
- The CLI waits per command for a receipt (20 s read-only, 30 s unlock, 45 s unlock with wake, 30 min setup; `--prepare-field` adds 10 s). On timeout it prints `receipt_timeout_no_retry` with `stderrTail` from the App (the App never prints secrets).

### Password field preparation (`--prepare-field`)

Waking the display can leave the lock screen on its clock view with no focused password field (`field_role_unverified`). `--prepare-field` (preflight, dry-run, unlock) resolves exactly that state, and nothing else:

- Verifies the locked console session, input permissions, awake display, and the on-screen lock UI of the unique same-user `loginwindow` — the same checks as unlocking.
- If the secure password field already verifies, nothing is sent (`already_verified`).
- Otherwise, only when the observed focus evidence rules out a focused secure field (for example `field_role_unverified` or an AX focus error), exactly one Return keystroke is posted to the verified loginwindow PID, then the tool waits up to 4 s for the field to verify. There is no second keystroke, no typing, and no credential access; preflight and dry-run never touch the Keychain.
- Evidence that cannot rule out a focused secure field (for example `field_enabled_unverified` or `field_focused_unverified`) blocks with `field_evidence_unsafe` instead of sending Return, so the keystroke can never submit a password.
- Receipt: `prepareFieldRequested`, `prepareReturnSent`, and `prepareFieldResult` (`already_verified`, `field_verified_after_return`, `field_unverified_after_return`, or the blocking reason such as `display_asleep`).

```sh
mac-unlock preflight --wake-display --prepare-field
mac-unlock unlock --authorize --wake-display --prepare-field --clear-first --wait-desktop
```

Preparation sends input, so it runs under the same per-user exclusive lock as an unlock; concurrent runs cannot interleave. After preparation the normal attempt still runs every check, including the same-field validation before each event pair.

If an attempt fails, stop rather than resubmitting. Log lines such as `View is hidden` or `userIsActiveCheck` returning `0` point to a hidden interface, not a wrong password. A new attempt needs a fresh user request and a new preflight.

### Hooks

Hooks run in the `mac-unlock` shell wrapper, never inside the App, so the App's permissions do not grow. Directory: `${MAC_UNLOCK_HOOK_DIR:-~/.config/mac-unlock/hooks}`. A hook runs only if it is a regular file (not a symlink), owned by you, with no group/other permission bits (mode `0700`). Otherwise it is skipped and reported as `hook_rejected_permissions`. `--no-hooks` disables both hooks for one call.

| Hook | Runs | Timeout | Effect |
|---|---|---|---|
| `pre-wake` | only with `--wake-display`, before the App starts | 10 s | exit 0 proceeds; non-zero prints `{"code":2,"result":"pre_wake_hook_vetoed","hookOutput":"…"}` and exits 2; timeout → `pre_wake_hook_timeout` |
| `post-unlock` | only after `result == "unlocked_confirmed"` | 15 s | never changes the exit code |

Environment: `MAC_UNLOCK_PHASE` (`pre-wake`/`post-unlock`), `MAC_UNLOCK_STATE_DIR` (private 0700 dir shared by both phases of one call, deleted afterwards), `MAC_UNLOCK_RESULT` (`pending` before the App runs, then the App result). stdin is `/dev/null`; stderr is discarded; `hookOutput` is the last stdout line, cleaned, ≤200 chars.

Output format: the **first line is always the App receipt, unchanged**. Hook status goes on extra JSON lines after it:

```json
{"hook":"post-unlock","status":"ok|failed|timeout|skipped|hook_rejected_permissions","output":"tv_off"}
```

`skipped` means a post-unlock hook exists but did not run (other result, or `--no-hooks`). A pre-wake hook with bad permissions fails closed: no wake, and the wrapper prints `{"code":2,"result":"pre_wake_hook_rejected_permissions"}` (exit 2).

### Example: HDMI-CEC TV via Home Assistant

[`examples/hooks/ha-tv-guard`](examples/hooks/ha-tv-guard) is a single script for both phases (POSIX sh, `/usr/bin/curl`, `/usr/bin/plutil`). Waking the Mac can make a CEC TV switch to the Mac's input. The guard puts the TV back on whatever input or app it was showing, and only turns it off when that cannot interrupt you.

```sh
mkdir -p ~/.config/mac-unlock/hooks
install -m 700 examples/hooks/ha-tv-guard ~/.config/mac-unlock/hooks/pre-wake
install -m 700 examples/hooks/ha-tv-guard ~/.config/mac-unlock/hooks/post-unlock
install -m 600 /dev/null ~/.config/mac-unlock/ha-tv-guard.conf
```

`~/.config/mac-unlock/ha-tv-guard.conf` (sourced; must be yours and `0600`):

```sh
HA_URL=https://homeassistant.local:8123
HA_ENTITY=media_player.lg_42c6
HA_MAC_SOURCE=Mac
HA_TOKEN_CMD='op read op://Private/HomeAssistant/token'   # stdout = long-lived token
IDLE_BEFORE_OFF=120
REQUIRE_VIRTUAL_DISPLAY_CMD=''   # optional; must exit 0 before turning the TV off
OTHER_INPUT=restore              # or veto: refuse to wake while the TV shows another input/app
```

- pre-wake: TV `off`/`standby` → allow (`tv_before=off`); `on` with source `HA_MAC_SOURCE` → allow (`tv_before=mac`); `on` with another input or app → allow and remember it (`tv_before=other`, plus `prev_source`/`prev_app`), or veto `tv_busy_other_input:<source>` when `OTHER_INPUT=veto`; `unavailable` or a failed query → veto `tv_state_unknown`. Saves HID idle seconds as `idle_before`.
- post-unlock: waits 2 s and re-queries. If the TV was on another input or app, it never turns the TV off; if CEC pulled it to the Mac, it relaunches the previous input/app (`system.launcher/launch`, falling back to `select_source`), checks, retries once, and prints `tv_restored:<input>` (or `tv_kept:restore_unverified:<now>`). Otherwise it calls `media_player/turn_off` only if the TV is `on` with the Mac source and either `tv_before=off`, or idle ≥ `IDLE_BEFORE_OFF`, and the optional command succeeds. Without pre-wake state, only the idle rule applies (idle measured now). Prints `tv_off` or `tv_kept:<reason>`.
- The token goes to curl through a `0600` header file (`-H @file`), never argv, env, or output.

## Safety and limits

- Must verify the user's console UID, session, and lock state. The target must be the unique, same-user `loginwindow` process matching the expected bundle and binary, with a focused, enabled secure text field.
- `--prepare-field` sends at most one Return keystroke, only to the verified loginwindow PID, and only when the focus evidence proves no secure field is focused; unknown field states are never keystroked.
- Target and permission guards execute before retrieving credentials. Keychain refusal aborts without prompting or clearing the field.
- For unlocking, all input events are pre-allocated, directed to the verified PID, and guarded against the same field and session before each pair. Focus loss or partial input halts execution without retrying. Concurrent runs cannot interleave.
- Success requires independently confirming the session transitioned to unlocked; event posting alone is not confirmation. macOS event delivery is subject to system timing; this is not a privileged login plugin.
- Modifies no security settings, user passwords, FileVault states, or global permissions.
- Verified once on macOS 27.3 (Mac mini, HDMI-CEC TV plus a virtual display, Developer ID signing): locked → `lockUIVisible:true`, `ready`; display slept → `display_asleep`; `unlock --authorize --clear-first --wake-display --wait-desktop` → `unlocked_confirmed`, `wakePerformed:true`, `desktopReady:true`; the example post-unlock hook returned `tv_off`; with the TV on another input, CEC pulled it to the Mac and the hook returned `tv_restored:HDMI 4`, with the TV still on that input 10 s later. One success is not a guarantee for other macOS versions, display setups, or signing identities. Compatibility requires a verifiable target from the OS and local authorization.

## License and acknowledgment

MIT; see [LICENSE](LICENSE). Independently implemented; no upstream source files copied. The Keychain-to-CGEvent unlock flow was inspired by [ts1/BLEUnlock](https://github.com/ts1/BLEUnlock).
