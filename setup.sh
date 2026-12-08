#!/usr/bin/env bash
# macOS 新机初始化脚本
#
# 用法：
#   ./setup.sh                    # 按顺序执行全部模块
#   ./setup.sh --only node        # 只执行某些模块（逗号分隔）
#   ./setup.sh --skip profiles    # 跳过某些模块
#   ./setup.sh --cn               # 使用国内镜像
#   ./setup.sh --strict           # 任一模块失败立即停止（默认继续执行后续模块）
#   ./setup.sh --list             # 列出模块
#
# 每个模块都可以重复执行：已经装好的会自动跳过。

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export ROOT_DIR

# shellcheck source=lib/common.sh
source "$ROOT_DIR/lib/common.sh"

# 模块名:函数名，按执行顺序排列。新增模块：在 modules/ 下加文件并在这里登记
MODULES=(
  "xcode:run_xcode_clt"
  "rosetta:run_rosetta"
  "hostname:run_hostname"
  "security:run_security"
  "power:run_power"
  "homebrew:run_homebrew"
  "apps:run_apps"
  "system:run_system"
  "git:run_git"
  "node:run_nvm_node"
  "profiles:run_profiles"
  "user:run_user"
  "info:run_info"
)

usage() { sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; }

ONLY="" SKIP="" STRICT=0
while (( $# )); do
  case "$1" in
    --only) ONLY="$2"; shift 2 ;;
    --skip) SKIP="$2"; shift 2 ;;
    --cn)   export USE_CN_MIRROR=1; shift ;;
    --strict) STRICT=1; shift ;;
    --list) for m in "${MODULES[@]}"; do echo "${m%%:*}"; done; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    *) usage; die "未知参数：$1" ;;
  esac
done

load_config_and_modules
preflight_checks
start_logging setup
sudo_keepalive
trap sudo_stop EXIT

in_list() { [[ ",$2," == *",$1,"* ]]; }

START=$(date +%s)
OK_LIST="" FAIL_LIST=""
for entry in "${MODULES[@]}"; do
  name="${entry%%:*}" fn="${entry#*:}"
  if [[ -n "$ONLY" ]] && ! in_list "$name" "$ONLY"; then continue; fi
  if [[ -n "$SKIP" ]] && in_list "$name" "$SKIP"; then continue; fi

  # 不能写成 if run_module ...：在 if 条件里 set -e 会整体失效，模块出错也不会停
  set +e; run_module "$fn"; rc=$?; set -e
  if (( rc == 0 )); then
    OK_LIST="$OK_LIST $name"
  else
    FAIL_LIST="$FAIL_LIST $name"
    log_err "模块 $name 失败，继续执行后续模块"
    if (( STRICT )); then break; fi
  fi
done

log_step "执行结果（用时 $(( $(date +%s) - START )) 秒）"
for n in $OK_LIST;   do log_ok "$n"; done
for n in $FAIL_LIST; do log_err "$n"; done
log_info "日志：$LOG_FILE"

if [[ -n "$FAIL_LIST" ]]; then
  log_info "修复后可只重跑失败的模块：./setup.sh --only $(echo $FAIL_LIST | tr ' ' ',')"
  exit 1
fi
log_info "请重新打开终端（或执行 exec zsh）让环境变量生效"
