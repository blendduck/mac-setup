#!/usr/bin/env bash
# 新增普通（非管理员）用户
#
# 说明：
# - 用 sysadminctl 创建，默认为“标准用户”，NEW_USER_ADMIN=1 时为管理员
# - 不发放 Secure Token（不使用 FileVault，无需此项，也省去输入管理员密码）
# - 密码不要写进 config.sh，运行时输入，或通过环境变量 NEW_USER_PASSWORD 传入

user_exists() { dscl . -read "/Users/$1" >/dev/null 2>&1; }

run_user() {
  log_step "新增用户"

  local name="$NEW_USER_NAME" full="$NEW_USER_FULLNAME"
  if [[ -z "$name" ]] && has_tty; then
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
  if [[ "$SKIP_SETUP_ASSISTANT" == "1" ]]; then skip_setup_assistant "$name"; fi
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

# 让新用户的终端也能找到 brew 安装的命令行工具（git、code 等），并关闭屏保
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

  if [[ "$SCREENSAVER_DISABLE" == "1" ]]; then
    ( cd / && sudo -u "$name" -H defaults -currentHost write com.apple.screensaver idleTime -int 0 )
    log_ok "已为 $name 关闭屏保"
  fi
}

# 跳过首次登录时的设置助理：写入“已看过”标记和当前系统版本（版本一致才不会再弹）
# 不同 macOS 版本的页面不完全一样，未知的键会被忽略；个别页面可能仍会出现
skip_setup_assistant() {
  local name="$1" ver build
  ver="$(sw_vers -productVersion)"; build="$(sw_vers -buildVersion)"
  ( cd / && sudo -u "$name" -H /bin/bash -s "$ver" "$build" <<'EOS'
d=com.apple.SetupAssistant
for k in DidSeeCloudSetup DidSeeSiriSetup DidSeePrivacy DidSeeTouchIDSetup DidSeeScreenTime \
         DidSeeAppearanceSetup DidSeeAccessibility DidSeeApplePaySetup DidSeeActivationLock \
         DidSeeiCloudLoginForStorageServices DidSeeLockdownMode DidSeeIntelligence \
         DidSeeTermsOfAddress DidSeeSyncSetup DidSeeSyncSetup2 DidSeeWallpaper \
         SkipFirstLoginOptimization; do
  defaults write "$d" "$k" -bool true
done
defaults write "$d" LastSeenCloudProductVersion "$1"
defaults write "$d" LastSeenSiriProductVersion "$1"
defaults write "$d" LastSeenBuddyBuildVersion "$2"
defaults write "$d" LastPreLoginTasksPerformedVersion "$1"
defaults write "$d" LastPreLoginTasksPerformedBuild "$2"
EOS
  )
  log_ok "已为 $name 跳过首次登录设置助理（macOS ${ver}）"
}

create_user() {
  local name="$1" full="$2"

  if [[ -z "$full" ]] && has_tty; then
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

  local role="标准用户"
  if [[ "$NEW_USER_ADMIN" == "1" ]]; then role="管理员"; fi
  log_info "创建${role}：$full ($name)"
  # sysadminctl 失败时也可能返回 0，所以创建后再检查一次
  sudo sysadminctl "${args[@]}" 2>&1 | sed 's/^/    /' || true
  pw=""

  user_exists "$name" || die "创建用户 $name 失败，请查看上方输出"
  log_ok "用户 $name 已创建（UID $(id -u "$name")）"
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
