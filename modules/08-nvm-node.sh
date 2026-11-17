#!/usr/bin/env bash
# 安装 nvm（官方脚本，不走 brew——nvm 官方不支持 brew 安装），再用 nvm 安装 Node.js，并启用 corepack

# 为当前激活的 Node 启用 corepack（pnpm / yarn 由项目 package.json 的 packageManager 决定版本）
# Node 25+ 不再内置 corepack，此时从 npm 安装
enable_corepack() {
  [[ "$COREPACK_ENABLE" == "1" ]] || return 0
  if ! has corepack; then
    log_info "当前 Node 未内置 corepack，从 npm 安装"
    npm install -g corepack
  fi
  # 先移除可能存在的全局 pnpm/yarn，避免和 corepack 的 shim 冲突
  npm uninstall -g pnpm yarn >/dev/null 2>&1 || true
  corepack enable
  local pm
  for pm in $COREPACK_PREPARE; do
    corepack prepare "$pm" --activate
  done
  log_ok "corepack $(corepack --version) 已启用（Node $(node -v)）"
}

run_nvm_node() {
  log_step "nvm + Node.js"
  export NVM_DIR="$HOME/.nvm"

  if [[ "$USE_CN_MIRROR" == "1" ]]; then
    export NVM_NODEJS_ORG_MIRROR="https://npmmirror.com/mirrors/node"
  fi

  if [[ ! -s "$NVM_DIR/nvm.sh" ]]; then
    log_info "安装 nvm $NVM_VERSION"
    # PROFILE=/dev/null：不让安装脚本自己改 rc 文件，下面统一写入
    curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/${NVM_VERSION}/install.sh" \
      | PROFILE=/dev/null NVM_DIR="$NVM_DIR" bash
  else
    log_ok "nvm 已安装"
  fi

  local rc_content='export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"'
  if [[ "$COREPACK_ENABLE" == "1" ]]; then
    # 关闭 corepack 首次下载包管理器时的确认提示
    rc_content="$rc_content
export COREPACK_ENABLE_DOWNLOAD_PROMPT=0"
  fi
  if [[ "$USE_CN_MIRROR" == "1" ]]; then
    rc_content="export NVM_NODEJS_ORG_MIRROR=\"$NVM_NODEJS_ORG_MIRROR\"
export COREPACK_NPM_REGISTRY=\"https://registry.npmmirror.com\"
$rc_content"
  fi
  append_once "$SHELL_RC" "mac-setup: nvm" "$rc_content"

  # nvm.sh 内部有未定义变量，加载时临时关闭 nounset
  set +u
  # shellcheck disable=SC1091
  . "$NVM_DIR/nvm.sh"

  local v
  for v in $NODE_VERSIONS; do
    [[ "$v" == "lts" ]] && v="--lts"
    log_info "nvm install $v"
    nvm install "$v"
  done

  local def="$NODE_DEFAULT"
  [[ "$def" == "lts" ]] && def="lts/*"
  nvm alias default "$def"
  nvm use default >/dev/null

  if [[ "$USE_CN_MIRROR" == "1" ]]; then
    npm config set registry https://registry.npmmirror.com
  fi

  if [[ -n "$NPM_GLOBAL_PACKAGES" ]]; then
    # shellcheck disable=SC2086
    npm install -g $NPM_GLOBAL_PACKAGES
  fi

  # corepack 的 shim 装在各 Node 版本自己的目录里，所以每个已安装版本都要启用一次
  export COREPACK_ENABLE_DOWNLOAD_PROMPT=0
  [[ "$USE_CN_MIRROR" == "1" ]] && export COREPACK_NPM_REGISTRY="https://registry.npmmirror.com"
  for v in $NODE_VERSIONS; do
    [[ "$v" == "lts" ]] && v="lts/*"
    nvm use "$v" >/dev/null
    enable_corepack
  done
  nvm use default >/dev/null
  set -u

  log_ok "Node $(node -v)，npm $(npm -v)"
}
