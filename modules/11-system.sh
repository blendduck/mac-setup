#!/usr/bin/env bash
# 系统设置：关闭自动更新、屏保、时间机器、Spotlight 索引；检查激活锁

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
  log_ok "已关闭屏保（$USER、登录窗口）"
}

disable_timemachine() {
  if sudo tmutil disable 2>/dev/null; then
    log_ok "已关闭时间机器自动备份"
  else
    log_warn "关闭时间机器失败（可能需要给终端“完全磁盘访问权限”），请在「系统设置 → 通用 → 时间机器」中确认"
  fi
}

disable_spotlight() {
  if mdutil -s / 2>/dev/null | grep -qi "disabled"; then
    log_ok "Spotlight 索引已关闭"
    return 0
  fi
  sudo mdutil -a -i off >/dev/null
  if mdutil -s / 2>/dev/null | grep -qi "disabled"; then
    log_ok "已关闭 Spotlight 索引"
  else
    log_warn "关闭 Spotlight 索引失败，请执行 mdutil -s / 查看状态"
  fi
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

run_system() {
  log_step "系统设置"
  if [[ "$AUTO_UPDATE_DISABLE" == "1" ]]; then disable_auto_update; fi
  if [[ "$SCREENSAVER_DISABLE" == "1" ]]; then disable_screensaver; fi
  if [[ "$TIMEMACHINE_DISABLE" == "1" ]]; then disable_timemachine; fi
  if [[ "$SPOTLIGHT_DISABLE" == "1" ]]; then disable_spotlight; fi
  check_activation_lock
}
