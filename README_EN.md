# AI SpaceKeeper

[简体中文](README.md) | **English**

> A multi-platform (Windows released, Linux/macOS in progress) space keeper for AI application data: it makes the cache, logs, history and session data produced by mainstream, continuously expanding AI tools such as Cursor, Trae, WorkBuddy, Lingma, Claude Code and Ollama **understandable, assessable, safely cleanable, and movable**.

The repository contains two implementations: the **Lightweight edition** (PowerShell 5.1 + WinForms, portable with no installation required, works out of the box) and the **Desktop edition** (Tauri 2, cross-platform, under development).

---

## What Problem It Solves

AI coding/chat tools pile up large amounts of data — often several GB — under `%APPDATA%`, `%LOCALAPPDATA%` and the user directory:

- Directory names are hashes (`workspaceStorage\<hash>`, `sessions`, `History`); you cannot tell which project or session they belong to;
- Deleting the wrong thing loses workspace settings, chat history, or plugin data;
- If you don't delete, the system drive fills up; and `AppData` is a protected directory — cutting folders out directly breaks the apps.

AI SpaceKeeper does three things:

1. **Explains what every directory is** — 33 path semantic rules + 11 file type recognizers + plain-language descriptions + reverse lookup of the "Associated Project / original file / session";
2. **Gives a 4-Level Risk rating** — safe to clean / review first / needs attention / do not delete (dangerous items cannot be checked);
3. **Frees space safely** — deletions go to the Recycle Bin by default and can be restored; when switching drives, folders are moved elsewhere with a **Directory Junction** left at the original path, so apps need zero reconfiguration.

---

## Features

- **Scan**: built-in Tool Database auto-detection (continuously expanding mainstream AI tool coverage, remote updates supported); full scan / per-tool scan; can be stopped mid-scan
- **Custom folders**: bring any folder under scan / clean / migration management (persisted)
- **Smart assessment**: path semantics + size + modification time + app state, combined into a 4-Level Risk rating
- **Descriptions & associations**: recognizes caches/sessions/workspaces/history and resolves the Associated Project, original file and session title
- **Safe cleaning**: moves items to the Recycle Bin by default; second confirmation before cleaning; migrated Directory Junctions are skipped automatically
- **Space Migration**: `robocopy` moves folders to another drive + a Directory Junction is left at the original location; link-only mode, restore, and automatic rollback on failure are supported
- **Rules & Skills** (both editions): read-only inspection of common rule files (CLAUDE.md, `.cursor/rules`, `user_rules`, etc.) for installed tools, with skill recommendations and official documentation links
- **AI Suggestions** (both editions): 3 to 5 local, rule-based suggestions after each scan, covering cleanable items, migration candidates and cautions
- **In-use detection** (Lightweight edition): Restart Manager pinpoints locking processes; close them with one click and retry
- **Operation log**: scan/clean/migration actions are written to `operations.jsonl`, viewable in the app
- **8 Themes**: Standard mode (Xinghai / Hupo / Jiguang / Qingkong) + Eye-care Mode (MoYe / TanTan / TaiQing / SuBai), defaulting to Xinghai
- **Lightweight (portable)**: single-file launcher + boot animation, ready on double-click

---

## Two Implementations

| Item | Lightweight (PowerShell) | Desktop (Tauri 2) |
|---|---|---|
| Status | Released, v2.2.0 | Released, 2.2.0 |
| Directory | `app/` | `desktop/` |
| Run | Double-click `AI-SpaceKeeper.exe` | Built exe: `desktop/app/src-tauri/target/release/ai-spacekeeper.exe` |
| Dependencies | Windows built-in PowerShell 5.1 / .NET Framework 4.x | WebView2 (bundled with Win10/11); Rust + MSVC for development |
| UI | WinForms custom dark interface | HTML/CSS/TS + Tauri |
| Distribution | [dist/AI-SpaceKeeper-Green.zip](dist/AI-SpaceKeeper-Green.zip) | GitHub / Gitee Release `desktop-v2.2.0` (installers not committed to the repo) |
| Features | Full (incl. in-use detection, Update Check, transfer & restore, Rules & Skills, AI suggestions) | Full (Scan / Clean / Settings / Space Migration / Disk Inventory / registry residue / Rules & Skills / AI suggestions) |

Both editions share the same Tool Database: [`app/Data/tools.json`](app/Data/tools.json).

---

## Download & Run

### Option 1: Lightweight Portable Package (recommended)

Download [dist/AI-SpaceKeeper-Green.zip](dist/AI-SpaceKeeper-Green.zip), extract it to any folder (e.g. `D:\Tools\AI-SpaceKeeper`), and double-click `AI-SpaceKeeper.exe`.

> Note: the exe is a launcher and must keep the same directory layout as `GUI/`, `Private/`, `Public/`, `SpaceKeeper.psd1`; downloading the exe alone will not work.

### Option 2: Clone and Run the Lightweight Edition

```powershell
git clone https://github.com/hej-sky/ai-space-keeper.git
cd ai-space-keeper\app
.\启动AI空间管家.bat
```

### Option 3: Run the Desktop Edition

**Run the prebuilt version directly** (no Node/Rust needed):

```text
desktop\app\src-tauri\target\release\ai-spacekeeper.exe
```

Or download the installer (v2.2.0, Windows x64) from the Releases page — direct asset links:

- **Setup (NSIS)**: https://github.com/hej-sky/ai-space-keeper/releases/download/desktop-v2.2.0/AI-SpaceKeeper-2.2.0-win-x64-setup.exe
- **MSI**: https://github.com/hej-sky/ai-space-keeper/releases/download/desktop-v2.2.0/AI-SpaceKeeper-2.2.0-win-x64.msi

**Build from source / development preview**:

```powershell
cd desktop\app
npm install
npx tauri dev              # development mode, needs Rust + MSVC
npx tauri build --no-bundle # builds only the release exe above
```

UI-only tweaking: `npm run dev` (opens in a browser with mock data; Space Migration unavailable).
Build environment details are in [docs/桌面版开发指南.md](docs/桌面版开发指南.md), section 8.

### Option 4: Linux Desktop Edition (x86_64)

A preview build is available, **system requirements: Ubuntu 24.04+ / Debian 12+**. The deb depends on `libwebkit2gtk-4.1-0`,
which is provided by the official repositories only from these two releases onward; Ubuntu 22.04 and earlier only have
`libwebkit2gtk-4.0-37` and cannot install it.

- **deb installer** (~5.4 MB): https://github.com/hej-sky/ai-space-keeper/releases/download/desktop-v2.1.0/AI-SpaceKeeper-2.1.0-linux-amd64.deb
- **Portable archive** (~5.3 MB, extract and run): https://github.com/hej-sky/ai-space-keeper/releases/download/desktop-v2.1.0/AI-SpaceKeeper-2.1.0-linux-x86_64.tar.gz

```bash
# Install the deb
sudo apt install ./AI-SpaceKeeper-2.1.0-linux-amd64.deb
ai-spacekeeper

# Or use the portable archive
tar -xzf AI-SpaceKeeper-2.1.0-linux-x86_64.tar.gz
./ai-spacekeeper
```

Linux uses POSIX symbolic links: no NTFS requirement and no administrator rights needed. Build instructions and
platform differences are in [docs/跨平台构建.md](docs/跨平台构建.md).

### Option 5: Package the Lightweight Portable Package Yourself

```powershell
powershell -ExecutionPolicy Bypass -File .\app\build-exe.ps1
```

Relies on the `csc.exe` shipped with the system .NET Framework 4.x; no online installation needed.

---

## Space Migration (Lossless Migration of Large Folders)

The Desktop edition's title-bar "⇄ Space Migration" and the Lightweight edition's "Transfer Folders" do the same thing:
move a large folder such as `AppData\Roaming\Tencent` wholesale to another drive and leave a Directory Junction at the
original location, so apps keep running as usual.

- **Mode A**: automatic move + link, live percentage, moved back automatically on failure
- **Mode B**: data already moved manually? Only the link is created
- **Restore**: moves the data back to the original location and rebuilds the junction automatically on failure
- **Pre-checks**: existence, whether it is already a link, size, volume format (NTFS required on Windows; no limit on Linux/macOS), free space, critical directory protection

For full steps, principles and FAQ, see the **[English User Guide](docs/USER_GUIDE_EN.md)**.

---

## System Requirements

- Lightweight edition: Windows 10 / 11 (x86 / x64 / AnyCPU), PowerShell 5.1, .NET Framework 4.x (built into Windows)
- Desktop edition: Windows 10 / 11; Linux x86_64 (Ubuntu 24.04+ / Debian 12+, WebKitGTK 4.1 required); macOS (Intel / Apple Silicon)
- Desktop development: Node.js 20+, Rust 1.90+; Windows additionally needs VS2022 C++ Build Tools + Windows SDK
- Space Migration: on Windows both source and target volumes must be NTFS; Linux/macOS use symbolic links with no NTFS restriction

Linux / macOS build instructions are in **[docs/跨平台构建.md](docs/跨平台构建.md)**.

---

## Safety Mechanisms

- Deletions go to the **Recycle Bin** by default and can be restored from there
- Dangerous items (app binaries, runtimes, model files, etc.) **cannot be checked**
- Item count, estimated freed space and risk hints are shown before cleaning
- Space Migration follows "pre-check → move → verify source is empty → create junction", moving data back automatically on failure; restores rebuild the junction automatically on failure
- Critical directory protection: drive roots, the whole Windows tree, and the user directory / AppData itself are never migrated wholesale
- Cleaning detects Directory Junctions automatically and skips them, protecting data at the new location
- All actions are written to the operation log

---

## Project Structure

```
ai-spaceKeeper/
├─ app/                              # Lightweight edition (PowerShell 5.1 + WinForms)
│  ├─ SpaceKeeper.psd1 / .psm1       # Module manifest and entry point
│  ├─ Private/Helpers.ps1            # Semantics, risk, associations, Recycle Bin, Directory Junctions
│  ├─ Public/Commands.ps1            # Scan, clean, deep analysis, transfer
│  ├─ GUI/AI-SpaceKeeper-GUI.ps1     # WinForms main window
│  ├─ GUI/launcher/Launcher.cs       # Launcher (single instance + Job Object + boot animation)
│  ├─ Data/tools.json                # Built-in Tool Database (shared by both editions, remote update overlay)
│  ├─ build-exe.ps1                  # Packaging script
│  └─ AI-SpaceKeeper.exe             # Compiled launcher
├─ desktop/                          # Desktop edition (Tauri 2)
│  ├─ core/                          # Rust scan core spacekeeper-core
│  ├─ app/src-tauri/                 # Tauri command layer + transfer.rs (Space Migration)
│  ├─ app/src/                       # Frontend (main/api/transfer/tree/types/mock)
│  └─ scan-probe/                    # Read-only scan probe CLI
├─ design/                           # Theme prototypes and icon design assets
├─ website/                          # Website showcase page (UI previews, icon and theme specs)
├─ dist/AI-SpaceKeeper-Green.zip     # Lightweight portable package
├─ docs/                             # Docs (incl. research report and history archive)
├─ AGENTS.md                         # Handover notes for AI / developers
└─ README.md
```

---

## Documentation

- **[website/index.html](website/index.html)**: website showcase — product intro, real UI previews (interactive / hover / theme switching), app icon and theme specs; open directly in a browser
- **[AGENTS.md](AGENTS.md)**: handover entry for AI / developers (directory map, commands, conventions, verification, pitfalls)
- **[docs/USER_GUIDE_EN.md](docs/USER_GUIDE_EN.md)**: English usage guide for both editions + Space Migration + cleaning FAQ (authoritative version: [使用指南.md](docs/使用指南.md), Chinese)
- **[docs/项目说明.md](docs/项目说明.md)**: product whitepaper (intent, panorama, architecture, mechanisms, themes, safety, release, glossary)
- **[docs/AI接手后的开发路线图.md](docs/AI接手后的开发路线图.md)**: handover calibration, phased task cards, acceptance criteria, execution templates
- **[docs/桌面版开发指南.md](docs/桌面版开发指南.md)**: Tauri edition code map, command/event contracts, build & debug, extension guide
- **[docs/跨平台构建.md](docs/跨平台构建.md)**: dependencies, builds, platform differences and limitations for Linux `.deb` and macOS `.dmg`
- **[docs/项目现状与待办.md](docs/项目现状与待办.md)**: maintenance archive (status, issue files, engineering standards, verification, lessons learned)
- [docs/调研报告.md](docs/调研报告.md): raw research data on AI tool data directories
- [docs/archive/](docs/archive/): history archive (competitive analysis, early conversations), for reference only

---

## Disclaimer

This tool only reads and cleans cache/history-type data generated by AI tools themselves; deletions go to the
Recycle Bin by default. Space Migration involves real data movement — exit the related programs and back up important
data before operating. The author is not liable for losses caused by mis-deletion, file locks, or third-party program
behavior.
