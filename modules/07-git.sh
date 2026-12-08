#!/usr/bin/env bash
# 配置 git：用户信息、常用默认值、SSH key

# 读取一个 git 全局配置项，没有则返回空
git_get() { git config --global --get "$1" 2>/dev/null || true; }

run_git() {
  log_step "Git 配置"
  load_brew
  has git || die "未找到 git，请先执行 xcode / apps 模块"
  log_info "使用 $(command -v git)（$(git --version)）"

  # ---- 用户信息：只在 config.sh / 环境变量中指定时写入，不询问 ----
  if [[ -n "$GIT_USER_NAME" ]];  then git config --global user.name "$GIT_USER_NAME";   fi
  if [[ -n "$GIT_USER_EMAIL" ]]; then git config --global user.email "$GIT_USER_EMAIL"; fi
  local name; name="$(git_get user.name)"
  local email; email="$(git_get user.email)"
  if [[ -n "$name" && -n "$email" ]]; then
    log_ok "用户：$name <$email>"
  else
    log_info "未配置 user.name / user.email（需要时再执行 git config --global user.name ...）"
  fi

  # ---- 常用默认值 ----
  git config --global init.defaultBranch main
  git config --global core.quotepath false        # 中文文件名正常显示
  git config --global core.autocrlf input
  git config --global core.ignorecase false
  git config --global pull.rebase true
  git config --global push.autoSetupRemote true
  git config --global fetch.prune true
  git config --global credential.helper osxkeychain
  git config --global core.excludesfile "$HOME/.gitignore_global"
  append_once "$HOME/.gitignore_global" "mac-setup: gitignore" ".DS_Store
.AppleDouble
.LSOverride
._*
.idea/
.vscode/*.log
node_modules/"
  log_ok "已写入常用 git 默认配置"

  # ---- SSH key ----
  if [[ "$GIT_SSH_KEYGEN" == "1" ]]; then
    local key="$HOME/.ssh/id_ed25519"
    if [[ -f "$key" ]]; then
      log_ok "SSH key 已存在：$key"
    else
      mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
      ssh-keygen -t ed25519 -C "${email:-$(whoami)@$(hostname -s)}" -f "$key" -N ""
      log_ok "已生成 SSH key：$key"
    fi
    append_once "$HOME/.ssh/config" "mac-setup: ssh" "Host *
  AddKeysToAgent yes
  UseKeychain yes
  IdentityFile ~/.ssh/id_ed25519"
    chmod 600 "$HOME/.ssh/config"
    ssh-add --apple-use-keychain "$key" >/dev/null 2>&1 || true
    pbcopy < "$key.pub"
    log_info "公钥已复制到剪贴板，请添加到 GitHub：https://github.com/settings/ssh/new"
    log_info "$(cat "$key.pub")"
  fi
}
