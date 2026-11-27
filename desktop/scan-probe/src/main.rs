//! AI SpaceKeeper 扫描探针（CLI）
//!
//! 扫描规则已经抽到 `spacekeeper-core`，本程序只负责参数解析与 JSON 输出，
//! 用于和 PowerShell 版逐字段比对（只读，不做任何删除/移动）。
//!
//! 用法：
//!   cargo run -- --tool claude-code
//!   cargo run -- --tool workbuddy --pretty --out D:\tmp\probe.json
//!   cargo run -- --tools ..\..\app\Data\tools.json

use std::env;
use std::fs;
use std::path::PathBuf;
use std::process::exit;
use std::sync::atomic::AtomicBool;
use std::time::SystemTime;

use spacekeeper_core as core;

struct Options {
    tools: Option<PathBuf>,
    custom: Option<PathBuf>,
    tool_id: Option<String>,
    out: Option<PathBuf>,
    pretty: bool,
    include_not_installed: bool,
}

fn parse_args() -> Options {
    let mut opt = Options {
        tools: None,
        custom: None,
        tool_id: None,
        out: None,
        pretty: false,
        include_not_installed: false,
    };
    let mut args = env::args().skip(1);
    while let Some(a) = args.next() {
        match a.as_str() {
            "--tools" => opt.tools = args.next().map(PathBuf::from),
            "--custom" => opt.custom = args.next().map(PathBuf::from),
            "--tool" => opt.tool_id = args.next(),
            "--out" => opt.out = args.next().map(PathBuf::from),
            "--pretty" => opt.pretty = true,
            "--all" => opt.include_not_installed = true,
            "--help" | "-h" => {
                print_help();
                exit(0);
            }
            other => {
                eprintln!("未知参数：{other}");
                print_help();
                exit(2);
            }
        }
    }
    opt
}

fn print_help() {
    println!("AI SpaceKeeper 扫描探针（只读）");
    println!();
    println!("用法：scan-probe [选项]");
    println!();
    println!("  --tools <路径>   指定 tools.json（默认自动向上查找 app/Data/tools.json）");
    println!("  --custom <路径>  指定 custom-tools.json（默认与 tools.json 同目录）");
    println!("  --tool <id>      只扫描指定工具，例如 workbuddy / trae-cn / claude-code");
    println!("  --all            包含未安装的工具");
    println!("  --out <路径>     结果写入文件（默认输出到标准输出）");
    println!("  --pretty         美化 JSON 输出");
}

fn default_tools_path() -> Option<PathBuf> {
    let candidates = [
        PathBuf::from("app/Data/tools.json"),
        PathBuf::from("../app/Data/tools.json"),
        PathBuf::from("../../app/Data/tools.json"),
        PathBuf::from("desktop/../app/Data/tools.json"),
    ];
    candidates.into_iter().find(|p| p.is_file())
}

fn main() {
    let opt = parse_args();

    let tools_path = match opt.tools.clone().or_else(default_tools_path) {
        Some(p) => p,
        None => {
            eprintln!("未找到 tools.json，请用 --tools 指定路径");
            exit(2);
        }
    };

    let mut db = match core::load_database(&tools_path) {
        Ok(db) => db,
        Err(e) => {
            eprintln!("{e}");
            exit(2);
        }
    };

    let custom_path = opt.custom.clone().unwrap_or_else(|| {
        tools_path
            .parent()
            .map(|p| p.join("custom-tools.json"))
            .unwrap_or_else(|| PathBuf::from("custom-tools.json"))
    });
    if custom_path.is_file() {
        match core::load_database(&custom_path) {
            Ok(c) => core::merge_database(&mut db, c),
            Err(e) => eprintln!("自定义目录加载失败（已跳过）：{e}"),
        }
    }

    let ids: Vec<String> = match &opt.tool_id {
        Some(id) => vec![id.clone()],
        None => db
            .tools
            .iter()
            .filter(|t| opt.include_not_installed || core::tool_installed(t))
            .map(|t| t.id.clone())
            .collect(),
    };

    let started = SystemTime::now();
    let cancel = AtomicBool::new(false);
    let items = core::scan_selected(&db, &ids, &cancel, |tool, _| {
        eprintln!("扫描 {}（{}）…", tool.name, tool.id);
    });

    let json = if opt.pretty {
        serde_json::to_string_pretty(&items)
    } else {
        serde_json::to_string(&items)
    }
    .unwrap_or_else(|e| {
        eprintln!("序列化失败：{e}");
        exit(1);
    });

    match &opt.out {
        Some(p) => {
            if let Err(e) = fs::write(p, json.as_bytes()) {
                eprintln!("写入 {} 失败：{e}", p.display());
                exit(1);
            }
        }
        None => println!("{json}"),
    }

    let total: u64 = items.iter().map(|i| i.size_bytes).sum();
    let elapsed = started.elapsed().unwrap_or_default();
    eprintln!(
        "完成：工具 {} 个，条目 {} 条，合计 {}，耗时 {:.2}s",
        ids.len(),
        items.len(),
        core::format_size(total),
        elapsed.as_secs_f64()
    );
}
