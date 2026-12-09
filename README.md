# mac-setup

新 Mac 一键初始化脚本。参考了 [Homebrew 安装脚本](https://github.com/Homebrew/install)（CLT 静默安装）、
[thoughtbot/laptop](https://github.com/thoughtbot/laptop)、[mathiasbynens/dotfiles](https://github.com/mathiasbynens/dotfiles)（sudo 保活）和 `brew bundle`（Brewfile）的做法。

## 做了什么

| 模块 | 内容 |
| --- | --- |
| `xcode` | 静默安装 Xcode Command Line Tools，失败时退回系统弹窗 |
| `rosetta` | Apple Silicon 上安装 Rosetta 2 |
| `hostname` | 设置电脑名称/编号（输入 `7` → `hc-mini-007`） |
| `security` | 开启防火墙、关闭访客用户、开启 SSH 远程登录和屏幕共享（都只允许管理员） |
| `power` | 接电源时不休眠、显示器不关闭，网络唤醒，断电后自动开机 |
| `homebrew` | 安装 Homebrew，写入 `~/.zprofile` |
| `apps` | `brew bundle` 安装 `Brewfile` 中的软件（VS Code、Chrome、Rex、BetterDisplay、Claude、Claude Code、Codex、Codex CLI、UU 远程、RustDesk…），设置 RustDesk 永久密码 |
| `system` | 关闭自动更新（避免自动重启）、屏保、时间机器；检查激活锁；记录 Wi-Fi / 蓝牙基线（Spotlight 索引默认保留，可在 config.sh 中关闭） |
| `git` | 常用默认值（main 分支、中文路径、pull.rebase…）、全局 gitignore；user.name/email 和 SSH key 只在 config.sh 中开启时才设置 |
| `node` | 官方脚本安装 nvm，再用 nvm 安装 Node.js（默认 LTS），启用 corepack 并激活 pnpm |
| `profiles` | 安装 `profiles/*.mobileconfig` 描述文件 |
| `user` | 新增标准（非管理员）用户，跳过首次登录设置助理，并为其安装 nvm + Node + corepack |
| `info` | 打印机器信息：电脑名、序列号、IP、MAC、RustDesk ID、激活锁状态；把「关于本机」窗口截图保存到桌面。配了 `INTAKE_TOKEN` 时自动 POST 到后台机器录入队列（按序列号去重，已在台账的机器只更新接入信息） |

所有模块都可以重复执行，已完成的步骤会自动跳过。某个模块失败不会中断整体，最后会汇总失败的模块并给出重跑命令（`--strict` 可改为遇错即停）。每次运行的完整输出保存在 `~/Library/Logs/mac-setup-*.log`。

## 使用

### 一行命令（推荐）

新机器没有 git 也能用。用**管理员账户**登录，打开「终端」执行（不要加 sudo），脚本会下载到 `~/mac-setup` 并运行 `setup.sh`：

```bash
curl -fsSL https://raw.githubusercontent.com/blendduck/mac-setup/main/bootstrap.sh | bash

# 传参给 setup.sh，例如使用国内镜像
curl -fsSL https://raw.githubusercontent.com/blendduck/mac-setup/main/bootstrap.sh | bash -s -- --cn
```

初始化完成后把机器信息自动上报到台账（可选，令牌在后台「初始化机器」页面生成）：

```bash
# 令牌加在 bash 前面，不是 curl 前面
curl -fsSL https://raw.githubusercontent.com/blendduck/mac-setup/main/bootstrap.sh | INTAKE_TOKEN=cmk_xxx bash

# 组合国内镜像
curl -fsSL https://raw.githubusercontent.com/blendduck/mac-setup/main/bootstrap.sh | INTAKE_TOKEN=cmk_xxx bash -s -- --cn
```

`INTAKE_TOKEN=cmk_xxx curl ... | bash` 这样写**不生效**：环境变量前缀只作用于它直接修饰的那条命令（这里是 `curl`），管道右边的 `bash` 是另一个进程，读不到这个变量。已经装好的机器想补报，执行 `INTAKE_TOKEN=cmk_xxx ./setup.sh --only info` 即可。

**RustDesk 自建服务器**：后台人员在 cloudmac 后台「初始化机器」页面，把 RustDesk「设置 → 网络 → 导出服务器配置」得到的字符串保存一次。之后带 `INTAKE_TOKEN` 跑脚本，`apps` 模块会凭令牌去后台取这份配置并导入（ID / 中继服务器和 Key，导入后读回核对），命令里不用再加别的。配置串含服务器 Key，所以只存后台，**不要写进本仓库**（仓库是公开的）。

想临时用别的配置，手动传的优先：`curl ... | RUSTDESK_CONFIG=xxx bash`。已经装好的机器补配：`INTAKE_TOKEN=cmk_xxx ./setup.sh --only apps`。需要 RustDesk 系统服务已在运行。

运行过程中需要人工操作的地方（按出现顺序）：

1. 输入当前账户登录密码（sudo，只问一次）
2. 电脑编号：输入数字如 `7` → `hc-mini-007`，留空不修改
3. 若远程登录 / 屏幕共享无法自动开启：在「系统设置 → 通用 → 共享」中手动打开，回终端继续
4. 安装软件：逐个显示 `[序号/总数]` 和下载进度，总下载量可能超过 1GB。UU 远程是 pkg 安装包，可能会再要一次登录密码
5. 首次安装 UU 远程 / RustDesk：在「系统设置 → 隐私与安全性」中为它们打开“屏幕与系统录音”和“辅助功能”，每项完成后回终端按回车。“屏幕与系统录音”里顺便把「终端」也打开（最后截图「关于本机」要用）
6. RustDesk 永久密码：输入两次（留空跳过）。需要 RustDesk 服务已启动，否则会提示稍后执行 `./setup.sh --only apps`
7. 描述文件：在「系统设置 → 通用 → 设备管理」中双击 `Rental Restriction` → 安装 → 输入密码
8. 租用者账户：输入用户名、全名、密码（两次）

结束后会打印机器信息（配了 `INTAKE_TOKEN` 会自动上报，否则请登记到台账）并把「关于本机」截图存到桌面（`关于本机-电脑名.png`；终端没有屏幕录制权限时截图可能只有桌面背景，授权并重启终端后执行 `./setup.sh --only info` 重截），并汇总各模块结果，失败的可按提示执行 `cd ~/mac-setup && ./setup.sh --only xxx` 单独重跑，然后重新打开终端。另外需在 UU 远程中登录账号并开启设备免验证，并确认两个远程软件开机自启。

**基线**：`system` 模块会把此时已保存的 Wi-Fi 和已配对的蓝牙设备记录到 `/Library/Application Support/mac-setup/`（只在第一次记录，不覆盖）。请在**交给租用者之前**跑 setup，这样基线里只有公司的网络和设备。以后管理员新增公司 Wi-Fi / 蓝牙设备，需手动加进 `wifi.txt` / `bluetooth.txt`。

仓库如改回私有，需要对本仓库有 **Contents: Read** 权限的 [GitHub Token](https://github.com/settings/personal-access-tokens)，在 curl 中加 `-H "Authorization: Bearer $GITHUB_TOKEN"`，并 `export GITHUB_TOKEN=...` 让脚本用它下载。其他选项：`MAC_SETUP_REF`（分支/tag）、`MAC_SETUP_DIR`（下载位置）、`MAC_SETUP_NO_RUN=1`（只下载）。已存在的 `~/mac-setup` 会先备份为 `~/mac-setup.bak-时间`。

### 手动

也可以用 U 盘 / AirDrop 拷贝整个目录，然后：

```bash
cd mac-setup
./setup.sh              # 全部执行
./setup.sh --cn         # 使用国内镜像（清华 Homebrew 源 + npmmirror）
./setup.sh --only node,apps
./setup.sh --skip profiles
./setup.sh --list
./setup.sh --strict     # 遇到错误立即停止
```

## 归还重置

租用者归还后执行，删除其账户和全部数据，再重建一个干净的同名账户（会询问新密码，并重新安装 Node）：

```bash
./reset.sh              # 重置 config.sh 中的 NEW_USER_NAME
./reset.sh renter
./reset.sh renter --no-recreate   # 只删除不重建
```

安全限制：只能重置 UID ≥ 501 的非管理员账户，不能是当前账户，且对方需已注销；执行前需要输入账户名确认。删除账户后会列出基线之外的 Wi-Fi 和蓝牙设备（即租用者添加的），确认后删除 / 取消配对。重置后会复查防火墙、访客、电源、自动更新、描述文件，检查 UU 远程 / RustDesk 的系统服务是否在运行，最后打印机器信息。

**激活锁**：如果租用者用自己的 Apple 账户打开了「查找我的 Mac」，删除账户后就再也关不掉，机器会被锁在对方账户上。所以 `reset.sh` 删除前会检查激活锁，已开启时默认中止，需先让租用者关闭「查找」并退出 Apple 账户；若确认是公司账户开启的，输入 `yes` 继续。

执行完后重新打开终端。

## 配置

- 改 Node 版本、nvm 版本、全局 npm 包：编辑 `config.sh`，或运行时传环境变量，如 `NODE_VERSIONS="lts 20" ./setup.sh --only node`
- git 用户信息 / 是否生成 SSH key：`config.sh` 中的 `GIT_USER_NAME`、`GIT_USER_EMAIL`、`GIT_SSH_KEYGEN`
- corepack：`COREPACK_ENABLE`、`COREPACK_PREPARE`（如 `"pnpm@latest yarn@stable"`）
- 新增用户：`NEW_USER_NAME`、`NEW_USER_FULLNAME`、`NEW_USER_ADMIN`；也可单独执行 `NEW_USER_NAME=guest ./setup.sh --only user`
- 电脑名称：`COMPUTER_NAME`、`COMPUTER_NAME_PREFIX`、`COMPUTER_NAME_DIGITS`
- 安全 / SSH / 屏幕共享：`FIREWALL_*`、`GUEST_DISABLE`、`SSH_ENABLE`、`SSH_ALLOWED_USERS`、`SSH_AUTHORIZED_KEYS_FILE`、`SSH_DISABLE_PASSWORD`、`SCREEN_SHARING_ENABLE`、`SCREEN_SHARING_ALLOWED_USERS`
- 电源：`POWER_SCOPE`、`POWER_DISPLAY_SLEEP`、`POWER_DISABLE_SLEEP`
- 系统：`AUTO_UPDATE_DISABLE`、`SCREENSAVER_DISABLE`、`TIMEMACHINE_DISABLE`、`SPOTLIGHT_DISABLE`
- 远程控制软件：`REMOTE_APPS`、`REMOTE_DAEMONS`、`RUSTDESK_CONFIG`（服务器配置，默认凭令牌从后台取）、`RUSTDESK_SET_PASSWORD`（或临时传 `RUSTDESK_PASSWORD`）
- 新用户首次登录：`SKIP_SETUP_ASSISTANT`
- 「关于本机」截图：`ABOUT_SCREENSHOT`
- 归还重置：`RESET_CLEAR_SHARED`、`RESET_CLEAN_WIFI`、`RESET_CLEAN_BLUETOOTH`、`BASELINE_DIR`
- 加软件：在 `Brewfile` 里加一行 `cask "xxx"` / `brew "xxx"`
- 加描述文件：把 `.mobileconfig` 放进 `profiles/`

## 关于描述文件

macOS 11 起，Apple 禁止用命令行静默安装描述文件（`profiles install` 已失效），只能：

1. 脚本打开文件 → 系统设置里出现待安装项 → **手动点击安装并输入密码**（本脚本做法，会自动等待安装完成）；
2. 或通过 MDM（Jamf、Kandji、Mosyle 等）下发，才能真正无人值守。

描述文件需设置 `PayloadScope = System`：手动安装时默认是用户范围，只对安装它的管理员生效，租用者账户不受限制。示例文件已加上。

另外，`com.apple.applicationaccess` 中部分限制项（如 `allowAccountModification`）在 macOS 上可能只对 **受监管（supervised）/ MDM 注册** 的设备生效，手动安装后请实际验证限制是否生效。

## 关于新增用户

- Homebrew 装的图形应用（/Applications 下）所有用户都能用；
- nvm / Node 按用户安装在各自 home 下：`user` 模块会以新用户身份再跑一遍 `node` 模块（`NEW_USER_INSTALL_NODE=1`，默认开启），配置与当前账户相同；
- git 配置、SSH key 不会同步给新用户；标准用户也无法使用 brew（需要管理员权限）。

## 关于远程控制软件（UU 远程、RustDesk）

- 两者都通过 Brewfile 安装（cask `uuremote`、`rustdesk`）；
- 必须手动授予「屏幕与系统录音」和「辅助功能」权限，macOS 不允许脚本授予。首次安装时脚本会打开这两个设置页并等待；
- 无人值守访问：RustDesk 永久密码和自建服务器配置（从后台取，或手动传 `RUSTDESK_CONFIG`）由 `apps` 模块设置，UU 远程需登录账号并开启设备免验证；
- 权限按应用授予，对机器上所有用户生效；但软件内的账号/密码配置在各用户自己的目录下。

## 关于 SSH 远程登录

- 默认只有运行脚本的管理员账户能 SSH 登录（通过 `com.apple.access_ssh` 组控制），租用者账户不能；
- 新版 macOS 上 `systemsetup -setremotelogin` 需要终端有「完全磁盘访问权限」，脚本会依次尝试 systemsetup → launchctl，仍不行则打开「系统设置 → 共享」让你手动打开；
- 建议配置 `SSH_AUTHORIZED_KEYS_FILE` 并开启 `SSH_DISABLE_PASSWORD=1`，只允许公钥登录。

## 新增模块

1. 在 `modules/` 下新建 `NN-name.sh`，定义函数 `run_xxx`（可用 `lib/common.sh` 里的 `log_*`、`has`、`append_once` 等）
2. 在 `setup.sh` 的 `MODULES` 数组中登记 `"name:run_xxx"`
