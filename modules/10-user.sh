#!/usr/bin/env bash
# 新增普通（非管理员）用户
#
# 说明：
# - 用 sysadminctl 创建，默认为“标准用户”，NEW_USER_ADMIN=1 时为管理员
# - 若当前账户拥有 Secure Token，会用当前账户授权给新用户也发放 Secure Token，
#   这样开启 FileVault 后新用户也能在开机时解锁磁盘
# - 密码不要写进 config.sh，运行时输入，或通过环境变量 NEW_USER_PASSWORD 传入

user_exists() { dscl . -read "/Users/$1" >/dev/null 2>&1; }

read_secret() {
  local prompt="$1" v=""
  read -r -s -p "    $prompt" v </dev/tty || true
  printf '\n' >/dev/tty
  printf '%s' "$v"
}

has_secure_token() { sysadminctl -secureTokenStatus "$1" 2>&1 | grep -q "ENABLED"; }

run_user() {
  log_step "新增用户"

  local name="$NEW_USER_NAME" full="$NEW_USER_FULLNAME"
  if [[ -z "$name" && -r /dev/tty ]]; then
    read -r -p "    要创建的用户名（短名，留空跳过）: " name </dev/tty || true
  fi
  if [[ -z "$name" ]]; then
    log_info "未指定用户名，跳过"
    return 0
  fi
  [[ "$name" =~ ^[a-z_][a-z0-9_-]{0,30}$ ]] || die "用户名只能是小写字母、数字、_ 或 -，且以字母开头：$name"

  if user_exists "$name"; then
    log_ok "用户 $name 已存在，跳过创建"
  else
    create_user "$name" "$full"
  fi

  ensure_user_home "$name"
  setup_user_shell "$name"
  if [[ "$NEW_USER_INSTALL_NODE" == "1" ]]; then
    setup_user_node "$name"
  fi
}

user_home() { dscl . -read "/Users/$1" NFSHomeDirectory | awk '{print $2}'; }

# sysadminctl 不会立即创建 home 目录（首次登录才建），这里提前创建
ensure_user_home() {
  local name="$1" home; home="$(user_home "$1")"
  [[ -d "$home" ]] && return 0
  sudo createhomedir -c -u "$name" >/dev/null
  [[ -d "$home" ]] || die "无法创建 $home"
  log_ok "已创建 home 目录 $home"
}

# 让新用户的终端也能找到 brew 安装的命令行工具（git、code 等）
setup_user_shell() {
  local name="$1"
  load_brew
  has brew || return 0
  local brew_bin; brew_bin="$(command -v brew)"
  ( cd / && sudo -u "$name" -H /bin/bash -c '
      f="$HOME/.zprofile"; touch "$f"
      grep -qF "mac-setup: homebrew" "$f" || printf "\n# mac-setup: homebrew\neval \"\$(%s shellenv)\"\n" "$1" >> "$f"
    ' _ "$brew_bin" )
  log_ok "已为 $name 配置 Homebrew 的 PATH"
}

create_user() {
  local name="$1" full="$2"

  if [[ -z "$full" && -r /dev/tty ]]; then
    read -r -p "    全名（显示名，留空同用户名）: " full </dev/tty || true
  fi
  [[ -n "$full" ]] || full="$name"

  # ---- 密码 ----
  local pw="${NEW_USER_PASSWORD:-}"
  if [[ -z "$pw" ]]; then
    local pw2
    while true; do
      pw="$(read_secret "设置 $name 的登录密码: ")"
      pw2="$(read_secret "再输入一次: ")"
      [[ -n "$pw" && "$pw" == "$pw2" ]] && break
      log_warn "两次输入不一致或为空，请重试"
    done
  fi

  local args=(-addUser "$name" -fullName "$full" -password "$pw")
  if [[ "$NEW_USER_ADMIN" == "1" ]]; then args+=(-admin); fi

  # ---- Secure Token：需要当前管理员的登录密码授权 ----
  local admin_pw=""
  if has_secure_token "$USER"; then
    admin_pw="$(read_secret "输入当前账户 $USER 的登录密码（用于给新用户发放 Secure Token，留空跳过）: ")"
    if [[ -n "$admin_pw" ]]; then args+=(-adminUser "$USER" -adminPassword "$admin_pw"); fi
  fi

  local role="标准用户"
  if [[ "$NEW_USER_ADMIN" == "1" ]]; then role="管理员"; fi
  log_info "创建${role}：$full ($name)"
  # sysadminctl 失败时也可能返回 0，所以创建后再检查一次
  sudo sysadminctl "${args[@]}" 2>&1 | sed 's/^/    /' || true
  pw=""; admin_pw=""

  user_exists "$name" || die "创建用户 $name 失败，请查看上方输出"
  log_ok "用户 $name 已创建（UID $(id -u "$name")）"

  if has_secure_token "$name"; then
    log_ok "$name 已获得 Secure Token"
  else
    log_warn "$name 没有 Secure Token：若开启 FileVault，该用户无法在开机时解锁磁盘"
    log_info "可稍后执行：sudo sysadminctl -secureTokenOn $name -password - -adminUser $USER -adminPassword -"
  fi
}

# 以新用户身份运行 node 模块，为其安装 nvm + Node + corepack
setup_user_node() {
  local name="$1"
  local home; home="$(user_home "$name")"

  log_step "为用户 $name 安装 nvm + Node.js"

  # 脚本目录可能在当前用户的 Documents 下，新用户无权读取，所以复制一份到临时目录
  local tmp; tmp="$(mktemp -d /tmp/mac-setup.XXXXXX)"
  cp -R "$ROOT_DIR/lib" "$ROOT_DIR/modules" "$ROOT_DIR/config.sh" "$tmp/"
  chmod -R a+rX "$tmp"; chmod 755 "$tmp"

  # sudo 会清空环境变量，需要的配置显式传过去；SHELL_RC 等由 config.sh 按新 HOME 计算
  local rc=0
  ( cd "$tmp" && sudo -u "$name" -H env -i \
      HOME="$home" USER="$name" LOGNAME="$name" SHELL=/bin/zsh \
      PATH="/usr/bin:/bin:/usr/sbin:/sbin" TERM="${TERM:-xterm}" \
      ROOT_DIR="$tmp" \
      USE_CN_MIRROR="$USE_CN_MIRROR" NVM_VERSION="$NVM_VERSION" \
      NODE_VERSIONS="$NODE_VERSIONS" NODE_DEFAULT="$NODE_DEFAULT" \
      COREPACK_ENABLE="$COREPACK_ENABLE" COREPACK_PREPARE="$COREPACK_PREPARE" \
      NPM_GLOBAL_PACKAGES="$NPM_GLOBAL_PACKAGES" \
      /bin/bash -c 'set -euo pipefail
        source "$ROOT_DIR/lib/common.sh"
        source "$ROOT_DIR/config.sh"
        source "$ROOT_DIR/modules/08-nvm-node.sh"
        run_nvm_node' ) || rc=$?
  rm -rf "$tmp"

  (( rc == 0 )) || die "为 $name 安装 Node 失败（退出码 ${rc}）"
  log_ok "用户 $name 的 Node 环境就绪"
}
