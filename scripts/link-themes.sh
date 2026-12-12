#!/usr/bin/env bash
# link-themes.sh — for a kshell checkout you work on: link the theme files
# kshell ships (themes/) into kitty's, neovim's and Claude Code's folders, so
# what the generators write here (theme-variants.py, calm-themes.py) is what
# those tools wear, with no second copy to keep in step.
#
#   scripts/link-themes.sh            link them, replacing copies
#   scripts/link-themes.sh --check    say what would change, change nothing
#
# `kshell setup` copies the same files instead (and never over one that's
# there), which is what an installed kshell wants. Run this again after moving
# the checkout: the links point into it.

set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
config=${XDG_CONFIG_HOME:-$HOME/.config}
check=0
[[ ${1:-} == --check ]] && check=1

link_dir() {
  local from=$1 to=$2 linked=0 kept=0 name target
  if [[ ! -d $to ]]; then
    echo "  - $to: not there, skipped"
    return
  fi
  for source in "$from"/*; do
    name=$(basename "$source")
    target="$to/$name"
    if [[ -L $target && $(readlink "$target") == "$source" ]]; then
      kept=$((kept + 1))
      continue
    fi
    if [[ -e $target && ! -L $target ]] && ! cmp -s "$source" "$target"; then
      echo "  ! $target differs from kshell's copy (git has the old one)"
    fi
    if ((check)); then
      echo "  would link $target"
    else
      ln -sfn "$source" "$target"
    fi
    linked=$((linked + 1))
  done
  if ((check)); then
    echo "  $to: $linked to link, $kept already"
  else
    echo "  ✓ $to: $linked linked, $kept already"
  fi
}

link_dir "$repo/themes/kitty" "$config/kitty"
link_dir "$repo/themes/nvim/colors" "$config/nvim/colors"
link_dir "$repo/themes/claude" "$HOME/.claude/themes"
