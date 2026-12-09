#!/usr/bin/env bash
# 按 Brewfile 安装软件（VS Code、Chrome、Rex、BetterDisplay、Claude、Claude Code、Codex、Codex CLI、UU 远程、RustDesk 等）

run_apps() {
  log_step "安装 Brewfile 中的软件"
  load_brew
  has brew || die "未找到 brew，请先执行 homebrew 模块"

  local brewfile="$ROOT_DIR/Brewfile"
  [[ -f "$brewfile" ]] || die "找不到 $brewfile"

  # 记录安装前已有的远程控制软件，用于判断是否首次安装
  local remote_apps="$REMOTE_APPS"
  local before="" item
  for item in $remote_apps; do
    [[ -d "/Applications/$item" ]] && before="$before $item"
  done

  # 已经手动装在 /Applications 的应用，cask 会报“already an App”，这里跳过而不是失败
  if ! brew bundle --file="$brewfile" --no-upgrade; then
    log_warn "部分软件安装失败（常见原因：应用已存在于 /Applications 但不是 brew 安装的），请查看上方输出"
  fi

  # 让终端里可以使用 `code` 命令（cask 会自动链接，这里只做检查）
  if has code; then
    log_ok "VS Code 的 code 命令可用"
  fi
  remote_app_permissions "$remote_apps" "$before"
  if [[ "$RUSTDESK_SET_PASSWORD" == "1" ]]; then setup_rustdesk_password; fi
  log_ok "软件安装完成"
}

RUSTDESK_BIN=/Applications/RustDesk.app/Contents/MacOS/RustDesk
RUSTDESK_SERVICE=com.carriez.RustDesk_service

# 设置 RustDesk 永久密码（无人值守访问）。需要 RustDesk 的系统服务已在运行，且要 root 权限
setup_rustdesk_password() {
  [[ -x "$RUSTDESK_BIN" ]] || return 0
  if ! launchctl print "system/$RUSTDESK_SERVICE" 2>/dev/null | grep -q "state = running"; then
    log_warn "RustDesk 服务未运行，无法设置永久密码：请打开 RustDesk 按提示启动服务后，执行 ./setup.sh --only apps"
    return 0
  fi

  local pw="${RUSTDESK_PASSWORD:-}" pw2
  if [[ -z "$pw" ]] && has_tty; then
    while true; do
      pw="$(read_secret "RustDesk 永久密码（留空跳过）: ")"
      [[ -n "$pw" ]] || break
      pw2="$(read_secret "再输入一次: ")"
      [[ "$pw" == "$pw2" ]] && break
      log_warn "两次输入不一致，请重试"
    done
  fi
  if [[ -z "$pw" ]]; then
    log_info "未设置 RustDesk 永久密码（之后可在 RustDesk 设置 → 安全 中设置）"
    return 0
  fi

  local out
  out="$(sudo "$RUSTDESK_BIN" --password "$pw" 2>&1 || true)"
  pw=""; pw2=""
  if [[ "$out" == *Done* ]]; then
    log_ok "已设置 RustDesk 永久密码"
  else
    printf '%s\n' "$out" | sed 's/^/        /' >&2
    die "设置 RustDesk 永久密码失败，请在 RustDesk 设置 → 安全 中手动设置"
  fi
}

# 远程控制软件需要「屏幕录制」和「辅助功能」权限才能被看到和控制。
# macOS 不允许脚本授予这两项（MDM 也只能预授权辅助功能），只能引导手动开启。
remote_app_permissions() {
  local remote_apps="$1" before="$2" app newly=""
  for app in $remote_apps; do
    [[ -d "/Applications/$app" ]] || continue
    [[ " $before " == *" $app "* ]] || newly="$newly $app"
  done
  [[ -n "$newly" ]] || return 0

  log_warn "新安装了远程控制软件：$newly"
  log_warn "请在「系统设置 → 隐私与安全性」中为它们打开以下权限，否则远程只能看到黑屏或无法操作："
  log_info "  · 屏幕与系统录音（屏幕录制）——顺便把「终端」也打开，最后截图「关于本机」要用"
  log_info "  · 辅助功能"
  log_info "并在各软件里开启开机自启 / 无人值守访问（UU 远程：登录账号并开启设备免验证）"

  for app in $newly; do open -a "/Applications/$app" 2>/dev/null || true; done
  open "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture" 2>/dev/null || true
  if has_tty; then
    read -r -p "    授权完成后按回车继续..." _ </dev/tty || true
  fi
  open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility" 2>/dev/null || true
  if has_tty; then
    read -r -p "    授权完成后按回车继续..." _ </dev/tty || true
  fi
}

# 检查远程控制软件：是否已安装、系统服务是否在运行（reset.sh 重建账户后复查用）
check_remote_apps() {
  log_step "远程控制软件"
  local app label bad=0
  for app in $REMOTE_APPS; do
    if [[ -d "/Applications/$app" ]]; then
      log_ok "已安装 $app"
    else
      log_err "未安装 $app"; bad=1
    fi
  done
  for label in $REMOTE_DAEMONS; do
    if launchctl print "system/$label" 2>/dev/null | grep -q "state = running"; then
      log_ok "服务运行中：$label"
    else
      log_err "服务未运行：${label}（请打开对应软件检查无人值守 / 系统服务设置）"; bad=1
    fi
  done
  log_info "新账户首次登录后，请用远程软件实际连一次，确认能看到画面并能操作"
  (( bad == 0 )) || die "远程控制软件检查未通过"
}
