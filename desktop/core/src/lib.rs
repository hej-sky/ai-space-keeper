//! AI SpaceKeeper · 扫描核心库
//!
//! 目的：在正式迁移到 Tauri（Rust + Web）之前，先用最小可运行程序验证两件事：
//!   1. PowerShell 版 `Scan-AIToolStorage -JsonOutput` 的规则能否被 Rust 等价复刻；
//!   2. 同样一份 `tools.json`，两个实现的输出字段是否一致。
//!
//! 本程序**只读**：只统计体积、评估风险、解释目录用途，不做任何删除/移动。
//!
//! 用法：
//!   cargo run -- --tool claude-code
//!   cargo run -- --tool workbuddy --pretty --out D:\tmp\probe.json
//!   cargo run -- --tools ..\..\app\Data\tools.json
//!
//! 与 PowerShell 基线的对比方式见仓库根目录文档说明。

use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::OnceLock;
use std::time::SystemTime;

use regex::Regex;
use serde::{Deserialize, Serialize};

pub mod update;
pub mod suggestions;

// ============================================================
// 数据模型：与 app/Data/tools.json 及 custom-tools.json 对齐
// ============================================================

#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(rename_all = "camelCase")]
pub struct ToolDatabase {
    #[serde(default)]
    pub tools: Vec<ToolDef>,
    /// 全局常用 Skill 推荐清单（可选；builtin 条目 target 为应用数据目录 skills/ 下的子目录名，
    /// link 条目 target 为下载地址；仅展示与打开，不自动写入任何文件）
    #[serde(default)]
    pub common_skills: Vec<CommonSkillDef>,
}

/// 常用 Skill 推荐条目：kind = "builtin"（本地包内置）或 "link"（外部下载地址）
#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(rename_all = "camelCase")]
pub struct CommonSkillDef {
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub intro: String,
    #[serde(default)]
    pub kind: String,
    #[serde(default)]
    pub target: String,
}

#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(rename_all = "camelCase")]
pub struct ToolDef {
    pub id: String,
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub category: String,
    #[serde(default)]
    pub platforms: Vec<String>,
    #[serde(default)]
    pub install_checks: Vec<InstallCheck>,
    #[serde(default)]
    pub paths: Vec<PathDef>,
    /// 临时/缓存类目录：扫描时单独归类为「临时文件」，默认需用户确认才可清理
    #[serde(default)]
    pub temp_paths: Vec<PathDef>,
    /// 该工具常见规则文件声明（可选；规则与技能页的只读体检数据源）
    #[serde(default)]
    pub rules_files: Vec<RuleFileDef>,
    /// 常用技能/规则推荐条目（可选；仅展示与指引，不自动写入）
    #[serde(default)]
    pub skill_tips: Vec<SkillTipDef>,
    /// 官方文档链接（可选；「文档」行内面板数据源，人工维护、随远端覆盖层更新）
    #[serde(default)]
    pub related_links: Vec<RelatedLinkDef>,
}

#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(rename_all = "camelCase")]
pub struct InstallCheck {
    #[serde(rename = "type", default)]
    pub kind: String,
    #[serde(default)]
    pub path: String,
}

#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(rename_all = "camelCase")]
pub struct PathDef {
    #[serde(default)]
    pub name: String,
    #[serde(rename = "type", default)]
    pub kind: String,
    #[serde(default)]
    pub resolve: String,
    #[serde(default)]
    pub risk: String,
    #[serde(default)]
    pub note: String,
}

/// 规则文件声明：path 使用与 paths.resolve 相同的 %VAR% 宏语法
#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(rename_all = "camelCase")]
pub struct RuleFileDef {
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub path: String,
    #[serde(default)]
    pub purpose: String,
    #[serde(default)]
    pub guide: String,
}

/// 技能推荐条目：仅展示与指引，不自动写入任何文件
#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(rename_all = "camelCase")]
pub struct SkillTipDef {
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub purpose: String,
    #[serde(default)]
    pub how_to: String,
    #[serde(default)]
    pub link: Option<String>,
}

/// 官方文档链接条目：仅展示与跳转，不自动写入任何文件
#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(rename_all = "camelCase")]
pub struct RelatedLinkDef {
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub url: String,
}

/// 输出条目：字段与 PowerShell 版 Scan-AIToolStorage 的 JSON 结构一一对应
/// （作为 Tauri 命令 generate_suggestions 的入参，因此同时派生 Deserialize）
#[derive(Debug, Serialize, Deserialize, Clone)]
#[serde(rename_all = "camelCase")]
pub struct ScanItem {
    pub path: String,
    pub name: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub size_bytes: u64,
    pub size_human: String,
    pub last_write: Option<String>,
    pub days_old: i64,
    pub tool_id: String,
    pub parent_name: String,
    pub purpose: String,
    pub description: Option<String>,
    pub related_to: Option<String>,
    pub assessment: String,
    pub confidence: String,
    pub reason: String,
    pub suggestion: String,
    pub risk_sort: i32,
}

/// 评估结果：对应 Invoke-AssessCleanability 的返回对象
struct Assessment {
    assessment: &'static str,
    confidence: &'static str,
    reason: String,
    suggestion: String,
}

impl Assessment {
    fn new(a: &'static str, c: &'static str, r: &str, s: &str) -> Self {
        Self {
            assessment: a,
            confidence: c,
            reason: r.to_string(),
            suggestion: s.to_string(),
        }
    }
}

// ============================================================
// 正则规则集：一次性编译，避免逐条目重复编译
// ============================================================

struct Rules {
    // —— 路径语义知识库（Get-PathDescription）——
    knowledge: Vec<(Regex, &'static str)>,
    file_vscdb: Regex,
    file_db: Regex,
    file_log: Regex,
    file_lock: Regex,
    file_sock: Regex,
    file_backup: Regex,
    file_config: Regex,

    // —— 风险评估（Invoke-AssessCleanability）——
    safe_container: Regex,
    date_dir: Regex,
    install_residue: Regex,
    sandbox: Regex,
    webview: Regex,
    thumb: Regex,
    marketplace: Regex,
    backup_suffix: Regex,
    old_log: Regex,
    db_backup: Regex,
    runtime: Regex,
    plugin_body: Regex,
    state_store: Regex,

    // —— 关联识别（Get-PathAssociation）——
    hash_name: Regex,
    plugin_name: Regex,
    session_parent: Regex,

    // —— 环境变量宏 ——
    macro_re: Regex,
}

fn re(pattern: &str) -> Regex {
    // 规则一律大小写不敏感，等价于 PowerShell 的 -match 默认行为
    Regex::new(&format!("(?i){pattern}")).expect("内置正则必须合法")
}

fn rules() -> &'static Rules {
    static RULES: OnceLock<Rules> = OnceLock::new();
    RULES.get_or_init(|| Rules {
        knowledge: {
            // 顺序敏感：越具体的规则越靠前，与 Helpers.ps1 中的 $PathKnowledgeRules 完全一致
            const RAW: &[(&str, &str)] = &[
                (r"^(binaries|binary|bin|resources|node_modules)$", "程序本体/运行库（删除会导致程序无法启动）"),
                (r"^(app|app-[\d\.]+|[\d]+\.[\d]+\.[\d]+)$", "应用版本目录"),
                (r"^workspacestorage$", "各项目工作区状态（每个子目录对应一个打开过的项目）"),
                (r"^globalstorage$", "插件全局数据（每个子目录对应一个插件）"),
                (r"^history$", "本地编辑历史（每个子目录对应一个文件的历史版本）"),
                (r"^backups$", "未保存文件的自动备份"),
                (r"^snippets$", "用户代码片段"),
                (r"^(sessions?|conversations?|chats?|threads?)$", "会话记录（聊天历史）"),
                (r"^(tasks?|runs?|jobs?)$", "任务运行记录"),
                (r"^(projects?|workspaces?|repos?)$", "项目/工作区目录"),
                (r"^(extensions?|plugins?)$", "已安装插件（删除会丢失插件）"),
                (r"^(skills?|prompts?|rules?)$", "技能/提示词定义"),
                (r"^(agents?|mcp)$", "智能体/MCP 配置"),
                (r"^(models?|manifests|modelfiles)$", "模型文件/清单（删除需重新下载）"),
                (r"^blobs?$", "二进制数据块（模型或缓存分片）"),
                (r"^hub$", "模型缓存（Hugging Face 等）"),
                (r"^(caches?|cacheddata|cachedprofilesdata|cachestorage)$", "缓存数据（程序会自动重建）"),
                (r"^code cache$", "脚本字节码缓存"),
                (r"^(gpucache|shadercache|gpu cache)$", "GPU 着色器缓存"),
                (r"^(local storage|session storage|blob storage|database storage|websql)$", "网页内核本地存储"),
                (r"^(leveldb|indexeddb)$", "本地数据库（键值/索引）"),
                (r"^(logs?|log files?)$", "运行日志（排查问题用）"),
                (r"^(crashpad|crashes|crashdumps?|minidumps?)$", "崩溃转储（崩溃时才产生）"),
                (r"^(tmp|temp|temporary)$", "临时文件（可随时清理）"),
                (r"^(update|updates|updater|pending)$", "自动更新缓存/更新程序"),
                (r"^(telemetry|metrics|analytics|usage)$", "使用统计缓存"),
                (r"^(daemon|ipc|run|sockets?)$", "后台服务运行数据"),
                (r"^(service worker|serviceworker)$", "离线缓存数据"),
                (r"^(js|pycache|__pycache__)$", "代码字节码缓存"),
                (r"^\.git$", "版本库元数据"),
                (r"^(user|users)$", "用户配置目录"),
                (r"^(state|states|storage)$", "运行状态数据"),
                (r"^(workers?|child processes)$", "后台工作进程数据"),
            ];
            RAW.iter().map(|(p, d)| (re(p), *d)).collect()
        },
        file_vscdb: re(r"\.vscdb$"),
        file_db: re(r"\.(db|sqlite3?)$"),
        file_log: re(r"\.(log|jsonl)$"),
        file_lock: re(r"\.lock$"),
        file_sock: re(r"\.sock$"),
        file_backup: re(r"\.backup$"),
        file_config: re(r"\.(json|jsonc|ya?ml|toml|ini|cfg)$"),

        safe_container: re(r"^(cache|caches|temp|tmp|crashpad|crash|logs?$|gpucache|cachedata|cachedextensionvsixs|code\s*cache|codecache)$"),
        date_dir: re(r"^\d{4}-\d{2}-\d{2}$"),
        install_residue: re(r"^(hooks?_env|install(er)?|startup|installer\.log|register\.log)$"),
        sandbox: re(r"^(sandbox|telemetry|perf|diagnostic|diag)$"),
        webview: re(r"webview|web-crawler|browser-runtime"),
        thumb: re(r"thumbnail|manifest|snapshot.*cache|file.?tree"),
        marketplace: re(r"marketplace|connectors.*sources|extension.*download|plugin.*download"),
        backup_suffix: re(r"\.backup$|\.bak$|\.old$|\.old\."),
        old_log: re(r"\.old\.log$|\.old\.jsonl$|\.old\.txt$"),
        db_backup: re(r"\.db\.backup$|\.db-$"),
        runtime: re(r"binaries|runtime|native.runtime|embedded|uv\.exe|python3|^(app|resources|dist|out)$"),
        plugin_body: re(r"^(extensions|plugins|skills?|builtin)$"),
        state_store: re(r"workspaceStorage|globalStorage|sessions?|projects$|ModularData"),

        hash_name: re(r"^[0-9a-f]{16,}$"),
        plugin_name: re(r"^[^\.]+\.[^\.]+$"),
        session_parent: re(r"^(sessions?|conversations?|chats?|threads?|tasks?|runs?)$"),

        macro_re: re(r"%([^%]+)%"),
    })
}

// ============================================================
// 基础工具函数
// ============================================================

/// 体积格式化：与 Helpers.ps1 的 Format-FileSize 保持一致
pub fn format_size(bytes: u64) -> String {
    if bytes == 0 {
        return "0 B".to_string();
    }
    const UNITS: [&str; 6] = ["B", "KB", "MB", "GB", "TB", "PB"];
    let mut val = bytes as f64;
    let mut idx = 0usize;
    while val >= 1024.0 && idx < UNITS.len() - 1 {
        val /= 1024.0;
        idx += 1;
    }
    if idx == 0 {
        format!("{} B", val.round() as i64)
    } else {
        // PowerShell 版是 "$([math]::Round($val, 2)) $unit"，double 的默认 ToString
        // 会去掉末尾的 0（1.00 → "1"、204.50 → "204.5"），这里保持一致
        let rounded = (val * 100.0).round() / 100.0;
        format!("{} {}", rounded, UNITS[idx])
    }
}

fn days_since(t: SystemTime, now: SystemTime) -> i64 {
    match now.duration_since(t) {
        Ok(d) => (d.as_secs_f64() / 86_400.0).round() as i64,
        Err(_) => 0,
    }
}

/// PowerShell 5.1 的 ConvertTo-Json 会把 DateTime 序列化成微软旧版 JSON 日期格式，
/// 即 "/Date(1794360258033)/"。探针为了能与基线逐字段比对，沿用同一格式；
/// 正式 Tauri 版应改用 ISO 8601（前端不需要再解析这种遗留格式）。
fn iso_date_string(t: SystemTime) -> String {
    // 正式版统一输出 ISO 8601（UTC），前端直接 new Date() 即可
    let dt: chrono::DateTime<chrono::Utc> = t.into();
    dt.to_rfc3339_opts(chrono::SecondsFormat::Secs, true)
}

fn risk_sort(assessment: &str) -> i32 {
    match assessment {
        "safe" => 0,
        "safe-but-check" => 1,
        "warning" => 2,
        "unknown" => 3,
        "danger" => 4,
        _ => 5,
    }
}

/// Windows：通过文件属性判断重解析点（含 junction / symlink）
#[cfg(windows)]
fn is_reparse_point(md: &fs::Metadata) -> bool {
    use std::os::windows::fs::MetadataExt;
    const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x400;
    md.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT != 0
}

#[cfg(not(windows))]
fn is_reparse_point(md: &fs::Metadata) -> bool {
    md.file_type().is_symlink()
}

/// 读取目录元数据；失败返回 None（对应 PowerShell 的 SilentlyContinue）
fn meta(path: &Path) -> Option<fs::Metadata> {
    fs::symlink_metadata(path).ok()
}

/// 递归统计体积：不跟随链接，避免 junction/symlink 造成的环与重复计数
pub fn path_size(path: &Path) -> u64 {
    let md = match meta(path) {
        Some(m) => m,
        None => return 0,
    };
    if !md.is_dir() {
        return md.len();
    }
    let mut total = 0u64;
    let mut stack: Vec<PathBuf> = vec![path.to_path_buf()];
    while let Some(dir) = stack.pop() {
        let entries = match fs::read_dir(&dir) {
            Ok(e) => e,
            Err(_) => continue,
        };
        for entry in entries.flatten() {
            let p = entry.path();
            let emd = match meta(&p) {
                Some(m) => m,
                None => continue,
            };
            if is_reparse_point(&emd) {
                // 链接（junction / symlink）本身不计体积：与 PowerShell 版
                // Get-ChildItem -Recurse -File 的行为一致，也避免穿透到已转移的真实数据
                continue;
            }
            if emd.is_dir() {
                stack.push(p);
            } else {
                total += emd.len();
            }
        }
    }
    total
}

/// 解析 %NAME% 环境变量宏
fn resolve_macros(raw: &str) -> String {
    if raw.is_empty() {
        return String::new();
    }
    let expanded = rules()
        .macro_re
        .replace_all(raw, |caps: &regex::Captures| {
            let name = &caps[1];
            env_value(name).unwrap_or_else(|| caps[0].to_string())
        })
        .to_string();
    // tools.json 里的路径按 Windows 习惯使用反斜杠；Unix 下必须转成 `/`，
    // 否则会被当成一个包含 `\` 的文件名，扫描结果永远为空。
    if cfg!(windows) {
        expanded
    } else {
        expanded.replace('\\', "/")
    }
}

/// 对外暴露的路径模板展开（%VAR% 宏），语义与扫描一致；规则文件页等外部模块复用
pub fn expand_path(raw: &str) -> String {
    resolve_macros(raw)
}

#[cfg(windows)]
fn env_value(name: &str) -> Option<String> {
    // PowerShell 版按 User → Machine → Process 顺序查找；
    // 探针只读 Process 域，进程环境已继承用户与系统变量，结果等价。
    env::var(name).ok().filter(|v| !v.is_empty())
}

#[cfg(target_os = "macos")]
fn env_value(name: &str) -> Option<String> {
    if let Ok(v) = env::var(name) {
        if !v.is_empty() {
            return Some(v);
        }
    }
    // 过渡期兜底：正式版由 schema v2 的 {home}/{appdata}/{cache} 宏定义，不沿用 Windows 变量名
    let home = env::var("HOME").ok()?;
    match name {
        "USERPROFILE" => Some(home),
        "APPDATA" => Some(format!("{home}/Library/Application Support")),
        "LOCALAPPDATA" => Some(format!("{home}/Library/Caches")),
        _ => None,
    }
}

#[cfg(all(not(windows), not(target_os = "macos")))]
fn env_value(name: &str) -> Option<String> {
    if let Ok(v) = env::var(name) {
        if !v.is_empty() {
            return Some(v);
        }
    }
    let home = env::var("HOME").ok()?;
    let xdg_config = env::var("XDG_CONFIG_HOME").unwrap_or_else(|_| format!("{home}/.config"));
    let xdg_cache = env::var("XDG_CACHE_HOME").unwrap_or_else(|_| format!("{home}/.cache"));
    match name {
        "USERPROFILE" => Some(home),
        "APPDATA" => Some(xdg_config),
        "LOCALAPPDATA" => Some(xdg_cache),
        _ => None,
    }
}

// ============================================================
// 路径语义解释（对应 Get-PathDescription）
// ============================================================

fn path_description(name: &str, full_path: &Path, is_dir: bool) -> Option<String> {
    if name.is_empty() {
        return None;
    }
    let n = name.to_lowercase();
    let r = rules();

    for (re, desc) in &r.knowledge {
        if re.is_match(&n) {
            return Some((*desc).to_string());
        }
    }

    // 16 位以上十六进制目录名 = 哈希目录，按父级类型给出更准确的解释
    if is_dir && r.hash_name.is_match(&n) {
        let parent = full_path
            .parent()
            .and_then(|p| p.file_name())
            .map(|s| s.to_string_lossy().to_lowercase())
            .unwrap_or_default();
        let text = if parent == "workspacestorage" {
            "工作区数据（对应一个打开过的项目）"
        } else if parent == "snapshots" || parent == "snapshot" {
            "会话快照（对应一次 AI 对话）"
        } else if r.session_parent.is_match(&parent) {
            "会话数据（对应一次对话）"
        } else if parent == "history" {
            "文件历史版本（对应一个原文件）"
        } else {
            "哈希命名的数据目录（通常对应一个项目或会话）"
        };
        return Some(text.to_string());
    }

    if !is_dir {
        let text = if n == "settings.json" {
            "应用设置"
        } else if n == "keybindings.json" {
            "快捷键配置"
        } else if n == "workspace.json" {
            "工作区定义（记录对应的项目路径）"
        } else if n == "entries.json" {
            "编辑历史索引"
        } else if r.file_vscdb.is_match(&n) {
            "状态数据库（会话、最近项目等）"
        } else if r.file_db.is_match(&n) {
            "数据库文件"
        } else if r.file_log.is_match(&n) {
            "日志文件"
        } else if r.file_lock.is_match(&n) {
            "锁文件（程序运行时存在）"
        } else if r.file_sock.is_match(&n) {
            "进程通信套接字"
        } else if r.file_backup.is_match(&n) {
            "备份文件"
        } else if r.file_config.is_match(&n) {
            "配置文件"
        } else {
            return None;
        };
        return Some(text.to_string());
    }

    None
}

// ============================================================
// 关联反显（对应 Get-PathAssociation）
// ============================================================

/// 把 file:/// 形式的 URI 还原成本地路径
fn convert_from_file_uri(uri: &str) -> Option<String> {
    if uri.is_empty() {
        return None;
    }
    let body = if let Some(rest) = uri.strip_prefix("file://") {
        rest
    } else if let Some(rest) = uri.strip_prefix("file:") {
        rest
    } else {
        uri
    };
    let decoded = percent_decode(body);
    if cfg!(windows) {
        // Windows：去掉前导斜杠后统一用反斜杠（file:///C:/x → C:\x）
        let p = decoded.trim_start_matches('/').replace('/', "\\");
        if p.is_empty() {
            return None;
        }
        Some(p)
    } else {
        // macOS / Linux：保留绝对路径的前导斜杠
        Some(decoded)
    }
}

/// 最小可用的百分号解码（仅处理 %XX，足够解析编辑器写入的 file URI）
fn percent_decode(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out: Vec<u8> = Vec::with_capacity(bytes.len());
    let mut i = 0usize;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            let hex = std::str::from_utf8(&bytes[i + 1..i + 3]).ok();
            if let Some(v) = hex.and_then(|h| u8::from_str_radix(h, 16).ok()) {
                out.push(v);
                i += 3;
                continue;
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).to_string()
}

/// 读取 JSON 文件并取第一个存在的键值（字符串）
fn read_json_string(path: &Path, keys: &[&str]) -> Option<String> {
    let raw = fs::read_to_string(path).ok()?;
    // PowerShell 版对超大文件直接跳过，这里沿用同样的体积约束（200KB / 500KB 由调用方控制）
    let val: serde_json::Value = serde_json::from_str(raw.trim_start_matches('\u{feff}')).ok()?;
    for k in keys {
        if let Some(v) = val.get(*k) {
            if let Some(s) = v.as_str() {
                if !s.is_empty() {
                    return Some(s.to_string());
                }
            }
        }
    }
    None
}

fn path_association(full_path: &Path, name: &str, is_dir: bool) -> Option<String> {
    if !is_dir {
        return None;
    }
    let r = rules();
    let parent = full_path
        .parent()
        .and_then(|p| p.file_name())
        .map(|s| s.to_string_lossy().to_lowercase())
        .unwrap_or_default();

    if parent == "workspacestorage" {
        let wf = full_path.join("workspace.json");
        if let Some(md) = meta(&wf) {
            if md.len() > 0 && md.len() < 200 * 1024 {
                if let Some(raw) = read_json_string(&wf, &["folder", "workspace", "configuration"]) {
                    if let Some(p) = convert_from_file_uri(&raw) {
                        return Some(format!("关联项目：{p}"));
                    }
                }
            }
        }
        return None;
    }

    if parent == "history" {
        let ef = full_path.join("entries.json");
        if let Some(md) = meta(&ef) {
            if md.len() > 0 && md.len() < 500 * 1024 {
                if let Some(raw) = read_json_string(&ef, &["resource"]) {
                    if let Some(p) = convert_from_file_uri(&raw) {
                        return Some(format!("原文件：{p}"));
                    }
                }
            }
        }
        return None;
    }

    if parent == "globalstorage" && r.plugin_name.is_match(name) {
        return Some(format!("插件「{name}」的数据"));
    }

    if r.session_parent.is_match(&parent) {
        for f in ["session.json", "meta.json", "index.json", "info.json"] {
            let fp = full_path.join(f);
            if let Some(md) = meta(&fp) {
                if md.len() > 0 && md.len() < 200 * 1024 {
                    if let Some(title) = read_json_string(&fp, &["title", "name", "subject", "summary", "query"]) {
                        return Some(format!("关联会话/任务：{title}"));
                    }
                }
                // 与 PowerShell 版一致：只尝试第一个存在的元数据文件
                break;
            }
        }
    }

    None
}

// ============================================================
// 风险评估（对应 Invoke-AssessCleanability）
// ============================================================

fn assess(name: &str, size: u64, last_write: Option<SystemTime>, is_dir: bool, now: SystemTime) -> Assessment {
    let _ = is_dir; // 与 PowerShell 版一致：当前规则不区分目录/文件类型
    let n = name.to_lowercase();
    let days = last_write.map(|t| days_since(t, now)).unwrap_or(0);
    let ext = Path::new(name)
        .extension()
        .map(|e| format!(".{}", e.to_string_lossy().to_lowercase()))
        .unwrap_or_default();
    let r = rules();

    // RULE 1：路径/名称模式匹配（最高置信度）

    if r.safe_container.is_match(&n) {
        let mut reason = String::from("标准缓存/日志目录名");
        if days < 1 {
            reason.push_str("（刚修改过，可能正在被使用）");
        }
        return Assessment::new("safe", "high", &reason, "可安全删除，应用会自动重建");
    }

    if r.date_dir.is_match(&n) {
        if days > 7 {
            return Assessment::new(
                "safe",
                "high",
                &format!("{days} 天前的历史日志目录"),
                "删除后释放空间，当前会话不受影响",
            );
        } else if days > 1 {
            return Assessment::new(
                "safe-but-check",
                "medium",
                &format!("{days} 天前的日志目录"),
                "大概率安全，但 App 可能仍在引用",
            );
        }
        return Assessment::new(
            "warning",
            "high",
            "今日或昨日的日志",
            "App 正在运行时会持续写入，建议先关闭 App",
        );
    }

    if r.install_residue.is_match(&n) {
        let mut reason = String::from("安装/初始化残留");
        if days > 30 {
            reason.push_str(&format!("（{days} 天前，确定废弃）"));
        }
        return Assessment::new("safe", "high", &reason, "安装完成后不再需要");
    }

    if r.sandbox.is_match(&n) {
        return Assessment::new(
            "safe",
            "medium",
            "临时运行环境/遥测数据",
            "清理后可能丢失沙箱快照",
        );
    }

    if r.webview.is_match(&n) {
        if days > 14 {
            return Assessment::new(
                "safe",
                "high",
                &format!("内嵌浏览器会话缓存（两周没用）"),
                "删除会清除内嵌浏览器状态，但自动重建",
            );
        }
        return Assessment::new(
            "safe-but-check",
            "medium",
            "内嵌浏览器会话缓存",
            "删除会清除内嵌浏览器状态，但自动重建",
        );
    }

    if name.eq_ignore_ascii_case("Partitions") {
        return Assessment::new("unknown", "low", "Partitions 容器", "请看内部子目录");
    }

    if r.thumb.is_match(&n) {
        return Assessment::new(
            "safe",
            "medium",
            "缩略图/文件树缓存",
            "清理后重新索引",
        );
    }

    if r.marketplace.is_match(&n) {
        if days > 30 {
            return Assessment::new(
                "safe",
                "high",
                "扩展/连接器下载缓存（一个月未更新）",
                "删除后会重新下载，但需要联网",
            );
        }
        return Assessment::new(
            "safe-but-check",
            "medium",
            "扩展/连接器下载缓存",
            "删除后会重新下载，但需要联网",
        );
    }

    if r.backup_suffix.is_match(&n) {
        return Assessment::new(
            "safe",
            "high",
            "备份/旧版本副本",
            "已被新版本替代，可安全删除",
        );
    }

    // RULE 2：文件扩展名匹配

    if r.old_log.is_match(&n) {
        let mut reason = String::from("轮转的旧日志文件");
        if days > 30 {
            reason.push_str(&format!("（{days} 天前，绝对安全）"));
        }
        return Assessment::new("safe", "high", &reason, "已被当前 .log 替代，可删");
    }

    if ext == ".log" || ext == ".jsonl" {
        if days < 1 {
            return Assessment::new(
                "warning",
                "high",
                "今日活跃日志",
                "App 正在运行，日志被锁定无法删除",
            );
        } else if days < 7 {
            return Assessment::new(
                "safe-but-check",
                "medium",
                &format!("{days} 天前的日志"),
                "大概率安全，但 App 可能仍在写",
            );
        }
        return Assessment::new("safe", "high", &format!("{days} 天前的旧日志"), "完全安全删除");
    }

    if matches!(
        ext.as_str(),
        ".json" | ".jsonc" | ".js" | ".ts" | ".jsx" | ".tsx" | ".md" | ".txt" | ".yaml" | ".yml"
    ) {
        if days > 60 {
            return Assessment::new(
                "safe-but-check",
                "medium",
                "60 天未修改的配置/源码文件",
                "极大概率是废弃版本，但确认后再删",
            );
        }
        return Assessment::new(
            "warning",
            "high",
            "App 配置/状态文件",
            "删除可能导致 App 重置或功能失效",
        );
    }

    if ext == ".wal" || ext == ".shm" {
        if days > 1 {
            return Assessment::new(
                "safe",
                "medium",
                "SQLite 运行时日志（App 已关闭多天）",
                "关闭 App 后可删除；App 运行时删除可能报错",
            );
        }
        return Assessment::new(
            "safe-but-check",
            "medium",
            "SQLite 运行时日志",
            "关闭 App 后可删除；App 运行时删除可能报错",
        );
    }

    if ext == ".db" || ext == ".sqlite" || ext == ".sqlite3" {
        return Assessment::new(
            "warning",
            "high",
            "SQLite 数据库",
            "包含 AI 会话/状态。建议用 VACUUM 压缩而非删除整个文件。",
        );
    }

    if r.db_backup.is_match(&n) {
        return Assessment::new("safe", "high", "数据库备份副本", "已被当前 .db 替代");
    }

    // RULE 2.5：结构性危险项（修改时间不影响危险性，必须早于时间启发式）

    if r.runtime.is_match(&n) {
        return Assessment::new(
            "danger",
            "high",
            "App 核心运行时/本体",
            "删除会导致 App 无法启动或卸载功能组件",
        );
    }

    if r.plugin_body.is_match(&n) {
        return Assessment::new(
            "danger",
            "high",
            "插件/扩展本体",
            "删除后功能消失，App 会尝试重装但需要联网",
        );
    }

    if r.state_store.is_match(&n) {
        return Assessment::new(
            "warning",
            "high",
            "AI 会话/项目状态存储",
            "删除会丢失对话历史或重置项目状态",
        );
    }

    // RULE 3：修改时间启发式

    if days > 90 {
        return Assessment::new(
            "safe-but-check",
            "medium",
            &format!("{days} 天未修改"),
            "极大概率安全，但先确认不是你刻意保留的",
        );
    }

    if days > 30 {
        return Assessment::new("safe-but-check", "medium", &format!("{days} 天未修改"), "大概率安全");
    }

    // RULE 4：兜底

    if size == 0 {
        return Assessment::new(
            "safe",
            "medium",
            "空文件（0 B）",
            "内容已清空或从未写入，直接删除",
        );
    }

    if size < 1024 * 1024 {
        return Assessment::new(
            "safe-but-check",
            "low",
            &format!("小文件（{}），未匹配到已知类型", format_size(size)),
            "请查看名称后决定是否删除",
        );
    }

    Assessment::new(
        "safe-but-check",
        "low",
        &format!("目录/文件（{}），未匹配到已知类型", format_size(size)),
        "请查看内部内容后决定是否删除",
    )
}

// ============================================================
// 安装检测（对应 Test-ToolInstalled）
// ============================================================

fn command_exists(cmd: &str) -> bool {
    if cmd.is_empty() {
        return false;
    }
    let direct = Path::new(cmd);
    if direct.is_absolute() {
        return direct.is_file();
    }
    let path = match env::var("PATH") {
        Ok(p) => p,
        Err(_) => return false,
    };
    let pathext = env::var("PATHEXT").unwrap_or_else(|_| ".EXE;.CMD;.BAT;.COM".to_string());
    let exts: Vec<String> = pathext
        .split(';')
        .filter(|s| !s.is_empty())
        .map(|s| s.to_lowercase())
        .collect();
    for dir in env::split_paths(&path) {
        let base = dir.join(cmd);
        if exts.is_empty() && base.is_file() {
            return true;
        }
        for ext in &exts {
            let candidate = dir.join(format!("{cmd}{ext}"));
            if candidate.is_file() {
                return true;
            }
        }
    }
    false
}

pub fn tool_installed(tool: &ToolDef) -> bool {
    for check in &tool.install_checks {
        let p = resolve_macros(&check.path);
        if p.is_empty() {
            continue;
        }
        match check.kind.as_str() {
            "directory" => {
                if Path::new(&p).is_dir() {
                    return true;
                }
            }
            "file" => {
                if Path::new(&p).is_file() {
                    return true;
                }
            }
            "command" => {
                if command_exists(&p) {
                    return true;
                }
            }
            _ => {}
        }
    }
    false
}

// ============================================================
// 扫描主流程（对应 Scan-AIToolStorage + Get-ItemDetail）
// ============================================================

/// 与 PowerShell 版一致：在 tools.json 定义之外，自动发现语义目录作为补充扫描点
const SEMANTIC_DIRS: &[(&str, &str)] = &[
    ("workspaceStorage", "工作区状态（项目 Workspaces）"),
    ("globalStorage", "插件数据（Extension Data）"),
    ("History", "编辑历史（File History）"),
    ("sessions", "会话记录（Sessions）"),
    ("conversations", "会话记录（Conversations）"),
    ("chats", "聊天记录（Chats）"),
    ("tasks", "任务记录（Tasks）"),
    ("projects", "项目目录（Projects）"),
    ("workspaces", "工作区（Workspaces）"),
];

fn make_item(
    path: &Path,
    name: String,
    is_dir: bool,
    size: u64,
    last_write: Option<SystemTime>,
    now: SystemTime,
    tool_id: &str,
    parent_name: &str,
    purpose: String,
) -> ScanItem {
    let a = assess(&name, size, last_write, is_dir, now);
    ScanItem {
        path: path.to_string_lossy().to_string(),
        description: path_description(&name, path, is_dir),
        related_to: path_association(path, &name, is_dir),
        name,
        kind: if is_dir { "DIR".to_string() } else { "FILE".to_string() },
        size_bytes: size,
        size_human: format_size(size),
        last_write: last_write.map(iso_date_string),
        days_old: last_write.map(|t| days_since(t, now)).unwrap_or(0),
        tool_id: tool_id.to_string(),
        parent_name: parent_name.to_string(),
        purpose,
        assessment: a.assessment.to_string(),
        confidence: a.confidence.to_string(),
        reason: a.reason,
        suggestion: a.suggestion,
        risk_sort: risk_sort(a.assessment),
    }
}

/// 收集目录下的子项；只对 safe 且大于 5MB 的容器继续深入（与 PowerShell 版一致）
fn collect_children(
    resolved: &Path,
    tool_id: &str,
    purpose: &str,
    base_name: &str,
    depth: i32,
    max_depth: i32,
    now: SystemTime,
    out: &mut Vec<ScanItem>,
) {
    let entries = match fs::read_dir(resolved) {
        Ok(e) => e,
        Err(_) => return,
    };
    // PowerShell Get-ChildItem 在 NTFS 上按名称返回；显式排序保证两平台输出顺序一致
    let mut paths: Vec<PathBuf> = entries.flatten().map(|e| e.path()).collect();
    paths.sort_by_key(|p| p.file_name().map(|n| n.to_string_lossy().to_lowercase()).unwrap_or_default());

    for path in paths {
        let md = match meta(&path) {
            Some(m) => m,
            None => continue,
        };
        let is_dir = md.is_dir();
        let size = path_size(&path);
        let last_write = md.modified().ok();
        let name = path
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .unwrap_or_default();

        let item = make_item(
            &path,
            name.clone(),
            is_dir,
            size,
            last_write,
            now,
            tool_id,
            base_name,
            format!("{purpose} > {name}"),
        );

        let recurse = is_dir
            && depth < max_depth
            && item.assessment == "safe"
            && size > 5 * 1024 * 1024
            && !is_reparse_point(&md);

        out.push(item);

        if recurse {
            collect_children(&path, tool_id, &format!("{purpose} > {name}"), &name, depth + 1, max_depth, now, out);
        }
    }
}

pub fn scan_tool(tool: &ToolDef, now: SystemTime, out: &mut Vec<ScanItem>) {
    // 1) 展开 paths.json 中定义的路径
    let mut path_defs: Vec<PathDef> = tool.paths.clone();

    // 1.1) 临时目录并入扫描：归类为「临时文件」，风险缺省取 safe-but-check
    //      （与 paths 去重，避免同一目录扫两次）
    let mut defined: std::collections::HashSet<String> = path_defs
        .iter()
        .map(|pd| resolve_macros(&pd.resolve).to_lowercase())
        .filter(|s| !s.is_empty())
        .collect();
    for tp in &tool.temp_paths {
        let resolved = resolve_macros(&tp.resolve);
        if resolved.is_empty() || !defined.insert(resolved.to_lowercase()) {
            continue;
        }
        let mut pd = tp.clone();
        if pd.name.trim().is_empty() {
            pd.name = "临时文件".to_string();
        }
        if pd.risk.trim().is_empty() {
            pd.risk = "safe-but-check".to_string();
        }
        path_defs.push(pd);
    }

    // 2) 自动发现语义目录（workspaceStorage / globalStorage / History ...）
    let mut known: std::collections::HashSet<String> = std::collections::HashSet::new();
    for pd in &path_defs {
        let rp = resolve_macros(&pd.resolve);
        if !rp.is_empty() {
            known.insert(rp.to_lowercase());
        }
    }
    for pd in &tool.paths {
        let root = resolve_macros(&pd.resolve);
        if root.is_empty() || !Path::new(&root).exists() {
            continue;
        }
        for base in [PathBuf::from(&root), Path::new(&root).join("User")] {
            for (dir, label) in SEMANTIC_DIRS {
                let cand = base.join(dir);
                if !cand.is_dir() {
                    continue;
                }
                let key = cand.to_string_lossy().to_lowercase();
                if known.contains(&key) {
                    continue;
                }
                known.insert(key);
                path_defs.push(PathDef {
                    name: (*label).to_string(),
                    kind: "directory".to_string(),
                    resolve: cand.to_string_lossy().to_string(),
                    risk: "warning".to_string(),
                    note: "项目/任务/会话类目录，建议只查看，不要整体删除".to_string(),
                });
            }
        }
    }

    // 3) 逐个路径定义扫描
    for pd in &path_defs {
        let resolved = resolve_macros(&pd.resolve);
        if resolved.is_empty() {
            continue;
        }
        let resolved_path = PathBuf::from(&resolved);
        let md = match meta(&resolved_path) {
            Some(m) => m,
            None => continue,
        };
        let is_dir = md.is_dir();
        let total = path_size(&resolved_path);
        let last_write = md.modified().ok();
        let leaf = resolved_path
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .unwrap_or_else(|| resolved.clone());

        let top = assess(&leaf, total, last_write, is_dir, now);

        // 容器条目：整体评级直接取 tools.json 中的 risk
        let risk = if pd.risk.is_empty() { "unknown" } else { pd.risk.as_str() };
        out.push(ScanItem {
            path: resolved.clone(),
            name: leaf.clone(),
            kind: "DIR".to_string(),
            size_bytes: total,
            size_human: format_size(total),
            last_write: last_write.map(iso_date_string),
            days_old: last_write.map(|t| days_since(t, now)).unwrap_or(0),
            tool_id: tool.id.clone(),
            parent_name: String::new(),
            purpose: pd.name.clone(),
            description: path_description(&leaf, &resolved_path, true),
            related_to: None,
            assessment: risk.to_string(),
            confidence: "high".to_string(),
            reason: format!("容器目录 — {}", top.reason),
            suggestion: pd.note.clone(),
            risk_sort: risk_sort(risk),
        });

        // danger 且体积大的顶层路径：只给直接子项摘要（最多 20 项），不再深入
        if pd.risk == "danger" && total > 100 * 1024 * 1024 {
            let mut children: Vec<PathBuf> = match fs::read_dir(&resolved_path) {
                Ok(e) => e.flatten().map(|x| x.path()).collect(),
                Err(_) => continue,
            };
            children.sort_by_key(|p| p.file_name().map(|n| n.to_string_lossy().to_lowercase()).unwrap_or_default());
            for child in children.into_iter().take(20) {
                let cmd = match meta(&child) {
                    Some(m) => m,
                    None => continue,
                };
                let c_is_dir = cmd.is_dir();
                let name = child
                    .file_name()
                    .map(|n| n.to_string_lossy().to_string())
                    .unwrap_or_default();
                let size = path_size(&child);
                out.push(make_item(
                    &child,
                    name.clone(),
                    c_is_dir,
                    size,
                    cmd.modified().ok(),
                    now,
                    &tool.id,
                    &leaf,
                    format!("{} > {}", pd.name, name),
                ));
            }
            continue;
        }

        // 普通路径：递归到 MaxDepth=2，仅深入 safe 且大于 5MB 的容器
        collect_children(&resolved_path, &tool.id, &pd.name, &pd.name, 1, 2, now, out);
    }
}



// ============================================================
// 对外 API：供 Tauri 应用（以及 CLI 探针）调用
// ============================================================

/// 工具摘要：列表页只需要这些字段，避免把全部路径定义传给前端
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ToolSummary {
    pub id: String,
    pub name: String,
    pub category: String,
    pub platforms: Vec<String>,
    pub installed: bool,
    pub path_count: usize,
    /// 工具根目录（第一个 directory 型安装检测路径展开），用于「转移」预填；取不到为 None
    pub root_path: Option<String>,
}

/// 读取并解析 tools.json（自动去掉 BOM）
pub fn load_database(path: &Path) -> Result<ToolDatabase, String> {
    let raw = fs::read_to_string(path).map_err(|e| format!("读取 {} 失败：{e}", path.display()))?;
    parse_database(&raw).map_err(|e| format!("{}：{e}", path.display()))
}

/// 从 JSON 文本解析数据库（内置/自定义 tools.json 共用）
pub fn parse_database(raw: &str) -> Result<ToolDatabase, String> {
    serde_json::from_str(raw.trim_start_matches('\u{feff}'))
        .map_err(|e| format!("解析工具库失败：{e}"))
}

/// 合并自定义工具到基础库
pub fn merge_database(base: &mut ToolDatabase, extra: ToolDatabase) {
    base.tools.extend(extra.tools);
    // 自定义层也允许携带常用 Skill 清单；未携带时保留下层
    if !extra.common_skills.is_empty() {
        base.common_skills = extra.common_skills;
    }
}

/// 生成工具列表摘要
pub fn list_tools(db: &ToolDatabase) -> Vec<ToolSummary> {
    db.tools
        .iter()
        .map(|t| ToolSummary {
            id: t.id.clone(),
            name: t.name.clone(),
            category: t.category.clone(),
            platforms: t.platforms.clone(),
            installed: tool_installed(t),
            path_count: t.paths.len(),
            root_path: t
                .install_checks
                .iter()
                .find(|c| c.kind == "directory")
                .map(|c| expand_path(&c.path))
                .filter(|p| !p.trim().is_empty() && !p.contains('%')),
        })
        .collect()
}

/// 扫描单个工具
pub fn scan_tool_items(tool: &ToolDef) -> Vec<ScanItem> {
    let mut out = Vec::new();
    scan_tool(tool, SystemTime::now(), &mut out);
    out
}

/// 扫描选中的工具：每完成一个工具回调一次，便于前端流式渲染
pub fn scan_selected<F>(
    db: &ToolDatabase,
    ids: &[String],
    cancel: &std::sync::atomic::AtomicBool,
    mut on_tool: F,
) -> Vec<ScanItem>
where
    F: FnMut(&ToolDef, &[ScanItem]),
{
    use std::sync::atomic::Ordering;
    let now = SystemTime::now();
    let mut all = Vec::new();
    for tool in &db.tools {
        if !ids.is_empty() && !ids.iter().any(|id| id == &tool.id) {
            continue;
        }
        if cancel.load(Ordering::Relaxed) {
            break;
        }
        let mut items = Vec::new();
        scan_tool(tool, now, &mut items);
        on_tool(tool, &items);
        all.extend(items);
    }
    all
}

// ============================================================
// 单元测试：规则一致性用测试锁住，后续改动跑 cargo test 即可
// ============================================================

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    #[test]
    fn temp_paths_are_grouped_as_temp_and_need_confirmation() {
        let dir = std::env::temp_dir().join(format!("aisk-temp-{}", std::process::id()));
        let tmp = dir.join("tmp-cache");
        fs::create_dir_all(&tmp).unwrap();
        fs::write(tmp.join("a.bin"), vec![0u8; 2048]).unwrap();

        let tool = ToolDef {
            id: "probe".to_string(),
            name: "Probe".to_string(),
            category: String::new(),
            platforms: Vec::new(),
            install_checks: Vec::new(),
            paths: Vec::new(),
            temp_paths: vec![PathDef {
                name: String::new(), // 留空应自动归为「临时文件」
                kind: "directory".to_string(),
                resolve: tmp.to_string_lossy().to_string(),
                risk: String::new(), // 留空应默认 safe-but-check
                note: String::new(),
            }],
            rules_files: Vec::new(),
            skill_tips: Vec::new(),
            related_links: Vec::new(),
        };
        let items = scan_tool_items(&tool);
        let hit = items
            .iter()
            .find(|i| i.path.eq_ignore_ascii_case(&tmp.to_string_lossy()))
            .expect("临时目录应出现在扫描结果中");
        assert_eq!(hit.purpose, "临时文件");
        assert_eq!(hit.assessment, "safe-but-check");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn tool_without_temp_paths_produces_no_temp_items() {
        let dir = std::env::temp_dir().join(format!("aisk-notemp-{}", std::process::id()));
        let root = dir.join("root");
        fs::create_dir_all(&root).unwrap();

        let tool = ToolDef {
            id: "probe2".to_string(),
            name: "Probe2".to_string(),
            category: String::new(),
            platforms: Vec::new(),
            install_checks: Vec::new(),
            paths: vec![PathDef {
                name: "Home".to_string(),
                kind: "directory".to_string(),
                resolve: root.to_string_lossy().to_string(),
                risk: "danger".to_string(),
                note: String::new(),
            }],
            temp_paths: Vec::new(),
            rules_files: Vec::new(),
            skill_tips: Vec::new(),
            related_links: Vec::new(),
        };
        let items = scan_tool_items(&tool);
        assert!(items.iter().all(|i| i.purpose != "临时文件"));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn size_format_matches_powershell() {
        assert_eq!(format_size(0), "0 B");
        assert_eq!(format_size(512), "512 B");
        assert_eq!(format_size(1024), "1 KB");
        assert_eq!(format_size(1536), "1.5 KB");
        assert_eq!(format_size(204 * 1024 + 512), "204.5 KB");
        assert_eq!(format_size(1024 * 1024), "1 MB");
        assert_eq!(format_size(3 * 1024 * 1024 * 1024), "3 GB");
    }

    #[test]
    fn cache_dirs_are_safe() {
        let now = SystemTime::now();
        let old = now - Duration::from_secs(10 * 86_400);
        for name in ["GPUCache", "Code Cache", "logs", "Cache"] {
            assert_eq!(assess(name, 1024, Some(old), true, now).assessment, "safe", "{name}");
        }
        // 原版规则里是 cachedata（少一个 d），CachedData 命不中，会落到兜底的
        // safe-but-check —— 探针保持与 PowerShell 版一致，不"顺手修好"
        assert_eq!(
            assess("CachedData", 1024, Some(old), true, now).assessment,
            "safe-but-check"
        );
    }

    #[test]
    fn structural_danger_beats_time_heuristic() {
        let now = SystemTime::now();
        let ancient = now - Duration::from_secs(400 * 86_400);
        for name in ["binaries", "runtime", "extensions", "plugins"] {
            assert_eq!(assess(name, 1024, Some(ancient), true, now).assessment, "danger", "{name}");
        }
    }

    #[test]
    fn session_state_is_warning() {
        let now = SystemTime::now();
        let fresh = now - Duration::from_secs(3600);
        assert_eq!(assess("workspaceStorage", 2048, Some(fresh), true, now).assessment, "warning");
        assert_eq!(assess("sessions", 2048, Some(fresh), true, now).assessment, "warning");
    }

    #[test]
    fn stale_unknown_is_safe_but_check() {
        let now = SystemTime::now();
        let old = now - Duration::from_secs(100 * 86_400);
        assert_eq!(assess("some-blob-dir", 4096, Some(old), true, now).assessment, "safe-but-check");
    }

    #[test]
    fn description_hits_knowledge_rules() {
        let p = Path::new(r"C:\x\workspaceStorage");
        assert_eq!(
            path_description("workspaceStorage", p, true).as_deref(),
            Some("各项目工作区状态（每个子目录对应一个打开过的项目）")
        );
        assert_eq!(
            path_description("state.vscdb", Path::new(r"C:\x\state.vscdb"), false).as_deref(),
            Some("状态数据库（会话、最近项目等）")
        );
        assert!(path_description("unknown-name", Path::new(r"C:\x\unknown-name"), true).is_none());
    }

    #[test]
    fn hash_dir_uses_parent_semantics() {
        let p = Path::new(r"C:\x\workspaceStorage\0123456789abcdef0123");
        assert_eq!(
            path_description("0123456789abcdef0123", p, true).as_deref(),
            Some("工作区数据（对应一个打开过的项目）")
        );
    }

    #[test]
    fn file_uri_conversion() {
        let got = convert_from_file_uri("file:///d%3A/gitee/ai-spaceKeeper");
        assert!(got.is_some());
        if cfg!(windows) {
            assert_eq!(got.unwrap(), r"d:\gitee\ai-spaceKeeper");
        }
    }
}
