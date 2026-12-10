// AI SpaceKeeper · Tauri 后端
// 负责：工具库加载、扫描调度、清理（回收站）、操作记录、设置持久化、大文件夹搬家
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

use chrono::Utc;
use serde::{Deserialize, Serialize};
use spacekeeper_core as core;
use tauri::{AppHandle, Emitter, Manager, State};

mod batch;
mod links;
mod disk;
mod registry;
mod rules;
mod transfer;
mod update;
mod tool_db;

/// 内置工具库：编译期嵌入，保证绿色版复制到任何机器都能用
/// （定义移到 tool_db.rs，供 diff 命令共用同一份嵌入资源）
use tool_db::BUILTIN_TOOLS;

struct AppState {
    db: Mutex<core::ToolDatabase>,
    cancel: Arc<AtomicBool>,
    /// 批量迁移的取消标记（与扫描分开，互不干扰）
    batch_cancel: Arc<AtomicBool>,
}

impl AppState {
    fn new(app: &AppHandle) -> Result<Self, String> {
        let db = load_database(app)?;
        Ok(Self {
            db: Mutex::new(db),
            cancel: Arc::new(AtomicBool::new(false)),
            batch_cancel: Arc::new(AtomicBool::new(false)),
        })
    }
}

// ============================================================
// 路径与持久化
// ============================================================
fn data_dir(app: &AppHandle) -> Result<PathBuf, String> {
    let dir = app
        .path()
        .app_data_dir()
        .map_err(|e| format!("无法定位应用数据目录：{e}"))?;
    fs::create_dir_all(&dir).map_err(|e| format!("创建数据目录失败：{e}"))?;
    Ok(dir)
}

fn custom_tools_path(app: &AppHandle) -> Result<PathBuf, String> {
    Ok(data_dir(app)?.join("custom-tools.json"))
}

/// 远端工具库覆盖层：应用工具库更新后写入，随软件启动自动合并
fn remote_tools_path(app: &AppHandle) -> Result<PathBuf, String> {
    Ok(data_dir(app)?.join("remote-tools.json"))
}

fn settings_path(app: &AppHandle) -> Result<PathBuf, String> {
    Ok(data_dir(app)?.join("settings.json"))
}

// ============================================================
// 常用 Skill 推荐（全局清单，随工具库远端覆盖层更新）
// ============================================================
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CommonSkillEntry {
    pub name: String,
    pub intro: String,
    /// "builtin"（本地包内置）或 "link"（外部下载地址）
    pub kind: String,
    /// builtin: 应用数据目录 skills/ 下的子目录名；link: 下载地址 URL
    pub target: String,
    /// 仅 builtin：本地目录是否已放入
    pub exists: Option<bool>,
    /// 仅 builtin：绝对路径，用于「打开目录」
    pub abs_path: Option<String>,
}

/// 只读枚举常用 Skill 清单；builtin 条目检查 skills/ 目录真实存在性
#[tauri::command]
fn list_common_skills(app: tauri::AppHandle) -> Result<Vec<CommonSkillEntry>, String> {
    let db = load_database(&app)?;
    let skills_dir = data_dir(&app)?.join("skills");
    Ok(db
        .common_skills
        .iter()
        .map(|s| {
            let (exists, abs_path) = if s.kind == "builtin" {
                let p = skills_dir.join(&s.target);
                (Some(p.is_dir()), Some(p.to_string_lossy().to_string()))
            } else {
                (None, None)
            };
            CommonSkillEntry {
                name: s.name.clone(),
                intro: s.intro.clone(),
                kind: s.kind.clone(),
                target: s.target.clone(),
                exists,
                abs_path,
            }
        })
        .collect())
}

fn log_path(app: &AppHandle) -> Result<PathBuf, String> {
    let dir = data_dir(app)?.join("logs");
    fs::create_dir_all(&dir).map_err(|e| format!("创建日志目录失败：{e}"))?;
    Ok(dir.join("operations.jsonl"))
}

/// 工具库加载顺序：内置 → 远端覆盖（按 id 替换）→ 用户自定义（优先级最高）
fn load_database(app: &AppHandle) -> Result<core::ToolDatabase, String> {
    let mut db = core::parse_database(BUILTIN_TOOLS)?;
    let remote = remote_tools_path(app)?;
    if remote.is_file() {
        match core::load_database(&remote) {
            Ok(extra) => tool_db::merge_override(&mut db, extra),
            Err(e) => eprintln!("远程工具库加载失败（已跳过）：{e}"),
        }
    }
    let custom = custom_tools_path(app)?;
    if custom.is_file() {
        match core::load_database(&custom) {
            Ok(extra) => core::merge_database(&mut db, extra),
            Err(e) => eprintln!("自定义工具库加载失败（已跳过）：{e}"),
        }
    }
    Ok(db)
}

// ============================================================
// 设置
// ============================================================
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct AppSettings {
    theme: String,
    auto_scan_on_start: bool,
    check_update_on_start: bool,
    /// 启动时是否检查工具库更新（远端 tools.json 有变化时提示）
    check_tool_db_on_start: bool,
    /// 上次检测更新的时间（本地时间串），用于启动时的 24 小时节流
    last_update_check: Option<String>,
    /// 上次检查工具库更新的时间（本地时间串），同样 24 小时节流
    last_tool_db_check: Option<String>,
    /// 已提示过的新版本号，避免同一版本每次启动都弹窗
    last_seen_version: Option<String>,
}

impl Default for AppSettings {
    fn default() -> Self {
        Self {
            theme: "deep-blue-black".to_string(),
            auto_scan_on_start: false,
            check_update_on_start: true,
            check_tool_db_on_start: true,
            last_update_check: None,
            last_tool_db_check: None,
            last_seen_version: None,
        }
    }
}

#[tauri::command]
fn get_settings(app: AppHandle) -> AppSettings {
    let path = match settings_path(&app) {
        Ok(p) => p,
        Err(_) => return AppSettings::default(),
    };
    let raw = match fs::read_to_string(path) {
        Ok(r) => r,
        Err(_) => return AppSettings::default(),
    };
    serde_json::from_str(raw.trim_start_matches('\u{feff}')).unwrap_or_default()
}

#[tauri::command]
fn save_settings(app: AppHandle, settings: AppSettings) -> Result<(), String> {
    let path = settings_path(&app)?;
    let raw = serde_json::to_string_pretty(&settings).map_err(|e| e.to_string())?;
    fs::write(path, raw).map_err(|e| format!("保存设置失败：{e}"))
}

// ============================================================
// 工具列表 / 扫描
// ============================================================
#[tauri::command]
fn get_tools(state: State<'_, AppState>) -> Result<Vec<core::ToolSummary>, String> {
    let db = state.db.lock().map_err(|_| "工具库锁定失败")?;
    Ok(core::list_tools(&db))
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct ScanProgress {
    tool_id: String,
    tool_name: String,
    done: usize,
    total: usize,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct ScanToolDone {
    tool_id: String,
    items: Vec<core::ScanItem>,
}

#[tauri::command]
async fn scan_tools(
    app: AppHandle,
    state: State<'_, AppState>,
    tool_ids: Vec<String>,
) -> Result<Vec<core::ScanItem>, String> {
    let db = {
        let guard = state.db.lock().map_err(|_| "工具库锁定失败")?;
        guard.clone()
    };
    let cancel = state.cancel.clone();
    cancel.store(false, Ordering::Relaxed);

    let total = if tool_ids.is_empty() {
        db.tools.len()
    } else {
        tool_ids.len()
    };
    let handle = app.clone();
    let ids = tool_ids.clone();

    tauri::async_runtime::spawn_blocking(move || {
        let mut done = 0usize;
        core::scan_selected(&db, &ids, &cancel, |tool, items| {
            done += 1;
            let _ = handle.emit(
                "scan-progress",
                ScanProgress {
                    tool_id: tool.id.clone(),
                    tool_name: tool.name.clone(),
                    done,
                    total,
                },
            );
            // 单个工具扫完即推给前端，长扫描也能逐步看到结果
            let _ = handle.emit(
                "scan-tool-done",
                ScanToolDone {
                    tool_id: tool.id.clone(),
                    items: items.to_vec(),
                },
            );
        })
    })
    .await
    .map_err(|e| format!("扫描线程异常：{e}"))
}

#[tauri::command]
fn cancel_scan(state: State<'_, AppState>) {
    state.cancel.store(true, Ordering::Relaxed);
}

// ============================================================
// 规则与技能（只读体检）+ 扫描建议（离线规则引擎）
// ============================================================
#[tauri::command]
fn list_rule_files(state: State<'_, AppState>) -> Result<Vec<rules::RuleToolReport>, String> {
    let db = state.db.lock().map_err(|_| "工具库锁定失败")?;
    Ok(rules::list_rule_files(&db))
}

#[tauri::command]
fn generate_suggestions(
    state: State<'_, AppState>,
    items: Vec<core::ScanItem>,
) -> Result<Vec<core::suggestions::Suggestion>, String> {
    let db = state.db.lock().map_err(|_| "工具库锁定失败")?;
    let names: std::collections::HashMap<String, String> = db
        .tools
        .iter()
        .map(|t| (t.id.clone(), t.name.clone()))
        .collect();
    Ok(core::suggestions::generate_suggestions(&items, &names))
}

// ============================================================
// 清理 / 操作记录 / 打开目录
// ============================================================
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct CleanResult {
    cleaned: usize,
    failed: usize,
    freed_bytes: u64,
    freed_human: String,
    errors: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct LogEntry {
    time: String,
    action: String,
    target: String,
    size_human: String,
    result: String,
    detail: String,
    tool_id: String,
}

fn append_log(app: &AppHandle, entry: &LogEntry) {
    let path = match log_path(app) {
        Ok(p) => p,
        Err(_) => return,
    };
    let line = match serde_json::to_string(entry) {
        Ok(l) => l,
        Err(_) => return,
    };
    use std::io::Write;
    if let Ok(mut file) = fs::OpenOptions::new().create(true).append(true).open(path) {
        let _ = writeln!(file, "{line}");
    }
}

#[tauri::command]
fn clean_items(app: AppHandle, paths: Vec<String>) -> Result<CleanResult, String> {
    let mut cleaned = 0usize;
    let mut failed = 0usize;
    let mut freed: u64 = 0;
    let mut errors: Vec<String> = Vec::new();
    let mut first_target = String::new();

    for raw in &paths {
        let path = PathBuf::from(raw);
        if !path.exists() {
            failed += 1;
            errors.push(format!("路径不存在：{raw}"));
            continue;
        }
        if first_target.is_empty() {
            first_target = raw.clone();
        }
        let size = core::path_size(&path);
        match trash::delete(&path) {
            Ok(()) => {
                cleaned += 1;
                freed += size;
            }
            Err(e) => {
                failed += 1;
                errors.push(format!("{raw}：{e}"));
            }
        }
    }

    let freed_human = core::format_size(freed);
    let detail = if failed == 0 {
        "已移入回收站".to_string()
    } else {
        errors.join("；")
    };
    append_log(
        &app,
        &LogEntry {
            time: Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
            action: "清理".to_string(),
            target: if cleaned > 1 {
                format!("{first_target} 等 {cleaned} 项")
            } else {
                first_target.clone()
            },
            size_human: freed_human.clone(),
            result: if failed == 0 { "成功" } else { "部分失败" }.to_string(),
            detail,
            tool_id: String::new(),
        },
    );

    Ok(CleanResult {
        cleaned,
        failed,
        freed_bytes: freed,
        freed_human,
        errors,
    })
}

#[tauri::command]
fn read_log(app: AppHandle, limit: usize) -> Result<Vec<LogEntry>, String> {
    let path = log_path(&app)?;
    if !path.is_file() {
        return Ok(Vec::new());
    }
    let raw = fs::read_to_string(path).map_err(|e| format!("读取操作记录失败：{e}"))?;
    let mut entries: Vec<LogEntry> = raw
        .lines()
        .rev()
        .take(limit)
        .filter_map(|line| serde_json::from_str(line).ok())
        .collect();
    entries.reverse();
    Ok(entries)
}

#[tauri::command]
fn open_path(path: String) -> Result<(), String> {
    let target = PathBuf::from(&path);
    let dir = if target.is_dir() {
        target.clone()
    } else {
        target.parent().map(|p| p.to_path_buf()).unwrap_or(target.clone())
    };
    if !dir.exists() {
        return Err(format!("目录不存在：{}", dir.display()));
    }

    #[cfg(target_os = "windows")]
    {
        std::process::Command::new("explorer.exe")
            .arg(&dir)
            .spawn()
            .map_err(|e| format!("打开资源管理器失败：{e}"))?;
    }
    #[cfg(target_os = "macos")]
    {
        std::process::Command::new("open")
            .arg(&dir)
            .spawn()
            .map_err(|e| format!("打开 Finder 失败：{e}"))?;
    }
    #[cfg(all(not(target_os = "windows"), not(target_os = "macos")))]
    {
        std::process::Command::new("xdg-open")
            .arg(&dir)
            .spawn()
            .map_err(|e| format!("打开文件管理器失败：{e}"))?;
    }
    Ok(())
}

/// 用系统默认浏览器打开 http/https 链接（检测更新时跳下载页用）
#[tauri::command]
fn open_url(url: String) -> Result<(), String> {
    if !(url.starts_with("https://") || url.starts_with("http://")) {
        return Err("只允许打开 http/https 链接".to_string());
    }
    #[cfg(target_os = "windows")]
    {
        // 第一个空参数是 start 命令的窗口标题占位，不能省
        std::process::Command::new("cmd")
            .args(["/C", "start", "", &url])
            .spawn()
            .map_err(|e| format!("打开链接失败：{e}"))?;
    }
    #[cfg(target_os = "macos")]
    {
        std::process::Command::new("open")
            .arg(&url)
            .spawn()
            .map_err(|e| format!("打开链接失败：{e}"))?;
    }
    #[cfg(all(not(target_os = "windows"), not(target_os = "macos")))]
    {
        std::process::Command::new("xdg-open")
            .arg(&url)
            .spawn()
            .map_err(|e| format!("打开链接失败：{e}"))?;
    }
    Ok(())
}

// ============================================================
// 自定义工具
// ============================================================
fn normalize_path(raw: &str) -> String {
    let trimmed = raw.trim().trim_matches('"');
    let path = Path::new(trimmed);
    path.to_string_lossy().to_string()
}

#[tauri::command]
fn add_custom_tool(
    app: AppHandle,
    state: State<'_, AppState>,
    name: String,
    path: String,
) -> Result<core::ToolSummary, String> {
    let name = name.trim().to_string();
    let path = normalize_path(&path);
    if name.is_empty() || path.is_empty() {
        return Err("名称与路径不能为空".to_string());
    }
    let dir = PathBuf::from(&path);
    if !dir.is_dir() {
        return Err(format!("目录不存在：{path}"));
    }

    let id = format!(
        "custom-{}",
        Utc::now().timestamp_millis()
    );
    let tool = core::ToolDef {
        id: id.clone(),
        name: name.clone(),
        category: "custom".to_string(),
        platforms: vec![std::env::consts::OS.to_string()],
        install_checks: vec![core::InstallCheck {
            kind: "directory".to_string(),
            path: path.clone(),
        }],
        paths: vec![core::PathDef {
            name: name.clone(),
            kind: "directory".to_string(),
            resolve: path.clone(),
            risk: "danger".to_string(),
            note: "用户自定义目录：请确认内容后再清理".to_string(),
        }],
        temp_paths: Vec::new(),
        rules_files: Vec::new(),
        skill_tips: Vec::new(),
        related_links: Vec::new(),
    };

    let custom_path = custom_tools_path(&app)?;
    let mut custom = if custom_path.is_file() {
        core::load_database(&custom_path).unwrap_or(core::ToolDatabase { tools: Vec::new(), common_skills: Vec::new() })
    } else {
        core::ToolDatabase { tools: Vec::new(), common_skills: Vec::new() }
    };
    custom.tools.push(tool.clone());
    let raw = serde_json::to_string_pretty(&custom).map_err(|e| e.to_string())?;
    fs::write(&custom_path, raw).map_err(|e| format!("保存自定义工具失败：{e}"))?;

    {
        let mut db = state.db.lock().map_err(|_| "工具库锁定失败")?;
        db.tools.push(tool);
    }

    Ok(core::ToolSummary {
        id,
        name,
        category: "custom".to_string(),
        platforms: vec![std::env::consts::OS.to_string()],
        installed: true,
        path_count: 1,
        root_path: Some(path),
    })
}

// ============================================================
// 大文件夹搬家（搬移 + 目录联接）
// ============================================================
/// 弹出系统文件夹选择框：Windows 用 PowerShell，macOS 用 osascript，Linux 用 zenity/kdialog
#[tauri::command]
fn pick_folder(initial: Option<String>) -> Result<Option<String>, String> {
    #[cfg(windows)]
    {
        pick_folder_windows(initial)
    }
    #[cfg(target_os = "macos")]
    {
        pick_folder_macos(initial)
    }
    #[cfg(all(unix, not(target_os = "macos")))]
    {
        pick_folder_linux(initial)
    }
}

#[cfg(windows)]
fn pick_folder_windows(initial: Option<String>) -> Result<Option<String>, String> {
    let out_file = std::env::temp_dir().join(format!(
        "aisk-pick-{}.txt",
        Utc::now().timestamp_millis()
    ));
    let script = r#"
Add-Type -AssemblyName System.Windows.Forms | Out-Null
$d = New-Object System.Windows.Forms.FolderBrowserDialog
$d.Description = '选择文件夹'
$d.ShowNewFolderButton = $true
if ($env:AISK_PICK_INIT -and (Test-Path -LiteralPath $env:AISK_PICK_INIT)) { $d.SelectedPath = $env:AISK_PICK_INIT }
if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
    [System.IO.File]::WriteAllText($env:AISK_PICK_OUT, $d.SelectedPath, (New-Object System.Text.UTF8Encoding($false)))
}
"#;
    let mut cmd = std::process::Command::new("powershell");
    cmd.args(["-NoProfile", "-STA", "-ExecutionPolicy", "Bypass", "-Command", script])
        .env("AISK_PICK_INIT", initial.unwrap_or_default())
        .env("AISK_PICK_OUT", &out_file);
    use std::os::windows::process::CommandExt;
    cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW：不弹黑色控制台
    cmd.status().map_err(|e| format!("打开文件夹选择框失败：{e}"))?;
    if out_file.is_file() {
        let text = fs::read_to_string(&out_file).unwrap_or_default();
        let _ = fs::remove_file(&out_file);
        let picked = text.trim().to_string();
        if !picked.is_empty() {
            return Ok(Some(picked));
        }
    }
    Ok(None)
}

#[cfg(target_os = "macos")]
fn pick_folder_macos(_initial: Option<String>) -> Result<Option<String>, String> {
    let out = std::process::Command::new("osascript")
        .args(["-e", r#"POSIX path of (choose folder with prompt "选择文件夹")"#])
        .output()
        .map_err(|e| format!("打开文件夹选择框失败：{e}"))?;
    if !out.status.success() {
        return Ok(None);
    }
    let picked = String::from_utf8_lossy(&out.stdout).trim().to_string();
    Ok(if picked.is_empty() { None } else { Some(picked) })
}

#[cfg(all(unix, not(target_os = "macos")))]
fn pick_folder_linux(initial: Option<String>) -> Result<Option<String>, String> {
    let init = initial.unwrap_or_default();
    let init = init.trim_end_matches('/');

    let mut zenity = std::process::Command::new("zenity");
    zenity.args(["--file-selection", "--directory", "--title=选择文件夹"]);
    if !init.is_empty() {
        zenity.arg(format!("--filename={init}/"));
    }
    match zenity.output() {
        Ok(out) => {
            if out.status.success() {
                let picked = String::from_utf8_lossy(&out.stdout).trim().to_string();
                return Ok(if picked.is_empty() { None } else { Some(picked) });
            }
            // zenity 已启动但用户取消，不再尝试 kdialog
            return Ok(None);
        }
        Err(_) => {}
    }

    let mut kdialog = std::process::Command::new("kdialog");
    kdialog.args(["--getexistingdirectory", init, "--title", "选择文件夹"]);
    match kdialog.output() {
        Ok(out) if out.status.success() => {
            let picked = String::from_utf8_lossy(&out.stdout).trim().to_string();
            Ok(if picked.is_empty() { None } else { Some(picked) })
        }
        Ok(_) => Ok(None),
        Err(e) => Err(format!(
            "未找到文件夹选择器，请安装 zenity 或 kdialog：{e}"
        )),
    }
}

#[tauri::command]
async fn inspect_path(path: String) -> Result<transfer::PathInspect, String> {
    // 体积统计可能较慢，放到阻塞线程池，避免卡界面
    tauri::async_runtime::spawn_blocking(move || transfer::inspect_path(&path))
        .await
        .map_err(|e| format!("检测线程异常：{e}"))?
}

#[tauri::command]
async fn move_with_link(
    app: AppHandle,
    source: String,
    target_parent: String,
) -> Result<transfer::TransferResult, String> {
    let handle = app.clone();
    let src_label = source.clone();
    let res = tauri::async_runtime::spawn_blocking(move || {
        transfer::move_with_link(&source, &target_parent, |p| {
            let _ = handle.emit("transfer-progress", p);
        })
    })
    .await
    .map_err(|e| format!("搬移线程异常：{e}"))??;

    append_log(
        &app,
        &LogEntry {
            time: Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
            action: "搬家".to_string(),
            target: src_label,
            size_human: res.size_human.clone(),
            result: "成功".to_string(),
            detail: format!("已搬到 {}（原路径保留目录联接）", res.target),
            tool_id: String::new(),
        },
    );
    Ok(res)
}

#[tauri::command]
fn link_existing(app: AppHandle, source: String, target: String) -> Result<transfer::TransferResult, String> {
    let res = transfer::link_existing(&source, &target)?;
    append_log(
        &app,
        &LogEntry {
            time: Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
            action: "建链".to_string(),
            target: source,
            size_human: res.size_human.clone(),
            result: "成功".to_string(),
            detail: format!("原路径已指向 {}", res.target),
            tool_id: String::new(),
        },
    );
    Ok(res)
}

#[tauri::command]
async fn restore_link(app: AppHandle, link: String) -> Result<transfer::TransferResult, String> {
    let handle = app.clone();
    let label = link.clone();
    let res = tauri::async_runtime::spawn_blocking(move || {
        transfer::restore_link(&link, |p| {
            let _ = handle.emit("transfer-progress", p);
        })
    })
    .await
    .map_err(|e| format!("还原线程异常：{e}"))??;

    append_log(
        &app,
        &LogEntry {
            time: Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
            action: "还原".to_string(),
            target: label,
            size_human: res.size_human.clone(),
            result: "成功".to_string(),
            detail: format!("数据已从 {} 搬回原位置", res.target),
            tool_id: String::new(),
        },
    );
    Ok(res)
}

// ============================================================
// 迁移中心：批量搬家（逐项串行 + 按字节加权进度）
// ============================================================
#[tauri::command]
async fn transfer_batch(
    app: AppHandle,
    state: State<'_, AppState>,
    items: Vec<batch::BatchItemInput>,
) -> Result<batch::BatchReport, String> {
    if items.is_empty() {
        return Err("请至少选择一个要迁移的目录".to_string());
    }
    let cancel = state.batch_cancel.clone();
    cancel.store(false, Ordering::Relaxed);

    let handle = app.clone();
    let report = tauri::async_runtime::spawn_blocking(move || {
        batch::run_batch(items, &cancel, |p| {
            let _ = handle.emit("transfer-batch-progress", p);
        })
    })
    .await
    .map_err(|e| format!("批量迁移线程异常：{e}"))?;

    // 操作日志：每项一条，便于迁移后回查与还原
    let now = Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true);
    for it in &report.items {
        match it.status.as_str() {
            "done" => append_log(
                &app,
                &LogEntry {
                    time: now.clone(),
                    action: "搬家".to_string(),
                    target: it.source.clone(),
                    size_human: it.size_human.clone(),
                    result: "成功".to_string(),
                    detail: format!("已搬到 {}（原路径保留目录联接）", it.target),
                    tool_id: it.tool_id.clone(),
                },
            ),
            "failed" => append_log(
                &app,
                &LogEntry {
                    time: now.clone(),
                    action: "搬家".to_string(),
                    target: it.source.clone(),
                    size_human: it.size_human.clone(),
                    result: "失败".to_string(),
                    detail: it.error.clone(),
                    tool_id: it.tool_id.clone(),
                },
            ),
            _ => {}
        }
    }

    Ok(report)
}

#[tauri::command]
fn cancel_transfer_batch(state: State<'_, AppState>) {
    state.batch_cancel.store(true, Ordering::Relaxed);
}

// ============================================================
// 入口
// ============================================================
#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .setup(|app| {
            let handle = app.handle().clone();
            let state = AppState::new(&handle)?;
            app.manage(state);
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            get_tools,
            scan_tools,
            cancel_scan,
            list_rule_files,
            list_common_skills,
            generate_suggestions,
            get_settings,
            save_settings,
            clean_items,
            read_log,
            open_path,
            add_custom_tool,
            pick_folder,
            inspect_path,
            move_with_link,
            link_existing,
            restore_link,
            transfer_batch,
            cancel_transfer_batch,
            open_url,
            update::check_update,
            tool_db::check_tool_db_update,
            tool_db::apply_tool_db_update,
            disk::disk_inventory,
            links::diagnose_links,
            registry::scan_registry_residue,
            registry::clean_registry_residue
        ])
        .run(tauri::generate_context!())
        .expect("AI SpaceKeeper 启动失败");
}
