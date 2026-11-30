# Development

## Building

Needs macOS 14 and Swift 6 — the Command Line Tools are enough; Xcode isn't
needed except for universal release builds.

```sh
swift build                 # debug
swift test                  # the tests
scripts/run.sh              # build and run in the foreground (Ctrl-C to quit)
scripts/build.sh            # release build in .build/release, signed
```

`scripts/build.sh` signs with an Apple Development identity if you have one, so
the permissions you give your development build survive rebuilds. Run from a
checkout, kshell finds its example config and scripts in the checkout itself.

Only one kshell runs at a time: stop the installed one (`brew services stop
kshell`) before running yours, or the new one exits with "already running".

## Running it as a login item

`scripts/restart.sh` restarts a launch agent labelled `dev.kayden.kshell`
after a rebuild. It unloads and reloads it rather than
`launchctl kickstart -k`, which can leave kshell dead after the binary changes
(launchd keeps the old binary's code requirement).

## Tests

`swift test` runs about 125 tests: config parsing, the widgets, theme
application, motion and panel geometry, the music queue, notifications, workspace
planning and the matte arithmetic. Tests never touch the real desktop: theme
application records what it would have done to lwp, borders and the wallpaper
(`ThemeApplier.desktop`) instead of doing it, and writes into temporary files.

## The app bundle

```sh
scripts/bundle.sh [where]   # .build/kshell.app by default
```

Builds `kshell.app` in a build folder of its own (`.build/bundle`, so it never
touches `.build/release`), with `Contents/Resources` holding the example config,
the scripts and — when a `wallpapers/` folder or `KSHELL_WALLPAPERS` is there —
the themes' wallpapers. `KSHELL_SWIFT_FLAGS` adds `swift build` flags;
`KSHELL_SIGN_IDENTITY` picks the signer (default: the local certificate, then
an Apple Development identity, then ad hoc).

## Releasing

1. Bump `KShellInfo.version`, commit, and tag `v<version>`.
2. `scripts/release.sh <folder of theme wallpapers>` builds a universal
   `kshell.app` (arm64 and x86_64; needs Xcode), signs it ad hoc, attaches
   `kshell-<version>-macos.tar.gz` to the GitHub release, and prints the url and
   sha256.
3. Put those in `Formula/kshell.rb` in
   [homebrew-tap](https://github.com/KaydenVRH/homebrew-tap) and push.

Releases are signed ad hoc on purpose: each Mac re-signs kshell with its own
certificate (see [Internals](internals.md#signing)).

`kshell setup signature` runs just the signing step, and `KSHELL_KEYCHAIN`
points it at another keychain — that's how to test it without touching your
login keychain.
