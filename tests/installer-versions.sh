#!/usr/bin/env bash
# docker run --rm --network none -v "$PWD:/repo:ro" ubuntu:24.04 bash /repo/tests/installer-versions.sh
set -euo pipefail
repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source <(sed '/^# オプション解析/,$d' "$repo_dir/installer.sh")
export HOME="$(mktemp -d)"
export TMPDIR="$HOME"
trap 'rm -rf -- "$HOME"' EXIT
trap 'printf "FAIL at line %s\n" "$LINENO" >&2' ERR

curl() {
  echo "$*" >> "$HOME/downloads"
  case "$2" in
    */nvm/releases/latest) echo '{"tag_name":"v1.2.3"}' ;;
    */v1.2.3/install.sh)
      cat <<'SCRIPT'
[[ "$NVM_INSTALL_VERSION" == v1.2.3 ]] || exit 1
echo 'nvm() { echo "nvm $*" >> "$HOME/actions"; }' > "$NVM_DIR/nvm.sh"
SCRIPT
      ;;
    */ubuntu2404/x86_64/) echo 'cuda-keyring_1.10-1_all.deb cuda-keyring_1.9-1_all.deb' ;;
    */cuda-keyring_1.10-1_all.deb) touch "$4" ;;
    *) return 22 ;;
  esac
}
jq() {
  [[ "$2" == .tag_name ]]
  sed -n 's/^{"tag_name":"\(.*\)"}$/\1/p'
}
npm() { echo "npm $*" >> "$HOME/actions"; }
sudo() { echo "$*" >> "$HOME/actions"; }

install_node_tools
install_node_tools
[[ "$(grep -cx 'nvm install --lts' "$HOME/actions")" == 2 ]]
[[ "$(grep -cx 'npm install --global pnpm@latest' "$HOME/actions")" == 2 ]]
echo 'PASS: latest nvm, Node LTS and pnpm on install and update'

: > "$HOME/downloads"
CPU_ARCH=aarch64 install_cuda_toolkit
[[ ! -s "$HOME/downloads" ]]
CPU_ARCH=x86_64 install_cuda_toolkit
grep -q '^dpkg -i .*/cuda-keyring_1.10-1_all.deb$' "$HOME/actions"
grep -qx 'apt install -y cuda-toolkit' "$HOME/actions"
[[ -z "$(find "$HOME" -name '*.deb')" ]]
echo 'PASS: ARM64 skip, Ubuntu repository, latest keyring and CUDA Toolkit'
