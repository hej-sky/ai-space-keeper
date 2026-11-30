// Windows 发布版不弹控制台窗口
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod single_instance;

fn main() {
    if !single_instance::acquire_single_instance() {
        single_instance::show_already_running_message();
        // Windows 弹一个模态提示（因为发布版无控制台，stderr 看不到）
        #[cfg(windows)]
        {
            use std::ffi::OsStr;
            use std::os::windows::ffi::OsStrExt;
            extern "system" {
                fn MessageBoxW(h_wnd: *mut std::ffi::c_void, lp_text: *const u16, lp_caption: *const u16, u_type: u32) -> i32;
            }
            let msg: Vec<u16> = OsStr::new("AI SpaceKeeper 已经在运行，请先关闭已打开的实例再启动。")
                .encode_wide().chain(std::iter::once(0)).collect();
            let cap: Vec<u16> = OsStr::new("AI SpaceKeeper")
                .encode_wide().chain(std::iter::once(0)).collect();
            unsafe { MessageBoxW(std::ptr::null_mut(), msg.as_ptr(), cap.as_ptr(), 0x40); } // MB_OK | MB_ICONINFORMATION
        }
        std::process::exit(1);
    }
    ai_spacekeeper_lib::run()
}
