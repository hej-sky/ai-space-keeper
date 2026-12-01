//! 版本检测的纯逻辑：版本号比较（不涉及网络，方便单元测试）。
//!
//! 行为与旧版 PowerShell 的 `[version]"0.4.1" -gt $local` 保持一致：
//! 只比较数字段；`-beta`、`+build` 这类后缀直接忽略。

use std::cmp::Ordering;

/// 解析版本号中的数字段，例如 `2.0.1` → `[2, 0, 1]`。
///
/// 允许前后空白与 `v` 前缀；遇到第一个既非数字也非点的字符即停止解析，
/// 因此 `1.2.3-beta.1` 会被当作 `[1, 2, 3]`。解析不出任何数字时返回 `None`。
pub fn parse_version(raw: &str) -> Option<Vec<u64>> {
    let s = raw.trim().trim_start_matches('v').trim_start();
    let head: String = s
        .chars()
        .take_while(|c| c.is_ascii_digit() || *c == '.')
        .collect();
    if head.is_empty() {
        return None;
    }
    let mut parts = Vec::new();
    for seg in head.split('.') {
        // "2..1" 之类畸形输入：遇到空段即停止，保留已解析部分
        if seg.is_empty() {
            break;
        }
        parts.push(seg.parse::<u64>().ok()?);
    }
    if parts.is_empty() {
        None
    } else {
        Some(parts)
    }
}

/// 比较两个版本号；任一侧非法返回 `None`。
pub fn compare_versions(current: &str, latest: &str) -> Option<Ordering> {
    let a = parse_version(current)?;
    let b = parse_version(latest)?;
    let len = a.len().max(b.len());
    for i in 0..len {
        // 缺少的段按 0 处理，使 "2.0" 与 "2.0.0" 相等
        let x = *a.get(i).unwrap_or(&0);
        let y = *b.get(i).unwrap_or(&0);
        match x.cmp(&y) {
            Ordering::Equal => continue,
            other => return Some(other),
        }
    }
    Some(Ordering::Equal)
}

/// `latest` 是否比 `current` 新（任一侧非法时返回 false，按「无更新」处理）。
pub fn is_newer(current: &str, latest: &str) -> bool {
    // compare_versions(current, latest) 返回 Less 表示 current 小于 latest，即远端更新
    matches!(compare_versions(current, latest), Some(Ordering::Less))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_plain_and_prefixed_versions() {
        assert_eq!(parse_version("2.0.1"), Some(vec![2, 0, 1]));
        assert_eq!(parse_version(" v1.2 "), Some(vec![1, 2]));
        assert_eq!(parse_version("1.2.3-beta.1"), Some(vec![1, 2, 3]));
        assert_eq!(parse_version("2..1"), Some(vec![2]));
    }

    #[test]
    fn rejects_invalid_versions() {
        assert_eq!(parse_version(""), None);
        assert_eq!(parse_version("   "), None);
        assert_eq!(parse_version("abc"), None);
        assert_eq!(parse_version("v"), None);
    }

    #[test]
    fn compares_equal_versions() {
        assert_eq!(compare_versions("2.0.0", "2.0.0"), Some(Ordering::Equal));
        // 少写的段按 0 补齐
        assert_eq!(compare_versions("2.0", "2.0.0"), Some(Ordering::Equal));
        assert_eq!(compare_versions("v2.0.0", "2.0.0"), Some(Ordering::Equal));
        assert_eq!(compare_versions("2.0.0", "2.0.0-beta"), Some(Ordering::Equal));
    }

    #[test]
    fn compares_greater_and_less() {
        assert_eq!(compare_versions("2.0.0", "2.0.1"), Some(Ordering::Less));
        assert_eq!(compare_versions("2.0.1", "2.0.0"), Some(Ordering::Greater));
        assert_eq!(compare_versions("2.0.0", "2.1.0"), Some(Ordering::Less));
        assert_eq!(compare_versions("1.9.9", "2.0.0"), Some(Ordering::Less));
        // 数字比较而非字符串比较
        assert_eq!(compare_versions("2.0.9", "2.0.10"), Some(Ordering::Less));
    }

    #[test]
    fn compare_returns_none_on_invalid_input() {
        assert_eq!(compare_versions("abc", "2.0.0"), None);
        assert_eq!(compare_versions("2.0.0", ""), None);
    }

    #[test]
    fn is_newer_only_when_strictly_greater() {
        assert!(is_newer("2.0.0", "2.0.1"));
        assert!(!is_newer("2.0.1", "2.0.1"));
        assert!(!is_newer("2.0.1", "2.0.0"));
        // 非法输入按「无更新」处理，避免误报
        assert!(!is_newer("2.0.0", "not-a-version"));
    }
}
