#!/usr/bin/env bash
# 按 Brewfile 安装软件（VS Code、Chrome、Rex、Tern、BetterDisplay、Claude、Claude Code、Codex、Codex CLI、UU 远程、RustDesk 等）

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

  local failed=""
  install_brewfile "$brewfile"

  # 让终端里可以使用 `code` 命令（cask 会自动链接，这里只做检查）
  if has code; then
    log_ok "VS Code 的 code 命令可用"
  fi
  remote_app_permissions "$remote_apps" "$before"
  # RustDesk 服务器配置：手动传的 RUSTDESK_CONFIG 优先，否则凭上报令牌去后台取
  RUSTDESK_CONFIG_SOURCE="环境变量 RUSTDESK_CONFIG"
  if [[ -z "$RUSTDESK_CONFIG" && -n "$INTAKE_TOKEN" ]]; then
    fetch_rustdesk_config
    RUSTDESK_CONFIG_SOURCE="后台「初始化机器」页面"
  fi
  if [[ -n "$RUSTDESK_CONFIG" ]]; then
    setup_rustdesk_server || failed="$failed RustDesk服务器配置"
  elif [[ -z "$INTAKE_TOKEN" ]]; then
    log_info "没有上报令牌，取不到 RustDesk 服务器配置，RustDesk 保持现有设置"
  fi
  if [[ "$RUSTDESK_SET_PASSWORD" == "1" ]]; then setup_rustdesk_password; fi

  if [[ -n "$failed" ]]; then
    die "以下软件安装失败：${failed}。网络恢复后可重试：./setup.sh --only apps"
  fi
  log_ok "软件安装完成"
}

# 解析 Brewfile，每行输出 "brew|名称" 或 "cask|名称"
brewfile_entries() {
  sed -n -E 's/^[[:space:]]*(brew|cask)[[:space:]]+"([^"]+)".*/\1|\2/p' "$1"
}

# 在伪终端中运行：输出同时写日志时 brew 会隐藏下载进度条，套一层伪终端让它照常显示
with_pty() {
  if has_tty; then script -q /dev/null "$@" </dev/tty; else "$@"; fi
}

# 逐个安装 Brewfile 中的软件，显示 [序号/总数] 和下载进度；失败的记入调用方的 failed 变量
install_brewfile() {
  local brewfile="$1" entries=() e kind name short i=0 n out rc
  while IFS= read -r e; do entries+=("$e"); done < <(brewfile_entries "$brewfile")
  n=${#entries[@]}

  local formulae casks
  formulae=" $(brew list --formula -1 2>/dev/null | tr '\n' ' ') "
  casks=" $(brew list --cask -1 2>/dev/null | tr '\n' ' ') "
  log_info "共 ${n} 个软件，未安装的需要下载，总量可能超过 1GB，请耐心等待"

  for e in "${entries[@]}"; do
    i=$((i + 1)); kind="${e%%|*}"; name="${e#*|}"; short="${name##*/}"
    if { [[ "$kind" == cask ]] && [[ "$casks" == *" $short "* ]]; } \
      || { [[ "$kind" == brew ]] && [[ "$formulae" == *" $short "* ]]; }; then
      log_ok "[$i/$n] $name 已安装"
      continue
    fi

    log_step "[$i/$n] 安装 $name"
    local args=(install)
    if [[ "$kind" == cask ]]; then args+=(--cask); fi
    args+=("$name")
    out="$(mktemp -t mac-setup-brew)"
    if with_pty brew "${args[@]}" 2>&1 | tee "$out"; then rc=0; else rc=$?; fi

    if (( rc == 0 )); then
      log_ok "[$i/$n] $name 安装完成"
    elif grep -q "already an App" "$out"; then
      # 应用已手动装在 /Applications（不是 brew 装的），能用就不算失败
      log_warn "[$i/$n] $name 已存在于 /Applications（非 Homebrew 安装），跳过"
    else
      log_err "[$i/$n] $name 安装失败（退出码 ${rc}）"
      failed="$failed $name"
    fi
    rm -f "$out"
  done
}

RUSTDESK_BIN=/Applications/RustDesk.app/Contents/MacOS/RustDesk
RUSTDESK_SERVICE=com.carriez.RustDesk_service

rustdesk_service_running() {
  launchctl print "system/$RUSTDESK_SERVICE" 2>/dev/null | grep -q "state = running"
}

# 凭上报令牌从后台取 RustDesk 服务器配置，取到就写进 RUSTDESK_CONFIG。取不到只提示，不算失败
fetch_rustdesk_config() {
  has curl || return 0
  local out code body cfg
  out="$(curl -sS -m 20 -H "x-intake-token: $INTAKE_TOKEN" "$INTAKE_URL" -w '\n%{http_code}' 2>/dev/null \
    || printf '\n000')"
  code="${out##*$'\n'}"; body="${out%$'\n'*}"
  case "$code" in
    200) ;;
    401) log_warn "上报令牌无效或已吊销，取不到 RustDesk 服务器配置"; return 0;;
    000) log_warn "连不上 ${INTAKE_URL}，取不到 RustDesk 服务器配置"; return 0;;
    *)   log_warn "取 RustDesk 服务器配置失败（HTTP ${code}）"; return 0;;
  esac
  cfg="$(printf '%s' "$body" | sed -n 's/.*"rustdeskConfig":"\([^"]*\)".*/\1/p')"
  if [[ -z "$cfg" ]]; then
    log_info "后台还没配置 RustDesk 服务器（「初始化机器」页面填写），RustDesk 保持现有设置"
    return 0
  fi
  RUSTDESK_CONFIG="$cfg"
}

# RustDesk 导出的配置串：JSON → URL 安全的 base64 → 整串倒序。
# 命令行导入按「不带补位 =」解码，所以导入前去掉空白和 =
rustdesk_config_normalize() { printf '%s' "$1" | tr -d '[:space:]='; }

# 解出 host，用于核对和显示（不显示 Key）
rustdesk_config_host() {
  local b64
  b64="$(printf '%s' "$1" | rev | tr '_-' '/+')"
  while (( ${#b64} % 4 )); do b64="${b64}="; done
  printf '%s' "$b64" | base64 -D 2>/dev/null \
    | LC_ALL=C sed -n 's/.*"host"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
}

# 导入 RUSTDESK_CONFIG（RustDesk 导出的服务器配置，手动传入或从后台取来），写入 ID / 中继 / API 服务器和 Key。
# 配置保存在 RustDesk 系统服务里，对机器上所有用户生效。失败返回 1，由调用方记入失败列表
setup_rustdesk_server() {
  [[ -x "$RUSTDESK_BIN" ]] || return 0
  if ! rustdesk_service_running; then
    log_warn "RustDesk 服务未运行，无法导入服务器配置：请打开 RustDesk 按提示启动服务后，执行 ./setup.sh --only apps"
    return 0
  fi

  local cfg want got
  cfg="$(rustdesk_config_normalize "$RUSTDESK_CONFIG")"
  want="$(rustdesk_config_host "$cfg")"
  sudo "$RUSTDESK_BIN" --config "$cfg" >/dev/null 2>&1 || true

  # 读回 ID 服务器核对：能解出 host 的要一致，解不出的至少要有值
  got="$(sudo "$RUSTDESK_BIN" --option custom-rendezvous-server 2>/dev/null | tail -n1)"
  if [[ -n "$got" && ( -z "$want" || "$got" == "$want" ) ]]; then
    log_ok "已导入 RustDesk 服务器配置：${got}（来自${RUSTDESK_CONFIG_SOURCE:-环境变量 RUSTDESK_CONFIG}）"
    log_info "控制端的 RustDesk 也要导入同一份配置，否则找不到这台机器"
  else
    log_err "导入 RustDesk 服务器配置失败（当前 ID 服务器：${got:-空}）。请确认配置是「导出服务器配置」得到的完整字符串"
    return 1
  fi
}

# 设置 RustDesk 永久密码（无人值守访问）。需要 RustDesk 的系统服务已在运行，且要 root 权限
setup_rustdesk_password() {
  [[ -x "$RUSTDESK_BIN" ]] || return 0
  if ! rustdesk_service_running; then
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
