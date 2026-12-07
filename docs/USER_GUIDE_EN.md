# AI SpaceKeeper · User Guide (English)

> Applies to both editions: **Lightweight (PowerShell) 2.2.0** and **Desktop (Tauri 2) 2.2.0**.
> Chapters 4 and 5 ("Space Migration") apply to both editions.
>
> The **Chinese version ([使用指南](使用指南.md)) is the authoritative document**; this
> translation may lag behind it. Development and architecture docs are currently
> Chinese-only (see links at the top of the Chinese guide).

---

## 1. Which edition to pick

| Item | Lightweight | Desktop |
|---|---|---|
| Status | Released, v2.2.0 | Released, 2.2.0 (installers on the Releases page) |
| Launch | Double-click `AI-SpaceKeeper.exe` (or `启动AI空间管家.bat`) | Run after installing; `npx tauri dev` for development |
| Dependencies | Windows built-in PowerShell 5.1 / .NET Framework 4.x | Windows: WebView2; Linux (Ubuntu 24.04+ / Debian 12+): WebKitGTK 4.1 |
| Traits | Portable, most complete features (file-in-use detection, update check, Rules & Skills) | Modern UI; scan / clean / space migration / Rules & Skills available |

Just want cleaning and migration: pick the Lightweight edition. Want the modern UI:
use the Desktop edition. Both editions share the same tool database and risk rules —
the safety model for cleaning/migration is identical.

---

## 2. Lightweight edition

### 2.1 Launch

- Double-click `AI-SpaceKeeper.exe`; a splash animation leads to the main window;
- Or double-click `启动AI空间管家.bat` (prefers the exe, falls back to PowerShell);
- The left panel lists AI tools; installed tools are highlighted. Uninstalled ones are
  hidden by default — toggle "show uninstalled" to see them.

### 2.2 Scan

1. Click a tool on the left → scan only that tool;
2. Or click "Scan All" → scan every installed tool;
3. Scanning runs in the background with progress shown in the status bar; the UI stays
   responsive;
4. While tasks are running, a "■ Stop" button appears next to "Scan All" — click it to
   abort at any time; the UI remains usable afterwards.

### 2.3 Browse and filter

- Results are shown as a tree: tool → data directory → sub-items;
- Each row shows size, last-modified time, risk level and a Chinese description;
- Recognizable entries show "associated project / file / session";
- Filter toggles: "associated only", "select cleanable", "select all / invert",
  "expand all".

### 2.4 Clean

1. Check the directories/files to clean (`danger` items cannot be checked);
2. Click "Clean Selected" and confirm the item count, estimated freed space and risk
   notes;
3. Deletions go to the **Recycle Bin** by default — restore from there when needed;
4. Migrated directories (junctions) are skipped automatically;
5. Results are written to the operation log.

### 2.5 Deep analysis / preview

Select an entry → click "Deep Analysis" or double-click the row → see what the
directory is for, what it contains, its size, risk and advice, plus "open containing
folder".

### 2.6 Transfer directory (Lightweight)

1. Select a directory in the result tree (danger items and already-migrated ones are
   unavailable);
2. Click "Transfer Directory" on the detail card, or right-click "Transfer this
   directory to…";
3. The tool checks environment variables and registry associations and explains the
   impact;
4. Pick the new location (Windows requires NTFS with enough free space; Linux/macOS use
   symlinks, no filesystem requirement);
5. Confirm to start; when finished the original path becomes a junction and the list
   refreshes;
6. Select a junction to restore it back to the original location with one click.

> For full modes, pre-checks and failure rollback see Chapter 4 "Space Migration".

### 2.7 Operation log

Toolbar "Operation Log" shows recent scans, cleanings, transfers and their outcomes
(success/failure, reasons). Log file: `app/logs/operations.jsonl` (when run from
source).

### 2.8 Settings, themes and updates

- Settings center: eight themes with instant switching and memory; startup behavior;
- Themes: standard (Starlight / Amber / Aurora / Skyclear) + eye-care (Inknight /
  Sandalwood / Moss / Plain), default Starlight;
- Check for updates: compares `app/version.json` against Gitee;
- Check tool-database updates: pulls the latest database from Gitee, compares with the
  built-in one and lists "added / updated / removed" details; applies after
  confirmation and refreshes the tool list immediately. An automatic silent check runs
  at startup and only prompts when there are changes;
- About: version and repository info, contact.

### 2.9 Shortcuts and interaction

- `F5`: rescan;
- `Space`: toggle the selected row's checkbox;
- Click the leading checkbox to toggle; click the triangle to expand/collapse; checking
  a parent cascades to children;
- In-row buttons show a hand cursor on hover;
- Clicking a tool name only selects it and shows details; the in-row "Scan" button
  scans just that tool.

---

## 3. Desktop edition

### 3.1 Launch and preview (Windows)

Three ways, pick by need:

**Way 1: run the release page installers (recommended)**

The latest installers (2.2.0, Windows setup/MSI) are on the
Releases page:

https://github.com/hej-sky/ai-space-keeper/releases/tag/desktop-v2.2.0

**Way 2: run the built exe directly (fastest local preview)**

```text
desktop\app\src-tauri\target\release\ai-spacekeeper.exe
```

Double-click; no Node/Rust environment needed. It is a build artifact and is not
committed to the repository; rebuilding overwrites it.

**Way 3: development mode (when changing code)**

```powershell
cd desktop\app
npm install
npx tauri dev      # needs Rust + MSVC, see the desktop dev guide
```

**Browser-only preview (UI only)**

```powershell
cd desktop\app
npm run dev        # opens the Vite URL, data is mocked
```

Space migration prompts "desktop edition required" in browser mode.

**Rebuild the release exe**: `npx tauri build --no-bundle` (same output path). Drop
`--no-bundle` to produce installers under `src-tauri\target\release\bundle\`.

### 3.2 Linux (x86_64)

Packages are available for **Ubuntu 24.04+ / Debian 12+**. The deb depends on
`libwebkit2gtk-4.1-0`, which entered official repositories from Ubuntu 24.04 /
Debian 12; Ubuntu 22.04 and earlier only have `libwebkit2gtk-4.0-37` and the
dependency cannot be satisfied.

- deb: `dist/linux/AI-SpaceKeeper-2.1.0-linux-amd64.deb` (about 5.4 MB)
- Portable: `dist/linux/AI-SpaceKeeper-2.1.0-linux-x86_64.tar.gz` (about 5.3 MB)

```bash
sudo apt install ./AI-SpaceKeeper-2.1.0-linux-amd64.deb
ai-spacekeeper

# or
tar -xzf AI-SpaceKeeper-2.1.0-linux-x86_64.tar.gz
./ai-spacekeeper
```

The Linux edition uses **symlinks** — no NTFS requirement and no admin rights needed.
The "Browse" button depends on `zenity` or `kdialog`; without them, paste the path
directly. Build instructions: [跨平台构建](跨平台构建.md) (Chinese).

### 3.3 UI and operations

- **Left panel**: AI tool list, "＋ add directory" (custom scan target), "show
  uninstalled";
- **Top statistics**: scanned items, reclaimable size, risky items, locked items, scan
  time;
- **Action bar**: scan all, stop, select cleanable, select all/invert, expand all,
  associated only, operation log, clean selected;
- **Tree table**: checkbox, path/name, size, modified time, risk;
- **Detail panel**: purpose, description, associations, risk reason and advice;
- **Title bar**: "⇄ Space Migration", "⚙ Settings".

Cleaning, checking and stopping behave the same as the Lightweight edition; deletions
also go to the Recycle Bin and are logged.

### 3.4 Differences from the Lightweight edition

| Capability | Lightweight | Desktop |
|---|---|---|
| Scan / stop / four-level risk | ✓ | ✓ |
| Clean to Recycle Bin / operation log | ✓ | ✓ |
| Custom directories | ✓ | ✓ |
| Eight themes | ✓ | ✓ |
| Space migration (mode A/B/restore) | ✓ (transfer directory) | ✓ (dedicated dialog) |
| Remote tool-database update | ✓ (settings button + startup auto-check) | ✓ (settings button + startup auto-check) |
| File-in-use detection + kill & retry | ✓ | pending |
| Update check / about | ✓ | pending |
| Deep-analysis dialog | ✓ | detail panel (to be enhanced) |

### 3.5 Data locations

Desktop data lives in the system app-data directory (identifier
`com.aispacekeeper.desktop`):

- `settings.json`: theme and startup behavior;
- `custom-tools.json`: custom directories;
- `logs/operations.jsonl`: clean/migrate/link/restore logs.

---

## 4. Space migration (both editions)

> Desktop entry: title bar "⇄ Space Migration"; Lightweight entry: the same title-bar
> button (three-mode dialog), or select a directory in scan results and use "Transfer
> Directory" on the detail card.
> Goal: move a large folder from C: wholesale to another drive (e.g.
> `AppData\Roaming\Tencent`), leaving a **directory junction** at the original spot —
> the software needs no configuration change.
>
> Note: Lightweight and Desktop editions enforce a **global single instance** (across
> installer / portable / desktop builds). Starting a second instance activates the
> existing window; close the running one before launching another edition.

### 4.1 How it works: directory junction

After migration the original path becomes a junction pointing to the new location. To
Windows and the software, the path still exists and is readable/writable, so no
environment variables, registry or software configuration changes are needed. There is
only one copy of the data — it is not a backup.

Difference from `mklink /D` symbolic links:

| Item | Junction (this tool) | Symlink |
|---|---|---|
| Permission to create | Regular user | Admin or developer mode |
| Supported volumes | Local NTFS only | Cross-volume, can point to network paths |
| Why it matters | Works out of the box, no elevation | Admin required every time, poor UX |

### 4.2 Prerequisites

1. Windows 10 / 11, or Linux / macOS;
2. Windows: both source and target volumes must be **NTFS** (exFAT / FAT32 are
   rejected by pre-check); Linux/macOS have no filesystem requirement;
3. Free space on the target drive ≥ folder size + 100 MB;
4. Fully exit the software whose data you are moving (including tray and background
   processes);
5. For chat history or work files, back up manually first.

### 4.3 Mode A: move and link

1. **Source directory**: pick the folder to move (paste path works), e.g.
   `C:\Users\you\AppData\Roaming\Tencent`;
2. **Target parent directory**: pick the drive/folder to place it, e.g. `D:\BigData` —
   the tool creates the same-named subfolder `Tencent` automatically (you pick the
   **parent**, not the final folder);
3. **Read the pre-check card**: source size, source/target volume format, free space;
   yellow notes explain unmet conditions; "Start" is enabled only when everything
   passes;
4. Click "Start Migration" → confirm "Confirm Migration";
5. Watch progress (measure → move → create junction → done); the log area reports the
   result.

Results:

- A same-named folder appears at the target (name conflicts get `(1)`, `(2)`… up to
  99);
- The original path becomes a junction — it looks like a normal folder in Explorer;
- Space has moved from C: to the target drive;
- The operation is written to `operations.jsonl`.

Tip: pick a **different physical disk** as target; moving between partitions of the
same disk does not free total space.

### 4.4 Mode B: link only

For when you already moved the folder to D: manually and only need the junction at the
original spot.

1. **Original path**: where the software reads its data; may be missing or empty;
2. **Real data directory**: where the data actually is now;
3. Pass pre-check, click "Create Link" → confirm.

Limits:

- If the original path is still a **non-empty directory** the operation is rejected
  (prevents overwriting real data) — use Mode A instead;
- If the original path is already a junction, you get "no need to create again";
- The real data directory itself must not be a junction.

### 4.5 Restore: move data back

1. Switch to the "Restore" tab;
2. Select/enter the junction (e.g. the original Tencent path);
3. Pre-check shows the real data location, size, volume and free space;
4. Click "Restore to Original" → "Confirm Restore".

Order: delete the junction itself first (data untouched) → move real data back to the
original path; on failure the junction is **re-created automatically**. Restore
requires free space ≥ data size + 100 MB on the original volume.

### 4.6 Safety mechanisms

| Check | Description |
|---|---|
| Source is a real directory | Missing or already a junction → rejected |
| Target is valid | Cannot be the source itself, inside it, or equal to its parent |
| Volume format | Windows: both NTFS; Linux/macOS: no requirement |
| Space | Target/original free space ≥ size + 100 MB |
| Critical-path protection | Drive roots, the whole Windows tree (incl. System32), user profile root, AppData/LocalAppData/ProgramData roots — cannot be migrated wholesale |
| File locks | After robocopy, verifies the source is empty; otherwise reports "in use" |

Failure fallbacks:

- **Junction creation fails** → data is moved back automatically;
- **Restore fails** → the junction is rebuilt automatically, the original path stays
  usable;
- **Move interrupted** → copied data stays at the new location; the log records the
  path for manual handling.

Scanning/cleaning skip junctions automatically — migrated directories will **not** be
deleted as cache.

### 4.7 FAQ

**Q: Does it need admin rights?**
No. Junctions can be created by a regular account, no developer mode needed.

**Q: "Directory junctions only support NTFS volumes" on Windows?**
The target drive is exFAT / FAT32. Use an NTFS disk, or back up and reformat the
target.

**Q: "Source directory was not fully moved (files may be in use)"?**
The software did not exit completely (tray, background services, file previews). Exit
fully and retry; copied data is preserved.

**Q: Can I delete the C: folder after migrating?**
**Never.** It is a junction — deleting it only severs the entry point while the real
data stays on D:, and the software loses its data. Use "Restore" to reclaim C: space.

**Q: How is a migrated directory's size counted in scan results?**
It reads through the original path and shows the real data size. Cleaning skips
junctions automatically.

**Q: The external drive / drive letter changed?**
Junctions point to fixed paths and break if the target is gone or the letter changed.
Restore the original letter, or use "Restore" to move data back.

**Q: I want to uninstall a piece of software whose data was migrated?**
Use "Restore" first, then uninstall normally; or uninstall, confirm the data is no
longer needed, then delete the migrated folder manually.

**Q: Are Lightweight "Transfer Directory" and Desktop "Space Migration" the same
feature?**
Same principle (move + leave a link). Windows uses robocopy + junctions; Linux/macOS
use copy-verify + symlinks. The Desktop edition adds pre-check cards, live percentage
and speed, Mode B, and a restore entry.

### 4.8 Manual command-line equivalent

```bat
:: 1) Move (keep timestamps, retry once on failure)
robocopy "C:\Users\you\AppData\Roaming\Tencent" "D:\BigData\Tencent" /MOVE /E /COPY:DAT /R:1 /W:1

:: 2) Create the junction at the original location
mklink /J "C:\Users\you\AppData\Roaming\Tencent" "D:\BigData\Tencent"

:: 3) Verify it is a junction
dir "C:\Users\you\AppData\Roaming" | findstr /i "JUNCTION"
```

Manual operations follow the same prerequisites and checks, at your own risk; the
tool automates all of it and is recommended over hand-rolling on important data.

---

## 5. Safety notes and cleaning FAQ

### 5.1 Safety principles

| Principle | How it is enforced |
| --- | --- |
| No irreversible deletion | Recycle Bin by default |
| Danger items locked | Program binaries, plugins, runtimes, model files are `danger` and cannot be checked |
| Migration is reversible | Automatic rollback on failure; junction can be restored |
| Cleaning is safe | Junctions skipped automatically |
| Everything is traceable | `operations.jsonl` records scans, cleanings, transfers, migrations, restores |

### 5.2 Cleaning FAQ

**Q: What exactly gets deleted?**
Only the cache/log/history entries you checked in scan results; program binaries and
runtimes are `danger` and cannot be checked.

**Q: I deleted something wrong. Now what?**
Everything goes to the Recycle Bin — restore it there. Desktop and Lightweight behave
the same.

**Q: Why do some directories say "do not delete"?**
They are program binaries, runtimes, plugin bodies or model files; deleting them
breaks the software or forces a re-download.

**Q: Why is scanning slow?**
Size counting walks the files and is bounded by disk IO. Scan tools individually, or
wait for the scan to finish.

**Q: Should I close the software before cleaning?**
Recommended. Locked files fail to delete; the Lightweight edition can detect the
locking process and kill-and-retry.

**Q: Does it clean browser or system junk?**
This product does **no generic registry cleaning** (no "invalid entries" scan, no
value-level deletion). It offers a restricted "uninstall leftover" cleanup: only
uninstall keys that match the AI tool database and belong to already-uninstalled
tools, and it exports a `.reg` backup before deleting — backup failure means no
deletion. No driver management, no generic junk cleaning.

**Q: Where is data/logs stored?**
Lightweight from source: `app/logs/operations.jsonl`; Desktop: `logs/operations.jsonl`
inside the app-data directory.

---

## 6. Known limitations

- Lightweight is Windows-only; Desktop supports Windows 10 / 11, Linux (Ubuntu 24.04+ /
  Debian 12+) and macOS;
- Migration on Windows requires both source and target on NTFS local disks; Linux /
  macOS use symlinks with no filesystem requirement;
- Migration is synchronous; very large folders take a while (progress is shown);
- Association recognition depends on each tool's metadata format and may break after
  tool updates;
- The Lightweight edition is unsigned — Windows may show SmartScreen on first run;
- Desktop installers are published with 2.2.0 (see Releases); Linux packages remain at 2.1.0, and a few Lightweight
  capabilities are still being aligned (see the table in Chapter 3).
