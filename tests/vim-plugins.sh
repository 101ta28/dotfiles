#!/usr/bin/env bash
# Run with Git. All remotes are temporary local repositories.
set -euo pipefail
repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
root="$(mktemp -d)"
trap 'rm -rf -- "$root"' EXIT
export HOME="$root/home" GIT_CONFIG_NOSYSTEM=1 GIT_ALLOW_PROTOCOL=file
unset DOTFILES_DIR
mkdir -p "$HOME/.config/nvim" "$HOME/.cache/dpp"
ln -s "$repo_dir/.config/nvim/dpp.ts" "$HOME/.config/nvim/dpp.ts"
for repo in itchyny/lightline.vim cohama/lexima.vim; do
  git init -q -b main "$root/$repo"
  git -C "$root/$repo" -c user.name=Test -c user.email=test@example.org commit -qm initial --allow-empty
done
git config --global "url.file://$root/.insteadOf" https://github.com/
# Isolate the actual migration and sync calls from system provisioning.
sed '/^sudo apt update$/,$ { /dpp.ts\|sync-vim-plugins.sh/!d; }' "$repo_dir/installer.sh" > "$root/installer.sh"
run_installer() {
  bash "$root/installer.sh" --dotfiles-dir "$repo_dir"
}
run_installer
[[ ! -L "$HOME/.config/nvim/dpp.ts" && -d "$HOME/.cache/dpp" ]]
start="$HOME/.vim/pack/dotfiles/start"
[[ -d "$start/lightline.vim/.git" && -d "$start/lexima.vim/.git" ]]
ln -s "$root/custom" "$HOME/.config/nvim/dpp.ts"
touch "$start/lexima.vim/local"
for repo in itchyny/lightline.vim cohama/lexima.vim; do
  touch "$root/$repo/update"
  git -C "$root/$repo" add update
  git -C "$root/$repo" -c user.name=Test -c user.email=test@example.org commit -qm update
done
run_installer
[[ -f "$start/lightline.vim/update" && ! -e "$start/lexima.vim/update" ]]
[[ -f "$start/lexima.vim/local" && "$(readlink "$HOME/.config/nvim/dpp.ts")" == "$root/custom" ]]
echo 'PASS: installer migration, fast-forward and local edits'

# Start from a checkout that predates the plugin sync script.
upstream="$root/upstream"
checkout="$root/checkout"
git init -q -b main "$upstream"
cp "$repo_dir/update.sh" "$upstream/"
git -C "$upstream" add update.sh
git -C "$upstream" -c user.name=Test -c user.email=test@example.org commit -qm initial
git clone -q "$upstream" "$checkout"
install -m 755 "$root/installer.sh" "$upstream/installer.sh"
cp "$repo_dir/sync-vim-plugins.sh" "$upstream/"
git -C "$upstream" add installer.sh sync-vim-plugins.sh
git -C "$upstream" -c user.name=Test -c user.email=test@example.org commit -qm migration

ln -sfn "$checkout/.config/nvim/dpp.ts" "$HOME/.config/nvim/dpp.ts"
mv "$start/lightline.vim" "$root/previous-lightline"
mv "$start/lexima.vim/local" "$root/local"
"$checkout/update.sh"
[[ ! -L "$HOME/.config/nvim/dpp.ts" && -d "$HOME/.cache/dpp" ]]
[[ -f "$start/lightline.vim/update" && -f "$start/lexima.vim/update" ]]
git -C "$start/lightline.vim" remote set-url origin "$root/unrelated"
"$checkout/update.sh"
[[ "$(git -C "$start/lightline.vim" remote get-url origin)" == "$root/unrelated" ]]
echo 'PASS: updater migration, missing plugin, fast-forward and unrelated remote'
