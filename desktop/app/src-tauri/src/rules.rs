//! 规则与技能页数据源：按工具枚举 tools.json 里声明的规则文件在本机的真实状态。
//! 只读：不创建、修改、删除任何规则文件，不请求管理员权限。

use serde::Serialize;
use std::fs;
use std::path::Path;
use std::time::SystemTime;

use spacekeeper_core as core;

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RuleFileStatus {
    pub name: String,
    /// 展开后的绝对路径
    pub path: String,
    pub purpose: String,
    /// 未配置时的指导说明（去哪里创建）
    pub guide: String,
    pub exists: bool,
    pub is_dir: bool,
    pub size_human: String,
    pub last_write: Option<String>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SkillTipView {
    pub name: String,
    pub purpose: String,
    pub how_to: String,
    pub link: Option<String>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RelatedLinkView {
    pub name: String,
    pub url: String,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RuleToolReport {
    pub tool_id: String,
    pub tool_name: String,
    pub installed: bool,
    pub rule_files: Vec<RuleFileStatus>,
    pub skill_tips: Vec<SkillTipView>,
    pub related_links: Vec<RelatedLinkView>,
}

fn iso_local(t: SystemTime) -> String {
    let dt: chrono::DateTime<chrono::Local> = t.into();
    dt.format("%Y-%m-%d %H:%M:%S").to_string()
}

/// 把一条声明展开成本机真实状态；宏展开失败或路径不存在时 exists = false
fn rule_file_status(rf: &core::RuleFileDef) -> RuleFileStatus {
    let expanded = core::expand_path(&rf.path);
    let resolvable = !expanded.trim().is_empty() && !expanded.contains('%');
    let path = if resolvable { expanded } else { rf.path.clone() };
    let md = if resolvable {
        fs::symlink_metadata(Path::new(&path)).ok()
    } else {
        None
    };
    let (exists, is_dir, size_human, last_write) = match &md {
        Some(m) => {
            let is_dir = m.is_dir();
            let size = if is_dir {
                core::path_size(Path::new(&path))
            } else {
                m.len()
            };
            (true, is_dir, core::format_size(size), m.modified().ok().map(iso_local))
        }
        None => (false, false, String::new(), None),
    };
    RuleFileStatus {
        name: if rf.name.trim().is_empty() { path.clone() } else { rf.name.clone() },
        path,
        purpose: rf.purpose.clone(),
        guide: rf.guide.clone(),
        exists,
        is_dir,
        size_human,
        last_write,
    }
}

/// 生成全部有声明的工具报告；未声明 rulesFiles / skillTips / relatedLinks 的工具直接跳过
pub fn list_rule_files(db: &core::ToolDatabase) -> Vec<RuleToolReport> {
    let mut out = Vec::new();
    for tool in &db.tools {
        if tool.rules_files.is_empty()
            && tool.skill_tips.is_empty()
            && tool.related_links.is_empty()
        {
            continue;
        }
        out.push(RuleToolReport {
            tool_id: tool.id.clone(),
            tool_name: tool.name.clone(),
            installed: core::tool_installed(tool),
            rule_files: tool.rules_files.iter().map(rule_file_status).collect(),
            skill_tips: tool
                .skill_tips
                .iter()
                .map(|s| SkillTipView {
                    name: s.name.clone(),
                    purpose: s.purpose.clone(),
                    how_to: s.how_to.clone(),
                    link: s.link.clone(),
                })
                .collect(),
            related_links: tool
                .related_links
                .iter()
                .map(|l| RelatedLinkView {
                    name: l.name.clone(),
                    url: l.url.clone(),
                })
                .collect(),
        });
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use spacekeeper_core::{RelatedLinkDef, RuleFileDef, SkillTipDef, ToolDatabase, ToolDef};
    use std::path::PathBuf;

    fn probe_tool(
        root: &PathBuf,
        rules: Vec<RuleFileDef>,
        tips: Vec<SkillTipDef>,
        links: Vec<RelatedLinkDef>,
    ) -> ToolDef {
        ToolDef {
            id: "probe".to_string(),
            name: "Probe".to_string(),
            category: String::new(),
            platforms: Vec::new(),
            install_checks: vec![core::InstallCheck {
                kind: "directory".to_string(),
                path: root.to_string_lossy().to_string(),
            }],
            paths: Vec::new(),
            temp_paths: Vec::new(),
            rules_files: rules,
            skill_tips: tips,
            related_links: links,
        }
    }

    #[test]
    fn reports_real_file_state() {
        let dir = std::env::temp_dir().join(format!("aisk-rules-{}", std::process::id()));
        let present = dir.join("present.md");
        fs::create_dir_all(&dir).unwrap();
        fs::write(&present, "0123456789").unwrap();

        let tool = probe_tool(
            &dir,
            vec![
                RuleFileDef {
                    name: "present".to_string(),
                    path: present.to_string_lossy().to_string(),
                    purpose: "t".to_string(),
                    guide: "g".to_string(),
                },
                RuleFileDef {
                    name: "missing".to_string(),
                    path: dir.join("missing.md").to_string_lossy().to_string(),
                    purpose: "t".to_string(),
                    guide: "g".to_string(),
                },
            ],
            vec![],
            vec![],
        );
        let db = ToolDatabase { tools: vec![tool], common_skills: Vec::new() };
        let reports = list_rule_files(&db);
        assert_eq!(reports.len(), 1, "有声明的工具应输出报告");
        assert!(reports[0].installed, "installChecks 指向存在的目录应判定已安装");
        let rf = &reports[0].rule_files;
        assert_eq!(rf.len(), 2);
        assert!(rf[0].exists && !rf[0].is_dir);
        assert_eq!(rf[0].size_human, "10 B");
        assert!(rf[0].last_write.is_some());
        assert!(!rf[1].exists && rf[1].size_human.is_empty());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn tools_without_declarations_are_skipped() {
        let dir = std::env::temp_dir().join(format!("aisk-rules2-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let tool = probe_tool(&dir, vec![], vec![], vec![]);
        let db = ToolDatabase { tools: vec![tool], common_skills: Vec::new() };
        assert!(list_rule_files(&db).is_empty(), "未声明的工具不应出现在报告里");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn directory_rules_report_dir_flag_and_size() {
        let dir = std::env::temp_dir().join(format!("aisk-rules3-{}", std::process::id()));
        let rules_dir = dir.join("rules");
        fs::create_dir_all(rules_dir.join("a")).unwrap();
        fs::write(rules_dir.join("a").join("x.md"), "abcd").unwrap();

        let tool = probe_tool(
            &dir,
            vec![RuleFileDef {
                name: "rules".to_string(),
                path: rules_dir.to_string_lossy().to_string(),
                purpose: String::new(),
                guide: String::new(),
            }],
            vec![SkillTipDef {
                name: "tip".to_string(),
                purpose: "p".to_string(),
                how_to: "h".to_string(),
                link: None,
            }],
            vec![],
        );
        let db = ToolDatabase { tools: vec![tool], common_skills: Vec::new() };
        let r = list_rule_files(&db);
        assert!(r[0].rule_files[0].exists && r[0].rule_files[0].is_dir);
        assert_eq!(r[0].rule_files[0].size_human, "4 B");
        assert_eq!(r[0].skill_tips[0].name, "tip");
        assert!(r[0].skill_tips[0].link.is_none());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn missing_install_dir_marks_not_installed() {
        let tool = probe_tool(
            &PathBuf::from("Z:\\__aisk_not_exist__"),
            vec![RuleFileDef {
                name: "something".to_string(),
                path: "Z:\\__aisk_not_exist__\\rules.md".to_string(),
                purpose: String::new(),
                guide: String::new(),
            }],
            vec![],
            vec![],
        );
        let db = ToolDatabase { tools: vec![tool], common_skills: Vec::new() };
        let r = list_rule_files(&db);
        assert_eq!(r.len(), 1);
        assert!(!r[0].installed);
        assert!(!r[0].rule_files[0].exists);
    }

    #[test]
    fn userprofile_template_expands() {
        let st = rule_file_status(&RuleFileDef {
            name: "claude.md".to_string(),
            path: "%USERPROFILE%\\.claude\\CLAUDE.md".to_string(),
            purpose: String::new(),
            guide: String::new(),
        });
        assert!(!st.path.contains('%'), "宏应被展开：{}", st.path);
        assert!(st.path.contains(".claude"));
    }

    #[test]
    fn related_links_are_reported_and_alone_tool_kept() {
        let dir = std::env::temp_dir().join(format!("aisk-rules4-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let tool = probe_tool(
            &dir,
            vec![],
            vec![],
            vec![RelatedLinkDef {
                name: "Rules 说明".to_string(),
                url: "https://example.com/rules".to_string(),
            }],
        );
        let db = ToolDatabase { tools: vec![tool], common_skills: Vec::new() };
        let r = list_rule_files(&db);
        assert_eq!(r.len(), 1, "仅声明 relatedLinks 的工具也应输出报告");
        assert!(r[0].rule_files.is_empty());
        assert_eq!(r[0].related_links.len(), 1);
        assert_eq!(r[0].related_links[0].url, "https://example.com/rules");
        let _ = fs::remove_dir_all(&dir);
    }
}
