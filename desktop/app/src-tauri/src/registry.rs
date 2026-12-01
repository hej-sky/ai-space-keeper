// 注册表残留扫描与清理（仅 Windows，范围严格受限）
// 设计要点：
//   1. 只读三个「卸载项」根键，不碰 HKEY_CLASSES_ROOT / 服务 / COM / 策略 / 自启动等系统范围；
//   2. 白名单来自工具库（tools.json）：只有 DisplayName 能对上某个工具名才算候选；
//   3. 残留判定只看 spacekeeper_core::tool_installed()，绝不看 InstallLocation
//      （本机实测 WorkBuddy 的 InstallLocation 就是空的，用它判定必然误伤）；
//   4. 删除粒度是整键，清理前必须先用 reg export 备份，备份失败则跳过该键、绝不删除；
//   5. 解析 / 名称匹配 / 键合法性校验都是纯函数，单测不接触真实注册表。
#[cfg(any(windows, test))]
use std::collections::HashMap;

use serde::{Deserialize, Serialize};
use tauri::AppHandle;

#[cfg(any(windows, test))]
use spacekeeper_core as core;

/// 命中的注册表残留项
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RegistryResidue {
    /// 形如 HKEY_LOCAL_MACHINE\SOFTWARE\...\Uninstall\{GUID}
    pub key_path: String,
    pub display_name: String,
    pub version: String,
    pub publisher: String,
    /// 命中的工具库 id
    pub tool_id: String,
}

/// 清理结果汇总
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RegistryCleanReport {
    pub removed: usize,
    pub failed: usize,
    pub backup_dir: String,
    /// 每个键一行中文结果，如 "WorkBuddy — 已删除（备份：xxx.reg）"
    pub details: Vec<String>,
}

/// 非 Windows 平台的统一提示
#[cfg(not(windows))]
const UNSUPPORTED: &str = "当前平台暂不支持注册表清理";

// ============================================================
// 命令
// ============================================================
/// 扫描注册表残留（只读）：只返回「能识别归属 + 对应工具已卸载」的卸载项
#[tauri::command]
pub async fn scan_registry_residue(app: AppHandle) -> Result<Vec<RegistryResidue>, String> {
    tauri::async_runtime::spawn_blocking(move || scan_blocking(&app))
        .await
        .map_err(|e| format!("注册表扫描线程异常：{e}"))?
}

/// 清理注册表残留：先备份再整键删除
#[tauri::command]
pub async fn clean_registry_residue(
    app: AppHandle,
    keys: Vec<String>,
) -> Result<RegistryCleanReport, String> {
    tauri::async_runtime::spawn_blocking(move || clean_blocking(&app, keys))
        .await
        .map_err(|e| format!("注册表清理线程异常：{e}"))?
}

#[cfg(windows)]
fn scan_blocking(app: &AppHandle) -> Result<Vec<RegistryResidue>, String> {
    // 工具库与 lib.rs 同源：内置 tools.json + 用户自定义工具
    let db = crate::load_database(app)?;
    // 安装状态只算一次，避免每个注册表项都去探一遍磁盘
    let mut installed: HashMap<String, bool> = HashMap::new();
    for tool in &db.tools {
        installed.insert(tool.id.clone(), core::tool_installed(tool));
    }

    let raw = run_powershell(UNINSTALL_INVENTORY_SCRIPT)?;
    Ok(build_residue(parse_entries(&raw)?, &db.tools, &installed))
}

#[cfg(not(windows))]
fn scan_blocking(_app: &AppHandle) -> Result<Vec<RegistryResidue>, String> {
    Err(UNSUPPORTED.to_string())
}

#[cfg(windows)]
fn clean_blocking(app: &AppHandle, keys: Vec<String>) -> Result<RegistryCleanReport, String> {
    use std::path::PathBuf;

    if keys.is_empty() {
        return Err("没有选择要清理的注册表项".to_string());
    }
    // 先整体校验：只要有一个键不合法就整体拒绝，绝不放行到删除阶段
    let mut targets: Vec<String> = Vec::new();
    for raw in &keys {
        let key = validate_key(raw)?;
        if !targets.iter().any(|k| k.eq_ignore_ascii_case(&key)) {
            targets.push(key);
        }
    }

    let backup_dir: PathBuf = crate::data_dir(app)?.join("backups").join("registry");
    std::fs::create_dir_all(&backup_dir).map_err(|e| format!("创建注册表备份目录失败：{e}"))?;
    let stamp = chrono::Local::now().format("%Y%m%d-%H%M%S").to_string();

    let mut removed = 0usize;
    let mut failed = 0usize;
    let mut details: Vec<String> = Vec::new();

    for key in &targets {
        let label = key_label(key);
        let is_hklm = key.to_ascii_uppercase().starts_with("HKEY_LOCAL_MACHINE");
        let backup_file = backup_dir.join(format!("{stamp}-{}.reg", safe_file_stem(&label)));

        // 第一步：备份。备份不成功就跳过，绝不在没有退路的情况下删键
        if let Err(reason) = export_key(key, &backup_file) {
            failed += 1;
            details.push(format!("{label} — 已跳过（备份失败：{reason}）"));
            continue;
        }
        let backup_name = backup_file
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .unwrap_or_default();

        // 第二步：整键删除
        match delete_key(key) {
            Ok(()) => {
                removed += 1;
                details.push(format!("{label} — 已删除（备份：{backup_name}）"));
            }
            Err(reason) => {
                failed += 1;
                let mut line = format!("{label} — 删除失败：{reason}");
                if is_hklm {
                    line.push_str("。需要以管理员身份运行才能清理 HKLM 项");
                }
                details.push(line);
            }
        }
    }

    let backup_dir_text = backup_dir.to_string_lossy().to_string();
    let report = RegistryCleanReport {
        removed,
        failed,
        backup_dir: backup_dir_text.clone(),
        details,
    };

    // 复用 lib.rs 的操作日志（operations.jsonl），与清理 / 搬家记录同格式
    crate::append_log(
        app,
        &crate::LogEntry {
            time: chrono::Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
            action: "注册表清理".to_string(),
            target: if targets.len() > 1 {
                format!("{} 等 {} 个注册表键", targets[0], targets.len())
            } else {
                targets[0].clone()
            },
            size_human: "0 B".to_string(),
            result: if failed == 0 { "成功" } else { "部分失败" }.to_string(),
            detail: format!(
                "已删除 {removed} 项，失败 {failed} 项；备份目录：{backup_dir_text}"
            ),
            tool_id: String::new(),
        },
    );

    Ok(report)
}

#[cfg(not(windows))]
fn clean_blocking(_app: &AppHandle, _keys: Vec<String>) -> Result<RegistryCleanReport, String> {
    Err(UNSUPPORTED.to_string())
}

// ============================================================
// 白名单：只允许三个「卸载项」根键
// 其余（HKEY_CLASSES_ROOT、服务、COM、策略、自启动等）既不会出现在这里，
// 也会在 validate_key 里被显式拒绝。
// ============================================================
#[cfg(any(target_os = "windows", test))]
const ALLOWED_UNINSTALL_ROOTS: [&str; 3] = [
    "HKEY_LOCAL_MACHINE\\SOFTWARE\\MICROSOFT\\WINDOWS\\CURRENTVERSION\\UNINSTALL",
    "HKEY_LOCAL_MACHINE\\SOFTWARE\\WOW6432NODE\\MICROSOFT\\WINDOWS\\CURRENTVERSION\\UNINSTALL",
    "HKEY_CURRENT_USER\\SOFTWARE\\MICROSOFT\\WINDOWS\\CURRENTVERSION\\UNINSTALL",
];

/// 明确拒绝的敏感路径片段（大写比较）
#[cfg(any(target_os = "windows", test))]
const FORBIDDEN_SEGMENTS: [&str; 5] = ["SERVICES", "COM", "POLICIES", "RUN", "RUNONCE"];

// ============================================================
// PowerShell 清单脚本
// ============================================================
/// 只读枚举三个卸载项根键，输出 JSON（字段 keyPath/displayName/version/publisher）。
/// 注意：属性名故意用小驼峰，Rust 侧按同名反序列化；显式转字符串避免 null 差异。
#[cfg(windows)]
const UNINSTALL_INVENTORY_SCRIPT: &str = r#"
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$roots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
)
$items = New-Object System.Collections.ArrayList
foreach ($root in $roots) {
    if (-not (Test-Path -LiteralPath $root)) { continue }
    foreach ($child in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
        $props = Get-ItemProperty -LiteralPath $child.PSPath -ErrorAction SilentlyContinue
        if ($null -eq $props) { continue }
        $name = [string]$props.DisplayName
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        $null = $items.Add([pscustomobject]@{
            keyPath     = [string]$child.Name
            displayName = $name.Trim()
            version     = [string]$props.DisplayVersion
            publisher   = [string]$props.Publisher
        })
    }
}
[pscustomobject]@{ entries = @($items) } | ConvertTo-Json -Depth 4 -Compress
"#;

// ============================================================
// 纯函数 1：解析 PowerShell 输出
// ============================================================
#[cfg(any(target_os = "windows", test))]
#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct RawUninstallEntry {
    key_path: String,
    display_name: String,
    version: String,
    publisher: String,
}

/// 解析清单输出（纯函数）：容忍 BOM、首尾空白、单元素数组被折叠成对象、顶层直接是数组
#[cfg(any(target_os = "windows", test))]
fn parse_entries(raw: &str) -> Result<Vec<RawUninstallEntry>, String> {
    let cleaned = raw.trim_start_matches('\u{feff}').trim();
    if cleaned.is_empty() {
        return Ok(Vec::new());
    }
    let root: serde_json::Value = serde_json::from_str(cleaned)
        .map_err(|e| format!("注册表扫描结果格式异常：{e}"))?;

    let items: Vec<serde_json::Value> = match &root {
        serde_json::Value::Array(items) => items.clone(),
        other => match other.get("entries") {
            Some(serde_json::Value::Array(items)) => items.clone(),
            // 单元素时 ConvertTo-Json / PowerShell 会把数组折叠成对象
            Some(serde_json::Value::Null) | None => Vec::new(),
            Some(single) => vec![single.clone()],
        },
    };

    let mut out: Vec<RawUninstallEntry> = Vec::new();
    for item in items {
        let mut entry: RawUninstallEntry = serde_json::from_value(item)
            .map_err(|e| format!("注册表项字段缺失或格式异常：{e}"))?;
        entry.key_path = entry.key_path.trim().to_string();
        entry.display_name = entry.display_name.trim().to_string();
        entry.version = entry.version.trim().to_string();
        entry.publisher = entry.publisher.trim().to_string();
        // 没有 DisplayName 的条目无法判断归属，直接忽略
        if entry.display_name.is_empty() || entry.key_path.is_empty() {
            continue;
        }
        out.push(entry);
    }
    Ok(out)
}

// ============================================================
// 纯函数 2：工具名匹配（白名单）
// ============================================================
/// 去掉末尾一组成对括号段：`TRAE CN (User)` → `TRAE CN`、`Trae CN (国内版)` → `Trae CN`
#[cfg(any(target_os = "windows", test))]
fn strip_trailing_parens(name: &str) -> String {
    let mut cur = name.trim().to_string();
    loop {
        let text = cur.trim_end();
        let close = match text.chars().last() {
            Some(c @ (')' | '）')) => c,
            _ => return text.to_string(),
        };
        let open = if close == ')' { '(' } else { '（' };
        // 从右往左找与之配对的左括号
        let mut depth = 0i32;
        let mut cut: Option<usize> = None;
        for (idx, ch) in text.char_indices().rev() {
            if ch == close {
                depth += 1;
            } else if ch == open {
                depth -= 1;
                if depth == 0 {
                    cut = Some(idx);
                    break;
                }
            }
        }
        match cut {
            Some(idx) if idx > 0 => cur = text[..idx].trim_end().to_string(),
            _ => return text.to_string(),
        }
    }
}

/// 判断一个词是否是版本号（`5.12.1`、`v1.0.0`、`1.0-beta`、`(5.12.1)`）
#[cfg(any(target_os = "windows", test))]
fn is_version_token(token: &str) -> bool {
    let trimmed = token.trim_matches(|c| matches!(c, '(' | ')' | '（' | '）' | '[' | ']' | 'v' | 'V'));
    let mut has_digit = false;
    for ch in trimmed.chars() {
        if ch.is_ascii_digit() {
            has_digit = true;
            continue;
        }
        if matches!(ch, '.' | '-' | '_' | '+') {
            continue;
        }
        return false;
    }
    has_digit
}

/// 去掉末尾的版本号后缀：`WorkBuddy 5.12.1` → `WorkBuddy`
#[cfg(any(target_os = "windows", test))]
fn strip_version_suffix(name: &str) -> String {
    let mut words: Vec<&str> = name.split_whitespace().collect();
    while let Some(last) = words.last() {
        if is_version_token(last) {
            words.pop();
        } else {
            break;
        }
    }
    words.join(" ")
}

/// 归一化：忽略大小写与所有空白
#[cfg(any(target_os = "windows", test))]
fn normalize_name(name: &str) -> String {
    name.chars()
        .filter(|c| !c.is_whitespace())
        .flat_map(|c| c.to_lowercase())
        .collect()
}

/// 一个名字的全部归一化变体（原名 / 去括号 / 去版本 / 去括号+去版本），用于双向比较
#[cfg(any(target_os = "windows", test))]
fn name_variants(name: &str) -> Vec<String> {
    let trimmed = name.trim().to_string();
    let no_paren = strip_trailing_parens(&trimmed);
    let no_version = strip_version_suffix(&trimmed);
    let both = strip_trailing_parens(&strip_version_suffix(&no_paren));

    let mut out: Vec<String> = Vec::new();
    for raw in [trimmed, no_paren, no_version, both] {
        let key = normalize_name(&raw);
        if !key.is_empty() && !out.contains(&key) {
            out.push(key);
        }
    }
    out
}

/// 把 DisplayName 匹配到工具库里的某个工具；匹配不到返回 None。
/// 命中多个时取「命中的变体最长」的那个，避免 "Trae CN" 被 "Trae" 抢走。
#[cfg(any(target_os = "windows", test))]
fn match_tool_id(display_name: &str, tools: &[core::ToolDef]) -> Option<String> {
    let candidates = name_variants(display_name);
    let mut best: Option<(usize, String)> = None;
    for tool in tools {
        for variant in name_variants(&tool.name) {
            if !candidates.contains(&variant) {
                continue;
            }
            let better = best.as_ref().map_or(true, |(len, _)| variant.len() > *len);
            if better {
                best = Some((variant.len(), tool.id.clone()));
            }
        }
    }
    best.map(|(_, id)| id)
}

// ============================================================
// 纯函数 3：键合法性校验
// ============================================================
/// 校验并规范化待清理的键：只放行三个卸载项根键下的单个子键，其它一律 Err
#[cfg(any(target_os = "windows", test))]
fn validate_key(key: &str) -> Result<String, String> {
    let cleaned = key.trim().trim_matches('"').trim().trim_end_matches('\\');
    if cleaned.is_empty() {
        return Err("注册表键路径不能为空".to_string());
    }
    let upper = cleaned.to_ascii_uppercase();

    // 必须以三个卸载项根键之一开头（大小写不敏感，但必须是全名，不接受 HKLM/HKCU 简写）
    let mut leaf_start: Option<usize> = None;
    for root in ALLOWED_UNINSTALL_ROOTS {
        let prefix = format!("{root}\\");
        if upper.starts_with(&prefix) {
            leaf_start = Some(prefix.len());
            break;
        }
    }
    let Some(start) = leaf_start else {
        return Err(format!(
            "拒绝操作：只允许清理卸载项（Uninstall）下的注册表键，收到：{cleaned}"
        ));
    };

    if upper
        .split('\\')
        .any(|segment| FORBIDDEN_SEGMENTS.contains(&segment))
    {
        return Err(format!("拒绝操作：该键位于系统敏感范围：{cleaned}"));
    }

    let leaf = &cleaned[start..];
    if leaf.is_empty() || leaf.contains('\\') {
        return Err(format!(
            "拒绝操作：只允许清理 Uninstall 下的单个卸载项键：{cleaned}"
        ));
    }
    if leaf == "." || leaf == ".." || leaf.contains('*') || leaf.contains('?') {
        return Err(format!("拒绝操作：注册表键名不能是通配符：{cleaned}"));
    }
    Ok(cleaned.to_string())
}

/// 取键的最后一段，用于给用户看的标签
#[cfg(any(target_os = "windows", test))]
fn key_label(key: &str) -> String {
    key.rsplit('\\').next().unwrap_or(key).to_string()
}

/// 把键名安全化成文件名片段（GUID 的大括号等非法字符换成下划线）
#[cfg(any(target_os = "windows", test))]
fn safe_file_stem(label: &str) -> String {
    let mut out: String = label
        .chars()
        .map(|c| if c.is_alphanumeric() || c == '_' || c == '-' { c } else { '_' })
        .collect();
    if out.chars().count() > 60 {
        out = out.chars().take(60).collect();
    }
    if out.is_empty() {
        out = "key".to_string();
    }
    out
}

// ============================================================
// 纯函数 4：残留筛选（工具已卸载才算残留）
// ============================================================
/// 从清单里筛出残留项：键合法 → 名字命中工具库 → 该工具当前未安装
#[cfg(any(target_os = "windows", test))]
fn build_residue(
    entries: Vec<RawUninstallEntry>,
    tools: &[core::ToolDef],
    installed: &HashMap<String, bool>,
) -> Vec<RegistryResidue> {
    let mut seen: Vec<String> = Vec::new();
    let mut out: Vec<RegistryResidue> = Vec::new();
    for entry in entries {
        // 只认卸载项键，其它键即使出现也直接丢掉
        let Ok(key_path) = validate_key(&entry.key_path) else {
            continue;
        };
        if seen.iter().any(|k| k.eq_ignore_ascii_case(&key_path)) {
            continue;
        }
        let Some(tool_id) = match_tool_id(&entry.display_name, tools) else {
            continue;
        };
        seen.push(key_path.clone());
        // 关键：残留 = 工具库判定该工具未安装；不看 InstallLocation
        if installed.get(&tool_id).copied().unwrap_or(true) {
            continue;
        }
        out.push(RegistryResidue {
            key_path,
            display_name: entry.display_name,
            version: entry.version,
            publisher: entry.publisher,
            tool_id,
        });
    }
    out.sort_by(|a, b| {
        a.display_name
            .to_lowercase()
            .cmp(&b.display_name.to_lowercase())
    });
    out
}

// ============================================================
// Windows 系统调用（PowerShell / reg.exe）
// ============================================================
#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

/// 执行 PowerShell 脚本并取回标准输出
#[cfg(windows)]
fn run_powershell(script: &str) -> Result<String, String> {
    use std::process::Stdio;

    let mut cmd = std::process::Command::new("powershell");
    cmd.args([
        "-NoProfile",
        "-NonInteractive",
        "-ExecutionPolicy",
        "Bypass",
        "-Command",
        script,
    ])
    .stdout(Stdio::piped())
    .stderr(Stdio::piped());
    {
        use std::os::windows::process::CommandExt;
        // 隐藏控制台窗口，否则 GUI 会闪黑框
        cmd.creation_flags(CREATE_NO_WINDOW);
    }

    let out = cmd
        .output()
        .map_err(|e| format!("无法启动 PowerShell：{e}"))?;
    if !out.status.success() {
        let msg = String::from_utf8_lossy(&out.stderr).trim().to_string();
        return Err(format!(
            "读取注册表卸载项失败：{}",
            if msg.is_empty() {
                format!("PowerShell 退出码 {}", out.status.code().unwrap_or(-1))
            } else {
                msg
            }
        ));
    }
    Ok(String::from_utf8_lossy(&out.stdout).to_string())
}

/// 调用 reg.exe（隐藏控制台窗口）
#[cfg(windows)]
fn run_reg(args: &[&str]) -> Result<std::process::Output, String> {
    use std::process::Stdio;

    let mut cmd = std::process::Command::new("reg");
    cmd.args(args)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(CREATE_NO_WINDOW);
    }
    cmd.output().map_err(|e| format!("无法调用 reg.exe：{e}"))
}

/// 把 reg.exe 输出压成一句可展示的中文摘要。
/// reg.exe 走控制台代码页（中文系统为 GBK），UTF-8 解码常出现替换字符，这里过滤掉，
/// 彻底取不到可读内容时回落到退出码说明。
#[cfg(windows)]
fn reg_message(out: &std::process::Output) -> String {
    for raw in [&out.stderr, &out.stdout] {
        let text: String = String::from_utf8_lossy(raw)
            .chars()
            .filter(|c| *c != '\u{fffd}')
            .collect();
        let line = text.lines().map(str::trim).find(|l| !l.is_empty());
        if let Some(line) = line {
            return line.to_string();
        }
    }
    format!("reg.exe 返回退出码 {}", out.status.code().unwrap_or(-1))
}

/// reg export 备份单个键
#[cfg(windows)]
fn export_key(key: &str, file: &std::path::Path) -> Result<(), String> {
    let path = file.to_string_lossy().to_string();
    let out = run_reg(&["export", key, &path, "/y"])?;
    if !out.status.success() {
        return Err(reg_message(&out));
    }
    // reg export 偶发「退出码 0 但文件没落盘」，补一次存在性校验
    if !file.is_file() {
        return Err("备份文件没有生成".to_string());
    }
    Ok(())
}

/// reg delete 整键删除
#[cfg(windows)]
fn delete_key(key: &str) -> Result<(), String> {
    let out = run_reg(&["delete", key, "/f"])?;
    if out.status.success() {
        return Ok(());
    }
    Err(reg_message(&out))
}

// ============================================================
// 单元测试（全部纯函数，不访问真实注册表）
// ============================================================
#[cfg(test)]
mod tests {
    use super::*;

    /// 工具库里的真实名字（含中英文混排），用于验证白名单匹配
    fn library() -> core::ToolDatabase {
        core::parse_database(crate::BUILTIN_TOOLS).expect("内置工具库应能解析")
    }

    #[test]
    fn matches_tool_names_ignoring_case_space_and_version() {
        let db = library();
        // 版本号后缀 + 大小写
        assert_eq!(
            match_tool_id("WorkBuddy 5.12.1", &db.tools).as_deref(),
            Some("workbuddy")
        );
        // 括号后缀（(User)）与中文括号（(国内版)）都要能对上
        assert_eq!(
            match_tool_id("TRAE CN (User)", &db.tools).as_deref(),
            Some("trae-cn")
        );
        // 不属于任何工具的条目不能被命中
        assert_eq!(match_tool_id("Some Random App", &db.tools), None);
        // 具体名字不能被更短的同类名抢走
        assert_eq!(
            match_tool_id("Cursor", &db.tools).as_deref(),
            Some("cursor")
        );
    }

    #[test]
    fn accepts_only_single_uninstall_item_keys() {
        // 三个允许的根键都要放行
        let hkcu = r"HKEY_CURRENT_USER\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{11111111-2222-3333-4444-555555555555}";
        assert!(validate_key(hkcu).is_ok());
        let hklm = r"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\WorkBuddy";
        assert!(validate_key(hklm).is_ok());
        let wow = r"HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\{ABCDEF01-2345-6789-ABCD-EF0123456789}";
        assert!(validate_key(wow).is_ok());
        // 末尾多一个反斜杠、带引号也要能规范化
        let quoted = format!("\"{hklm}\\\\\"");
        assert_eq!(validate_key(&quoted).unwrap(), hklm);

        // 通配符、多级子键、空键名都要拒
        let wildcard = r"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*";
        assert!(validate_key(wildcard).is_err());
        let nested = r"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Foo\Bar";
        assert!(validate_key(nested).is_err());
        assert!(validate_key("   ").is_err());
    }

    #[test]
    fn rejects_keys_outside_uninstall_scope() {
        // 类注册、服务、自启动、COM 等系统范围一律拒绝
        for key in [
            r"HKEY_CLASSES_ROOT\CLSID\{00000000-0000-0000-0000-000000000000}",
            r"HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\Spooler",
            r"HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Run",
            r"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Run",
            r"HKEY_CURRENT_USER\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer",
            r"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Foo\Services\Bar",
            r"HKEY_USERS\.DEFAULT\SOFTWARE\Anything",
        ] {
            let err = validate_key(key).expect_err(&format!("应拒绝：{key}"));
            assert!(!err.is_empty(), "错误信息不能为空");
        }
    }

    #[test]
    fn parses_output_with_bom_and_folded_single_entry() {
        // 真实输出可能：带 BOM、首尾空白、单元素数组被折叠成对象
        let single = r#"{"entries":{"keyPath":"HKEY_CURRENT_USER\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\WorkBuddy","displayName":" WorkBuddy 5.12.1 ","version":"5.12.1","publisher":" WorkBuddy Inc. "}}"#;
        let raw = format!("\u{feff}  {single}  ");
        let entries = parse_entries(&raw).expect("带 BOM 的折叠输出应解析成功");
        assert_eq!(entries.len(), 1);
        assert_eq!(
            entries[0].key_path,
            r"HKEY_CURRENT_USER\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\WorkBuddy"
        );
        assert_eq!(entries[0].display_name, "WorkBuddy 5.12.1");
        assert_eq!(entries[0].version, "5.12.1");
        assert_eq!(entries[0].publisher, "WorkBuddy Inc.");

        // 顶层直接是数组也要能吃
        let array = r#"[{"keyPath":"HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\A","displayName":"Cursor"}]"#;
        assert_eq!(parse_entries(array).unwrap().len(), 1);

        // 空输出视为没有条目，而不是报错
        assert!(parse_entries("   ").unwrap().is_empty());
        assert!(parse_entries(r#"{"entries":[]}"#).unwrap().is_empty());
        // 彻底不是 JSON 才报错
        assert!(parse_entries("not json").is_err());
    }

    #[test]
    fn ignores_entries_without_display_name() {
        let raw = r#"{"entries":[
            {"keyPath":"HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\A"},
            {"keyPath":"HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\B","displayName":"   "},
            {"keyPath":"HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\C","displayName":"Cursor","version":"1.2.3"}
        ]}"#;
        let entries = parse_entries(raw).expect("缺少 DisplayName 的条目应被忽略而不是报错");
        assert_eq!(entries.len(), 1);
        assert_eq!(entries[0].display_name, "Cursor");
    }

    #[test]
    fn keeps_only_entries_whose_tool_is_not_installed() {
        let db = core::parse_database(
            r#"{"tools":[
                {"id":"workbuddy","name":"WorkBuddy"},
                {"id":"cursor","name":"Cursor"}
            ]}"#,
        )
        .expect("测试用工具库应能解析");

        let mut installed: HashMap<String, bool> = HashMap::new();
        installed.insert("workbuddy".to_string(), false); // 已卸载 → 残留
        installed.insert("cursor".to_string(), true); // 还装着 → 不是残留

        let entry = |leaf: &str, name: &str| RawUninstallEntry {
            key_path: format!(
                r"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{leaf}"
            ),
            display_name: name.to_string(),
            version: String::new(),
            publisher: String::new(),
        };

        let residues = build_residue(
            vec![
                entry("{AAAA}", "WorkBuddy 5.12.1"),
                entry("{BBBB}", "Cursor"),
                entry("{CCCC}", "Some Random App"),
                // 重复键只保留一条
                entry("{AAAA}", "WorkBuddy 5.12.1"),
                // 非卸载项键必须被丢掉（哪怕名字命中工具库）
                RawUninstallEntry {
                    key_path: r"HKEY_LOCAL_MACHINE\SOFTWARE\Vendor\WorkBuddy".to_string(),
                    display_name: "WorkBuddy".to_string(),
                    version: String::new(),
                    publisher: String::new(),
                },
            ],
            &db.tools,
            &installed,
        );

        assert_eq!(residues.len(), 1, "只应留下已卸载工具的卸载项");
        assert_eq!(residues[0].tool_id, "workbuddy");
        assert_eq!(residues[0].display_name, "WorkBuddy 5.12.1");
        assert!(residues[0].key_path.ends_with(r"Uninstall\{AAAA}"));
    }
}
