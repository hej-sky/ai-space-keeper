// 磁盘盘点（只读）：物理磁盘 + 分区清单，供前端「磁盘详情」页展示
// 设计要点：
//   1. 纯只读：Windows 只调 Get-Disk / Get-Partition / Get-Volume，Linux 只调 lsblk，
//      不请求管理员权限、不执行任何写操作（不碰 diskpart / Set-Partition / mountvol）；
//   2. 解析逻辑与系统调用彻底分离，解析函数是纯函数，可直接单测；
//   3. 不支持的平台明确报错，绝不返回伪造数据。
use std::collections::HashMap;

use serde::{Deserialize, Serialize};

/// 磁盘盘点结果
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DiskInventory {
    /// 物理磁盘列表
    pub disks: Vec<DiskInfo>,
    /// 采集时间，如 2026-12-01 10:00:00
    pub generated_at: String,
}

/// 一块物理磁盘
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DiskInfo {
    /// 磁盘序号（Windows 的 DiskNumber；其它平台按枚举顺序）
    pub index: u32,
    /// 型号，取不到时为「未知磁盘」
    pub model: String,
    /// 容量（字节）
    pub size_bytes: u64,
    /// 分区表类型："GPT" / "MBR" / "未知"
    pub partition_table: String,
    /// 该磁盘上的分区
    pub partitions: Vec<PartitionInfo>,
}

/// 分区（或卷）
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PartitionInfo {
    /// 分区序号
    pub number: u32,
    /// 盘符；空串表示没有盘符。Linux 下填挂载点（无法挂载时为空串）
    pub letter: String,
    /// 文件系统，如 NTFS / ext4；未知时为空串
    pub file_system: String,
    /// 分区容量（字节）
    pub size_bytes: u64,
    /// 卷标；取不到时为空串
    pub label: String,
}

// ============================================================
// 命令
// ============================================================
/// 盘点整机磁盘与分区信息（只读，不会改动任何系统状态）
#[tauri::command]
pub async fn disk_inventory() -> Result<DiskInventory, String> {
    // Get-Disk / lsblk 属于阻塞 IO，放到阻塞线程池，避免卡 UI
    tauri::async_runtime::spawn_blocking(collect)
        .await
        .map_err(|e| format!("读取磁盘信息失败：{e}"))?
}

/// 按平台采集原始报告并解析成盘点结果
#[cfg(target_os = "windows")]
fn collect() -> Result<DiskInventory, String> {
    use std::process::Stdio;

    const CREATE_NO_WINDOW: u32 = 0x0800_0000;

    let mut cmd = std::process::Command::new("powershell");
    cmd.args([
        "-NoProfile",
        "-NonInteractive",
        "-ExecutionPolicy",
        "Bypass",
        "-Command",
        WINDOWS_SCRIPT,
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
        .map_err(|e| format!("读取磁盘信息失败：无法启动 PowerShell：{e}"))?;
    if !out.status.success() {
        let msg = clean_text(&out.stderr);
        return Err(format!(
            "读取磁盘信息失败：{}",
            if msg.is_empty() {
                format!("PowerShell 退出码 {}", out.status.code().unwrap_or(-1))
            } else {
                msg
            }
        ));
    }
    parse_windows_report(&clean_text(&out.stdout))
}

#[cfg(target_os = "linux")]
fn collect() -> Result<DiskInventory, String> {
    let out = std::process::Command::new("lsblk")
        .args([
            "-J",
            "-b",
            "-o",
            "NAME,MODEL,SIZE,TYPE,FSTYPE,MOUNTPOINT,PKNAME",
        ])
        .output()
        .map_err(|e| format!("读取磁盘信息失败：无法执行 lsblk：{e}"))?;
    if !out.status.success() {
        let msg = clean_text(&out.stderr);
        return Err(format!(
            "读取磁盘信息失败：{}",
            if msg.is_empty() {
                "lsblk 执行失败".to_string()
            } else {
                msg
            }
        ));
    }
    parse_linux_report(&clean_text(&out.stdout))
}

#[cfg(not(any(target_os = "windows", target_os = "linux")))]
fn collect() -> Result<DiskInventory, String> {
    Err("当前平台暂不支持磁盘盘点".to_string())
}

// ============================================================
// Windows：PowerShell 报告 → DiskInventory
// ============================================================
/// 一次性取 Get-Disk / Get-Partition / Get-Volume，合并成一个 JSON 对象输出。
/// 注意：属性名用 PascalCase，Rust 侧按同名反序列化；全部显式转成字符串/整数，
/// 避免 ConvertTo-Json 对枚举、char、null 的序列化差异。
#[cfg(target_os = "windows")]
const WINDOWS_SCRIPT: &str = r#"
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$disks = @(Get-Disk | ForEach-Object {
    [pscustomobject]@{
        Number         = [int]$_.Number
        Model          = if ($_.Model) { [string]$_.Model } else { '' }
        Size           = [uint64]$_.Size
        PartitionStyle = [string]$_.PartitionStyle
    }
})
$partitions = @(Get-Partition | ForEach-Object {
    [pscustomobject]@{
        DiskNumber      = [int]$_.DiskNumber
        PartitionNumber = [int]$_.PartitionNumber
        DriveLetter     = if ($_.DriveLetter) { [string]$_.DriveLetter } else { '' }
        Size            = [uint64]$_.Size
    }
})
$volumes = @(Get-Volume | ForEach-Object {
    [pscustomobject]@{
        DriveLetter = if ($_.DriveLetter) { [string]$_.DriveLetter } else { '' }
        FileSystem  = if ($_.FileSystem) { [string]$_.FileSystem } else { '' }
        Label       = if ($_.FileSystemLabel) { [string]$_.FileSystemLabel } else { '' }
    }
})
[pscustomobject]@{ disks = $disks; partitions = $partitions; volumes = $volumes } | ConvertTo-Json -Depth 5 -Compress
"#;

#[cfg(any(target_os = "windows", test))]
#[derive(Debug, Deserialize)]
#[serde(rename_all = "PascalCase")]
struct RawDisk {
    /// 磁盘序号必须存在，否则无法把分区挂到正确的磁盘上
    number: u32,
    #[serde(default)]
    model: Option<String>,
    #[serde(default)]
    size: Option<u64>,
    #[serde(default)]
    partition_style: Option<String>,
}

#[cfg(any(target_os = "windows", test))]
#[derive(Debug, Deserialize)]
#[serde(rename_all = "PascalCase")]
struct RawPartition {
    disk_number: u32,
    partition_number: u32,
    #[serde(default)]
    drive_letter: Option<String>,
    #[serde(default)]
    size: Option<u64>,
}

#[cfg(any(target_os = "windows", test))]
#[derive(Debug, Deserialize)]
#[serde(rename_all = "PascalCase")]
struct RawVolume {
    #[serde(default)]
    drive_letter: Option<String>,
    #[serde(default)]
    file_system: Option<String>,
    #[serde(default)]
    label: Option<String>,
}

/// 解析 Windows 侧 PowerShell 报告（纯函数，不访问系统）
#[cfg(any(target_os = "windows", test))]
fn parse_windows_report(raw: &str) -> Result<DiskInventory, String> {
    let cleaned = clean_text(raw.as_bytes());
    let root: serde_json::Value =
        serde_json::from_str(&cleaned).map_err(|e| format!("磁盘信息格式异常：{e}"))?;

    let raw_disks = decode_each::<RawDisk>(&root, "disks")?;
    if raw_disks.is_empty() {
        return Err("未读取到任何磁盘信息，请确认系统支持 Get-Disk".to_string());
    }
    let raw_partitions = decode_each::<RawPartition>(&root, "partitions")?;
    let raw_volumes = decode_each::<RawVolume>(&root, "volumes")?;

    // 卷信息按盘符索引：Get-Partition 只有盘符，文件系统/卷标要从 Get-Volume 补
    let mut volumes: HashMap<String, (String, String)> = HashMap::new();
    for vol in raw_volumes {
        let letter = normalize_letter(vol.drive_letter.as_deref());
        // 无盘符的卷无法确定归属，直接跳过（多个分区都可能对应它）
        if letter.is_empty() {
            continue;
        }
        volumes.insert(
            letter.to_ascii_uppercase(),
            (
                vol.file_system.unwrap_or_default().trim().to_string(),
                vol.label.unwrap_or_default().trim().to_string(),
            ),
        );
    }

    let mut by_disk: HashMap<u32, Vec<PartitionInfo>> = HashMap::new();
    for part in raw_partitions {
        let letter = normalize_letter(part.drive_letter.as_deref());
        let (file_system, label) = volumes
            .get(&letter.to_ascii_uppercase())
            .cloned()
            .unwrap_or_default();
        by_disk
            .entry(part.disk_number)
            .or_default()
            .push(PartitionInfo {
                number: part.partition_number,
                letter,
                file_system,
                size_bytes: part.size.unwrap_or(0),
                label,
            });
    }

    let mut disks: Vec<DiskInfo> = raw_disks
        .into_iter()
        .map(|disk| {
            let mut partitions = by_disk.remove(&disk.number).unwrap_or_default();
            partitions.sort_by_key(|p| p.number);
            DiskInfo {
                index: disk.number,
                model: normalize_model(disk.model.as_deref()),
                size_bytes: disk.size.unwrap_or(0),
                partition_table: normalize_partition_table(disk.partition_style.as_deref()),
                partitions,
            }
        })
        .collect();
    disks.sort_by_key(|d| d.index);

    Ok(DiskInventory {
        disks,
        generated_at: now_string(),
    })
}

// ============================================================
// Linux：lsblk 报告 → DiskInventory
// ============================================================
#[cfg(any(target_os = "linux", test))]
#[derive(Debug, Deserialize)]
struct LsblkReport {
    #[serde(default)]
    blockdevices: Vec<LsblkNode>,
}

#[cfg(any(target_os = "linux", test))]
#[derive(Debug, Deserialize)]
struct LsblkNode {
    #[serde(default)]
    name: String,
    #[serde(default)]
    model: Option<String>,
    /// -b 时是字节数；个别 util-linux 版本会给字符串，统一按数字读
    #[serde(default, deserialize_with = "opt_u64")]
    size: Option<u64>,
    #[serde(rename = "type", default)]
    kind: Option<String>,
    #[serde(default)]
    fstype: Option<String>,
    #[serde(default)]
    mountpoint: Option<String>,
    #[serde(default)]
    pkname: Option<String>,
    #[serde(default)]
    children: Vec<LsblkNode>,
}

/// 容忍「数字或数字字符串」两种写法
#[cfg(any(target_os = "linux", test))]
fn opt_u64<'de, D>(de: D) -> Result<Option<u64>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    #[derive(Deserialize)]
    #[serde(untagged)]
    enum NumOrStr {
        Num(u64),
        Str(String),
    }
    Ok(match Option::<NumOrStr>::deserialize(de)? {
        Some(NumOrStr::Num(n)) => Some(n),
        Some(NumOrStr::Str(s)) => s.trim().parse().ok(),
        None => None,
    })
}

/// 解析 lsblk -J 输出（纯函数，不访问系统）
#[cfg(any(target_os = "linux", test))]
fn parse_linux_report(raw: &str) -> Result<DiskInventory, String> {
    let cleaned = clean_text(raw.as_bytes());
    let report: LsblkReport =
        serde_json::from_str(&cleaned).map_err(|e| format!("磁盘信息格式异常：{e}"))?;

    // 只有 type=disk 的顶层节点算物理磁盘；lsblk 不直接给分区表类型，一律「未知」
    let disk_nodes: Vec<&LsblkNode> = report
        .blockdevices
        .iter()
        .filter(|node| node.kind.as_deref() == Some("disk"))
        .collect();
    let mut disks: Vec<DiskInfo> = disk_nodes
        .iter()
        .enumerate()
        .map(|(i, node)| DiskInfo {
            index: i as u32,
            model: normalize_model(node.model.as_deref()),
            size_bytes: node.size.unwrap_or(0),
            partition_table: "未知".to_string(),
            partitions: Vec::new(),
        })
        .collect();
    if disks.is_empty() {
        return Err("未读取到任何磁盘信息，请确认 lsblk 可用".to_string());
    }

    // 设备名 → 磁盘下标；disks 的下标与 disk_nodes 一一对应
    let parent_of: HashMap<&str, usize> = disk_nodes
        .iter()
        .enumerate()
        .map(|(i, node)| (node.name.as_str(), i))
        .collect();

    // 先收 children 下的分区，再收以 pkname 指向父磁盘的顶层分区
    let mut parts: Vec<(&LsblkNode, usize)> = Vec::new();
    for (disk_idx, node) in disk_nodes.iter().enumerate() {
        for child in &node.children {
            if child.kind.as_deref() == Some("part") {
                parts.push((child, disk_idx));
            }
        }
    }
    for node in &report.blockdevices {
        if node.kind.as_deref() != Some("part") {
            continue;
        }
        if let Some(disk_idx) = node.pkname.as_deref().and_then(|p| parent_of.get(p)) {
            parts.push((node, *disk_idx));
        }
    }

    for (node, disk_idx) in parts {
        let number = trailing_number(&node.name).unwrap_or(disks[disk_idx].partitions.len() as u32 + 1);
        disks[disk_idx].partitions.push(PartitionInfo {
            number,
            // Linux 没有盘符，用挂载点代替，未挂载时为空串
            letter: node.mountpoint.clone().unwrap_or_default(),
            file_system: node.fstype.clone().unwrap_or_default(),
            size_bytes: node.size.unwrap_or(0),
            // lsblk 默认不输出卷标，这里留空以免引入额外依赖
            label: String::new(),
        });
    }

    for disk in &mut disks {
        disk.partitions.sort_by_key(|p| p.number);
    }

    Ok(DiskInventory {
        disks,
        generated_at: now_string(),
    })
}

/// 从设备名尾部取分区号：sda1 → 1，nvme0n1p2 → 2
#[cfg(any(target_os = "linux", test))]
fn trailing_number(name: &str) -> Option<u32> {
    let digits: String = name
        .chars()
        .rev()
        .take_while(|c| c.is_ascii_digit())
        .collect::<Vec<_>>()
        .into_iter()
        .rev()
        .collect();
    digits.parse().ok()
}

// ============================================================
// 公共小工具
// ============================================================
/// 清理子进程输出：去 BOM、去首尾空白（PowerShell 输出常带 BOM）
fn clean_text(raw: &[u8]) -> String {
    let text = String::from_utf8_lossy(raw);
    text.trim_start_matches('\u{feff}').trim().to_string()
}

fn now_string() -> String {
    chrono::Local::now().format("%Y-%m-%d %H:%M:%S").to_string()
}

/// 从报告里取数组字段。PowerShell 会把单元素数组折叠成对象，这里补回成数组
#[cfg(any(target_os = "windows", test))]
fn entries<'a>(root: &'a serde_json::Value, key: &str) -> Vec<&'a serde_json::Value> {
    match root.get(key) {
        Some(serde_json::Value::Array(items)) => items.iter().collect(),
        Some(serde_json::Value::Null) | None => Vec::new(),
        Some(other) => vec![other],
    }
}

/// 数组字段逐项反序列化
#[cfg(any(target_os = "windows", test))]
fn decode_each<T: for<'de> Deserialize<'de>>(
    root: &serde_json::Value,
    key: &str,
) -> Result<Vec<T>, String> {
    entries(root, key)
        .into_iter()
        .map(|item| serde_json::from_value(item.clone()))
        .collect::<Result<Vec<T>, _>>()
        .map_err(|e| format!("磁盘信息字段缺失或格式异常：{e}"))
}

/// 盘符统一成大写单字符；null / 空串都给空串
#[cfg(any(target_os = "windows", test))]
fn normalize_letter(letter: Option<&str>) -> String {
    letter.unwrap_or_default().trim().to_ascii_uppercase()
}

fn normalize_model(model: Option<&str>) -> String {
    match model.map(str::trim).filter(|s| !s.is_empty()) {
        Some(m) => m.to_string(),
        None => "未知磁盘".to_string(),
    }
}

/// PartitionStyle → 中文展示用的分区表类型
#[cfg(any(target_os = "windows", test))]
fn normalize_partition_table(style: Option<&str>) -> String {
    match style.map(str::trim) {
        Some(s) if s.eq_ignore_ascii_case("GPT") => "GPT".to_string(),
        Some(s) if s.eq_ignore_ascii_case("MBR") => "MBR".to_string(),
        _ => "未知".to_string(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 真实 Get-Disk/Get-Partition/Get-Volume 输出结构；含无盘符分区与中文卷标
    const WINDOWS_SAMPLE: &str = r#"{
        "disks": [
            { "Number": 0, "Model": "Samsung SSD 980", "Size": 500107862016, "PartitionStyle": "GPT" },
            { "Number": 1, "Model": "", "Size": 1000204886016, "PartitionStyle": "MBR" }
        ],
        "partitions": [
            { "DiskNumber": 0, "PartitionNumber": 1, "DriveLetter": "", "Size": 104857600 },
            { "DiskNumber": 0, "PartitionNumber": 2, "DriveLetter": "c", "Size": 499861000000 },
            { "DiskNumber": 1, "PartitionNumber": 1, "DriveLetter": "D", "Size": 1000204886016 }
        ],
        "volumes": [
            { "DriveLetter": "", "FileSystem": "FAT32", "Label": "ESP_EFI" },
            { "DriveLetter": "C", "FileSystem": "NTFS", "Label": "系统盘" },
            { "DriveLetter": "D", "FileSystem": "NTFS", "Label": "数据" }
        ]
    }"#;

    #[test]
    fn parses_windows_report_with_letterless_partition() {
        let inv = parse_windows_report(WINDOWS_SAMPLE).expect("正常样例应解析成功");
        assert_eq!(inv.disks.len(), 2);

        let first = &inv.disks[0];
        assert_eq!(first.index, 0);
        assert_eq!(first.model, "Samsung SSD 980");
        assert_eq!(first.size_bytes, 500107862016);
        assert_eq!(first.partition_table, "GPT");
        assert_eq!(first.partitions.len(), 2);

        // 无盘符分区：盘符、文件系统、卷标都应是空串
        let no_letter = &first.partitions[0];
        assert_eq!(no_letter.number, 1);
        assert_eq!(no_letter.letter, "");
        assert_eq!(no_letter.file_system, "");
        assert_eq!(no_letter.label, "");

        // 小写盘符统一成大写，并从 Get-Volume 补全文件系统与卷标
        let c = &first.partitions[1];
        assert_eq!(c.letter, "C");
        assert_eq!(c.file_system, "NTFS");
        assert_eq!(c.label, "系统盘");

        // 型号为空时回落成「未知磁盘」；MBR 正常映射
        let second = &inv.disks[1];
        assert_eq!(second.model, "未知磁盘");
        assert_eq!(second.partition_table, "MBR");
        assert_eq!(second.partitions[0].letter, "D");
        assert!(!inv.generated_at.is_empty());

        // 前端按 camelCase 取值，字段名必须对得上
        let json = serde_json::to_value(&inv).unwrap();
        assert_eq!(json["generatedAt"].is_string(), true);
        assert_eq!(json["disks"][0]["sizeBytes"], 500107862016u64);
        assert_eq!(json["disks"][0]["partitionTable"], "GPT");
        assert_eq!(json["disks"][0]["partitions"][1]["fileSystem"], "NTFS");
    }

    #[test]
    fn tolerates_bom_whitespace_and_single_object_fold() {
        // PowerShell 会把单元素数组折叠成对象，同时输出可能带 BOM 与空白
        let folded = r#"
            {"disks": {"Number": 0, "Model": "INTEL", "Size": 512110190592, "PartitionStyle": "GPT"},
             "partitions": {"DiskNumber": 0, "PartitionNumber": 3, "DriveLetter": "C", "Size": 214487478272},
             "volumes": {"DriveLetter": "C", "FileSystem": "NTFS", "Label": ""}}
        "#;
        let with_bom = format!("\u{feff}{folded}");
        let inv = parse_windows_report(&with_bom).expect("带 BOM 的单元素报告应解析成功");
        assert_eq!(inv.disks.len(), 1);
        assert_eq!(inv.disks[0].partitions.len(), 1);
        assert_eq!(inv.disks[0].partitions[0].letter, "C");
        assert_eq!(inv.disks[0].partitions[0].file_system, "NTFS");

        // 分区表类型缺失 → 未知
        let no_style = r#"{"disks": [{"Number": 0, "Size": 1}]}"#;
        let inv = parse_windows_report(no_style).expect("缺少可选字段时应能解析");
        assert_eq!(inv.disks[0].partition_table, "未知");
        assert_eq!(inv.disks[0].partitions.len(), 0);
    }

    #[test]
    fn rejects_malformed_and_missing_fields() {
        // 完全不是 JSON
        assert!(parse_windows_report("not json").is_err());
        // 空对象：没有 disks
        assert!(parse_windows_report("{}").is_err());
        // disks 为空数组
        assert!(parse_windows_report(r#"{"disks": []}"#).is_err());
        // 磁盘缺少必需的 Number 字段
        let missing_number = r#"{"disks": [{"Model": "X", "Size": 1, "PartitionStyle": "GPT"}]}"#;
        assert!(parse_windows_report(missing_number).is_err());
        // 分区缺少必需的 DiskNumber 字段
        let bad_part = r#"{"disks": [{"Number": 0, "Size": 1}], "partitions": [{"PartitionNumber": 1}]}"#;
        assert!(parse_windows_report(bad_part).is_err());
        // disks 类型彻底不对（字符串）
        assert!(parse_windows_report(r#"{"disks": "oops"}"#).is_err());
    }

    #[test]
    fn parses_linux_lsblk_report() {
        // lsblk -J -b 的真实输出形态：分区挂在磁盘的 children 下
        let sample = r#"{
            "blockdevices": [
                { "name": "nvme0n1", "model": "Samsung SSD 980", "size": 500107862016, "type": "disk",
                  "fstype": null, "mountpoint": null, "pkname": null,
                  "children": [
                    { "name": "nvme0n1p1", "size": 104857600, "type": "part", "fstype": "vfat", "mountpoint": "/boot/efi", "pkname": "nvme0n1" },
                    { "name": "nvme0n1p2", "size": 499965000000, "type": "part", "fstype": "ext4", "mountpoint": "/", "pkname": "nvme0n1" },
                    { "name": "nvme0n1p3", "size": 1000000, "type": "part", "fstype": null, "mountpoint": null, "pkname": "nvme0n1" }
                  ] },
                { "name": "sdb", "model": null, "size": "16000000000", "type": "disk",
                  "fstype": null, "mountpoint": null, "pkname": null, "children": [] }
            ]
        }"#;
        let inv = parse_linux_report(sample).expect("lsblk 样例应解析成功");
        assert_eq!(inv.disks.len(), 2);

        let first = &inv.disks[0];
        assert_eq!(first.model, "Samsung SSD 980");
        // lsblk 不给分区表类型，统一「未知」
        assert_eq!(first.partition_table, "未知");
        assert_eq!(first.partitions.len(), 3);
        assert_eq!(first.partitions[0].number, 1);
        // Linux 用挂载点代替盘符；未挂载则为空串
        assert_eq!(first.partitions[1].letter, "/");
        assert_eq!(first.partitions[1].file_system, "ext4");
        assert_eq!(first.partitions[2].letter, "");
        assert_eq!(first.partitions[2].file_system, "");

        // size 为字符串时也能读，model 缺失回落成「未知磁盘」
        assert_eq!(inv.disks[1].size_bytes, 16_000_000_000);
        assert_eq!(inv.disks[1].model, "未知磁盘");

        // 完全无磁盘时明确报错，不返回空壳
        assert!(parse_linux_report(r#"{"blockdevices": []}"#).is_err());
        assert!(parse_linux_report("garbage").is_err());
    }
}
