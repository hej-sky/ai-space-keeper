//! 工具库远程更新：拉取远端 `tools.json`，与内置库对比后由用户确认应用。
//!
//! 设计要点（对齐 update.rs）：
//! - 更新源按优先级排列：自有服务器 → Gitee 仓库回退，主源不可达自动换源；
//! - 「检查」（diff）与「应用」（落盘）拆成两个命令，应用前必须经过前端确认；
//! - 网络失败 / 格式异常不当作命令错误，而是 `status = "error"` + 可展示的中文 message；
//! - diff 与覆盖合并都是纯函数，有单测；
//! - 应用后写入应用数据目录 `remote-tools.json`，`load_database` 按
//!   「内置 → 远端覆盖 → 用户自定义」的顺序合并（用户自定义优先级最高）。

use serde::Serialize;

use spacekeeper_core::ToolDatabase;

use super::update::fetch_first_ok;

/// 工具库源，按优先级排列：服务器的 tools.json 为仓库正本原样拷贝，
/// Gitee master 与旧版 PowerShell 客户端共用，工具定义提交进 master 即可下发
const TOOL_DB_URLS: [&str; 2] = [
    "https://update.spacekeeper.cn/update/tools.json",
    "https://gitee.com/hejsky/ai-space-keeper/raw/master/app/Data/tools.json",
];
/// 与 lib.rs 使用同一相对路径（同在 src-tauri/src/ 下），二进制内只嵌入一份
pub const BUILTIN_TOOLS: &str = include_str!("../../../../app/Data/tools.json");
/// 远端工具库数量上限：超过视为异常内容，拒绝下载
const MAX_TOOLS: usize = 100;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ToolDbDiff {
    /// "upToDate" | "available" | "error"
    pub status: String,
    pub added: Vec<String>,
    pub removed: Vec<String>,
    pub changed: Vec<String>,
    pub remote_total: usize,
    pub checked_at: String,
    /// 仅 status = "error" 时有值，内容可直接展示给用户
    pub message: Option<String>,
}

impl ToolDbDiff {
    fn error(message: String) -> Self {
        Self {
            status: "error".to_string(),
            added: Vec::new(),
            removed: Vec::new(),
            changed: Vec::new(),
            remote_total: 0,
            checked_at: now_string(),
            message: Some(message),
        }
    }

    fn uptodate(remote_total: usize) -> Self {
        Self {
            status: "upToDate".to_string(),
            added: Vec::new(),
            removed: Vec::new(),
            changed: Vec::new(),
            remote_total,
            checked_at: now_string(),
            message: None,
        }
    }
}

fn now_string() -> String {
    chrono::Local::now().format("%Y-%m-%d %H:%M:%S").to_string()
}

/// 展示名：「中文名（id）」
fn display(t: &spacekeeper_core::ToolDef) -> String {
    format!("{}（{}）", t.name, t.id)
}

/// 按 id 覆盖合并：同名工具用 extra 的定义替换 base，新工具追加；
/// extra 携带常用 Skill 清单时整表覆盖，未携带则保留 base（内置）
pub fn merge_override(base: &mut ToolDatabase, extra: ToolDatabase) {
    for t in extra.tools {
        match base.tools.iter_mut().find(|b| b.id == t.id) {
            Some(slot) => *slot = t,
            None => base.tools.push(t),
        }
    }
    if !extra.common_skills.is_empty() {
        base.common_skills = extra.common_skills;
    }
}

/// 校验远端工具库：结构解析 + 基本约束，失败返回中文原因
fn validate(db: &ToolDatabase) -> Result<(), String> {
    if db.tools.is_empty() {
        return Err("远端工具库没有任何工具定义".to_string());
    }
    if db.tools.len() > MAX_TOOLS {
        return Err(format!("远端工具库包含 {} 个工具，超出合理范围", db.tools.len()));
    }
    for t in &db.tools {
        if t.id.trim().is_empty() || t.name.trim().is_empty() {
            return Err("远端工具库存在缺少 id 或名称的工具定义".to_string());
        }
    }
    Ok(())
}

/// 拉取远端工具库：主源（自有服务器）失败自动回退 Gitee
/// （同步阻塞，调用方须放在 spawn_blocking 里）
fn fetch_tool_db() -> Result<String, String> {
    fetch_first_ok(&TOOL_DB_URLS, "工具库")
}

/// 解析远端 JSON 并与内置库对比；解析/校验失败归为 error 状态
fn interpret(raw: &str) -> ToolDbDiff {
    let cleaned = raw.trim_start_matches('\u{feff}').trim();
    let remote: ToolDatabase = match spacekeeper_core::parse_database(cleaned) {
        Ok(db) => db,
        Err(_) => return ToolDbDiff::error("远端工具库格式异常，已放弃本次更新".to_string()),
    };
    if let Err(msg) = validate(&remote) {
        return ToolDbDiff::error(msg);
    }

    let builtin: ToolDatabase = spacekeeper_core::parse_database(BUILTIN_TOOLS)
        .expect("内置工具库编译期已验证，不应解析失败");

    let mut added = Vec::new();
    let mut removed = Vec::new();
    let mut changed = Vec::new();
    for r in &remote.tools {
        match builtin.tools.iter().find(|b| b.id == r.id) {
            None => added.push(display(r)),
            Some(b) => {
                // 定义有差异：序列化后逐字段对比（字段顺序不影响结果）
                let bv = serde_json::to_value(b).unwrap_or(serde_json::Value::Null);
                let rv = serde_json::to_value(r).unwrap_or(serde_json::Value::Null);
                if bv != rv {
                    changed.push(display(r));
                }
            }
        }
    }
    for b in &builtin.tools {
        if !remote.tools.iter().any(|r| r.id == b.id) {
            removed.push(display(b));
        }
    }

    if added.is_empty() && removed.is_empty() && changed.is_empty() {
        ToolDbDiff::uptodate(remote.tools.len())
    } else {
        ToolDbDiff {
            status: "available".to_string(),
            added,
            removed,
            changed,
            remote_total: remote.tools.len(),
            checked_at: now_string(),
            message: None,
        }
    }
}

#[tauri::command]
pub async fn check_tool_db_update() -> Result<ToolDbDiff, String> {
    let fetched = tauri::async_runtime::spawn_blocking(fetch_tool_db)
        .await
        .map_err(|e| format!("检查工具库更新失败：{e}"))?;
    Ok(match fetched {
        Ok(raw) => interpret(&raw),
        Err(msg) => ToolDbDiff::error(msg),
    })
}

/// 应用工具库更新：重新拉取并校验后写入 remote-tools.json
/// （apply 与 check 之间远端可能变化，落盘前必须再次校验）
#[tauri::command]
pub async fn apply_tool_db_update(app: tauri::AppHandle) -> Result<usize, String> {
    let fetched = tauri::async_runtime::spawn_blocking(fetch_tool_db)
        .await
        .map_err(|e| format!("下载工具库失败：{e}"))?;
    let raw = fetched?;
    let cleaned = raw.trim_start_matches('\u{feff}').trim().to_string();
    let db: ToolDatabase = spacekeeper_core::parse_database(&cleaned)
        .map_err(|_| "远端工具库格式异常，已放弃写入".to_string())?;
    validate(&db)?;

    let path = super::remote_tools_path(&app)?;
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir).map_err(|e| format!("创建目录失败：{e}"))?;
    }
    std::fs::write(&path, &cleaned).map_err(|e| format!("写入工具库失败：{e}"))?;
    Ok(db.tools.len())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn db_of(json: &str) -> ToolDatabase {
        spacekeeper_core::parse_database(json).expect("测试 JSON 应可解析")
    }

    #[test]
    fn builtin_parses_and_passes_validation() {
        let db = db_of(BUILTIN_TOOLS);
        assert!(validate(&db).is_ok(), "内置工具库必须通过校验");
        assert!(db.tools.len() >= 10, "内置工具库数量异常：{}", db.tools.len());
    }

    #[test]
    fn merge_override_replaces_and_appends() {
        let base_json = r#"{"tools":[{"id":"a","name":"旧A","paths":[]},{"id":"b","name":"B","paths":[]}]}"#;
        let extra_json = r#"{"tools":[{"id":"a","name":"新A","paths":[]},{"id":"c","name":"C","paths":[]}]}"#;
        let mut base = db_of(base_json);
        let extra = db_of(extra_json);
        merge_override(&mut base, extra);
        let ids: Vec<&str> = base.tools.iter().map(|t| t.id.as_str()).collect();
        assert_eq!(ids, vec!["a", "b", "c"], "新工具应追加在末尾");
        assert_eq!(base.tools[0].name, "新A", "同名工具应被覆盖");
    }

    #[test]
    fn merge_override_carries_common_skills_only_when_present() {
        let base_json = r#"{"tools":[],"commonSkills":[{"name":"内置A","intro":"","kind":"builtin","target":"a"}]}"#;
        let mut base = db_of(base_json);
        // 远端未带 commonSkills：保留内置
        merge_override(&mut base, db_of(r#"{"tools":[]}"#));
        assert_eq!(base.common_skills.len(), 1, "远端未带清单时应保留内置");
        // 远端带了：整表覆盖
        merge_override(
            &mut base,
            db_of(
                r#"{"tools":[],"commonSkills":[{"name":"远端B","intro":"","kind":"link","target":"https://example.com"}]}"#,
            ),
        );
        assert_eq!(base.common_skills.len(), 1);
        assert_eq!(base.common_skills[0].name, "远端B");
    }

    #[test]
    fn diff_detects_add_remove_change() {
        let builtin = db_of(BUILTIN_TOOLS);
        // 构造远端：删除末尾一个工具 + 改第一个工具的名称
        let mut remote = builtin.clone();
        let popped = remote.tools.pop().expect("内置库非空");
        remote.tools[0].name = "改名测试".to_string();
        let r = interpret(&serde_json::to_string(&remote).expect("序列化"));
        assert_eq!(r.status, "available");
        assert_eq!(r.removed, vec![format!("{}（{}）", popped.name, popped.id)]);
        assert_eq!(r.changed.len(), 1);
        assert!(r.changed[0].contains("改名测试"));
        assert!(r.added.is_empty());
        assert_eq!(r.remote_total, builtin.tools.len() - 1);
    }

    #[test]
    fn interpret_reports_uptodate_for_identical_db() {
        let r = interpret(BUILTIN_TOOLS);
        assert_eq!(r.status, "upToDate", "同内容对比应为无更新");
        assert_eq!(r.remote_total, db_of(BUILTIN_TOOLS).tools.len());
    }

    #[test]
    fn interpret_reports_error_for_garbage() {
        let r = interpret("not json at all");
        assert_eq!(r.status, "error");
        assert!(r.message.is_some());
        let empty = interpret(r#"{"tools":[]}"#);
        assert_eq!(empty.status, "error");
    }

    #[test]
    fn interpret_tolerates_bom() {
        let with_bom = format!("\u{feff}{}", BUILTIN_TOOLS);
        assert_eq!(interpret(&with_bom).status, "upToDate");
    }

    #[test]
    fn server_source_comes_before_repo_fallback() {
        assert_eq!(TOOL_DB_URLS.len(), 2, "工具库应有主备两个源");
        assert!(TOOL_DB_URLS[0].starts_with("https://update.spacekeeper.cn/"), "主源应为自有服务器");
        assert!(TOOL_DB_URLS[0].ends_with("/update/tools.json"));
        assert!(TOOL_DB_URLS[1].starts_with("https://gitee.com/"), "备源应为 Gitee 仓库");
        assert!(TOOL_DB_URLS[1].ends_with("/raw/master/app/Data/tools.json"));
    }
}
