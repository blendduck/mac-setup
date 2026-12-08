#!/usr/bin/env bash
# 安全设置：防火墙、关闭访客用户、SSH 远程登录、屏幕共享

FW=/usr/libexec/ApplicationFirewall/socketfilterfw

setup_firewall() {
  if "$FW" --getglobalstate 2>/dev/null | grep -q "enabled"; then
    log_ok "防火墙已开启"
  else
    sudo "$FW" --setglobalstate on >/dev/null
    "$FW" --getglobalstate | grep -q "enabled" || die "开启防火墙失败"
    log_ok "防火墙已开启"
  fi
  # 允许系统自带及已签名的软件接收连接，避免频繁弹窗
  sudo "$FW" --setallowsigned on >/dev/null 2>&1 || true
  sudo "$FW" --setallowsignedapp on >/dev/null 2>&1 || true
  if [[ "$FIREWALL_STEALTH" == "1" ]]; then
    sudo "$FW" --setstealthmode on >/dev/null
    log_ok "隐身模式已开启（不响应 ping）"
  fi
}

disable_guest() {
  sudo sysadminctl -guestAccount off >/dev/null 2>&1 || true
  sudo sysadminctl -smbGuestAccess off >/dev/null 2>&1 || true
  sudo sysadminctl -afpGuestAccess off >/dev/null 2>&1 || true
  if sysadminctl -guestAccount status 2>&1 | grep -qi "disabled"; then
    log_ok "访客用户已关闭"
  else
    die "关闭访客用户失败"
  fi
}

ssh_running() { nc -z -G 2 127.0.0.1 22 >/dev/null 2>&1; }

setup_ssh() {
  # ---- 限制可 SSH 登录的账户（com.apple.access_ssh 组存在时，只有组内成员能登录）----
  local allowed="${SSH_ALLOWED_USERS:-$USER}" u
  sudo dseditgroup -o read com.apple.access_ssh >/dev/null 2>&1 \
    || sudo dseditgroup -o create -q com.apple.access_ssh
  for u in $allowed; do
    sudo dseditgroup -o edit -a "$u" -t user com.apple.access_ssh
  done
  log_ok "仅允许以下账户 SSH 登录：$allowed"

  # ---- 公钥 ----
  local key_added=0
  if [[ -n "$SSH_AUTHORIZED_KEYS_FILE" ]]; then
    [[ -f "$SSH_AUTHORIZED_KEYS_FILE" ]] || die "找不到公钥文件 $SSH_AUTHORIZED_KEYS_FILE"
    mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
    touch "$HOME/.ssh/authorized_keys" && chmod 600 "$HOME/.ssh/authorized_keys"
    local line
    while IFS= read -r line; do
      [[ -z "$line" || "$line" == \#* ]] && continue
      grep -qxF "$line" "$HOME/.ssh/authorized_keys" || echo "$line" >> "$HOME/.ssh/authorized_keys"
    done < "$SSH_AUTHORIZED_KEYS_FILE"
    key_added=1
    log_ok "已写入公钥到 ~/.ssh/authorized_keys"
  fi

  # ---- 禁用密码登录（仅在已配置公钥时，避免把自己锁在外面）----
  local conf=/etc/ssh/sshd_config.d/100-mac-setup.conf
  if [[ "$SSH_DISABLE_PASSWORD" == "1" ]]; then
    if (( key_added )) || [[ -s "$HOME/.ssh/authorized_keys" ]]; then
      printf '%s\n' "# 由 mac-setup 生成" "PasswordAuthentication no" \
        "KbdInteractiveAuthentication no" "PermitRootLogin no" | sudo tee "$conf" >/dev/null
      log_ok "已禁用 SSH 密码登录（${conf}）"
    else
      log_warn "未配置公钥，保留密码登录（否则无法远程登录）"
    fi
  fi

  # ---- 开启远程登录 ----
  # systemsetup 在新系统上需要终端有“完全磁盘访问权限”，失败时改用 launchctl
  if ! ssh_running; then
    sudo systemsetup -f -setremotelogin on >/dev/null 2>&1 || true
  fi
  if ! ssh_running; then
    sudo launchctl enable system/com.openssh.sshd 2>/dev/null || true
    sudo launchctl bootstrap system /System/Library/LaunchDaemons/ssh.plist 2>/dev/null || true
    sleep 1
  fi
  if ! ssh_running; then
    log_warn "无法通过命令开启远程登录，已打开「系统设置 → 通用 → 共享」，请手动打开“远程登录”"
    open "x-apple.systempreferences:com.apple.Sharing-Settings.extension" 2>/dev/null || true
    log_info "等待远程登录开启..."
    until ssh_running; do sleep 3; done
  fi

  # 修改了 sshd 配置时重启以生效
  if [[ -f "$conf" ]]; then
    sudo launchctl kickstart -k system/com.openssh.sshd 2>/dev/null || true
  fi

  local host; host="$(scutil --get LocalHostName 2>/dev/null || hostname -s)"
  log_ok "远程登录已开启：ssh $USER@$host.local"
}

# ---- 屏幕共享（VNC，端口 5900）：UU 远程 / RustDesk 都不可用时的备用通道 ----
screen_sharing_running() { nc -z -G 2 127.0.0.1 5900 >/dev/null 2>&1; }

setup_screen_sharing() {
  # com.apple.access_screensharing 组存在时，只有组内成员能连接
  local allowed="${SCREEN_SHARING_ALLOWED_USERS:-$USER}" u
  sudo dseditgroup -o read com.apple.access_screensharing >/dev/null 2>&1 \
    || sudo dseditgroup -o create -q com.apple.access_screensharing
  for u in $allowed; do
    sudo dseditgroup -o edit -a "$u" -t user com.apple.access_screensharing
  done
  log_ok "仅允许以下账户屏幕共享：$allowed"

  if ! screen_sharing_running; then
    sudo launchctl enable system/com.apple.screensharing 2>/dev/null || true
    sudo launchctl bootstrap system /System/Library/LaunchDaemons/com.apple.screensharing.plist 2>/dev/null || true
    sleep 2
  fi
  # 新系统可能不允许命令行开启，退回手动；这是备用通道，不强制等待
  if ! screen_sharing_running; then
    log_warn "无法通过命令开启屏幕共享，已打开「系统设置 → 通用 → 共享」，请手动打开“屏幕共享”"
    open "x-apple.systempreferences:com.apple.Sharing-Settings.extension" 2>/dev/null || true
    if has_tty; then read -r -p "    打开后按回车继续..." _ </dev/tty || true; fi
  fi

  local host; host="$(scutil --get LocalHostName 2>/dev/null || hostname -s)"
  if screen_sharing_running; then
    log_ok "屏幕共享已开启：在另一台 Mac 的 Finder 中按 ⌘K 输入 vnc://$host.local"
  else
    die "屏幕共享未开启"
  fi
}

run_security() {
  log_step "安全设置"
  # 注意：不要写成 [[ ]] && fn，那样 fn 内部的 set -e 会失效
  if [[ "$FIREWALL_ENABLE" == "1" ]]; then setup_firewall; fi
  if [[ "$GUEST_DISABLE" == "1" ]]; then disable_guest; fi
  if [[ "$SSH_ENABLE" == "1" ]]; then setup_ssh; fi
  if [[ "$SCREEN_SHARING_ENABLE" == "1" ]]; then setup_screen_sharing; fi
}
