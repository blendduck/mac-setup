#!/usr/bin/env bash
# 安装 profiles/ 目录下的描述文件（.mobileconfig）
#
# 注意：从 macOS 11 起，Apple 不再允许用命令行（profiles install）静默安装描述文件，
# 必须由用户在「系统设置 → 通用 → 设备管理」里手动点击安装（MDM 下发的除外）。
# 所以这里做的是：校验文件 → 打开文件注册到系统 → 打开设置页 → 等待用户确认安装。

profile_identifier() {
  /usr/libexec/PlistBuddy -c 'Print :PayloadIdentifier' "$1" 2>/dev/null
}

profile_installed() {
  local id="$1"
  sudo -n profiles show -type configuration 2>/dev/null | grep -qF "$id" && return 0
  profiles show -type configuration 2>/dev/null | grep -qF "$id"
}

run_profiles() {
  log_step "安装描述文件"
  local dir="$ROOT_DIR/profiles"
  shopt -s nullglob
  local files=("$dir"/*.mobileconfig)
  shopt -u nullglob

  if (( ${#files[@]} == 0 )); then
    log_info "profiles/ 下没有 .mobileconfig 文件，跳过"
    return 0
  fi

  local f id name
  for f in "${files[@]}"; do
    name="$(basename "$f")"
    plutil -lint "$f" >/dev/null || die "$name 格式不正确"
    id="$(profile_identifier "$f")"
    [[ -n "$id" ]] || die "$name 缺少 PayloadIdentifier"

    if [[ "$(/usr/libexec/PlistBuddy -c 'Print :PayloadScope' "$f" 2>/dev/null)" != "System" ]]; then
      log_warn "$name 未设置 PayloadScope=System，手动安装时只对当前用户生效，新增的用户不受限制"
    fi
    if [[ "$id" == com.you.* ]]; then
      log_warn "$name 仍在使用示例标识 ${id}，建议改成自己的反向域名，并用 uuidgen 重新生成 PayloadUUID"
    fi

    if profile_installed "$id"; then
      log_ok "${name}（${id}）已安装"
      continue
    fi

    log_info "注册 $name 到系统..."
    open "$f"
    sleep 2
    open "x-apple.systempreferences:com.apple.Profiles-Settings.extension" 2>/dev/null \
      || open "x-apple.systempreferences:com.apple.preferences.configurationprofiles"

    log_warn "请在「系统设置 → 通用 → 设备管理」中双击「$(/usr/libexec/PlistBuddy -c 'Print :PayloadDisplayName' "$f")」，点击“安装”并输入密码"
    log_info "等待安装完成（Ctrl+C 可中断，之后重新运行脚本会从未完成处继续）..."
    until profile_installed "$id"; do sleep 3; done
    log_ok "$name 安装完成"
  done
}
