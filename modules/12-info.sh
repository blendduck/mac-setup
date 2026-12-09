#!/usr/bin/env bash
# 打印机器信息，方便登记台账（电脑名、序列号、IP、MAC、RustDesk ID 等），并把「关于本机」窗口截图到桌面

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

  if [[ "$ABOUT_SCREENSHOT" == "1" ]]; then screenshot_about_mac; fi
}

# 输出 "<关于本机窗口号> <可见窗口标题数>"。参数：系统信息进程的 PID
# 「关于本机」由系统信息（System Information）进程显示，窗口无标题；窗口所有者名称是本地化的，所以按 PID 找
# 没有屏幕录制权限时，其他应用的窗口标题都读不到（可见标题数为 0），以此判断权限
about_window_probe() {
  osascript -l JavaScript - "$@" <<'EOS'
function run(argv) {
  ObjC.import("CoreGraphics");
  const list = ObjC.deepUnwrap(ObjC.castRefToObject(
    $.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly, 0))) || [];
  const named = list.filter(w => w.kCGWindowLayer === 0 && w.kCGWindowName).length;
  const pids = argv.map(Number);
  const area = w => w.kCGWindowBounds.Width * w.kCGWindowBounds.Height;
  const mine = list.filter(w => w.kCGWindowLayer === 0 && pids.includes(w.kCGWindowOwnerPID) && !w.kCGWindowName)
                   .sort((a, b) => area(a) - area(b));
  return (mine.length ? mine[0].kCGWindowNumber : "-") + " " + named;
}
EOS
}

SYSINFO_PROC="System Information.app/Contents/MacOS/System Information"

screenshot_about_mac() {
  log_step "「关于本机」截图"
  if [[ "$(stat -f %Su /dev/console)" != "$USER" ]]; then
    log_info "当前账户不在屏幕前登录（例如通过 SSH 运行），跳过截图"
    return 0
  fi

  local was_running=0
  if pgrep -qf "$SYSINFO_PROC"; then was_running=1; fi
  open -b com.apple.AboutThisMacLauncher

  local probe="" wid="-" named=0 i
  for i in 1 2 3 4 5 6 7 8 9 10; do
    sleep 1
    # shellcheck disable=SC2046
    probe="$(about_window_probe $(pgrep -f "$SYSINFO_PROC") 2>/dev/null || true)"
    wid="${probe%% *}"; named="${probe##* }"
    [[ -n "$wid" && "$wid" != "-" ]] && break
  done
  [[ -n "$wid" && "$wid" != "-" ]] || die "没有找到「关于本机」窗口"

  if [[ "${named:-0}" == "0" ]]; then
    log_warn "终端可能没有“屏幕录制”权限，截图里可能只有桌面背景"
    log_info "请在「系统设置 → 隐私与安全性 → 屏幕与系统录音」中打开「终端」，重启终端后执行 ./setup.sh --only info"
  fi

  local name out
  name="$(scutil --get ComputerName 2>/dev/null || hostname -s)"
  out="$HOME/Desktop/关于本机-${name}.png"
  sleep 1   # 等窗口内容绘制完成
  screencapture -l "$wid" -o -x "$out" || die "截图失败"

  # 系统信息是脚本打开的，截完关掉；用户原本开着的不动
  if (( ! was_running )); then
    osascript -e 'tell application id "com.apple.SystemProfiler" to quit' >/dev/null 2>&1 || true
  fi
  log_ok "已保存到桌面：$out"
}
