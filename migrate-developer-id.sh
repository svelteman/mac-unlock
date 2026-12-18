#!/bin/sh
# One-time migration: ad-hoc MacUnlock.app -> Developer ID signing, fresh TCC grant,
# fresh Keychain credential. Run ONCE, in Terminal.app ON THE MAC'S SCREEN (not over
# SSH): the first build triggers a "codesign wants to access key" prompt -> Always Allow.
# After this, every future `MAC_UNLOCK_SIGN_IDENTITY=... sh build.sh` keeps TCC and the
# Keychain ACL (no more re-grants).
set -eu
cd "$HOME/git/mac-unlock"
identity='Developer ID Application: Anthony Fontanilla (UCC2NUAT2Z)'
bundle_id=com.example.MacUnlock

printf '%s\n' 'This migrates MacUnlock.app to Developer ID signing and reinstalls it.'
printf '%s\n' 'Run this in Terminal ON THE MAC SCREEN. The first build shows a key prompt:'
printf '%s\n' 'click "Always Allow". Press Return to continue, Ctrl-C to abort.'
read -r dummy

printf '\n== 1/5 Build with Developer ID (approve the key prompt if it appears) ==\n'
MAC_UNLOCK_SIGN_IDENTITY="$identity" MAC_UNLOCK_BUNDLE_ID="$bundle_id" sh build.sh
/usr/bin/codesign --verify --deep --strict build/MacUnlock.app
/usr/bin/codesign -d -r- build/MacUnlock.app 2>&1 | sed -n 's/^designated => /new designated requirement: /p'

printf '\n== 2/5 Reinstall App + CLI (previous App backed up) ==\n'
backup="$HOME/.mac-unlock-backup-$(date +%Y%m%d-%H%M%S)"
cp -R "$HOME/Applications/MacUnlock.app" "$backup"
rm -rf "$HOME/Applications/MacUnlock.app"
/usr/bin/ditto build/MacUnlock.app "$HOME/Applications/MacUnlock.app"
cp bin/mac-unlock "$HOME/.local/bin/mac-unlock.new.$$"
chmod 755 "$HOME/.local/bin/mac-unlock.new.$$"
mv -f "$HOME/.local/bin/mac-unlock.new.$$" "$HOME/.local/bin/mac-unlock"
printf 'Backup of previous App: %s\n' "$backup"

printf '\n== 3/5 Re-grant permissions ==\n'
printf '%s\n' 'System Settings opens. Find MacUnlock.app, remove it if listed, then re-add it'
printf '%s\n' '(macOS 27: Device Control and Data Access; otherwise Privacy & Security > Accessibility).'
open -b com.apple.systempreferences 2>/dev/null || open -b com.apple.systempreferences 2>/dev/null || true
printf '%s' 'Press Return after re-granting: '
read -r dummy

printf '\n== 4/5 Keychain: delete old item, run masked setup ==\n'
security delete-generic-password -s "$bundle_id.password" 2>&1 || printf '%s\n' '(no old item found; continuing)'
printf '%s\n' 'The setup window opens: type your login password into the masked prompt, click Save.'
open "$HOME/Applications/MacUnlock.app" --args setup --local-user
printf '%s' 'Press Return after setup reports password_saved: '
read -r dummy

printf '\n== 5/5 Verify on this Mac ==\n'
"$HOME/.local/bin/mac-unlock" status || true
printf '\nMigration complete. Continue from the X1 (awake display first, then sleeping):\n'
printf '  ssh mac "~/.local/bin/mac-unlock preflight --wake-display --prepare-field"\n'
printf '  ssh mac "~/.local/bin/mac-unlock unlock --authorize --wake-display --prepare-field --clear-first --wait-desktop"\n'
