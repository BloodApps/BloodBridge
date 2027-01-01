# Keyring probe

Throwaway probe, not app code: it shows how a Blood background service can
store, read and delete a secret in the Linux system keyring (Secret Service)
through `/usr/bin/secret-tool`, without putting the secret in process
arguments, environment, logs or output.

## Run

On Ubuntu, install `libsecret-tools`, `gnome-keyring`, `dbus-daemon`,
`dbus-bin` and `strace`, and have Blood 0.0.26 at hand. Then:

```sh
BLOOD=/path/to/blood ./run.sh   # BLOOD may be left out if blood is on PATH
```

Newer releases need `BLOOD_TOOLCHAIN=local`; 0.0.30 passed too.

It exits non-zero if a check fails. It uses only invented secrets and a
disposable keyring: a temporary `HOME` and XDG folders, a private D-Bus
session without access to the display, and its own `gnome-keyring-daemon`.
The real keyring is not touched. Nothing is built in this folder.

## What it shows

- A secret goes in through stdin and comes out through stdout, byte for byte,
  including newlines and non-ASCII text. `strace` finds it in no argument or
  environment of any `secret-tool` call.
- The longest secret is 8192 bytes. `secret-tool` cuts a longer one to that
  length and still exits 0, so the probe refuses it before calling.
- Binary secrets (not UTF-8, or with a NUL byte) are refused. Base64 works and
  leaves room for 6144 raw bytes.
- A missing item and a locked item look the same to `lookup` and `clear`
  (exit 1, no message). A following `search` without `--unlock` tells them
  apart.
- No session bus and no Secret Service are errors, never "missing".
- A service that hangs is cut off by the `Command` timeout.

## Not shown

Only `gnome-keyring` with a file keyring and no display was tried. Unlock
prompts on a real desktop, KWallet and Flatpak are untested. The secret stays
in the memory of the probe and of `secret-tool` without being wiped. Other
programs of the same user can read unlocked items.
