#!/usr/bin/env bash
# 安装 Homebrew，并写入 shell 环境

apply_brew_mirror() {
  [[ "$USE_CN_MIRROR" == "1" ]] || return 0
  export HOMEBREW_BREW_GIT_REMOTE="https://mirrors.tuna.tsinghua.edu.cn/git/homebrew/brew.git"
  export HOMEBREW_CORE_GIT_REMOTE="https://mirrors.tuna.tsinghua.edu.cn/git/homebrew/homebrew-core.git"
  export HOMEBREW_API_DOMAIN="https://mirrors.tuna.tsinghua.edu.cn/homebrew-bottles/api"
  export HOMEBREW_BOTTLE_DOMAIN="https://mirrors.tuna.tsinghua.edu.cn/homebrew-bottles"
  export HOMEBREW_PIP_INDEX_URL="https://pypi.tuna.tsinghua.edu.cn/simple"
}

run_homebrew() {
  log_step "Homebrew"
  apply_brew_mirror
  load_brew

  if ! has brew; then
    local install_url="https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh"
    if [[ "$USE_CN_MIRROR" == "1" ]]; then
      # 国内网络优先用清华镜像的安装脚本
      local tmp; tmp="$(mktemp -d)"
      git clone --depth=1 https://mirrors.tuna.tsinghua.edu.cn/git/homebrew/install.git "$tmp/install"
      NONINTERACTIVE=1 /bin/bash "$tmp/install/install.sh"
      rm -rf "$tmp"
    else
      NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL "$install_url")"
    fi
    load_brew
    has brew || die "Homebrew 安装失败"
  else
    log_ok "已安装：$(brew --version | head -n1)"
  fi

  # 写入 ~/.zprofile，让新开的终端能找到 brew
  local brew_bin; brew_bin="$(command -v brew)"
  append_once "$SHELL_PROFILE" "mac-setup: homebrew" "eval \"\$($brew_bin shellenv)\""

  if [[ "$USE_CN_MIRROR" == "1" ]]; then
    append_once "$SHELL_PROFILE" "mac-setup: homebrew-mirror" \
"export HOMEBREW_API_DOMAIN=\"$HOMEBREW_API_DOMAIN\"
export HOMEBREW_BOTTLE_DOMAIN=\"$HOMEBREW_BOTTLE_DOMAIN\"
export HOMEBREW_BREW_GIT_REMOTE=\"$HOMEBREW_BREW_GIT_REMOTE\"
export HOMEBREW_CORE_GIT_REMOTE=\"$HOMEBREW_CORE_GIT_REMOTE\"
export HOMEBREW_PIP_INDEX_URL=\"$HOMEBREW_PIP_INDEX_URL\""
  fi

  brew analytics off >/dev/null 2>&1 || true
  log_ok "Homebrew 就绪"
}
