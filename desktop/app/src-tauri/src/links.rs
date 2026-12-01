// 空间搬家 · 目录联接健康体检（只读）
// 设计要点：
//   1. 只读 operations.jsonl，不写日志、不改任何目录，纯诊断
//   2. 「读日志文本 → 记录列表」与「判定单条状态」拆成独立函数，便于单测
//   3. 同一原位置以日志里最后一条记录为准；还原后视为已解除，不再列出
use std::collections::HashMap;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use tauri::{AppHandle, Manager};

use crate::transfer;

// 与 lib.rs 里写日志时使用的 action 字面量保持一致
const ACTION_MOVE: &str = "搬家";
const ACTION_LINK: &str = "建链";
const ACTION_RESTORE: &str = "还原";

// 状态值（前端据此着色）
const STATUS_OK: &str = "ok";
const STATUS_TARGET_MISSING: &str = "targetMissing";
const STATUS_LINK_MISSING: &str = "linkMissing";
const STATUS_NOT_LINK: &str = "notLink";

/// 单条搬家的当前健康状态
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LinkDiagnosis {
    /// 原位置（应为目录联接）
    pub link_path: String,
    /// 搬家后的目标目录
    pub target_path: String,
    /// ok / targetMissing / linkMissing / notLink
    pub status: String,
    /// 可直接展示给用户的中文说明
    pub detail: String,
    /// 日志里的时间，取不到则为 None
    pub moved_at: Option<String>,
}

/// 操作日志一行（只取诊断需要的字段，其余字段自动忽略）
#[derive(Debug, Clone, Deserialize)]
struct LogLine {
    #[serde(default)]
    time: String,
    #[serde(default)]
    action: String,
    #[serde(default)]
    target: String,
    #[serde(default)]
    detail: String,
}

/// 一条有效的搬家记录
#[derive(Debug, Clone, PartialEq, Eq)]
struct LinkRecord {
    /// 原位置
    link: String,
    /// 目标目录
    target: String,
    /// 日志时间
    moved_at: Option<String>,
}

/// 每个原位置在日志里的最新结论
enum Latest {
    /// 仍在生效的搬家记录
    Linked(LinkRecord),
    /// 已还原（联接已解除），不参与体检
    Resolved,
}

// ============================================================
// 日志解析
// ============================================================

/// 解析操作日志文本，按「同一原位置取最后一条」的规则得到有效记录
fn parse_log_text(raw: &str) -> Vec<LinkRecord> {
    let mut order: Vec<Latest> = Vec::new();
    let mut index: HashMap<String, usize> = HashMap::new();

    for line in raw.lines() {
        let line = line.trim().trim_start_matches('\u{feff}');
        if line.is_empty() {
            continue;
        }
        // 坏行、非 JSON 行、缺字段的历史行一律跳过，不影响整体体检
        let entry: LogLine = match serde_json::from_str(line) {
            Ok(e) => e,
            Err(_) => continue,
        };
        let link = entry.target.trim().trim_matches('"').to_string();
        if link.is_empty() {
            continue;
        }
        let key = path_key(&link);

        match entry.action.as_str() {
            // 搬家：detail 形如「已搬到 D:\store\x（原路径保留目录联接）」
            ACTION_MOVE => {
                if let Some(target) = take_path(&entry.detail, "已搬到 ", "（原路径保留目录联接）") {
                    let rec = LinkRecord {
                        link,
                        target,
                        moved_at: opt_time(&entry.time),
                    };
                    put_record(&mut order, &mut index, key, rec);
                }
            }
            // 只建链：detail 形如「原路径已指向 D:\store\x」
            ACTION_LINK => {
                if let Some(target) = take_path(&entry.detail, "原路径已指向 ", "") {
                    let rec = LinkRecord {
                        link,
                        target,
                        moved_at: opt_time(&entry.time),
                    };
                    put_record(&mut order, &mut index, key, rec);
                }
            }
            // 还原：detail 形如「数据已从 D:\store\x 搬回原位置」，该原位置不再需要体检
            ACTION_RESTORE => match index.get(&key) {
                Some(&i) => order[i] = Latest::Resolved,
                None => {
                    index.insert(key, order.len());
                    order.push(Latest::Resolved);
                }
            },
            // 清理等无关记录
            _ => {}
        }
    }

    order
        .into_iter()
        .filter_map(|item| match item {
            Latest::Linked(rec) => Some(rec),
            Latest::Resolved => None,
        })
        .collect()
}

/// 写入记录：同一原位置后写的覆盖先写的
fn put_record(
    order: &mut Vec<Latest>,
    index: &mut HashMap<String, usize>,
    key: String,
    rec: LinkRecord,
) {
    match index.get(&key) {
        Some(&i) => order[i] = Latest::Linked(rec),
        None => {
            index.insert(key, order.len());
            order.push(Latest::Linked(rec));
        }
    }
}

/// 从 detail 里截取路径：找前缀后的内容，再截到后缀（后缀为空表示取到结尾）
fn take_path(detail: &str, prefix: &str, suffix: &str) -> Option<String> {
    let start = detail.find(prefix)? + prefix.len();
    let rest = &detail[start..];
    let value = if suffix.is_empty() {
        rest.trim()
    } else {
        rest.find(suffix).map(|i| &rest[..i]).unwrap_or(rest).trim()
    };
    if value.is_empty() {
        None
    } else {
        Some(value.to_string())
    }
}

fn opt_time(time: &str) -> Option<String> {
    let t = time.trim();
    if t.is_empty() {
        None
    } else {
        Some(t.to_string())
    }
}

/// 用于比较同类路径的键（Windows 不区分大小写，去掉结尾分隔符）
fn path_key(path: &str) -> String {
    path.trim()
        .trim_end_matches(['\\', '/'])
        .to_ascii_lowercase()
}

// ============================================================
// 状态判定
// ============================================================

/// 判定一条记录对应的目录联接现状
fn judge(link: &str, log_target: &str, moved_at: Option<String>) -> LinkDiagnosis {
    let link_path = PathBuf::from(link);
    let base = |status: &str, target: &str, detail: String| LinkDiagnosis {
        link_path: link.to_string(),
        target_path: target.to_string(),
        status: status.to_string(),
        detail,
        moved_at: moved_at.clone(),
    };

    let meta = match std::fs::symlink_metadata(&link_path) {
        Ok(m) => m,
        Err(_) => {
            return base(
                STATUS_LINK_MISSING,
                log_target,
                "原位置已不存在，可能被删除".to_string(),
            )
        }
    };

    if !transfer::is_reparse(&meta) {
        return base(
            STATUS_NOT_LINK,
            log_target,
            "原位置已不是目录联接，可能是被覆盖或还原过".to_string(),
        );
    }

    // 联接实际指向（读不到时才退回日志里记的目标）
    let real = match std::fs::read_link(&link_path) {
        Ok(p) => transfer::strip_extended(&p).to_string_lossy().to_string(),
        Err(_) => log_target.to_string(),
    };
    let real = if real.trim().is_empty() {
        log_target.to_string()
    } else {
        real
    };

    if Path::new(&real).is_dir() {
        base(STATUS_OK, &real, "目录联接正常，目标目录可访问".to_string())
    } else {
        base(
            STATUS_TARGET_MISSING,
            &real,
            format!("联接目标不可访问，盘符可能已变化：{real}"),
        )
    }
}

/// 对整份日志文本做体检（解析 + 逐条判定）
fn diagnose_text(raw: &str) -> Vec<LinkDiagnosis> {
    parse_log_text(raw)
        .into_iter()
        .map(|rec| judge(&rec.link, &rec.target, rec.moved_at))
        .collect()
}

/// 操作日志位置（只读，不创建目录；与 lib.rs 的 log_path 指向同一文件）
fn operations_log_path(app: &AppHandle) -> Result<PathBuf, String> {
    let dir = app
        .path()
        .app_data_dir()
        .map_err(|e| format!("无法定位应用数据目录：{e}"))?;
    Ok(dir.join("logs").join("operations.jsonl"))
}

/// 体检查询：返回每个空间搬家记录的当前状态
#[tauri::command]
pub async fn diagnose_links(app: AppHandle) -> Result<Vec<LinkDiagnosis>, String> {
    let log = operations_log_path(&app)?;
    // 只读诊断也要碰磁盘，放到阻塞线程池，避免卡界面
    tauri::async_runtime::spawn_blocking(move || {
        if !log.is_file() {
            return Ok(Vec::new());
        }
        let raw = std::fs::read_to_string(&log).map_err(|e| format!("读取操作记录失败：{e}"))?;
        Ok(diagnose_text(&raw))
    })
    .await
    .map_err(|e| format!("联接体检线程异常：{e}"))?
}

// ============================================================
// 单元测试
// ============================================================
#[cfg(test)]
mod tests {
    use super::*;

    fn temp_dir(tag: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("aisk-links-{tag}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn parse_log_keeps_last_record_and_drops_restored() {
        // 覆盖：无关清理记录、坏行、重复的同一对、还原记录、另一条建链记录
        let raw = concat!(
            r#"{"time":"2026-01-01T09:00:00Z","action":"清理","target":"C:\\Users\\x\\cache","sizeHuman":"1 MB","result":"成功","detail":"已移入回收站","toolId":""}"#,
            "\n",
            r#"{"time":"2026-01-01T10:00:00Z","action":"搬家","target":"C:\\Users\\x\\tool\\Cache","sizeHuman":"2 MB","result":"成功","detail":"已搬到 D:\\Store\\Cache（原路径保留目录联接）","toolId":""}"#,
            "\n",
            r#"{"time":"2026-01-01T10:05:00Z","action":"建链","target":"C:\\Users\\x\\tool\\History","sizeHuman":"3 MB","result":"成功","detail":"原路径已指向 E:\\Store\\History","toolId":""}"#,
            "\n",
            "这不是 JSON，应被跳过",
            "\n",
            r#"{"time":"2026-01-01T11:00:00Z","action":"搬家","target":"C:\\Users\\x\\tool\\Cache","sizeHuman":"2 MB","result":"成功","detail":"已搬到 F:\\Store\\Cache（原路径保留目录联接）","toolId":""}"#,
            "\n",
            r#"{"time":"2026-01-01T12:00:00Z","action":"还原","target":"C:\\Users\\x\\tool\\History","sizeHuman":"3 MB","result":"成功","detail":"数据已从 E:\\Store\\History 搬回原位置","toolId":""}"#,
            "\n",
        );

        let records = parse_log_text(raw);
        assert_eq!(records.len(), 1, "只应留下未被还原的那条：{records:?}");
        assert_eq!(records[0].link, r"C:\Users\x\tool\Cache");
        // 同一对出现两次时取后一条
        assert_eq!(records[0].target, r"F:\Store\Cache");
        assert_eq!(records[0].moved_at.as_deref(), Some("2026-01-01T11:00:00Z"));

        // 空日志 / 只有无关记录 → 空结果
        assert!(parse_log_text("").is_empty());
        assert!(parse_log_text("\n\n").is_empty());
    }

    #[cfg(windows)]
    #[test]
    fn judge_real_junction_ok_then_target_missing() {
        let base = temp_dir("junction");
        let target = base.join("store");
        let link = base.join("origin");
        std::fs::create_dir_all(&target).unwrap();
        std::fs::write(target.join("a.txt"), b"hello-aisk").unwrap();

        let out = std::process::Command::new("cmd")
            .args(["/c", "mklink", "/J"])
            .arg(&link)
            .arg(&target)
            .output()
            .expect("无法启动 mklink");
        assert!(
            out.status.success(),
            "创建目录联接失败：{}",
            String::from_utf8_lossy(&out.stderr)
        );

        let link_s = link.to_string_lossy().to_string();
        let target_s = target.to_string_lossy().to_string();

        // 正常联接 → ok
        let d = judge(&link_s, &target_s, Some("2026-01-01T10:00:00Z".into()));
        assert_eq!(d.status, STATUS_OK, "{}", d.detail);
        assert!(d.detail.contains("正常"), "应给出中文说明：{}", d.detail);
        assert!(d.target_path.to_ascii_lowercase().ends_with("store"));

        // 目标目录被删（模拟盘符消失 / 数据目录丢失）→ targetMissing
        std::fs::remove_dir_all(&target).unwrap();
        let d2 = judge(&link_s, &target_s, None);
        assert_eq!(d2.status, STATUS_TARGET_MISSING, "{}", d2.detail);
        assert!(d2.moved_at.is_none());

        let _ = std::fs::remove_dir(&link);
        let _ = std::fs::remove_dir_all(&base);
    }

    #[test]
    fn judge_plain_dir_is_not_link_and_missing_is_link_missing() {
        let base = temp_dir("plain");
        let plain = base.join("plain");
        std::fs::create_dir_all(&plain).unwrap();

        let d = judge(&plain.to_string_lossy(), r"D:\store\plain", None);
        assert_eq!(d.status, STATUS_NOT_LINK, "{}", d.detail);
        assert_eq!(d.target_path, r"D:\store\plain");

        let missing = base.join("gone");
        let d2 = judge(&missing.to_string_lossy(), r"D:\store\gone", None);
        assert_eq!(d2.status, STATUS_LINK_MISSING, "{}", d2.detail);

        let _ = std::fs::remove_dir_all(&base);
    }
}
