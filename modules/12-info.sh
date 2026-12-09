#!/usr/bin/env bash
# 打印机器信息，方便登记台账（电脑名、序列号、IP、MAC、RustDesk ID 等），并把「关于本机」窗口截图到桌面
#
# 配了 INTAKE_TOKEN 时，打完直接把这份信息 POST 到后台的机器录入队列，
# 不用再手抄一遍。去重靠序列号：同一台机器重复上报会被接口挡回来（HTTP 409），
# 这里只提示一句，不算失败。

# 「关于本机」截图的落盘路径，上报时如果存在就一起带上
ABOUT_SCREENSHOT_PATH=""

run_info() {
  log_step "机器信息（请登记）"
  local hw; hw="$(system_profiler -json SPHardwareDataType 2>/dev/null || true)"
  hw_field() { printf '%s\n' "$hw" | sed -n "s/.*\"$1\" : \"\(.*\)\".*/\1/p" | head -n1; }

  local computer_name hostname_short model_name machine_model chip serial macos ram_gb disk_gb
  computer_name="$(scutil --get ComputerName 2>/dev/null || true)"
  hostname_short="$(scutil --get LocalHostName 2>/dev/null || true)"
  model_name="$(hw_field machine_name)"
  machine_model="$(hw_field machine_model)"
  chip="$(hw_field chip_type)"
  serial="$(hw_field serial_number)"
  macos="$(sw_vers -productVersion)（$(sw_vers -buildVersion)）"
  ram_gb="$(printf '%s' "$(hw_field physical_memory)" | tr -dc '0-9')"
  disk_gb="$(nominal_disk_gb)"

  row() { printf '    %s：%s\n' "$1" "$2"; }
  row "电脑名"     "$computer_name"
  row "主机名"     "${hostname_short}.local"
  row "型号"       "${model_name}（${machine_model}）"
  row "芯片"       "$chip"
  row "序列号"     "$serial"
  row "内存 / 存储" "${ram_gb:-?} GB / ${disk_gb:-?} GB"
  row "macOS"      "$macos"

  # 每个网卡：有 IP 的显示；Wi-Fi 和内置以太网即使没连也显示 MAC
  # 同时挑一个「主网卡」给上报用：优先第一个有 IP 的，都没有就取第一个有 MAC 的
  local port dev mac ip primary_ip="" primary_mac=""
  while IFS='|' read -r port dev mac; do
    ip="$(ipconfig getifaddr "$dev" 2>/dev/null || true)"
    [[ -n "$ip" || "$port" == "Wi-Fi" || "$port" == "Ethernet" ]] || continue
    row "$port" "${ip:-未连接}  MAC ${mac}（${dev}）"
    if [[ -z "$primary_mac" ]]; then primary_mac="$mac"; fi
    if [[ -n "$ip" && -z "$primary_ip" ]]; then primary_ip="$ip"; primary_mac="$mac"; fi
  done < <(networksetup -listallhardwareports 2>/dev/null | awk '
    /^Hardware Port:/    { sub(/^Hardware Port: /, ""); port = $0 }
    /^Device:/           { dev = $2 }
    /^Ethernet Address:/ { if (dev != "") print port "|" dev "|" $3; dev = "" }')

  local rd=/Applications/RustDesk.app/Contents/MacOS/RustDesk rd_id=""
  if [[ -x "$rd" ]]; then rd_id="$("$rd" --get-id 2>/dev/null | tail -n1 || true)"; fi
  row "RustDesk ID" "${rd_id:-未获取到（打开 RustDesk 查看）}"
  if [[ -d /Applications/UURemote.app ]]; then row "UU 远程" "设备码请在 UU 远程中查看"; fi
  local lock="未开启"
  if activation_lock_enabled; then lock="已开启"; fi
  row "激活锁"     "$lock"

  # 截图失败只少一张照片，不能连带把后面的上报也停掉（放在 || 里，函数内出错不会中止模块）
  if [[ "$ABOUT_SCREENSHOT" == "1" ]]; then
    screenshot_about_mac || log_warn "「关于本机」截图失败，本次上报不带照片"
  fi

  report_info "$serial" "$hostname_short" "$model_name" "$chip" "$ram_gb" "$disk_gb" \
    "$primary_ip" "$primary_mac" "$rd_id" "$lock" "$macos" "$machine_model"
}

# 磁盘容量取「常见标称值」：512GB 的盘 df 出来是 494，台账里写 494 没意义，
# 报上去运营还得改一遍。按 GiB 向上取到最近的 256 / 512 / 1024 / 2048 / 4096。
nominal_disk_gb() {
  local bytes
  bytes="$(diskutil info / 2>/dev/null | awk -F'[()]' '/Disk Size/ {print $2}' | awk '{print $1}')"
  [[ -n "$bytes" ]] || return 0
  awk -v b="$bytes" 'BEGIN {
    g = b / 1073741824
    split("256 512 1024 2048 4096", t, " ")
    for (i = 1; i <= 5; i++) if (g <= t[i]) { print t[i]; exit }
    printf "%d\n", g
  }'
}

# 转成 JSON 字符串字面量。这里只处理反斜杠、双引号和换行 ——
# 取值都是主机名、序列号、MAC 这类，不可能出现别的控制字符。
json_str() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/}"
  s="${s//$'\t'/ }"
  printf '"%s"' "$s"
}

# 把机器信息 POST 到录入接口。
#
# 永远返回 0：上报失败不该让整个初始化流程标红 —— 机器已经装好了，
# 报不上去顶多是回去手填一遍表单，不该让人以为安装出错。
report_info() {
  local serial="$1" host="$2" model_name="$3" chip="$4" ram_gb="$5" disk_gb="$6"
  local ip="$7" macaddr="$8" rd_id="$9" lock="${10}" macos="${11}" machine_model="${12}"

  if [[ -z "$INTAKE_TOKEN" ]]; then
    log_info "没有配置 INTAKE_TOKEN，跳过自动上报（令牌去后台「初始化机器」页面生成）"
    # 这条提示是给写错位置的人看的：`INTAKE_TOKEN=x curl ... | bash` 只给 curl 设了变量，
    # 管道右边的 bash 是另一个进程，读不到。踩过的人不少。
    log_info "令牌要加在 bash 前面：curl ... | INTAKE_TOKEN=cmk_xxx bash"
    return 0
  fi
  if ! has curl; then
    log_warn "找不到 curl，跳过自动上报"
    return 0
  fi

  log_step "上报机器信息"

  # 型号拼成「Mac mini M4」这种台账里在用的写法：machine_name + 去掉 Apple 前缀的芯片
  local chip_short="${chip#Apple }" model="$model_name"
  if [[ -n "$chip_short" && "$chip_short" != "$chip" ]]; then model="$model_name $chip_short"; fi

  local note="macOS ${macos} · 机型 ${machine_model} · 由初始化脚本自动上报"
  if [[ -z "$rd_id" ]]; then note="$note · RustDesk ID 未取到"; fi
  if [[ "$lock" == "已开启" ]]; then note="$note · 激活锁已开启"; fi

  # 远程工具：RustDesk 能读到 ID，UU 的设备码只能进 App 看，所以这里只报 RustDesk
  local tools="[]" lock_json="false"
  if [[ -n "$rd_id" ]]; then tools="[{\"tool\":\"rustdesk\",\"id\":$(json_str "$rd_id")}]"; fi
  if [[ "$lock" == "已开启" ]]; then lock_json="true"; fi

  local photo_json=""
  if [[ -n "$ABOUT_SCREENSHOT_PATH" && -f "$ABOUT_SCREENSHOT_PATH" ]]; then
    local size; size="$(stat -f%z "$ABOUT_SCREENSHOT_PATH" 2>/dev/null || echo 0)"
    # 接口上限 6MB（解码后），base64 会胀 4/3，这里按 4MB 原图卡住
    if (( size > 0 && size < 4194304 )); then
      photo_json=",\"serialPhotoBase64\":\"$(base64 -i "$ABOUT_SCREENSHOT_PATH" | tr -d '\n')\",\"serialPhotoType\":\"image/png\""
    else
      log_warn "截图 ${size} 字节，太大不带上去"
    fi
  fi

  # 拼 JSON。写成文件而不是命令行参数：带截图时正文几百 KB，塞进 argv 会超限
  local payload; payload="$(mktemp -t cloudmac-intake)"
  {
    printf '{'
    printf '"serial":%s,'    "$(json_str "$serial")"
    printf '"hostname":%s,'  "$(json_str "$host")"
    printf '"model":%s,'     "$(json_str "$model")"
    printf '"chip":%s,'      "$(json_str "$chip")"
    printf '"ramGb":%s,'     "${ram_gb:-0}"
    printf '"storageGb":%s,' "${disk_gb:-0}"
    printf '"ipAddress":%s,' "$(json_str "$ip")"
    printf '"macAddress":%s,' "$(json_str "$macaddr")"
    printf '"activationLock":%s,' "$lock_json"
    printf '"remoteTools":%s,'    "$tools"
    printf '"note":%s'            "$(json_str "$note")"
    printf '%s}' "$photo_json"
  } > "$payload"

  # 一次请求同时拿正文和状态码。失败时 curl 会把错误写 stderr，这里丢掉，
  # 状态码统一按 000 处理（连不上 / 超时）
  local out code body err
  out="$(curl -sS -m 45 -X POST "$INTAKE_URL" \
    -H 'content-type: application/json' \
    -H "x-intake-token: $INTAKE_TOKEN" \
    --data-binary "@$payload" -w '\n%{http_code}' 2>/dev/null || printf '\n000')"
  rm -f "$payload"

  code="${out##*$'\n'}"
  body="${out%$'\n'*}"
  err="$(printf '%s' "$body" | sed -n 's/.*"error":"\([^"]*\)".*/\1/p')"

  if [[ "$code" == "201" ]]; then
    log_ok "已上报，等运营审核（序列号 ${serial}）"
    log_info "进度在后台「机器录入」里看"
    return 0
  fi

  # 200 = 这台机器早就在台账里（归还重置 / 重装后重新初始化），
  # 接口只更新了接入信息，不新建台账。RustDesk 重装会换 ID，这条路径很重要
  if [[ "$code" == "200" ]]; then
    local mac_code detail
    mac_code="$(printf '%s' "$body" | sed -n 's/.*"code":"\([^"]*\)".*/\1/p')"
    detail="$(printf '%s' "$body" | sed -n 's/.*"detail":"\([^"]*\)".*/\1/p')"
    log_ok "台账里已有这台机器${mac_code:+（${mac_code}）}，已同步接入信息"
    if [[ -n "$detail" ]]; then log_info "$detail"; fi
    return 0
  fi

  case "$code" in
    409) log_warn "${err:-序列号 $serial 已经在队列里了}";;
    401) log_warn "${err:-上报令牌无效或已吊销，去后台重新生成一把}";;
    000) log_warn "连不上 ${INTAKE_URL}，检查网络后重跑：./setup.sh --only info";;
    *)   log_warn "上报失败（HTTP ${code}）${err:+：$err}";;
  esac
  log_info "机器信息已经打印在上面，可以到后台「机器录入」手填一遍"
  return 0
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
    # 窗口刚打开时进程可能还没起来，pgrep 找不到属于正常情况
    probe="$(about_window_probe $(pgrep -f "$SYSINFO_PROC" || true) 2>/dev/null || true)"
    wid="${probe%% *}"; named="${probe##* }"
    [[ -n "$wid" && "$wid" != "-" ]] && break
  done
  if [[ -z "$wid" || "$wid" == "-" ]]; then
    log_warn "没有找到「关于本机」窗口"
    return 1
  fi

  # 没有屏幕录制权限时截出来只有桌面背景：照样存到桌面，但不当作序列号照片上报
  local trusted=1
  if [[ "${named:-0}" == "0" ]]; then
    trusted=0
    log_warn "终端可能没有“屏幕录制”权限，截图里可能只有桌面背景，这张图不会上报"
    log_info "请在「系统设置 → 隐私与安全性 → 屏幕与系统录音」中打开「终端」，重启终端后执行 ./setup.sh --only info 补传"
  fi

  local name out
  name="$(scutil --get ComputerName 2>/dev/null || hostname -s)"
  out="$HOME/Desktop/关于本机-${name}.png"
  sleep 1   # 等窗口内容绘制完成
  if ! screencapture -l "$wid" -o -x "$out"; then
    log_warn "截图失败"
    return 1
  fi

  # 系统信息是脚本打开的，截完关掉；用户原本开着的不动
  if (( ! was_running )); then
    osascript -e 'tell application id "com.apple.SystemProfiler" to quit' >/dev/null 2>&1 || true
  fi
  if (( trusted )); then ABOUT_SCREENSHOT_PATH="$out"; fi
  log_ok "已保存到桌面：$out"
}
