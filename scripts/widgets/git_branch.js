// Example kshell JS widget: shows the git branch of your dotfiles — the first
// of `repos` that is a git repository. Copy it to
// ~/.config/kshell/scripts/widgets/git_branch.js and change `repos` to follow
// another; a file there takes the place of this one.
//
// Host API available: exec(cmd, interval, cb), execOnce(cmd, cb), shell(cmd),
// post(event, payload), battery(), ram(), volume(), date(pattern), log(msg).
// Define render() -> { icon, label, iconColor, labelColor, action,
//                      actionEvent, padding, flexible } and optionally
// onEvent(name, payload).
//
// Colors accept hex, or a theme token — "$accent", "$highlight", "$foreground",
// "$dim", "$mid", "$background" — so the widget follows the active theme instead
// of being stuck on one palette.

var repos = ["~/dotfiles", "~/.dotfiles", "~/.config"];
var branch = "";

exec("for d in " + repos.join(" ") + "; do git -C $d rev-parse --abbrev-ref HEAD 2>/dev/null && break; done", 5, function (out) {
  branch = out.trim();
});

function render() {
  return {
    icon: "\uf126",            // fa-code-fork
    label: branch || "—",
    iconColor: "$accent",
    labelColor: "$highlight",
    actionEvent: "app_launcher_toggle"
  };
}
