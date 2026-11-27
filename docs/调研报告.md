# AI 软件磁盘清理工具 — 调研报告与方案

> 调研时间：2026-11-26  
> 目标：梳理当前流行 AI 软件的磁盘占用情况，评估是否值得开发一款专业清理工具

---

## 一、背景与动机

随着 AI 应用的爆发式增长，开发者和普通用户安装了越来越多的 AI 工具：AI 代码编辑器（Cursor、Windsurf、Trae...）、AI 编程助手（Claude Code、Codex、Copilot...）、AI 聊天客户端（ChatGPT Desktop、Claude Desktop、豆包...）、本地大模型运行时（Ollama、LM Studio...）等。

这些软件在使用过程中会产生大量磁盘占用：
- **缓存文件**：Electron 框架自带的 GPUCache、Code Cache、CachedData
- **会话历史**：每个 AI 工具都会把对话记录存到本地数据库（SQLite 文件）
- **索引数据**：代码编辑器对项目建立的向量索引
- **下载模型**：本地 LLM 运行时下载的模型权重（单个可达 70GB+）
- **生成文件**：AI Agent 生成的工作树快照、执行产物
- **安装残留**：卸载后遗留的 dotfiles（~/.xxx）和 shell 配置注入

用户反馈真实案例：
- Cursor 数据库膨胀到 **231 GB**（社区论坛真实帖子）
- OpenCode 数据库 **62 GB**（SQLite 删除记录后不收缩）
- 同时打开 13 个 AI 桌面应用占用 **23 GB 内存**
- Trae 用户的 C 盘因为 AI 快照文件被占满

**结论：AI 软件磁盘清理是真实存在的痛点，且目前缺乏一个对 Windows + macOS 都友好的综合清理工具。**

---

## 二、流行 AI 软件全景图

### 2.1 AI 代码编辑器（VS Code 系 / Electron 系）

| 名称 | 开发商 | 类型 | 平台 |
|------|--------|------|------|
| **Cursor** | Anysphere | AI 增强 VS Code | Win / Mac / Linux |
| **Windsurf** | Codeium | AI 增强 VS Code | Win / Mac / Linux |
| **Trae** | 字节跳动 | AI 增强编辑器 | Win / Mac |
| **Trae CN** | 字节跳动 | 国内版 Trae | Win / Mac |
| **TRAE SOLO CN** | 字节跳动 | AI Agent 模式 | Win / Mac |
| **GitHub Codespaces** | Microsoft | 云端 + 本地缓存 | 浏览器 |
| **Devin** | Cognition | 独立 AI Agent | Win / Mac |
| **OpenCode** | OpenCode | 开源 AI 编码 Agent | Win / Mac / Linux |
| **Kiro** | Amazon Web Services | AWS 旗下 AI 编辑器 | Win / Mac / Linux |
| **Qoder / Qoder CN** | - | AI 编程助手 | Win / Mac |
| **CodeBuddy CN** | 腾讯云 | 腾讯 AI 代码助手 | Win / Mac / Linux |
| **WorkBuddy** | - | AI 编程协作 | Win / Mac |
| **Lingma（通义灵码）** | 阿里云 | AI 代码插件/IDE | Win / Mac / Linux |
| **Doubao Work** | 字节跳动 | 豆包 AI 工作空间 | Win / Mac |
| **Zed** | Zed Industries | 高性能编辑器 + AI | Mac / Linux |

### 2.2 AI CLI 编程助手

| 名称 | 开发商 | 备注 |
|------|--------|------|
| **Claude Code** | Anthropic | 最流行的 CLI Agent |
| **Codex CLI** | OpenAI | 原 Codex 转为命令行 |
| **GitHub Copilot CLI** | Microsoft | Copilot 命令行版 |
| **Gemini CLI** | Google | Google AI 命令行 |
| **Kimi Code / Kimi CLI** | Moonshot AI | 月之暗面命令行助手 |
| **Qwen Code** | 阿里云 | 通义千问命令行 |
| **opencode CLI** | OpenCode | 与桌面版共享数据库 |
| **Groq CLI** | Groq | LPU 加速 AI 命令行 |
| **Factory Droid** | - | AI 开发辅助 |
| **Amp** | - | AI 编程助手 |
| **iFlow** | - | AI 工作流工具 |
| **Aider** | - | AI pair programming |
| **Continue.dev** | - | 开源 AI 代码助手 |
| **Cline** | - | VS Code AI Agent |
| **Goose** | Block（原 Square） | AI 开发者 Agent |

### 2.3 AI 聊天桌面应用

| 名称 | 开发商 | 平台 |
|------|--------|------|
| **ChatGPT Desktop** | OpenAI | Win / Mac |
| **Claude Desktop** | Anthropic | Win / Mac |
| **豆包** | 字节跳动 | Win / Mac |
| **Kimi** | 月之暗面 | Win / Mac |
| **通义万相 / 通义听悟** | 阿里云 | Win / Mac |
| **文心一言** | 百度 | Win / Mac |
| **MiniMax** | MiniMax | Win / Mac |

### 2.4 本地大模型运行时

| 名称 | 开发商 | 平台 |
|------|--------|------|
| **Ollama** | Ollama Inc. | Win / Mac / Linux |
| **LM Studio** | LM Studio | Win / Mac / Linux |
| **Jan** | Jan Inc. | Win / Mac / Linux |
| **Text Generation WebUI** | - | 跨平台（Python） |
| **ComfyUI** | - | 跨平台（Python） |
| **Hugging Face 缓存** | - | pip 包缓存 |

---

## 三、各 AI 软件磁盘占用详解

### 3.1 VS Code 系编辑器通用结构（Cursor / Windsurf / Trae 等）

这类工具基于 Electron + VS Code 架构，磁盘路径高度相似：

#### Windows 路径
```
%APPDATA%\<EditorName>\              # 主配置 & 存储（Roaming）
├── Cache\                           # ✅ 安全清理（渲染缓存）
├── CachedData\                      # ✅ 安全清理（扩展宿主缓存）
├── CachedExtensionVSIXs\            # ✅ 安全清理（下载的扩展安装包）
├── Crashpad\                        # ✅ 安全清理（崩溃转储）
├── logs\                            # ✅ 安全清理
├── GPUCache\                        # ✅ 安全清理
├── Code Cache\                      # ✅ 安全清理
├── User\
│   ├── workspaceStorage\            # ⚠️ 慎用（每个打开过的项目一个文件夹）
│   ├── globalStorage\
│   │   └── state.vscdb              # ⚠️ 包含 AI 会话历史的 SQLite
│   └── History\                     # ⚠️ 慎用（本地文件历史）
└── cookies / Local Storage          # ❌ 不要删除（登录态）

%LOCALAPPDATA%\<EditorName>\         # 本地缓存
├── Cache\
├── CachedData\
└── GPUCache\

%LOCALAPPDATA%\<EditorName>-updater\  # 更新器缓存
```

#### macOS 路径
```
~/Library/Application Support/<EditorName>/    # 同 Windows Roaming 结构
~/Library/Caches/com.<editor>.xxx/             # 系统级缓存
~/Library/Logs/<EditorName>/                   # 日志
```

#### 清理风险分级

| 文件夹 | 内容 | 风险 | 说明 |
|--------|------|------|------|
| Cache / CachedData / GPUCache | Electron 渲染缓存 | ✅ 安全 | 自动重建 |
| CachedExtensionVSIXs | 扩展安装包 | ✅ 安全 | 会自动重新下载 |
| Crashpad / logs | 崩溃日志 | ✅ 安全 | 无副作用 |
| workspaceStorage | 项目 UI 状态 | ⚠️ 慎用 | 删除后项目状态重置 |
| globalStorage/*.vscdb | AI 会话数据库 | ⚠️ 慎用 | 删除聊天记录 |
| History | 文件历史记录 | ⚠️ 慎用 | 删除后无法本地撤销 |
| Index | 代码索引 | ✅ 安全 | 重新索引即可 |
| Cookies / Local Storage | 登录态 | ❌ 危险 | 删除需重新登录 |

---

### 3.2 Cursor 详细清理

#### 特殊大文件
- `globalStorage/state.vscdb`：主数据库，可能膨胀到几十 GB
- `globalStorage/backup/state.vscdb.backup`：数据库备份，整个副本
- `cursor-agent` 旧版本：每次更新会保留旧版，累计可达数 GB

#### 内置清理命令
```
# 命令面板 (Ctrl+Shift+P / Cmd+Shift+P)
# 1. 清理无用 Agent KV Blobs（无引用的 Agent 数据）
GC Agent KV Blobs

# 2. 手动清理缓存目录（Windows）
rd /s /q "%APPDATA%\Cursor\Cache"
rd /s /q "%APPDATA%\Cursor\CachedData"
rd /s /q "%APPDATA%\Cursor\CachedExtensionVSIXs"
rd /s /q "%APPDATA%\Cursor\GPUCache"
rd /s /q "%APPDATA%\Cursor\Crashpad"
```

---

### 3.3 Trae / Trae CN / TRAE SOLO CN 详细清理

#### Windows 路径
```
# Trae 国际版
%APPDATA%\Trae\
%LOCALAPPDATA%\Trae\

# Trae CN（国内版）— 注意：Trae CN 和 TRAE SOLO CN 共享以下目录
%USERPROFILE%\.trae-cn\                    # dotfolder
%APPDATA%\Trae CN\
%LOCALAPPDATA%\Trae CN\

# 特别大的子目录
<以上任一>\ModularData\
└── ai-agent\
    └── snapshot\                          # 🚨 问答快照文件，可能数 GB
```

#### Trae 内置清理
```
# 命令面板
Trae: Clear Cache                          # 清理大部分临时缓存

# 进程管理器
帮助 → 进程管理器 → 磁盘 → 清理按钮       # 可视化清理
# 还可开启自动清理避免膨胀
```

#### 手动清理（Windows）
```
# 清理快照（释放最多空间）
rmdir /s /q "%USERPROFILE%\.trae-cn\ModularData\ai-agent\snapshot"

# 彻底清空所有 AI 历史对话（慎用）
rmdir /s /q "%USERPROFILE%\.trae-cn\ModularData"
```

#### TRAE SOLO Work 模式特殊情况
首次使用 Work 模式会下载约 **1 GB 工具**，解压后 **3.1 GB**（包含 LibreOffice、FFmpeg、OpenJDK）。

---

### 3.4 Windsurf 详细清理

#### Windows 路径
```
%APPDATA%\Windsurf\
%LOCALAPPDATA%\Windsurf\

# 安装目录
%LOCALAPPDATA%\Programs\Windsurf\
```

#### macOS 特殊路径
```
~/Library/Caches/com.exafunction.windsurf/
```

---

### 3.5 AI CLI 工具 — Dotfolder 分布

CLI 工具的状态数据统一放在用户主目录的点文件夹（dotfolder）中：

| 工具 | Windows 路径 | macOS 路径 | 主要内容 |
|------|-------------|-----------|---------|
| Claude Code | `%USERPROFILE%\.claude\` | `~/.claude/` | 会话 transcripts、shell snapshots、配置 |
| Codex | `%USERPROFILE%\.codex\` | `~/.codex/` | sessions（默认保留）、配置、worktrees |
| opencode | `%USERPROFILE%\.local\share\opencode\` + `%USERPROFILE%\.cache\opencode\` | `~/.local/share/opencode/` + `~/.cache/opencode/` | opencode.db（可能 62GB+！）、缓存 |
| GitHub Copilot CLI | `%USERPROFILE%\.config\gh\copilot\` | `~/.config/gh/copilot/` | 会话、凭据 |
| Gemini CLI | `%USERPROFILE%\.gemini\` | `~/.gemini/` | settings.json、OAuth 凭据 |
| Kimi Code | `%USERPROFILE%\.kimi-code\` | `~/.kimi-code/` | 会话、配置 |
| Kimi CLI（旧） | 自动升级为 Kimi Code | 自动升级为 Kimi Code | 旧命令重命名为 kimi-legacy |
| Grok | `%USERPROFILE%\.grok\` | `~/.grok/` | 会话、配置 |
| Qwen Code | `%USERPROFILE%\.qwen\` | `~/.qwen/` | 会话、配置 |
| iFlow | `%USERPROFILE%\.iflow\` | `~/.iflow/` | 会话、配置 |
| Factory Droid | `%USERPROFILE%\.factory\` | `~/.factory/` | 会话、配置 |
| Aider | 项目内 `.aider*` | 项目内 `.aider*` | 会话在项目目录 |
| Continue.dev | VS Code 扩展目录 | VS Code 扩展目录 | 扩展存储 |
| Cline | VS Code 扩展目录 | VS Code 扩展目录 | 扩展存储 |
| Goose | `%USERPROFILE%\.goose\` | `~/.goose/` | 会话、配置 |
| Lingma | `%USERPROFILE%\.lingma\` | `~/.lingma/` | 会话、配置 |
| Kiro | `%USERPROFILE%\.kiro\` | `~/.kiro/` | 会话、配置 + `~/.aws/` 中的 token |
| Qoder / QoderWork | `%USERPROFILE%\.qoder\` + `%USERPROFILE%\.qodersec\` | `~/.qoder/` + `~/.qodersec/` | 共享 dotfolder |
| CodeBuddy | `%USERPROFILE%\.codebuddy\` | `~/.codebuddy/` | 会话、配置 |
| WorkBuddy | `%USERPROFILE%\.workbuddy\` | `~/.workbuddy/` + `~/.local/bin/python3.12` | 自带 Python 和 uv |

#### ⚠️ 重要提醒
- **多个 dotfolder 被技能安装器污染**：即使没装 Qwen Code / iFlow / Factory，它们的 `~/.qwen`、`~/.iflow`、`~/.factory` 也可能被自动创建（skills/ 文件夹）
- **卸载后进程可能复活**：删除 `~/.kimi-code` 后，如果 kimi 进程还在运行，它会重新创建该目录并写入日志
- **共享文件夹问题**：Trae CN 和 TRAE SOLO CN 共享 `~/.trae-cn`；Qoder 和 QoderWork 共享 `~/.qoder`，删除时需注意

#### Dotfolder 清理方法
```powershell
# Windows PowerShell — 查看各 dotfolder 大小
Get-ChildItem "$env:USERPROFILE\." -Directory -Force | 
    Where-Object { $_.Name -match '^\.(claude|codex|grok|cursor|opencode|kimi|kiro|qoder|codebuddy|workbuddy|lingma|iflow|qwen|factory|gemini)' } |
    ForEach-Object {
        $size = (Get-ChildItem $_.FullName -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        [PSCustomObject]@{ Name = $_.Name; SizeMB = [math]::Round($size/1MB, 2) }
    } | Sort-Object SizeMB -Descending

# 查看特定目录大小
$folders = @('.codex', '.claude', '.grok', '.cursor', '.local\share\opencode')
foreach ($f in $folders) {
    $path = Join-Path $env:USERPROFILE $f
    if (Test-Path $path) {
        $size = (Get-ChildItem $path -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        Write-Host "$f : $([math]::Round($size/1MB, 2)) MB"
    }
}
```

---

### 3.6 OpenCode 特殊问题 — 数据库膨胀

OpenCode 的 `opencode.db` 是 SQLite 数据库，记录每次 AI 交互的事件：
- **一条问题写入量 > 消息本身的 3 倍**
- **删除会话不会收缩文件**（SQLite 保留空页供重用）
- 用户真实案例：**62 GB 单文件**

#### 清理方法
```powershell
# 第一步：退出 OpenCode
# 第二步：删除过期/不需要的会话（使用 opencode 自身命令或 UI）
# 第三步：压缩数据库（VACUUM）
opencode db vacuum    # 如果 CLI 支持
# 或者用 sqlite3 直接操作
sqlite3 "$env:USERPROFILE\.local\share\opencode\opencode.db" "VACUUM;"
```

#### 缓存目录清理
```powershell
# Windows
# 完全退出 OpenCode Desktop 后
Remove-Item -Recurse -Force "$env:USERPROFILE\.cache\opencode"

# macOS
# Finder → Cmd+Shift+G → ~/.cache/opencode
rm -rf ~/.cache/opencode
```

---

### 3.7 本地大模型运行时

#### Ollama
```powershell
# 查看已下载模型
ollama list

# 删除特定模型
ollama rm llama3:70b

# Windows 模型存储位置（默认在 C 盘）
$env:USERPROFILE\.ollama\models\

# 迁移模型存储目录（设置环境变量后重启）
$env:OLLAMA_MODELS = "D:\ollama\models"
```

#### LM Studio
```powershell
# Windows 模型存储
$env:USERPROFILE\.lmstudio\models\        # 新版
$env:USERPROFILE\.cache\lm-studio\models\ # 旧版

# 通过 LM Studio UI 删除：My Models 标签页 → 按大小排序 → 删除
```

#### Hugging Face 缓存
```powershell
# 查看缓存大小
$cacheDir = "$env:USERPROFILE\.cache\huggingface\hub"
Get-ChildItem $cacheDir -Directory |
    ForEach-Object {
        $size = (Get-ChildItem $_.FullName -Recurse -Force | Measure-Object Length -Sum).Sum
        [PSCustomObject]@{ Repo = $_.Name; SizeGB = [math]::Round($size/1GB, 2) }
    } | Sort-Object SizeGB -Descending

# 使用 huggingface-cli 清理
pip install huggingface_hub
huggingface-cli scan-cache
huggingface-cli delete-cache

# 或手动删除整个缓存（谨慎）
Remove-Item -Recurse -Force "$env:USERPROFILE\.cache\huggingface"
```

---

### 3.8 AI 聊天桌面应用

#### Claude Desktop
```powershell
# Windows
%APPDATA%\Claude\
%LOCALAPPDATA%\Claude\
# macOS
~/Library/Application Support/Claude/
~/Library/Caches/com.anthropic.claude/

# 安全清理：Cache, Code Cache, GPUCache, Crashpad
# 不要碰：Cookies, Local Storage, Session Storage, IndexedDB（会登出）
```

#### ChatGPT Desktop
```powershell
# Windows
%APPDATA%\ChatGPT\
%LOCALAPPDATA%\ChatGPT\

# 通过 ChatGPT 内置功能清理
Settings → Data Controls → Clear Local Cache
# 或 Library → Storage（显示存储空间用量） → Delete
```

#### 豆包 / Kimi 等国产 AI 客户端
```powershell
# 豆包（Windows）
%APPDATA%\Doubao\
%LOCALAPPDATA%\Doubao\

# Kimi（Windows）
%APPDATA%\Kimi\
%LOCALAPPDATA%\Kimi\
```

---

### 3.9 DeepSeek 桌面客户端清理

#### Windows 路径
```
%APPDATA%\DeepSeek\
├── cache\                            # ✅ 安全清理（.bin 和 .index 文件）
├── Cache\                            # ✅ 安全清理
├── CachedData\                      # ✅ 安全清理
├── GPUCache\                        # ✅ 安全清理
├── logs\                            # ✅ 安全清理
├── User\globalStorage\              # ⚠️ AI 会话历史
└── Cookies / Local Storage          # ❌ 不要删（登录态）

%LOCALAPPDATA%\DeepSeek\
├── Cache\
└── CachedData\
```

#### 清理方法
```powershell
# 方式1：DeepSeek 内置清理
# 打开客户端 → 设置 → 存储空间 → 清理缓存

# 方式2：手动清理（先完全退出 DeepSeek）
# 清理缓存目录（官方推荐）
Remove-Item -Recurse -Force "$env:APPDATA\DeepSeek\cache" -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force "$env:APPDATA\DeepSeek\Cache" -ErrorAction SilentlyContinue

# 清理 Electron 标准缓存
$deepseekCaches = @(
    "$env:APPDATA\DeepSeek\CachedData",
    "$env:APPDATA\DeepSeek\GPUCache",
    "$env:APPDATA\DeepSeek\logs",
    "$env:APPDATA\DeepSeek\Crashpad",
    "$env:LOCALAPPDATA\DeepSeek\Cache",
    "$env:LOCALAPPDATA\DeepSeek\CachedData"
)
foreach ($c in $deepseekCaches) {
    if (Test-Path $c) { Remove-Item -Recurse -Force $c -ErrorAction SilentlyContinue }
}
```

#### macOS 路径
```
~/Library/Application Support/DeepSeek/
~/Library/Caches/com.deepseek.desktop/
```

---

### 3.10 Shell 配置注入问题

部分 AI 工具会在安装时往 shell 配置文件注入 PATH 行或 shell integration：
- Devin、CodeBuddy、Kiro、Kimi Code 等会修改 `~/.zshrc` / `~/.bashrc`
- 卸载后这些行变成死代码

#### 检测方法
```powershell
# macOS / Linux
grep -nE "codeium|codebuddy|kiro|kimi|lmstudio|\.local/bin" ~/.zshrc ~/.bashrc ~/.zprofile 2>/dev/null

# Windows PowerShell 配置文件
Select-String -Path $PROFILE -Pattern "codeium|codebuddy|kiro|kimi|lmstudio|\.local/bin"
```

#### macOS 死链接检测
```bash
# 检查 /usr/local/bin 中指向已删除 App 的命令链接
ls -l /usr/local/bin | grep "\.app/"
find /usr/local/bin -maxdepth 1 -type l ! -exec test -e {} \; -print
```

---

## 四、现成可用清理工具对比

### 4.1 Mole ⭐ 首推（开源、跨平台、专注 AI）

| 项目 | 详情 |
|------|------|
| **官网** | https://mole.fit |
| **GitHub** | https://github.com/tw93/Mole |
| **作者** | Tw93（Pake、Kami 等开源项目作者） |
| **平台** | macOS ✅ / Windows ✅ / Linux ✅ |
| **开源** | ✅ CLI 版完全开源 Apache-2.0（GUI 版闭源） |
| **定价** | **GUI App $19 买断（每平台 2 台设备）**；CLI 免费；扫描永远免费；每个功能限免费 2 次 |

#### 定价详情（2026-11 更新）
- **Mac GUI App**：$19 一次性 → 2 台 Mac，免费更新，14 天退款
- **Windows GUI App**：$19 一次性 → 2 台 Windows（与 Mac 版独立，不能通用）
- **CLI 版**：GitHub 开源免费，`brew install mole` 或 `scoop install mole`
- **免费额度**：扫描永久免费；清理/卸载/维护等操作限免费 2 次后需授权
- **优惠码**：MOLEAGAIN（2026 年底前老用户复购 $10）

#### 功能亮点
- **AI 专属清理页面**（v1.16.0 起）：自动扫描并分类 AI 工具数据
- **三级安全分级**：
  - 绿（默认勾选）：缓存、旧版本 → 安全清理
  - 黄（手动确认）：会话、worktrees → 不自动勾选
  - 灰（最危险）：长期未使用的工具卸载 + 残留
- **支持的 AI 工具列表**：Devin、OpenCode、Trae、Trae CN、TRAE SOLO CN、Kiro、Qoder、QoderWork、Qoder CN、Lingma、CodeBuddy CN、WorkBuddy、Doubao Work（桌面端）+ Amp、opencode、Kimi CLI/Kimi Code、Factory Droid、Copilot CLI、Gemini CLI、Qwen Code、iFlow、Claude Code、Codex、Grok、Cursor Agent、OpenClaw、Hermes、Pi（CLI）
- **SQLite VACUUM 压缩**：自动检测 opencode.db，超过 200MB 且 10%+ 空页时提示压缩
- **保留期过滤**：Codex / Claude Code 会话可按 15/30/90/120 天过滤
- **进程检测**：自动检测仍在运行的 CLI Agent，提示先关闭
- **Shell 配置清理**：检测 AI 工具注入的 PATH 行
- **死链接清理**：检测 /usr/local/bin 中指向已删 App 的命令

#### Mole 博客中的实测数据
- 13 个桌面 AI App 同时打开 → 23 GB 内存
- CodeBuddy CN 单独 41 个进程 → 4.49 GB 内存
- 6 个桌面工具用完后写入磁盘 → 5.2 GB 数据
- opencode.db 真实用户案例 → 62 GB

#### 安装使用（Windows）
```powershell
# 方式1：scoop
scoop install mole

# 方式2：直接下载 exe
# https://mole.fit 下载 Windows 版本
```

#### 优缺点分析

| ✅ 优点 | ❌ 局限 |
|---------|---------|
| 跨平台（Mac/Win/Linux） | **GUI 版收费 $19**（Mac/Win 各自独立） |
| **CLI 版开源免费** | 偏 CLI/TUI，GUI 相对朴素 |
| 专为 AI 工具设计，26+ 工具测试 | Windows 版较新，可能不如 Mac 版成熟 |
| 安全分级清晰，自动跳过登录态 | 国产 AI 工具覆盖还不全（MiniMax 未测） |
| 社区活跃（70k stars） | 免费额度只有 2 次操作 |
| 扫描永远免费 | Windows dotfolder 路径可能有差异 |

---

### 4.2 DevCleaner（macOS 专享，GUI 友好）

| 项目 | 详情 |
|------|------|
| **官网** | https://devcleaner.app |
| **平台** | macOS 14+（仅 Mac） |
| **定价** | 免费 |
| **类型** | 菜单栏 GUI App |

#### 支持的 AI 工具
Claude、Claude Code、ChatGPT、Cursor、Windsurf、Antigravity、Gemini CLI、Codex、OpenCode、Codebuff、Cline、Aider、Continue、Goose、Copilot CLI、Ollama、LM Studio

#### 功能特点
- 菜单栏常驻，一键扫描
- 安全分级：Cache = Safe（自动勾选）、Model weights = Warning（不勾选）
- 硬拒绝列表：凭据和登录态文件永远不会被误删
- 扫描速度快（~13MB 安装包）
- Developer ID 签名 + Apple Notarized

#### 局限
- **仅 macOS** — Windows 用户无法使用
- 国内 AI 工具覆盖较少（Trae、豆包、Kimi 等未包含）

---

### 4.3 LLM Cleaner（本地模型专家）

| 项目 | 详情 |
|------|------|
| **官网** | https://getllmcleaner.com |
| **平台** | macOS ✅ / Windows ✅ / Linux ✅ |
| **定价** | $19 一次性买断（2 台设备） |

#### 支持
Ollama、LM Studio、Jan、Hugging Face、ComfyUI、Whisper

#### 功能特点
- 专注本地模型文件管理（不是缓存清理）
- 自动发现所有已下载模型
- 标记重复/遗忘的模型
- 回收站恢复支持
- 跨盘移动（不用重下载）

---

### 4.4 AiCleanDisk Pro（Windows AI 清理）

| 项目 | 详情 |
|------|------|
| **官网** | https://www.aicleandisk.pro |
| **平台** | Windows 10/11（仅 Windows） |
| **定价** | 未标明（可能付费） |

#### 功能
- 基于 AI 的 Windows 磁盘清理
- 智能识别文件夹用途并提供说明
- 大文件 + 深层临时文件
- 宣称平均释放 30GB+ C 盘空间

#### 局限
- 不是 AI 工具专属清理，是通用磁盘清理
- 可能不够精准

---

### 4.5 Cacheless（macOS AI 辅助分析）

| 项目 | 详情 |
|------|------|
| **官网** | https://www.cacheless.app |
| **平台** | macOS 15+ |
| **定价** | 未标明 |

#### 特点
- AI 驱动的缓存清理
- 对不确定的文件，AI 只通过文件路径分析用途（不上传文件）
- 适合文件用途不清楚的场景

---

### 4.6 对比总结

| 工具 | 平台 | AI 专项 | 开源 | 定价 | 推荐场景 |
|------|------|---------|------|------|---------|
| **Mole GUI** | Mac/Win | ✅ 深度覆盖 | ❌ GUI 闭源 | **$19/平台** | 愿意付费要完整 AI 清理 |
| **Mole CLI** | Mac/Win/Linux | ✅ 同上 | ✅ 70k★ | **免费** | 用终端、不想花钱 |
| **DevCleaner** | Mac  only | ✅ 深度覆盖 | ❌ | **免费** | Mac 用户，偏好 GUI |
| **LLM Cleaner** | Mac/Win/Linux | 仅限模型 | ❌ | $19 | 本地模型管理 |
| **AiCleanDisk Pro** | Win  only | ❌ 通用 | ❌ | 付费 | Windows 通用清理 |
| **PowerShell 脚本** | Win   | 定制 | ✅ | **免费** | 自己动手、精确可控 |

---

## 五、Windows PowerShell 清理脚本（可直接运行）

> 以下脚本为手动清理参考，使用前请仔细阅读每一项

### 5.1 扫描脚本 — 查看所有 AI 工具磁盘占用
```powershell
# Save as: scan-ai-storage.ps1
Write-Host "=== AI 工具磁盘占用扫描 ===" -ForegroundColor Cyan

$aiDotFolders = @(
    '.claude', '.codex', '.cursor', '.grok', '.kiro', '.qoder', '.qodersec',
    '.codebuddy', '.workbuddy', '.lingma', '.kimi-code', '.kimi',
    '.gemini', '.qwen', '.iflow', '.factory', '.goose', '.trae-cn'
)

$localShareFolders = @('.local\share\opencode')
$cacheFolders = @('.cache\opencode', '.cache\huggingface')

$results = @()

foreach ($folder in $aiDotFolders) {
    $path = Join-Path $env:USERPROFILE $folder
    if (Test-Path $path) {
        $size = (Get-ChildItem $path -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        $results += [PSCustomObject]@{ Path = $folder; SizeMB = [math]::Round($size/1MB, 2); Type = 'dotfolder' }
    }
}

foreach ($folder in $localShareFolders) {
    $path = Join-Path $env:USERPROFILE $folder
    if (Test-Path $path) {
        $size = (Get-ChildItem $path -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        $results += [PSCustomObject]@{ Path = $folder; SizeMB = [math]::Round($size/1MB, 2); Type = 'data' }
    }
}

# VS Code 系编辑器
$editors = @('Cursor', 'Windsurf', 'Trae', 'Trae CN', 'Visual Studio Code')
foreach ($editor in $editors) {
    foreach ($scope in @('Roaming', 'Local')) {
        $base = if ($scope -eq 'Roaming') { $env:APPDATA } else { $env:LOCALAPPDATA }
        $path = Join-Path $base $editor
        if (Test-Path $path) {
            $size = (Get-ChildItem $path -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
            $results += [PSCustomObject]@{ Path = "$scope\$editor"; SizeMB = [math]::Round($size/1MB, 2); Type = 'editor' }
        }
    }
}

# 本地模型运行时
$modelRuntimes = @{
    '.ollama\models' = 'Ollama'
    '.lmstudio\models' = 'LM Studio'
    '.cache\huggingface\hub' = 'Hugging Face'
}

foreach ($folder in $modelRuntimes.Keys) {
    $path = Join-Path $env:USERPROFILE $folder
    if (Test-Path $path) {
        $size = (Get-ChildItem $path -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        $results += [PSCustomObject]@{ Path = $folder; SizeMB = [math]::Round($size/1MB, 2); Type = 'models' }
    }
}

$results | Sort-Object SizeMB -Descending | Format-Table -AutoSize

Write-Host "`n总计: $([math]::Round(($results | Measure-Object SizeMB -Sum).Sum / 1024, 2)) GB" -ForegroundColor Green
```

### 5.2 安全清理脚本 — 仅清理缓存
```powershell
# Save as: clean-ai-caches.ps1
# ⚠️ 仅清理可安全重建的缓存，不碰会话历史和登录态

$targets = @(
    # Cursor 缓存
    "$env:APPDATA\Cursor\Cache",
    "$env:APPDATA\Cursor\CachedData",
    "$env:APPDATA\Cursor\CachedExtensionVSIXs",
    "$env:APPDATA\Cursor\GPUCache",
    "$env:APPDATA\Cursor\Crashpad",
    "$env:APPDATA\Cursor\logs",
    "$env:LOCALAPPDATA\Cursor\Cache",
    "$env:LOCALAPPDATA\Cursor\CachedData",
    "$env:LOCALAPPDATA\Cursor\GPUCache",
    
    # Windsurf 缓存
    "$env:APPDATA\Windsurf\Cache",
    "$env:APPDATA\Windsurf\CachedData",
    "$env:APPDATA\Windsurf\CachedExtensionVSIXs",
    "$env:APPDATA\Windsurf\GPUCache",
    "$env:APPDATA\Windsurf\Crashpad",
    "$env:LOCALAPPDATA\Windsurf\Cache",
    "$env:LOCALAPPDATA\Windsurf\CachedData",
    
    # Trae 缓存
    "$env:APPDATA\Trae\Cache",
    "$env:APPDATA\Trae\CachedData",
    "$env:APPDATA\Trae\GPUCache",
    "$env:LOCALAPPDATA\Trae\Cache",
    "$env:LOCALAPPDATA\Trae\CachedData",
    
    # OpenCode 缓存
    "$env:USERPROFILE\.cache\opencode",
    
    # Claude Desktop 缓存
    "$env:APPDATA\Claude\Cache",
    "$env:APPDATA\Claude\Code Cache",
    "$env:APPDATA\Claude\GPUCache",
    "$env:APPDATA\Claude\Crashpad",
    "$env:LOCALAPPDATA\Claude\Cache",
    
    # 通用临时文件
    "$env:TEMP"
)

$freed = 0
foreach ($target in $targets) {
    if (Test-Path $target) {
        $size = (Get-ChildItem $target -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        try {
            Remove-Item -Recurse -Force $target -ErrorAction Stop
            $freed += $size
            Write-Host "✅ 清理: $target ($([math]::Round($size/1MB, 1)) MB)" -ForegroundColor Green
        } catch {
            Write-Host "⚠️  跳过（可能被占用）: $target" -ForegroundColor Yellow
        }
    }
}

Write-Host "`n🎉 总计释放: $([math]::Round($freed/1MB, 1)) MB ($([math]::Round($freed/1GB, 2)) GB)" -ForegroundColor Cyan
```

---

## 六、项目建议：是否值得做？

### 6.1 Mole 收费带来的变化（关键转折点）

**Mole GUI 版从免费变为 $19 买断**是一个重要的市场信号：AI 清理工具从"没人做"变成了"有人做并愿意收费"。这对你的项目影响如下：

| 变化 | 影响 |
|------|------|
| ✅ 验证了需求真实存在 | Mole 敢收费说明用户愿意为 AI 清理付钱 |
| ⚠️ 价格锚定 $19 | 你可以做免费开源版竞争 CLI，或做更值的 GUI 竞争付费版 |
| ⚠️ Windows 版独立收费 | Mac 用户有 DevCleaner 免费，Windows 用户几乎**没有真正免费的 GUI 选择** |
| ✅ CLI 仍然开源免费 | 基础清理功能（扫描+命令行）仍有免费方案，但 GUI 体验没有 |

### 6.2 现有工具 Windows 覆盖缺口分析

| 需求 | Mole CLI | Mole GUI | DevCleaner | 你可以做的 |
|------|----------|----------|------------|-----------|
| 图形化界面 | ❌ TUI | ✅ 有 | ❌ 无 Windows | **Windows 原生 GUI 是唯一空白** |
| 国产 AI 工具覆盖 | ⚠️ 部分 | ⚠️ 部分 | ❌ 无 | **Trae CN/豆包/Kimi 可做差异化** |
| 免费使用 | ✅ 完全免费 | ❌ $19 | N/A（无 Win） | **免费 GUI 是破局点** |
| 实时监控提醒 | ❌ | ✅ 菜单栏 | ❌ | 可加 |
| Shell 配置清理 | ✅ | ✅ | ❌ | 可加 |

**关键发现：Windows 上没有一个真正免费的 AI 专项清理 GUI！** Mole CLI 免费但无 GUI，Mole GUI 收费 $19，DevCleaner 根本没 Windows 版。

### 6.3 市场分析

| 维度 | 判断 | 说明 |
|------|------|------|
| **真实痛点** | ✅ 强烈 | 你自己机器上 5.3GB AI 占用，WorkBuddy 2GB 日志、Trae 2GB 缓存 |
| **付费验证** | ✅ 已验证 | Mole 敢收 $19，说明市场接受 AI 清理付费 |
| **免费缺口** | ✅ Windows GUI 空白 | Windows 用户想免费又想用 GUI？现在没有选择 |
| **差异化方向** | ✅ 有两个选择 | 见下方 |
| **技术门槛** | 中等偏低 | 路径硬编码 + PowerShell/CMD，可渐进式覆盖 |

### 6.4 推荐方向

#### 🥇 方向 A：免费开源 Windows 原生 GUI 清理器（最推荐）

**定位**：Mole 的免费 Windows GUI 替代品，VS Code 风格的现代化界面

**技术栈建议**：
- **Tauri + Rust** 或 **WPF/.NET 8**（Windows 原生性能好）
- 前端用 React/Vue，组件库用 Ant Design / Tailwind
- 核心扫描逻辑用 Rust/C#，可被 GUI 和 CLI 共同调用

**功能清单（MVP → 完整版）**：

| 优先级 | 功能 | 说明 |
|--------|------|------|
| P0 | AI 工具自动检测扫描 | 搜索 dotfolder + AppData + 注册表 |
| P0 | 磁盘占用可视化 | 按工具分组的条形图 + 子目录可展开 |
| P0 | 安全分级清理 | ✅安全 / ⚠️慎用 / ❌危险 三级，不同颜色 |
| P0 | 清理前预览 | 勾选每个目录/文件，显示将释放空间 |
| P1 | 国产 AI 工具优先 | Trae CN、豆包、Kimi、通义灵码、CodeBuddy、DeepSeek |
| P1 | Electron 缓存批量清理 | Cursor/Windsurf/VS Code/Trae 系一键清 |
| P1 | SQLite 数据库压缩 | opencode.db、state.vscdb 的 VACUUM |
| P2 | Shell 配置清理 | .zshrc/.bashrc/PowerShell profile 死代码检测 |
| P2 | 实时监控 | 磁盘低于阈值提醒、AI 工具异常膨胀提醒 |
| P2 | 跨盘移动模型 | Ollama/LM Studio 模型迁移到 D 盘 |
| P3 | CLI 模式 | 无界面环境也能用（和 Mole CLI 竞争） |

**为什么做这个**：
- Windows 上**没有一个免费的 AI 专项 GUI**，这是纯粹的空白
- 你的报告里 PowerShell 脚本已经可以跑，**GUI 只是给脚本加个好看的壳**
- 开源可以吸引社区贡献路径更新，降低维护成本
- 用户基数大：Trae CN、WorkBuddy、通义灵码都是中文用户高频工具

**MVP 开发时间预估**：
- 第 1-2 周：AI 工具路径数据库 + 扫描引擎（直接复用报告里的 PowerShell 逻辑）
- 第 3-4 周：GUI 框架 + 可视化展示 + 清理交互
- 第 5-6 周：测试 + 打包发布（GitHub Releases）

#### 🥈 方向 B：继续完善现有 Mole 的 Windows CLI 体验

如果你更想做贡献者而不是独立项目：
- Mole CLI 是开源的，70k stars，社区大
- 贡献 Windows 路径映射、国产 AI 工具支持、中文翻译
- 好处是直接站在巨人肩膀上，坏处是你的代码会进入一个收费产品（GUI 版闭源）

#### 🥉 方向 C：不做工具，做维护者

如果你不想写代码：
- 维护一份 Windows 下各 AI 工具的清理路径清单（就是这份报告）
- 做成 PowerShell 模块：`Install-Module SpaceKeeper; Invoke-AI-Clean -Scan`
- 用户自己执行，你负责跟进各 AI 工具版本更新

### 6.5 不建议做的情况

| 场景 | 原因 |
|------|------|
| 想做收费 GUI 卖钱 | Mole $19 已经定价，你很难卖更贵；免费开源可能更好 |
| 没有时间持续维护 | AI 工具路径随版本变（比如 OpenCode 重命名、Trae 改目录），需要每月跟进 |
| 想从零做全平台 | Mac 有 DevCleaner + Mole，Linux 用户少，Windows 单独做 ROI 最高 |

### 6.6 最终建议：**做！但用最轻量的方式启动**

> **先用报告里 8.5 的 PowerShell 脚本跑一遍**，看看你的机器能释放多少空间（预估 ~1.1 GB）。如果觉得这个事有价值，然后：

> 1. **第一阶段**：把这份报告里的清理路径整理成一个可安装的 PowerShell 模块 `SpaceKeeper`，纯命令行，GitHub 开源，收 issue 补路径
> 2. **第二阶段**：如果模块有人用、有反馈，再加 GUI（Tauri 是最轻量的选择）
> 3. **第三阶段**：如果 GUI 版也火了，再考虑 Mac 版

> 这样做的好处是：**先验证需求，再投入更多**。如果 PowerShell 模块发布 2 周没人 star，你损失的只是几天时间；如果有很多人要 GUI，那就是真实需求。

**现在立即可做**：
```powershell
# 1. 先跑扫描脚本看自己机器的情况（报告第五章 5.1）
# 2. 跑 8.5 的一键清理脚本（关闭 AI 程序后执行）
# 3. 感受一下"清理 AI 垃圾"的真实体验
# 4. 再决定要不要做项目
```

---

## 七、参考资料

| 来源 | 链接 | 价值 |
|------|------|------|
| Mole 官网 | https://mole.fit | 首选工具 |
| Mole GitHub | https://github.com/tw93/Mole | 开源代码可参考 |
| Mole 博客（AI 测试报告） | https://mole.fit/blog/testing-ai-tools-for-mole | **13+13 个工具的详细测试数据** |
| DevCleaner AI 指南 | https://devcleaner.app/guides/ai-coding-tools-disk-space | 各工具磁盘占用图谱 |
| DevCleaner 下载 | https://devcleaner.app | Mac 备选 |
| LLM Cleaner | https://getllmcleaner.com | 本地模型专项 |
| Cursor 社区清理讨论 | https://forum.cursor.com/t/request-id-76b7b9eb-fe6f-4e38-a8e6-97329c3c7391/147880/14 | 真实用户案例 |
| Cursor 231GB 案例 | https://forum.cursor.com/t/cursor-is-using-231-gb-on-my-mac-i-guess-ive-been-building-an-operating-system-without-knowing-it/165602 | 极端案例参考 |
| Trae 社区清理指南 | https://forum.trae.cn/t/topic/173563 | Trae CN 专项 |
| CodeBuddy 清理命令 | https://www.codebuddy.ai/docs/zh/cli/settings | 官方 `codebuddy cleanup` |
| OpenCode 故障排除 | https://opencode.ai/docs/zh-cn/troubleshooting/ | 官方清理方法 |
| AiCleanDisk Pro | https://www.aicleandisk.pro | Windows 通用清理 |
| SQLite VACUUM 文档 | https://sqlite.org/lang_vacuum.html | opencode.db 压缩原理 |

---

## 八、你的机器（扫描时间 2026-11-26）实际 AI 磁盘占用

### 8.1 总览

| 排名 | 工具 | 路径 | 大小 |
|------|------|------|------|
| 🥇 | **WorkBuddy** | `~/.workbuddy` | **2055 MB (~2 GB)** |
| 🥈 | **Trae CN** | `~/.trae-cn` + `%APPDATA%\Trae CN` | **~2004 MB (~2 GB)** |
| 🥉 | **通义灵码 Lingma** | `~/.lingma` | **866 MB** |
| 4 | VS Code | `%APPDATA%\Code` | 501 MB |
| 5 | OpenCode | `~/.local/share/opencode` + `~/.cache/opencode` | 17 MB |
| — | Claude Code | `~/.claude` | 0.2 MB（几乎空） |
| — | Ollama | `~/.ollama\models` | 0 MB（未下载模型） |

**AI 工具总计占用：~5.3 GB**

---

### 8.2 WorkBuddy 深度分析（2055 MB）

| 子目录 | 大小 | 内容 | 可清理？ |
|--------|------|------|---------|
| binaries | 619 MB | 内嵌运行时二进制（.exe 为主） | ⚠️ 核心运行时 |
| app | 327 MB | 应用自身文件 | ❌ 不能删 |
| **logs** | **270 MB** | 日志文件（最大单文件 43MB） | ✅ **安全清理** |
| plugins | 258 MB | 插件 | ⚠️ 清理不用的 |
| **traces** | **134 MB** | AI 执行追踪（417 个文件） | ✅ **安全清理** |
| connectors-marketplace-sources | 111 MB | 连接器市场源码 | ⚠️ 缓存可重建 |
| projects | 92 MB | 项目数据 | ❌ 不要删 |
| cache | 32 MB | 缓存 | ✅ 安全清理 |
| 其他 | ~213 MB | skills, file-tree-manifests 等 | 多数可重建 |

#### WorkBuddy 日志明细（最大的几个）：
- `logs\2026-11-25\...\chat.log` — 43 MB
- `logs\network-failover.old.jsonl` — 38 MB
- `logs\2026-11-24\...\chat.log` — 35 MB
- `logs\renderer.old.log` — 20 MB

#### WorkBuddy 立即可清理（预估 ~436 MB）：
```powershell
# 清理前请先完全关闭 WorkBuddy
$wb = "$env:USERPROFILE\.workbuddy"

# ✅ 安全清理项（自动重建）
if (Test-Path "$wb\logs") { Write-Host "清理 logs..."; Remove-Item -Recurse -Force "$wb\logs" }
if (Test-Path "$wb\traces") { Write-Host "清理 traces..."; Remove-Item -Recurse -Force "$wb\traces" }
if (Test-Path "$wb\cache") { Write-Host "清理 cache..."; Remove-Item -Recurse -Force "$wb\cache" }
```

---

### 8.3 Trae CN 深度分析（~2004 MB）

#### DotFolder：`~/.trae-cn`（487 MB）
| 子目录 | 大小 | 内容 | 可清理？ |
|--------|------|------|---------|
| extensions | 219 MB | 已安装扩展 | ⚠️ 扩展本体 |
| builtin | 130 MB | 内置功能模块 | ❌ 不能删 |
| plugins | 74 MB | 插件 | ⚠️ 清理不用的 |
| trae-browser-screenshots | 43 MB | 浏览器截图缓存 | ✅ 可清理 |

#### AppData：`%APPDATA%\Trae CN`（1517 MB）
| 子目录 | 大小 | 内容 | 可清理？ |
|--------|------|------|---------|
| **ModularData** | **715 MB** | AI Agent 数据（含会话历史） | ⚠️ 里面的 ai-agent/snapshot 可清 |
| **CachedData** | **481 MB** | Electron 扩展宿主缓存 | ✅ **安全清理** |
| **Cache** | **92 MB** | Electron 渲染缓存 | ✅ **安全清理** |
| Partitions | 80 MB | 数据分片 | ⚠️ 可能含会话 |
| User | 75 MB | 用户设置 | ❌ 不要删 |
| **logs** | **56 MB** | 日志 | ✅ **安全清理** |
| DawnWebGPUCache | 6 MB | WebGPU 缓存 | ✅ 安全清理 |
| GPUCache | 6 MB | GPU 缓存 | ✅ 安全清理 |

#### Trae CN 的 ModularData 内部：
```
ai-agent — 715 MB （这里面是 AI 会话历史和快照）
```
> Trae 社区反馈 `ai-agent\snapshot` 是占用最大的部分。

#### Trae CN 立即可清理（预估 ~641 MB）：
```powershell
# 清理前请先完全关闭 Trae CN
$tcRoaming = "$env:APPDATA\Trae CN"
$tcLocal = "$env:LOCALAPPDATA\Trae CN"
$tcHome = "$env:USERPROFILE\.trae-cn"

# ✅ Electron 标准缓存（AppData）
$traeCaches = @(
    "$tcRoaming\CachedData",
    "$tcRoaming\Cache",
    "$tcRoaming\logs",
    "$tcRoaming\GPUCache",
    "$tcRoaming\DawnWebGPUCache",
    "$tcRoaming\DawnGraphiteCache",
    "$tcLocal\Cache",
    "$tcLocal\CachedData",
    "$tcHome\trae-browser-screenshots"
)
foreach ($c in $traeCaches) {
    if (Test-Path $c) { Remove-Item -Recurse -Force $c -ErrorAction SilentlyContinue }
}

# ⚠️ 可选：清理 AI 快照（会丢失对话快照）
# Remove-Item -Recurse -Force "$tcRoaming\ModularData\ai-agent\snapshot"
```

#### 或者用 Trae 内置清理：
```
1. 打开命令面板（Ctrl+Shift+P）
2. 输入并执行：Trae: Clear Cache
```

---

### 8.4 通义灵码 Lingma 分析（866 MB）

| 子目录 | 大小 | 说明 |
|--------|------|------|
| **vscode** | **659 MB** | ⚠️ Lingma 内嵌的完整 VS Code 运行时 |
| extensions | 203 MB | 插件本体 |
| skills | 4 MB | 技能文件 |

**通义灵码没有可以安全清理的部分**——659MB 是它自带的 VS Code 运行时（主要是 .exe 二进制），203MB 是插件本体。这是软件本身的体积，不是缓存。如果卸载 Lingma，整个目录会被删除，回收 866MB。

---

### 8.5 立即可执行的一键清理脚本

> ⚠️ **使用前请完全关闭所有 AI 软件！** 先关闭 WorkBuddy、Trae CN 等所有 AI 应用。
> 脚本只清理 **可安全重建的缓存/日志/追踪数据**，不会删除会话历史、登录态或项目数据。

```powershell
# Save as: clean-this-machine-ai.ps1
# 针对这台机器定制的安全清理脚本
# 使用前：完全关闭 WorkBuddy、Trae CN、VS Code 等所有 AI 相关程序

Write-Host "=== AI 工具安全清理开始 ===" -ForegroundColor Cyan
Write-Host "只清理缓存/日志/追踪，不碰会话历史和登录态" -ForegroundColor Yellow
Write-Host ""

$freed = 0

# ===== WorkBuddy =====
$wb = "$env:USERPROFILE\.workbuddy"
$wbCaches = @(
    "$wb\logs",
    "$wb\traces",
    "$wb\cache"
)
foreach ($target in $wbCaches) {
    if (Test-Path $target) {
        $size = (Get-ChildItem $target -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        Remove-Item -Recurse -Force $target -ErrorAction Stop
        $freed += $size
        Write-Host "✅ WorkBuddy: $([System.IO.Path]::GetFileName($target)) ($([math]::Round($size/1MB, 1)) MB)" -ForegroundColor Green
    }
}

# ===== Trae CN =====
$tcRoaming = "$env:APPDATA\Trae CN"
$tcLocal = "$env:LOCALAPPDATA\Trae CN"
$tcHome = "$env:USERPROFILE\.trae-cn"
$traeCaches = @(
    "$tcRoaming\CachedData",
    "$tcRoaming\Cache",
    "$tcRoaming\logs",
    "$tcRoaming\GPUCache",
    "$tcRoaming\DawnWebGPUCache",
    "$tcRoaming\DawnGraphiteCache",
    "$tcRoaming\Crashpad",
    "$tcLocal\Cache",
    "$tcLocal\CachedData",
    "$tcHome\trae-browser-screenshots"
)
foreach ($target in $traeCaches) {
    if (Test-Path $target) {
        $size = (Get-ChildItem $target -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        Remove-Item -Recurse -Force $target -ErrorAction SilentlyContinue
        $freed += $size
        Write-Host "✅ Trae CN: $([System.IO.Path]::GetFileName($target)) ($([math]::Round($size/1MB, 1)) MB)" -ForegroundColor Green
    }
}

# ===== OpenCode =====
$ocCaches = @(
    "$env:USERPROFILE\.cache\opencode"
)
foreach ($target in $ocCaches) {
    if (Test-Path $target) {
        $size = (Get-ChildItem $target -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        Remove-Item -Recurse -Force $target -ErrorAction SilentlyContinue
        $freed += $size
        Write-Host "✅ OpenCode: $([System.IO.Path]::GetFileName($target)) ($([math]::Round($size/1MB, 1)) MB)" -ForegroundColor Green
    }
}

Write-Host ""
Write-Host "🎉 总计释放: $([math]::Round($freed/1MB, 1)) MB ($([math]::Round($freed/1GB, 2)) GB)" -ForegroundColor Cyan
Write-Host ""
Write-Host "如果还想进一步释放空间，可以考虑：" -ForegroundColor Yellow
Write-Host "  • Trae CN: 删除 ModularData\ai-agent\snapshot（会丢失 AI 快照历史）"
Write-Host "  • WorkBuddy: 清理不用的 plugins 和 connectors-marketplace-sources"
Write-Host "  • 通义灵码: 如果不常用，卸载可回收完整 866 MB"
Write-Host "  • VS Code: 清理不用的扩展"
```

---

## 附录：核心数据汇总

### A. 各工具 dotfolder 索引表（Windows）

| 工具 | dotfolder | 典型大小 | 共享关系 |
|------|-----------|---------|---------|
| Claude Code | `~/.claude` | 1-10 GB | 独立 |
| Codex | `~/.codex` | 5-25 GB | 独立 |
| Cursor | `%APPDATA%\Cursor\globalStorage\state.vscdb` | 2-100 GB | VS Code 系 |
| OpenCode | `~/.local/share/opencode/opencode.db` | 1-62 GB | 独立 |
| Kimi Code | `~/.kimi-code` | 0.5-5 GB | 独立 |
| Trae CN / SOLO CN | `~/.trae-cn` | 2-20 GB | **共享** |
| Qoder / QoderWork | `~/.qoder` + `~/.qodersec` | 0.5-3 GB | **共享** |
| Kiro | `~/.kiro` | 0.5-3 GB | 独立 |
| CodeBuddy | `~/.codebuddy` | 0.5-3 GB | 独立 |
| Ollama 模型 | `~/.ollama/models` | 20-100+ GB | 独立 |
| LM Studio 模型 | `~/.lmstudio/models` | 10-50 GB | 独立 |
| Hugging Face | `~/.cache/huggingface/hub` | 10-100+ GB | 独立 |

### B. 清理安全速查表

| 清理类型 | 典型释放 | 安全等级 | 自动重建 |
|----------|---------|---------|---------|
| Electron 缓存（Cache/GPUCache） | 0.5-5 GB | ✅ 安全 | ✅ 是 |
| 扩展安装包 CachedExtensionVSIXs | 0.2-1 GB | ✅ 安全 | ✅ 是 |
| 崩溃日志 Crashpad/logs | 0.1-2 GB | ✅ 安全 | ✅ 是 |
| 代码索引 Index | 1-5 GB | ✅ 安全 | ✅ 是 |
| Shell 配置死代码 | 几 KB | ✅ 安全 | — |
| 旧版本程序 | 1-5 GB | ✅ 安全 | ✅ 是 |
| AI 会话历史 | 2-50 GB | ⚠️ 不可恢复 | ❌ |
| SQLite VACUUM 压缩 | 10-50% | ✅ 无损 | — |
| workspaceStorage | 1-10 GB | ⚠️ 重置 UI 状态 | ❌ |
| 本地模型权重 | 10-100+ GB | ⚠️ 不可恢复 | ❌ 需重下载 |
| 登录态 Cookies/LocalStorage | 几 KB | ❌ 会登出 | ✅ 重新登录 |

---

*文档生成时间：2026-11-26*
