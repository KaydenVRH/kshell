# Workspaces

kshell works with [AeroSpace](https://github.com/nikitabobko/AeroSpace), the
tiling window manager. AeroSpace places the windows; kshell shows the
workspaces in the bar and animates the changes AeroSpace makes in a single
frame.

## Hooking up AeroSpace

`kshell setup aerospace` prints everything below with the right path to
`kshell`. Add it to `~/.aerospace.toml`, then `aerospace reload-config`.

**The bar follows workspace focus** (without this it notices within a few
seconds):

```toml
exec-on-workspace-change = ['/bin/bash', '-c',
  '/opt/homebrew/bin/kshell trigger aerospace_workspace_change FOCUSED_WORKSPACE=$AEROSPACE_FOCUSED_WORKSPACE'
]
```

**Switches and moves animate** — inside `[mode.main.binding]`:

```toml
alt-1 = 'exec-and-forget /opt/homebrew/bin/kshell workspace 1'
# … alt-2 to alt-9 the same
alt-shift-1 = 'exec-and-forget /opt/homebrew/bin/kshell move 1'
# … alt-shift-2 to alt-shift-9 the same
alt-tab = 'exec-and-forget /opt/homebrew/bin/kshell workspace back-and-forth'
```

`kshell workspace` takes a workspace name, `next`, `prev` or `back-and-forth`;
`kshell move` takes a workspace name. If kshell isn't running, both run
AeroSpace's own command instead, so the keys never go dead.

**The menus**: the snippet also binds `alt-<letter>` to kshell's menus.
AeroSpace's default config uses `alt-<letter>` for lettered workspaces; remove
those you replace.

**Leave room** for the bar and the frame: set AeroSpace's `gaps.outer.top` to
the bar's height plus the frame's thickness, and the other outer gaps to the
frame's thickness.

## Switching workspaces

![Switching from Neovim and btop to lazygit and back, over the live Eclipse wallpaper](media/workspace-switch.gif)

The two workspaces move as one strip: the old one slides out to one side and
the new one follows right behind it — a higher workspace comes in from the
right, a lower one from the left. Windows lean into the motion and their edges glow in the
theme's colours while they move. The bar and the frame stay where they are, on
top. Clicking or scrolling the bar's `workspaces` widget switches the same way.

Motion starts about 0.1 s after the key. While kshell is still taking the new
workspace's picture the strip eases off slowly, then both workspaces run the
rest of the way together; the whole switch takes about a second.

## Moving a window

![btop flies off to workspace 6 and Neovim grows into the room](media/window-move.gif)

`kshell move 3` (`alt-shift-3`) sends the focused window to workspace 3. It
flies off towards that workspace, shrinking into the distance, and the windows
it leaves behind grow or shrink into their new places. A translucent window,
such as a terminal, grows as glass; an opaque one stretches until the hand-over.
Each app then redraws for its new size, which the end of the animation fades
into.

## Live wallpapers

With an [lwp](https://github.com/KaydenVRH/lwp) shader wallpaper running — every
flagship theme has one — the desktop doesn't freeze while windows move: the
wallpaper keeps animating behind them. Translucent windows show the live
wallpaper through their glass, blurred as macOS blurs it.

Set `glass_blur` to your terminal's blur (kitty's `background_blur`) if it isn't
the default 12.

## Settings

```toml
[workspaces]
transition = "slide"   # slide | none
duration   = 0.42      # seconds for a window to settle; lower is quicker
glow       = true      # window edges glow while moving
slant      = true      # windows lean into the motion
glass_blur = 12        # blur behind translucent windows over a live wallpaper
```

## When it doesn't animate

kshell switches without the animation — instantly, as AeroSpace would — when:

- it doesn't have **Screen Recording** permission (`kshell doctor` says; `kshell
  setup` asks for it, and it takes effect after kshell restarts);
- kshell's animations are switched off (`kshell trigger animations_toggle`), or
  **Reduce motion** is on in System Settings → Accessibility → Display;
- the workspace is already showing on another display (switching only moves
  focus there);
- `transition = "none"`.

Keys pressed while a switch is under way wait their turn, and only the latest
counts: the switch under way hurries to finish, and the next one starts from
where the windows really are. A burst of keys ends where the last one said.

## How it works

macOS doesn't let any app but itself draw the screen, so a window manager can
only place windows — which is why they jump. kshell animates pictures of them
instead:

1. It asks AeroSpace what the switch will do and, at the same time, takes a
   picture of the display (ScreenCaptureKit, leaving out its own bar and frame).
2. It covers the display with an overlay showing that picture. Nothing looks
   different yet.
3. With a live wallpaper, lwp lifts its wallpaper window above all the real
   windows, hiding them while it keeps animating; the overlay's pictures sit on
   top of it.
4. AeroSpace switches underneath. kshell waits for the new windows to land and
   takes a picture of them.
5. The pictures slide. When they come to rest the real windows are exactly where
   the last frame drew them; the wallpaper drops back to the desktop and the
   overlay fades into the real windows.

Translucent windows need one more step. Every capture API hands back a
translucent window's see-through background as opaque grey, so kshell has lwp
put a flat black backdrop under the windows, captures them, then a white one,
and captures again. Over black a pixel is just the window's own colour; how much
brighter it gets over white is how much of the backdrop shows through. From the
two, kshell gets each pixel's true colour and transparency, and draws the
window over a live blur of the wallpaper. [Internals](internals.md#workspace-transitions)
has the details.
