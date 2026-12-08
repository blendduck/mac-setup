#!/usr/bin/env bash
# 公共函数：日志、命令检测、sudo 保活等

if [[ -t 1 ]]; then
  C_RESET=$'\033[0m'; C_BLUE=$'\033[34m'; C_GREEN=$'\033[32m'
  C_YELLOW=$'\033[33m'; C_RED=$'\033[31m'; C_BOLD=$'\033[1m'
else
  C_RESET=""; C_BLUE=""; C_GREEN=""; C_YELLOW=""; C_RED=""; C_BOLD=""
fi

log_step() { printf '\n%s==>%s %s%s%s\n' "$C_BLUE" "$C_RESET" "$C_BOLD" "$*" "$C_RESET"; }
log_info() { printf '    %s\n' "$*"; }
log_ok()   { printf '    %s✔%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
log_warn() { printf '    %s!%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; }
log_err()  { printf '    %s✘%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }
die()      { log_err "$*"; exit 1; }

has() { command -v "$1" >/dev/null 2>&1; }

# 是否有可交互的终端（-r /dev/tty 在无控制终端时也可能为真，实际打开一次才可靠）
has_tty() { ( : </dev/tty ) 2>/dev/null; }

# 从终端读取密码（不回显）
read_secret() {
  local prompt="$1" v=""
  read -r -s -p "    $prompt" v </dev/tty || true
  printf '\n' >/dev/tty
  printf '%s' "$v"
}

# 预先获取 sudo，并在后台保活直到主进程结束
SUDO_KEEPALIVE_PID=""
sudo_keepalive() {
  log_info "部分步骤需要管理员权限，请输入登录密码："
  sudo -v || die "无法获取 sudo 权限"
  ( while true; do sudo -n true; sleep 50; kill -0 "$$" 2>/dev/null || exit; done ) 2>/dev/null &
  SUDO_KEEPALIVE_PID=$!
}
sudo_stop() { [[ -n "$SUDO_KEEPALIVE_PID" ]] && kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true; }

# 把 Homebrew 加载到当前 shell（Apple Silicon / Intel 路径不同）
load_brew() {
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  fi
}

# 向文件追加一段内容（以 marker 判重，可重复执行）
append_once() {
  local file="$1" marker="$2" content="$3"
  touch "$file"
  if ! grep -qF "$marker" "$file"; then
    printf '\n# %s\n%s\n' "$marker" "$content" >> "$file"
    log_ok "已写入 $file"
  fi
}

# 加载配置和全部模块
load_config_and_modules() {
  # shellcheck source=../config.sh
  source "$ROOT_DIR/config.sh"
  local f
  for f in "$ROOT_DIR"/modules/*.sh; do
    # shellcheck disable=SC1090
    source "$f"
  done
}

preflight_checks() {
  [[ "$(uname -s)" == "Darwin" ]] || die "此脚本只能在 macOS 上运行"
  [[ $EUID -ne 0 ]] || die "请不要用 sudo 运行，脚本会在需要时自行请求权限"
}

# 输出同时写入 ~/Library/Logs/mac-<name>-时间.log
LOG_FILE=""
start_logging() {
  LOG_FILE="$HOME/Library/Logs/mac-$1-$(date +%Y%m%d-%H%M%S).log"
  mkdir -p "$(dirname "$LOG_FILE")"
  exec > >(tee -a "$LOG_FILE") 2>&1
  log_info "日志：$LOG_FILE"
}

# 在子 shell 中运行一个模块：模块内 die / 命令出错只结束该模块，不影响主流程。
# 调用方需在 set +e 下直接调用（不要放在 if / && / || 中），否则子 shell 里的 set -e 不生效。
run_module() {
  ( set -eE
    trap 'log_err "命令失败（退出码 $?）：$BASH_COMMAND"' ERR
    "$1" )
}
