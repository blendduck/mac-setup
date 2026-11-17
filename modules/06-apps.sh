#!/usr/bin/env bash
# 按 Brewfile 安装软件（VS Code、Chrome 等）

run_apps() {
  log_step "安装 Brewfile 中的软件"
  load_brew
  has brew || die "未找到 brew，请先执行 homebrew 模块"

  local brewfile="$ROOT_DIR/Brewfile"
  [[ -f "$brewfile" ]] || die "找不到 $brewfile"

  # 已经手动装在 /Applications 的应用，cask 会报“already an App”，这里跳过而不是失败
  if ! brew bundle --file="$brewfile" --no-upgrade; then
    log_warn "部分软件安装失败（常见原因：应用已存在于 /Applications 但不是 brew 安装的），请查看上方输出"
  fi

  # 让终端里可以使用 `code` 命令（cask 会自动链接，这里只做检查）
  if has code; then
    log_ok "VS Code 的 code 命令可用"
  fi
  log_ok "软件安装完成"
}
