#!/usr/bin/env bash
# 安装 Xcode Command Line Tools（无交互方式，失败时退回到图形安装）

clt_installed() { xcode-select -p >/dev/null 2>&1 && [[ -x "$(xcode-select -p)/usr/bin/git" ]]; }

run_xcode_clt() {
  log_step "Xcode Command Line Tools"
  if clt_installed; then
    log_ok "已安装：$(xcode-select -p)"
    return 0
  fi

  # 与 Homebrew 安装脚本相同的做法：让 softwareupdate 列出 CLT 并静默安装
  local marker="/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress"
  sudo touch "$marker"
  log_info "正在查找 Command Line Tools 安装包..."
  local label
  label="$(softwareupdate -l 2>/dev/null \
    | grep -E '^\s*\* Label: Command Line Tools' \
    | sed -E 's/^.*Label: //' | sort -V | tail -n1)"

  if [[ -n "$label" ]]; then
    log_info "安装：${label}（可能需要几分钟）"
    sudo softwareupdate -i "$label" --verbose
    sudo xcode-select --switch /Library/Developer/CommandLineTools
  fi
  sudo rm -f "$marker"

  if ! clt_installed; then
    log_warn "静默安装失败，改用系统弹窗安装，请在弹出的窗口中点击“安装”"
    xcode-select --install 2>/dev/null || true
    until clt_installed; do sleep 10; done
  fi
  log_ok "Command Line Tools 安装完成"
}

# Apple Silicon 上安装 Rosetta 2（部分 x86 应用 / 安装包需要）
run_rosetta() {
  log_step "Rosetta 2"
  if [[ "$(uname -m)" != "arm64" ]]; then
    log_info "Intel 机型，无需安装"
    return 0
  fi
  if arch -x86_64 /usr/bin/true 2>/dev/null; then
    log_ok "已安装"
    return 0
  fi
  sudo softwareupdate --install-rosetta --agree-to-license
  log_ok "Rosetta 2 安装完成"
}
