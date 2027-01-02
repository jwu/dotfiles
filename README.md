# Dotfiles

我的终端环境。一份 [chezmoi](https://www.chezmoi.io/) 源，描述四台机器——Arch Linux 的桌面
工作站、macOS、Windows、一台 Debian 云服务器——`git pull` 之后一条 `chezmoi apply`，
它们就变成这里描述的样子。

## 配了什么

### Arch Linux —— 一整套 Wayland 桌面

- **桌面**：niri（平铺合成器，主用）与 Hyprland，含窗口规则、手势、触控板与输入设备调校
- **终端**：Ghostty 为主；Alacritty 按它逐项对齐字体、色板、光标、内边距与键位
- **状态栏**：Waybar，带自定义模块——GPU 使用率与温度、磁盘温度、网络、蓝牙、**每个窗口**的 CPU
- **锁屏**：hyprlock，按当前屏幕尺寸从三套样式里挑一套，闲置一分钟后熄屏
- **输入法**：Fcitx5 + Rime（雾凇拼音），含按键补丁、候选窗配色与托盘图标
- **命令行**：zsh + Oh My Zsh、starship、zoxide、fzf，以及 `eza` / `bat` / `fd` / `ripgrep` / `delta` 的配置
- **工具**：yazi、gitui、glow
- **编辑器**：Neovim + Neovide
- **杂项**：GTK4 全局直角微调、xwayland-satellite（跑 X11 应用）

### macOS —— 与 Linux 共用一份源

- **终端**：Ghostty 与 Alacritty，各有适配这份系统的配置（字号、原生标签页、`cmd+n` / `cmd+w`）
- **窗口管理**：AeroSpace
- **输入法**：Squirrel（鼠须管）
- **Shell**：zsh，含 Apple Silicon 的 PyTorch MPS 变量与 Homebrew 的 nvm
- **编辑器**：Neovim + Neovide、Zed
- **共用**：yazi、gitui、glow、git 配置

### Windows —— 终端与 Shell 增强

- **终端**：Alacritty、WezTerm，都起一个普通的 `cmd.exe`
- **Shell**：Clink 增强的 CMD（Alacritty / WezTerm 执行 `session.cmd` 注入，Win+R 的 cmd 没有），配 starship、fzf、zoxide、eza、uutils coreutils
- **输入法**：Weasel（小狼毫）
- **编辑器**：Neovim + Neovide、Zed
- **共用**：yazi、gitui、glow

### Debian（阿里云 ECS）—— 只装终端层

没有桌面，所以桌面配置一个都不落：`.chezmoiignore` 按 `headless` 开关排除 niri / waybar /
fcitx5 / Ghostty / Alacritty，只留 zsh、starship、zoxide、fzf、Neovim、git、yazi、gitui、glow
与 pi / herdr。细节见 [`docs/ecs.md`](docs/ecs.md)。

### 四台共用

pi 的 agent 配置（`agents` / `skills` / `prompts` / `themes` / 键位）、git 的公共设置
（delta、OneHalfDark、`gh` 凭据助手）、FiraMono Nerd Font 与 One Dark 配色。

---

## 快速开始

### 新机器

装 chezmoi 这一步不可能由 chezmoi 自己完成，所以入口脚本独立于源之外：

```bash
# Linux
sh -c "$(curl -fsLS https://raw.githubusercontent.com/jwu/dotfiles/main/bootstrap/arch.sh)"

# macOS（Homebrew 要先装好）
bash -c "$(curl -fsLS https://raw.githubusercontent.com/jwu/dotfiles/main/bootstrap/macos.sh)"

# Debian / Ubuntu 服务器（无 GUI；桌面机不设 HEADLESS）
HEADLESS=1 bash -c "$(curl -fsLS https://raw.githubusercontent.com/jwu/dotfiles/main/bootstrap/debian.sh)"
```

```bat
:: Windows（curl 是系统自带的；无需管理员）
curl -fsSL https://raw.githubusercontent.com/jwu/dotfiles/main/bootstrap/windows.bat -o "%TEMP%\dotfiles-bootstrap.bat"
"%TEMP%\dotfiles-bootstrap.bat"
```

四个脚本做同一件事：装 chezmoi → clone 到 `~/bin/dotfiles`（Windows 是 `%USERPROFILE%\bin\dotfiles`）→ 写下 chezmoi 的 `sourceDir` → 装工具 → `chezmoi init --apply`。Windows 那份还负责三个用户级环境变量
（Clink 由终端执行 `session.cmd` 注入，不写 cmd 的 AutoRun）。

Linux 与 macOS 的 bootstrap 是各自平台上**唯一**需要 root 或终端的地方（`chsh` 走 PAM、
`/etc/shells` 要改、TTY 字体与 `drivetemp` 要 root）。Windows 那份**不需要任何提权**：scoop
与它装的 Nerd Font 都是 per-user。把这类动作集中在这里，`chezmoi apply` 才能不需要密码、
也不需要终端——CI、包装脚本、agent 里都能直接跑。

### 已经接入的机器

```bash
git -C ~/bin/dotfiles pull
chezmoi diff --include=files    # 先看会改什么
chezmoi apply -v
```

> **别跳过 `diff`。** `apply` 的语义是「让 home 目录匹配源」，所以源里那份若是旧的，它会用旧内容
> 覆盖你 home 目录里的新内容。一台尚未比对过的机器，完整流程见
> [`docs/onboarding-a-machine.md`](docs/onboarding-a-machine.md)。

## 日常

| 命令 | 作用 |
| --- | --- |
| `chezmoi diff --include=files` | 配置层会改什么。干净的判据是**必须为空** |
| `chezmoi apply -v` | 应用改动。再跑一次，检查退出码和脚本输出 |
| `chezmoi status` | A / M / D 与待跑脚本的紧凑视图 |
| `chezmoi managed --include=files` | 源目前管着哪些目标 |
| `chezmoi execute-template < f.tmpl \| diff - ~/path` | 单独渲染一个模板并比对 |
| `chezmoi cd` | 进入源目录 |

### 批量更新其他机器

从 dotfiles 源目录运行，需要本机的 `python3`、`ssh`、`curl`、`hc` 和监听在 `127.0.0.1:7890`
的 HTTP 代理。机器清单来自 `hc machine ls`，`martin-vps` 和 `martin-vps-us` 始终排除。

```bash
python3 scripts/fleet-update.py --check
python3 scripts/fleet-update.py --apply
python3 scripts/fleet-update.py --apply macbook-m5 khadas.win11
```

默认是 `--check`，只探测 SSH、代理和已安装组件。`--apply` 依次快进 `jwu/dotfiles` 的 `main`、
预览并应用 chezmoi、运行 `pi update --all`、更新 Magpie 和 Herdr Core，最后更新 Tailscale。
chezmoi 遇到本机文件冲突会报告错误，其他步骤仍会继续。Magpie 按它自己的更新流程等待正在处理的请求结束。
Tailscale 按平台走各自的更新渠道，权限和 Arch 系统包的处理见 [Tailscale 更新](docs/tailscale.md#批量更新)。

`aliyun-ecs-sz` 和 `hostinger-vps-us` 的 Pi 步骤显示 `SKIPPED`，其他组件照常更新。
这两台机器的 `~/.config/chezmoi/chezmoi.toml` 还在 `[data]` 下设置了 `skipPi = true`，
防止 apply 再安装 Pi 或同步其设置。`mistisland-ecs-sz` 使用普通用户安装的 Git 和 chezmoi，
批量更新时用 `chezmoi apply --exclude=scripts` 同步配置，跳过开发环境安装脚本。

代理用每次 SSH 连接的临时转发，可用 `--proxy-port` 改本机端口。若 Linux NAS 禁止反向转发，
且没有安装 chezmoi、Pi 和 Magpie，脚本通过本机代理下载、核验并转交官方 Herdr Core 二进制。
NAS 上的 Tailscale 更新使用 NAS 自身的网络。Windows 需要 PowerShell 7。组件缺失显示 `ABSENT`，
离线、失败或无法获得结果会让整个命令返回非零，可指定机器重试。

### 批量重载空闲 Pi 会话

```bash
python3 scripts/fleet-reload.py --check                # 预览本机和已连接的远端
python3 scripts/fleet-reload.py --apply                # 按预览规则重新检查并执行
python3 scripts/fleet-reload.py --apply local macbook-m5
python3 scripts/fleet-update.py --check --reload       # 只预览远端更新和重载
python3 scripts/fleet-update.py --apply --reload       # 更新后重载对应远端
```

独立命令默认预览，排除 `martin-vps` 和 `martin-vps-us`。联动更新沿用更新命令的远端范围，
只处理 Pi 探测或更新成功且 dotfiles 步骤未报错的机器。`/reload` 会刷新扩展、快捷键、技能、
提示词、主题和上下文文件。升级 Pi 主程序后仍需重启进程。

脚本只处理 Herdr 报告为 `idle` 或 `done` 的 Pi 会话。发起命令的会话、非空编辑框、
停在历史消息的视图和无法辨认的界面都会跳过。识别依赖当前 pi-powerline 布局和英文提示。
执行期间请避免同时操作目标终端。脚本分两次发送按键，先输入 `/reload`，复查命令补全、
状态和轮次后才按回车。检查和按键之间仍有时间差。若中途变化，可能留下未提交的命令。
`RELOADED` 表示看到了新的成功提示且轮次未变。`FAILED` 时先检查该终端，脚本不会自动重试。

改完配置源、准备提交之前：

```bash
chezmoi apply -v                # 再跑一次，要求退出码为 0，检查脚本输出
chezmoi diff --include=files     # 必须为空
```

`run_*` 脚本按前缀决定触发时机：`run_once_` 只跑一次，`run_onchange_` 在内容变化时重跑，
`run_after_` 在每次 apply 的文件落盘后执行，`-v` 会打印脚本内容。脚本报告失败或跳过同步时要检查原因。
一个**失败**的脚本也会被记进 `scriptState` 而不再重试，
修好之后要先清记账：

```bash
chezmoi state delete-bucket --bucket=scriptState
```

## 它是怎么组织的

```
dotfiles/
  ├── .chezmoiignore     # 决定哪些源文件不落到 home 目录（本身是模板）
  ├── bootstrap/         # 装机入口：唯一需要 root / 终端的层
  ├── run_*.sh           # chezmoi 在 apply 期间执行的动作
  ├── scripts/           # run_* 的辅助文件与被编译的源码，不部署到 home 目录
  ├── dot_*/             # chezmoi 源：dot_ = 目标名前置一个点
  ├── private_*/         # 0700 / 0600 的目标
  ├── AppData/           # Windows 专有目标
  └── docs/              # 设计记录与踩坑
```

职责切成三层：

| 层 | 手段 | 需要 root |
| --- | --- | --- |
| 配置同步 | `chezmoi apply`：源里 80 个文件，按平台筛出该机器要的那些（macOS 30 个 / Linux 70 个） | 否 |
| 装机（一次性） | `bootstrap/<platform>.sh` | 是 |
| 运行时动作 | `run_*` 脚本，按内容 hash 记账 | 否 |

chezmoi 的源路径与目标路径不一定逐字对应：`dot_` 加前置点、`private_` 是 0600/0700、
`executable_` 是 755、`.tmpl` 是模板。**这些属性前缀会进源路径**，所以 `include` 之类要写源
路径而不是目标路径——踩过的例子记在 [`docs/chezmoi-notes.md`](docs/chezmoi-notes.md)。

完整的设计推导——源布局、四处模板化、git 配置的公共层与个人层、`pi` 的可变状态、fcitx5 的
运行时边界、各平台接入的经过——都在 [`docs/design.md`](docs/design.md)。

## 文档

- [`docs/design.md`](docs/design.md) — 仓库的设计推导与实施记录。遇到结构性问题先读它。
- [`docs/onboarding-a-machine.md`](docs/onboarding-a-machine.md) — 在一台新机器上接入的完整流程，给那台机器上的 agent 读。
- [`docs/ecs.md`](docs/ecs.md) — 阿里云 ECS（Debian 13，无 GUI）：`headless` 开关的形状、`fdfind` / `batcat` 命名差异、GitHub release 被墙时 chezmoi 怎么装、各脚本在无桌面机器上的行为。
- [`docs/chezmoi-notes.md`](docs/chezmoi-notes.md) — chezmoi 的坑：目标路径匹配、双向排除、空父目录、目录权限、脚本记账，以及**home 目录里不纳入源的清单**。
- [`docs/chezmoi-migration.md`](docs/chezmoi-migration.md) — chezmoi 方案成型之前的评估记录：边界划分、源目录布局、四处模板化。
- [`docs/alacritty.md`](docs/alacritty.md) — Alacritty 与 Ghostty 的逐项对齐，以及 Wayland 下的窗口装饰。
- [`docs/shell.md`](docs/shell.md) — zsh 配置里的两个坑：nvm 的两种装法与 Apple Silicon 的 MPS 变量。
- [`docs/dev-env.md`](docs/dev-env.md) — 开发运行时（rustup / nvm + Node / uv / bun）的落点与取舍：为什么 per-user 而不是 pacman、installer 改写 shell 配置的坑、「缺失才装」的判据。
- [`docs/ports.md`](docs/ports.md) — 端口 → 进程：`killport` 为什么胜过 `fuser -k`、Linux 侧为什么只能 `cargo install`、`--dry-run` 与退出码 2 的用法。
- [`docs/pi-webfetch.md`](docs/pi-webfetch.md) — webfetch 三个外部 CLI 的落点：`scrapling` 为什么走 `uv tool`、上游 `scrapling install` 在 Arch 上必失败的原因、`[shell]` 与 `[fetchers]` 的区别。
- [`docs/lightpanda.md`](docs/lightpanda.md) — 原生 headless 浏览器接进 pi 的内置 MCP：实测耗时、markdown 不抽正文的边界、CDP 与 `create_` 目标的同步方式。
- [`docs/windows-shell.md`](docs/windows-shell.md) — Windows 的 shell 层：scoop、Clink 的 `session.cmd` 接线、用户环境变量、批处理必须 CRLF。
- [`docs/windows-sshd.md`](docs/windows-sshd.md) — Windows 开 OpenSSH Server：能力名与默认 shell、Administrators 组的授权文件位置、scoop 的 `current` 挂载点为何在提权令牌下无法遍历。
- [`docs/waybar.md`](docs/waybar.md) — 模块基线与行高约定、配色、`cffi/niri-windows`、GPU 与磁盘取值脚本。
- [`docs/lockscreen.md`](docs/lockscreen.md) — hyprlock / swaylock、熄屏计时、按屏幕尺寸挑样式。
- [`docs/suspend.md`](docs/suspend.md) — MacBookPro14,2 合盖休眠：S3 被 45 秒硬件唤醒无解，改用 hibernate；resume 挂死的修法与合盖锁屏。
- [`docs/niri.md`](docs/niri.md) — focus-follows-mouse、`warp-mouse-to-focus`、光标隐藏。
- [`docs/niri-session-mng.md`](docs/niri-session-mng.md) — 会话快照与重建：白名单 app、窗口 ↔ shell 靠 waybar 的 pid 缓存、workspace 按序号恢复。
- [`docs/wayland-attach.md`](docs/wayland-attach.md) — 从 ssh / tty 附加到 niri 会话：`wattach` / `wdetach` / `wstat`、变量来源与存活校验。
- [`docs/ghostty.md`](docs/ghostty.md) — quick terminal 的 `global:` 绑定、`bold-is-bright` 的迁移。
- [`docs/ghostty-titlebar.md`](docs/ghostty-titlebar.md) — GTK 标题栏几何、undershoot 线、配色预设。
- [`docs/ghostty-gl-version.md`](docs/ghostty-gl-version.md) — Intel HD 4000 上保住硬件渲染的 MESA override。
- [`docs/gtk4.md`](docs/gtk4.md) — GTK4 全局 CSD 直角微调。
- [`docs/fontconfig.md`](docs/fontconfig.md) — 字体渲染参数与中文回退：对齐 Ghostty 的 FreeType 默认、`hintstyle` 的取舍、为什么只能用 family 名改字体。
- [`docs/herdr.md`](docs/herdr.md) — Herdr app 与 herdr-core：三平台安装与落层（macOS cask、Linux `run_onchange`、Windows `bootstrap`）、`settings.json` 与 `themes/*.json` 的主题机制、源里 clone 一份 `terminals` 来统一配色、三平台字体分派、主题选择器为什么盖过源里的 `theme`、sidebar mods 的真源在自有仓库而版本放在 `.chezmoidata.toml`（bash 与 PowerShell 两份 `run_after` 都读它）、`shared.json` 不托管却由脚本首次补一次 layout，以及 Herdr 1 / Sheprd 已在 2026-11 卸载的历史。
- [`docs/tailscale.md`](docs/tailscale.md) — Tailscale 为什么没有配置文件可纳管、装机与策略各落哪一层、为什么一律关掉 Tailscale SSH（Tailworm 报告）、对称 NAT 与 DERP 的实测延迟。
- [`docs/bluetooth.md`](docs/bluetooth.md) — BlueZ OBEX agent 单槽位与冲突诊断。
- [`docs/audio.md`](docs/audio.md) — MacBook CS8409 内置音频：主线只支持 Dell，靠 AUR 的 DKMS 补丁出声。
- [`docs/ulanzi-au05.md`](docs/ulanzi-au05.md) — Ulanzi Vibe Key (AU05)：原始报文实测、固件 4 秒断连与 keepalive、语音键（F9）接 voxtype、麦克风优先级。
- [`docs/xwayland-satellite.md`](docs/xwayland-satellite.md) — X11 弹窗焦点、Steam 顶栏菜单闪退、AUR `-git` 包的取舍。
- [`docs/chrome.md`](docs/chrome.md) — Chrome 的 Vulkan feature 与 Wayland 视频白屏，以及为什么改走 XWayland。
- [`docs/ime-icons.md`](docs/ime-icons.md) — Fcitx5 托盘图标的覆盖规则与状态对应。
- [`docs/rime/rime-config.md`](docs/rime/rime-config.md) — Rime 词库、补丁写法、`__patch` 的坑。
- [`docs/zed/`](docs/zed/)、[`docs/aerospace/`](docs/aerospace/)、[`docs/obsidian/`](docs/obsidian/)、[`docs/totalcmd/`](docs/totalcmd/)、[`docs/inputsource-pro/`](docs/inputsource-pro/)、[`docs/pixpin.md`](docs/pixpin.md) — 各 GUI 应用的配置说明。

源码里的注释保持简短；推导写在上述文档里。

## 参考

- 终端与 CLI 工具：[`docs/reference-terminal.md`](docs/reference-terminal.md)
- 桌面应用与工具：[`docs/reference-desktop.md`](docs/reference-desktop.md)
