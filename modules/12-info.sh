#!/usr/bin/env bash
# 打印机器信息，方便登记台账（电脑名、序列号、IP、MAC、RustDesk ID 等）

run_info() {
  log_step "机器信息（请登记）"
  local hw; hw="$(system_profiler -json SPHardwareDataType 2>/dev/null || true)"
  hw_field() { printf '%s\n' "$hw" | sed -n "s/.*\"$1\" : \"\(.*\)\".*/\1/p" | head -n1; }

  row() { printf '    %s：%s\n' "$1" "$2"; }
  row "电脑名"     "$(scutil --get ComputerName 2>/dev/null)"
  row "主机名"     "$(scutil --get LocalHostName 2>/dev/null).local"
  row "型号"       "$(hw_field machine_name)（$(hw_field machine_model)）"
  row "芯片"       "$(hw_field chip_type)"
  row "序列号"     "$(hw_field serial_number)"
  row "macOS"      "$(sw_vers -productVersion)（$(sw_vers -buildVersion)）"

  # 每个网卡：有 IP 的显示；Wi-Fi 和内置以太网即使没连也显示 MAC
  local port dev mac ip
  while IFS='|' read -r port dev mac; do
    ip="$(ipconfig getifaddr "$dev" 2>/dev/null || true)"
    [[ -n "$ip" || "$port" == "Wi-Fi" || "$port" == "Ethernet" ]] || continue
    row "$port" "${ip:-未连接}  MAC ${mac}（${dev}）"
  done < <(networksetup -listallhardwareports 2>/dev/null | awk '
    /^Hardware Port:/    { sub(/^Hardware Port: /, ""); port = $0 }
    /^Device:/           { dev = $2 }
    /^Ethernet Address:/ { if (dev != "") print port "|" dev "|" $3; dev = "" }')

  local rd=/Applications/RustDesk.app/Contents/MacOS/RustDesk id=""
  if [[ -x "$rd" ]]; then id="$("$rd" --get-id 2>/dev/null | tail -n1 || true)"; fi
  row "RustDesk ID" "${id:-未获取到（打开 RustDesk 查看）}"
  if [[ -d /Applications/UURemote.app ]]; then row "UU 远程" "设备码请在 UU 远程中查看"; fi
  row "激活锁"     "$(if activation_lock_enabled; then echo 已开启; else echo 未开启; fi)"
}
