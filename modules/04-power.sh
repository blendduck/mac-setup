#!/usr/bin/env bash
# 电源：不休眠
#
# POWER_SCOPE：c = 仅接电源时生效（推荐，笔记本用电池时仍会正常休眠）；a = 任何情况
# POWER_DISABLE_SLEEP=1：连合盖也不休眠（pmset disablesleep），笔记本放包里会发热，慎用

run_power() {
  log_step "电源设置"
  local scope="-$POWER_SCOPE"

  sudo pmset "$scope" sleep 0 disksleep 0 displaysleep "$POWER_DISPLAY_SLEEP"
  sudo pmset "$scope" womp 1 2>/dev/null || true            # 网络唤醒（远程连接时有用）
  sudo pmset -a autorestart 1 2>/dev/null || true           # 断电恢复后自动开机（仅台式机支持）

  if [[ "$POWER_DISABLE_SLEEP" == "1" ]]; then
    sudo pmset -a disablesleep 1
    log_ok "已完全禁止休眠（包括合盖）"
  fi

  local where="接电源时"; [[ "$POWER_SCOPE" == "a" ]] && where="任何情况下"
  log_ok "${where}系统不休眠，显示器 ${POWER_DISPLAY_SLEEP} 分钟后关闭（0=从不）"
}
