#!/usr/bin/env bash
# 归还重置：删除租用者账户及其全部数据，然后重新创建一个干净的同名账户
#
# 用法：
#   ./reset.sh                 # 重置 config.sh 中的 NEW_USER_NAME（未配置则询问）
#   ./reset.sh renter          # 重置指定账户
#   ./reset.sh renter --no-recreate   # 只删除，不重建
#
# 会做的事：
#   1. 结束该用户的所有进程，删除账户和 home 目录
#   2. 清理租用者添加的 Wi-Fi 和蓝牙设备（基线之外的，删除前确认）；（可选）清空 /Users/Shared
#   3. 重新创建账户（会询问新密码），并安装 nvm + Node
#   4. 检查描述文件、防火墙、访客用户、自动更新等设置是否仍然有效，以及远程控制软件服务是否在运行
#   （删除前会检查激活锁，防止机器被租用者的 Apple 账户锁定）

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export ROOT_DIR
# shellcheck source=lib/common.sh
source "$ROOT_DIR/lib/common.sh"

TARGET="" RECREATE=1
while (( $# )); do
  case "$1" in
    --no-recreate) RECREATE=0; shift ;;
    -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) die "未知参数：$1" ;;
    *) TARGET="$1"; shift ;;
  esac
done

load_config_and_modules
preflight_checks

TARGET="${TARGET:-$NEW_USER_NAME}"
if [[ -z "$TARGET" ]]; then
  read -r -p "要重置的账户（短名）: " TARGET </dev/tty || true
fi
[[ -n "$TARGET" ]] || die "未指定账户"

# ---- 安全检查：只允许重置普通的、非当前、非管理员账户 ----
user_exists "$TARGET" || die "账户 $TARGET 不存在"
[[ "$TARGET" != "$USER" ]] || die "不能重置当前登录的账户"
uid="$(id -u "$TARGET")"
(( uid >= 501 )) || die "$TARGET 是系统账户（UID ${uid}），拒绝操作"
if dsmemberutil checkmembership -U "$TARGET" -G admin 2>/dev/null | grep -q "is a member"; then
  die "$TARGET 是管理员账户，拒绝重置"
fi
if [[ "$(stat -f %Su /dev/console)" == "$TARGET" ]]; then
  die "$TARGET 当前正在屏幕上登录，请先让其注销"
fi
home="$(user_home "$TARGET")"

# ---- 激活锁：租用者开了「查找我的 Mac」时，删除账户后就无法再关闭，必须先处理 ----
ans=""
if activation_lock_enabled; then
  log_warn "本机已开启激活锁（某个 Apple 账户打开了「查找我的 Mac」）"
  log_warn "如果是租用者开启的：请先让其在「系统设置 → Apple 账户 → iCloud → 查找」中关闭并退出 Apple 账户，再执行重置"
  log_warn "删除账户后将无法再关闭，机器可能被锁定在对方的 Apple 账户上！"
  read -r -p "    确认是公司账户开启的、继续重置请输入 yes: " ans </dev/tty || true
  [[ "$ans" == "yes" ]] || die "已取消，请先处理激活锁"
fi

echo
log_warn "即将删除账户 ${TARGET}（UID ${uid}）及其全部数据：$home"
log_warn "此操作不可恢复！"
read -r -p "    请输入账户名 $TARGET 确认: " confirm </dev/tty || true
[[ "$confirm" == "$TARGET" ]] || die "输入不一致，已取消"

start_logging reset
sudo_keepalive
trap sudo_stop EXIT

# ---- 1. 结束进程并删除账户 ----
log_step "删除账户 $TARGET"
sudo launchctl bootout "user/$uid" 2>/dev/null || true
sudo pkill -9 -u "$uid" 2>/dev/null || true
sleep 1

sudo sysadminctl -deleteUser "$TARGET" 2>&1 | sed 's/^/    /' || true
user_exists "$TARGET" && die "删除账户失败，请查看上方输出"

# sysadminctl 正常会删掉 home；若有残留且路径确实是 /Users/<名字>，再清理一次
if [[ -d "$home" && "$home" == "/Users/$TARGET" ]]; then
  sudo rm -rf "$home"
fi
log_ok "账户及数据已删除"

# ---- 2. 共享目录 ----
if [[ "$RESET_CLEAR_SHARED" == "1" ]]; then
  log_step "清空 /Users/Shared"
  sudo find /Users/Shared -mindepth 1 -maxdepth 1 ! -name '.localized' -exec rm -rf {} +
  log_ok "已清空"
fi

FAIL_LIST=""
step() { set +e; run_module "$1"; local rc=$?; set -e; (( rc == 0 )) || FAIL_LIST="$FAIL_LIST $2"; }

# ---- 清理租用者添加的 Wi-Fi / 蓝牙设备（只清理基线之外的，删除前确认）----
if [[ "$RESET_CLEAN_WIFI" == "1" ]]; then step clean_wifi wifi; fi
if [[ "$RESET_CLEAN_BLUETOOTH" == "1" ]]; then step clean_bluetooth bluetooth; fi

# ---- 3. 重建账户 ----
if (( RECREATE )); then
  NEW_USER_NAME="$TARGET"
  step run_user user
fi

# ---- 4. 复查机器级设置 ----
step run_security security
step run_power power
step run_system system
step run_profiles profiles
step check_remote_apps remote
step run_info info

log_step "重置完成"
if [[ -n "$FAIL_LIST" ]]; then
  log_err "以下步骤失败：${FAIL_LIST}（详见 ${LOG_FILE}）"
  exit 1
fi
log_ok "全部成功，日志：$LOG_FILE"
