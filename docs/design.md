# 设计记录

`jwu/dotfiles` 的设计推导与实施记录。

- 项目简介、快速上手与用法：见 [`../README.md`](../README.md)
- 协作规则（含注释规范）：见 [`../AGENTS.md`](../AGENTS.md)

---

用 [chezmoi](https://www.chezmoi.io/) 管理的机器配置与装机脚本**唯一真源**。

本仓库**取代** `configs` 与 `desktop-settings`：这两个仓库的全部内容（配置文件、安装脚本、
装机逻辑、文档）都迁入本仓库，之后不再出现在 `~/bin` 下。`pi-config` 是唯一例外，继续保留，
因为它承载 pi 的 TypeScript 扩展工程与 npm 插件。

由此产生一条硬约束：**本仓库的脚本不得出现对 `configs` / `desktop-settings` 的任何 clone、
路径引用或依赖**。装机脚本仍允许 clone `pi-config`，扩展由 pi 从 npm 安装。

## 仓库边界

| 仓库 | 状态 | 内容 |
| --- | --- | --- |
| **dotfiles**（本仓库） | 新建，唯一真源 | chezmoi 源（配置 + 模板）+ `bootstrap/` 装机入口 + `run_*` 动作脚本 |
| `configs` | **退役** | 内容全部迁入本仓库后删除，含 `install.sh`、`config.sh`、`win/install.bat`、`docs/` |
| `desktop-settings` | **退役** | 内容全部迁入本仓库后删除，含 `fcitx5/install-linux.sh`、`update-rime-dict.sh`、文档 |
| `pi-config` | **保留** | `extensions/*.ts`、`tests/`、`package.json`、`tsconfig.json` |
| `install-arch` | **并入** `bootstrap/` | 它本质是「新机器第一步」，与 `configs` 一起退役 |

`pi-config` 仓库保留扩展源码与工程文件。chezmoi 的 `create_settings.json.tmpl` 在
`packages` 中声明 `npm:@johnnywu/pi-config`，由 pi 安装发布包和运行时依赖。

## 安装入口：`bootstrap/`

装 chezmoi 这一步**不可能**由 chezmoi 自己完成（鸡生蛋），所以入口脚本独立于 chezmoi 源：

```
bootstrap/
├── arch.sh        Linux：装 chezmoi → clone 到 ~/bin/dotfiles → pacman/yay 装包（sudo）→ chezmoi init --apply
├── macos.sh       macOS：装 chezmoi → clone 到 ~/bin/dotfiles → brew 装包（无需 sudo）→ chezmoi init --apply
├── debian.sh      Debian/Ubuntu：装 chezmoi → clone → apt 装终端包（sudo）→ chezmoi init --apply；`HEADLESS=1` 时写 `headless = true`
└── windows.bat    Windows：装 chezmoi（winget→scoop）→ clone → scoop 装工具与字体 → 用户环境变量 → chezmoi init --apply
```

新机器一行式：

```bash
# Linux
sh -c "$(curl -fsLS https://raw.githubusercontent.com/jwu/dotfiles/main/bootstrap/arch.sh)"
# macOS（Homebrew 本身要先装好）
bash -c "$(curl -fsLS https://raw.githubusercontent.com/jwu/dotfiles/main/bootstrap/macos.sh)"
```

```bat
:: Windows（在管理员终端里跑第二行）
curl -fsSL https://raw.githubusercontent.com/jwu/dotfiles/main/bootstrap/windows.bat -o "%TEMP%\dotfiles-bootstrap.bat"
"%TEMP%\dotfiles-bootstrap.bat"
```

`bootstrap/arch.sh` 由 `install-arch/install.sh` 演化而来，但编排目标从「clone 三个仓库并按序
跑各自的脚本」变成「clone 本仓库 + 装包 + `chezmoi init --apply`」。`macos.sh` 是它的 macOS
对应物：包清单演化自已退役的 `jwu/configs` 的 `mac/install.sh`（`ripgrep` 出自同一份仓库的
`mac/install_x86_64.sh`），不是凭空写的。

macOS 那份的用法写 `bash -c` 而不是 `sh -c`：系统的 `/bin/sh` 是 POSIX 模式的 bash 3.2，
不支持数组和 `local`，而脚本两者都用。同理它全文没有 bash 4 才有的 `&>` 重定向。

`bootstrap/debian.sh` 是第四份，只装终端包：Debian 在这里是**无 GUI 的服务器**（阿里云
ECS），桌面目标由 chezmoi.toml 里的 `[data] headless = true` 排除，而 `run_*` 里三个依赖
waybar / niri / USB 设备的脚本在 headless 下短路。它与另外两份还有一处结构性差别：
**Debian 没有 chezmoi 包，GitHub release 在这台机器上被墙**，所以它认 `CHEZMOI_BIN` 这个
离线入口。实测数据、包名差异（`fdfind` / `batcat`）与逐条网络结论在
[`ecs.md`](ecs.md)。

`bootstrap/windows.bat` 是 Windows 对应物，起点是 `jwu/configs` 的
「clone → `win/install.bat` → `win/config.bat` → 终端拉起 `init.bat`」。现在的分层完全不同：
工具交给 scoop，字体由 scoop 以 per-user 方式装（于是**不需要管理员**），Clink 由终端执行
`session.cmd` 注入（不用 `clink autorun`，因为 `os.setenv` 改不了 cmd 的环境块），环境变量搬进
`HKCU\Environment`，codepage 与别名搬进 Clink Lua——
`win/` 整个目录（`install.bat` / `init.bat` / `cmds/*.cmd`）随之删除。完整推导与踩到的坑
（尤其**批处理必须 CRLF**）见 [`docs/windows-shell.md`](windows-shell.md)。用 `.bat` 而不是
PowerShell 是为了和原来的 Windows 脚本层一致；批处理没有 `curl | sh` 那样的管道形式，所以
入口是「先下到 `%TEMP%` 再执行」两行。

**Linux 与 macOS 的 bootstrap 是各自平台上唯一需要 root 或终端的脚本。** Linux 侧的 sudo
动作：装 46 个包、yay 与 AUR 的 xwayland-satellite-git、`chsh`（走 PAM，同样需要终端）、TTY
字体、drivetemp、mihomo 的 AUR 包与 drop-in 与面板、sudoers 的免密窗口（见下）。
macOS 侧只有两处：`chsh`，以及首次把 Homebrew 的 zsh 加进 `/etc/shells`。
**Windows 侧不需要任何提权**：scoop 是 per-user 安装，字体 manifest 也写
`%LOCALAPPDATA%\Microsoft\Windows\Fonts`，所以 `bootstrap/windows.bat` 与 `chezmoi apply`
都既不需要管理员、也不需要终端。`run_*` 脚本只剩不需要 root 的部分——这正是 Oh My Zsh 与
zsh-autosuggestions 在两侧都留在 `run_once_before_10`、而不进 bootstrap 的原因，也是 Herdr
app 留在 `run_onchange_before_14-herdr.sh.tmpl` 的原因。

这个切分是刻意的，而不是为了好看：sudo 的 `tty_tickets` 让凭据缓存按 TTY 隔离，非 TTY 的
子进程无法输入密码；而 chezmoi 又会在任一 run 脚本失败时中止整个 apply。把 root 工作集中
在 bootstrap，`chezmoi apply` 才能在没有终端的自动化环境（CI、包装脚本、agent）里跑——
实测退出码 0。

`bootstrap/` 和 `docs/`、`scripts/` 一样必须在 `.chezmoiignore` 里排除——否则 chezmoi 会在
home 目录创建 `~/bootstrap/arch.sh`。

## 源布局与来源映射

chezmoi 命名规则：`dot_` = 前置点，`executable_` = 可执行位，`private_` = 0600，
`.tmpl` = 模板。「来自」列是迁移期的比对依据，这些文件迁完后原仓库即删除。

```
dot_zshrc.tmpl                         ← configs: linux/.zshrc + mac/.zshrc 合并
dot_aerospace.toml                     ← desktop-settings: aerospace/.aerospace.toml（mac）
dot_omnisharp/omnisharp.json           ← configs: common/.omnisharp/
dot_config/
  alacritty/alacritty.toml             ← configs: linux/.config/alacritty/
  autostart/nm-applet.desktop          ← configs: linux/.config/autostart/
  chrome-flags.conf                    ← 本机手写，无旧仓库来源（见「浏览器代理」）
  chromium-flags.conf                  ← 同上
  environment.d/fcitx5.conf            ← configs: linux/.config/environment.d/
  fcitx5/private_profile               ← desktop-settings: fcitx5/profile（600 → private_，见下）
  fcitx5/conf/classicui.conf           ← desktop-settings: fcitx5/classicui.conf
  ghostty/config.ghostty               ← configs: linux/.config/ghostty/
  ghostty/titlebar*.css                ← configs: linux/.config/ghostty/
  git/config.tmpl                      ← configs: common/.gitconfig
  gitui/theme.ron                      ← configs: common/.config/gitui/
  glow/one-dark.json                   ← configs: common/.config/glow/
  gtk-4.0/gtk.css                      ← configs: linux/.config/gtk-4.0/
  hypr/*                               ← configs: linux/.config/hypr/
  mimeapps.list                        ← 本机手写，无旧仓库来源（见「浏览器代理」）
  neovide/config.toml                  ← configs: common/.config/neovide/
  nvim/init.lua                        ← configs: common/.config/nvim/
  starship.toml.tmpl                   ← configs: linux/ + mac/ 合并
  swaylock/config.tmpl                 ← configs: linux/.config/swaylock/
  swaylock/backgrounds/*.webp          ← configs: linux/backgrounds/（6 张）
  waybar/*                             ← configs: linux/.config/waybar/
  yazi/{yazi.toml,theme.toml}          ← configs: common/.config/yazi/
  zed/settings.json.tmpl               ← desktop-settings: zed/settings.json
dot_local/
  bin/executable_niri-clipboard-history  ← configs: linux/.local/bin/
  bin/executable_niri-lock
  bin/executable_niri-open-terminal-below
  share/applications/neovide.desktop     ← configs: linux/neovide.desktop
  share/fcitx5/themes/jwu/theme.conf     ← desktop-settings: fcitx5/themes/jwu/
  share/fcitx5/rime/default.custom.yaml  ← desktop-settings: rime/
  share/fcitx5/rime/rime_ice.custom.yaml
  share/icons/**                         ← configs: linux/.local/share/icons/
dot_pi/agent/
  agents/*.md                          ← pi-config: agents/
  prompts/commit.md                    ← pi-config: prompts/
  skills/**                            ← pi-config: skills/
  themes/one-dark.json                 ← pi-config: themes/
  keybindings.json                     ← pi-config
  APPEND_SYSTEM.md                     ← pi-config
  create_settings.json.tmpl            ← 新机器的初始 settings.json（`create_`；托管键另有 run_after 同步）
  create_mcp.json                      ← 新机器的初始 mcp.json（内置 MCP，同上）
  extensions/pi-ask.json              ← pi-ask 设置（真源；在 /ask-settings 里改设置会被写回）
  extensions/pi-tui-animations.json    ← pi-animations 设置（同上）
# macOS 专有（本机不存在，从仓库搬入）
dot_aerospace.toml                         ← desktop-settings: aerospace/.aerospace.toml
dot_config/ghostty/config                  ← configs: mac/.config/ghostty/config
Library/Rime/squirrel.custom.yaml          ← desktop-settings: rime/squirrel.custom.yaml
# macOS 专有（本机存在，从本机收进）
private_Library/private_Application Support/PixPin/Config/PixPinConfig.json ← 见 docs/pixpin.md
# Windows 专有（本机不存在，从仓库搬入）
AppData/Roaming/alacritty/alacritty.toml   ← configs: win/alacritty.toml
# starship 后来不再是 Windows 专有：Windows 也读 ~/.config/starship.toml，
# 于是回到共用的 dot_config/starship.toml.tmpl。见「Windows 接入」
AppData/Roaming/Rime/weasel.custom.yaml    ← desktop-settings: rime/weasel.custom.yaml
AppData/Local/clink/clink_settings         ← configs: win/clink_profile/
AppData/Local/clink/{clink,fzf,zoxide}.lua ← configs: win/clink_scripts/
AppData/Local/nvim/init.lua                ← configs: common/.config/nvim/init.lua
AppData/Roaming/neovide/config.toml        ← configs: common/.config/neovide/
AppData/Local/glow/Config/one-dark.json    ← configs: common/.config/glow/
AppData/Roaming/gitui/theme.ron            ← configs: common/.config/gitui/
AppData/Roaming/yazi/config/*.toml         ← configs: common/.config/yazi/
AppData/Roaming/Zed/settings.json          ← Windows 接入时从本机收进（Unix 侧是 dot_config/zed/）
.wezterm.lua                               ← configs: common/.wezterm.lua（仅 Windows）
.chezmoiignore
bootstrap/arch.sh
run_*.sh
```

两处**路径重映射**（源与目标层级不同，不能整体搬）：

- `linux/backgrounds/*.webp` → `~/.config/swaylock/backgrounds/`
- `linux/neovide.desktop` → `~/.local/share/applications/neovide.desktop`

### 属性前缀会进源路径

chezmoi 依据权限位给源文件加前缀，所以**源路径与目标路径不一定逐字对应**。本仓库里目前有
九个，其中 `private_` 那个曾经绊了一下：`run_onchange_after_40-fcitx5.sh.tmpl` 的 `include`
写目标路径 `profile` 会直接渲染失败，必须写源路径 `private_profile`。

| 源路径 | 目标 | 权限 |
| --- | --- | --- |
| `dot_config/fcitx5/private_profile` | `~/.config/fcitx5/profile` | 600 |
| `private_dot_pi/private_agent/**` | `~/.pi/agent/**` | 700（目录） |
| `private_Library/Rime/squirrel.custom.yaml` | `~/Library/Rime/squirrel.custom.yaml` | 700（目录） |
| `private_Library/private_Application Support/PixPin/Config/PixPinConfig.json` | `~/Library/Application Support/PixPin/Config/PixPinConfig.json` | 700（目录，`Application Support` 一节也带前缀） |
| `dot_config/waybar/scripts/executable_disk-temp.sh` | `~/.config/waybar/scripts/disk-temp.sh` | 755 |
| `dot_local/bin/executable_niri-clipboard-history` | `~/.local/bin/niri-clipboard-history` | 755 |
| `dot_local/bin/executable_niri-lock` | `~/.local/bin/niri-lock` | 755 |
| `dot_local/bin/executable_niri-open-terminal-below` | `~/.local/bin/niri-open-terminal-below` | 755 |

后加的三个 `private_` 来自 macOS 接入，它们不是风格选择：git **完全不记录目录权限**，文件也
只记录可执行位，所以 home 目录上的 `0700` / `0600` 除了写进源文件名没有别处可以表达。chezmoi 的
默认值是目录 `0755`、文件 `0644`，而 `~/.pi` 里躺着 `auth.json`、`~/Library` 是 macOS 的私有
目录，两者都不该被放宽成「本机其他用户可浏览」。代价是同一份源在 Linux 上也会收敛到相同的
权限位——这正是想要的，Linux 侧没有理由比 macOS 更宽松。

`configs` 的 `common/` 概念在本仓库消失：`common` + `linux` + `mac` 三份塌缩成一份文件加模板分支。

### 已导入的文件

阶段 1 与平台搬入已完成（见「实施状态」）。当前源里共 **110 个目标文件**（去重口径 = Linux
目标 + macOS 专有 + Windows 专有）：**87 个 Linux 目标 + 6 个 macOS 专有 + 17 个 Windows
专有**；23 个 `.tmpl`（其中 10 个是 `run_*` 动作脚本），3 个 `create_` 目标。`chezmoi diff`
在 Linux 上为空，macOS / Windows 目标由 `.chezmoiignore` 按 OS 排除。数字于 2026-10-09 重算
（三个平台各 87 / 37 / 39，后两个减去 Linux 目标集得 6 / 17）。

数字这样复现：当前平台直接跑 `chezmoi managed --include=files`；另两个平台把
`.chezmoiignore` 里的 `.chezmoi.os` 替换成 `"linux"` / `"darwin"` / `"windows"` 字面量各存
一份临时源，再用 `chezmoi --source <临时源> managed --include=files`，最后 `comm` 去重相减。

> Windows 接入又添了 5 个 Windows 目标（yazi / gitui / glow / zed），见「Windows 侧」。

## 模板化的文件

| 文件 | 差异 | 处理 |
| --- | --- | --- |
| `dot_zshrc.tmpl` | 26 行（Linux 独有 ZVM / waybar announce / `PI_NERD_FONTS`；macOS 独有 brew nvm 与 `/Applications/*` alias） | **已完成**：`{{ if eq .chezmoi.os }}` 分支，两侧渲染逐字节一致 |
| `dot_config/starship.toml.tmpl` | Linux / macOS 差 2 行（`>` vs `❯`）；Windows 接入时又多了 `add_newline = false` | **已完成**：三平台一份模板、一个目标（`~/.config/starship.toml`） |
| `waybar/modules.json` | 当前是 `__WAYBAR_MODULE_DIR__` 占位符经 `sed` 生成的绝对路径 | `{{ .chezmoi.homeDir }}/.config/waybar` |
| `swaylock/config` | 同理，`__SWAYLOCK_BACKGROUND_DIR__` | `{{ .chezmoi.homeDir }}/.config/swaylock/backgrounds` |
| `git/config.tmpl` | `gh` 写入的 credential 段含 `/home/jwu` | 模板化 `{{ .chezmoi.homeDir }}`，见下 |
| `alacritty.toml.tmpl` | 两侧是**两份独立配置**而不是新旧版本：macOS 那份绑 `cmd+n` / `cmd+w`、字号 16；Linux 那份对着 `config.ghostty` 重写过，注释全在讲 niri / Wayland / `sctk-adwaita` | `{{ if eq .chezmoi.os }}` 两分支各放全文，两侧渲染逐字节一致 |

waybar 的 `module_path` 和 swaylock 都不展开 `~`（见 `docs/waybar.md`、`docs/lockscreen.md`，
两文件随 `configs` 迁入），必须有绝对路径，`.chezmoi.homeDir` 正好提供这个，且不再需要
`sed` 这一步。

**已完成**：阶段 1 导入时，`waybar/modules.json` 与 `swaylock/config` 存的是**已替换的绝对
路径**（`/home/jwu/...`），因为它们是从 home 目录读的。两者已加 `.tmpl` 后缀并替换成
`.chezmoi.homeDir`，是等价变换（`diff` 保持为空）。

### `~/.config/git/config` 与 gh 抢写

实测 home 目录版本比 `common/.gitconfig` 多出 `gh auth login` 自动写入的段：

```
[credential "https://github.com"]
	helper =
	helper = !/home/jwu/.local/bin/gh auth git-credential
```

**`[include]` 分离解决不了这个问题**：`gh` 写的是 git 的默认全局位置
`~/.config/git/config`，不管里面有没有 include，它照样会往这个文件里写，只是把冲突
换了个位置。

实际采用的方案是**把 credential 段模板化**：Linux 用 `.chezmoi.homeDir` 拼出的绝对路径，
其余平台用 PATH 上的 `gh`。

```ini
# dot_config/git/config.tmpl
[credential "https://github.com"]
	helper =
	helper = !{{ if eq .chezmoi.os "linux" }}{{ .chezmoi.homeDir }}/.local/bin/gh{{ else }}gh{{ end }} auth git-credential
```

选择的理由：Linux 那边的 gh 是 `~/.local/bin` 下的便携版，绝对路径正是 `gh` 自己会回填的
内容，`diff` 稳定且保持为空，硬编码 `/home/jwu` 同时消除。macOS 的 gh 来自 Homebrew
（`/opt/homebrew/bin/gh`），Windows 的来自 `~/bin`，两者都在 PATH 上，写死绝对路径反而
会绑死 brew 前缀（Apple Silicon 与 Intel 不同）。代价是 chezmoi 与 `gh` 名义上共管一个
文件——若 `gh` 某次改了格式，`chezmoi diff` 会显示差异，`chezmoi apply` 规范化回去，功能
不受影响。

同时保持 XDG 路径 `~/.config/git/config` 而**不是** `~/.gitconfig`，否则会在 `~` 下意外
创建 `~/.gitconfig`。

### 公共层与个人层

macOS 接入时发现两个平台其实共用同一批设置，只是各自把「身份」放进了不同的文件：Linux 把
`[user]` 与 `[http] proxy` 硬编码进 `~/.config/git/config`，macOS 用 `~/.gitconfig` 的
`includeIf` 按目录切换身份。同一份 `[delta]` / `[core]` / `[i18n]` 于是被维护了两遍。

现在按 git 自己的读取顺序分层，**并且只纳管公共的那一层**：

| 层 | 文件 | 内容 | 归属 |
| --- | --- | --- | --- |
| 公共 | `~/.config/git/config`（`dot_config/git/config.tmpl`） | `[init]`、`[core]`、`[interactive]`、`[delta]`、`[i18n]`、`[credential]` | 本仓库 |
| 个人 | `~/.gitconfig` | Linux：`[user]` + `[http] proxy`；macOS：`[user] useConfigOnly` + `includeIf` 与两个身份文件 | **每台机器手工维护** |

git 先读 XDG 那份、再读 `~/.gitconfig`，后者覆盖前者，所以个人层天然优先——不需要任何
`[include]` 把两者缝起来，也不存在「谁先加载」的顺序问题。

**个人层不进仓库是刻意的。** 它含邮箱、人名（macOS 这边是 `~/.gitconfig` 加它 `includeIf` 引用
的 `~/.gitconfig-<身份>`）以及 `~/dev/<雇主>/` 这样的工作目录结构，那是本机配置，不是可以
公开的源。曾经把这一层做成 `dot_gitconfig.tmpl` 纳管过，后来用 `chezmoi forget` 摘掉了：它删除
源条目但保留 home 目录文件，所以那几份文件原样留在家里，只是不再由 chezmoi 过问。新机器上要手工
配一次身份。

`gh` 回填 credential 段时走的是 git 的 global 写入路径：`~/.gitconfig` 存在就写它，不存在
才落到 `~/.config/git/config`。所以个人层建好之后，`gh auth login` 不再污染仓库管的公共层，
两次 apply 之间的 `diff` 也不会因为一次登录而变脏。macOS 那台实测过写入落点
（`git config --global --add` 写的是 `~/.gitconfig`）。

## pi 的可变状态

`~/.pi/agent/` 下的文件分三类：

| 类型 | 文件 | 处置 |
| --- | --- | --- |
| 静态资源（pi 只读） | `agents/`、`skills/`、`prompts/`、`themes/` | **已纳入**，源是真源 |
| 人工维护的配置 | `keybindings.json`、`APPEND_SYSTEM.md` | **已纳入**，源是真源 |
| 会被 pi 回写 | `settings.json`、`mcp.json` | **已纳入**：`create_` 打底，`settings.json` 的托管键再由 `run_after_` 脚本同步 |
| 设置面板会回写 | `extensions/*.json`（pi-ask、pi-animations） | **已纳入**，源是真源；只有改设置时才被写回 |
| 凭据与运行时 | `auth.json`、`sessions/`、`models-store.json`、`*-cache.json`、`install/`、`bin/`、`npm/` | **绝不纳入** |

`settings.json` 会被 pi 写入 `lastChangelogVersion`（看过哪版 changelog）、
`defaultProvider` / `defaultModel` / `defaultThinkingLevel`（`/model` 切换），`mcp.json` 会被
`/mcp` 改写（改 exposure 或启用、禁用 server 时，写回的是定义该 server 的那份文件）。这两份用
`create_` 前缀：**只在目标不存在时**渲染一次，之后不再碰。新机器因此
拿到一份能开箱用的配置，本机后来被 pi 改成什么样，都不会在下次 apply 时被抹掉。

代价是源与磁盘会漂移，所以跨机器必须一致的那几个键另走一条**字段级**通道：
Windows 用 `run_after_55-pi-settings-sync.ps1.tmpl` 在每次 apply 时通过 Node.js 同步
`create_settings.json.tmpl` 的完整 `packages` 列表，保留其他本机设置。已有机器只靠 `create_`
会漏掉新扩展，也会继续加载已替换的包。更新后在 Herdr 终端重启 Pi，让它加载 `hc_subagent`。

macOS / Linux 的 `run_after_55-pi-settings-sync.sh.tmpl` 每次 apply 渲染 `create_settings.json.tmpl`，把
`$schema`、`packages`、`defaultTools`、`theme`、`tuiMode`、`quietStartup`、
`defaultProjectTrust`、`hideThinkingBlock`、`codemode.inlineBudget` 合并进已存在的文件。
`skills` 只合并三条 `-~/.agents/skills/…/SKILL.md` 排除规则，并替换当前用户旧的绝对路径写法。
Pi 展开 `~`，由 `@johnnywu/pi-config` 的 `local-orca-skills` 在 Orca 会话里按需加载原文件。
其他技能来源和规则保持原顺序，
其余键（`defaultProvider` / `defaultModel` / `defaultThinkingLevel` / `lastChangelogVersion`，
以及 pi 或扩展以后新加的任何键）原样保留。合并是幂等的：内容一致就不写盘，所以既不在
mtime 上与 pi 抢文件，也不留下非空的 `chezmoi diff`。

`$schema` 是 pi 发布的编辑器校验入口：`settings.json`、`keybindings.json` 与主题各有一份
`https://pi.dev/schemas/*.schema.json`（与 npm 包内 `schemas/` 逐字节一致）。
`settings.json` 把 `$schema` 列进托管键，是为了让已有机器也拿到——`create_` 只在目标不存在时
渲染。`keybindings.json` 与 `themes/one-dark.json` 是纯真源，直接写在源里即可；后者原先指向
`raw.githubusercontent.com` 的源文件路径，上游搬家后那个 URL 已经 404。
`mcp.json` 没有 schema（`pi.dev/schemas/mcp.schema.json` 是 404），`extensions/*.json` 的
schema 归各扩展自己（pi-ask 是 `src/config/schema.ts` 里的 zod），两者都不加。
`models.json` 含 per-provider 的 `apiKey`，按「绝不纳入」处理，它的 `$schema` 只存在本机那份。

为什么不整份当纯真源管：那样 `/model` 切一次模型、pi 读一次 changelog，都会变成 apply 要撤销的
差异。为什么不用 chezmoi 的 `modify_` 目标类型：它要求脚本在 Windows 上也能执行，而这份源是
Linux / macOS / Windows 共用一份（见「脚本层」）。

非托管键的取值仍是**新机器的初始值**：`create_settings.json.tmpl` 的 `defaultProvider` /
`defaultModel` 让新机器默认使用 `magpie` 的 `codex/gpt-6.3-astra`，不预设全局 `defaultThinkingLevel`，之后跟着 `/model` 走。
`extensions` 初始为空。macOS / Linux 的同步脚本只管理三条精确排除规则，保留其他本机条目。
在 `~/.pi/agent/npm/node_modules/@johnnywu/pi-config/extensions/local-orca-extensions.ts`
可用时，脚本为 `~/.pi/agent/extensions/` 下的 `orca-agent-status.ts`、`orca-prefill.ts`、
`orca-titlebar-spinner.ts` 各写入一条以 `-~/` 开头的规则。加载器仅在
`ORCA_STRUCTURED_SESSION` 或 `ORCA_TERMINAL_HANDLE` 有值时导入已排除的原文件。
Orca 继续维护原文件。首次安装 pi-config 后再同步一次才启用隔离。加载器缺失时再次同步会撤销
这三条规则，恢复默认发现。Windows 只同步 `packages`，保持默认发现。

`packages` 中的 `npm:@johnnywu/pi-config` 提供扩展，pi 安装发布包时
也会安装其依赖 `@johnnywu/pi-agent-profiles`。日常用 `pi update --all` 一起更新 pi 与扩展包。
内置 MCP 保持启用：`pi-mcp-adapter` 退役后 `/mcp` 归内核，server 定义落在
`~/.pi/agent/mcp.json`（源 `create_mcp.json`），依据见 pi 文档 `mcp.md`。`packages` 由同步脚本托管，所以这条迁移对已有机器同样生效。细节见「pi-mcp-adapter
退役，改用内置 MCP」。

`packages` 自 2026-09-30 起是**托管键**，源里的列表就是每台机器上的列表：源里存的是 npm
包名（`npm:@johnnywu/pi-filechanges` …），所以 macOS 那台开发机原先手工换成的 `~/dev/jwu/*`
本地路径会被下一次 apply 覆盖回包名版；要保住本地路径，得把它们写进源（可按 `.chezmoi.os` 分支），不能只写在一台机器上。出于同样的原因，在 pi 里临时 `pi install`
的包会在下次 apply 时被源列表重排或删掉，想长期保留就得写进源。

`extensions/` 下的 `pi-ask.json`、`pi-tui-animations.json` 和 `pi-filechanges.json` 按真源纳入。
pi-ask 和 pi-animations 只在用户通过各自的设置命令主动改设置时回写，pi-filechanges 只读取
配置。扩展回写或手动编辑后，`chezmoi diff` 会显示差异，可用 `/collect` 回收。
pi-ask 和 pi-animations 先前按「排除」处理（诱因是 `pi-config` 的
`"pi-ask: sync config back to schemaVersion 5"` 提交那次写回），2026-09 起改为按真源纳入。

`packages` 里的 `@johnnywu/pi-ask` 是上游 `@eko24ive/pi-ask` 的本地 fork（仓库在
`~/dev/pi-ask`），加了 `alt+a` 折叠 ask 面板等改动。当前版本优先读取
`~/.pi/agent/extensions/pi-ask.json`，仓库沿用已有键位并跟随这个文件名。
上游有更新时在 `~/dev/pi-ask` 里 `git fetch upstream && git rebase upstream/main`，
再升版本发布到 npm，新机器就装到新版。

`@johnnywu/pi-media-gen`（原 `@johnnywu/pi-image-gen`）的 `media-gen/config.json` 用
`private_media-gen/create_private_config.json` 提供初始值。新机器默认用 `gpt-image-2` 生图、
`grok-imagine-video-1.5` 生成视频，渠道顺序由 `defaultProviders` 指定。已有配置由扩展维护，
后续 apply 保留本机选择。凭据 `auth.json` 和探测缓存 `catalog.json` 不入库。

### 项目级：仓库根的 `.pi/`

仓库根的 `.pi/` 是 pi 的**项目级**配置，只在把本仓库当工作目录时加载，不进 home 目录，
与上面那份 `~/.pi/agent/` 是两套互不相干的东西。它放两个方向相反的命令：

- `prompts/apply.md` —— `/apply`，源 → home 目录：先把本地源同步到 `origin`，`diff` 比对 →
  等确认 → `apply`，再跑一次检查脚本退出码和输出，最后确认文件 diff 为空
- `prompts/collect.md` —— `/collect`，home 目录 → 源：把 home 目录侧的改动回收进仓库

`/apply` 比对前先 `git fetch --prune origin` 并同步：这仓库同时驱动多台机器，落在过期基线
上的提交会变成分叉。能快进走 `--ff-only`，分叉走 `--rebase`，任何冲突都**中止整个命令**，
要求先把 git 解决干净——不带着冲突去 `apply`。`/collect` 不参与这一步。两个命令都刻意不含
提交动作，提交仍由人显式跑 `/commit`；它们也都不负责**入库**（把会话谈定的改动写进源），
入库仍然是在会话里直接编辑源文件。

`/collect` 的判据是 `chezmoi status` 的**第一列**——它表示 home 目录相对 chezmoi 上次写入的
差异，所以第一列非空即 home 目录侧漂移（`/apply` 的活），第一列为空、第二列为 `M` 才是源侧
改动。回收靠 `chezmoi re-add`，它自己会跳过模板，`create_` 文件连 `status` 都不显示，
构建产物（`~/.local/bin` 下那类）也不是受管目标，因此手工要做的只剩两件：把模板漂移
**语义合并**回模板（而不是把渲染结果整份写进去），以及判断 home 目录里未被管理的新配置
要不要纳入。

它不需要在 `.chezmoiignore` 里排除：chezmoi 本来就忽略源目录里以点开头的条目。反过来，
往那里加 `.pi` 是错的——`.chezmoiignore` 匹配目标路径，加进去会连 `~/.pi` 一起踢出管理
范围。见 [`chezmoi-notes.md`](chezmoi-notes.md)。

项目级配置要等 project trust 授予之后才加载，所以首次用到 `/apply` 的机器要先信任本仓库。

## fcitx5 的运行时边界

`~/.local/share/fcitx5/rime/` 实测 **156 MB**，内含下载的词库、编译产物 `build/` 和用户词频
`user.yaml`。`desktop-settings/AGENTS.md` 明确写了这些不进仓库。本仓库只纳入 5 个用户补丁：

```
~/.config/fcitx5/profile
~/.config/fcitx5/conf/classicui.conf
~/.local/share/fcitx5/themes/jwu/theme.conf
~/.local/share/fcitx5/rime/default.custom.yaml
~/.local/share/fcitx5/rime/rime_ice.custom.yaml
```

`conf/cached_layouts`、`conf/notifications.conf` 是 fcitx5 运行时生成，不纳入。
`~/.config/fcitx5/` 与 `rime/` 下现存 50 个 `*.bak.*` 也不纳入。

## Windows 侧

`win/config.bat` 原本不是复制内容，而是**生成引用文件**：`%APPDATA%\alacritty\alacritty.toml`
里写 `import = ["%MY_CONFIGS%\alacritty.toml"]`，nvim / neovide / wezterm 同理。chezmoi 接管
内容文件后这些指针全部失去意义，`config.bat` 已**退役删除**。

### 已确定的目标路径

`init.bat` 揭示了 win 侧的真实模式：它**不复制**配置，而是靠环境变量与参数**原地引用
仓库**：

```bat
clink inject --quiet --profile "%MY_CONFIGS%\clink_profile" --scripts "%MY_CONFIGS%\clink_scripts"
set "STARSHIP_CONFIG=%MY_CONFIGS%\starship.toml"
call "%MY_CONFIGS%\cmds\aliases.cmd"
```

按「改成 chezmoi 复制到位」的决定，已搬入的 10 个文件及目标：

| 源（仓库） | chezmoi 目标 |
| --- | --- |
| `win/alacritty.toml` | `AppData/Roaming/alacritty/alacritty.toml` |
| `win/starship.toml` | 不复存在：并入共用的 `dot_config/starship.toml.tmpl` |
| `win/clink_profile/clink_settings` | `AppData/Local/clink/clink_settings` |
| `win/clink_scripts/{clink,fzf,zoxide}.lua` | `AppData/Local/clink/` |
| `desktop-settings/rime/weasel.custom.yaml` | `AppData/Roaming/Rime/weasel.custom.yaml` |
| `configs/common/.config/nvim/init.lua` | `AppData/Local/nvim/init.lua` |
| `configs/common/.config/neovide/config.toml` | `AppData/Roaming/neovide/config.toml` |
| `configs/common/.wezterm.lua` | `.wezterm.lua`（仅 Windows） |

最后三行原先由 `config.bat` 生成 `dofile` / `include` 指针转发到 `common/`，现在部署的是
真实内容。

`win/init.bat` 一度按新架构重写过，随后判定它不该存在：终端自己执行 `session.cmd`，环境变量进
`HKCU\Environment`，codepage 与别名进 `session.lua`。`win/` 目录已删除，见
[`docs/windows-shell.md`](windows-shell.md)。

### 未纳入，及原因

- **`win/nu/*.nu` 是过时孤儿，跳过**。它没有任何脚本部署，含旧机器的真实路径
  （`e:\Alacritty\settings\`、`E:\Alacritty\vendor\starship.exe`），且用的是 nushell 旧
  语法 `let-env`。重写需要先确定 nushell 版本与目标位置（`%APPDATA%\nushell\`）。
- **`desktop-settings/totalcmd/wincmd.ini` 只取一份脱敏基线**。真正的原因不是「含本机安装
  状态」，而是 **TC 会持续重写同一个文件**：`Savepath` / `Savepanels` / `SaveCommands` /
  `SaveHistory` 默认全开，面板路径、搜索历史、插件 checksum 与按分辨率命名的窗口几何节
  （`[2560x1440 (8x16)]`）都由它写回去。纳入 managed 的话每次 `apply` 都会抹掉这些——与
  `~/.pi/agent/settings.json` 同类。所以
  `AppData/Roaming/GHISLER/create_wincmd.ini` 只在目标缺失时写一次，且只含偏离 TC 默认值
  的五行加 `[Shortcuts]`、`[Colors]`、`[AllResolutions]` 三节；旧快照里那几十个
  `[Configuration]` 键逐项对照官方帮助后确认**全等于默认值**，写进去只会让基线与未来的
  默认值脱钩。见 [`totalcmd/totalcmd-config.md`](totalcmd/totalcmd-config.md)。

  TC 自己另有一招：`AlternateUserIni` 与 `RedirectSection`（官方帮助 "Using multiple ini
  files"）能把易变节分出去，让主 ini 只读。没有采用——主 ini 的骨架漏掉哪个节，那个节就
  会留在受管文件里被回写。

`win/` 整个目录后来被删除：`install.bat`（便携工具下载器）与 `cmds/addfonts.cmd` 由 scoop
取代，`init.bat` 由终端的 `session.cmd` + `AppData/Local/clink/session.lua` 取代，
`aliases.cmd`/`timer.cmd` 随之成了孤儿。见 [`docs/windows-shell.md`](windows-shell.md)。

chezmoi 在 Windows 上以 `%USERPROFILE%` 为 home 目录，`%APPDATA%` 即 `AppData/Roaming`。

### Windows 接入时补的三处

**(a) Unix 目标在 Windows 上仍被 managed，`.chezmoiignore` 只有单向排除。** 和 macOS 那次
（见「已完成：macOS 接入」）同一个形状：Windows 目标在 Linux 上被排除，反过来 Linux/macOS 的
`~/.config` 目标却没在 Windows 上排除。`managed` 从 35 降到 31。其中 nvim / alacritty /
neovide 是**重复**（Windows 的真目标在 AppData 里），yazi / gitui / glow / zed 是**错位置**
（这些应用在 Windows 上读 `%APPDATA%` / `%LOCALAPPDATA%`，不读 `~/.config`）。
`.config/ghostty` 是空父目录的特例：它的每个文件都被平台块排除了，只剩目录，chezmoi 仍会创建
`~/.config/ghostty`——所以整目录也要排。

**(b) 启动 clink 的接线原先只存在于生成指针里。** 旧的 `%APPDATA%\alacritty\alacritty.toml`
不止转发内容，还带 `[terminal.shell] program=cmd /s /k init.bat`；`~/.wezterm.lua` 同理带
`default_prog`。这段是 `config.bat` 生成的，退役后就没有落点了。中途试过把它整条去掉：
`clink autorun install` 让 Clink 在每个 cmd 里自己加载，终端只起普通的 `cmd.exe`。但 Clink 的
`os.setenv` 改不了 cmd 自己的环境块，starship 因此拿不到 `STARSHIP_CONFIG`，所以最终仍回到
终端执行 `session.cmd`。详见 [`docs/windows-shell.md`](windows-shell.md)。

**(c) `run_*.sh` 在 Windows 上必然失败：`exec(3)` 不认 shebang。** 实测 `chezmoi apply` 把脚本
写到临时文件后直接 exec，Windows 报 `%1 is not a valid Win32 application`。`.chezmoiignore`
拦不住脚本（脚本没有目标路径），`20`/`30` 那种「`exit 0` 短路」也**执行不到**——失败发生在
解释器起来之前。按 chezmoi 官方做法改成：8 个脚本全部带 `.tmpl`，最外层
`{{ if ne .chezmoi.os "windows" -}} ... {{ end -}}`（两个 macOS 专属的用
`{{ if eq .chezmoi.os "darwin" }}`），其余平台上渲染为**空字符串**，chezmoi 就不执行它。
Linux / macOS 的渲染逐字节不变（已逐个比对）。

## 脚本层：`run_` 前缀

语义如下。2026-09-30 更正了 `run_once_` 那一行：原先记的是「内容改动后不执行」，与
chezmoi 官方文档和本机 `scriptState` 都不符——`run_once_` 同样会在内容变化时重跑。

| 前缀 | 第 1 次 apply | 第 2 次 apply | 内容改动后 | 改回曾跑过的内容 |
| --- | --- | --- | --- | --- |
| `run_once_` | 执行 | 不执行 | **执行** | 不执行 |
| `run_onchange_` | 执行 | 不执行 | **执行** | **执行** |
| `run_` | 执行 | 执行 | 执行 | 执行 |
| `run_after_` | 与文件部署的相对顺序（在所有文件落盘后执行） | | | |

`run_once_` 与 `run_onchange_` 只差最后一格。官方文档的措辞是：`run_once_`「只有在相同内容未曾
成功跑过时才执行」，`run_onchange_`「内容变化就执行，即使相同内容曾成功跑过」。也就是前者的
判据是「这个内容版本跑过没有」，后者是「与上次是否相同」。

本机证据（chezmoi v2.72.2）：`scriptState` 里 `10-shell-tools.sh`（`run_once_`）有三条记录，
三条的 key 是三个不同版本的**渲染后**内容 SHA256，最新的 `d457426e…` 正是当前内容——
2026-09-30 改了一句提示文案，下一次 apply 就重跑了它，并写下新记录。

前缀可组合，如 `run_once_after_foo.sh`、`run_onchange_after_bar.sh`。**没有合法前缀的
`.sh` 文件会被当成目标文件在 home 目录创建**（实测：`badprefix_test-c.sh` 被创建成
`~/badprefix_test-c.sh`），所以所有动作脚本必须带前缀。

`run_after_55-pi-settings-sync.sh.tmpl` 是目前唯一的 `run_`（每次 apply 都跑）实例，它不部署
文件，而是把托管键合并进 `create_` 目标 `~/.pi/agent/settings.json`（见「pi 的可变状态」）。
选 `run_` 而不是 `run_onchange_`：`run_onchange_` 只按**脚本自身内容**记账，而这个脚本的值来自
它渲染的模板，模板改了脚本内容不变，就不会重跑。跑十次与跑一次等价是它自己的性质——没有
差异就不写盘。

从两个退役仓库迁入的动作：

| 原位置 | 迁入后 | 说明 |
| --- | --- | --- |
| `configs/linux/install.sh` 的 pacman 装包 | `bootstrap/arch.sh` 的 `install_packages()` | 需要 sudo，留在 bootstrap（见下） |
| `configs/linux/install.sh` 的 `gcc -o gpu-watch` | `run_onchange_after_20-build-gpu-watch.sh.tmpl` | `gpu-watch.c` 变更即重编译 |
| `configs/linux/config.sh` 的 CFFI 重编译 | `run_onchange_after_30-build-niri-windows.sh.tmpl` | 现有 `wnmw_is_installed` 版本戳比对逻辑，正是 `run_onchange_` 的语义 |
| `configs/linux/config.sh` 的 `sudo sed /etc/vconsole.conf` | `bootstrap/arch.sh` 的 `set_tty_font()` | 需要 sudo |
| `configs/linux/config.sh` 的 `modprobe drivetemp` + `/etc/modules-load.d` | `bootstrap/arch.sh` 的 `load_drivetemp()` | 需要 sudo |
| `configs/linux/config.sh` 的 `rm nvme-temp.sh` | `run_once_before_10-shell-tools.sh.tmpl` 的 `cleanup_stale()` | 一次性清理，无需 root |
| `desktop-settings/fcitx5/install-linux.sh` | `run_onchange_after_40-fcitx5.sh.tmpl` | **必须缩水**，见下 |
| `desktop-settings/fcitx5/update-rime-dict.sh` | 一并迁入，保持手动 | 词库维护工具，不自动化 |
| `desktop-settings/mac/install.sh` 的 `aerospace reload-config` | `run_onchange_after_70-aerospace.sh.tmpl` | 复制那半由 chezmoi 接管，只剩重载；不启用 AeroSpace 原生的 `auto-reload-config`，见下 |
| `desktop-settings/inputsource-pro/` 的说明与截图 | 文档（含截图的文字）迁入 `docs/inputsource-pro/` | 配置本身不迁，改用应用自己的导出/导入，见下 |
| `install-arch/install.sh` | `bootstrap/arch.sh` | 见「安装入口」 |
| `configs/win/install.bat`、`config.bat` | 转成 `bootstrap/windows.bat` 与 scoop 清单 | Windows 装机层 |
| `jwu/dev-settings` 的 mac / win 清单 | `run_onchange_before_12-dev-runtimes.sh.tmpl` + `bootstrap/windows.bat` | 只作清单参考，不依赖那个仓库；见 [`dev-env.md`](dev-env.md) |

`run_onchange_after_40-fcitx5.sh.tmpl` 的缩水要点：原脚本做三件事——复制配置、下载 Rime Ice 词库、
`rime_deployer --build` 并重启 fcitx5。复制那半由 chezmoi 接管后，只剩下后两件。**必须用
`after` 前缀**，因为词库重建必须在 `profile` / `classicui.conf` / `*.custom.yaml` 落盘之后
跑。`desktop-settings/AGENTS.md` 要求的「绝不覆盖 `build/`、用户词频和键盘缓存」这条约束
在缩水后仍须保持。

`run_onchange_after_70-aerospace.sh.tmpl` 只有一行有效代码，但它背后的取舍值得记：AeroSpace
自带 `auto-reload-config = true`（配置文件保存即重载），本可以完全省掉这个脚本。实测它能用
——chezmoi 部署 `~/.aerospace.toml` 时是**替换**而非原地写（inode 每次都变：`45930525` →
`46463436` → `46463443` → `46463454`），而 AeroSpace 的监视扛得住这种替换，三次连续替换
都在 3 秒内自动生效。没选它，是因为常驻的文件监视与「这份配置一年只改几次」不匹配，而
`apply` 时多跑一次 CLI 是零成本。配置里于是显式写着 `auto-reload-config = false`，免得被
读成漏迁。

它还是仓库里第一个 **macOS 专属**的 `run_*`：其余脚本用 `{{ if ne .chezmoi.os "windows" }}`
（Linux 与 macOS 都跑），这一个用 `{{ if eq .chezmoi.os "darwin" }}`，在另两个平台上渲染为空
字符串。为什么不能用脚本内 `exit 0` 短路，见前文「Windows 接入时补的三处」的 (c)。

`run_once_after_80-inputsourcepro.sh.tmpl` 走的是第三条路：它不迁移任何文件，只调 Input
Source Pro 自己的 `inputsourcepro://import?path=…`，把一份手工导出的 `settings.json` 灌
回去。之所以绕着走，是因为它的存储没法纳管：规则在 Core Data 库（`ZAPPRULE` /
`ZKEYBOARDCONFIG`，带 `Z_METADATA` 的模型哈希与 `Z_PRIMARYKEY.Z_MAX` 的主键计数）里，
plist 那份又被 `cfprefsd` 缓存，而且混着 `NSWindow Frame SUUpdateAlert` 与
`SULastCheckTime` 这种每次都会变的值。`run_once_` 而非 `run_onchange_`：规则平时在应用
里改，仓库里存的是恢复用的备份，不是真源。代价是 `run_once_` **一次性消耗**——它在应用
就绪之前跑过一次就再没机会，所以 `input-source-pro` 必须留在 `bootstrap/macos.sh` 的
`CASKS` 里；aerospace 的 `run_onchange_` 没这个约束（脚本内容再变一次就会重跑）。

### pi-config 的编排

Unix 的现有装机脚本仍会准备 `pi-config` checkout：

```
run_once_after_50-pi-config.sh.tmpl
  ├─ 装 pi CLI（npm -g；缺 npm 时只警告）
  ├─ [ -d ~/bin/pi-config ] || git clone git@github.com:jwu/pi-config.git ~/bin/pi-config
  └─ 提示 /reload 生效
```

它**不调用** `pi-config/install.sh`（该脚本已删除）：`settings.json` 与 `mcp.json` 都是 chezmoi
的 `create_` 目标，再复制一遍就是两个所有者争同一份文件（见上节）。Windows 的
`bootstrap/windows.bat` 仍通过 `:ENSURE_PI_CONFIG` 准备 `C:\bin\pi-config`。pi 从 npm 加载
扩展，这两个 checkout 可用于本地开发。Windows 上已有的 `settings.json` 需要手工迁移：在
`packages` 里加入 `npm:@johnnywu/pi-config`，并移除原来的 checkout 加载项。

## 退役计划

| 仓库 / 位置 | 动作 |
| --- | --- |
| `configs` | 配置文件迁入本仓库；`install.sh` / `config.sh` 的非文件动作转成 `run_*` 脚本；`docs/` 整体迁入；`src/gpu-watch.c`、`waybar-niri-windows.sh` 迁入；`win/` 迁入；`common/`、`linux/`、`mac/` 的配置副本删除。**最后删除仓库** |
| `desktop-settings` | `profile`、`classicui.conf`、`themes/`、`rime/*.custom.yaml`、`zed/settings.json`、`aerospace/.aerospace.toml`、`totalcmd/wincmd.ini` 取脱敏基线；两个 shell 脚本迁入为 `run_*`；`*-config.md` 迁入 `docs/`。**最后删除仓库** |
| `pi-config` | 删除 `agents/`、`prompts/`、`skills/`、`themes/`、`extensions-settings/`、`settings.json`、`mcp.json`、`APPEND_SYSTEM.md`、`keybindings.json`、`install.sh`；**保留仓库** |
| `install-arch` | 演化为 `bootstrap/arch.sh`，**删除仓库** |
| `configs/linux/config.sh:299` | 现在靠 `$ROOT_DIR/../desktop-settings` 定位 fcitx5 脚本，迁入后改为直接引用本仓库的 `run_onchange_after_40-fcitx5.sh.tmpl` |
| home 目录 96 个 `*.bak.*` | `backup_file()` 机制随两个仓库退役，一次性清理 |

顺带修一处 bug：`desktop-settings/AGENTS.md` 提到 `obsidian/template-vault/`，该目录不存在。

## 实施状态

### 已完成

**阶段 0-1 + 基线**

- chezmoi `v2.72.2`（pacman，`extra` 仓库）已装
- 源目录 `~/bin/dotfiles` 已 `init`；`.chezmoiignore` 拦住了 `README.md` / `docs` /
  `bootstrap` / `scripts`
- **67 个 Linux 配置从 home 目录导入**（66 个首批 + 比对时补入的 `niri/config.kdl`）
- 基线 commit `1aabe1e` → <https://github.com/jwu/dotfiles>（public）

**阶段 3 模板化（5/5 完成，全部是等价变换）**

| 模板 | 差异来源 | 验证 |
| --- | --- | --- |
| `dot_zshrc.tmpl` | linux + mac `.zshrc`（26 行） | 两侧渲染逐字节一致；`zsh -n` 通过 |
| `dot_config/starship.toml.tmpl` | linux + mac + windows（`add_newline` 与 `>`/`❯`） | 三侧渲染逐字节一致 |
| `dot_config/waybar/modules.json.tmpl` | 原 `__WAYBAR_MODULE_DIR__` 占位符 | `chezmoi diff` 为空 |
| `dot_config/swaylock/config.tmpl` | 原 `__SWAYLOCK_BACKGROUND_DIR__` | `chezmoi diff` 为空 |
| `dot_config/git/config.tmpl` | `gh` 写入的 credential 段 | `diff` 为空，helper 功能不变 |

**平台文件搬入（本机不存在的，从仓库复制而非 `chezmoi add`）**

- macOS：`dot_aerospace.toml`、`dot_config/ghostty/config`（目标名与 Linux 的
  `config.ghostty` 不同）、`Library/Rime/squirrel.custom.yaml`
- Windows：7 个文件，见「Windows 侧」
- `.chezmoiignore` 改为模板，按 OS 排除；Linux 上 mac / win 目标全部不可见
  （`managed` 仍 67 文件、`diff` 为 0）

四处关键做法：

- 导入用「从 home 目录读取」而非「从仓库读取」，所以首次 `apply` 是空操作，**不存在覆盖
  风险**。
- 模板化用渲染比对验证：Linux 侧看 `chezmoi diff` 为空，macOS 侧用 Go 的 `text/template`
  渲染后与 `configs/mac/` 原件 `diff`（因为 `chezmoi execute-template` 无法覆盖
  `.chezmoi.os`）。
- `dot_zshrc.tmpl` 的空白是精确调过的：`{{ if }}` / `{{ end }}` 独占一行时自身贡献一个
  换行（充当空行），而 `-}}` 会吃掉**所有**连续空白而非一个换行，用错就会丢空行。
- 用一个脚本把 `configs` 里所有 `$HOME/*` 写入目标与 `chezmoi managed` 逐条比对，而非
  人工读脚本——`niri/config.kdl` 的遗漏就是这样发现并补上的。

### 已完成：阶段 2 比对

对 `configs`、`desktop-settings`、`pi-config` 的每个配置源文件与 home 目录对应文件逐对 `diff`，
结论：**没有「仓库有而 home 目录没有」的反向漂移**，两个退役仓库的配置可以安全删除。

全部 4 处差异都是预期内的，且方向都是「home 目录 ⊇ 仓库」或语义等价：

| 文件 | 差异性质 |
| --- | --- |
| `configs/common/.gitconfig` | home 目录是超集：多出 `gh` 写入的 2 个 credential 段与 `[http]` 代理段；另有缩进风格差异（git 自己重写为 tab）。**无内容丢失** |
| `configs/linux/.config/waybar/modules.json` | 仓库是 `__WAYBAR_MODULE_DIR__` 占位符，home 目录是渲染后的绝对路径——语义等价，且该语义已由 `modules.json.tmpl` 继承 |
| `configs/linux/.config/swaylock/config` | 同上（`__SWAYLOCK_BACKGROUND_DIR__`） |
| `pi-config/settings.json` | home 目录多出 `lastChangelogVersion` / `defaultProvider` / `defaultModel` 三个**本机状态**字段；`packages` 插件列表两边都有。已决定整体排除 |

`desktop-settings` 的全部 6 个配置与 `pi-config` 的静态资源（`agents` / `prompts` / `skills` /
`themes`）逐字节一致。

### 已完成：阶段 4 脚本层

`bootstrap/arch.sh` 取代了 `install-arch`：装 chezmoi → clone 到 `~/bin/dotfiles` →
写 `~/.config/chezmoi/chezmoi.toml`（`sourceDir`）→ `chezmoi init --apply`。它只做这些，
因为装 chezmoi 不可能由 chezmoi 自己完成。

八个 `run_*` 脚本接管了原来两个仓库的脚本逻辑：

| 脚本 | 触发时机 | 内容 |
| --- | --- | --- |
| `run_once_before_10-shell-tools.sh.tmpl` | 只跑一次（文件部署前） | Oh My Zsh、zsh-autosuggestions、陈旧脚本清理（全部无需 root） |
| `run_onchange_after_20-build-gpu-watch.sh.tmpl` | **gpu-watch.c 变化时**（内嵌 `include \| sha256sum`） | gcc 编译 |
| `run_onchange_after_30-build-niri-windows.sh.tmpl` | 构建助手变化时（内嵌 hash）；**不再自动跟随 fork HEAD** | 从 fork 构建 CFFI 模块 |
| `run_onchange_after_40-fcitx5.sh.tmpl` | **fcitx5 五个配置文件变化时**（内嵌 hash） | 下载 Rime Ice 词库、`rime_deployer --build`、重启 fcitx5 |
| `run_once_after_50-pi-config.sh.tmpl` | 只跑一次 | 装 pi CLI、clone pi-config |
| `run_once_after_60-zed-cli.sh.tmpl` | 只跑一次 | `zed` → `/usr/bin/zeditor` 符号链接 |
| `run_onchange_after_70-aerospace.sh.tmpl` | `dot_aerospace.toml` 变化时（仅 macOS） | `aerospace reload-config` |
| `run_once_after_80-inputsourcepro.sh.tmpl` | 只跑一次（仅 macOS） | 走 `inputsourcepro://import` 恢复设置 |

四处设计要点：

- `run_onchange_after_40-fcitx5.sh.tmpl` 的 `after` 是必须的：`rime_deployer` 要在 `profile` /
  `classicui.conf` / `*.custom.yaml` 落盘之后才能在其上构建。它**只保留词库、rebuild 和
  重启**，复制配置那半已由 chezmoi 接管。
- `run_onchange_after_20` 用 `{{ include "scripts/gpu-watch.c" | sha256sum }}` 嵌一个源文件
  哈希，所以「源变则重编」不需要任何额外的状态文件。
- 脚本用 `.tmpl` 后缀拿 `{{ .chezmoi.sourceDir }}`，因为辅助文件
  （`scripts/gpu-watch.c`、`scripts/waybar-niri-windows.sh`）放在被 `.chezmoiignore` 排除的
  `scripts/` 里；不这做它们会被部署到 home 目录。
- `run_once_after_50-pi-config.sh.tmpl` **不调用** `pi-config/install.sh`：它复制的东西
  （先是 `agents/` / `skills/` / `prompts/` / `themes/`，后来是 `settings.json` / `mcp.json`）
  全部归 chezmoi，两边会争同一份文件。脚本只负责 clone，npm 插件由 pi 自己按
  `settings.json` 的 `packages` 装。

迁入的文件：`docs/`（含 desktop-settings 的 6 份说明）、`scripts/`（`gpu-watch.c`、
`waybar-niri-windows.sh`、`update-rime-dict.sh`）。`win/config.bat` 退役删除，`win/` 的其余
文件后来也整个删除（见 [`docs/windows-shell.md`](windows-shell.md)）。

**注意 `chezmoi diff` 的语义**：run 脚本会出现在 `diff` 输出里（因为 apply 时会执行它们）。
判断配置层是否干净要用 `chezmoi diff --include=files`。

### 已完成：apply 完整跑通

`chezmoi apply -v` 退出码 **0**，六个脚本全部执行：

| 脚本 | 结果 |
| --- | --- |
| `10-shell-tools` | Oh My Zsh 已装、autosuggestions pull、cleanup —— 全绿 |
| `20-build-gpu-watch` | 编译成功 |
| `30-build-niri-windows` | `cffi/niri-windows module up to date (3f30472)` |
| `40-fcitx5` | 词库已在 → rebuild + `Restarted fcitx5` |
| `50-pi-config` | `Already up to date.` |
| `60-zed-cli` | `~/.local/bin/zed -> /usr/bin/zeditor` |

**再跑一次 `chezmoi apply -v`：退出码 0、输出 0 行**——文件层与脚本层都是彻底的 no-op
（`diff --include=files` 与 `--include=scripts` 均为 0）。这是当时的实测结果。现有 `run_after_` 脚本每次都会执行，当前验收见上文的 `/apply`。

期间验证了整条技术链：`.tmpl` 的 `sourceDir` 渲染、`include | sha256sum` 的变更检测、脚本
能 source 到被 `.chezmoiignore` 排除的 `scripts/` 辅助文件、`wnmw_*` 函数与网络比对。

### 首次 apply 的失败（推动了两处修正）

第一次 apply 在 provision 里中止：5 处 sudo 无法在无 TTY 的子进程里提示密码。这直接把
root 动作赶进了 `bootstrap/arch.sh`。也顺带发现 chezmoi 会把**失败的**脚本一并记账（见下
节），所以修完还得手动清一次记账才能重跑。

### 现有机器需要先写 sourceDir

源在 `~/bin/dotfiles`（不是 chezmoi 的默认位置），所以每台机器上都要有一份
`~/.config/chezmoi/chezmoi.toml`：

```toml
sourceDir = "/home/jwu/bin/dotfiles"
```

`bootstrap/arch.sh` 会在新机器上写这个文件，但本机是从 `--source` 参数一路走过来的，所以
一直没写。第一次不带 `--source` 跑 `chezmoi apply` 就报了
`stat /home/jwu/.local/share/chezmoi: no such file or directory`。已补上。

它是 chezmoi 自己的配置（鸡生蛋：chezmoi 不可能管自己的源在哪里），不由本仓库管理。

### provision 需要 TTY（重要约束）

早先规划里那个 `run_once_before_10-provision-arch.sh`（最终没有落地，sudo 动作直接进了
`bootstrap/arch.sh`）有 5 处 `sudo`（pacman、`sed /etc/vconsole.conf`、
`tee /etc/modules-load.d`、`modprobe`、`chsh`），所以它**必须在交互式 shell 里跑**。

在无 TTY 的环境（CI、脚本包装、agent 工具）里跑会失败：

```
sudo: a terminal is required to read the password; either use the -S option to read
from standard input or configure an askpass helper
```

`sudo -v` 预先缓存密码**解决不了**：sudo 默认启用 `tty_tickets`，缓存按 TTY 隔离，另一个
TTY 的缓存不生效。

更麻烦的是 chezmoi 的 fail-fast：run 脚本失败会**中止整个 apply**，所以 provision 失败时后
面五个脚本根本不会执行。首次 apply 实测就是这个结果（文件层仍是 0 变更）。

**已解决**：5 处 sudo 动作全部移进了 `bootstrap/arch.sh`（它本来就是装 chezmoi 的入口，已经
需要终端）。现在 `run_*` 脚本里没有任何 `sudo` / `chsh` 调用，`chezmoi apply` 可以在没有
终端的自动化环境里完整跑通——实测退出码 0。

**这台机器加了一个例外**：`/etc/sudoers.d/00-global-timestamp`（`0440 root:root`）：

```ini
Defaults timestamp_type=global
Defaults timestamp_timeout=15
```

它把凭据缓存从「按 TTY 隔离」放宽成「全机共享」，于是任意终端 `sudo -v` 之后 15 分钟内，
**所有进程**——包括没有 TTY 的 agent 工具——都能免密 sudo。代价是比默认隔离宽：要收回成默认，
删掉那个文件即可；要再临时授权，重复 `sudo -v`。

**它由 `bootstrap/arch.sh` 的 `install_sudo_window` 安装，而不是 chezmoi 的文件层。** 三层原因：
chezmoi 根本没有 `absolute_` 这类属性（官方 attributes 表里只有 `after_`…`symlink_` 那十几个，
源里的路径一律相对 home）；普通 `chezmoi apply` 写不了 `/etc`，会 fail-fast 拖停整个 apply，
而 `sudo chezmoi apply` 会把 home 目录文件的 owner 变成 root；同时 `chezmoi diff` 会永远非空，
破坏「diff 必须为空」这条比对判据。官方 FAQ 对 home 之外的文件的立场也是「可行但强烈不建议」，
推荐做法就是 `run_` 脚本 + sudo。

代价是它只在新机器 bootstrap 时落地：已经比对的机器（本机）要手工装一次，之后源里改了
也不会自动同步。脚本本身幂等，内容一致时直接跳过。

一个坑：`sudo tee` 写出来的 `sudoers.d` 文件默认是 `0644`，**运行时 sudo 会接受，但
`visudo -c` 报 `bad permissions, should be mode 0440`**——目录里的文件要恰好 `0440` 才两边都
干净。

### chezmoi 把失败的脚本也记账

首次 apply 时 provision 因无 TTY 失败（退出码 1），但它的内容 hash 仍然进了
`scriptState`。于是它**不会因为「上次失败」而自动重跑**——只有内容变化才会。

实测：修好 TTY 问题后 `chezmoi diff --include=scripts` 只列出内容被改过的脚本，失败的
provision 不在其中。

所以要让脚本重新执行，得显式清掉记账：

```bash
chezmoi state delete-bucket --bucket=scriptState
chezmoi apply -v
```

`run_*` 脚本全部幂等，重跑一遍是安全的。

### 已完成：阶段 5 与阶段 6

**阶段 5 — pi-config 缩水**

`pi-config/install.sh` 现在只部署 `settings.json`（唯一无法交给 chezmoi 的文件，因为它记录本机
的认证、provider 与模型），并检查仓库是否位于 `~/bin/pi-config`（`settings.json` 用绝对路径指向
它的 `extensions/`）。`run_once_after_50-pi-config.sh.tmpl` 恢复了调用。

这一步在 2026-09-27 被推翻：`settings.json` 与 `mcp.json` 改用 chezmoi 的 `create_` 落地，
install.sh 因此不再被调用，见「pi 的 settings/mcp 纳入 `create_`」。

同时从 `pi-config` 删掉 14 个已迁移的文件（`agents/`、`skills/`、`prompts/`、`themes/`、
`keybindings.json`、`APPEND_SYSTEM.md`）——删除前逐个逐字节比对确认都在本仓库源里。`mcp.json`
与 `extensions-settings/` 保留为参考模板但不再部署：它们是 Pi 自己写入的状态。

**阶段 6 — 退役三个仓库并清理备份**

- 删除前扫描：无活引用（脚本、符号链接、shell 配置全部干净），三个远程仓库都还在。
- 删除 `~/bin/configs`、`~/bin/desktop-settings`、`~/bin/install-arch`。`configs` 的迁移评估
  文档先提交推送（`717ddd7`）才删，保留了当时的决策记录。
- 清理 95 个 `*.bak.*`（`backup_file()` 机制的遗留）。剩下一个
  `~/.oh-my-zsh.bak.1790327059` 是目录且不是那个机制产生的，保留未动。

`~/bin` 现在只剩 `dotfiles`、`pi-config`，以及一个 `pi` 符号链接。

### 已完成：macOS 接入（2026-09-26）

macOS 机器（Apple Silicon，macOS 27.0）按 `docs/onboarding-a-machine.md` 执行完毕，共 7 个提交
`ac55046`..`e489f45`。比对出 12 处差异，方向都不是「源是对的」：

| 类别 | 处理 |
| --- | --- |
| Linux 专有目标在 darwin 上仍被 managed（约 50 个文件） | `.chezmoiignore` 加反向排除块，`managed` 从 69 降到 33 |
| `alacritty.toml` 两侧是两份独立配置 | 合进 `alacritty.toml.tmpl`，两分支渲染逐字节一致 |
| `.zshrc` 的 MPS 变量、`ghostty` 的 `auto-update-channel` | 收回源 |
| `.zshrc` 的 nvm 分支指向未安装的 brew formula | 改成先探 `$NVM_DIR`、再回落 brew |
| `~/.pi`、`~/.pi/agent`、`~/Library`、zed settings 的 0700/0600 | 加 `private_` 前缀 |
| git 配置在两个平台上重复维护 | 拆出公共层纳管；个人层（身份、代理）用 `chezmoi forget` 摘出仓库，见「公共层与个人层」 |

另外补了 `bootstrap/macos.sh`，并给 `20` / `30` 两个脚本加了非 Linux 短路（`exit 0`，因为
chezmoi 的 fail-fast 会让一个注定失败的脚本永久拖住 apply）。

验证：`chezmoi diff --include=files` 为 0、二次 `chezmoi apply -v` 输出 0 行、6 个 `run_*` 全部
`exit 0`、权限目标逐个核对、`zsh -c 'source ~/.zshrc'` 后 nvm 与 node 均可用。

**这组提交对 Linux 侧同样生效**：`~/.pi`、`~/.pi/agent`、`~/Library`、
`~/.config/zed/settings.json` 会收敛到 0700/0600；`~/.config/git/config` 只剩公共层。那边要在
**apply 之前**先手工建好 `~/.gitconfig`（补回 `[user]` 与 `[http] proxy`），否则中间态会丢掉
身份与代理——个人层不在仓库里，chezmoi 补不回来。

### Windows 接入（2026-09-26）

Windows 这台（Windows 11 10.0.26200）此前**从未接过 chezmoi**：scoop 装了 binary，但没有
`%USERPROFILE%\.config\chezmoi\chezmoi.toml`、没有 state，home 目录一直跑在旧 `~/bin/configs` 上
（`~/.wezterm.lua`、`%APPDATA%\alacritty\alacritty.toml`、`%APPDATA%\neovide\config.toml`
都是 `config.bat` 生成的指针，clink 由 `init.bat` 注入）。

比对结论：10 个 Windows 目标**都是源更新**，没有任何一份 home 配置更新。其中最旧的是
`AppData/Local/nvim/init.lua`（1645 行，早于仓库的 1718 行：缺 `is_win` 分支、explorer
reveal、render-markdown、gdscript LSP）和 `.pi/agent/themes/one-dark.json`（5 月版）。

源侧为此改了：

| 改动 | 内容 |
| --- | --- |
| `.chezmoiignore` | 加 Windows 反向排除块（含空的 `.config/ghostty`） |
| 新增 Windows 目标 | nvim / neovide 之外再补 yazi / gitui / glow / zed 的 AppData 路径，真内容，不用指针 |
| clink 接线 | 终端起 `cmd.exe /s /k session.cmd`；Clink 由该脚本 `clink inject`，codepage 与别名放进 `session.lua` |
| git 公共层 | credential helper 在 Windows 上用 PATH 上的 `gh`（本机没有 `~/.local/bin`） |
| starship 配置 | 目标从 `%APPDATA%` 改到 `~/.config`（真正的默认），并在 `clink.lua` 里 `os.setenv('STARSHIP_CONFIG', …)` 钉死，免受旧 `init.bat` 残留值影响 |
| `run_*` 6 个脚本 | 全部加 `.tmpl` 外层短路，Windows 渲染为空 |
| `bootstrap/windows.bat` | 新增 Windows 装机入口：scoop 装工具与字体 + 用户环境变量 |
| `win/` 整个目录 | 删除（`install.bat` / `init.bat` / `cmds/*.cmd` 都被取代） |
| `.gitattributes` | `*.bat`/`*.cmd` 用 `-text` 把 CRLF 固化进 blob（cmd 的 `call :label` 需要） |

**未纳入**（本次决定不做）：`~/.config/lsd/config.yaml`（旧 `configs/common` 与 home 都有、
dotfiles 漏了；但 aliases 已改用 eza）、`~/.config/git/ignore`、`~/.config/opencode/`、
`AppData/Local/nvim/lazy-lock.json`、`~/bin/imtip-config/`、`%APPDATA%\Zed\AGENTS.md`。

`~/bin/dev-settings/` 当时也在这个列表里，2026-09-30 重判：它只是一份开发运行时清单，
内容已按本仓库的分层重新实现，仓库本身不入库也不被依赖，见 [`dev-env.md`](dev-env.md)。

Zed 的 Windows settings 与 Unix 侧那份已经对齐（补齐 `project_panel` / `outline_panel` /
`collaboration_panel` / `git_panel` 的 dock、`agent` 块、`soft_wrap`、`cli_default_open_behavior`），
只保留一处有意的差异：`ui_font_family` 在 Windows 上是 `Inter`，Unix 上是 `FiraMono Nerd Font`。
共享的 `buffer_font_fallbacks` 里加了 `Microsoft YaHei`，让 Windows 也有显式的中文回退
（在 Unix 上不存在，无副作用）。

验证：`chezmoi apply -v` 退出码 0，**第二次 0 行**；`chezmoi diff --include=files` 为 0；
`chezmoi status` 为 0（6 个 `run_*` 在 Windows 上渲染为空，脚本条目为 0）。
`bootstrap/windows.bat` 在本机跑通（全部步骤 ok），`HKCU\Environment` 里有
`LANG`/`PI_NERD_FONTS`/`FZF_COMPLETE_OPTS`。别名逻辑用 LuaJIT 单独测过（`ls`→`eza`、
`gl`→`git log …`、`pon`/`pstat` 展开）。**未验证**的是真机交互终端里的效果（Clink 只在真实
控制台加载脚本，pipe/重定向的会话观察不到），需要开一次终端确认 starship 提示符、
`chcp`=65001、别名可用。

### git 个人层与历史重写

接入时曾把 git 个人层做成 `dot_gitconfig.tmpl` 纳管，随后判定它不该在仓库里——它含邮箱、
人名与 `~/dev/<雇主>/` 这样的工作目录结构。用 `chezmoi forget` 摘出：它删除源条目但保留
home 目录文件，所以那几份文件原样留在家中，只是不再由 chezmoi 过问。个人层现在手工维护在
`~/.gitconfig`，分层见「公共层与个人层」。

因为仓库是 public，又用 `git filter-repo` 把那三条路径连同雇主名从全部历史里抹掉，所以
`43655d4` 及之后的 hash 都是重写后的值。

**force push 不等于在 GitHub 上消失**：旧 commit 在 GitHub 自行 GC 之前仍可按 SHA 读取
（实测 `gh api repos/jwu/dotfiles/contents/...?ref=<旧SHA>` 与 commit 网页都是 200），要立即
失效只能联系 GitHub Support 或删除重建仓库。已决定不再处理。

### pi 的 settings/mcp 纳入 `create_`（2026-09-27）

`pi-config` 缩水后仍留着 `settings.json` 与 `mcp.json`：它们一边被 pi 回写，一边被
`install.sh` 复制进 `~/.pi/agent/`。这次两份都收进本仓库，用 `create_` 前缀落地：

| 源 | 目标 | 说明 |
| --- | --- | --- |
| `private_dot_pi/private_agent/create_settings.json.tmpl` | `~/.pi/agent/settings.json` | `extensions` 按 `.chezmoi.os` 分支 |
| `private_dot_pi/private_agent/create_mcp.json` | `~/.pi/agent/mcp.json` | 内置 MCP 的 server 定义。取本机现状：chrome-devtools 用 `--wsEndpoint ws://127.0.0.1:9222/devtools/browser/pi-agent`；`blender` / `chrome-devtools` / `chrome-devtools-alt` / `rea` 全部 `enabled: false`，需要时从 `/mcp` 启用。每个启用的 server 在**每个会话**里都常驻一份，实测 rea 410M、chrome-devtools 250M、blender 100M，pi 本体 250M——多开几个会话就是几 G。`chrome-devtools-alt` 是 `--autoConnect` fallback，需要终端拿 Full Disk Access |

`create_` 只在目标不存在时写一次，于是：

- 本机 macOS 的 `settings.json`（`packages` 已换成 `~/dev/jwu/*` 本地路径）与 `mcp.json` 原样
  保留，`chezmoi diff --include=files` 仍是 0。
- 新机器拿到 npm 包名版 `packages`，外加 deepseek 的 provider / model / thinking 默认值；
  `lastChangelogVersion` 不写进源，那是纯本机状态。
- 源与磁盘从此会漂移，且没有守卫。要改 `packages` 或 MCP server，得手工同步已有机器。

配套改动：

- `run_once_after_50-pi-config.sh.tmpl` 去掉 `deploy_pi_settings`，不再调用
  `pi-config/install.sh`（那份脚本后来整份删除）。
- `bootstrap/windows.bat` 加 `:ENSURE_PI_CONFIG`，checkout 从手工的 `C:\dev\pi-config` 换成
  `C:\bin\pi-config`；Windows 上 node 与 pi CLI 仍手工装。
- `pi-config` 仓库侧已同步：`e052e6e` 删掉 `settings.json` 与 `mcp.json`，`d5fa157` 连
  `install.sh` 一起删掉——缩水后它只剩路径检查，而路径由 `create_settings.json.tmpl` 定死。
  `create_mcp.json` 里只留 `blender` 与 `chrome-devtools`（`open-pencil` 已去掉）。
- Windows 那台已有的 `settings.json` 指向 `c:/dev/pi-config/extensions`，`create_` **不会**改它。
  迁移时要么手工改这一行，要么删掉该文件让模板按 `c:/bin/pi-config/extensions` 重写。

### settings.json 的托管键同步（2026-09-30）

`create_` 只打底、不改已有机器，于是源里 `defaultTools` / `packages` 的改动传不到本机。
现在把跨机器一致的九个键交给 `run_after_55-pi-settings-sync.sh.tmpl`：它渲染
`create_settings.json.tmpl`，把托管键合并进 `~/.pi/agent/settings.json`，pi 自己写的键一律
不碰；无差异时不写盘（连 mtime 都不动），于是 apply 保持幂等、`chezmoi diff --include=files`
仍为空。

脚本用 `python3` 合并 JSON，并按 `JSON.stringify(value, null, 2)`、无末尾换行的格式写回，与
pi 自己的写盘格式逐字节一致，免得出现「内容没变但格式变了」的抖动。渲染靠
`chezmoi execute-template` 读源模板（`extensions` 的平台分支因此自动生效）；文件不存在、
JSON 坏掉、`python3` 缺失、模板渲染失败这四种情况都只打印一行并 `exit 0`，不拖住 apply。

实测：人为把 `defaultTools` 改成 `["read"]` 后 `chezmoi apply` 输出 `pi settings: synced
defaultTools` 并复原；随后再 apply 两次，输出为空、文件 mtime 不变。Windows 上脚本渲染为空
字符串（与其他 `run_*` 相同的 `{{ if ne .chezmoi.os "windows" }}` 写法），托管键不自动同步，
`create_` 模板仍负责打底。

### Magpie 偏好同步（macOS）

`run_after_85-magpie-settings-sync.sh.tmpl` 在每次 `chezmoi apply` 时合并主题、语言、托盘样式
和字号。首次启动 Magpie 生成 `~/.config/magpie/settings.json` 后即可同步，脚本也支持
`XDG_CONFIG_HOME`。这四项有差异时，先退出 Magpie 再 apply，避免和应用同时写盘。

应用本身是 Homebrew cask，列在 `bootstrap/macos.sh` 的 `CASKS` 里。少了这一步，新机器上
脚本会因为 `settings.json` 不存在而一直静默跳过。

脚本通过临时文件原子替换 JSON，四项一致时连 mtime 都不变。窗口位置等其他键由 Magpie
维护，登录、provider 配置、备份和用量记录留在本机。配置文件由 Magpie 创建和维护，因此
它的内容差异不会显示在 `chezmoi diff --include=files` 中。

### 开发运行时四个工具（2026-09-30）

`rustup`、`nvm` + Node LTS、`uv`、`bun` 此前没有任何安装步骤：`arch.sh` 只装了 Arch 的
`rustup` 包（没有 toolchain），`macos.sh` 与 `windows.bat` 一个都没有，而 `dot_zshrc.tmpl`
早就把 `~/.cargo/bin` 与 `$BUN_INSTALL/bin` 加进了 PATH。撞到的症状都不是「装不上」而是
「装了没初始化」：`nvm` 缺失让 `npm` 缺失，于是 `run_once_after_50-pi-config.sh.tmpl` 的
`ensure_pi()` 只打印一行警告，pi CLI 静默没装。

现在 Unix 侧是 `run_onchange_before_12-dev-runtimes.sh.tmpl`（四个工具全部 per-user 安装、无需
root），Windows 侧是 `bootstrap/windows.bat` 的 `:SCOOP_DEV_RUNTIMES` 与 `:DEV_RUSTUP`。
编号 12 < 50 保证 pi CLI 那步拿得到 `npm`。清单来自 `jwu/dev-settings`，但只作参考——那个
仓库是一次性交互式脚本，与本仓库的分层相反。

取舍、三处坑（installer 改写 shell 配置、bun 的 completions 引号、`nvm.sh` 与 `set -u`）
以及「缺失才装」这条判据见 [`dev-env.md`](dev-env.md)。

### pi-mcp-adapter 改读 `mcp-adapter.json`（2026-09-27）

`pi-mcp-adapter` 升级后不再读 `~/.pi/agent/mcp.json`，改读 `~/.pi/agent/mcp-adapter.json`，并在
启动时打印迁移提示。源文件跟着从 `create_mcp.json` 重命名为 `create_mcp-adapter.json`，对应目标
变为 `~/.pi/agent/mcp-adapter.json`。

改名对已有机器无影响：`create_` 只在目标不存在时写入，而磁盘上那份已按提示手工改名，
`chezmoi diff --include=files` 因此没有输出。内容这次**没有**跟随磁盘——后者多了
`open-pencil`，且 `chrome-devtools` 换成了 `--autoConnect`，源里维持 `blender` +
`chrome-devtools`（`--wsEndpoint ws://127.0.0.1:9222/devtools/browser/pi-agent`）两条。

顺带把 `run_once_after_50-pi-config.sh.tmpl` 的提示文本与各文档里的旧名一起改掉；脚本
内容一变，这个 `run_once_` 会在下次 apply 重跑一遍（只做幂等的 clone / pull）。

本节之前的各节里的 `mcp.json` 都是改名前的名字，与 `mcp-adapter.json` 是同一个文件。

### 2026-09-27 macOS 增量同步：zellij 与 gh helper

macOS 那台在 `505a4fa` 之后一直没再 apply，累积了一批源改动：`ghostty` 的
`auto-update-channel = tip`、zed 的字体 fallback、Rime 的 `squirrel.custom.yaml`、pi 的
`prompts/commit.md`、`.zshrc` 的 Apple Silicon MPS 变量与 nvm 分支，以及 `~/.config/zed`、
`~/.pi`、`~/Library/Rime` 的权限收敛。同步时修掉两处仓库侧的问题：

- **zellij 整体移除。** 唯一的源文件 `dot_config/zellij/config.kdl` 是 Linux 专用
  （`default_shell "/usr/bin/zsh"`、`copy_command "wl-copy"`），却因为 `.chezmoiignore`
  只在 Windows 侧排除而会落到 macOS home 目录，而 macOS 从来没装过 zellij。它也不再被
  使用，所以直接删源，并同步 README 的工具列表与 `.chezmoiignore` 的排除项。
  **Linux 那台的 `~/.config/zellij/config.kdl` 是 chezmoi 早先放下的，删源条目不会回收
  它**，要手工删。
- **gh credential helper 不再假定非 Windows 平台都有 `~/.local/bin/gh`。** macOS 的 gh
  来自 Homebrew，旧模板渲染出的 `~/.local/bin/gh` 并不存在，helper 会直接失败。改为只有
  Linux 用 `{{ .chezmoi.homeDir }}/.local/bin/gh`，其余平台用 PATH 上的 `gh`。

另外两处收尾：`run_once_after_60-zed-cli.sh.tmpl` 补了非 Linux 短路（它写的是 Arch 的
`/usr/bin/zeditor`，在 macOS 上只能靠 `command -v` 落空后打印一行再跳过）；这台机器缺
`~/.config/chezmoi/chezmoi.toml`，按「现有机器需要先写 sourceDir」补回了
`sourceDir = "/Users/jwu/bin/dotfiles"`。

留意：`~/.local/share/chezmoi` 不存在意味着脚本记账（`scriptState`）也一并丢了，这次
apply 把 6 个 `run_*` 全部重跑了一遍。它们都幂等，重跑的代价是 Oh My Zsh 插件与
`~/bin/pi-config` 各拉一次 `git pull`。

### 2026-09-27 浏览器代理：chrome/chromium flags 与 mimeapps

本机 `~/.config/` 下三份文件一直没在源里，这次收进来：

| 源 | 目标 | 说明 |
| --- | --- | --- |
| `dot_config/chrome-flags.conf` | `~/.config/chrome-flags.conf` | Arch 的 `google-chrome-stable` wrapper 读它 |
| `dot_config/chromium-flags.conf` | `~/.config/chromium-flags.conf` | 同一机制的 chromium 版，最初与上一份逐字相同（除首行） |
| `dot_config/mimeapps.list` | `~/.config/mimeapps.list` | 默认浏览器与几个 `x-scheme-handler` 指向 `google-chrome.desktop` |

**口径是「所有 Linux 主机都带代理行」，不是只在本机渲染。** 三份都是普通文件而不是模板，
因为这次没有按机器分岔的需求。这与 [`onboarding-a-machine.md`](onboarding-a-machine.md) §6
对 gitconfig 代理的态度不同——**那一条仍然只属于本机**，没有跟着进仓库。差别在代价：
gitconfig 的代理写错只会让 `github.com` 的拉取失败，而 chrome 这份的 `--proxy-bypass-list`
只放行内网，一旦那台机器上没跑 mihomo，浏览器会**完全上不了网**。新机器若不用这套代理，
删掉 `--proxy-server` 与 `--proxy-bypass-list` 两行即可。

三份都在 `.chezmoiignore` 的 Linux-only 块里排除：`*-flags.conf` 由 Arch 的 wrapper 读，
macOS 与 Windows 的 Chrome 不认这些文件名，`mimeapps.list` 是 XDG 的东西。

顺带清掉两处残留：`~/.config/zellij/config.kdl`（zellij 移除时留下的孤儿，见上一节）与
`~/.oh-my-zsh.bak.1790327059`、空的 `~/.config/gtk-3.0/`。当时 **`zellij` 二进制还装着**，上一节
「不再被使用」只对 macOS 成立；删掉的是那份 `default_shell` / `copy_command` 两行配置。
同一天稍后把包也卸了：`pacman -Rns zellij`，52 MiB，无反向依赖。

### 2026-10-18 Chrome 视频白屏：不启用 Vulkan，改用 VA-API 硬解

10-17 为硬件 WebGPU 加入的 `--enable-features=Vulkan` 把所有网页视频打成了白屏：带这个
feature 时 `chrome://gpu` 的 `Skia Backend` 是 `GaneshVulkan`，客户端在这种后端下拿不到
视频帧纹理（`canvas.drawImage(video)` 读出来接近全黑），其余内容正常。装好
`intel-media-driver` 后又多一个限制：Vulkan feature 在时 VA-API **根本不初始化**，
即使显式开启 `AcceleratedVideoDecodeLinuxGL` 也一样（i915 的 VCS 引擎 0ms）。

中间试过 `--ozone-platform=x11`：XWayland 下白屏消失、硬件 WebGPU 也在，但视频只能
软解（1080p60 多占约 28% 的一个核），且失去原生 Wayland。最终取舍是**视频优先**：
`chrome-flags.conf` 只留 `--enable-features=AcceleratedVideoDecodeLinuxGL`，
不启用 Vulkan，WebGPU 退回 null adapter（`--enable-unsafe-webgpu` 时是 SwiftShader）。
需要硬件 WebGPU 时用一次性覆盖启动，命令写在 [`chrome.md`](chrome.md)。

`chromium-flags.conf` 没有跟着改：这台机器没装 chromium，那份文件目前仍只有两行代理。

硬件 WebGPU 用一个单独的启动器承接，而不是二选一地写死在 `chrome-flags.conf` 里：
`dot_local/bin/executable_chrome-webgpu` 带 `--ozone-platform=x11 --enable-features=Vulkan`
和独立 profile，命令行参数排在 wrapper 读的 flags 之后，会覆盖日常那份的硬解 feature。
两个实例可以同时运行。

**这套东西只对纯 Intel 显的机器成立**，而 `chrome-flags.conf` 原本是 Linux-only 的普通
文件，会原样推到那台 4070Ti。所以它改成了 `.tmpl`：渲染时用 `lspci -d ::0300` 判断，
只有「有 Intel 且无 NVIDIA/AMD」才加硬解那行；启动器与 desktop 条目由
`.chezmoiignore` 里的同一条件排除。带独显的机器只拿到两行代理。

### 2026-09-27 metacubexd 老方案残留清理

这台机器的代理现在是**系统级 mihomo**：`mihomo.service`（AUR 的 `mihomo-bin` 包，见「mihomo：哪些能管，哪些不能」）读
`/etc/mihomo/config.yaml`，其中 `external-controller: "0.0.0.0:9090"` 加 `external-ui: ui/xd`，
于是 `http://127.0.0.1:9090/ui/` 直接提供 MetaCubeXD 面板——`/etc/mihomo/ui/xd` 就是那个面板的
构建产物（Nuxt 静态站，8.1M，`<title>MetaCubeXD</title>`）。订阅来自 `config.yaml` 顶部的
`#!MANAGED-CONFIG`（WgetCloud 声明 10 天刷新间隔，拉取仍受订阅中心五分钟开关限制）。**`/etc/mihomo/ui` 不能删**，面板靠它。

那套「源码跑 Nuxt server 再派生子进程 mihomo」的 All-in-One 方案同时退役，它留下的三份
残留这次清掉：

| 清掉的东西 | 当时的角色 |
| --- | --- |
| `~/.config/systemd/user/metacubexd.service` | 用户级 unit，disabled 且从未自启，只在 09-25 手工跑过约 3.5 小时 |
| `~/.config/metacubexd/env` | 600，`CONTROL_TOKEN` / `CLASH_SECRET` / `MIHOMO_BIN` 等 |
| `~/.local/share/metacubexd/` | 48M，含一份自带的 mihomo 二进制副本、空的 `profiles/`、`cache.db` |

判定它已废弃的依据是 unit 的 `ExecStart` 指向 `/home/jwu/src/metacubexd`，而那个源码目录
已经不存在——现在再拉起它也只会失败。

**9090 的对外暴露同时收紧了。** `/etc/systemd/system/mihomo.service.d/override.conf` 原本两行都
拼成 `EexcStart=`（systemd 实报 `Unknown key 'EexcStart' in section [Service], ignoring`），改成
正确的

```ini
[Service]
ExecStart=
ExecStart=/usr/bin/mihomo -d /etc/mihomo -ext-ctl 127.0.0.1:9090
```

之后 `external-controller` 收到 `127.0.0.1:9090`，`ss` 从 `*:9090` 变 `127.0.0.1:9090`，
从局域网地址 `192.168.3.81:9090` 已拒绝连接，面板与本机代理不受影响。
**用 drop-in 而不是改 `config.yaml` 是有意的**：那份 config 是机场给的完整订阅，每次手工更新
都会整文件覆盖，`external-controller: "0.0.0.0:9090"` 会被带回来；命令行覆盖与订阅无关。

**`allow-lan` 是有意保留的**：`allow-lan: true` + `bind-address: "*"` 让 `7890` 对整个局域网
开放（实测局域网地址上可作代理使用）。这是订阅的内容，服务层不碰它；唯一被钉住的设置是
`mixed-port`，见下一节。

### mihomo：哪些能管，哪些不能

服务栈是 AUR 的 `mihomo-bin` + `clash-geoip`，外面套三处本地策略。**两者都不在官方仓库**：
`pacman -Sl extra` 查不到，包名直接进 `pacman -S` 只会得到 `target not found`（2026-09-27
用 `--print` 干跑实测）。`mihomo-bin` 声明 `Provides: mihomo`，与源码包 `mihomo`（AUR，
21★）互相 `Conflicts`，只能装一个；本机装的是 `mihomo-bin 1.19.31-1`。**`bootstrap/arch.sh`
的 `install_mihomo` 因此从 `pacman -S` 改成了 `yay -S`**——这条线原来会失败，不只是本机偏差。

geodata 也一并交代：`mihomo-bin` 的包内容只有 `config.yaml`、二进制与两个 unit，**不带任何
geodata**；本机生效的 `/etc/mihomo/geoip.metadb` 是手工放的。`clash-geoip`（AUR，PKGBUILD
实测）装的正是 `/etc/clash/Country.mmdb`，即 `install_mihomo` 那条软链的目标，所以那条链只在
装了 `clash-geoip` 之后才有对象。

**配置本体不能进仓库**：
`/etc/mihomo/config.yaml` 是机场给的完整订阅，445 KB，顶行的 `#!MANAGED-CONFIG` 里就带着
订阅链接（含用户 ID），正文另有 32 处 `password` / `uuid` / `secret` / `psk` 节点凭据。仓库是
public，所以它和 `~/.gitconfig` 一样留在本机。

能管的部分靠两种手段，区别在于是否随订阅刷新保留：

| 手段 | 管什么 | 抗订阅覆盖 |
| --- | --- | --- |
| drop-in 里的命令行 flag | `external-controller`（`-ext-ctl`）、面板目录（`-ext-ui`）、配置目录（`-d`） | 是 |
| `ExecStartPre` 补丁脚本 | `mixed-port` 和独立保存的本机规则 | 是（刷新和启动时补回） |
| 直接改 `config.yaml` | 其余全部：`allow-lan`、`bind-address`、`mode`、`dns`… | 否 |

**`config.yaml` 里的 `external-controller` / `external-ui` 已删除**，controller 地址与面板目录
完全由 drop-in 的 flag 提供。删而不是留着当兜底，是因为**订阅本身不含这两行**——它们是早先
手工加进 config 的本地值，而订阅刷新是整文件替换，任何手工值都活不过下一次刷新：

| 现在写成什么 | 下次刷新订阅后 |
| --- | --- |
| 删掉 | 仍然没有 → 自洽，持久 |
| `127.0.0.1:9090` | 被抹掉 → 只活到下次刷新 |
| `"0.0.0.0:9090"`（原本） | 同样被抹掉 |

所以「留在 config 里当兜底」是伪兜底；真要长期有值，只能让 overlay 每次重写，而那是给一个
flag 已经提供的东西再加一处来源。删掉后日志仍是 `RESTful API listening at: 127.0.0.1:9090`
（实测 config 缺该键时 flag 照常补位），而 flag 一旦丢失，后果是 controller **不启用**
（fail-safe 且可察觉），不是暴露到局域网。

`/etc/systemd/system/mihomo.service.d/override.conf`（由 `bootstrap/arch.sh` 的
`install_mihomo_overlay` 写入）：

```ini
[Service]
ExecStart=
ExecStart=/usr/bin/mihomo -d /etc/mihomo -ext-ctl 127.0.0.1:9090 -ext-ui ui/xd
ExecStartPre=+/usr/local/bin/mihomo-overlay
```

`+` 前缀按 AUR 的 `mihomo` 源码包写：它的 unit 是 `User=mihomo`，而 `config.yaml` 是
`root:root`，服务写不了自己的配置；`+` 让这一条以 root 跑（systemd 262 实测可用）。本机装的
是 `mihomo-bin`，它的 unit **没有** `User=`（本就以 root 跑），所以 `+` 在这里无害但不起作用；
保留它是为了让两种包都成立。

补丁脚本是仓库里的 `scripts/mihomo-overlay.sh`，装到 `/usr/local/bin/mihomo-overlay`。它把
`mixed-port` 固定为 `7890`，供纳管的 Chrome 和 Chromium 使用。某台机器有自己的分流规则时，
将它们以 YAML 列表条目（每行 `- DOMAIN,...`）保存在 `/etc/mihomo/local-rules.list`。
脚本把这些条目插到订阅 `rules:` 的顶部，标记已应用的块。更改独立文件后，下次同步订阅时生效。
共用规则可在 WgetCloud 订阅中心维护。

#### 多台机器一起刷新

打开 WgetCloud 订阅开关后，从一台能 SSH 登录各台 Mihomo 主机的机器运行：

```sh
sh scripts/mihomo-sync.sh HOST_A HOST_B
```

各目标机需先将 `scripts/mihomo-subscription-apply.sh` 安装到
`/usr/local/bin/mihomo-subscription-apply`，同时安装新版 overlay。调用者需要能通过
`sudo -n` 读取旧订阅的文件头和调用目标机的刷新脚本。每次只下载一份订阅，通过 SSH 传输给各台，
并核对它们仍使用同一个订阅链接。目标机校验传输和配置，合并本机规则，再替换运行配置。
刷新脚本通过本机 `127.0.0.1:9090` 检查 Mihomo 控制器。服务启动失败时会恢复上一份配置，
备份保存在 `/var/lib/mihomo-subscription/previous.yaml`。
这份备份和订阅原文都含有凭据，留在机器上。

面板（MetaCubeXD）**不由仓库部署**：mihomo 内置了这个能力——`external-ui` 指向的目录不存在时，
它自己去 `MetaCubeX/metacubexd` 的 gh-pages 分支下载解压。临时实例 + 临时目录实测三点：

- **不是启动阻塞路径**：先 `RESTful API listening`，之后才 `External UI downloading ...`；
- **幂等**：目录已存在就 `UI already exists, skip downloading`；
- **走它自己的规则引擎**：`[TCP] mihomo --> github.com:443 doesn't match any rule using DIRECT`，
  所以下载能吃配置里的代理——这比 bootstrap 里裸 `curl` 直连更稳，何况 bootstrap 阶段还没有代理。

产物与 releases 的 `compressed-dist.tgz` **逐字节相同**（`diff -rq` 无输出，160 个文件 / 8.1M，
`_nuxt` 构建 hash 一致），所以内置能力完全够用，仓库不再重复实现一遍。

`Country.mmdb` 由 bootstrap 重新指到 `clash-geoip` 的副本（`/etc/clash/Country.mmdb`，上游
地理库更新更勤）。

### pi-mcp-adapter 退役，改用内置 MCP（2026-10-02）

pi 内置的 MCP 扩展（`builtin:mcp`）此前被 `-builtin:mcp` 关掉，把 `/mcp` 让给
`npm:pi-mcp-adapter`。内核补上 `exposure: codemode` 之后，适配器赖以存在的理由（「只注册一个
约 200 token 的 `mcp` 工具、工具按需发现」）已被内核原样吸收，于是把适配器整份卸掉。

实测的上下文成本（同一 prompt 只切 MCP 配置，取系统提示 sections 与工具声明的字符数）：

| 配置 | 进 prompt 的工具声明 | `mcp_servers` 章节 |
| --- | --- | --- |
| codemode（现用） | 13 个 / 16,379 字符 | **488 字符** |
| 无 MCP | 13 个 / 16,379 字符 | — |
| 三个 server 全改 `direct` | 121 个 / **158,324 字符** | — |

`codemode` 下 105 个 MCP 工具的 schema 一个都不进模型上下文，代价只有 488 字符的
`mcp_servers` 章节（三个 server 各一行）；换成 `direct` 则净增 141,945 字符（约 3.5 万 token），
整个 prompt 膨胀 6.2 倍。两者相差 291 倍，这是不把 server 设为 `direct` 的理由。

三处改动：

- `settings.json` 去掉 `-builtin:mcp`（`extensions`）与 `npm:pi-mcp-adapter`（`packages`），
  两处都在 `create_settings.json.tmpl` 同步跟上——它们是 `run_after_55` 的托管键，源里不改的话
  下次 apply 会把这次迁移整个写回去。
- `create_mcp-adapter.json` 改名 `create_mcp.json`（内置实现只读 `~/.pi/agent/mcp.json`）：
  内容里的 `directTools: false` 换成 `exposure: codemode`，`settings.mcpFooterStatus` 丢弃
  （内核无对应项）。源里仍是 `blender` + `chrome-devtools` 两条；`comfy-mcp` 是本机新增、
  `COMFY_BIN` 又是绝对路径，未纳入源。
- `chrome-devtools` 的参数从 `--wsEndpoint ws://127.0.0.1:9222/devtools/browser/pi-agent` 换成
  `--autoConnect`。当时判旧值是错的（`pi-agent` 不像 Chrome 的随机 UUID endpoint），**这个判断
  事后被实测推翻**：Chrome 144+ 在 `chrome://inspect/#remote-debugging` 开启后启用的调试服务
  不校验 endpoint 路径，`--wsEndpoint .../pi-agent` 照样连得上。连不上的真正原因有两层：

  1. 那个开关从未开启 → Chrome 没在 9222 上监听，报 `ECONNREFUSED 127.0.0.1:9222`；
  2. `--autoConnect` 走 `puppeteer.connect({ channel: "chrome" })`，要读默认 profile 下的
     `DevToolsActivePort`，而 `~/Library/Application Support/Google/Chrome/` 受 macOS TCC
     保护 —— 宿主终端没有「完全磁盘访问权限」时 `cat` 直接报 `Operation not permitted`，
     工具只报 `Could not find DevToolsActivePort`（误导性措辞）。给 Ghostty 补上满盘访问权限
     后立刻工作，实测列出 10 个已开页面。

  开关本身是**持久**的：开过之后 `Chrome/Local State` 里留下
  `devtools.remote_debugging.user-enabled: true`，Chrome 重启仍有效，所以只需开一次；之后每次
  连接由 Chrome 弹窗确认——那一步就是「他自己询问我」的来源。

  最终选型是 **`--wsEndpoint` 主用 + `--autoConnect` 作为 `enabled: false` 的 fallback**
  （`chrome-devtools-alt`）。理由：wsEndpoint 不触发 Chrome 的授权对话框、也不需要终端的 TCC
  满盘权限，代价是端口 9222 与 endpoint 路径硬编码；autoConnect 端口自适应，但两道前置条件
  （开关 + TCC）都得在。出问题时在 `/mcp` 里启用 `chrome-devtools-alt`、禁用主 server 即可，
  零编辑。Ghostty 的完全磁盘访问权限保留，好让 fallback 随时可用。

已卸包、已改源并 apply 验证过：`chezmoi diff --include=files` 为空，源模板渲染与磁盘的 9 个
托管键逐键一致、`settings.json` 的 mtime 未动（幂等），`~/.pi/agent/mcp-adapter.json` 也
未被 chezmoi 回收、仍在原地。尚未提交。

后来本机同步时手工删掉了那份 `mcp-adapter.json`：源里已经没有它，chezmoi 默认也不 prune，
所以删前删后 `chezmoi diff --include=files` 都是空的；同一次同步里 `~/.pi/agent/mcp.json`
按源创建。新机器只会拿到 `mcp.json`，不会再有 `mcp-adapter.json`。

### PixPin 配置纳管（2026-10-09）

PixPin（macOS）把状态摊在 `~/Library/Application Support/PixPin/`：`Config/PixPinConfig.json`
是设置，`LocalStorage.data` 是 Qt `QSettings`（配置窗口的位置与大小、截图矩形）。只有前者
进源，理由与 Input Source Pro 那份 plist 相同——后者拖一下窗口就变。两条与既有做法不同的
取舍：

- 源里存**原样单行字节**，不做 `jq -S` 规范化：应用写回也是单行，两边格式一致时 `diff`
  只会因真实改设置而报警；源格式化成多行反而让每次 GUI 改动都多出一层格式噪声。
- `Application Support` 那一节也带 `private_` 前缀，因为 `~/Library/Application Support`
  是 `0700`，而 chezmoi 的目录权限只能由源名表达。少了它，apply 会把权限放宽成 `0755`，
  `chezmoi status` 会以 ` M Library/Application Support` 报出来（第一次试探就是这么发现的）。

`pixpin` cask 同时加进 `bootstrap/macos.sh` 的 `CASKS`：本机原先用 dmg 手装，纳入后由 brew
接管。托管只是单向的——源是新机器的起点，运行时真源仍是应用自己那份。细节见
`docs/pixpin.md`。
