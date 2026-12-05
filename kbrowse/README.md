# kbrowse

A WebKit browser that lives in a kshell-style panel: `alt-o` drops it in
under the bar in the theme's glass and colours, clicking elsewhere puts it
away, and its page waits for next time. uBO Lite blocks ads (YouTube's too),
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
| `⌘W` | put the panel away |
| `⌘⇧P` | keep the panel up when you click elsewhere |
| `⌘⇧M` | the page's video in mpv |
| `⌘⇧D` / `⌘⇧A` | yt-dlp: video / audio into `~/Downloads` |
| `⌘,` | uBO Lite's dashboard (the `uBO` button opens its popup) |
| `⌘N` | an ordinary window, which AeroSpace tiles |

Sign-in pop-ups open as windows of their own; other new-tab links open in the
panel, as there are no tabs yet.

## How it fits together

- **Theme**: read from the `[theme]` and `[bar]` tables of
  `~/.config/kshell/config.toml`, and followed while it runs (the theme
  switcher rewrites them).
- **AeroSpace** files the panel under the workspace it first appeared on.
  Showing it moves it to the focused workspace first and has AeroSpace focus
  it (macOS won't let a background app bring itself forward); hiding it hands
  focus to a window on the same workspace. Every `aerospace` call runs off
  the main thread: AeroSpace reads kbrowse's windows through Accessibility,
  which the main thread answers, so waiting on it there deadlocks the two.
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
