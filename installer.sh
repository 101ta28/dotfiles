#!/bin/bash

set -e

# =============================================================================
# 設定
# =============================================================================
DFILE_PATH="${DOTFILES_DIR:-$HOME/.dfiles}"
DPP_DIR="$HOME/.cache/dpp"
CPU_ARCH="$(uname -m)"
case "$CPU_ARCH" in
  amd64) CPU_ARCH=x86_64 ;;
  arm64) CPU_ARCH=aarch64 ;;
esac

# バージョン情報
NVM_VERSION="v0.40.2"
PNPM_VERSION="latest-11"
DENO_MIN_VERSION="2.3.0"
NEOVIM_MIN_VERSION="0.11.3"

# カラー出力用
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

# =============================================================================
# ユーティリティ関数
# =============================================================================
log_info() {
  printf "${BLUE}[INFO]${NC} %s\n" "$1"
}

log_success() {
  printf "${GREEN}[SUCCESS]${NC} %s\n" "$1"
}

log_warn() {
  printf "${YELLOW}[WARN]${NC} %s\n" "$1"
}

log_error() {
  printf "${RED}[ERROR]${NC} %s\n" "$1" >&2
}

supports_arch() {
  local tool="$1" arch
  shift
  for arch in "$@"; do
    if [[ "$CPU_ARCH" == "$arch" ]]; then
      return 0
    fi
  done
  log_warn "Skipping $tool: no installer for Linux $CPU_ARCH"
  return 1
}

# Gitリポジトリをクローンする汎用関数
clone_repo() {
  local repo_url="$1"
  local target_dir="$2"
  local repo_name="$3"
  
  if [ ! -d "$target_dir" ]; then
    log_info "Installing $repo_name..."
    git clone "$repo_url" "$target_dir"
    log_success "$repo_name installed"
  else
    log_info "$repo_name already installed"
  fi
}

# シンボリックリンクを作成する関数
create_symlink() {
  local source="$1"
  local target="$2"
  
  # 同じ内容の既存ファイルは管理対象のシンボリックリンクへ安全に移行する
  if [ -e "$target" ] && [ ! -L "$target" ]; then
    if cmp -s "$source" "$target"; then
      rm "$target"
      ln -s "$source" "$target"
      log_info "Replaced matching file with symlink: $target"
    else
      log_warn "File exists and is not a symlink: $target"
    fi
  else
    ln -sf "$source" "$target"
  fi
}

# このリポジトリが作成した古いシンボリックリンクだけを削除する
remove_managed_symlink() {
  local target="$1"
  local managed_source="$2"

  if [ -L "$target" ] && [ "$(readlink "$target")" = "$managed_source" ]; then
    rm "$target"
    log_info "Removed obsolete symlink: $target"
  fi
}

# コマンドの存在をチェックする関数
command_exists() {
  command -v "$1" >/dev/null 2>&1
}

# Jujutsu本体と、個人用にコピーする初期設定を用意する
install_jujutsu() {
  local template="$DFILE_PATH/.config/jj/config.toml.template"
  local config_path bin_dir cargo_root installed_crates
  local root_args=()

  # Inspect the jj selected by the caller, before provisioning changed PATH.
  if [[ -n "${1:-}" ]]; then
    bin_dir="$(cd -P -- "$(dirname -- "$1")" && pwd)" || return $?
    cargo_root="${bin_dir%/bin}"
    if [[ "$bin_dir" == */bin && -f "$cargo_root/.crates.toml" ]]; then
      installed_crates="$(cargo install --list --root "$cargo_root")" || return $?
      # Only stable crates.io releases have this header. The indented lines list their binaries.
      if awk '
        /^[^[:space:]]/ { release = ($0 ~ /^jj-cli v[0-9]+\.[0-9]+\.[0-9]+:$/) }
        release && $1 == "jj" { found = 1 }
        END { exit !found }
      ' <<< "$installed_crates"; then
        root_args=(--root "$cargo_root")
      fi
    fi
  fi

  if ! command_exists "jj" || (( ${#root_args[@]} )); then
    supports_arch "Jujutsu release" x86_64 aarch64 || return 0
    if ! command_exists "cargo-binstall"; then
      log_info "Installing cargo-binstall..."
      cargo install cargo-binstall --locked || return $?
    fi
    log_info "Checking for the latest Jujutsu release..."
    cargo binstall --strategies crate-meta-data "${root_args[@]}" jj-cli --no-confirm || return $?
    log_success "Jujutsu is up to date"
  else
    log_info "Jujutsu already installed"
  fi

  if [ ! -f "$template" ]; then
    log_info "Jujutsu configuration template not found, skipping"
    return
  fi

  if ! config_path="$(jj config path --user)"; then
    log_warn "Could not determine Jujutsu user config path, skipping template"
    return
  fi

  # 複数の設定パスや既存のファイル・ディレクトリはそのまま使う。
  if [[ -z "$config_path" || "$config_path" == *$'\n'* ]] ||
     [ -e "$config_path" ] || [ -L "$config_path" ]; then
    log_info "Jujutsu configuration already exists or uses multiple paths, preserving it"
    return
  fi

  mkdir -p "$(dirname "$config_path")"
  cp "$template" "$config_path"
  log_success "Jujutsu configuration created from template: $config_path"
}

# WSLでWindows側のコマンドをLinux版として誤検出しないようにする
linux_command_exists() {
  local command_path

  command_path="$(command -v "$1" 2>/dev/null)" || return 1
  case "$command_path" in
    /mnt/[a-zA-Z]/*) return 1 ;;
    *) return 0 ;;
  esac
}

# ログインシェルを、このリポジトリの設定を読み込むZshへ切り替える
configure_default_shell() {
  local current_user
  local current_shell
  local zsh_path

  current_user="$(id -un)"
  zsh_path="$(command -v zsh)"
  current_shell="$(getent passwd "$current_user" | cut -d: -f7)"

  if [ -n "$current_shell" ] &&
     [ "$(readlink -f "$current_shell")" = "$(readlink -f "$zsh_path")" ]; then
    log_info "Zsh is already the default shell"
    return
  fi

  log_info "Setting Zsh as the default shell for $current_user..."
  sudo chsh -s "$zsh_path" "$current_user"
  log_success "Default shell changed to Zsh"
}

# 宣言ファイルにあるAgent Skillsをユーザー領域へ復元する
sync_agent_skills() {
  local manifest="$DFILE_PATH/.config/agents/skills.txt"
  local skills_source="$DFILE_PATH/.config/agents/skills"
  local source
  local skill
  local extra
  local skill_dir
  local index
  local warned_no_npx=false
  local sources=()
  local skills=()
  local -A seen_skills=()

  if [ ! -f "$manifest" ]; then
    log_info "Agent Skills manifest not found, skipping"
    return
  fi

  # 一覧全体を検証してから、インストールとコピーを開始する。
  while read -r source skill extra || [ -n "${source:-}" ]; do
    case "$source" in
      ""|\#*) continue ;;
    esac

    if [ -z "$skill" ] || [ -n "$extra" ]; then
      log_error "Invalid Agent Skills entry: $source ${skill:-} ${extra:-}"
      return 1
    fi

    if [[ ! "$skill" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]]; then
      log_error "Invalid Agent Skill name: $skill"
      return 1
    fi
    if [ -n "${seen_skills[$skill]:-}" ]; then
      log_error "Duplicate Agent Skill: $skill"
      return 1
    fi

    skill_dir="$skills_source/$skill"
    if [ "$source" = local ] || [ -d "$skill_dir" ]; then
      if [ ! -f "$skill_dir/SKILL.md" ]; then
        log_error "Agent Skill entrypoint not found: $skill_dir/SKILL.md"
        return 1
      fi
    fi

    seen_skills[$skill]=1
    sources+=("$source")
    skills+=("$skill")
  done < "$manifest"

  log_info "Syncing Agent Skills..."
  for index in "${!skills[@]}"; do
    source="${sources[$index]}"
    skill="${skills[$index]}"
    skill_dir="$skills_source/$skill"

    if [ "$source" != local ]; then
      if command_exists "npx"; then
        log_info "Installing Agent Skill: $source ($skill)"
        # An explicit target avoids selecting project-only PromptScript.
        npx --yes skills add "$source" --skill "$skill" --agent codex -g -y || return $?
      elif [ "$warned_no_npx" = false ]; then
        log_warn "npx not found, skipping external Agent Skills installation"
        warned_no_npx=true
      fi
    fi

    # 外部スキルの導入後に同名のローカルファイルを重ね、独自変更を復元する。
    if [ -d "$skill_dir" ]; then
      log_info "Copying local Agent Skill files: $skill"
      mkdir -p "$HOME/.agents/skills/$skill" || return $?
      cp -R "$skill_dir/." "$HOME/.agents/skills/$skill/" || return $?
    fi
  done

  if [ "$warned_no_npx" = true ]; then
    log_warn "Agent Skills local files synced; external installation was skipped"
  else
    log_success "Agent Skills synced"
  fi
}

# このリポジトリで管理するCodex設定・指示書・実行ルールをユーザー領域へ同期する
sync_codex_config() {
  local codex_source="$DFILE_PATH/.config/.codex"
  local obsolete_manifest="$codex_source/obsolete-paths.txt"
  local obsolete_path
  local obsolete_target
  local extra
  local rule_file

  if [ ! -d "$codex_source" ]; then
    log_info "Codex configuration not found, skipping"
    return
  fi

  log_info "Syncing Codex configuration, instructions and rules..."
  mkdir -p "$HOME/.codex/rules"

  if [ -f "$codex_source/config.toml" ]; then
    uv run --script "$DFILE_PATH/sync-codex-config.py" \
      "$codex_source/config.toml" "$HOME/.codex/config.toml" || return $?
  fi

  if [ -f "$obsolete_manifest" ]; then
    while read -r obsolete_path extra || [ -n "${obsolete_path:-}" ]; do
      case "$obsolete_path" in
        ""|\#*) continue ;;
      esac

      if [ -n "$extra" ]; then
        log_error "Invalid obsolete Codex path: $obsolete_path $extra"
        return 1
      fi

      case "$obsolete_path" in
        .codex/*|.agents/skills/*) ;;
        *)
          log_error "Obsolete Codex path must stay inside .codex or .agents/skills: $obsolete_path"
          return 1
          ;;
      esac

      case "/$obsolete_path/" in
        */../*)
          log_error "Obsolete Codex path must not contain '..': $obsolete_path"
          return 1
          ;;
      esac

      obsolete_target="$HOME/$obsolete_path"
      if [ -e "$obsolete_target" ] || [ -L "$obsolete_target" ]; then
        rm -rf -- "$obsolete_target"
        log_info "Removed obsolete Codex path: $obsolete_target"
      fi
    done < "$obsolete_manifest"
  fi

  if [ -f "$codex_source/AGENTS.md" ]; then
    cp "$codex_source/AGENTS.md" "$HOME/.codex/AGENTS.md"
  fi

  install -D -m 0755 "$codex_source/bin/agent-browser-inspect" "$HOME/.local/bin/agent-browser-inspect"

  for rule_file in "$codex_source"/rules/*.rules; do
    if [ ! -f "$rule_file" ]; then
      continue
    fi

    cp "$rule_file" "$HOME/.codex/rules/"
  done

  log_success "Codex configuration, instructions and rules updated"
}

# curlでインストールする汎用関数（第5引数でシェルを指定可）
install_via_curl() {
  local tool_name="$1"
  local install_url="$2"
  local check_command="$3"
  local install_args="${4:-}"
  local shell_bin="${5:-sh}"  # デフォルトはsh

  if ! command_exists "$check_command"; then
    log_info "Installing $tool_name..."
    if [ -n "$install_args" ]; then
      curl -fsSL "$install_url" | $shell_bin -s -- $install_args
    else
      curl -fsSL "$install_url" | $shell_bin
    fi
    log_success "$tool_name installed"
  else
    log_info "$tool_name already installed"
  fi
}

# ブラウザー本体と依存ライブラリを、Agent Skillsより先に用意する。
install_browser_tools() {
  supports_arch "agent-browser and terminal-browser" x86_64 aarch64 || return 0
  if ! linux_command_exists "agent-browser"; then
    if ! linux_command_exists "npm"; then
      log_error "npm is required to install agent-browser"
      return 1
    fi
    log_info "Installing agent-browser..."
    npm install --global agent-browser || return $?
    log_success "agent-browser installed"
  else
    log_info "agent-browser already installed"
  fi

  # CLIだけ導入済みの場合や、前回のダウンロード失敗時にも復旧する。
  if supports_arch "Chrome for Testing (agent-browser install --with-deps)" x86_64; then
    agent-browser install --with-deps || return $?
  fi

  export PATH="${XDG_BIN_HOME:-$HOME/.local/bin}:$PATH"
  if ! linux_command_exists "terminal-browser"; then
    log_info "Installing terminal-browser..."
    # 配信元の失敗を空のbash入力による成功として扱わない。
    (set -o pipefail; curl -fsSL https://terminal-browser.sh/install | bash) || return $?
    terminal-browser --version || return $?
    log_success "terminal-browser installed"
  else
    log_info "terminal-browser already installed"
  fi
}

# =============================================================================
# オプション解析
# =============================================================================
INSTALL_GPU=false
JJ_UPDATE_PATH=""

# 引数解析
while [[ $# -gt 0 ]]; do
  case $1 in
    --gpu)
      INSTALL_GPU=true
      shift
      ;;
    --update-jj)
      JJ_UPDATE_PATH="$(type -P jj || true)"
      shift
      ;;
    --dotfiles-dir)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        log_error "--dotfiles-dir requires a path"
        exit 1
      fi
      DFILE_PATH="$2"
      shift 2
      ;;
    --help|-h)
      echo "Usage: $0 [OPTIONS]"
      echo "Options:"
      echo "  --gpu     Install GPU/CUDA development tools and enable CUDA shell paths"
      echo "  --update-jj  Update the active Cargo-installed Jujutsu release (used by update.sh)"
      echo "  --dotfiles-dir PATH"
      echo "            Use an existing dotfiles checkout (used by update.sh)"
      echo "  --help    Show this help message"
      exit 0
      ;;
    *)
      log_error "Unknown option: $1"
      exit 1
      ;;
  esac
done

# =============================================================================
# メイン処理
# =============================================================================
sudo apt update
sudo apt install -y curl git build-essential zsh

configure_default_shell

# dotfiles リポジトリがなければ clone
clone_repo "https://github.com/101ta28/dotfiles.git" "$DFILE_PATH" "dotfiles"

if [ ! -f "$DFILE_PATH/.zshrc" ]; then
  log_error "Invalid dotfiles directory: $DFILE_PATH"
  exit 1
fi
DFILE_PATH="$(cd "$DFILE_PATH" && pwd)"

# prezto インストール
if [ ! -d "${ZDOTDIR:-$HOME}/.zprezto" ]; then
  log_info "Installing prezto..."
  git clone --recursive https://github.com/sorin-ionescu/prezto.git "${ZDOTDIR:-$HOME}/.zprezto"
  log_success "prezto installed"
else
  log_info "prezto already installed"
fi

# シンボリックリンク作成
log_info "Creating symbolic links..."

# Zsh関連の設定ファイル
ZSH_CONFIGS=".zshrc .zpreztorc .zlogin .zlogout .zprofile .zshenv"
for config in $ZSH_CONFIGS; do
  if [ -f "$DFILE_PATH/$config" ]; then
    create_symlink "$DFILE_PATH/$config" "$HOME/$config"
  fi
done

# その他の設定ファイル
create_symlink "$DFILE_PATH/.profile" "$HOME/.profile"

# .gitconfig を .gitconfig.template からコピー
if [ -f "$DFILE_PATH/.gitconfig.template" ] && [ ! -f "$HOME/.gitconfig" ]; then
  log_info "Creating .gitconfig from template..."
  cp "$DFILE_PATH/.gitconfig.template" "$HOME/.gitconfig"
  log_success ".gitconfig created from template"
else
  log_info ".gitconfig already exists or template not found"
fi

# Neovim 設定
mkdir -p ~/.config/nvim
create_symlink "$DFILE_PATH/init.vim" "$HOME/.config/nvim/init.vim"
create_symlink "$DFILE_PATH/.config/nvim/dpp.ts" "$HOME/.config/nvim/dpp.ts"
remove_managed_symlink "$HOME/.config/nvim/dein.toml" "$DFILE_PATH/.config/nvim/dein.toml"
remove_managed_symlink "$HOME/.config/nvim/dein_lazy.toml" "$DFILE_PATH/.config/nvim/dein_lazy.toml"

# Herdr 設定
bash "$DFILE_PATH/sync-herdr.sh"

# Ghostty 設定
mkdir -p "$HOME/.config/ghostty"
create_symlink "$DFILE_PATH/.config/ghostty/config.ghostty" "$HOME/.config/ghostty/config.ghostty"


# Vim 設定
create_symlink "$DFILE_PATH/init.vim" "$HOME/.vimrc"

# undo ディレクトリ
mkdir -p ~/.local/share/nvim/undo

log_success "Symbolic links created"

# =============================================================================
# dpp.vim をセットアップ
# =============================================================================
log_info "Setting up dpp.vim bootstrap repositories..."
mkdir -p "$DPP_DIR/repos/github.com/Shougo" "$DPP_DIR/repos/github.com/vim-denops"
clone_repo "https://github.com/Shougo/dpp.vim" "$DPP_DIR/repos/github.com/Shougo/dpp.vim" "dpp.vim"
clone_repo "https://github.com/vim-denops/denops.vim" "$DPP_DIR/repos/github.com/vim-denops/denops.vim" "denops.vim"
clone_repo "https://github.com/Shougo/dpp-ext-installer" "$DPP_DIR/repos/github.com/Shougo/dpp-ext-installer" "dpp-ext-installer"
clone_repo "https://github.com/Shougo/dpp-protocol-git" "$DPP_DIR/repos/github.com/Shougo/dpp-protocol-git" "dpp-protocol-git"

# =============================================================================
# パッケージインストール (Ubuntu専用)
# =============================================================================
log_info "Installing system packages..."
sudo apt install -y unzip ca-certificates jq ripgrep fzf neovim kleopatra

if command_exists "nvim"; then
  nvim_version="$(nvim --version | awk 'NR == 1 { sub(/^v/, "", $2); print $2 }')"
  if ! dpkg --compare-versions "$nvim_version" ge "$NEOVIM_MIN_VERSION"; then
    log_warn "dpp.vim requires Neovim ${NEOVIM_MIN_VERSION}+; installed version is ${nvim_version}"
  fi
fi

# =============================================================================
# 開発ツールのインストール
# =============================================================================

# Deno (dpp.vim / denops.vim)
export DENO_INSTALL="$HOME/.deno"
export PATH="$DENO_INSTALL/bin:$PATH"
if supports_arch "Deno" x86_64 aarch64; then
  if ! command_exists "deno" ||
     ! dpkg --compare-versions "$(deno --version | awk 'NR == 1 { print $2 }')" ge "$DENO_MIN_VERSION"; then
    log_info "Installing Deno ${DENO_MIN_VERSION}+ for dpp.vim..."
    curl -fsSL https://deno.land/install.sh | sh
    log_success "Deno installed"
  else
    log_info "Compatible Deno already installed"
  fi
fi

# nvm + node
if [ ! -d "$HOME/.nvm" ]; then
  log_info "Installing NVM..."
  curl -o- "https://raw.githubusercontent.com/nvm-sh/nvm/${NVM_VERSION}/install.sh" | bash
  log_success "NVM installed"
fi

# NVMを読み込んでNode.jsをインストール
export NVM_DIR="$HOME/.nvm"
if [ -s "$NVM_DIR/nvm.sh" ]; then
  . "$NVM_DIR/nvm.sh"
  log_info "Installing Node.js (LTS)..."
  nvm install --lts
  log_success "Node.js installed"
fi

# pnpm
if command_exists "npm"; then
  if ! linux_command_exists "pnpm"; then
    log_info "Installing pnpm (${PNPM_VERSION})..."
    npm install --global "pnpm@${PNPM_VERSION}"
    log_success "pnpm installed"
  else
    log_info "pnpm already installed"
  fi
else
  log_warn "npm not found, skipping pnpm installation"
fi

# Browser tools (including Linux browser dependencies)
install_browser_tools

# uv runs the TOML merge with the version of tomlkit declared in the script.
install_via_curl "uv" "https://astral.sh/uv/install.sh" "uv"

# Codex configuration and Agent Skills
sync_codex_config
sync_agent_skills

# Rust
install_via_curl "Rust" "https://sh.rustup.rs" "rustc" "-y"
export PATH="$HOME/.cargo/bin:$PATH"

# Jujutsu
install_jujutsu "$JJ_UPDATE_PATH"

# GitHub CLI
if ! command_exists "gh"; then
  log_info "Installing GitHub CLI..."
  (command_exists wget || sudo apt install wget -y)
  sudo mkdir -p -m 755 /etc/apt/keyrings
  wget -nv -O- https://cli.github.com/packages/githubcli-archive-keyring.gpg |
    sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg > /dev/null
  sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" |
    sudo tee /etc/apt/sources.list.d/github-cli.list > /dev/null
  sudo apt update
  sudo apt install gh -y
  log_success "GitHub CLI installed"
else
  log_info "GitHub CLI already installed"
fi

# lsd
if ! command_exists "lsd"; then
  if command_exists "cargo"; then
    log_info "Installing lsd via cargo..."
    cargo install lsd
    log_success "lsd installed"
  else
    log_info "Installing lsd via apt..."
    sudo apt install -y lsd
    log_success "lsd installed"
  fi
else
  log_info "lsd already installed"
fi

# Codex CLI
if supports_arch "Codex CLI" x86_64 aarch64; then
  log_info "Installing or updating Codex CLI..."
  (
    set -o pipefail
    curl -fsSL https://chatgpt.com/codex/install.sh | sh
  )
  log_success "Codex CLI installed or updated"
fi

# bun（bashでインストールするように変更）
if [ ! -d "$HOME/.bun" ] && supports_arch "Bun" x86_64 aarch64; then
  install_via_curl "Bun" "https://bun.sh/install" "dummy" "" "bash"  # bashで実行
fi

# Herdr
if supports_arch "Herdr" x86_64 aarch64; then
  install_via_curl "Herdr" "https://herdr.dev/install.sh" "herdr"
fi


# =============================================================================
# GPU/CUDA 開発ツールのインストール (オプション)
# =============================================================================
if [ "$INSTALL_GPU" = true ]; then
  log_info "Installing GPU/CUDA development tools..."
  
  # NVIDIA Container Toolkit (Docker with GPU support)
  if ! command_exists "nvidia-container-runtime"; then
    log_info "Installing NVIDIA Container Toolkit..."
    distribution=$(. /etc/os-release;echo $ID$VERSION_ID) \
      && curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg \
      && curl -s -L https://nvidia.github.io/libnvidia-container/$distribution/libnvidia-container.list | \
        sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | \
        sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list
    sudo apt update
    sudo apt install -y nvidia-container-toolkit
    log_success "NVIDIA Container Toolkit installed"
  else
    log_info "NVIDIA Container Toolkit already installed"
  fi
  
  # CUDA Toolkit (development version)
  if command_exists "nvcc"; then
    log_info "CUDA Toolkit already installed"
  elif supports_arch "CUDA Toolkit (Ubuntu 22.04 x86_64 repository)" x86_64; then
    log_info "Installing CUDA Toolkit..."
    wget https://developer.download.nvidia.com/compute/cuda/repos/ubuntu2204/x86_64/cuda-keyring_1.1-1_all.deb
    sudo dpkg -i cuda-keyring_1.1-1_all.deb
    sudo apt update
    sudo apt install -y cuda-toolkit-12-6
    rm cuda-keyring_1.1-1_all.deb
    log_success "CUDA Toolkit installed"
  fi
  
  create_symlink "$DFILE_PATH/.zshrc.gpu" "$HOME/.zshrc.gpu"

  log_success "GPU/CUDA setup finished."
  echo ""
  log_info "Note: You may need to restart your system for GPU drivers to work properly."
  log_info "To verify CUDA installation, run: nvidia-smi"
fi

# =============================================================================
# 完了メッセージ
# =============================================================================
echo ""
log_success "Setup complete!"
echo ""
echo "Launch Vim or Neovim. dpp.vim will generate state and install plugins defined in dpp.ts."
echo ""
echo "To configure your personal Git and Jujutsu settings, run:"
echo "  bash -c \"\$(curl -fsSL https://raw.githubusercontent.com/101ta28/dotfiles/main/setup-user.sh)\""
echo "  or: ./setup-user.sh"
echo ""
log_warn "IMPORTANT: Please restart your shell or run 'source ~/.zshrc' to apply changes."
echo "  exec zsh  # or restart your terminal"
