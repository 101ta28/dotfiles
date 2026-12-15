#!/usr/bin/env bash
set -euo pipefail

start_dir="$HOME/.vim/pack/dotfiles/start"
mkdir -p "$start_dir"

for repo in itchyny/lightline.vim cohama/lexima.vim; do
  url="https://github.com/$repo"
  target="$start_dir/${repo##*/}"
  if [[ ! -e "$target" && ! -L "$target" ]]; then
    git clone "$url" "$target"
  elif [[ -L "$target" || ! -d "$target/.git" ||
          "$(git -C "$target" config --get remote.origin.url)" != "$url" ]]; then
    printf 'Skipping unmanaged plugin directory: %s\n' "$target" >&2
  elif [[ -n "$(git -C "$target" status --porcelain)" ]]; then
    printf 'Skipping plugin with local changes: %s\n' "$target" >&2
  else
    git -C "$target" pull --ff-only
  fi
done
