// 大文件夹搬家：Robocopy 搬移 + 目录联接（Junction）
// 设计要点：
//   1. 只使用目录联接（mklink /J），普通权限即可，无需管理员
//   2. 所有校验放在后端，前端只负责展示
//   3. 搬移后校验源已清空；建联接失败自动把数据搬回，避免“数据悬空”
use std::path::{Path, PathBuf};
use std::time::Instant;

use serde::{Deserialize, Serialize};

/// 路径检测结果（前端预检卡片用）
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PathInspect {
    /// 路径是否存在
    pub exists: bool,
    /// 是否为目录
    pub is_dir: bool,
    /// 是否为链接 / 目录联接
    pub is_link: bool,
    /// 链接指向的真实路径（非链接时为空）
    pub link_target: String,
    /// 目录体积（字节）
    pub size_bytes: u64,
    /// 体积（人类可读）
    pub size_human: String,
    /// 所在卷根，如 C:\
    pub volume: String,
    /// 卷文件系统，如 NTFS
    pub volume_format: String,
    /// 所在卷可用空间（字节）
    pub free_bytes: u64,
    /// 可用空间（人类可读）
    pub free_human: String,
}

/// 搬移进度（通过 transfer-progress 事件推送）
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TransferProgress {
    /// 阶段：scan 计算体积 / move 搬移 / link 建联接 / done 完成
    pub phase: String,
    /// 0-100
    pub percent: f64,
    /// 已处理字节
    pub copied_bytes: u64,
    /// 总字节
    pub total_bytes: u64,
    /// 实时速度（字节/秒）
    pub speed: u64,
}

/// 搬移 / 建链 / 还原的执行结果
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TransferResult {
    pub ok: bool,
    /// 原路径（C 盘位置）
    pub source: String,
    /// 新位置（真实数据目录）
    pub target: String,
    pub size_bytes: u64,
    pub size_human: String,
    pub error: String,
}

// ============================================================
// Windows 卷信息
// ============================================================
#[cfg(windows)]
mod win {
    use std::ffi::OsStr;
    use std::os::windows::ffi::OsStrExt;
    use std::path::{Component, Path, PathBuf};

    #[link(name = "kernel32")]
    extern "system" {
        fn GetDiskFreeSpaceExW(
            lpDirectoryName: *const u16,
            lpFreeBytesAvailable: *mut u64,
            lpTotalNumberOfBytes: *mut u64,
            lpTotalNumberOfFreeBytes: *mut u64,
        ) -> i32;
        fn GetVolumeInformationW(
            lpRootPathName: *const u16,
            lpVolumeNameBuffer: *mut u16,
            nVolumeNameSize: u32,
            lpVolumeSerialNumber: *mut u32,
            lpMaximumComponentLength: *mut u32,
            lpFileSystemFlags: *mut u32,
            lpFileSystemNameBuffer: *mut u16,
            nFileSystemNameSize: u32,
        ) -> i32;
    }

    fn wide(path: &OsStr) -> Vec<u16> {
        path.encode_wide().chain(std::iter::once(0)).collect()
    }

    /// 取路径所在卷的根，如 C:\（卷 API 要求带结尾反斜杠）
    pub fn volume_root(path: &Path) -> Option<PathBuf> {
        match path.components().next()? {
            Component::Prefix(prefix) => {
                let mut root = prefix.as_os_str().to_string_lossy().trim_end_matches('\\').to_string();
                root.push('\\');
                Some(PathBuf::from(root))
            }
            _ => None,
        }
    }

    /// 卷文件系统名称（NTFS / exFAT / FAT32 ...）
    pub fn volume_format(root: &Path) -> String {
        let w = wide(root.as_os_str());
        let mut name = [0u16; 64];
        let mut serial = 0u32;
        let mut max_len = 0u32;
        let mut flags = 0u32;
        let ok = unsafe {
            GetVolumeInformationW(
                w.as_ptr(),
                std::ptr::null_mut(),
                0,
                &mut serial,
                &mut max_len,
                &mut flags,
                name.as_mut_ptr(),
                name.len() as u32,
            )
        };
        if ok == 0 {
            return String::new();
        }
        let len = name.iter().position(|&c| c == 0).unwrap_or(name.len());
        String::from_utf16_lossy(&name[..len])
    }

    /// 卷可用空间（字节）
    pub fn free_bytes(root: &Path) -> u64 {
        let w = wide(root.as_os_str());
        let mut avail = 0u64;
        let mut total = 0u64;
        let mut free = 0u64;
        let ok = unsafe { GetDiskFreeSpaceExW(w.as_ptr(), &mut avail, &mut total, &mut free) };
        if ok == 0 {
            0
        } else {
            avail
        }
    }
}

fn volume_root(path: &Path) -> Option<PathBuf> {
    #[cfg(windows)]
    {
        win::volume_root(path)
    }
    #[cfg(not(windows))]
    {
        let _ = path;
        // Unix 没有盘符概念，用根挂载点作为展示值；可用空间按具体路径查询
        Some(PathBuf::from("/"))
    }
}

fn volume_format(root: &Path) -> String {
    #[cfg(windows)]
    {
        win::volume_format(root)
    }
    #[cfg(not(windows))]
    {
        let _ = root;
        // 非 Windows 没有 NTFS 限制；用 POSIX 标记让前端知道可以建符号链接
        "POSIX".to_string()
    }
}

#[cfg(windows)]
fn volume_free(root: &Path) -> u64 {
    win::free_bytes(root)
}

#[cfg(unix)]
fn volume_free(path: &Path) -> u64 {
    use std::ffi::CString;
    use std::os::unix::ffi::OsStrExt;

    let c = match CString::new(path.as_os_str().as_bytes()) {
        Ok(c) => c,
        Err(_) => return 0,
    };
    unsafe {
        let mut st: libc::statvfs = std::mem::zeroed();
        if libc::statvfs(c.as_ptr(), &mut st) == 0 {
            st.f_bavail as u64 * st.f_frsize as u64
        } else {
            0
        }
    }
}

/// 路径是否为重解析点（目录联接 / 符号链接）
pub(crate) fn is_reparse(meta: &std::fs::Metadata) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        meta.file_attributes() & 0x400 != 0
    }
    #[cfg(not(windows))]
    {
        meta.file_type().is_symlink()
    }
}

/// 规范化：去掉结尾反斜杠、统一大小写比较用的字符串
fn norm(path: &Path) -> String {
    let s = path.to_string_lossy().trim_end_matches(['\\', '/']).to_string();
    if s.is_empty() {
        path.to_string_lossy().to_string()
    } else {
        s
    }
}

fn same_path(a: &Path, b: &Path) -> bool {
    #[cfg(windows)]
    {
        norm(a).eq_ignore_ascii_case(&norm(b))
    }
    #[cfg(not(windows))]
    {
        a == b
    }
}

/// a 是否位于 b 之内（不含相等）
fn is_inside(a: &Path, b: &Path) -> bool {
    #[cfg(windows)]
    {
        let (a, b) = (norm(a).to_ascii_lowercase(), norm(b).to_ascii_lowercase());
        a.starts_with(&format!("{b}\\"))
    }
    #[cfg(not(windows))]
    {
        a != b && a.starts_with(b)
    }
}

/// 隐藏子进程控制台窗口
#[cfg(windows)]
fn hide_console(cmd: &mut std::process::Command) {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        cmd.creation_flags(CREATE_NO_WINDOW);
    }
}

/// 禁止搬家的高危目录：卷根、系统目录、用户目录本体
fn guard_critical(src: &Path) -> Result<(), String> {
    if src.components().count() <= 1 {
        return Err("不能搬移磁盘根目录".to_string());
    }
    #[cfg(windows)]
    {
        // Windows 安装目录及其内部任何子目录（如 System32）一律不允许搬家
        for key in ["WINDIR", "SystemRoot"] {
            if let Ok(v) = std::env::var(key) {
                if v.trim().is_empty() {
                    continue;
                }
                let win = PathBuf::from(&v);
                if same_path(src, &win) || is_inside(src, &win) {
                    return Err(format!("Windows 系统目录不允许搬家：{}", src.display()));
                }
            }
        }
        let mut protected: Vec<PathBuf> = Vec::new();
        for key in ["USERPROFILE", "APPDATA", "LOCALAPPDATA", "ProgramData"] {
            if let Ok(v) = std::env::var(key) {
                if !v.trim().is_empty() {
                    protected.push(PathBuf::from(v));
                }
            }
        }
        for p in protected {
            if same_path(src, &p) {
                return Err(format!(
                    "该目录属于系统/用户关键目录，不允许整体搬家：{}",
                    src.display()
                ));
            }
        }
    }
    #[cfg(unix)]
    {
        // 系统目录整树保护
        for dir in ["/System", "/usr", "/bin", "/sbin", "/etc", "/var", "/private", "/Applications", "/Library"] {
            let p = Path::new(dir);
            if same_path(src, p) || is_inside(src, p) {
                return Err(format!("系统目录不允许搬家：{}", src.display()));
            }
        }
        // 用户主目录本体不允许整体搬走，但允许搬它下面的数据目录
        if let Ok(home) = std::env::var("HOME") {
            if !home.trim().is_empty() && same_path(src, Path::new(&home)) {
                return Err(format!(
                    "用户主目录本体不允许搬家，请选择其下的具体目录：{}",
                    src.display()
                ));
            }
        }
    }
    Ok(())
}

// ============================================================
// 检测
// ============================================================
pub fn inspect_path(raw: &str) -> Result<PathInspect, String> {
    let path = PathBuf::from(raw.trim().trim_matches('"'));
    let mut out = PathInspect {
        exists: false,
        is_dir: false,
        is_link: false,
        link_target: String::new(),
        size_bytes: 0,
        size_human: "0 B".to_string(),
        volume: String::new(),
        volume_format: String::new(),
        free_bytes: 0,
        free_human: "0 B".to_string(),
    };

    let root = volume_root(&path).ok_or("无法识别磁盘：请使用绝对路径，如 C:\\Users\\...")?;
    out.volume = root.to_string_lossy().to_string();
    out.volume_format = volume_format(&root);
    out.free_bytes = volume_free(&path);
    out.free_human = spacekeeper_core::format_size(out.free_bytes);

    let meta = match std::fs::symlink_metadata(&path) {
        Ok(m) => m,
        Err(_) => return Ok(out),
    };
    out.exists = true;
    out.is_dir = path.is_dir();
    if is_reparse(&meta) {
        out.is_link = true;
        if let Ok(target) = std::fs::read_link(&path) {
            out.link_target = strip_extended(&target).to_string_lossy().to_string();
        }
    }
    if out.is_dir && !out.is_link {
        out.size_bytes = spacekeeper_core::path_size(&path);
        out.size_human = spacekeeper_core::format_size(out.size_bytes);
    } else if out.is_link && !out.link_target.is_empty() {
        // 目录联接：体积算真实数据所在目录，方便还原前判断空间
        let real = PathBuf::from(&out.link_target);
        if real.is_dir() {
            out.size_bytes = spacekeeper_core::path_size(&real);
            out.size_human = spacekeeper_core::format_size(out.size_bytes);
        }
    }
    Ok(out)
}

/// 去掉 Windows 扩展长度前缀 \\?\
pub(crate) fn strip_extended(path: &Path) -> PathBuf {
    let s = path.to_string_lossy();
    if let Some(rest) = s.strip_prefix(r"\\?\") {
        PathBuf::from(rest)
    } else {
        path.to_path_buf()
    }
}

// ============================================================
// 公用工具
// ============================================================
#[cfg(windows)]
fn robocopy_args(cmd: &mut std::process::Command, src: &Path, dst: &Path) {
    cmd.arg(src).arg(dst).args([
        "/MOVE",
        "/E",
        "/COPY:DAT",
        "/R:1",
        "/W:1",
        "/NFL",
        "/NDL",
        "/NJH",
        "/NJS",
        "/NP",
    ]);
    hide_console(cmd);
}

#[cfg(windows)]
fn robocopy_last_error(code: i32, stderr: &str) -> String {
    let tail: Vec<String> = stderr
        .lines()
        .filter(|l| !l.trim().is_empty())
        .rev()
        .take(2)
        .map(|l| l.trim().to_string())
        .collect();
    if tail.is_empty() {
        format!("搬移数据失败（robocopy 退出码 {code}），可能有文件正被程序占用")
    } else {
        format!(
            "搬移数据失败（robocopy 退出码 {code}）：{}",
            tail.into_iter().rev().collect::<Vec<_>>().join(" ")
        )
    }
}

/// 执行 robocopy /MOVE，期间按“源目录剩余体积”估算百分比
#[cfg(windows)]
fn robocopy_move<F: FnMut(TransferProgress)>(src: &Path, dst: &Path, total: u64, mut cb: F) -> Result<(), String> {
    let mut cmd = std::process::Command::new("robocopy");
    robocopy_args(&mut cmd, src, dst);
    cmd.stdout(std::process::Stdio::piped()).stderr(std::process::Stdio::piped());
    let mut child = cmd.spawn().map_err(|e| format!("无法启动 robocopy：{e}"))?;

    let mut last_bytes = 0u64;
    let mut last_at = Instant::now();
    let mut speed = 0u64;
    loop {
        match child.try_wait() {
            Ok(Some(_)) => break,
            Ok(None) => {}
            Err(e) => return Err(format!("等待 robocopy 失败：{e}")),
        }
        let remaining = spacekeeper_core::path_size(src);
        let copied = total.saturating_sub(remaining);
        let elapsed = last_at.elapsed().as_secs_f64();
        if elapsed >= 0.4 {
            speed = ((copied.saturating_sub(last_bytes)) as f64 / elapsed) as u64;
            last_bytes = copied;
            last_at = Instant::now();
        }
        let percent = if total == 0 {
            0.0
        } else {
            (copied as f64 * 100.0 / total as f64).min(99.0)
        };
        cb(TransferProgress {
            phase: "move".to_string(),
            percent,
            copied_bytes: copied,
            total_bytes: total,
            speed,
        });
        std::thread::sleep(std::time::Duration::from_millis(700));
    }

    let out = child
        .wait_with_output()
        .map_err(|e| format!("读取 robocopy 输出失败：{e}"))?;
    let code = out.status.code().unwrap_or(-1);
    let stderr = String::from_utf8_lossy(&out.stderr).to_string();
    if code >= 8 {
        return Err(robocopy_last_error(code, &stderr));
    }
    cb(TransferProgress {
        phase: "move".to_string(),
        percent: 100.0,
        copied_bytes: total,
        total_bytes: total,
        speed,
    });
    Ok(())
}

/// 创建目录联接
#[cfg(windows)]
fn create_junction(link: &Path, target: &Path) -> Result<(), String> {
    let mut cmd = std::process::Command::new("cmd");
    cmd.args(["/c", "mklink", "/J"]).arg(link).arg(target);
    hide_console(&mut cmd);
    let out = cmd
        .output()
        .map_err(|e| format!("创建目录联接失败：{e}"))?;
    if !out.status.success() {
        return Err(format!(
            "创建目录联接失败（{}）：请确认磁盘为 NTFS 且当前账户有写入权限",
            out.status.code().unwrap_or(-1)
        ));
    }
    let meta = std::fs::symlink_metadata(link)
        .map_err(|e| format!("联接创建后无法读取：{e}"))?;
    if !is_reparse(&meta) {
        return Err("联接创建后校验失败：目标路径不是重解析点".to_string());
    }
    Ok(())
}

// ============================================================
// 跨平台搬移与链接
// ============================================================

/// Windows 用 robocopy，Unix 用复制校验后删除
fn move_tree<F: FnMut(TransferProgress)>(
    src: &Path,
    dst: &Path,
    total: u64,
    cb: F,
) -> Result<(), String> {
    #[cfg(windows)]
    {
        robocopy_move(src, dst, total, cb)
    }
    #[cfg(unix)]
    {
        unix_move(src, dst, total, cb)
    }
}

/// Windows 建目录联接，Unix 建目录符号链接
fn create_link(link: &Path, target: &Path) -> Result<(), String> {
    #[cfg(windows)]
    {
        create_junction(link, target)
    }
    #[cfg(unix)]
    {
        std::os::unix::fs::symlink(target, link)
            .map_err(|e| format!("创建符号链接失败：{e}"))?;
        let md = std::fs::symlink_metadata(link)
            .map_err(|e| format!("链接创建后无法读取：{e}"))?;
        if !md.file_type().is_symlink() {
            return Err("链接创建后校验失败：目标路径不是符号链接".to_string());
        }
        Ok(())
    }
}

/// 只删除链接本身，不触碰真实数据
fn remove_link(link: &Path) -> Result<(), String> {
    #[cfg(windows)]
    {
        std::fs::remove_dir(link).map_err(|e| format!("删除目录联接失败：{e}"))
    }
    #[cfg(unix)]
    {
        std::fs::remove_file(link).map_err(|e| format!("删除符号链接失败：{e}"))
    }
}

#[cfg(unix)]
fn unix_move<F: FnMut(TransferProgress)>(
    src: &Path,
    dst: &Path,
    total: u64,
    mut cb: F,
) -> Result<(), String> {
    // dst 由调用方创建为空目录；先移除，复制时重建
    if dst.exists() {
        let empty = std::fs::read_dir(dst)
            .map(|mut it| it.next().is_none())
            .unwrap_or(false);
        if !empty {
            return Err(format!("目标目录不是空目录：{}", dst.display()));
        }
        std::fs::remove_dir(dst).map_err(|e| format!("清理目标空目录失败：{e}"))?;
    }
    std::fs::create_dir_all(dst).map_err(|e| format!("创建目标目录失败：{e}"))?;

    let mut stack = vec![(src.to_path_buf(), dst.to_path_buf())];
    let mut copied = 0u64;
    let mut last_copied = 0u64;
    let mut last_at = Instant::now();
    let mut speed = 0u64;

    while let Some((from_dir, to_dir)) = stack.pop() {
        let entries = std::fs::read_dir(&from_dir)
            .map_err(|e| format!("读取目录失败 {}：{e}", from_dir.display()))?;
        for entry in entries {
            let entry = entry.map_err(|e| format!("读取目录项失败：{e}"))?;
            let from = entry.path();
            let to = to_dir.join(entry.file_name());
            let ft = entry
                .file_type()
                .map_err(|e| format!("读取文件类型失败 {}：{e}", from.display()))?;
            if ft.is_symlink() {
                let target = std::fs::read_link(&from)
                    .map_err(|e| format!("读取符号链接失败 {}：{e}", from.display()))?;
                std::os::unix::fs::symlink(&target, &to)
                    .map_err(|e| format!("创建符号链接失败 {}：{e}", to.display()))?;
            } else if ft.is_dir() {
                std::fs::create_dir_all(&to)
                    .map_err(|e| format!("创建目录失败 {}：{e}", to.display()))?;
                stack.push((from, to));
            } else if ft.is_file() {
                let n = std::fs::copy(&from, &to)
                    .map_err(|e| format!("复制文件失败 {}：{e}", from.display()))?;
                copied += n;
                let elapsed = last_at.elapsed().as_secs_f64();
                if elapsed >= 0.4 {
                    speed = ((copied.saturating_sub(last_copied)) as f64 / elapsed) as u64;
                    last_copied = copied;
                    last_at = Instant::now();
                    let percent = if total == 0 {
                        0.0
                    } else {
                        (copied as f64 * 100.0 / total as f64).min(99.0)
                    };
                    cb(TransferProgress {
                        phase: "move".to_string(),
                        percent,
                        copied_bytes: copied,
                        total_bytes: total,
                        speed,
                    });
                }
            }
        }
    }

    let dst_size = spacekeeper_core::path_size(dst);
    if dst_size < total {
        return Err(format!(
            "复制校验失败：源 {}，目标 {}，可能有文件被占用或权限不足",
            spacekeeper_core::format_size(total),
            spacekeeper_core::format_size(dst_size)
        ));
    }
    std::fs::remove_dir_all(src).map_err(|e| format!("删除源目录失败：{e}"))?;
    cb(TransferProgress {
        phase: "move".to_string(),
        percent: 100.0,
        copied_bytes: total,
        total_bytes: total,
        speed,
    });
    Ok(())
}

// ============================================================
// 模式A：搬家 + 建联接
// ============================================================
pub fn move_with_link<F: FnMut(TransferProgress)>(
    raw_source: &str,
    raw_parent: &str,
    mut cb: F,
) -> Result<TransferResult, String> {
    let src = PathBuf::from(raw_source.trim().trim_matches('"'));
    let parent = PathBuf::from(raw_parent.trim().trim_matches('"'));

    if !src.is_dir() {
        return Err(format!("源目录不存在：{}", src.display()));
    }
    guard_critical(&src)?;
    let src_meta = std::fs::symlink_metadata(&src).map_err(|e| format!("读取源目录失败：{e}"))?;
    if is_reparse(&src_meta) {
        return Err("该目录已经是链接/目录联接，无需再次搬家".to_string());
    }
    if !parent.is_dir() {
        return Err(format!("目标父目录不存在：{}", parent.display()));
    }
    if same_path(&src, &parent) || is_inside(&parent, &src) {
        return Err("目标位置不能是源目录本身或它的子目录".to_string());
    }
    if let Some(src_parent) = src.parent() {
        if same_path(src_parent, &parent) {
            return Err("目标位置与源目录的父目录相同，无需搬家".to_string());
        }
    }

    let src_root = volume_root(&src).ok_or("无法识别源目录所在磁盘")?;
    let dst_root = volume_root(&parent).ok_or("无法识别目标位置所在磁盘")?;
    #[cfg(windows)]
    {
        for root in [&src_root, &dst_root] {
            let fmt = volume_format(root);
            if !fmt.eq_ignore_ascii_case("NTFS") {
                return Err(format!(
                    "目录联接只支持 NTFS 卷，{} 当前格式为 {}",
                    root.display(),
                    if fmt.is_empty() { "未知" } else { &fmt }
                ));
            }
        }
    }
    #[cfg(not(windows))]
    {
        let _ = (&src_root, &dst_root);
    }

    cb(TransferProgress {
        phase: "scan".to_string(),
        percent: 0.0,
        copied_bytes: 0,
        total_bytes: 0,
        speed: 0,
    });
    let size = spacekeeper_core::path_size(&src);
    let size_human = spacekeeper_core::format_size(size);
    let free = volume_free(&parent);
    if free < size + 100 * 1024 * 1024 {
        return Err(format!(
            "目标磁盘空间不足：需要 {}，当前可用 {}",
            spacekeeper_core::format_size(size + 100 * 1024 * 1024),
            spacekeeper_core::format_size(free)
        ));
    }

    // 目标子目录：同名时自动加序号
    let name = src
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .ok_or("无法解析源目录名")?;
    let mut dest = parent.join(&name);
    let mut i = 1;
    while dest.exists() {
        dest = parent.join(format!("{name} ({i})"));
        i += 1;
        if i > 99 {
            return Err("目标位置同名目录过多，请换一个位置".to_string());
        }
    }

    std::fs::create_dir_all(&dest).map_err(|e| format!("创建目标目录失败：{e}"))?;
    if let Err(e) = move_tree(&src, &dest, size, &mut cb) {
        // 搬移失败：清理可能残留的空目标目录
        let _ = std::fs::remove_dir(&dest);
        return Err(e);
    }
    if src.exists() {
        return Err(format!(
            "源目录未能完全搬移（可能有程序正在占用文件），已复制的数据保留在 {}；请退出相关程序后重试",
            dest.display()
        ));
    }

    cb(TransferProgress {
        phase: "link".to_string(),
        percent: 100.0,
        copied_bytes: size,
        total_bytes: size,
        speed: 0,
    });
    if let Err(e) = create_link(&src, &dest) {
        // 建链接失败：把数据搬回原位置，避免用户找不到数据
        let _ = move_tree(&dest, &src, size, |_| {});
        return Err(format!("{e}；已尝试把数据搬回原位置，请检查 {}", src.display()));
    }

    cb(TransferProgress {
        phase: "done".to_string(),
        percent: 100.0,
        copied_bytes: size,
        total_bytes: size,
        speed: 0,
    });
    Ok(TransferResult {
        ok: true,
        source: norm(&src),
        target: norm(&dest),
        size_bytes: size,
        size_human,
        error: String::new(),
    })
}

// ============================================================
// 模式B：只建联接（数据已手动搬走）
// ============================================================
pub fn link_existing(raw_source: &str, raw_target: &str) -> Result<TransferResult, String> {
    let src = PathBuf::from(raw_source.trim().trim_matches('"'));
    let target = PathBuf::from(raw_target.trim().trim_matches('"'));

    guard_critical(&src)?;
    if !target.is_dir() {
        return Err(format!("真实数据目录不存在：{}", target.display()));
    }
    let tmeta = std::fs::symlink_metadata(&target).map_err(|e| format!("读取目标目录失败：{e}"))?;
    if is_reparse(&tmeta) {
        return Err("选择的真实数据目录本身是链接，请选择实际存放数据的位置".to_string());
    }
    if same_path(&src, &target) || is_inside(&target, &src) {
        return Err("原路径与真实目录不能相同，也不能互相包含".to_string());
    }

    if let Some(parent) = src.parent() {
        if !parent.is_dir() {
            return Err(format!("原路径的上级目录不存在：{}", parent.display()));
        }
    }

    // 原位置可以不存在；若存在必须是空目录（非链接），否则会覆盖真实数据
    match std::fs::symlink_metadata(&src) {
        Ok(meta) => {
            if is_reparse(&meta) {
                return Err("原路径已经是链接/目录联接，无需重复创建".to_string());
            }
            if !src.is_dir() {
                return Err("原路径上已存在同名文件，无法创建联接".to_string());
            }
            let empty = std::fs::read_dir(&src)
                .map(|mut it| it.next().is_none())
                .unwrap_or(false);
            if !empty {
                return Err("原路径仍是非空目录，请先把数据搬到真实目录，或用「模式A」自动搬家".to_string());
            }
            std::fs::remove_dir(&src).map_err(|e| format!("清理原空目录失败：{e}"))?;
        }
        Err(_) => {}
    }

    let src_root = volume_root(&src).ok_or("无法识别原路径所在磁盘")?;
    let dst_root = volume_root(&target).ok_or("无法识别真实目录所在磁盘")?;
    #[cfg(windows)]
    {
        for root in [&src_root, &dst_root] {
            let fmt = volume_format(root);
            if !fmt.eq_ignore_ascii_case("NTFS") {
                return Err(format!(
                    "目录联接只支持 NTFS 卷，{} 当前格式为 {}",
                    root.display(),
                    if fmt.is_empty() { "未知" } else { &fmt }
                ));
            }
        }
    }
    #[cfg(not(windows))]
    {
        let _ = (&src_root, &dst_root);
    }

    create_link(&src, &target)?;
    let size = spacekeeper_core::path_size(&target);
    Ok(TransferResult {
        ok: true,
        source: norm(&src),
        target: norm(&target),
        size_bytes: size,
        size_human: spacekeeper_core::format_size(size),
        error: String::new(),
    })
}

// ============================================================
// 还原：删除联接，把数据搬回原路径
// ============================================================
pub fn restore_link<F: FnMut(TransferProgress)>(raw_link: &str, mut cb: F) -> Result<TransferResult, String> {
    let link = PathBuf::from(raw_link.trim().trim_matches('"'));
    let meta = std::fs::symlink_metadata(&link).map_err(|_| format!("路径不存在：{}", link.display()))?;
    if !is_reparse(&meta) {
        return Err("该路径不是链接/目录联接，无法还原".to_string());
    }
    let real = strip_extended(
        &std::fs::read_link(&link).map_err(|e| format!("读取联接目标失败：{e}"))?,
    );
    if !real.is_dir() {
        return Err(format!("联接指向的真实目录不存在：{}", real.display()));
    }

    let parent = link.parent().ok_or("无法解析原路径的上级目录")?;
    let size = spacekeeper_core::path_size(&real);
    let free = volume_free(parent);
    if free < size + 100 * 1024 * 1024 {
        return Err(format!(
            "原磁盘空间不足，无法还原：需要 {}，当前可用 {}",
            spacekeeper_core::format_size(size + 100 * 1024 * 1024),
            spacekeeper_core::format_size(free)
        ));
    }

    // 只删除联接本身，不触碰真实数据
    remove_link(&link)?;

    cb(TransferProgress {
        phase: "move".to_string(),
        percent: 0.0,
        copied_bytes: 0,
        total_bytes: size,
        speed: 0,
    });
    if let Err(e) = move_tree(&real, &link, size, &mut cb) {
        // 搬回失败：恢复链接，保证原路径仍可用
        let _ = create_link(&link, &real);
        return Err(format!("{e}；已恢复为目录联接，数据仍在 {}", real.display()));
    }
    if real.exists() {
        let _ = create_link(&link, &real);
        return Err(format!(
            "数据未能完全搬回（可能有程序占用），已恢复为目录联接；请退出相关程序后重试"
        ));
    }

    cb(TransferProgress {
        phase: "done".to_string(),
        percent: 100.0,
        copied_bytes: size,
        total_bytes: size,
        speed: 0,
    });
    Ok(TransferResult {
        ok: true,
        source: norm(&link),
        target: norm(&real),
        size_bytes: size,
        size_human: spacekeeper_core::format_size(size),
        error: String::new(),
    })
}

// ============================================================
// 单元测试（真实跑到 robocopy / mklink，仅本机执行）
// ============================================================
#[cfg(test)]
mod tests {
    use super::*;

    fn temp_dir(tag: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("aisk-transfer-{tag}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[cfg(windows)]
    #[test]
    fn reject_critical_and_invalid_targets() {
        // 系统目录不允许整体搬家
        let windir = std::env::var("WINDIR").unwrap();
        assert!(guard_critical(Path::new(&windir)).is_err());
        // Windows 目录内部子目录（如 System32）同样拒绝
        let system32 = Path::new(&windir).join("System32");
        assert!(guard_critical(&system32).is_err());
        // 目标在源内部
        assert!(is_inside(Path::new(r"D:\a\b\c"), Path::new(r"D:\a\b")));
    }

    // ---- Windows 安装目录整树保护（修复前只拦截 WINDIR 本体）----

    #[cfg(windows)]
    #[test]
    fn guard_rejects_whole_windows_tree() {
        let windir = PathBuf::from(std::env::var("WINDIR").unwrap());
        // 本体
        assert!(guard_critical(&windir).is_err(), "WINDIR 本体应被拒绝");
        // 一级子目录
        assert!(
            guard_critical(&windir.join("System32")).is_err(),
            "System32 应被拒绝"
        );
        // 深层子目录
        assert!(
            guard_critical(&windir.join("System32").join("drivers").join("etc")).is_err(),
            "Windows 目录深层子目录也应被拒绝"
        );
        // 大小写不敏感（Windows 路径不区分大小写）
        let upper = PathBuf::from(windir.to_string_lossy().to_uppercase())
            .join("SYSTEM32")
            .join("DRIVERS");
        assert!(
            guard_critical(&upper).is_err(),
            "大写形式的系统目录同样应被拒绝"
        );
    }

    #[cfg(windows)]
    #[test]
    fn guard_allows_normal_and_sibling_dirs() {
        let base = temp_dir("guard-ok");
        // 普通临时目录允许
        assert!(guard_critical(&base).is_ok(), "普通目录不应被拦截");
        // AppData 子目录允许（只是禁止 AppData 本体整体搬家）
        assert!(guard_critical(&base.join("AppData").join("Roaming").join("Tencent")).is_ok());
        // 与 Windows 目录同前缀但不同目录（C:\Windows2）不能误判
        let windir = PathBuf::from(std::env::var("WINDIR").unwrap());
        let sibling = windir.with_file_name("Windows2");
        assert!(!is_inside(&sibling, &windir), "前缀相同但不是子目录");
        assert!(
            guard_critical(&sibling.join("System32")).is_ok(),
            "同前缀目录不应被系统目录规则误伤"
        );
        let _ = std::fs::remove_dir_all(&base);
    }

    #[cfg(windows)]
    #[test]
    fn move_and_link_reject_windows_source() {
        let base = temp_dir("guard-move");
        let windir = PathBuf::from(std::env::var("WINDIR").unwrap());
        let target = base.to_string_lossy().to_string();

        // 模式A：源为 WINDIR 时必须在动手前就拒绝，不能产生任何移动
        let err = move_with_link(&windir.to_string_lossy(), &target, |_p| {}).unwrap_err();
        assert!(err.contains("系统目录"), "模式A 应提示系统目录，实际：{err}");

        // 模式B：源为 WINDIR\System32 同样拒绝
        let real = base.join("real");
        std::fs::create_dir_all(&real).unwrap();
        let err2 = link_existing(
            &windir.join("System32").to_string_lossy(),
            &real.to_string_lossy(),
        )
        .unwrap_err();
        assert!(err2.contains("系统目录"), "模式B 应提示系统目录，实际：{err2}");

        // WINDIR 本体没被搬走
        assert!(windir.join("System32").is_dir(), "系统目录必须原样保留");
        let _ = std::fs::remove_dir_all(&base);
    }

    #[cfg(unix)]
    #[test]
    fn guard_rejects_unix_system_dirs_and_home_root() {
        assert!(guard_critical(Path::new("/")).is_err(), "根目录应被拒绝");
        assert!(guard_critical(Path::new("/usr")).is_err(), "/usr 应被拒绝");
        assert!(
            guard_critical(Path::new("/usr/local/lib")).is_err(),
            "/usr 子目录应被拒绝"
        );
        if let Ok(home) = std::env::var("HOME") {
            assert!(
                guard_critical(Path::new(&home)).is_err(),
                "用户主目录本体应被拒绝"
            );
        }
        assert!(is_inside(
            Path::new("/home/user/.config/Tencent"),
            Path::new("/home/user/.config")
        ));
        let base = temp_dir("guard-unix");
        assert!(guard_critical(&base).is_ok(), "普通目录不应被拦截");
        let _ = std::fs::remove_dir_all(&base);
    }

    #[test]
    fn move_then_link_and_restore() {
        let base = temp_dir("roundtrip");
        let src = base.join("data");
        let parent = base.join("store");
        std::fs::create_dir_all(&src).unwrap();
        std::fs::create_dir_all(&parent).unwrap();
        std::fs::write(src.join("a.txt"), b"hello-aisk").unwrap();

        let mut events = 0usize;
        let res = move_with_link(
            &src.to_string_lossy(),
            &parent.to_string_lossy(),
            |_p| events += 1,
        )
        .expect("搬家应成功");
        assert!(res.ok);
        assert!(events > 0, "应至少推送一次进度");
        assert!(res.target.ends_with("data"));

        // 原路径变成联接，且内容可读
        let meta = std::fs::symlink_metadata(&src).unwrap();
        assert!(is_reparse(&meta), "原路径应为目录联接");
        assert_eq!(std::fs::read_to_string(src.join("a.txt")).unwrap(), "hello-aisk");

        // 检测接口能识别联接与真实目标，并按真实目录统计体积
        let info = inspect_path(&src.to_string_lossy()).unwrap();
        assert!(info.is_link);
        assert!(info.link_target.to_ascii_lowercase().ends_with("data"));
        assert!(info.size_bytes > 0, "联接应统计真实数据体积");

        // 还原
        let back = restore_link(&src.to_string_lossy(), |_p| {}).expect("还原应成功");
        assert!(back.ok);
        let meta2 = std::fs::symlink_metadata(&src).unwrap();
        assert!(!is_reparse(&meta2), "还原后应为真实目录");
        assert_eq!(std::fs::read_to_string(src.join("a.txt")).unwrap(), "hello-aisk");
        assert!(!Path::new(&res.target).exists(), "新位置副本应已删除");

        let _ = std::fs::remove_dir_all(&base);
    }

    #[test]
    fn link_existing_only() {
        let base = temp_dir("linkonly");
        let real = base.join("real");
        let link = base.join("origin");
        std::fs::create_dir_all(&real).unwrap();
        std::fs::write(real.join("b.txt"), b"data").unwrap();

        let res = link_existing(&link.to_string_lossy(), &real.to_string_lossy()).expect("建链应成功");
        assert!(res.ok);
        assert!(is_reparse(&std::fs::symlink_metadata(&link).unwrap()));
        assert_eq!(std::fs::read_to_string(link.join("b.txt")).unwrap(), "data");
        // 非空原目录必须被拒绝
        let dirty = base.join("dirty");
        std::fs::create_dir_all(&dirty).unwrap();
        std::fs::write(dirty.join("x"), b"1").unwrap();
        assert!(link_existing(&dirty.to_string_lossy(), &real.to_string_lossy()).is_err());

        let _ = std::fs::remove_dir_all(&base);
    }
}
