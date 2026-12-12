# How it fits together

kshell is the hub of a small set of tools. Each works on its own; together they
make one desktop.

| | | |
|---|---|---|
| [**AeroSpace**](https://github.com/nikitabobko/AeroSpace) | Tiling window manager | Places the windows and owns the workspaces. |
| [**kshell**](https://github.com/KaydenVRH/kshell) | Desktop shell | The bar, frame, menus, notifications and music; animates what AeroSpace does; dresses everything in the current theme. |
| [**lwp**](https://github.com/KaydenVRH/lwp) | Live wallpapers | Draws the desktop: videos and Metal shader skies, one per theme. |
| [**yt-tui**](https://github.com/KaydenVRH/yt-tui) | YouTube in the terminal | Real video in kitty or Ghostty, in the current theme's look. |
| [**dotfiles**](https://github.com/KaydenVRH/MacOS-rice) | The configs | kitty, neovim, tmux, AeroSpace, Claude Code and the themes' files for each, installed in one go. |

```mermaid
flowchart LR
    keys([keyboard]) -->|alt-1 … alt-9, alt-t, …| aero[AeroSpace]
    aero -->|kshell workspace · move · trigger| kshell[kshell]
    aero -->|exec-on-workspace-change| kshell
    kshell -->|aerospace workspace · list-windows| aero
    kshell <-->|/tmp/lwp: clock · pull · cover| lwp[lwp]
    kshell -->|lwp set-builtin · stop| lwp
    kshell -->|theme| tools[kitty · neovim · tmux<br/>Claude Code · borders]
    yt[yt-tui] -.->|reads the theme name| kshell
    agents([coding agents]) -->|kshell notify| kshell
```

## AeroSpace and kshell

AeroSpace runs the keyboard. Its bindings call `kshell`, which passes the
request to the running shell over a socket and returns at once:

- **`kshell workspace <n>`** and **`kshell move <n>`** — kshell asks AeroSpace
  what the change will do (`aerospace list-workspaces`, `list-windows`), covers
  the display with pictures of the windows, runs the AeroSpace command
  underneath, and animates the result. With no kshell running, the command runs
  AeroSpace's own directly.
- **`kshell trigger <menu>_toggle`** — opens a menu.
- **`exec-on-workspace-change`** sends `aerospace_workspace_change` so the bar's
  workspace widget moves the moment focus does.

kshell never moves a window itself; AeroSpace stays in charge of the layout.

## kshell and lwp

Two separate programs that talk through small files in `/tmp/lwp/`:

| File | Written by | |
|---|---|---|
| `clock` | lwp | When the shader's time started, its name, its pid, and `cover` if it takes cover requests. |
| `pull` | kshell | Lift one of the Eclipse sky's slates out of the picture for a while. |
| `cover` / `cover-ack` | kshell / lwp | Lift the wallpaper over a display's windows, with a flat black or white backdrop under them; lwp acknowledges each request. |
| `exits.log` | lwp | What stopped each wallpaper. |

The pieces this makes possible:

- **Themes** start their wallpaper with `lwp set-builtin <shader>` (or a video
  with `lwp set`), or stop it for a theme without one.
- **Eclipse's menus** come out of the sky. lwp publishes its shader's clock;
  kshell runs the same arithmetic as the shader to know where every floating
  slate is at that moment, asks lwp to hide the one it picks (`pull`), and flies
  a copy forward until it becomes the menu.
- **Workspace switches over a live wallpaper.** kshell asks lwp to lift its
  wallpaper window above all the real windows (`cover`), so it hides them while
  still animating; kshell's pictures of the windows slide over it. The black and
  white backdrops let kshell separate translucent windows from what's behind
  them.

Without lwp, kshell uses still wallpapers and freezes the desktop for the
length of a switch; everything else works the same.

## kshell and the other tools

Putting on a theme rewrites one line or one section in each tool's config — the
kitty `include`, neovim's colorscheme, Claude Code's theme, JankyBorders'
colours, tmux through a script you name — and leaves the rest of each file
alone. See [Themes](themes.md#what-changes).

## yt-tui and kshell

yt-tui doesn't talk to kshell; it watches kshell's config. Once a second it
checks whether `~/.config/kshell/config.toml` has changed, and if the `[theme]`
name is one of the twelve flagships, it wears the same look — its own terminal
version of it. Set `theme = <name>` in yt-tui's config to keep one instead.

## Coding agents and kshell

Claude Code and OpenCode report through `kshell notify`, wrapped by the
dotfiles' `agent-notify.sh`: a card when an agent finishes or needs you. The
Claude menu in kshell is itself a Claude Code session, so its hooks report the
same way.

## The dotfiles

The [dotfiles](https://github.com/KaydenVRH/MacOS-rice) hold the configs for
all of this and install it in one go:

```sh
curl -fsSL https://raw.githubusercontent.com/KaydenVRH/MacOS-rice/main/install.sh | bash
```

They install AeroSpace, kshell, lwp and yt-tui from Homebrew, link the configs
for kitty, neovim, tmux, AeroSpace (with kshell's bindings), Claude Code and
kshell, let `kshell setup` copy in the themes' kitty, neovim and Claude files,
and put on Chameleon. The wallpapers are a repo of their own.

## Who keeps what

| | |
|---|---|
| `~/.config/kshell/config.toml` | kshell's config, the current theme included. |
| `~/Library/Logs/kshell/` | kshell's log and the output of scripts it runs. |
| `~/Library/Caches/kshell/` | Music queue, artwork, what's playing. |
| `~/.local/state/kshell/` | The Claude conversation's session and settings. |
| `~/Library/Application Support/kshell/kshell.sock` | The socket the `kshell` command talks to. |
| `~/.lwp/config.json` | lwp's last wallpaper, replayed at login. |
| `/tmp/lwp/` | lwp's running state and the files kshell talks to it through. |
| `~/.config/yt-tui/config` | yt-tui's settings. |
| `~/.aerospace.toml` | AeroSpace's config, with kshell's bindings. |
