#!/usr/bin/env bash
# 设置电脑名称（编号）：ComputerName / HostName / LocalHostName / NetBIOSName
#
# 输入纯数字时自动加前缀并补零，例如前缀 rental-、输入 7 → rental-007

run_hostname() {
  log_step "电脑名称"
  local current; current="$(scutil --get ComputerName 2>/dev/null || true)"
  local input="$COMPUTER_NAME"

  if [[ -z "$input" && -r /dev/tty ]]; then
    read -r -p "    电脑编号或完整名称（当前：${current}，留空不修改）: " input </dev/tty || true
  fi
  if [[ -z "$input" ]]; then
    log_info "保持当前名称：$current"
    return 0
  fi

  local name="$input"
  if [[ "$input" =~ ^[0-9]+$ ]]; then
    name="$(printf '%s%0*d' "$COMPUTER_NAME_PREFIX" "$COMPUTER_NAME_DIGITS" "$((10#$input))")"
  fi

  # LocalHostName / HostName 只能包含字母、数字和 -
  local host
  host="$(printf '%s' "$name" | tr -c 'A-Za-z0-9-' '-' | sed -E 's/-+/-/g; s/^-//; s/-$//')"
  [[ -n "$host" ]] || die "无法从“${name}”生成合法的主机名"

  if [[ "$current" == "$name" && "$(scutil --get LocalHostName 2>/dev/null)" == "$host" ]]; then
    log_ok "名称已是 $name"
    return 0
  fi

  sudo scutil --set ComputerName "$name"
  sudo scutil --set LocalHostName "$host"
  sudo scutil --set HostName "$host"
  # Windows 网络共享中显示的名称，最长 15 个字符
  sudo defaults write /Library/Preferences/SystemConfiguration/com.apple.smb.server \
    NetBIOSName -string "$(printf '%s' "$host" | cut -c1-15)"
  dscacheutil -flushcache 2>/dev/null || true

  log_ok "电脑名称：${name}（主机名 $host.local）"
}
