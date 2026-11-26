# AI SpaceKeeper · AI 空间管家

> 面向 Windows 的 AI 工具磁盘空间管理工具：把 Cursor、Trae、WorkBuddy、通义灵码等 18 款 AI 工具产生的缓存、日志、历史、会话数据**看得懂、评估得了、清得安全、挪得走**。

纯 PowerShell 5.1 + WinForms 实现，自带深色界面，可打包为绿色版 exe，无需安装、无需联网。

---

## 它解决什么问题

AI 编程工具会在 `%APPDATA%`、`%LOCALAPPDATA%`、用户目录下堆积大量缓存、历史版本、会话快照和模型文件，动辄几个 GB。但直接按文件夹删很容易误删工作区、会话记录或插件配置。

AI 空间管家做三件事：

1. **讲清楚每个目录是什么**——中文解释 + 关联反显（属于哪个项目、哪次会话、哪个插件）；
2. **给出风险分级**——可安全清理 / 建议确认 / 需要留意 / 请勿删除；
3. **安全地释放空间**——移入回收站可还原；需要换盘时用「转移目录」把数据搬走并保留原路径联接。

## 功能

- **扫描**：自动发现 18 款 AI 工具的数据目录，递归到子目录/文件级别，显示体积与最后修改时间；支持「扫描全部」或只扫描单个工具（点左侧工具行的「扫描」）
- **智能评估**：按路径语义、体积、时间、程序是否运行综合给出 4 级风险，危险项禁止勾选删除
- **中文解释**：内置 40+ 条路径语义规则，识别 `workspaceStorage`、`History`、`sessions`、`globalStorage`、`blobs` 等目录用途
- **关联反显**：从 `workspace.json` / `entries.json` / 会话文件里读出对应的项目路径、原文件、会话标题
- **深度分析**：对任意目录/文件生成用途说明、体积构成与清理建议；支持预览
- **只看关联**：一键过滤出能识别出项目/会话关联的条目
- **安全清理**：默认移入回收站，可在回收站还原；已转移（目录联接）的路径自动跳过
- **转移目录**：把缓存或运行目录搬到其他磁盘/位置，自动检测环境变量与注册表关联，原路径建立目录联接，程序无需改配置
- **操作记录**：每次扫描、清理、转移都记录到 `logs/operations.jsonl`，界面内可查看
- **绿色免安装**：编译为单文件启动器 + 启动动画，双击即用

## 下载与运行

> 重要：`AI-SpaceKeeper.exe` 是启动器，必须与 `GUI/`、`Private/`、`Public/`、`SpaceKeeper.psd1` 等文件**保持在同一目录结构中**才能运行，不能只下载 exe。

### 方式一：下载绿色版压缩包（推荐）

下载 [dist/AI-SpaceKeeper-Green.zip](dist/AI-SpaceKeeper-Green.zip)，解压到任意目录（例如 `D:\Tools\AI-SpaceKeeper`），双击其中的 `AI-SpaceKeeper.exe` 即可。

### 方式二：克隆源码运行

```powershell
git clone https://gitee.com/hejsky/ai-space-keeper.git
cd ai-space-keeper\app
.\启动AI空间管家.bat
```

或直接双击 `app\启动AI空间管家.bat`（优先使用 exe，没有 exe 时回退到 PowerShell）。

### 方式三：自行打包

修改代码后重新生成 exe：

```powershell
powershell -ExecutionPolicy Bypass -File .\app\build-exe.ps1
```

依赖系统自带 .NET Framework 4.x 的 `csc.exe`，无需联网安装任何工具。

## 系统要求

- Windows 10 / Windows 11（x86 / x64 / AnyCPU 均可）
- PowerShell 5.1（系统自带）
- .NET Framework 4.x（系统自带）
- 目录转移功能需要 NTFS 卷

## 安全机制

- 删除默认**移入回收站**，可从回收站还原
- 危险项（程序本体、运行库、模型文件等）**不可勾选**
- 清理前显示项目数、预计释放空间与风险提示
- 转移采用「复制校验 → 建立目录联接 → 失败回滚」，原路径始终可用
- 清理时自动识别已转移的目录联接并跳过，避免误删真实数据

## 项目结构

```
ai-spaceKeeper/
├─ app/
│  ├─ SpaceKeeper.psd1 / .psm1      # 模块入口
│  ├─ Private/Helpers.ps1          # 风险评估、路径解释、关联识别、回收站、目录转移
│  ├─ Public/Commands.ps1          # 扫描、清理、深度分析等对外命令
│  ├─ GUI/AI-SpaceKeeper-GUI.ps1   # WinForms 深色界面
│  ├─ GUI/launcher/Launcher.cs     # 绿色版启动器 + 启动动画
│  ├─ build-exe.ps1                # 打包脚本
│  ├─ AI-SpaceKeeper.exe           # 绿色版启动器（已编译）
│  └─ 启动AI空间管家.bat
├─ dist/AI-SpaceKeeper-Green.zip   # 绿色版完整包
├─ docs/开发与使用说明.md           # 开发思路、需求构想、使用说明与修改记录
├─ docs/项目开发对话记录.md         # 需求演进、技术决策与验证方法
└─ AI软件磁盘清理调研报告.md
```

## 文档

- [开发与使用说明](docs/开发与使用说明.md)：应用说明、需求构想、开发思路、目录转移设计、使用步骤、开发修改记录
- [项目开发对话记录](docs/项目开发对话记录.md)：需求演进时间线、技术决策与踩坑、验证方法、已知限制
- [AI 软件磁盘清理调研报告](AI软件磁盘清理调研报告.md)：各 AI 工具数据目录的调研结果

## 免责声明

本工具只读取并清理 AI 工具自身生成的缓存/历史类数据，默认移入回收站。清理前请确认对应程序已退出；因误删或第三方程序行为导致的损失，作者不承担责任。重要数据请先自行备份。
