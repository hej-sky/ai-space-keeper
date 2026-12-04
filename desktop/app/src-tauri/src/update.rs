//! 检测更新：拉取远端 `version.json`，与当前版本比较。
//!
//! 设计要点：
//! - 只做「检查 + 提示」，不下载、不安装；
//! - 更新源按优先级排列：自有服务器（发布脚本同步）→ Gitee 仓库回退，
//!   主源不可达时自动尝试下一源，全部失败才归为 error 状态；
//! - 网络失败不当作命令错误（`Err`），而是 `status = "error"` + 可展示的中文 `message`，
//!   前端只需要分辨一个字段；
//! - 版本比较复用 `spacekeeper-core::update`，纯函数、有单测。

use serde::{Deserialize, Serialize};
use std::time::Duration;

use spacekeeper_core::update as version;

/// 版本清单源，按优先级排列；服务器的清单由发布脚本重写下载地址，仓库正本保持 Gitee 地址
/// （基址 https://update.spacekeeper.cn 与 scripts/publish-server.ps1 的 Domain 默认值保持一致）
const VERSION_URLS: [&str; 2] = [
    "https://update.spacekeeper.cn/update/version.json",
    "https://gitee.com/hejsky/ai-space-keeper/raw/master/app/version.json",
];
const REQUEST_TIMEOUT_SECS: u64 = 8;

/// 依次尝试多个更新源，返回第一个成功响应；全部失败时汇总各源原因
/// （同步阻塞，调用方须放在 spawn_blocking 里）
pub(crate) fn fetch_first_ok(urls: &[&str], what: &str) -> Result<String, String> {
    let agent = ureq::AgentBuilder::new()
        .timeout(Duration::from_secs(REQUEST_TIMEOUT_SECS))
        // Gitee raw 对空 User-Agent 容易返回 403，必须显式设置
        .user_agent("AI-SpaceKeeper/2.1 (+https://gitee.com/hejsky/ai-space-keeper)")
        .build();
    let mut failures: Vec<String> = Vec::new();
    for url in urls {
        match agent.get(*url).call() {
            Ok(resp) => return resp.into_string().map_err(|e| format!("读取{what}失败：{e}")),
            Err(ureq::Error::Status(code, _)) => failures.push(format!("{url} 返回 HTTP {code}")),
            Err(e) => failures.push(format!("{url} 网络不可用（{e}）")),
        }
    }
    Err(format!("所有{what}更新源均不可达。{}", failures.join("；")))
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct UpdateCheckResult {
    /// "upToDate" | "available" | "error"
    pub status: String,
    pub current_version: String,
    pub latest_version: Option<String>,
    pub notes: Option<String>,
    pub download_url: Option<String>,
    pub homepage: Option<String>,
    pub checked_at: String,
    /// 仅 status = "error" 时有值，内容可直接展示给用户
    pub message: Option<String>,
}

#[derive(Debug, Default, Deserialize)]
struct Downloads {
    windows: Option<String>,
    linux: Option<String>,
    macos: Option<String>,
}

#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
struct RemoteVersion {
    /// 桌面版（本程序）版本号；缺失时退回 version
    desktop_version: Option<String>,
    /// 旧版 PowerShell 客户端版本号
    version: Option<String>,
    /// 桌面版更新说明；缺失时退回 notes
    desktop_notes: Option<String>,
    notes: Option<String>,
    url: Option<String>,
    /// 旧版绿色包地址，新版仅作为兜底
    zip: Option<String>,
    #[serde(default)]
    downloads: Option<Downloads>,
}

impl UpdateCheckResult {
    fn error(current: &str, message: String) -> Self {
        Self {
            status: "error".to_string(),
            current_version: current.to_string(),
            latest_version: None,
            notes: None,
            download_url: None,
            homepage: None,
            checked_at: now_string(),
            message: Some(message),
        }
    }
}

fn now_string() -> String {
    chrono::Local::now().format("%Y-%m-%d %H:%M:%S").to_string()
}

/// 按当前平台选下载地址，找不到时退回仓库页
fn pick_download(remote: &RemoteVersion) -> Option<String> {
    let by_platform = remote.downloads.as_ref().and_then(|d| {
        if cfg!(target_os = "windows") {
            d.windows.clone()
        } else if cfg!(target_os = "linux") {
            d.linux.clone()
        } else if cfg!(target_os = "macos") {
            d.macos.clone()
        } else {
            None
        }
    });
    by_platform
        .or_else(|| remote.url.clone())
        .or_else(|| remote.zip.clone())
}

/// 拉取远端版本清单：主源（自有服务器）失败自动回退 Gitee
/// （同步阻塞，调用方须放在 spawn_blocking 里）
fn fetch_remote() -> Result<String, String> {
    fetch_first_ok(&VERSION_URLS, "更新信息")
}

/// 把远端 JSON 解析成检查结果；解析失败归为 error 状态
fn interpret(raw: &str, current: &str) -> UpdateCheckResult {
    // 部分编辑器会写入 BOM，解析前先去掉
    let cleaned = raw.trim_start_matches('\u{feff}').trim();
    let remote: RemoteVersion = match serde_json::from_str(cleaned) {
        Ok(v) => v,
        Err(_) => return UpdateCheckResult::error(current, "更新信息格式异常，请稍后重试".to_string()),
    };
    // 桌面版优先用 desktopVersion（与旧版共用同一份清单，但版本号各自独立）
    let latest = match remote.desktop_version.clone().or(remote.version.clone()) {
        Some(v) if version::parse_version(&v).is_some() => v,
        _ => return UpdateCheckResult::error(current, "更新信息缺少有效版本号".to_string()),
    };

    let is_new = version::is_newer(current, &latest);
    UpdateCheckResult {
        status: if is_new { "available" } else { "upToDate" }.to_string(),
        current_version: current.to_string(),
        latest_version: Some(latest),
        notes: remote
            .desktop_notes
            .clone()
            .or(remote.notes.clone())
            .filter(|s| !s.trim().is_empty()),
        download_url: pick_download(&remote),
        homepage: remote.url.clone(),
        checked_at: now_string(),
        message: None,
    }
}

#[tauri::command]
pub async fn check_update() -> Result<UpdateCheckResult, String> {
    let current = env!("CARGO_PKG_VERSION").to_string();
    // 网络请求放到阻塞线程池，避免卡住 UI
    let fetched = tauri::async_runtime::spawn_blocking(fetch_remote)
        .await
        .map_err(|e| format!("检测更新失败：{e}"))?;
    Ok(match fetched {
        Ok(raw) => interpret(&raw, &current),
        Err(msg) => UpdateCheckResult::error(&current, msg),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE: &str = r#"{
        "version": "2.0.1",
        "notes": "修复若干问题",
        "url": "https://gitee.com/hejsky/ai-space-keeper",
        "zip": "https://example.com/green.zip",
        "downloads": { "windows": "https://example.com/win.exe" }
    }"#;

    #[test]
    fn reports_available_when_remote_is_newer() {
        let r = interpret(SAMPLE, "2.0.0");
        assert_eq!(r.status, "available");
        assert_eq!(r.latest_version.as_deref(), Some("2.0.1"));
        assert_eq!(r.notes.as_deref(), Some("修复若干问题"));
        assert!(r.download_url.is_some());
        assert!(r.message.is_none());
    }

    #[test]
    fn reports_uptodate_when_same_or_older() {
        assert_eq!(interpret(SAMPLE, "2.0.1").status, "upToDate");
        assert_eq!(interpret(SAMPLE, "2.1.0").status, "upToDate");
    }

    #[test]
    fn tolerates_bom_and_reports_bad_json() {
        let with_bom = format!("\u{feff}{SAMPLE}");
        assert_eq!(interpret(&with_bom, "2.0.0").status, "available");
        let bad = interpret("not json", "2.0.0");
        assert_eq!(bad.status, "error");
        assert!(bad.message.is_some());
    }

    #[test]
    fn reports_error_when_version_missing_or_invalid() {
        for raw in [r#"{"notes":"x"}"#, r#"{"version":"abc"}"#] {
            let r = interpret(raw, "2.0.0");
            assert_eq!(r.status, "error");
            assert!(r.message.is_some());
            assert_eq!(r.current_version, "2.0.0");
        }
    }

    #[test]
    fn prefers_desktop_version_over_legacy_version() {
        // 旧版清单里 version=0.4.1（PowerShell 客户端），桌面版应看 desktopVersion
        let raw = r#"{"version":"0.4.1","desktopVersion":"2.0.1"}"#;
        let r = interpret(raw, "2.0.0");
        assert_eq!(r.status, "available");
        assert_eq!(r.latest_version.as_deref(), Some("2.0.1"));
        assert_eq!(interpret(raw, "2.0.1").status, "upToDate");
    }

    #[test]
    #[ignore = "需要联网，手动执行：cargo test -- --ignored"]
    fn live_version_endpoint_is_parseable() {
        let raw = fetch_remote().expect("拉取远端版本清单失败");
        let r = interpret(&raw, "2.0.0");
        assert!(
            r.status == "upToDate" || r.status == "available",
            "线上清单解析结果异常：status={} message={:?}",
            r.status,
            r.message
        );
        assert!(r.latest_version.is_some(), "线上清单未提供有效版本号");
    }

    #[test]
    fn falls_back_to_homepage_when_no_platform_build() {
        let raw = r#"{"version":"2.0.1","url":"https://gitee.com/hejsky/ai-space-keeper"}"#;
        let r = interpret(raw, "2.0.0");
        assert_eq!(
            r.download_url.as_deref(),
            Some("https://gitee.com/hejsky/ai-space-keeper")
        );
    }

    #[test]
    fn server_source_comes_before_repo_fallback() {
        assert_eq!(VERSION_URLS.len(), 2, "版本清单应有主备两个源");
        assert!(VERSION_URLS[0].starts_with("https://update.spacekeeper.cn/"), "主源应为自有服务器");
        assert!(VERSION_URLS[0].ends_with("/update/version.json"));
        assert!(VERSION_URLS[1].starts_with("https://gitee.com/"), "备源应为 Gitee 仓库");
        assert!(VERSION_URLS[1].ends_with("/raw/master/app/version.json"));
    }

    #[test]
    fn fetch_first_ok_reports_every_source_on_failure() {
        let err = fetch_first_ok(&[], "更新信息").expect_err("空源列表应报错");
        assert!(err.contains("所有更新信息更新源均不可达"), "错误信息应可展示：{err}");
        let err = fetch_first_ok(&["https://127.0.0.1:1/none.json"], "更新信息").expect_err("不可达源应报错");
        assert!(err.contains("https://127.0.0.1:1/none.json"), "错误信息应包含各源原因：{err}");
    }
}
