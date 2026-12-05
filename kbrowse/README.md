# kbrowse

A WebKit browser that lives in a kshell panel: `alt-o` opens it with the
theme's own motion, glass, outline and chrome, clicking elsewhere puts it
away, and its tabs wait for next time (and come back after a restart). uBO Lite blocks ads (YouTube's too),
YouTube can go to mpv, and yt-dlp downloads the page's video.

    scripts/bundle.sh --install   # fetch uBO Lite, build, sign, copy to ~/Applications
    scripts/bundle.sh --update-ubol --install   # the same with the newest uBO Lite

It is its own app, not part of kshell, so restarting kshell never closes a
page or stops a video. kshell's `browser_toggle`, `browser_close` and
`browser_open <address or search>` send it `kbrowse://` URLs, which you can
also open yourself: `kbrowse://toggle`, `show`, `hide`, `open?url=…`. Set it
as the default browser (System Settings → Desktop & Dock) and links from
other apps open in the panel.

| Keys | |
|---|---|
| `⌘L` | address bar: an address, or a DuckDuckGo search |
| `⌘[` `⌘]` `⌘R` `⌘F` | back, forward, reload, find |
| `⌘T` / `⌘W` / `⌘⇧T` | new tab / close tab / reopen the last closed |
| `⌃⇥` `⌃⇧⇥`, `⌘⇧]` `⌘⇧[`, `⌘1`–`⌘9` | next, previous, a tab by number (`⌘9` the last) |
| `⌘`-click, middle-click | a link in a tab behind; middle-click a tab to close it |
| `⌘H` | put the panel away |
| `⌘⇧P` | keep the panel up when you click elsewhere |
| `⌘⇧M` | the page's video in mpv |
| `⌘⇧D` / `⌘⇧A` | yt-dlp: video / audio into `~/Downloads` |
| `⌘,` | uBO Lite's dashboard (the `uBO` button opens its popup) |
| `⌘N` | an ordinary window, which AeroSpace tiles |

New-window links and sign-in pop-ups open as tabs, keeping their `opener`; a
window would open behind the panel, which floats above everything. Tabs are
saved to `~/Library/Application Support/kbrowse/session.json` and restored at
launch, each loading when it's first shown.

## How it fits together

- **Theme**: read from the `[theme]` and `[bar]` tables of
  `~/.config/kshell/config.toml`, and followed while it runs (the theme
  switcher rewrites them).
- **The panel** is kshell's own (`HostedPanel` in KShellCore, which this
  package depends on): the theme's open/close motion and chrome, read from
  kshell's config, with none of the bar's widgets. Like kshell's panels it
  takes the keyboard without activating the app, the way Spotlight does —
  macOS refuses a background app that activates itself, and AeroSpace would
  chase an active one to its workspace. AeroSpace doesn't manage it at all.
- **Keys** are handled by a key-down monitor, not the menu: the menu's key
  equivalents only work while the app is active, which it never is.
- **uBO Lite** is the Safari build from
  [uBOL-home](https://github.com/uBlockOrigin/uBOL-home), loaded through
  `WKWebExtensionController`. Blocked ad requests are often *redirected* to
  uBO's no-op resources, so a plain `fetch()` of an ad URL still "loads".

Debugging: `KBROWSE_DEBUG=1` logs what the panel does; `KBROWSE_UBOL=<dir>`
loads another extension folder (a missing one runs without a blocker);
`KBROWSE_PROBE=<async JS body>` runs on every loaded page and prints the result.

## Measured (2026-12-05, macOS 26.4, uBO Lite 2026.1204.2038)

- YouTube, two monetized videos: without a blocker an ad is queued and
  showing; with uBO Lite, `adPlacements`/`playerAds` are stripped and no ad
  plays. speedtest.net: 12 ad/tracker requests → 0.
- Memory, one YouTube video playing: kbrowse ≈ 645–707 MB, kbrowse without
  uBO Lite ≈ 540 MB, a fresh Helium ≈ 520–550 MB. uBO Lite's rules cost
  ~100 MB in the app process. On disk: 43 MB against Helium's 333 MB.
- Not yet tried: school sign-ins (password autofill, passkeys).
