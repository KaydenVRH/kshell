# Internals

How kshell is put together, for anyone changing it. The why is mostly in the
code's own comments; this is the map.

## Layout

```
Sources/kshell/main.swift         the command line, then the shell itself
Sources/KShellCore/
  App/          AppController — the process's lifetime
  Shell/        ShellController (owns every surface, the events, config reloads),
                BarViewModel, FullscreenWatch, AeroSpace (its CLI, and planning moves)
  Config/       the TOML model, the loader that watches the file, colours, theme tokens
  Widgets/      the widget protocol, the factory, built-in widgets, JS and script widgets
  Surfaces/     everything on screen:
                  BarPanel, BarView           the bar
                  ScreenBorder                the frame, and the glass it shares
                  OverlayPanel, OverlayLauncher, PanelShape, PanelTimeline, Motion
                                              the menus' windows, outlines and motion
                  Kit                         shared menu components
                  <Theme>.swift, <Theme>Motion.swift
                                              each flagship's look and its open/close timeline
                  EclipseSlate                Eclipse's sky, followed from outside
                  WorkspaceTransition, WindowCapture, Matte, WallpaperCover
                                              animated workspaces
                  …one file per menu
  Music/        the player (AVAudioEngine), library, queue, playlists, downloads, spectrum
  Media/        what's playing elsewhere (nowplaying-cli, termusic)
  Notifications/ the macOS mirror, the store, the toast, the centre
  Services/     IPC, EventBus, ProcessRunner, Shell, KShellPaths, Doctor, Setup, Signing, …
```

## Windows and levels

kshell is an accessory app (no Dock icon) of borderless, non-activating panels.
They sit between ordinary windows and Notification Center, in levels of their own
(`WindowLevel`):

| Level | |
|---|---|
| -1 | `backdrop`: theme decoration behind the windows (street signs, frost ferns) |
| 14 | `cover`: an lwp wallpaper lifted over the windows during a switch |
| 15 | `coverBackdrop`: the theme's backdrop, lifted with it |
| 16 | `transition`: the workspace overlay |
| 17–20 | the visualiser, the frame's surface, the bar, the menus |
| 21+ | Notification Center and the menu bar (macOS's) |

Panels join every Space but not full-screen ones; `FullscreenWatch` hides the
shell on a display where a window fills the screen.

## One piece of glass

Two `NSVisualEffectView`s in different windows never render alike, which used
to leave seams where the bar met the frame. So the frame, the bar's background
and every menu's glass are cut from **one** material view in the frame's window,
masked to their shapes. A menu's own window draws only its content.

The window server renders an effect view's blur from its *model* geometry, so a
frame or mask animated by Core Animation leaves the blur behind and snaps at the
end. Everything with glass is therefore stepped frame by frame from a
`FrameClock` (a `CADisplayLink`, 60–120 Hz), outline and glass together.

Every window takes the appearance its theme's background implies
(`RGBA.vibrancyAppearance`), so a light theme gets light material under it.

## Motion

`Surfaces/Motion.swift` holds the springs. Panels are two springs — one widening
along the edge, one reaching out from it — integrated in 1 ms slices so they move
the same at any frame rate, and keeping their velocity so a panel closed
mid-opening turns round. Past its rest size the outward spring becomes the jelly
wobble, a fixed depth in points so tall panels don't fling. While a panel moves,
its window carries slack for the wobble; at rest it shrinks back to the panel so
no invisible strip swallows clicks.

The flagships replace the springs with a `PanelTimeline`: each frame it says
where the panel is, its outline (a `PanelStyle`), how its content is drawn, and
where the light it throws goes. `OverlayPanel` and `MediaIsland` just apply it.
Everything that loops is a Core Animation animation, so it runs in the render
server instead of redrawing the shell every frame. Inside menus, SwiftUI shares
`.kSelect`, `.kHover`, `.kLayout` and `.kBouncy`.

## Workspace transitions

`WorkspaceTransition` turns a request (`kshell workspace`, `kshell move`) into a
`Plan` — which display, which way, which window leaves, which windows to wait
for — and runs it on one serial queue. A request made while one is under way
waits (only the latest is kept), and the one under way hurries, so a quick
`alt-1 alt-2` always ends on 2 without cutting an animation off mid-flight. A
switch moves both workspaces on one spring (the strip), which creeps until the
new workspace's pictures arrive; a move gives each window its own.

1. **Plan and picture, side by side.** `AeroSpace.workspaces()` and a
   ScreenCaptureKit capture of the likely display run at once. The overlay
   (`WorkspaceOverlay`) shows the windows cut out of that capture; positions come
   from the window server, not ScreenCaptureKit, which can be stale right after a
   switch.
2. **Lift the wallpaper** (with lwp): `WallpaperCover` writes `/tmp/lwp/cover`
   and waits for lwp's acknowledgement; the theme's backdrop panels are raised
   with it.
3. **Matte the translucent windows.** `WindowCapture.matted` captures the
   display over lwp's black backdrop, then its white one, retrying until a
   spot no window covers reads pure black or white (a capture can be a frame
   stale). `Matte` (a Core Image kernel) turns the pair into each pixel's colour
   and alpha. Windows found opaque are remembered and get a single capture.
4. **Switch** with the AeroSpace command, and wait for the arriving windows to
   land (`waitUntilPlaced`: on screen, mostly on the display, not moving).
5. **Animate.** Each window is a `Slide` — the picture, a stand-in shadow drawn
   outside it only, a neon ring that lights with speed, and for translucent
   windows a `CABackdropLayer` blur of whatever is behind the overlay (the lifted
   wallpaper). Slides move on a spring damped to overshoot by under a point.
   For a move, the windows left behind grow or shrink to frames read from the
   window server, their pictures pinned top-left (translucent) or stretched
   (opaque).
6. **Hand over.** Once everything has settled within two points, translucent
   glass is frozen on a capture of the wallpaper (macOS refreshes a covered
   window's blur a frame or two late), the wallpaper drops back, and the overlay
   fades into the real windows.

## Signing

`Services/Signing.swift`. macOS ties permissions to a code signature's
*designated requirement*. Ad hoc, that is the build's hash, so every upgrade is
a stranger. Signed with a certificate, it is the identifier plus the
certificate, which stays the same. Without a paid Developer ID, `kshell setup`
makes a self-signed "kshell local signing" certificate in the login keychain
(`codesign` signs with it untrusted, as long as its keychain is on the search
list). Releases are ad hoc; `Signing.resignAndRelaunchIfNeeded` re-signs an
ad-hoc kshell with the certificate at startup and `execv`s the result.

## The socket

`Services/IPC.swift`: a Unix socket at
`~/Library/Application Support/kshell/kshell.sock`. A line is an event and its
payload, posted on `EventBus` (a thin `NotificationCenter` wrapper) on the main
queue. A line starting with `?` is a question answered on the same connection
(`IPCServer.questions`).

## Processes

Everything kshell runs goes through `ProcessRunner.runBounded`: a timeout, the
pipe drained off the calling thread, `SIGTERM` then `SIGKILL`. A command that
hangs must never wedge the queue that called it. Scripts the user starts run
detached under `nohup`, so they outlive the menu and the shell.

## Music

The player is an `AVAudioEngine` with one tap on its main mixer, feeding the
spectrum (a 4096-sample FFT in 512-frame hops, log-spaced bands) that the
visualiser and the now-playing card draw. Nothing is captured from the system.
The engine is rebuilt when the output device changes; the tap is removed before
it is reinstalled.

## The notification mirror

`MacNotifications` polls the database macOS keeps of delivered notifications
(`~/Library/Group Containers/group.com.apple.usernoted/db2/db`) read-only, and
decodes each record's property list. If a future macOS changes its shape, the
mirror goes quiet and the rest of kshell carries on.
