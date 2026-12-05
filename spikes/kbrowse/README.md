# kbrowse spike

Does a WebKit browser with uBO Lite cover YouTube, downloads and school work?

    scripts/bundle.sh            # fetches uBO Lite (Safari build), builds and signs .build/kbrowse.app
    open .build/kbrowse.app

⌘L address/search · ⌘, uBO Lite dashboard · ⌘⇧M watch in mpv · ⌘⇧D / ⌘⇧A
yt-dlp video / audio to ~/Downloads · ⌘[ ⌘] back/forward · ⌘F find.

Debugging: `KBROWSE_UBOL=<dir>` loads another extension folder (a missing one
runs without a blocker); `KBROWSE_PROBE=<async JS body>` runs on every loaded
page and prints the result.

## Results (2026-12-05, macOS 26.4, uBO Lite 2026.1204.2038)

- uBO Lite loads through `WKWebExtensionController` with no errors.
- YouTube: on two monetized videos, no blocker → ad queued and showing;
  uBO Lite → `adPlacements`/`playerAds` stripped, no ad. Scriptlets work.
- Network: speedtest.net 12 ad/tracker requests → 0. Ad requests uBO
  redirects to its no-op resources look "loaded" to a plain `fetch()`.
- Memory, playing one YouTube video: kbrowse ≈ 645–707 MB, kbrowse without
  uBO Lite ≈ 540 MB, fresh Helium (bundled uBO) ≈ 520–550 MB. uBO Lite's
  rules cost ~100 MB in the app process. On disk: 43 MB vs Helium 333 MB.
- Downloads land in ~/Downloads; yt-dlp and mpv work with
  `youtube:player_client=default` (the yt-dlp config otherwise breaks formats).
- Not yet tested: school logins (password autofill, passkeys).
