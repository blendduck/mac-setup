#!/usr/bin/env bash
# 系统设置：关闭自动更新、屏保、时间机器、Spotlight 索引（可选，默认不关）；检查激活锁；记录 Wi-Fi/蓝牙基线
# 另含 reset.sh 用的 clean_wifi / clean_bluetooth

SU_PLIST=/Library/Preferences/com.apple.SoftwareUpdate

# 关闭自动更新，避免夜里自动安装后重启、打断租用者
# 保留“自动检查”和 XProtect 等安全数据更新（不需要重启）
disable_auto_update() {
  sudo defaults write "$SU_PLIST" AutomaticCheckEnabled -bool true
  sudo defaults write "$SU_PLIST" AutomaticDownload -bool false
  sudo defaults write "$SU_PLIST" AutomaticallyInstallMacOSUpdates -bool false
  sudo defaults write "$SU_PLIST" CriticalUpdateInstall -bool false   # 安全响应 / 系统文件，可能要求重启
  sudo defaults write "$SU_PLIST" ConfigDataInstall -bool true        # XProtect 等安全数据，无需重启
  sudo defaults write /Library/Preferences/com.apple.commerce AutoUpdate -bool false  # App Store 应用
  [[ "$(defaults read "$SU_PLIST" AutomaticallyInstallMacOSUpdates 2>/dev/null)" == "0" ]] \
    || die "关闭自动更新失败"
  log_ok "已关闭自动下载和自动安装更新（系统更新 / 安全响应 / App Store）"
}

# 关闭屏保（每个用户单独设置，这里是当前管理员和登录窗口；租用者在 user 模块中设置）
disable_screensaver() {
  defaults -currentHost write com.apple.screensaver idleTime -int 0
  sudo defaults write /Library/Preferences/com.apple.screensaver loginWindowIdleTime -int 0
  log_ok "已关闭屏保（${USER}、登录窗口）"
}

disable_timemachine() {
  if sudo tmutil disable 2>/dev/null; then
    log_ok "已关闭时间机器自动备份"
  else
    log_warn "关闭时间机器失败（可能需要给终端“完全磁盘访问权限”），请在「系统设置 → 通用 → 时间机器」中确认"
  fi
}

# 所有卷的索引状态里都没有 "enabled" 才算关闭（系统卷 / 和数据卷 /System/Volumes/Data 是分开的）
spotlight_all_off() { ! sudo mdutil -a -s 2>&1 | grep -qi "indexing enabled"; }

disable_spotlight() {
  if spotlight_all_off; then
    log_ok "Spotlight 索引已关闭"
    return 0
  fi
  local out rc=0
  out="$(sudo mdutil -a -i off 2>&1)" || rc=$?
  if spotlight_all_off; then
    log_ok "已关闭 Spotlight 索引"
    return 0
  fi
  log_err "关闭 Spotlight 索引失败（mdutil 退出码 ${rc}），mdutil 输出："
  printf '%s\n' "$out" | sed 's/^/        /' >&2
  log_err "当前各卷状态："
  sudo mdutil -a -s 2>&1 | sed 's/^/        /' >&2
  die "Spotlight 索引仍在开启"
}

# 激活锁：有人用 Apple 账户开启了「查找我的 Mac」时为 Enabled
activation_lock_enabled() {
  system_profiler -json SPHardwareDataType 2>/dev/null | grep -q '"activation_lock_enabled"'
}

check_activation_lock() {
  if activation_lock_enabled; then
    log_warn "本机已开启激活锁（某个 Apple 账户打开了「查找我的 Mac」）"
    log_warn "若不是公司账户开启的，请让开启者在「系统设置 → Apple 账户 → iCloud → 查找」中关闭，否则机器可能被锁定"
  else
    log_ok "激活锁未开启"
  fi
}

# ---- Wi-Fi / 蓝牙基线 ----
# setup 时记录管理员保存的 Wi-Fi 和配对的蓝牙设备；reset 时只清理基线之外的（即租用者添加的）

wifi_device() {
  networksetup -listallhardwareports 2>/dev/null | awk '/^Hardware Port: Wi-Fi/{getline; print $2; exit}'
}
wifi_networks() {
  networksetup -listpreferredwirelessnetworks "$1" 2>/dev/null | tail -n +2 | sed 's/^[[:space:]]*//'
}
# 每行一个设备：地址<TAB>名称
bt_paired() {
  blueutil --paired 2>/dev/null \
    | sed -n -e 's/^address: \([^,]*\),.*name: "\(.*\)", recent.*/\1	\2/p' -e 't' \
             -e 's/^address: \([^,]*\),.*/\1	/p'
}

record_baseline() {
  local wifi_file="$BASELINE_DIR/wifi.txt" bt_file="$BASELINE_DIR/bluetooth.txt" dev
  sudo mkdir -p "$BASELINE_DIR"

  dev="$(wifi_device)"
  if [[ -z "$dev" ]]; then
    log_info "没有 Wi-Fi 网卡，跳过 Wi-Fi 基线"
  elif [[ -f "$wifi_file" ]]; then
    log_ok "Wi-Fi 基线已存在（${wifi_file}），不覆盖"
  else
    wifi_networks "$dev" | sudo tee "$wifi_file" >/dev/null
    log_ok "已记录 Wi-Fi 基线：$(grep -c . "$wifi_file" || true) 个网络"
  fi

  load_brew
  if ! has blueutil; then
    log_warn "未安装 blueutil，跳过蓝牙基线（Brewfile 中已包含，先执行 apps 模块）"
  elif [[ -f "$bt_file" ]]; then
    log_ok "蓝牙基线已存在（${bt_file}），不覆盖"
  else
    bt_paired | sudo tee "$bt_file" >/dev/null
    log_ok "已记录蓝牙基线：$(grep -c . "$bt_file" || true) 个设备"
  fi
  log_info "以后管理员新增公司 Wi-Fi / 蓝牙设备，请把它加进上面的基线文件"
}

# 确认后才删除（reset.sh 中调用）
confirm_yes() {
  local ans=""
  has_tty || { log_warn "没有终端，跳过"; return 1; }
  read -r -p "    $1 [y/N]: " ans </dev/tty || true
  [[ "$ans" == [yY] || "$ans" == [yY][eE][sS] ]]
}

clean_wifi() {
  log_step "清理租用者添加的 Wi-Fi"
  local dev file="$BASELINE_DIR/wifi.txt" ssid extra=()
  dev="$(wifi_device)"
  [[ -n "$dev" ]] || { log_info "没有 Wi-Fi 网卡，跳过"; return 0; }
  [[ -f "$file" ]] || die "没有 Wi-Fi 基线（${file}），为避免删掉公司网络，已跳过；请手动检查「系统设置 → Wi-Fi」"

  while IFS= read -r ssid; do
    [[ -n "$ssid" ]] || continue
    grep -qxF -- "$ssid" "$file" || extra+=("$ssid")
  done < <(wifi_networks "$dev")

  if (( ${#extra[@]} == 0 )); then log_ok "没有基线之外的 Wi-Fi"; return 0; fi
  log_warn "以下 Wi-Fi 不在基线中，将被删除："
  for ssid in "${extra[@]}"; do log_info "  · $ssid"; done
  confirm_yes "确认删除？" || { log_info "已跳过"; return 0; }
  for ssid in "${extra[@]}"; do
    sudo networksetup -removepreferredwirelessnetwork "$dev" "$ssid" >/dev/null
  done
  log_ok "已删除 ${#extra[@]} 个 Wi-Fi"
}

clean_bluetooth() {
  log_step "清理租用者配对的蓝牙设备"
  local file="$BASELINE_DIR/bluetooth.txt" addr name extra=() names=() i
  load_brew
  has blueutil || die "未安装 blueutil，无法清理蓝牙设备"
  [[ -f "$file" ]] || die "没有蓝牙基线（${file}），为避免取消配对公司键鼠，已跳过；请手动检查「系统设置 → 蓝牙」"

  while IFS=$'\t' read -r addr name; do
    [[ -n "$addr" ]] || continue
    cut -f1 "$file" | grep -qxF -- "$addr" || { extra+=("$addr"); names+=("${name:-未知设备}"); }
  done < <(bt_paired)

  if (( ${#extra[@]} == 0 )); then log_ok "没有基线之外的蓝牙设备"; return 0; fi
  log_warn "以下蓝牙设备不在基线中，将取消配对："
  for i in "${!extra[@]}"; do log_info "  · ${names[$i]}（${extra[$i]}）"; done
  confirm_yes "确认取消配对？" || { log_info "已跳过"; return 0; }
  for addr in "${extra[@]}"; do
    blueutil --unpair "$addr" || log_warn "取消配对 $addr 失败（终端可能需要蓝牙权限）"
  done
  log_ok "已处理 ${#extra[@]} 个蓝牙设备"
}

run_system() {
  log_step "系统设置"
  # 每一项单独在子 shell 中运行：某一项失败不会跳过后面的项，最后统一报告
  local failed="" step flag fn label rc
  # 子项失败已在其子 shell 中报告过，这里关掉外层的 ERR 提示，避免重复
  trap - ERR
  for step in \
    "AUTO_UPDATE_DISABLE:disable_auto_update:自动更新" \
    "SCREENSAVER_DISABLE:disable_screensaver:屏保" \
    "TIMEMACHINE_DISABLE:disable_timemachine:时间机器" \
    "SPOTLIGHT_DISABLE:disable_spotlight:Spotlight" \
    ":check_activation_lock:激活锁" \
    ":record_baseline:Wi-Fi/蓝牙基线"; do
    IFS=: read -r flag fn label <<< "$step"
    if [[ -n "$flag" && "${!flag}" != "1" ]]; then continue; fi
    # 不能放在 if / || 中，否则 run_module 里的 set -e 失效
    set +e; run_module "$fn"; rc=$?; set -e
    (( rc == 0 )) || failed="$failed $label"
  done
  [[ -z "$failed" ]] || die "以下系统设置失败：${failed}"
}
