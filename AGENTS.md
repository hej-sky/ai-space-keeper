# AGENTS.md · 给接手这个仓库的 AI / 开发者的说明书

> 这份文件是**给 AI 编码助手看的入口文档**，目标：只读这一个文件，就能知道项目是什么、东西在哪、怎么跑、怎么改、怎么验证、哪些坑不能踩。
> 人类用户请看 [README.md](README.md)；完整产品与机制说明见 [docs/项目说明.md](docs/项目说明.md)。

---

## 1. 项目一句话

**AI SpaceKeeper（AI 空间管家）**：面向多平台（Windows 已发布，Linux/macOS 构建中）的 AI 应用数据空间管家。把 Cursor / Trae / WorkBuddy / 通义灵码 / Claude Code / Ollama 等 AI 工具产生的缓存、日志、历史、会话数据**看得懂、评估得了、清得安全、挪得走**。

仓库：<https://gitee.com/hejsky/ai-space-keeper>（主分支 `master`）

---

## 2. 仓库里有两套实现（先搞清楚这一点）

> **术语**：本文档（及全仓库文档）统一称 PowerShell 5.1 + WinForms 实现为「轻量版」（绿色免安装，仅 Windows），Tauri 2 + Rust 跨平台实现为「桌面版」。早期文档里出现的「绿色版 / 绿色包」「旧版 / 新版」即分别对应这两者。

<<<<<<< Updated upstream
| 对&nbsp;比&nbsp;项 | 轻量版（稳定、已发布） | 桌面版（Tauri 2，已发布） |
|---|---|---|
| 目录 | `app/` | `desktop/` |
| 版本 | `2.2.0`（`app/version.json`、`app/SpaceKeeper.psd1`） | `2.2.0`（`desktop/app/package.json`、`src-tauri/tauri.conf.json`、`src-tauri/Cargo.toml`） |
| 技术栈 | PowerShell 5.1 + WinForms + C# 启动器 | Tauri 2 + Rust（`spacekeeper-core`）+ 原生 TS/Vite |
| 入口 | `app/AI-SpaceKeeper.exe`（由 `app/build-exe.ps1` 生成）或 `app/启动AI空间管家.bat` | `desktop/app`（`npx tauri dev` / `npx tauri build`） |
| 界面 | WinForms 自绘树（`app/GUI/AI-SpaceKeeper-GUI.ps1`，单文件） | HTML/CSS/TS（`desktop/app/index.html` + `src/`） |
| 分发 | `dist/AI-SpaceKeeper-Green.zip`（**故意入库**，是下载产物） | 安装包挂 Gitee 发行版 `desktop-v2.2.0`（不入库，重打流程见 docs/跨平台构建.md） |
| 状态 | 功能完整，可用 | 扫描/清理/设置/空间搬家/磁盘盘点/检测更新/规则与技能可用；安装包已随 2.2.0 发布 |
=======
| 对&nbsp;比&nbsp;项 | 轻量版（稳定、已发布） | 桌面版（Tauri 2） |
|---|---|---|
| 目录 | `app/` | `desktop/` |
| 版本 | `2.2.0`（`app/version.json`、`app/SpaceKeeper.psd1`） | `2.2.0`（`desktop/app/package.json`、`tauri.conf.json`、`Cargo.toml`） |
| 技术栈 | PowerShell 5.1 + WinForms + C# 启动器 | Tauri 2 + Rust（`spacekeeper-core`）+ 原生 TS/Vite |
| 入口 | `app/AI-SpaceKeeper.exe`（由 `app/build-exe.ps1` 生成）或 `app/启动AI空间管家.bat` | `desktop/app`（`npx tauri dev` / `npx tauri build`） |
| 界面 | WinForms 自绘树（`app/GUI/AI-SpaceKeeper-GUI.ps1`，约 3200 行） | HTML/CSS/TS（`desktop/app/index.html` + `src/`） |
| 分发 | `dist/AI-SpaceKeeper-Green.zip`（**故意入库**，是下载产物） | 安装包挂 Gitee 发行版（不入库，重打流程见 docs/跨平台构建.md） |
| 状态 | 功能完整，可用 | 扫描/清理/设置/自定义目录/空间搬家/磁盘盘点/联接体检/注册表受限清理/检测更新可用；NSIS + MSI 双安装包随 2.2.0 发布（MSVC / GNU 双构建路线） |
>>>>>>> Stashed changes

**两套实现共享同一份工具库**：`app/Data/tools.json`。桌面版的 Rust 后端在编译期用
`include_str!("../../../../app/Data/tools.json")` 把它嵌进二进制（见
[desktop/app/src-tauri/src/lib.rs](desktop/app/src-tauri/src/lib.rs)）。**改工具库只需改这一个 JSON，但改完必须重新编译桌面版。**

两套实现的关系是「同一产品的两条技术路线」，不是主从关系。修 bug 前先确认用户说的是哪一版。

---

## 3. 目录地图

```
ai-spaceKeeper/
├─ app/                              # 轻量版（PowerShell 5.1 + WinForms）
│  ├─ SpaceKeeper.psd1 / .psm1       # 模块清单与入口（FunctionsToExport 需同步新增命令）
│  ├─ Private/
│  │  └─ Helpers.ps1                 # 工具库加载与合并、路径语义、关联识别、风险评估、回收站、目录联接
│  ├─ Public/Commands.ps1            # 对外命令：扫描/清理/深度分析/转移方案/工具库更新/常用 Skill 推荐
│  ├─ GUI/
│  │  ├─ AI-SpaceKeeper-GUI.ps1      # 主界面（WinForms，单文件）
│  │  └─ launcher/Launcher.cs        # C# 启动器（单实例 + Job Object + 启动动画）
│  ├─ Data/tools.json                # 内置工具库（两版共用；remote-tools.json 为运行时覆盖层）
│  ├─ version.json                   # 更新检查用的版本/下载地址
│  ├─ build-exe.ps1                  # 用系统 csc 编译启动器
│  ├─ AI-SpaceKeeper.exe             # 已编译启动器（入库）
│  └─ 启动AI空间管家.bat
├─ desktop/                          # 桌面版（Tauri 2）
│  ├─ core/                          # Rust 扫描核心 crate：spacekeeper-core
│  │  └─ src/lib.rs                  # 数据模型、路径解析、体积统计、风险评估、关联识别、扫描主流程
│  ├─ app/                           # Tauri 应用
│  │  ├─ src-tauri/src/single_instance.rs  # 全局单实例（Win: CreateMutexW / Unix: sem_open）
│  │  ├─ src-tauri/src/lib.rs        # 命令层：工具库/扫描/清理/日志/设置/自定义目录/注册表
│  │  ├─ src-tauri/src/transfer.rs   # 空间搬家：预检、robocopy、目录联接、还原、单测
│  │  ├─ src-tauri/src/disk.rs       # 只读磁盘盘点（Windows PowerShell / Linux lsblk），单测
│  │  ├─ src-tauri/src/links.rs      # 空间搬家联接体检：从操作日志还原联接并判定状态，单测
│  │  ├─ src-tauri/src/registry.rs   # 注册表受限清理（仅 Uninstall 三根键，备份整键删除），单测
│  │  ├─ src-tauri/src/rules.rs      # 规则层：风险评估、路径语义、关联识别
│  │  ├─ src-tauri/src/tool_db.rs    # 工具库加载与远端更新（两版通用逻辑的 Rust 实现）
│  │  ├─ src-tauri/src/update.rs     # 检测更新：拉取 app/version.json 并比对版本，单测
│  │  ├─ src-tauri/src/main.rs       # 调用 ai_spacekeeper_lib::run()
│  │  ├─ index.html                  # 界面骨架（标题栏/侧栏/表格/详情/各对话框）
│  │  └─ src/
│  │     ├─ main.ts                  # UI 状态、渲染、交互（主题/扫描/清理/设置）
│  │     ├─ api.ts                   # Tauri invoke/事件桥接；浏览器下走 mock
│  │     ├─ transfer.ts              # 空间搬家三个标签页的交互与预检
│  │     ├─ tree.ts                  # 树形分组、勾选级联、统计
│  │     ├─ types.ts                 # 与 Rust serde 模型对应的 TS 类型
│  │     ├─ mock.ts                  # 浏览器调试用模拟数据
│  │     └─ styles/tokens.css|app.css# 主题变量与界面样式
│  └─ scan-probe/                    # 只读 CLI：输出扫描 JSON，用于和轻量版逐字段比对
├─ design/                           # 图标与主题设计资产（原预览页已并入 website/，不参与构建）
├─ dist/AI-SpaceKeeper-Green.zip     # 轻量版绿色包（下载产物，故意入库）
├─ docs/                             # 文档集合，见第 9 节
│  ├─ 调研报告.md                     # AI 工具数据目录调研原始数据
│  └─ archive/                        # 历史归档（竞品分析、早期对话），不作为现状依据
├─ AGENTS.md                         # 本文件
└─ README.md
```

---

## 4. 运行、构建、测试（命令都验证过）

### 4.1 轻量版（PowerShell）

```powershell
# 直接运行（无需打包）
.\app\启动AI空间管家.bat

# 仅验证模块
Import-Module .\app\SpaceKeeper.psd1 -Force -DisableNameChecking
(Get-Command -Module SpaceKeeper).Name

# 重新编译轻量版启动器
powershell -ExecutionPolicy Bypass -File .\app\build-exe.ps1
```

无单元测试框架。验证靠：PowerShell 语法解析 0 错误 + 编译成功 + GUI 截图/进程/日志（见
[docs/项目现状与待办.md](docs/项目现状与待办.md) 第 7 节）。

### 4.2 桌面版（Tauri 2）

```powershell
cd desktop\app
npm install
npm run build        # tsc --noEmit && vite build（前端类型检查 + 打包）
npm run dev          # 纯浏览器预览，走 mock 数据，不需要 Rust
# MSVC 路线（官方推荐，需 VS BuildTools）
npx tauri dev        # 真正的桌面应用
npx tauri build      # 生成 exe / NSIS / MSI

# GNU 路线（无 VS 也能构建，已验证通过）
# 见 docs/跨平台构建.md 第 4.2 节完整脚本
```

```powershell
<<<<<<< Updated upstream
# Rust 单元测试（core 25 个扫描核心测试 / src-tauri 41 个空间搬家测试，Windows 实测 2026-12）
cd desktop\core;        cargo test
cd desktop\app\src-tauri; cargo test
=======
# Rust 单元测试
cd desktop\core;        cargo test    # 25 个测试（扫描核心 + 规则层）
cd desktop\app\src-tauri; cargo test  # 41 个测试（transfer / registry / links / disk / update 等）
>>>>>>> Stashed changes
cd desktop\scan-probe;  cargo run -- --tool workbuddy --pretty
```

### 4.3 本机环境坑（Windows，务必先看）

1. **`cargo` 可能不在 PATH**：直接用 `%USERPROFILE%\.cargo\bin\cargo.exe`，或先把
   `%USERPROFILE%\.cargo\bin` 加进 PATH。
2. **MSVC 链接器需要环境变量**（路线 A）：只装了 VS2022 BuildTools 时，`cargo` 找不到 `link.exe`。
   先在当前 shell 执行 `vcvars64.bat`（VS 安装目录下 `VC\Auxiliary\Build\vcvars64.bat`），
   或手动设置 `PATH` / `INCLUDE` / `LIB`。已验证组合：VS2022 BuildTools 14.44.35207 +
   Windows SDK 10.0.26100.0。
3. **GNU / MinGW 路线**（路线 B，无 VS 也能构建）：只需要把 `D:\tools\w64devkit\bin` 加进 PATH（**不要**加 Rust toolchain 自带的 self-contained 目录，dlltool.exe 缺 MSYS 运行时单独用会失败），并设 `RUSTFLAGS="-C link-self-contained=yes -C link-arg=-static-libgcc"`。**打包和测试前必须临时把 Cargo.toml 的 crate-type 从 `["staticlib", "cdylib", "rlib"]` 改成 `["rlib"]`**（GNU ld 65535 符号上限，cdylib 下 10 万+ 符号超限），完成后还原。完整脚本和 4 个坑见 [docs/跨平台构建.md](docs/跨平台构建.md) 第 4.2 节。
4. **WiX / NSIS 下载超时**：bundler 拉 GitHub 网络抖动时，手动下载 zip 解压到 bundler 缓存目录：NSIS 放 `%LOCALAPPDATA%\tauri\NSIS\`（`makensis.exe` 在根）；WiX 放 `%LOCALAPPDATA%\tauri\WixTools314\`（bundler 用带版本号的目录名，不是 `WiX`）。再重跑 `npx tauri build` 会跳过下载。
5. **`npx tauri dev` 需要 cargo 在 PATH 里**，否则报 cargo not found。
6. Vite 固定端口 `5183`（见 `tauri.conf.json` 的 `devUrl`）；端口被占用时先结束旧进程。
7. 本仓库的自动化 Shell 环境不支持 `cmd /c`；需要命令行时用 PowerShell 语法。
8. **不要修改** `dist/AI-SpaceKeeper-Green.zip` 之外的发布产物；轻量版绿色包更新流程见
   [docs/项目说明.md](docs/项目说明.md) 第 8 节。
9. 本地日志/设置/编译产物已被 `.gitignore` 排除：`app/logs/`、`app/GUI/*.log`、
   `desktop/**/target/`、`desktop/app/node_modules/`、`desktop/app/dist/`、`app/Data/settings.json`。

---

## 5. 代码约定（改之前必须遵守）

### 5.1 轻量版 PowerShell

1. 所有 `.ps1/.psm1/.psd1` **必须 UTF-8 with BOM**（PS 5.1 读无 BOM 的 UTF-8 会乱码/解析错）。
2. 按钮只能通过 `New-Btn` 创建，`kind` 只能是 `primary / danger / ghost`；`Tag` 记录语义，
   主题切换依赖它，不要覆盖。
3. 颜色一律取 `$T.*`，禁止硬编码 RGB；新增语义色要同时加到 8 套 `ThemeDefs`。
4. 新增控件必须能被 `Apply-Theme` 覆盖（放在 `$form` 控件树内，或在 `Remap-Control` 显式处理）。
5. 耗时操作必须走 `Start-BgTask`（后台 Runspace），禁止在 UI 事件里同步 IO。
6. 删除只能走回收站 API；遍历目录前先判断 `ReparsePoint`（目录联接）。
7. 构造函数用 `[Type]::new(...)`，不要 `New-Object Type($a + $b, ...)`（逗号优先级会导致
   `op_Addition` 崩溃）。
8. 新增模块命令要同步导出到 `SpaceKeeper.psd1` 的 `FunctionsToExport`。

### 5.2 桌面版 Rust / TypeScript

1. **校验放后端**：路径合法性、NTFS、空间、关键目录保护都在 Rust 里做，前端只展示预检结果。
2. 命令返回 `Result<T, String>`，错误信息必须是**能直接给用户看的中文**。
3. 与前端交换的结构体统一 `#[serde(rename_all = "camelCase")]`；新增字段时同步
   `desktop/app/src/types.ts`。
4. 耗时命令用 `tauri::async_runtime::spawn_blocking`，避免卡 UI；进度用 `app.emit(...)` 事件。
5. 前端不引入框架，保持 `main.ts` 的「状态对象 → 渲染函数 → 事件处理」结构；
   新的后端调用统一加到 `api.ts`，浏览器分支要有 mock 或明确报错。
6. 颜色只用 `styles/tokens.css` 里的 CSS 变量（`var(--...)`）；新增主题必须同时改
   `tokens.css` 的 `[data-theme="..."]` 块和 `main.ts` 的 `THEMES` 数组。
7. 空间搬家相关代码改动后，**必须跑 `cargo test`**（会真实搬移临时目录，不要跳过）。

---

## 6. 核心机制速查（详细版见 docs/项目说明.md）

- **工具库驱动**：`app/Data/tools.json` 声明工具、安装检测、路径定义、风险、说明；
  运行时会额外自动发现 `workspaceStorage / globalStorage / History / sessions / conversations /
  chats / tasks / projects / workspaces` 等语义目录。
  **加载顺序（两版一致）：内置 → 远端覆盖层（`remote-tools.json`，按 id 替换，由
  「检查工具库更新」从 Gitee master 拉取写入）→ 用户自定义（`custom-tools.json`，
  优先级最高）**；工具数量随时可增长，文档一律写「持续收录」不写死数字。
- **规则与技能数据**：`tools.json` 可选字段 `rulesFiles` / `skillTips` / `relatedLinks` 与顶层
  `commonSkills`，两版共用，随远端覆盖层下发；轻量版对外命令为 `Get-AICommonSkills`。
- **更新源主备**：工具库与版本清单优先走 `https://update.spacekeeper.cn`，失败后回退 Gitee raw。
- **四级风险**：`safe`（可安全清理）/ `safe-but-check`（建议确认）/ `warning`（需要留意）/
  `danger`（请勿删除，复选框禁用）。另有 `unknown`（待确认，仅用于容器类）。
- **路径语义 + 关联反显**：33 条目录语义规则（另含文件类型识别与哈希目录推导）解释目录名；从 `workspace.json`、`entries.json`、
  会话元数据反显「关联项目 / 原文件 / 会话」。
- **安全清理**：默认移入回收站；清理前二次确认；检测目录联接并跳过。
- **空间搬家（核心差异功能）**：`robocopy /MOVE` 搬到其他盘 → 原位置建**目录联接**
  （`mklink /J`，普通权限）→ 软件无感知。失败自动搬回；支持只建链接（模式B）与还原。
- **全局单实例**：轻量版与桌面版共用同一命名互斥量 `Global\AI_SpaceKeeper_SingleInstance_v2`，
  全局同时只允许一个实例。**互斥由轻量版 C# Launcher（或桌面版 Rust）持锁负责；
  GUI.ps1 只做进程兜底并激活已有窗口，绝不能再自建同名 Mutex**——GUI 与 Launcher
  各自持锁会互相冲突，导致 GUI 永远被拦（已踩过的坑，详见 docs/本次修复总结.md）。
- **操作日志**：`operations.jsonl`（轻量版在 `app/logs/`，桌面版在应用数据目录 `logs/`）。
- **八套主题**：标准模式（星海/琥珀/极光/晴空）+ 护眼模式（墨夜/暖檀/苔青/素白），
  两版默认均为「星海」。

---

## 7. 当前状态与已知问题

**轻量版 v2.2.0**：功能完整可用。已知 P0 待办：工具栏窄宽裁切、停止按钮布局、
<<<<<<< Updated upstream
转移功能端到端回归、停止清理时的结果汇总（打包一致性已由
`tools/verify-release.ps1` 解决，详见
[docs/项目现状与待办.md](docs/项目现状与待办.md) 第 10 节）。

**桌面版 2.2.0**：扫描/清理/设置/自定义目录/空间搬家/磁盘盘点/联接体检/检测更新/规则与技能可用；`cargo test` Windows 实测 core 25/25 + src-tauri 41/41（1 ignored，2026-12-07）、`npm run build` 通过；
已有真实 GUI 搬家与还原实测记录。尚未完成：托盘/定时、部分轻量版功能对齐
（占用检测、深度分析详情、转移方案预判等，具体以实际代码为准）。
=======
转移功能端到端回归、停止清理时的结果汇总、打包版本号一致性（详见
[docs/项目现状与待办.md](docs/项目现状与待办.md) 第 10 节）。

**桌面版 v2.2.0**：扫描/清理/设置/自定义目录/空间搬家/磁盘盘点/联接体检/注册表受限清理/检测更新全部可用；
`cargo test` Windows GNU 41/41、core 25/25、Linux 通过；`npm run build` 通过；
已有真实 GUI 搬家与还原实测记录；NSIS + MSI 双安装包随 v2.2.0 发布。
尚未完成：托盘/定时、Linux 真实图形启动验证、部分轻量版功能对齐（占用检测、检测更新 UI、深度分析详情等）。
>>>>>>> Stashed changes

**平台限制**：轻量版仅 Windows；桌面版支持 Windows / Linux / macOS，后两者使用 POSIX 符号链接，
无 NTFS 限制，构建方式见 [docs/跨平台构建.md](docs/跨平台构建.md)。Windows 版无代码签名，
首次运行可能触发 SmartScreen。Windows 构建两条路线：MSVC（官方推荐）和 GNU / MinGW（无 VS 也能构建），
功能等价但 GNU 路线非官方支持，遇到 bundling 异常优先回 MSVC。

**接下来做什么**：按 [docs/AI接手后的开发路线图.md](docs/AI接手后的开发路线图.md) 执行——
先做 AI-00 建立基线，再从当前阶段的第一张未完成任务卡开始；不要跳过接手校准。

---

## 8. 验证要求（不要只说"应该好了"）

1. 改 PowerShell：语法解析 0 错误 → 构建 → 启动 → 看日志/截图。
2. 改前端：`npm run build`（含 `tsc --noEmit`）必须通过。
3. 改 Rust：`cargo test` 必须通过；涉及界面时再跑 `npx tauri dev` 实测。
4. 改空间搬家：至少验证「搬家 → 原路径可读 → 检测为联接 → 还原 → 数据完整」。
5. 涉及版本号、打包或发布产物：发布前跑
   `powershell -ExecutionPolicy Bypass -File .\tools\verify-release.ps1`（AI-02，
   只读校验版本一致性 / exe 与绿色包时效 / 包内文件哈希 / 下载链接映射），
   `[失败]` 项清零（或均有明确结论）后才发布。
6. 提交信息用 `fix: / feat: / docs: / chore:` + 中文摘要，写清「现象 → 根因 → 方案」。
   未经用户明确要求，不要 `git push`。

---

## 9. 文档索引

| 文档 | 内容 | 读者 |
|---|---|---|
| [README.md](README.md) | 门面：是什么、怎么下载/运行、功能表、文档导航 | 用户 / 访客 |
| [AGENTS.md](AGENTS.md) | 本文件：AI 接手入口、命令、约定、验证 | AI / 开发者 |
| [docs/项目说明.md](docs/项目说明.md) | 产品白皮书：意图、全景、架构、机制、主题、安全、发布、演进、术语 | 所有人 |
| [docs/AI接手后的开发路线图.md](docs/AI接手后的开发路线图.md) | 接手校准、分阶段任务卡、验收标准、执行模板、红线 | AI / 开发者 |
| [docs/桌面版开发指南.md](docs/桌面版开发指南.md) | Tauri 版代码地图、命令/事件、构建调试、扩展方式、坑 | 开发者 |
| [docs/跨平台构建.md](docs/跨平台构建.md) | Windows MSVC/GNU 双路线、Linux `.deb`、macOS `.dmg` 构建、依赖、平台差异 | 开发者 |
| [docs/项目现状与待办.md](docs/项目现状与待办.md) | 维护档案：状态、问题档案、工程规范、验证、历史教训 | 开发者 / 维护者 |
| [docs/使用指南.md](docs/使用指南.md) | 两版使用说明、空间搬家、清理 FAQ | 用户 / 支持 |
| [docs/调研报告.md](docs/调研报告.md) | AI 工具的数据目录调研原始数据 | 数据源 |
| [docs/archive/](docs/archive/) | 竞品分析、早期对话记录（历史归档，不作现状依据） | 回溯用 |

---

## 10. 快速判断「该改哪里」

| 需求 | 改哪里 |
|---|---|
| 新增/修正某款 AI 工具的路径 | `app/Data/tools.json`（必要时同步 `app/Private/ToolDatabase.ps1`），然后重编桌面版 |
| 定期核对工具库数据是否过时 | 按 `docs/项目说明.md` 8.4「工具库巡检流程」执行（信源在 relatedLinks 字段里） |
| 调整规则文件 / 技能推荐 / 常用 Skill 数据 | `app/Data/tools.json` 的 `rulesFiles` / `skillTips` / `relatedLinks` / `commonSkills`；轻量版读取见 `Helpers.ps1` 的 `Get-CommonSkills` |
| 调整风险判断规则 | 轻量版 `app/Private/Helpers.ps1`；桌面版 `desktop/core/src/lib.rs` 的 `rules()` / `assess()` |
| 调整路径中文解释 | 轻量版 `Get-PathDescription`；桌面版 `path_description()` |
| 调整关联反显 | 轻量版 `Get-PathAssociation`；桌面版 `path_association()` |
| 改界面/交互 | 轻量版 `app/GUI/AI-SpaceKeeper-GUI.ps1`；桌面版 `desktop/app/index.html` + `src/main.ts` + `styles/` |
| 改主题 | 轻量版 `$script:ThemeDefs` + `Apply-Theme`；桌面版 `styles/tokens.css` + `THEMES` |
| 改空间搬家逻辑 | `desktop/app/src-tauri/src/transfer.rs`（+ `src/transfer.ts` 交互） |
| 改轻量版转移目录 | `app/Private/Helpers.ps1` 的 `Move-ToLinkedLocation` / `New-DirectoryJunction` |
| 改发布流程 | `app/build-exe.ps1`、`app/version.json`、`dist/`、`scripts/publish-server.ps1`（自有服务器主备源，见 docs/项目说明.md 8.3；注意版本号一致性） |

---

## 11. 不要做的事

- 注册表**只允许受限清理**：仅限三个 `Uninstall` 根键（HKLM / HKLM\WOW6432Node / HKCU）下、能匹配 `tools.json` 工具名且该工具判定为未安装的残留项；删除前必须 `reg export` 备份、备份失败即跳过、只整键删除。禁止触碰 `HKEY_CLASSES_ROOT`、`Services`、`COM`、`Policies`、`Run`，禁止值级"无效项"扫描。
- 不要引入改盘符/盘符整理/挂载隐藏分区、驱动管理、全盘 MFT 快扫（与产品定位冲突）。
- 不要把删除改成永久删除（默认必须回收站；注册表属例外，必须备份）。
- 不要在前端伪造后端校验（安全校验必须在 Rust / PowerShell 层）。
- 不要提交 `app/logs/`、`app/Data/settings.json`、`node_modules/`、`target/`、截图等本地产物。
- 不要在未验证的情况下声称修复完成；不要未经要求提交/推送。
