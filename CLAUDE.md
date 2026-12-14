# Working on kshell

- **Build with `scripts/build.sh`, never a bare `swift build -c release`.** The
  script signs the binary with the Apple Development identity. Unsigned (ad
  hoc), macOS forgets kshell's Screen Recording and Accessibility permissions,
  and workspace switches silently stop animating. `kshell doctor` shows
  `signature adhoc` when that has happened; rebuild with the script.
- **Check whether you are running inside kshell before restarting it.** The
  user often talks to Claude through kshell's Claude menu, which makes the
  session a child of kshell: restarting kshell (`scripts/restart.sh`, `pkill`,
  `launchctl bootout`) kills the session mid-reply. Check first:

  ```sh
  pid=$$; while [ "$pid" -gt 1 ]; do ps -o comm= -p "$pid"; pid=$(ps -o ppid= -p "$pid" | tr -d ' '); done | grep -qE "(^|/)kshell$" && echo inside
  ```

  Inside, finish everything else first, then ask the user to restart from a
  terminal, or start the restart detached as the very last step after saying so.
- **Add-ons aren't kshell's.** `Sources/KShellCore/AddOns` (ignored by git),
  when it's there, links in panels from a private checkout of their own (see
  `AddOns.swift`). Change them there and commit them there, never here, and
  keep this repo free of what they're about. `scripts/release.sh` builds from
  a clean clone, so releases never carry them.
