#!/usr/bin/env bash
# 一行命令下载并运行 mac-setup（新机器无需 git）
#
# 用法（仓库公开，直接执行）：
#   curl -fsSL https://raw.githubusercontent.com/blendduck/mac-setup/main/bootstrap.sh | bash
#
# 若仓库改为私有（需要对该仓库有 Contents: Read 权限的 GitHub Token）：
#   export GITHUB_TOKEN=github_pat_xxx
#   curl -fsSL -H "Authorization: Bearer $GITHUB_TOKEN" \
#     https://raw.githubusercontent.com/blendduck/mac-setup/main/bootstrap.sh | bash
#
# 传参给 setup.sh：... | bash -s -- --cn --skip profiles
#
# 环境变量：
#   GITHUB_TOKEN       私有仓库的访问令牌（未设置且下载失败时会询问）
#   MAC_SETUP_REF      分支或 tag，默认 main
#   MAC_SETUP_DIR      下载位置，默认 ~/mac-setup
#   MAC_SETUP_NO_RUN=1 只下载，不运行

# 所有逻辑都包在 main 里，最后一行才调用：
# 避免 curl | bash 时网络中断导致只执行了半截脚本
main() {
  set -euo pipefail

  local repo="blendduck/mac-setup"
  local ref="${MAC_SETUP_REF:-main}"
  local dest="${MAC_SETUP_DIR:-$HOME/mac-setup}"
  local token="${GITHUB_TOKEN:-}"

  say()  { printf '\033[34m==>\033[0m %s\n' "$*"; }
  fail() { printf '\033[31m✘\033[0m %s\n' "$*" >&2; exit 1; }
  # -r /dev/tty 在没有控制终端时也可能为真，实际打开一次才可靠
  has_tty() { ( : </dev/tty ) 2>/dev/null; }

  [[ "$(uname -s)" == "Darwin" ]] || fail "只支持 macOS"
  [[ $EUID -ne 0 ]] || fail "请不要用 sudo 运行"

  # 用全局变量：EXIT trap 在 main 返回后才执行，此时局部变量已不存在
  BOOTSTRAP_TMP="$(mktemp -d)"
  trap 'rm -rf "${BOOTSTRAP_TMP:-}"' EXIT
  local tmp="$BOOTSTRAP_TMP"
  local archive="$tmp/src.tar.gz"

  download() {
    if [[ -n "$token" ]]; then
      curl -fsSL -H "Authorization: Bearer $token" -H "Accept: application/vnd.github+json" \
        -o "$archive" "https://api.github.com/repos/$repo/tarball/$ref"
    else
      curl -fsSL -o "$archive" "https://github.com/$repo/archive/$ref.tar.gz"
    fi
  }

  say "下载 $repo@$ref"
  if ! download 2>/dev/null; then
    if [[ -z "$token" ]] && has_tty; then
      echo "下载失败，仓库可能是私有的。"
      echo "请输入 GitHub Token（https://github.com/settings/personal-access-tokens，需要该仓库 Contents: Read 权限）"
      read -r -s -p "Token: " token </dev/tty || true
      echo
      [[ -n "$token" ]] || fail "未输入 Token"
      download || fail "下载失败，请检查 Token 权限和网络"
    else
      fail "下载失败，请检查网络${token:+和 Token 权限}"
    fi
  fi

  mkdir -p "$tmp/src"
  tar -xzf "$archive" -C "$tmp/src" --strip-components=1
  [[ -x "$tmp/src/setup.sh" ]] || fail "下载内容不完整：缺少 setup.sh"

  # 已存在的目录先备份（里面可能有改过的 config.sh）
  if [[ -e "$dest" ]]; then
    local bak; bak="$dest.bak-$(date +%Y%m%d-%H%M%S)"
    mv "$dest" "$bak"
    say "已备份原目录到 $bak"
  fi
  mkdir -p "$(dirname "$dest")"
  mv "$tmp/src" "$dest"
  say "已下载到 $dest"

  if [[ "${MAC_SETUP_NO_RUN:-0}" == "1" ]]; then
    say "MAC_SETUP_NO_RUN=1，跳过运行。手动执行：cd $dest && ./setup.sh"
    return 0
  fi

  cd "$dest"
  say "运行 ./setup.sh $*"
  # curl | bash 时 stdin 是管道，交给 setup.sh 前换成终端
  if has_tty; then
    ./setup.sh "$@" </dev/tty
  else
    ./setup.sh "$@"
  fi
}

main "$@"
