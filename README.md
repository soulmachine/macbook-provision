# Macbook Provision

使用 Ansible 自动化 macOS 开发环境配置，通过 [Homebrew 模块](https://docs.ansible.com/ansible/latest/collections/community/general/homebrew_module.html) 安装和管理软件。

## 语言运行时

本项目使用 [mise](https://github.com/jdx/mise) 安装语言运行时（Go、Node.js、JDK 等），而非 Homebrew。mise 是一个多语言版本管理工具，支持在同一台机器上安装和切换多个版本，例如在 JDK 22 和 JDK 23 之间自由切换。

## 使用方法

### 1. 安装 Ansible

```bash
./bootstrap.sh
```

该脚本会自动安装 Xcode Command Line Tools、Homebrew、mise、Python 和 Ansible，并配置免密 sudo（passwordless sudo）。

> **关于免密 sudo**：Ansible 中标注 `become: true` 的任务，以及 Homebrew cask 等会在内部派生 `sudo` 子进程的命令，都需要 `sudo` 在无人值守时不弹密码框。脚本通过在 `/etc/sudoers.d/<用户名>-nopasswd` 写入一条 `<用户名> ALL=(ALL) NOPASSWD: ALL` 规则（权限 0440，写入后用 `visudo -cf` 校验，校验失败自动回滚）来实现免密 sudo，使整个 provisioning 过程无需人工输入密码。
>
> 首次运行会一次性提示输入 macOS 用户密码（用于写入 sudoers 文件），之后所有 `sudo` 调用都免密。`bootstrap.sh` 重复执行时若该 drop-in 文件已存在会自动跳过。
>
> **安全提示**：`NOPASSWD: ALL` 意味着以当前用户身份运行的任何进程都能静默取得 root 权限。如需收紧，可改为仅对特定命令免密，或改用 Touch ID（`pam_tid`，但需交互、不适合无人值守）。

### 2. 运行 Playbook

```bash
ansible-playbook main.yml
```

运行单个 role：

```bash
ansible localhost -m include_role -a name=hermes
```

`hermes` 只装在常年开机的桌面机上（详见下文"仅限常驻开机的机器"）。
判定所需的 fact 由 `host-facts` role 提供，而它是该 role 的 meta 依赖，
所以上面这条单 role 命令**不需要任何额外参数**就能正常工作。

### 3. 试运行（不修改系统）

```bash
ansible-playbook main.yml --check
```

### 4. 可选：Tailscale 配置

`roles/tailscale` 通过 `brew install --cask tailscale-app` 安装独立版 Tailscale.app（tailscale.com 官网下载的版本，**不是** App Store 的沙盒版）。MagicDNS 会通过 Network Extension 自动配置，无需手工写入 `/etc/resolver/ts.net`。

> **使用范围说明**：本 role 只把 Tailscale 当作**网络连接层**使用（私有 mesh + MagicDNS），**不启用 Tailscale SSH** 这个 feature。远程 shell 仍然走标准 OpenSSH，Tailscale 只负责提供可达的 mesh 地址。也正因为如此，role 里没有 `--ssh` flag、没有 `tag:server` / `tag:laptop` 这些 ACL tag、没有 ACL `tagOwners` 自动管理、没有 `/Applications/Tailscale.app` 的 Full Disk Access 提示，也没有按机型分服务器/笔记本两条 profile——所有围绕 Tailscale SSH 和 tag 的额外步骤都被刻意去掉了。如果之后改用 Tailscale SSH，需要重新加回：FDA 授权（保证 SSH 子 shell 继承到正确的 TCC 沙盒），以及（如果想按机器粒度限制 ACL）`--advertise-tags` 和通过 API 维护 `tagOwners`。

#### Network Extension 自动检测

在执行 `tailscale up` 之前，role 会用 `systemextensionsctl list` 检查 Tailscale 的 Network Extension 是否处于 `[activated enabled]` 状态。如果没有（包括「尚未启用」「等待用户授权」或「Tailscale.app 从未启动过所以扩展还没注册」三种情况），role 会自动 `open -a Tailscale`（这一步本身就是注册扩展、让开关出现的前提），然后**直接让 play 失败**，并在失败信息里给出下面这一步：

> System Settings → General → Login Items & Extensions → Network Extensions → 把 **Tailscale** 开关打开

如果同时弹出 "Tailscale would like to add VPN configurations" 对话框，点 **Allow** 即可（Touch ID / 密码）。

打开开关后**重新运行 playbook**。这里刻意用 `fail` 而不是 `pause`：`ansible.builtin.pause` 在非交互 stdin 下只会警告一句 "Not waiting for response to prompt" 就继续往下跑，于是 play 会在几个 task 之后死在看似无关的地方（`tailscale up` 报 `No such file or directory: b'tailscale'`）。`fail` 在交互和 headless 下行为一致。

检测以 `systemextensionsctl` 的实时输出为准——没有 marker 文件，下次运行会自动重新探测：扩展已启用则跳过这一步，扩展被关掉则会再次提示。

#### 环境变量

将 `.env.example` 复制为 `.env`，按需填写以下变量，然后 `direnv allow`，最后运行 `ansible-playbook main.yml`：

| 变量 | 作用 | 必填 |
|------|------|------|
| `TAILSCALE_AUTH_KEY` | 自动执行 `sudo tailscale up --accept-dns --accept-routes --operator=$USER --auth-key=...` 把本机加入 tailnet。在 https://login.tailscale.com/admin/settings/keys 创建一个 **Reusable** key 即可。 | 否（不设则需手工 `tailscale up`） |
| `TAILSCALE_OAUTH_CLIENT_ID` + `TAILSCALE_OAUTH_CLIENT_SECRET` | 通过 Tailscale REST API 关闭本机 node-key 过期（避免节点定期下线）。在 https://login.tailscale.com/admin/settings/trust-credentials 创建 OAuth client，勾选 `devices:core` 写权限即可——该 scope 的 endpoint 列表正好包含 `POST /api/v2/device/{id}/key`。client secret **不过期**，归属于 tailnet 而非个人，使用记录会进入 configuration audit log。两个变量要么都设，要么都不设；只设一个会让 play 直接失败。 | 否 |
| `TYPESAFE_API_KEY` | `typesafe` role 用它给 fast-jev-compaction 与 claude-jev 两个 Claude Code 插件授权：写入 `~/.claude/settings.json` 的 `env`（同时写入 `CLAUDE_CODE_ENABLE_FUNCTION_HOOKS=1`）。在 https://console.typesafe.ai/keys 创建。 | 否（不设则跳过这两个插件；`typesafe-ai` skill 仍会安装） |

`tailscale up` flag 说明：

- `--accept-dns`：启用 MagicDNS（需提前在 https://login.tailscale.com/admin/dns 的 tailnet 层面启用一次）。
- `--accept-routes`：接受其它节点广播的 subnet route。这个 flag 是**必须写全**的——`tailscale up` 不允许悄悄丢掉上一次带过的非默认 flag，要么 `--reset`，要么把每个非默认 flag 重新写一遍，所以 role 里必须原样列出。
- `--operator=$USER`：把当前用户登记为 operator，之后跑 `tailscale status`、`tailscale set` 等命令不再需要 `sudo`。

> `TAILSCALE_API_ACCESS_TOKEN`（个人 API access token）**已不再支持**：它是 fully-permitted（没有 scope）且 90 天后过期。role 现在**根本不读这个变量**：`.env` 里留着它不会报错，但也不会有任何作用——node key 照样会过期。曾经有一个迁移 tripwire 会在这种情况下让 play 失败，在全部七台机器确认清理干净后于 2026-09-10 撤掉了。请改配上面的 OAuth client。

### 5. 可选：启用 pre-commit 检查

```bash
GIT_CONFIG_GLOBAL=/dev/null pre-commit install
```

仓库自带三条 `repo: local` 检查，针对的都是本仓库自身的不变量：`ansible-lint`（production profile）、`DECISIONS.md` 编号连续性、README role 表与 `main.yml` 的顺序一致性。三条在干净工作树上都通过，所以新出现的失败是**可见的**，而不会淹没在既有噪音里。

`pre-commit install` 写入的是 `.git/hooks/pre-commit`，**git 不携带这个文件**，所以每个 clone 都要各自执行一次。`git-hooks` role 设了全局 `core.hooksPath`，pre-commit 见到它会拒绝安装（"Cowardly refusing"），所以用 `GIT_CONFIG_GLOBAL=/dev/null` 让它看不到全局配置；装好的 `.git/hooks/pre-commit` 仍由全局 hook 转交执行（Q333）。想手工跑一遍全部检查：

```bash
pre-commit run --all-files
```

## 包含的 Roles

### Playbook 中的 Roles（`main.yml`）

按 `main.yml` 中的执行顺序排列。

| Role | 说明 |
|------|------|
| host-facts | 机器判定（`mac_family` / `mac_is_vm` / `mac_is_always_on`）；不装任何软件 |
| homebrew | 通用 Homebrew 包与 GUI 应用：git、curl、wget、jq、ripgrep、fd、tree、htop、docker、ffmpeg、gh、gnupg；cask 含 claude、gemini、pearcleaner、sublime-text、visual-studio-code（chatgpt 归 codex role）；`brew upgrade` 失败时记录下来、在 play 末尾才报错，不阻断后面的 role |
| github | gh CLI（brew）；若环境中有 `GITHUB_TOKEN`（由 `gh-token-fleet` 写入 `~/.zshenv`，不再来自 `.env`），另外配置 SSH key 与 git 签名 |
| shell | 默认 zsh 的基础配置：brew 装 starship、zoxide、fzf；`~/.config/zsh/` 设历史记录、补全与三者的 hook；登录 shell 设为 `/bin/zsh`；并从 oh-my-zsh 迁移（去掉其模板与 `~/.oh-my-zsh`，卸载 atuin） |
| omarchy | 从 Omarchy 移植的 shell 环境（bash → zsh）：aliases、envs、fns、`try` 与 Omarchy 的 `starship.toml`；brew 装 eza、bat、neovim、try、gum（依赖 shell） |
| direnv | 目录级环境变量管理 |
| dotenv | 不装任何软件；把 `.env` 以托管块写入 `~/.zshenv`，让非交互式 shell（`ssh host 'cmd'`、git hook、launchd）也能读到其中的变量 |
| uv | Python 包与工具管理器（通过官方 astral.sh 脚本安装） |
| python | 用 uv 安装 Python 命令行工具：yamllint、ansible-lint、ruff、pre-commit、httpie、pgcli；Apple Silicon 另加 openai-whisper、whisper-ctranslate2（依赖 uv） |
| git-hooks | 全局 `core.hooksPath` 指向 `~/.config/git/hooks`：一个脚本链接成每个 hook 名；`pre-commit` 对暂存的 `.py` 文件跑 `uvx ty check --ignore import-not-found`，有错误就拦下提交（`--no-verify` 跳过），uvx 或 ty 跑不起来时只警告放行；每个 hook 名随后交给仓库自己的 `.git/hooks/<名>`，有 LFS 对象的仓库交给 `git lfs`（Q333） |
| mise | 运行时版本管理器（由 bootstrap.sh 独立安装）；本 role 用 `mise self-update` 保持其最新，go、nodejs、jdk 都建立在它之上 |
| go | Go 语言（通过 mise 安装） |
| nodejs | Node.js（通过 mise 安装）；`mise upgrade node` 换上的新 Node 里没有任何 npm 全局包（它们留在旧 Node 下，旧 Node 随后被 mise 清理），本 role 先记下再按原版本装回，所以手动升级 Node 请跑 `ansible localhost -m include_role -a name=nodejs`，不要直接 `mise upgrade node`；每次运行还会找出缺少命令链接的 npm 全局包（升级中途被打断时 npm 只解压了一半），卸载后按原版本重装 |
| bun | Bun JavaScript 运行时 |
| rust | Rust 工具链（通过官方 rustup 安装；额外含 rust-src、rust-analyzer 组件） |
| jdk | JDK（通过 mise 安装） |
| claude-code | Claude Code CLI 及插件，开启实验性 code mode（依赖 nodejs） |
| claude-extras | Claude Code 周边工具：npm `@inulute/cux`、uv 工具 `claude-swap`（依赖 nodejs、uv、claude-code） |
| typesafe | TypeSafe Jev 模型相关的一切：官方 `typesafe-ai` skill（`npx skills add typesafe-ai/skills`，不需要 key，2026-09-19 从 skills role 移来），以及两个 Claude Code 插件 fast-jev-compaction（Jev 决策式压缩，需 function hooks）与 claude-jev（MCP，`jev_*` 判断工具）；把 `CLAUDE_CODE_ENABLE_FUNCTION_HOOKS` 与 `TYPESAFE_API_KEY` 写入 `~/.claude/settings.json` 的 `env`；`.env` 无 `TYPESAFE_API_KEY` 时只跳过插件部分（依赖 claude-code、nodejs） |
| 1password | 每台主机都装：1Password App（cask `1password`，`--adopt` 接管手装的 App）、官方 CLI `op`（cask `1password-cli`）与官方 Claude Code 插件 [`1password@1password`](https://github.com/1Password/1password-claude-plugin)（Developer Environments 的 skill、MCP、hook）；App 的 Settings → Developer 中「Integrate with 1Password CLI」与「Integrate with MCP clients」两个开关需手动打开（依赖 claude-code） |
| bitwarden | Bitwarden 客户端（用于自建的 Vaultwarden）：官方 Electron 桌面 App（cask `bitwarden`，`--adopt` 接管手装的 App，应用自更新）、官方 CLI `bw`（formula `bitwarden-cli`）与 `rbw`（formula，自带终端 `pinentry`）；再把 `bw` 的 server 与 `rbw` 的 `base_url`/`email` 设为 `https://vaultwarden.soulmachine.io` 与 `soulmachine@gmail.com`（先读、不同才写；archs-mac-mini 有自己的 Vaultwarden，跳过）；桌面 App 的服务器与所有登录仍需手动 |
| apwcli | Apple 密码（iCloud 钥匙串）命令行 [apwcli](https://github.com/michel-tricot/apwcli)：`uv tool install apwcli@latest` 装入 `~/.local/bin`（上游 brew tap 的 formula 在当前 Homebrew 下 keg 重定位失败，Q300）；通过 Apple 自带的 iCloud Passwords 浏览器扩展读写，需本机已装 Chrome/Brave/Edge/Chromium（role 不装浏览器），首次运行自动起 daemon 并弹 PIN 配对，每次开机需重新配对；role 运行 `apwcli skills install` 并用 `agent-sync adopt` 收进 `~/.agents/skills`（每个 agent 都拿到，Q301）；`apwcli mcp install` 不执行 |
| codex | OpenAI Codex CLI（依赖 nodejs） |
| opencode | OpenCode CLI（npm `opencode-ai`，依赖 nodejs） |
| kimi-code | Kimi Code CLI（通过官方 code.kimi.com 脚本安装） |
| omp | oh-my-pi：bun 全局 `@oh-my-pi/pi-coding-agent`（依赖 bun） |
| pi | pi coding agent：bun 全局 `@earendil-works/pi-coding-agent`，并下发 `~/.pi/agent/settings.json`（依赖 bun） |
| copilot | GitHub Copilot CLI（npm `@github/copilot`）；`copilot` 本身经 CLIProxyAPI（mac-mini-m2 上的 `cliproxy-tier` 写入 `~/.local/bin/copilot` shim），用 GitHub 登录时用 `copilot-origin`（依赖 nodejs） |
| crush | Crush（Charm，npm `@charmland/crush`）；`~/.config/crush/crushrc` 里的网关 provider 由 `cliproxy-tier` 写入（依赖 nodejs） |
| dima | Dim 的 Rust CLI（npm `dimcode-alpha`，命令 `dima`）；`dima` 本身经网关（`cliproxy-tier` 把网关写进 dima 自己的存储 `~/.dimcode-alpha`，作为它的 Custom Provider），Dim OAuth 登录在同一个 `/models` 里选，不需要 shim 或 `dima-origin`（coding-agent Q1046）（依赖 nodejs） |
| cline | Cline 的 CLI（npm `cline`）；`cline` 本身经网关（`cliproxy-tier` 把网关写进 `~/.cline/data/settings/providers.json`），`cline -P cline` 用 Cline 账号登录，到下一次 `cliproxy-tier` 为止，不需要 shim 或 `cline-origin`；不装在 archs-mac-mini 上（coding-agent Q1306、Q1308）（依赖 nodejs） |
| grok | Grok CLI（xAI，npm `@xai-official/grok`，首次运行时下载原生二进制到 `~/.grok/bin`）；`grok` 本身经网关（`cliproxy-tier` 把网关配置写入 `~/.grok`），用 xAI 登录时用 `grok-origin`（`~/.grok-origin`）（依赖 nodejs） |
| antigravity | Google Antigravity CLI（命令 `agy`）：官方 antigravity.google 脚本装到 `~/.local/share/antigravity-cli/bin/agy`（之后由 agy 在后台自更新），删掉安装器加进 shell 配置的 PATH 行，`~/.local/bin/agy` 链接到它；`cliproxy-tier` 把这个链接换成网关 shim，用 Google 登录时用 `agy-origin`（coding-agent Q1553） |
| openclaw | OpenClaw（npm `openclaw`），只装在 archs-mac-mini 上（其余机器 2026-11-06 已卸载，coding-agent Q1056）；onboarding、网关 provider 与常驻 daemon 由 `cliproxy-tier` 负责（依赖 host-facts、nodejs） |
| dsh | DeepSeek Harness（npm `@deepseek-ai/dsh`，另装 npm 全局 `pnpm`，因为 `dsh plugin` 靠 PATH 上的 pnpm 装插件）；按 `roles/dsh/vars/main.yml` 每次对 `web`、`tui` 两个 profile 的每个 npm 插件跑 `dsh plugin --profile <p> add <spec>@latest`：缺的就装，旧的就升级，且都经过 dsh 的兼容性检查（`update` 不检查）；git 插件 `dsh-purge`（上游 `github:HunYiSage/dsh-purge`；`mmparko` 镜像停在 1.1.71，其 `{{cwd}}` 在 dsh 0.2.1-rc.2 上让每轮对话失败）装好后改用 `update dsh-purge` 拉到分支最新提交，其 postinstall 由 profile 的 `pnpm-workspace.yaml` 里 `allowBuilds: {dsh-purge: false}` 跳过（`dsh plugin add` 自己会把它加进 bundles；profile 层 `cordis.patch.yml` 里的本体 insert 由插件在每次 dsh 启动时自己补上）。按 `pnpm-lock.yaml` 前后校验和判断变更（不到一天的新版本被 pnpm 的 minimumReleaseAge 挡住，下次再装）。dsh 拒绝的插件（如与当前 dsh 不兼容的 `dsh-find-plugin`，或要求更新 dsh 的插件新版本）只打印警告并保留已装版本，等兼容版本发布后自动装上（依赖 nodejs） |
| agent-sync | tap `agent-sync-sh/tap`（按 URL tap）+ `brew trust` + brew `agent-sync`；把 `~/.agents/` 扇出到各 agent，并在技能被删除后清理悬空符号链接 |
| skills | 用 `npx skills@latest add` 安装十个整源 + 四个只取指定技能的源，并扇出到各 agent 的 skills 目录；详见下文「Agent CLI 与技能」（依赖 claude-code、codex） |
| agent-reach | 多渠道触达工具；上游只提供面向 AI agent 的安装文档，故由 `claude -p` 按文档驱动安装（依赖 claude-code、python） |
| playwright | 浏览器自动化：npm 全局 `playwright@latest`（依赖 nodejs） |
| playwright-cli | Playwright CLI：npm 全局 `@playwright/cli@latest`，并安装其 skill（依赖 playwright） |
| cua | Cua Driver（`cua.ai/driver/install.sh`）；每次运行 `cua-driver update --apply`，按前后版本号判断是否升级；检查权限前若 daemon 未运行先启动（重启后不会自启）；需先授予 Accessibility 与 Screen Recording，未授权时在 play 末尾报错并给出 `cua-driver permissions grant`（不阻断后面的 role）；macOS 26 及以上还按上游 `release-artifacts.json` 装最新的 Cua Spaces（`.dmg`，sha256 校验，版本变了才升级），关掉 Sparkle 自动更新，把 App 自带的 `cua` 链接到 `~/.local/bin/cua`，版本变了或 ledger 缺失时跑 `cua connect setup`（MCP 与 skill，不加 `--force`）；登录与 `cua host setup` 留给人，未登记时在 post_tasks 里提醒（Q349） |
| ego-browser | Ego Lite（[citrolabs/ego-lite](https://github.com/citrolabs/ego-lite)）：agent 用 `ego-browser` CLI 驱动的 Chromium 浏览器。先 `npx skills add citrolabs/ego-lite --skill ego-browser -g -y` 装 skill（只在 `~/.agents/skills/ego-browser` 不存在时跑一次：首次 onboarding 会把 store 项和 claude/hermes 的链接改成指向 app 内自带的 skill，之后由 app 自己保持版本一致，再跑 `skills add` 会写进 app bundle）；`ego lite.app` 不存在时跑 skill 自带的 `scripts/install.sh`（下载 DMG、装到 `/Applications`、去 quarantine、打开 app）；onboarding 需人在屏幕前点完 setup 窗口（首次启动就会生成 `~/.local/bin/ego-browser`，所以链接不算数），以 `ego-browser nodejs -e 'console.log(1)'` 的输出为准，未完成时在 play 末尾报错（不阻断后面的 role）；之后每次运行 `ego-browser upgrade`（无需人工确认，升级后浏览器会自动重启），按前后 `ego-browser --version` 判断是否升级（依赖 nodejs） |
| cc-switch | Claude 配置切换器：tap `farion1231/ccswitch` + cask `cc-switch`（依赖 claude-code、codex） |
| hermes | Hermes 个人 agent（Nous Research）；**仅限常驻开机的机器** |
| agent-desktop | [agent-desktop](https://github.com/vercel-labs/agent-desktop)：agent 用的 computer use CLI，按 accessibility tree 观察并操作桌面 app（`~/.agents/AGENTS.md` 里内置 computer use 不可用时的后备）；npm 全局 `agent-desktop`，其 postinstall 已加进 `~/.npmrc` 的 `allow-scripts`；Accessibility 与 Screen Recording 授权需人在屏幕前（依赖 nodejs） |
| browseros-neo | [BrowserOS neo](https://browseros.com)（给 agent 用的 Chromium 浏览器，用你自己的登录）：tap `browseros-ai/tap` 并 `brew trust`，cask `browseros-neo`（`present` + `--adopt`，应用自更新）；把 MCP 端点 `http://127.0.0.1:9010/mcp`（neo 的 proxy 端口；文档里的 9200 不对）注册给每个已安装的 agent：Claude Code、codex、copilot、grok、hermes 用各自的 `mcp add`，kimi、omp、opencode、crush 合并进各自的 JSON 配置；URL 不对就替换（pi 不支持 MCP）；首次安装上游 `browseros-neo` skill，之后由运行中的 neo 自己更新。不开机自启：neo 打开时 agent 才连得上（依赖 claude-code、nodejs） |
| hindsight | 把每个 agent 接到 mac-mini-m2 上的 [Hindsight](https://github.com/vectorize-io/hindsight) 记忆服务（`~/coding-agent/devops/hindsight-server`）：URL 按 `ansible_hostname` 选（m2 用 loopback，同局域网用 `192.168.31.20`，远程主机用本地 `hindsight-relay`：先 Tailscale，不通再走 m2 的反向 SSH 隧道 `:18888`；同一 relay 的第二个实例在 `127.0.0.1:8317` 为 CLIProxyAPI 网关做同样的事，隧道 `:18317`，规则见 coding-agent `devops/infra-architecture.html`；同局域网的 Mac 还会在 root 的 `com.apple.network.local-network` 里加上 `192.168.31.20/32` 地址例外，否则 macOS 本地网络隐私会让 Claude Code 等进程连局域网 IP 时报 EHOSTUNREACH，重启后生效），写进 `~/.hindsight/coding-agent.json`；token 由 m2 的 `push-token.sh` 推送；`npx @vectorize-io/hindsight-coding-agents install all` 只在版本落后或某 agent 没接上时跑；hermes、omp、crush 用运行时自带的 stdio MCP（依赖 nodejs） |
| vercel-board | 舰队留言板 [vercel/board](https://github.com/vercel/board)（coding-agent Q1412）：npm 全局装 `vb`（`state: latest`，每晚升级），在 `~/.zshenv` 导出 `BOARD_URL`（omarchy 的 ts.net 地址，端口 4100）；只在 lume 和 macbook-pro-nickel 上把这个名字在 `/etc/hosts` 指向 127.0.0.1，因为它们经 m2 的反向隧道到达看板 |
| reason-network | Reason Network 隐私设置（coding-agent Q1470）：只在装了它（有 `~/.reason/network/config.toml`）且不是 archs-mac-mini 的主机上生效；`config.toml` 设 `reason = false`，用 PlistBuddy 给 LaunchAgent `com.reasonmachines.network` 加 `DO_NOT_TRACK=1`，在 `~/.zshenv` 导出 `DO_NOT_TRACK=1`；有变化才重新加载守护进程，并停掉抢到锁的按需守护进程 |
| reason-network-relay | Reason Network 团队自己的 iroh 中继（coding-agent Q1474）：只在 mac-mini-2018-omarchy 上生效；装 n0 发布的 `iroh-relay` 1.4.1（固定 sha256，与 reason-network 的 iroh 版本一致，手动升级），systemd 用户单元 `iroh-relay` 只听 127.0.0.1:3340（HTTP），`access.allowlist` 取自本机 `reason-network team --json` 的成员端点；名单变了才重启。公网入口是 Cloudflare 隧道 `reason-network.soulmachine.io`（coding-agent 的 `tunnels.sh`） |
| shared-mcp | **仅 mac-mini-m6 与 mac-mini-m2**（常驻开机的控制面；macbook-pro-m3 会休眠、随身带，不跑常驻服务）：每台机器只跑一份 loopback HTTP 的 MCP 服务，代替每个 agent 会话各起一份 stdio 进程。LaunchAgent 由模板渲染进 `~/Library/LaunchAgents`：`me.soulmachine.google-workspace-mcp`（`workspace-mcp==2.0.1`，`127.0.0.1:8765`，该端口也是它的 Google OAuth 回调，不能改），经 `zsh -lc` 从 `~/.zshenv` 拿 key。jev 与 jev-chrome 已于 2026-12-08 退役（Q347）。只在未加载或内容变化时 bootout + bootstrap；端口通了才用 `claude mcp add --transport http` 切换 Claude Code 的 user scope 条目，并把 agent-sync Commons（`~/.agents/mcp.json`）里的 `google-workspace` 改成 HTTP 后 `agent-sync sync`。首次切换前用 `cp -cp` 备份 `~/.claude.json` 和各 agent 配置为 `*.bak-shared-mcp`。方案见 coding-agent `devops/jev-shared-server/PLAN.md`（coding-agent Q1324） |
| ponytail | 给所有 agent 安装 [ponytail](https://github.com/DietrichGebert/ponytail) 插件——Claude Code / Codex / OpenCode / pi / oh-my-pi / Hermes 各用其原生安装方式；其中 Hermes 部分**仅限常驻开机的机器** |
| pstack | 安装 Cursor 的 [pstack](https://github.com/cursor/plugins/tree/main/pstack) 技能包：Claude Code 用 `claude plugin`（marketplace `cursor/plugins`，插件 `pstack@cursor-plugins`，命令带 `pstack:` 前缀）；Cursor 没有无人值守安装，需在账号上手动 `/add-plugin pstack` 一次；部署由本 role 管理的模型规则 `~/.claude/rules/pstack-models.md`，有 `~/.cursor` 时再部署 `~/.cursor/rules/pstack-models.mdc`（依赖 claude-code） |
| paseo | agent 多路复用：MacBook 装桌面版（cask `paseo`）；常驻开机的机器改装 npm `@getpaseo/cli`（CLI + daemon），并卸载 cask、移除 mise 里的旧版本 pin，同时安装并加载由本 role 管理的 `sh.paseo.daemon` LaunchAgent（`paseo daemon run`），并开启 relay（配对仍需手动 `paseo daemon pair`），打开 `pluginsEnabled` 并安装插件 `npm:@oliexe/paseo-bots`（只装不自动更新）；tag `agent-multiplexer`（依赖 host-facts、claude-code、codex） |
| orca | [Orca](https://onorca.dev)（多 agent IDE）：tap `stablyai/orca` 并 `brew trust`，cask `orca`（`present` + `--adopt`，应用自更新；cask 把自带的 `orca` CLI 链进 PATH）。每台 Mac 都装 cask，因为 Orca 没有单独的服务端包；常驻开机的机器再用上游的 `orca serve service install --port 6768` 装并加载 LaunchAgent（`orca serve --supervise --no-pairing`），只在服务不是 `live` 时安装；当前 Orca 还没有这个子命令时跳过并提示。配对仍需手动；tag `agent-multiplexer`（依赖 host-facts、claude-code、codex） |
| gui-env | macOS 图形应用不读 shell 启动文件：安装 `me.soulmachine.gui-env` LaunchAgent，登录时及每次 `~/.zshenv` 变化时，用 `launchctl setenv` 把 `CLIPROXY_API_KEY`、`CLIPROXY_BASE_URL` 从 `~/.zshenv` 复制进 launchd 用户会话，让 T3 Code 等从 Dock 或登录项启动的应用的 Codex 线程能连上网关。plist 里不存任何值；已在运行的应用需重启才拿到 |
| ghostty | 终端模拟器（cask `ghostty`） |
| cmux | 多 agent 工作区：tap `manaflow-ai/cmux` + cask `cmux`，并把 CLI 链接到 `~/.local/bin`（依赖 ghostty） |
| obsidian | Obsidian（cask）+ npm 全局 `defuddle`（依赖 claude-code） |
| cloudflare | Cloudflare CLI：npm 全局 `cf`（经 nodejs 的 npm_global，每次升到最新）、zsh 补全、`cloudflared` 与 Gitea ssh 隧道配置 |
| godaddy | GoDaddy 官方 CLI `gddy`（上游 install.sh 校验 sha256 后装入 `~/.local/bin`，按 `gddy update apply` 返回的 previousVersion/newVersion 差异更新）+ 官方 Claude Code 插件 [`gddy@godaddy`](https://github.com/godaddy/cli)（依赖 claude-code） |
| multica-cli | tap `multica-ai/tap` + brew `multica-ai/tap/multica` |
| dolt | [Dolt](https://github.com/dolthub/dolt)（可分支、合并的 SQL 数据库）：brew `dolt` |
| deslop-please | [deslop-please](https://github.com/deterministic-machines/deslop-please) 代码结构 linter（深模块、窄接口）：上游 install.sh 校验 release 的 sha256 后装入 `~/.local/bin`；没有自更新，有新 release 时本 role 重新安装 |
| purelymail | Purelymail API CLI（GitHub release 单一二进制装入 `~/.local/bin`，跟随最新 release，无需 cargo）；token 手工放在 `~/.zshenv` |
| email | Himalaya 邮件 CLI（brew）+ ortie OAuth CLI（GitHub release 二进制装入 `~/.local/bin`，跟随最新 release）+ Proton Mail Bridge（cask）；账号配置手工完成 |
| macos-connectors | Apple 应用连接器 CLI（来源：[推文](https://x.com/Kevin_Logan/status/2109271248714784841)）：tap `steipete/tap`、`antoniorodr/memo`、`danielhopkins/formulae` 并 `brew trust`；brew `remindctl`（Reminders）、`imsg`（Messages）、`memo`（Notes）、`apple-tools`（`apple-calendar`、`apple-contacts`、`apple-mail`、`apple-maps`、`apple-phone` 等）、`mas`（App Store）；Photos、Find My 无 CLI。各项 macOS 授权（Reminders/Calendar/Contacts 弹窗、终端的完全磁盘访问与自动化）需每台机器手工批准一次，`apple status` 可查看；imsg 的授权用 `imsg-permissions` skill 授予并逐一验证，imsg 升级后按路径的授权会失效，需重跑 |
| tailscale | 独立版 Tailscale.app（cask）；若 `.env` 中有 `TAILSCALE_AUTH_KEY` 则自动登录，可选通过 OAuth client 关闭 key 过期 |
| control-plane-hardening | 仅限 control plane 三台（mac-mini-m6、mac-mini-m2、macbook-pro-m3，按 `LocalHostName` 判断）：`/etc/ssh/sshd_config.d/200-hardening.conf` 只允许密钥登录；笔记本另开应用防火墙与隐身模式 |
| apple-container | Apple `container`（brew）；**仅限 Apple Silicon**，安装后启动 container system |
| removemacai | tap `omlahore/tap` + brew `omlahore/tap/removemacai`；按 macbook-air 导出的配置关闭 Apple Intelligence、分析、广告等（`RemoveMacAI.mobileconfig`，每台机器需在系统设置 > 通用 > 设备管理里手动批准一次），并应用 10 项按用户的设置；**仅限 Apple Silicon** |
| spotlight-exclusions | 把 `~/coding-agent`、`~/personal-agent`、`~/.agents`、`~/github.com`、`~/ghe.com`（存在的才加）写进 Spotlight 隐私列表（`/System/Volumes/Data/.Spotlight-V100/VolumeConfiguration.plist` 的 `Exclusions`，即系统设置 > Spotlight > 搜索隐私），有新增时重启 mds 并确认未被丢弃 |
| moshi | tap `rjyo/moshi` + brew `moshi-hook`，并通过 brew services 常驻；tag `agent-multiplexer` |
| zellij | 终端复用器（brew `zellij`）；tag `terminal-multiplexer` |
| tmux | 终端复用器，`brew install --HEAD tmux`：稳定版 3.8 没有 OSC 7501 的 `pane_program_state`，super-advisor 的 tmux 模式需要它；版本已是 `next-` 或 ≥ 3.9 时不动（Q324）；tag `terminal-multiplexer` |
| herdr | 用 `npx skills add herdrdev/herdr` 安装 herdr skill，并以相对符号链接接入 `~/.claude/skills`；并用 herdr-rename-hook skill 的 `install.sh` 接上 `/rename` 钩子（Claude Code 与 Codex 的 `/rename` 同步成 Herdr 的 agent、pane 和 tab 名）；tag `terminal-multiplexer` |

### 仅限常驻开机的机器

`hermes` 会常驻一个长期运行的本地服务（Hermes 的 agent 进程），只有 24x7 开机的
机器才用得上。因此这个 role 以及 `ponytail` 里往 Hermes 里装插件的那一步，都以
`mac_is_always_on` 为开关。（`openclaw` 曾经也是这样的 role，2026-09-08 起已从所有
机器卸载；负责卸载的 role 在 2026-09-10 也已删除。）

这个 fact 由 `host-facts` role 设置。它同时是这两个 role 的 meta 依赖，并且被列在
`main.yml` 的 `roles:` 第一位——前者让单独运行某个 role 时也能自行判定（无需
`-e`），后者保证整套 playbook 在任何 role 之前先完成判定。Ansible 对无参数 role 会
去重，所以无论多少 role 依赖它，每次 play 只执行一次。

判断依据是**机型家族**（`mac_family`，取自 `system_profiler` 的 `machine_name`），
规则是一个 **MacBook 黑名单**：虚拟机（`mac_is_vm`）一律安装；`mac_family` 以
`MacBook` 开头（MacBook / MacBook Air / MacBook Pro）的跳过；其余所有机型——Mac mini、
Mac Studio，以及以后出现的任何新机型——都安装。（`sysctl -n hw.model` 在这里没用——所有
Apple Silicon 机型都只报 `MacN,M`，看不出机型家族。）

这条规则是**放行优先**的，属于有意为之（DECISIONS Q171，2026-10-04）。它取代了之前基于
ioreg `BatteryInstalled` 的保守规则：那条规则要求硬件明确报告"没有电池"才安装，因此把
没有电池节点的 2018 Intel Mac mini 挡在外面。现在这台机器也会安装。虚拟机那一条在目前
其实是多余的（虚拟机的机型名是 `Apple Virtual Machine 1`，不以 `MacBook` 开头），保留它
是因为规则本来就是这样定的。

全 fleet 实测结果（2026-10-04，下表每一行都是实测，没有推断）：

| 机器 | 机型 | `mac_family` | 判定 |
|------|------|--------------|------|
| mac-mini-m2 | `Mac14,3`（M2） | Mac mini | **安装** |
| archs-mac-mini | `Mac16,10`（M4） | Mac mini | **安装** |
| mac-mini-m6 | `Mac18,5`（M6） | Mac mini | **安装** |
| mac-studio-m3 | `Mac15,14`（M3） | Mac Studio | **安装** |
| dev-server-frank-lume | `VirtualMac2,1` | Apple Virtual Machine 1 | **安装**（虚拟机） |
| franks-mac-mini-2018 | `Macmini8,1`（Intel） | Mac mini | **安装**（此后改装为 Linux 主机 mac-mini-2018-omarchy，不再跑本 repo） |
| macbook-pro-m3 | `Mac15,6`（M3 Pro） | MacBook Pro | 跳过（MacBook） |
| macbook-pro-nickel | `Mac17,2`（M5） | MacBook Pro | 跳过（MacBook） |

需要**覆盖**硬件判定时用 `-e mac_is_always_on=true`（或 `=false`），extra vars
优先级最高——但这只是覆盖手段，日常使用不需要传。

### Agent CLI 与技能

`main.yml` 里有十来个 role 装的是各家 coding agent 的 CLI 和它们共用的技能
（skills）。上面的表格每个 role 只有一行，而这一块恰恰有几处「一行说不清、说清了
反而容易误解」的地方，集中写在这里。

#### 安装渠道各不相同

这一组没有统一的安装方式，排查问题时先看清楚该用哪个包管理器：

| 工具 | 安装渠道 | 落地位置 / 命令名 |
|------|----------|-------------------|
| claude-code | 官方 `install.sh` | `~/.local/bin/claude` |
| codex | **ChatGPT.app 自带**（`chatgpt` cask，由 codex role 安装，Apple Silicon 与 Intel 都装） | `~/.local/bin/codex` → `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex`，随 ChatGPT.app 自更新 |
| agent-desktop | npm 全局 `agent-desktop` | 命令 `agent-desktop` |
| opencode | npm 全局 `opencode-ai` | 命令 `opencode` |
| kimi-code | 官方 `install.sh`（curl \| bash） | `~/.kimi-code/bin/kimi`，命令是 **`kimi`** 而不是 `kimi-code`，默认经网关；用 kimi.com 登录时用 `kimi-origin` |
| omp | bun 全局 `@oh-my-pi/pi-coding-agent` | `~/.bun/bin/omp`，命令是 **`omp`** |
| pi | bun 全局 `@earendil-works/pi-coding-agent` | `~/.bun/bin/pi` |
| copilot | npm 全局 `@github/copilot` | 命令 `copilot`，默认经网关；用 GitHub 登录时用 `copilot-origin` |
| crush | npm 全局 `@charmland/crush` | 命令 `crush` |
| dima | npm 全局 `dimcode-alpha` | 命令 `dima`，默认经网关；`dima exec` 要加 `--permission full-access` |
| cline | npm 全局 `cline` | 命令 `cline`，默认经网关；带 prompt 时默认自动批准 |
| grok | npm 全局 `@xai-official/grok` | 命令 `grok`；原生二进制在 `~/.grok/bin`；默认经网关，用 xAI 登录时用 `grok-origin` |
| antigravity | 官方 `install.sh`（curl \| bash，`--dir`） | `~/.local/share/antigravity-cli/bin/agy`，命令是 **`agy`**，后台自更新；`~/.local/bin/agy` 是链接或 `cliproxy-tier` 的网关 shim，用 Google 登录时用 `agy-origin` |
| openclaw | npm 全局 `openclaw` | 命令 `openclaw`；常驻 daemon 由 `cliproxy-tier` 的 onboarding 安装 |
| dsh | npm 全局 `@deepseek-ai/dsh`（加 `pnpm`） | 命令 `dsh`；插件在 `~/.dsh/profiles/<profile>/` |
| cc-switch | tap `farion1231/ccswitch` + **cask** | GUI 应用 |
| agent-reach | **没有包管理器**，见下 | 由 `claude -p` 按上游文档安装 |

这七个 agent（copilot、crush、dima、grok、openclaw、dsh、cline）只在没有别的渠道（mise 工具、`~/.local/bin` 里的原生安装器、Homebrew）提供同名命令时才用 npm 安装和升级，否则 role 只打印已有的路径，交给那个渠道去升级，免得 `PATH` 上出现两份。

`codex` 不单独装（既不用 cask 也不用 npm）是刻意的：ChatGPT.app 里本来就带了一份并会自更新；
codex cask 每次升级都会运行 `codex completion`，在部分主机上这次首次启动会卡在没人点的
Gatekeeper 弹窗上（DECISIONS Q197）。role 会先装 `chatgpt` cask、再卸载旧的 codex cask。
`chatgpt` cask 有 Intel（x64）版，codex 在包里的路径相同，所以 Intel Mac 也一样处理（DECISIONS Q200）。
role 表里的「依赖 nodejs」指的是运行期依赖，不是安装渠道。

#### 每次运行都会被覆盖的配置文件

**`~/.pi/agent/settings.json` 每次 play 都会被仓库里的版本整个覆盖。** `pi` role 用
`copy: src=agent/ dest=~/.pi/agent/` 下发整个目录，没有任何 gate，所以在 pi 里通过
`/settings` 改的东西会在下一次 provisioning 时被抹掉。要让改动活下来，得改
`roles/pi/files/agent/` 里的文件。同一份 payload 还带着 `models.json`、主题和
`extensions/`。

这是一次**合并**而不是同步：`~/.pi/agent/` 下面没被 payload 覆盖到的东西（尤其是
`skills` role 维护的 `~/.pi/agent/skills/`，以及 pi 自己的运行时状态）不受影响。

#### 技能：一个存储 + 符号链接扇出

所有技能只存在一份，在 `~/.agents/skills/`。`skills` role 用
`npx skills@latest add` 安装十个「整源」和四个「只取其中某几个技能」的源，然后由 CLI
扇出到各 agent。

关键在于**不是每个 agent 都拿符号链接**：Claude Code、pi、Hermes 的技能目录是指回存储
的符号链接农场；而 Codex、OpenCode、Kimi Code、Cursor、Gemini 属于 CLI 所说的
「universal agent」，它们**直接读 `~/.agents/skills/`**，永远不会收到链接。所以
`~/.codex/skills/` 里没有链接是正常的，不是掉了东西——本仓库从不往那里写。（那个目录
里如果有真实子目录，那是别的安装器留下的 per-agent 副本，与本 role 无关。）

这个 role **故意不加 gate**，每次 play 都重新跑一遍安装器：这是唯一能把上游改动拉下来
的机制。`changed` 由前后对 `~/.agents/skills/` 做校验和指纹比对得出。代价是每个源一次网
络请求：十四个源加上前后两次指纹扫描，**实测 136 秒**（mac-mini-m2，2026-09-16），是整
个 playbook 里最慢的 role 之一——单独跑一次 `ansible-playbook` 时值得预期。
另外 `skills add` **从不删除**任何东西，上游下架的技能会作为孤儿目录留在存储里。

#### 看起来像报错、其实是预期输出

这一组 role 在正常运行时会打印几段很像错误的东西，事先知道能省很多排查时间：

- **每个技能源都会报两个 per-agent 失败**（Eve 和 PromptScript 拒绝全局安装）。每个源
  都这样，属于正常噪音。
- **Hermes 拒绝安装 ponytail**，理由是插件扫描器给出 `dangerous` 判定（`--force` 也压不
  住）。role 把这一种失败明确放行并打印补救办法，其它任何错误仍然会让 play 失败。要接受
  这些发现，得自己在 `~/.hermes/config.yaml` 里设 `plugins.scan_on_install: false`——这
  是安全姿态的选择，role 不替你做。
- 万一某个「只取几个技能」的源里的技能被上游改名或下架，CLI 会退出 1 并打印
  `● Available skills:` 加一整份清单——**读起来像帮助信息，其实是错误**。这时用
  `npx skills@latest add <源> -l` 看上游现在到底有什么（`-l` 只列不装），然后改
  `roles/skills/vars/main.yml`。这类失败被**推迟到整个 play 的末尾**才抛出，这样一个技能改名
  不会挡住它后面的二十个 role，但 PLAY RECAP 里依然是 `failed=1`。

#### role 代劳不了、需要人工的步骤

- **Codex 的 hook 信任**是一次性的、每台机器各做一次：跑 `codex`、打开 `/hooks`，
  审核并信任 ponytail 的三个生命周期 hook（SessionStart、UserPromptSubmit、
  SubagentStart），然后开一个新 thread。role 只负责提醒——替你写入信任就等于预先信任了
  上游下次推送的任何内容，而这正是这道审核存在的意义。
- **opencode 的 provider 认证**没有做：安装器带的是 `--skip-auth`。
- **新装的 agent 要在 mac-mini-m2 上跑一次 `cliproxy-tier <host>`。** claude、codex、kimi、copilot、grok（含 `*-origin` 包装器）、crush、openclaw 的网关配置以及 OpenClaw 的 onboarding 都由它完成，而它只处理已经装好的 agent。
- **rename 钩子装上或更新后**，Codex 下次启动会问是否信任这个钩子，选「Trust all and continue」；已经在跑的 Claude Code 会话要打开一次 `/hooks` 或重启才会用上。
- **agent-reach 只配好了零配置的渠道。** 其余渠道要 cookie 或点一下浏览器扩展，headless
  的 `claude -p` 回答不了文档里「你要哪些渠道」这个问题。要补齐就自己交互式跑一次
  `agent-reach doctor`。

#### kimi-code 只装不升

`kimi-code` 的安装整个挂在 `creates: ~/.kimi-code/bin/kimi` 后面，而且这个 role 里没有
任何 update 任务，所以**它装好之后就再也不会升级**。要升级就把那个二进制删掉再跑一次
playbook。这一点和同组其它 role 不一样——`pi`、`omp`、`codex`、`claude-code` 都会每次
play 调一次各自的 updater。

顺带一提，`pi`、`omp`、`agent-reach` 三家的 updater **在任何情况下都退出 0**，包括被
GitHub 限流的时候。所以前两个是靠比对 `--version` 来判断有没有变，agent-reach 则是匹配
一个**肯定式**的中文标记 `有更新`（不能反过来匹配「已是最新」，因为限流和「仓库没有
release」两条分支也都不含那句话，一反就会每次都白跑一整轮 agent）。

## 致谢

本项目参考了 [hayajo/macbook-provision](https://github.com/hayajo/macbook-provision)。
