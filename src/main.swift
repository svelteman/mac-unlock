import Foundation
import CoreGraphics
import Darwin

let args = Array(CommandLine.arguments.dropFirst())
let help = """
mac-unlock --help
mac-unlock status
mac-unlock preflight [--clear-first] [--wake-display] [--prepare-field]
mac-unlock unlock --dry-run [--clear-first] [--wake-display] [--prepare-field]
mac-unlock setup --local-user
mac-unlock unlock --authorize [--clear-first] [--wake-display] [--prepare-field] [--wait-desktop]
mac-unlock relock --authorize

status/preflight/dry-run: no credential access or prompts; their only possible input is the single Return keystroke of --prepare-field, which never types or submits a password.
Double-click installed App (no arguments): local masked setup, own unlocked session only.
setup: user-only masked local UI; install at ~/Applications/MacUnlock.app first.
unlock/relock: caller must obtain explicit authorization for this machine action.
Flags after the command may appear in any order; unknown or duplicate flags are rejected.
--wake-display: declare user activity (no key events) and wait up to 6 s for an awake display and visible lock UI.
--prepare-field: verify the locked console, loginwindow identity, and lock UI; if the secure password field is not already verifiable and the evidence rules out a focused secure field, send at most one Return to the verified loginwindow PID, then wait up to 4 s for the field. No credential is read or submitted and there is no retry.
--wait-desktop: after a confirmed unlock, wait up to 5 s for the lock UI to leave the screen.
No system-sleep wake, first login, FileVault, retries, daemon, or remote listener.
JSON exit codes: 0 confirmed/no-op, 2 blocked, 3 attempted but unconfirmed, 64 usage.
"""
if args == ["--help"] || args == ["help"] { print(help); exit(0) }
let invocation = parseArguments(args)
let requestedCommand = args.first ?? "setup"
let command = invocation == nil ? (["status", "preflight", "unlock", "relock", "setup"].contains(requestedCommand) ? requestedCommand : "invalid") : invocation!.command
let flags = invocation?.flags ?? []
let clearFirst = flags.contains("--clear-first")
let wantWake = flags.contains("--wake-display")
let wantPrepare = flags.contains("--prepare-field")
let valid = invocation != nil
var wakePerformed = false
var desktopReady: Bool?
var prepareRequested = false
var prepareReturnSent = false
var prepareResult = "not_requested"
var s = Snapshot()
var credential = "not_queried"
func emit(_ result: String, submitted: Bool = false, code: Int32) -> Never {
    let receipt = Receipt(command: command, result: result, lockState: s.state, submitted: submitted,
                          code: code, sessionVerified: s.sessionOK, accessibility: s.ax,
                          postEvents: s.post, passwordTargetVerified: s.targetOK, credential: credential, targetReason: s.targetReason, emptyFieldVerified: s.emptyFieldVerified, inputStrategy: clearFirst ? "clear_first_once" : "require_verified_empty",
                          displayAsleep: s.displayAsleep, lockUIVisible: s.lockUIVisible, wakePerformed: wakePerformed, desktopReady: desktopReady,
                          prepareFieldRequested: prepareRequested, prepareReturnSent: prepareReturnSent, prepareFieldResult: prepareResult)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    if let data = try? encoder.encode(receipt), let json = String(data: data, encoding: .utf8) { print(json) }
    exit(code)
}
guard valid else { emit("invalid_arguments_use_help", code: 64) }
s = snapshot()
// Optional, explicit wake: user-activity assertion only, then the normal checks run again.
if wantWake && s.sessionOK && s.state == .locked {
    wakePerformed = wakeDisplay()
    s = snapshot()
}
if command == "status" { emit(s.sessionOK && s.state != .unknown ? "observed" : "unknown", code: s.sessionOK && s.state != .unknown ? 0 : 2) }
// Field preparation (preflight/dry-run/unlock): verify console, loginwindow identity and
// lock UI, then at most one Return keystroke to reveal the password field. No credential
// is read and no password is typed or submitted; the following checks all run as before.
prepareRequested = wantPrepare
let prepareActing = wantPrepare && s.sessionOK && s.state == .locked && s.ax && s.post
if wantPrepare && !prepareActing { prepareResult = "skipped_preconditions" }
let mutating = command == "setup" || command == "relock" || (command == "unlock" && !flags.contains("--dry-run"))
if prepareActing || mutating {
    // One exclusive lock covers preparation and any following input attempt. The
    // descriptor is intentionally never closed: emit() ends the process on every path
    // and the kernel releases the flock at exit.
    guard let lockDir = lockDirectory(), acquireLock(directory: lockDir) != nil else { emit("busy_or_lock_unavailable", code: 2) }
}
if prepareActing {
    let prepared = preparePasswordField(initial: s)
    prepareReturnSent = prepared.sentReturn
    prepareResult = prepared.result
    s = prepared.snapshot
}
if command == "preflight" || flags.contains("--dry-run") {
    let decision = policy(s, authorized: true, clearFirst: clearFirst)
    emit(decision, code: decision == "ready" || decision == "already_unlocked" ? 0 : 2)
}
if command == "setup" {
    let result = setup()
    emit(result, code: result == "password_saved" ? 0 : 2)
}
if command == "relock" {
    guard s.sessionOK, s.state != .unknown else { emit("session_or_lock_unverified", code: 2) }
    if s.state == .locked { emit("already_locked", code: 0) }
    guard s.ax && s.post else { emit("input_permission_missing", code: 2) }
    let before = snapshot()
    guard consistent(s, before), before.state == .unlocked else { emit("state_changed_before_input", code: 2) }
    // Native Control-Command-Q; no password or privileged plugin.
    guard let source = CGEventSource(stateID: .hidSystemState),
          let down = CGEvent(keyboardEventSource: source, virtualKey: 12, keyDown: true),
          let up = CGEvent(keyboardEventSource: source, virtualKey: 12, keyDown: false) else { emit("event_unavailable", code: 2) }
    down.flags = [.maskControl, .maskCommand]
    up.flags = [.maskControl, .maskCommand]
    down.post(tap: .cgSessionEventTap)
    up.post(tap: .cgSessionEventTap)
    let after = confirmation(from: s, desired: .locked)
    let success = consistent(s, after) && after.state == .locked
    s = after
    emit(success ? "locked_confirmed" : "relock_unconfirmed_no_retry", submitted: true, code: success ? 0 : 3)
}
var secret: Data?
var target: Target?
let initial = s
let outcome = attempt(initial: initial, authorized: true, clearFirst: clearFirst, read: {
    // Bind focus before fetching; revalidate same AX object before every event pair.
    target = passwordTarget()
    guard let target, sameTarget(target, session: initial), clearFirst || emptyField(target.element) else { return .targetChanged }
    credential = "requested_own_item"
    secret = fetchOwnSecret()
    return secret != nil ? .ok : .credentialBlocked
}, recheck: { snapshot() }, submit: {
    guard let secret, let target else { return .refused }
    return submitPassword(secret, target: target, session: initial, clearFirst: clearFirst)
}, wait: {
    s = confirmation(from: initial, desired: .unlocked)
    return s
})
if secret != nil { secret!.resetBytes(in: 0..<secret!.count); secret = nil }
if !outcome.1 { s = snapshot() }
if outcome.0 == "unlocked_confirmed" && flags.contains("--wait-desktop") {
    desktopReady = waitDesktop(session: initial)
    s = snapshot(checkTarget: false)
}
let success = outcome.0 == "unlocked_confirmed" || outcome.0 == "already_unlocked"
emit(outcome.0, submitted: outcome.1, code: success ? 0 : outcome.1 ? 3 : 2)
