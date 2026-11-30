// 跨平台单实例检测：Windows 用 CreateMutexW，Unix 用 POSIX sem_open
// 互斥量名与旧版 Launcher.cs 保持一致：Global\AI_SpaceKeeper_SingleInstance_v2
// 两版共用同一个名字 → 无论新旧，整个产品同时只能跑一个

#[cfg(windows)]
pub fn acquire_single_instance() -> bool {
    use std::ffi::OsStr;
    use std::os::windows::ffi::OsStrExt;

    #[link(name = "kernel32")]
    extern "system" {
        fn CreateMutexW(
            lp_mutex_attributes: *mut std::ffi::c_void,
            b_initial_owner: i32,
            lp_name: *const u16,
        ) -> *mut std::ffi::c_void;

        fn CloseHandle(h_object: *mut std::ffi::c_void) -> i32;

        fn GetLastError() -> u32;
    }

    // ERROR_ALREADY_EXISTS = 183
    const ERROR_ALREADY_EXISTS: u32 = 183;

    let name: Vec<u16> = OsStr::new(r"Global\AI_SpaceKeeper_SingleInstance_v2")
        .encode_wide()
        .chain(std::iter::once(0))
        .collect();

    unsafe {
        let handle = CreateMutexW(std::ptr::null_mut(), 1, name.as_ptr());
        if handle.is_null() {
            return true; // 创建失败，放开门槛
        }
        if GetLastError() == ERROR_ALREADY_EXISTS {
            CloseHandle(handle);
            return false; // 已有实例在运行
        }
        // 进程存活期间全程持有 Mutex，退出时 OS 自动清理
        let _ = handle;
        true
    }
}

#[cfg(unix)]
pub fn acquire_single_instance() -> bool {
    use std::ffi::CString;

    extern "C" {
        fn sem_open(name: *const i8, oflag: i32, mode: u32, value: u32) -> *mut std::ffi::c_void;
        fn sem_close(sem: *mut std::ffi::c_void) -> i32;
    }

    const O_CREAT: i32 = 0o100;
    const O_EXCL: i32 = 0o200;

    // POSIX semaphore 名必须以 / 开头，且不含斜杠
    let name = CString::new("/ai_spacekeeper_v2").unwrap();

    unsafe {
        let sem = sem_open(name.as_ptr(), O_CREAT | O_EXCL, 0o644, 1);
        if sem.is_null() {
            // 已存在或创建失败 → 尝试只打开
            let sem2 = sem_open(name.as_ptr(), 0, 0, 0);
            if !sem2.is_null() {
                sem_close(sem2);
            }
            return false;
        }
        let _ = sem;
        true
    }
}

/// 单实例获取失败时的友好提示
pub fn show_already_running_message() {
    // 简洁 stderr，Tauri 会在 main.rs 里 exit(1)，弹出错误前我们先 log
    eprintln!("AI SpaceKeeper 已经在运行，请先关闭已打开的实例");
}
