//! 扫描建议（AI 建议 v1）：纯本地规则引擎。
//! 输入一次扫描结果，输出 3~5 条中文建议；不联网、不引入新的风险等级。
//! 空结果或全部为危险项时走中性提示，不编造建议。

use serde::Serialize;
use std::collections::HashMap;

use crate::ScanItem;

const MB: u64 = 1024 * 1024;

/// 一条建议。kind 用于前端配色与图标：
/// clean=可安全清理 / confirm=建议确认 / move=可搬家 / caution=注意事项 / info=中性提示
#[derive(Debug, Clone, Serialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Suggestion {
    pub kind: String,
    pub text: String,
}

fn suggestion(kind: &str, text: String) -> Suggestion {
    Suggestion {
        kind: kind.to_string(),
        text,
    }
}

/// 生成建议。tool_names：toolId → 中文名（文案里优先显示工具中文名）。
pub fn generate_suggestions(
    items: &[ScanItem],
    tool_names: &HashMap<String, String>,
) -> Vec<Suggestion> {
    if items.is_empty() {
        return Vec::new();
    }
    let name_of = |id: &str| -> String {
        let n = tool_names.get(id).cloned().unwrap_or_else(|| id.to_string());
        if n.trim().is_empty() {
            id.to_string()
        } else {
            n
        }
    };

    let mut out: Vec<Suggestion> = Vec::new();

    // 1) 可安全清理的大头（最多 2 条，≥100MB）
    let mut cleanable: Vec<&ScanItem> = items
        .iter()
        .filter(|i| i.assessment == "safe" && !i.path.is_empty())
        .collect();
    cleanable.sort_by(|a, b| b.size_bytes.cmp(&a.size_bytes));
    for it in cleanable.iter().take(2) {
        if it.size_bytes >= 100 * MB {
            out.push(suggestion(
                "clean",
                format!(
                    "{} 的「{}」占用 {}，可安全清理",
                    name_of(&it.tool_id),
                    it.name,
                    it.size_human
                ),
            ));
        }
    }

    // 2) 建议确认的大头（1 条，≥200MB）
    if let Some(it) = items
        .iter()
        .filter(|i| i.assessment == "safe-but-check" && !i.path.is_empty())
        .max_by_key(|i| i.size_bytes)
    {
        if it.size_bytes >= 200 * MB {
            out.push(suggestion(
                "confirm",
                format!(
                    "{} 的「{}」占用 {}，建议确认内容后再清理",
                    name_of(&it.tool_id),
                    it.name,
                    it.size_human
                ),
            ));
        }
    }

    // 3) 可搬家提示（危险项顶层容器 ≥500MB，最多 1 条）
    if let Some(it) = items
        .iter()
        .filter(|i| i.assessment == "danger" && i.parent_name.is_empty() && !i.path.is_empty())
        .max_by_key(|i| i.size_bytes)
    {
        if it.size_bytes >= 500 * MB {
            out.push(suggestion(
                "move",
                format!(
                    "{} 的「{}」占用 {} 且请勿删除，可用「空间搬家」迁移到其他盘",
                    name_of(&it.tool_id),
                    it.name,
                    it.size_human
                ),
            ));
        }
    }

    // 4) 注意事项（需要留意的条目数量）
    let warn = items.iter().filter(|i| i.assessment == "warning").count();
    if warn > 0 {
        out.push(suggestion(
            "caution",
            format!("有 {warn} 个「需要留意」的条目（会话、历史、状态类数据），清理前请逐项确认"),
        ));
    }

    // 5) 中性兜底：没有产生任何建议时给出不误导的提示
    if out.is_empty() {
        let text = if items.iter().any(|i| i.assessment == "danger") {
            "本次扫描未发现可安全清理的条目；危险项已默认禁选，如需释放空间可使用「空间搬家」".to_string()
        } else if cleanable.is_empty() {
            "本次扫描未发现可安全清理的条目".to_string()
        } else {
            "可安全清理的条目体积都不大，暂无急需处理的项".to_string()
        };
        out.push(suggestion("info", text));
    }

    out.truncate(5);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn item(name: &str, tool: &str, assessment: &str, size: u64, parent: &str) -> ScanItem {
        ScanItem {
            path: format!(r"C:\x\{name}"),
            name: name.to_string(),
            kind: "DIR".to_string(),
            size_bytes: size,
            size_human: crate::format_size(size),
            last_write: None,
            days_old: 0,
            tool_id: tool.to_string(),
            parent_name: parent.to_string(),
            purpose: String::new(),
            description: None,
            related_to: None,
            assessment: assessment.to_string(),
            confidence: "high".to_string(),
            reason: String::new(),
            suggestion: String::new(),
            risk_sort: 0,
        }
    }

    #[test]
    fn empty_input_yields_no_suggestions() {
        let out = generate_suggestions(&[], &HashMap::new());
        assert!(out.is_empty(), "空扫描结果不应编造建议");
    }

    #[test]
    fn big_safe_item_produces_clean_suggestion() {
        let items = vec![item("Cache", "cursor", "safe", 2 * 1024 * MB, "")];
        let out = generate_suggestions(&items, &HashMap::new());
        assert!(out
            .iter()
            .any(|s| s.kind == "clean" && s.text.contains("Cache") && s.text.contains("2 GB")));
    }

    #[test]
    fn all_danger_items_get_move_suggestion() {
        let items = vec![item("models", "ollama", "danger", 800 * MB, "")];
        let out = generate_suggestions(&items, &HashMap::new());
        assert!(out.iter().any(|s| s.kind == "move" && s.text.contains("空间搬家")));
        assert!(!out.iter().any(|s| s.kind == "clean"), "全危险项不应编造可清理建议");
    }

    #[test]
    fn small_danger_items_get_neutral_hint() {
        let items = vec![item("models", "ollama", "danger", 100 * MB, "")];
        let out = generate_suggestions(&items, &HashMap::new());
        assert_eq!(out.len(), 1, "达不到搬家阈值且无可清理项时只保留中性提示");
        assert_eq!(out[0].kind, "info");
        assert!(out[0].text.contains("未发现可安全清理"));
    }

    #[test]
    fn warning_items_get_caution() {
        let items = vec![item("sessions", "cursor", "warning", 10 * MB, "")];
        let out = generate_suggestions(&items, &HashMap::new());
        assert!(out.iter().any(|s| s.kind == "caution" && s.text.contains("1 个")));
    }

    #[test]
    fn confirm_suggestion_for_big_safe_but_check() {
        let items = vec![item("History", "cursor", "safe-but-check", 300 * MB, "")];
        let out = generate_suggestions(&items, &HashMap::new());
        assert!(out.iter().any(|s| s.kind == "confirm" && s.text.contains("History")));
    }

    #[test]
    fn suggestions_capped_at_five() {
        let mut items = Vec::new();
        for i in 0..6 {
            items.push(item(&format!("cache{i}"), "cursor", "safe", 500 * MB + i, ""));
        }
        let out = generate_suggestions(&items, &HashMap::new());
        assert!(out.len() <= 5);
    }

    #[test]
    fn small_items_get_neutral_hint() {
        let items = vec![item("small", "cursor", "safe", 10 * MB, "")];
        let out = generate_suggestions(&items, &HashMap::new());
        assert!(out.iter().any(|s| s.kind == "info"), "全部条目很小时应走中性提示");
    }

    #[test]
    fn tool_name_used_in_text() {
        let mut names = HashMap::new();
        names.insert("cursor".to_string(), "Cursor".to_string());
        let items = vec![item("Cache", "cursor", "safe", 2 * 1024 * MB, "")];
        let out = generate_suggestions(&items, &names);
        assert!(out[0].text.starts_with("Cursor 的"));
    }
}
