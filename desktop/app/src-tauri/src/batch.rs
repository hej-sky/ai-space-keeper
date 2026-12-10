//! 批量迁移编排（迁移中心）
//!
//! 设计要点：
//!   1. **不重造单项能力**：内部直接复用 `transfer::move_with_link`，
//!      它已包含「搬移 → 校验源已清空 → 建联接 → 失败自动搬回」全套逻辑。
//!   2. **先整体体检再动手**：先把每项体积跑一遍（inspect 阶段），
//!      避免搬到第 3 项才发现目标盘不够、回滚一堆。
//!   3. **按字节加权进度**：单项进度折算进总进度，几 GB 的大项不会让
//!      进度条"前面飞快、后面龟速"。
//!   4. **失败不影响后续项**：单项失败只记录原因（并标记已回滚），
//!      队列继续；取消只在项与项之间生效（robocopy 单次搬移不可中断）。
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};

use crate::transfer;

/// 一项待迁移目录（前端传入）
#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BatchItemInput {
    /// 源目录（留在原路径作为联接位置）
    pub source: String,
    /// 目标父目录（真实数据搬到这里）
    pub target_parent: String,
    /// 语义名（如「工作区缓存 · Cursor」），空则由源目录名兜底
    #[serde(default)]
    pub name: String,
    /// 所属工具 id（写操作日志用）
    #[serde(default)]
    pub tool_id: String,
}

/// 单项状态（前端逐项渲染）
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BatchItemState {
    pub name: String,
    pub source: String,
    /// 真实数据目录（执行前为预估，执行后为实际落点）
    pub target: String,
    pub tool_id: String,
    pub size_bytes: u64,
    pub size_human: String,
    /// pending / running / done / failed / cancelled
    pub status: String,
    /// 0-100
    pub percent: f64,
    pub error: String,
}

/// 批量进度（通过 transfer-batch-progress 事件推送）
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BatchProgress {
    /// 当前项下标（0 基）
    pub index: usize,
    pub total: usize,
    /// inspect / move / link / done
    pub phase: String,
    pub overall_percent: f64,
    pub items: Vec<BatchItemState>,
}

/// 批量结果（命令返回值）
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BatchReport {
    pub items: Vec<BatchItemState>,
    pub done: usize,
    pub failed: usize,
    pub cancelled: bool,
    /// 实际释放的原盘空间（成功项体积之和）
    pub freed_bytes: u64,
    pub freed_human: String,
}

fn fallback_name(source: &str) -> String {
    Path::new(source)
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .unwrap_or_else(|| source.to_string())
}

/// 目标路径预估：与 `move_with_link` 的「同名自动加序号」规则保持一致，
/// 仅用于执行前给用户预览真实落点。
fn predict_target(parent: &Path, source: &Path) -> String {
    let name = match source.file_name() {
        Some(n) => n.to_string_lossy().to_string(),
        None => return parent.to_string_lossy().to_string(),
    };
    let mut dest = parent.join(&name);
    let mut i = 1;
    while dest.exists() && i <= 99 {
        dest = parent.join(format!("{name} ({i})"));
        i += 1;
    }
    dest.to_string_lossy().to_string()
}

/// 执行批量迁移。`cb` 会收到每次进度快照（首帧、每项开始、进度刷新、每项结束）。
pub fn run_batch<F: FnMut(BatchProgress)>(
    inputs: Vec<BatchItemInput>,
    cancel: &AtomicBool,
    mut cb: F,
) -> BatchReport {
    let total = inputs.len();
    let mut items: Vec<BatchItemState> = inputs
        .iter()
        .map(|it| {
            let src = PathBuf::from(it.source.trim().trim_matches('"'));
            BatchItemState {
                name: if it.name.trim().is_empty() {
                    fallback_name(&it.source)
                } else {
                    it.name.clone()
                },
                source: it.source.clone(),
                target: String::new(),
                tool_id: it.tool_id.clone(),
                size_bytes: 0,
                size_human: String::new(),
                status: "pending".to_string(),
                percent: 0.0,
                error: String::new(),
            }
            .tap_target(&src, &it.target_parent)
        })
        .collect();

    // ---- 阶段 1：整体体检（体积 / 可访问性） ----
    cb(BatchProgress {
        index: 0,
        total,
        phase: "inspect".to_string(),
        overall_percent: 0.0,
        items: items.clone(),
    });

    for (i, input) in inputs.iter().enumerate() {
        if cancel.load(Ordering::Relaxed) {
            break;
        }
        match transfer::inspect_path(&input.source) {
            Ok(info) => {
                items[i].size_bytes = info.size_bytes;
                items[i].size_human = info.size_human;
                if info.is_link {
                    items[i].status = "failed".to_string();
                    items[i].error = "该目录已经是链接/目录联接，无需再次搬家".to_string();
                } else if !info.exists {
                    items[i].status = "failed".to_string();
                    items[i].error = "源目录不存在".to_string();
                }
            }
            Err(e) => {
                items[i].status = "failed".to_string();
                items[i].error = e;
            }
        }
        cb(BatchProgress {
            index: i,
            total,
            phase: "inspect".to_string(),
            overall_percent: ((i + 1) as f64 / total.max(1) as f64) * 5.0,
            items: items.clone(),
        });
    }

    // ---- 阶段 2：串行搬移（按字节加权总进度） ----
    let total_bytes: u64 = items
        .iter()
        .filter(|s| s.status == "pending")
        .map(|s| s.size_bytes)
        .sum();
    let mut base_done: u64 = 0;
    let mut done = 0usize;
    let mut failed = items.iter().filter(|s| s.status == "failed").count();
    let mut freed: u64 = 0;
    let mut cancelled = false;

    for i in 0..total {
        if items[i].status != "pending" {
            base_done += items[i].size_bytes;
            continue;
        }
        if cancel.load(Ordering::Relaxed) {
            cancelled = true;
            for item in items.iter_mut().skip(i) {
                if item.status == "pending" {
                    item.status = "cancelled".to_string();
                }
            }
            break;
        }

        items[i].status = "running".to_string();
        items[i].percent = 0.0;
        cb(BatchProgress {
            index: i,
            total,
            phase: "move".to_string(),
            overall_percent: if total_bytes > 0 {
                5.0 + (base_done as f64 / total_bytes as f64) * 95.0
            } else {
                5.0
            },
            items: items.clone(),
        });

        let size_i = items[i].size_bytes;
        let snapshot_base = items.clone();
        let result = {
            // 闭包内只读快照 + 局部进度换算，规避对 items 的可变借用冲突
            let cb_ref = &mut cb;
            transfer::move_with_link(&inputs[i].source, &inputs[i].target_parent, |p| {
                let pct = if size_i > 0 {
                    (p.copied_bytes as f64 / size_i as f64) * 100.0
                } else {
                    p.percent
                };
                let overall = if total_bytes > 0 {
                    5.0 + ((base_done + p.copied_bytes) as f64 / total_bytes as f64) * 95.0
                } else {
                    p.percent
                };
                let mut snap = snapshot_base.clone();
                snap[i].status = "running".to_string();
                snap[i].percent = pct.clamp(0.0, 100.0);
                cb_ref(BatchProgress {
                    index: i,
                    total,
                    phase: p.phase,
                    overall_percent: overall.clamp(0.0, 100.0),
                    items: snap,
                });
            })
        };

        match result {
            Ok(res) => {
                items[i].status = "done".to_string();
                items[i].percent = 100.0;
                items[i].target = res.target;
                items[i].size_bytes = res.size_bytes;
                items[i].size_human = res.size_human;
                items[i].error.clear();
                base_done += res.size_bytes;
                freed += res.size_bytes;
                done += 1;
            }
            Err(e) => {
                // move_with_link 内部已自动回滚（数据回到原位置），这里只记录原因
                items[i].status = "failed".to_string();
                items[i].percent = 100.0;
                items[i].error = e;
                base_done += size_i;
                failed += 1;
            }
        }

        cb(BatchProgress {
            index: i,
            total,
            phase: "move".to_string(),
            overall_percent: if total_bytes > 0 {
                (5.0 + (base_done as f64 / total_bytes as f64) * 95.0).clamp(0.0, 100.0)
            } else {
                100.0
            },
            items: items.clone(),
        });
    }

    cb(BatchProgress {
        index: total.saturating_sub(1),
        total,
        phase: "done".to_string(),
        overall_percent: 100.0,
        items: items.clone(),
    });

    BatchReport {
        items,
        done,
        failed,
        cancelled,
        freed_bytes: freed,
        freed_human: spacekeeper_core::format_size(freed),
    }
}

/// 小工具：给刚构造的 state 补上目标路径预估
trait TapTarget {
    fn tap_target(self, src: &Path, parent: &str) -> Self;
}

impl TapTarget for BatchItemState {
    fn tap_target(mut self, src: &Path, parent: &str) -> Self {
        let p = PathBuf::from(parent.trim().trim_matches('"'));
        self.target = predict_target(&p, src);
        self
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn empty_batch_is_ok() {
        let cancel = AtomicBool::new(false);
        let mut frames = 0;
        let report = run_batch(Vec::new(), &cancel, |_| frames += 1);
        assert_eq!(report.done, 0);
        assert_eq!(report.failed, 0);
        assert!(!report.cancelled);
        assert!(frames >= 2, "至少应有首帧与尾帧");
    }

    #[test]
    fn missing_source_marked_failed_not_aborting() {
        let cancel = AtomicBool::new(false);
        let inputs = vec![BatchItemInput {
            source: "Z:\\definitely\\not\\exists\\ai-spacekeeper-test".to_string(),
            target_parent: "Z:\\".to_string(),
            name: "不存在的目录".to_string(),
            tool_id: "test".to_string(),
        }];
        let report = run_batch(inputs, &cancel, |_| {});
        assert_eq!(report.done, 0);
        assert_eq!(report.failed, 1);
        assert_eq!(report.items[0].status, "failed");
        assert!(!report.items[0].error.is_empty());
    }

    #[test]
    fn cancelled_before_start_marks_remaining() {
        let cancel = AtomicBool::new(true);
        let inputs = vec![BatchItemInput {
            source: "C:\\Windows\\Temp".to_string(),
            target_parent: "C:\\Windows\\Temp".to_string(),
            name: "临时".to_string(),
            tool_id: "test".to_string(),
        }];
        let report = run_batch(inputs, &cancel, |_| {});
        assert!(report.cancelled);
        assert_eq!(report.done, 0);
        assert_eq!(report.items[0].status, "cancelled");
    }

    #[test]
    fn predict_target_appends_index_when_exists() {
        let tmp = std::env::temp_dir();
        let parent = tmp.join("sk-batch-predict-test");
        let _ = std::fs::remove_dir_all(&parent);
        std::fs::create_dir_all(parent.join("cache")).unwrap();
        let got = predict_target(&parent, Path::new("D:\\x\\cache"));
        assert!(got.ends_with("cache (1)"), "同名已存在应加序号，实际 {got}");
        let _ = std::fs::remove_dir_all(&parent);
    }
}
