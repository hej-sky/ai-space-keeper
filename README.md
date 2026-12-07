# AI SpaceKeeper · AI 空间管家

**简体中文** | [English](README_EN.md)

> 面向多平台（Windows 已发布，Linux/macOS 构建中）的 AI 应用数据空间管家：把 Cursor、Trae、WorkBuddy、通义灵码、Claude Code、Ollama 等持续收录的主流 AI 工具产生的缓存、日志、历史、会话数据**看得懂、评估得了、清得安全、挪得走**。

仓库内置两套实现：**轻量版**（PowerShell 5.1 + WinForms，绿色免安装，开箱即用）与 **桌面版**（Tauri 2，跨平台，开发中）。

---

## 它解决什么问题

AI 编程/对话工具会在 `%APPDATA%`、`%LOCALAPPDATA%`、用户目录下堆积大量数据，动辄几个 GB：

- 目录名是哈希（`workspaceStorage\<hash>`、`sessions`、`History`），不知道属于哪个项目、哪次会话；
- 删错丢的是工作区配置、聊天记录、插件数据；
- 不删，系统盘又满了；而 `AppData` 是受保护目录，直接剪切会让软件报错。

AI 空间管家做三件事：

1. **讲清楚每个目录是什么** —— 33 条目录语义规则 + 11 类文件类型识别 + 中文解释 + 「关联项目 / 原文件 / 会话」反显；
2. **给出四级风险** —— 可安全清理 / 建议确认 / 需要留意 / 请勿删除（危险项禁止勾选）；
3. **安全释放空间** —— 删除默认进回收站可还原；换盘时把目录搬到其他盘，原路径保留**目录联接**，软件零配置。

---

## 功能

- **扫描**：内置工具库自动检测（持续收录主流 AI 工具，支持远程更新）；全部扫描 / 单工具扫描；扫描中可停止
- **自定义目录**：任意文件夹纳入扫描、清理、转移管理（持久化）
- **智能评估**：路径语义 + 体积 + 修改时间 + 程序状态，综合给出四级风险
- **中文解释与关联**：识别缓存/会话/工作区/历史，反显关联项目、原文件、会话标题
- **安全清理**：默认移入回收站；二次确认；已转移的目录联接自动跳过
- **空间搬家**：`robocopy` 搬到其他盘 + 原位置建目录联接；支持只建链接、还原、失败自动回滚
- **规则与技能（两版）**：按工具体检常用规则文件（CLAUDE.md、`.cursor/rules`、`user_rules` 等）的本机配置状态，附技能推荐与官方文档入口；只读不写
- **AI 建议（两版）**：扫描完成后自动给出 3~5 条中文建议（可清理大项、可搬家项、注意事项），纯本地规则引擎
- **占用检测**（轻量版）：Restart Manager 定位占用进程，一键关闭后重试
- **操作记录**：扫描/清理/搬家写入 `operations.jsonl`，界面内可查
- **八套主题**：标准模式（星海 / 琥珀 / 极光 / 晴空）+ 护眼模式（墨夜 / 暖檀 / 苔青 / 素白），默认「星海」
- **轻量版（绿色免安装）**：单文件启动器 + 启动动画，双击即用

---

## 两套实现

| 对&nbsp;比&nbsp;项 | 轻量版（PowerShell） | 桌面版（Tauri 2） |
|---|---|---|
| 状态 | 已发布，v2.2.0 | 已发布，2.2.0 |
| 目录 | `app/` | `desktop/` |
| 运行 | 双击 `AI-SpaceKeeper.exe` | 已构建 exe：`desktop/app/src-tauri/target/release/ai-spacekeeper.exe` |
| 依赖 | Windows 自带 PowerShell 5.1 / .NET Framework 4.x | WebView2（Win10/11 自带）；开发需 Rust + MSVC |
| 界面 | WinForms 自绘深色界面 | HTML/CSS/TS + Tauri |
| 分发 | [dist/AI-SpaceKeeper-Green.zip](dist/AI-SpaceKeeper-Green.zip) | Gitee 发行版 `desktop-v2.2.0`（安装包不入库） |
| 功能 | 全量（含占用检测、检测更新、转移还原、规则与技能、扫描建议） | 全量（扫描/清理/设置/空间搬家/磁盘盘点/注册表残留/规则与技能、扫描建议） |

两版共享同一份工具库 [`app/Data/tools.json`](app/Data/tools.json)。

---

## 下载与运行

### 方式一：轻量版绿色包（推荐）

下载 [dist/AI-SpaceKeeper-Green.zip](dist/AI-SpaceKeeper-Green.zip)，解压到任意目录（例如 `D:\Tools\AI-SpaceKeeper`），双击 `AI-SpaceKeeper.exe`。

> 注意：exe 是启动器，必须与 `GUI/`、`Private/`、`Public/`、`SpaceKeeper.psd1` 保持同一目录结构，不能只下载 exe。

### 方式二：克隆源码运行轻量版

```powershell
git clone https://gitee.com/hejsky/ai-space-keeper.git
cd ai-space-keeper\app
.\启动AI空间管家.bat
```

### 方式三：运行桌面版

**直接运行已构建版本**（无需 Node/Rust）：

```text
desktop\app\src-tauri\target\release\ai-spacekeeper.exe
```

也可直接下载安装包（v2.2.0，Windows x64）：

https://gitee.com/hejsky/ai-space-keeper/releases/tag/desktop-v2.2.0

**从源码构建 / 开发预览**：

```powershell
cd desktop\app
npm install
npx tauri dev              # 开发模式，需要 Rust + MSVC
npx tauri build --no-bundle # 只生成上面的 release exe
```

只想调界面：`npm run dev`（浏览器打开，使用模拟数据，空间搬家不可用）。
构建环境细节见 [docs/桌面版开发指南.md](docs/桌面版开发指南.md) 第 8 节。

### 方式四：Linux 桌面版（x86_64）

已提供预览包，**系统要求：Ubuntu 24.04+ / Debian 12+**。deb 依赖 `libwebkit2gtk-4.1-0`，
该库从这两个版本起才由官方仓库提供；Ubuntu 22.04 及更早只有 `libwebkit2gtk-4.0-37`，无法安装。

- **deb 安装包**（约 5.4 MB）：https://gitee.com/hejsky/ai-space-keeper/raw/master/dist/linux/AI-SpaceKeeper-2.1.0-linux-amd64.deb
- **便携压缩包**（约 5.3 MB，解压即运行）：https://gitee.com/hejsky/ai-space-keeper/raw/master/dist/linux/AI-SpaceKeeper-2.1.0-linux-x86_64.tar.gz

```bash
# 安装 deb
sudo apt install ./AI-SpaceKeeper-2.1.0-linux-amd64.deb
ai-spacekeeper

# 或使用便携包
tar -xzf AI-SpaceKeeper-2.1.0-linux-x86_64.tar.gz
./ai-spacekeeper
```

Linux 使用 POSIX 符号链接，不需要 NTFS，也不需要管理员权限。构建与平台差异见
[docs/跨平台构建.md](docs/跨平台构建.md)。

### 方式五：自行打包轻量版绿色包

```powershell
powershell -ExecutionPolicy Bypass -File .\app\build-exe.ps1
```

依赖系统自带 .NET Framework 4.x 的 `csc.exe`，无需联网安装工具。

---

## 空间搬家（无损迁移大文件夹）

桌面版标题栏「⇄ 空间搬家」与轻量版「转移目录」做的是同一件事：把 `AppData\Roaming\Tencent` 这类大文件夹整体搬到其他盘，原位置留下目录联接，软件照常运行。

- **模式A**：自动搬移 + 建链接，实时百分比，失败自动搬回
- **模式B**：数据已手动搬走时，只补建链接
- **还原**：把数据搬回原位置，失败自动恢复联接
- **预检**：存在性、是否为链接、体积、卷格式（Windows 必须 NTFS；Linux/macOS 无限制）、可用空间、关键目录保护

完整步骤、原理与 FAQ 见 **[docs/使用指南.md](docs/使用指南.md)** 第四章。

---

## 系统要求

- 轻量版：Windows 10 / 11（x86 / x64 / AnyCPU）、PowerShell 5.1、.NET Framework 4.x（系统自带）
- 桌面版：Windows 10 / 11；Linux x86_64（Ubuntu 24.04+ / Debian 12+，需 WebKitGTK 4.1）；macOS（Intel / Apple Silicon）
- 桌面版开发：Node.js 20+、Rust 1.90+；Windows 另需 VS2022 C++ Build Tools + Windows SDK
- 空间搬家：Windows 要求源与目标卷均为 NTFS；Linux/macOS 使用符号链接，无 NTFS 限制

Linux / macOS 构建方式见 **[docs/跨平台构建.md](docs/跨平台构建.md)**。

---

## 安全机制

- 删除默认**移入回收站**，可从回收站还原
- 危险项（程序本体、运行库、模型文件等）**不可勾选**
- 清理前显示条目数、预计释放空间与风险提示
- 空间搬家采用「预检 → 搬移 → 校验源已清空 → 建联接」，失败自动搬回；还原失败自动恢复联接
- 关键目录保护：磁盘根目录、Windows 整树、用户目录/AppData 本体禁止整体搬家
- 清理时自动识别目录联接并跳过，避免误删新位置数据
- 所有动作写入操作日志

---

## 项目结构

```
ai-spaceKeeper/
├─ app/                              # 轻量版（PowerShell 5.1 + WinForms）
│  ├─ SpaceKeeper.psd1 / .psm1       # 模块入口
│  ├─ Private/Helpers.ps1            # 语义、风险、关联、回收站、目录联接
│  ├─ Public/Commands.ps1            # 扫描、清理、深度分析、转移
│  ├─ GUI/AI-SpaceKeeper-GUI.ps1     # WinForms 主界面
│  ├─ GUI/launcher/Launcher.cs       # 启动器（单实例 + Job Object + 启动动画）
│  ├─ Data/tools.json                # 内置工具库（两版共用，支持远程更新覆盖层）
│  ├─ build-exe.ps1                  # 打包脚本
│  └─ AI-SpaceKeeper.exe             # 已编译启动器
├─ desktop/                          # 桌面版（Tauri 2）
│  ├─ core/                          # Rust 扫描核心 spacekeeper-core
│  ├─ app/src-tauri/                 # Tauri 命令层 + transfer.rs（空间搬家）
│  ├─ app/src/                       # 前端（main/api/transfer/tree/types/mock）
│  └─ scan-probe/                    # 只读扫描探针 CLI
├─ design/                           # 主题原型与图标设计资产
├─ website/                          # 官网展示页（界面预览、图标与主题规范）
├─ dist/AI-SpaceKeeper-Green.zip     # 轻量版绿色包
├─ docs/                             # 文档（含调研报告与历史归档）
├─ AGENTS.md                         # AI / 开发者接手说明
└─ README.md
```

---

## 文档

- **[website/index.html](website/index.html)**：官网展示页——产品介绍、真实界面预览（可交互/hover/主题切换）、应用图标与主题规范，浏览器直接打开
- **[AGENTS.md](AGENTS.md)**：给 AI / 开发者的接手入口（目录地图、命令、约定、验证、坑）
- **[docs/使用指南.md](docs/使用指南.md)**：两版使用说明 + 空间搬家 + 清理 FAQ
- **[docs/项目说明.md](docs/项目说明.md)**：产品白皮书（意图、全景、架构、机制、主题、安全、发布、术语）
- **[docs/AI接手后的开发路线图.md](docs/AI接手后的开发路线图.md)**：接手校准、分阶段任务卡、验收标准、执行模板
- **[docs/桌面版开发指南.md](docs/桌面版开发指南.md)**：Tauri 版代码地图、命令/事件契约、构建调试、扩展方式
- **[docs/跨平台构建.md](docs/跨平台构建.md)**：Linux `.deb` 与 macOS `.dmg` 的依赖、构建、平台差异与限制
- **[docs/项目现状与待办.md](docs/项目现状与待办.md)**：维护档案（状态、问题档案、工程规范、验证、历史教训）
- [docs/调研报告.md](docs/调研报告.md)：AI 工具数据目录调研原始数据
- [docs/archive/](docs/archive/)：历史归档（竞品分析、早期对话记录），仅作回溯，不作为现状依据

---

## 免责声明

本工具只读取并清理 AI 工具自身生成的缓存/历史类数据，删除默认移入回收站。空间搬家涉及真实数据移动，操作前请退出相关程序并备份重要数据；因误删、文件占用或第三方程序行为导致的损失，作者不承担责任。
