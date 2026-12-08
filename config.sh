#!/usr/bin/env bash
# 可调整的配置项。也可以在运行时用环境变量覆盖，例如：
#   NODE_VERSION=20 ./setup.sh

# 是否使用国内镜像（Homebrew 走清华源，Node 走 npmmirror）。1=开启
USE_CN_MIRROR="${USE_CN_MIRROR:-0}"

# ---- 电脑名称 ----
# 留空则运行时询问。输入纯数字时自动加前缀并补零：7 → hc-mini-007
COMPUTER_NAME="${COMPUTER_NAME:-}"
COMPUTER_NAME_PREFIX="${COMPUTER_NAME_PREFIX:-hc-mini-}"
COMPUTER_NAME_DIGITS="${COMPUTER_NAME_DIGITS:-3}"

# ---- 安全 ----
FIREWALL_ENABLE="${FIREWALL_ENABLE:-1}"
FIREWALL_STEALTH="${FIREWALL_STEALTH:-0}"      # 1=隐身模式（不响应 ping）
GUEST_DISABLE="${GUEST_DISABLE:-1}"
# SSH 远程登录
SSH_ENABLE="${SSH_ENABLE:-1}"
# 允许 SSH 登录的账户（空格分隔），默认只有运行脚本的管理员；租用者账户不在其中
SSH_ALLOWED_USERS="${SSH_ALLOWED_USERS:-$USER}"
# 公钥文件（每行一个公钥），会写入管理员的 ~/.ssh/authorized_keys；留空不处理
SSH_AUTHORIZED_KEYS_FILE="${SSH_AUTHORIZED_KEYS_FILE:-}"
# 1=禁用密码登录，只允许公钥（仅在已有公钥时生效，防止把自己锁在外面）
SSH_DISABLE_PASSWORD="${SSH_DISABLE_PASSWORD:-0}"

# ---- 电源 ----
POWER_SCOPE="${POWER_SCOPE:-c}"                # c=仅接电源时不休眠，a=任何情况
POWER_DISPLAY_SLEEP="${POWER_DISPLAY_SLEEP:-0}"  # 显示器关闭时间（分钟），0=从不关闭
POWER_DISABLE_SLEEP="${POWER_DISABLE_SLEEP:-0}"  # 1=连合盖也不休眠（笔记本慎用）

# ---- 系统（system 模块）----
AUTO_UPDATE_DISABLE="${AUTO_UPDATE_DISABLE:-1}"  # 1=关闭自动下载/安装更新（避免自动重启）
SCREENSAVER_DISABLE="${SCREENSAVER_DISABLE:-1}"  # 1=关闭屏保（管理员、租用者、登录窗口）
TIMEMACHINE_DISABLE="${TIMEMACHINE_DISABLE:-1}"  # 1=关闭时间机器
SPOTLIGHT_DISABLE="${SPOTLIGHT_DISABLE:-0}"      # 1=关闭 Spotlight 索引（关闭后 Spotlight 搜不到文件），默认开启

# ---- 远程控制软件 ----
REMOTE_APPS="${REMOTE_APPS:-UURemote.app RustDesk.app}"
# 对应的系统服务（LaunchDaemon），开机即运行，登录前也能远程连接
REMOTE_DAEMONS="${REMOTE_DAEMONS:-com.netease.uuremote.daemon com.carriez.RustDesk_service}"

# ---- 归还重置（reset.sh）----
RESET_CLEAR_SHARED="${RESET_CLEAR_SHARED:-0}"  # 1=同时清空 /Users/Shared

# nvm 版本（https://github.com/nvm-sh/nvm/releases）
NVM_VERSION="${NVM_VERSION:-v0.40.3}"

# 要安装的 Node 版本，可写 "lts"、"22"、"20.18.0" 等；多个版本用空格分隔
NODE_VERSIONS="${NODE_VERSIONS:-lts}"
# 默认版本（nvm alias default）
NODE_DEFAULT="${NODE_DEFAULT:-lts}"
# 是否启用 corepack（管理 pnpm / yarn）。1=开启
COREPACK_ENABLE="${COREPACK_ENABLE:-1}"
# 预先激活的包管理器版本（空格分隔），例如 "pnpm@latest yarn@stable"；留空则按项目需要再下载
COREPACK_PREPARE="${COREPACK_PREPARE:-pnpm@latest}"
# 全局 npm 包（空格分隔），例如 "typescript tsx"（pnpm/yarn 请用 corepack）
NPM_GLOBAL_PACKAGES="${NPM_GLOBAL_PACKAGES:-}"

# git 用户信息，留空则不设置（不会询问）
GIT_USER_NAME="${GIT_USER_NAME:-}"
GIT_USER_EMAIL="${GIT_USER_EMAIL:-}"
# 是否生成 SSH key（~/.ssh/id_ed25519）并复制公钥。1=开启，默认不生成
GIT_SSH_KEYGEN="${GIT_SSH_KEYGEN:-0}"

# 新增用户：短名（登录名）和全名。留空则运行时询问，询问时也留空则跳过
NEW_USER_NAME="${NEW_USER_NAME:-}"
NEW_USER_FULLNAME="${NEW_USER_FULLNAME:-}"
# 1=管理员，0=标准用户（普通用户）
NEW_USER_ADMIN="${NEW_USER_ADMIN:-0}"
# 是否同时为新用户安装 nvm + Node（使用上面相同的 Node / corepack 配置）。1=开启
NEW_USER_INSTALL_NODE="${NEW_USER_INSTALL_NODE:-1}"
# 密码不要写在这里！运行时输入，或临时传环境变量 NEW_USER_PASSWORD

# shell 配置文件
SHELL_RC="${SHELL_RC:-$HOME/.zshrc}"
SHELL_PROFILE="${SHELL_PROFILE:-$HOME/.zprofile}"
