// 浏览器预览用的模拟数据：字段形态与 Rust 后端完全一致，便于脱离 Tauri 调试界面
import type { DiskInventory, LinkDiagnosis, LogEntry, RegistryCleanReport, RegistryResidue, ScanItem, ToolInfo } from "./types";

const HOUR = 3600 * 1000;

function human(bytes: number): string {
  if (bytes === 0) return "0 B";
  const units = ["B", "KB", "MB", "GB", "TB"];
  let v = bytes;
  let i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i += 1;
  }
  if (i === 0) return `${Math.round(v)} B`;
  return `${Math.round(v * 100) / 100} ${units[i]}`;
}

interface MockSpec {
  name: string;
  purpose: string;
  size: number;
  hours: number;
  assessment: ScanItem["assessment"];
  reason: string;
  suggestion: string;
  description?: string;
  relatedTo?: string;
}

let seq = 0;

function item(toolId: string, path: string, spec: MockSpec): ScanItem {
  seq += 1;
  return {
    path,
    name: spec.name,
    type: "DIR",
    sizeBytes: spec.size,
    sizeHuman: human(spec.size),
    lastWrite: new Date(Date.now() - spec.hours * HOUR).toISOString(),
    daysOld: Math.round(spec.hours / 24),
    toolId,
    parentName: "",
    purpose: spec.purpose,
    description: spec.description ?? null,
    relatedTo: spec.relatedTo ?? null,
    assessment: spec.assessment,
    confidence: "high",
    reason: spec.reason,
    suggestion: spec.suggestion,
    riskSort: ["safe", "safe-but-check", "warning", "unknown", "danger"].indexOf(spec.assessment),
  };
}

export const MOCK_TOOLS: ToolInfo[] = [
  { id: "cursor", name: "Cursor", category: "ai-editor", platforms: ["windows"], installed: true, pathCount: 13 },
  { id: "trae-cn", name: "Trae CN (国内版)", category: "ai-editor", platforms: ["windows"], installed: true, pathCount: 14 },
  { id: "workbuddy", name: "WorkBuddy", category: "ai-editor", platforms: ["windows"], installed: true, pathCount: 6 },
  { id: "lingma", name: "通义灵码 Lingma", category: "ai-editor", platforms: ["windows"], installed: true, pathCount: 4 },
  { id: "claude-code", name: "Claude Code (CLI)", category: "ai-cli", platforms: ["windows"], installed: true, pathCount: 3 },
  { id: "trae", name: "Trae (国际版)", category: "ai-editor", platforms: ["windows"], installed: false, pathCount: 8 },
  { id: "windsurf", name: "Windsurf", category: "ai-editor", platforms: ["windows"], installed: false, pathCount: 11 },
  { id: "codebuddy", name: "CodeBuddy (腾讯云代码助手)", category: "ai-editor", platforms: ["windows"], installed: false, pathCount: 1 },
  { id: "codex", name: "Codex CLI", category: "ai-cli", platforms: ["windows"], installed: false, pathCount: 2 },
  { id: "opencode", name: "OpenCode", category: "ai-editor", platforms: ["windows"], installed: false, pathCount: 3 },
  { id: "kiro", name: "Kiro (AWS)", category: "ai-editor", platforms: ["windows"], installed: false, pathCount: 1 },
  { id: "qoder", name: "Qoder / QoderWork", category: "ai-editor", platforms: ["windows"], installed: false, pathCount: 2 },
  { id: "deepseek", name: "DeepSeek 桌面客户端", category: "ai-chat", platforms: ["windows"], installed: false, pathCount: 8 },
  { id: "claude-desktop", name: "Claude Desktop", category: "ai-chat", platforms: ["windows"], installed: false, pathCount: 7 },
  { id: "chatgpt-desktop", name: "ChatGPT Desktop", category: "ai-chat", platforms: ["windows"], installed: false, pathCount: 5 },
  { id: "ollama", name: "Ollama", category: "ai-model-runtime", platforms: ["windows"], installed: false, pathCount: 2 },
  { id: "lmstudio", name: "LM Studio", category: "ai-model-runtime", platforms: ["windows"], installed: false, pathCount: 2 },
  { id: "huggingface", name: "Hugging Face Cache", category: "ai-model-runtime", platforms: ["windows"], installed: false, pathCount: 2 },
];

const MB = 1024 * 1024;

export function mockScanItems(toolId: string): ScanItem[] {
  const cursor = "C:\\Users\\Administrator\\AppData\\Roaming\\Cursor";
  const trae = "C:\\Users\\Administrator\\AppData\\Roaming\\Trae CN";
  const workbuddy = "C:\\Users\\Administrator\\.workbuddy";
  const lingma = "C:\\Users\\Administrator\\AppData\\Roaming\\Lingma";
  const claude = "C:\\Users\\Administrator\\.claude";

  if (toolId === "cursor") {
    return [
      item(toolId, `${cursor}\\User\\workspaceStorage`, {
        name: "workspaceStorage",
        purpose: "Workspace Storage",
        size: 936 * MB,
        hours: 2,
        assessment: "safe",
        reason: "标准缓存/日志目录名",
        suggestion: "可安全删除，应用会自动重建",
        description: "各项目工作区状态（每个子目录对应一个打开过的项目）",
      }),
      item(toolId, `${cursor}\\User\\workspaceStorage\\9f2c1a4b8e7d6c5f`, {
        name: "9f2c1a4b8e7d6c5f",
        purpose: "Workspace Storage > 9f2c1a4b8e7d6c5f",
        size: 736 * MB,
        hours: 2,
        assessment: "safe",
        reason: "工作区状态缓存",
        suggestion: "删除后窗口布局会恢复默认",
        description: "工作区数据（对应一个打开过的项目）",
        relatedTo: "关联项目：D:\\gitee\\ai-spaceKeeper",
      }),
      item(toolId, `${cursor}\\User\\workspaceStorage\\2b7d5c9e1a3f8b64`, {
        name: "2b7d5c9e1a3f8b64",
        purpose: "Workspace Storage > 2b7d5c9e1a3f8b64",
        size: 200 * MB,
        hours: 26,
        assessment: "safe",
        reason: "工作区状态缓存",
        suggestion: "删除后窗口布局会恢复默认",
        description: "工作区数据（对应一个打开过的项目）",
        relatedTo: "关联项目：D:\\workspace\\demo-web",
      }),
      item(toolId, `${cursor}\\User\\History`, {
        name: "History",
        purpose: "File History",
        size: 264 * MB,
        hours: 30,
        assessment: "safe-but-check",
        reason: "本地编辑历史，可重建",
        suggestion: "不影响代码，但会丢失撤销历史",
        description: "本地编辑历史（每个子目录对应一个文件的历史版本）",
      }),
      item(toolId, `${cursor}\\User\\globalStorage`, {
        name: "globalStorage",
        purpose: "Extension Data",
        size: 120 * MB,
        hours: 72,
        assessment: "danger",
        reason: "插件持久化数据，删除会丢失配置与登录态",
        suggestion: "请勿删除，建议只查看",
        description: "插件全局数据（每个子目录对应一个插件）",
      }),
      item(toolId, `${cursor}\\User\\sessions`, {
        name: "sessions",
        purpose: "Sessions",
        size: 168 * MB,
        hours: 4,
        assessment: "warning",
        reason: "AI 会话记录，可能仍被引用",
        suggestion: "先关闭 Cursor 再清理",
        description: "会话记录（聊天历史）",
        relatedTo: "关联会话/任务：设计系统重做",
      }),
      item(toolId, `${cursor}\\User\\blobs`, {
        name: "blobs",
        purpose: "Blobs",
        size: 108 * MB,
        hours: 10,
        assessment: "safe",
        reason: "标准缓存/日志目录名",
        suggestion: "可安全删除，应用会自动重建",
      }),
      item(toolId, `${cursor}\\logs`, {
        name: "logs",
        purpose: "Logs",
        size: 12 * MB,
        hours: 3,
        assessment: "safe",
        reason: "标准缓存/日志目录名",
        suggestion: "可安全删除，应用会自动重建",
      }),
    ];
  }

  if (toolId === "trae-cn") {
    return [
      item(toolId, `${trae}\\Cache`, {
        name: "Cache",
        purpose: "Cache",
        size: 468 * MB,
        hours: 5,
        assessment: "safe",
        reason: "标准缓存/日志目录名",
        suggestion: "可安全删除，应用会自动重建",
      }),
      item(toolId, `${trae}\\logs`, {
        name: "logs",
        purpose: "Logs",
        size: 96 * MB,
        hours: 5,
        assessment: "safe",
        reason: "标准缓存/日志目录名",
        suggestion: "可安全删除，应用会自动重建",
      }),
      item(toolId, `${trae}\\User\\History`, {
        name: "History",
        purpose: "File History",
        size: 48 * MB,
        hours: 50,
        assessment: "safe-but-check",
        reason: "本地编辑历史，可重建",
        suggestion: "不影响代码，但会丢失撤销历史",
      }),
    ];
  }

  if (toolId === "workbuddy") {
    return [
      item(toolId, `${workbuddy}\\logs`, {
        name: "logs",
        purpose: "Logs",
        size: 62 * MB,
        hours: 8,
        assessment: "safe",
        reason: "标准缓存/日志目录名",
        suggestion: "可安全删除，应用会自动重建",
      }),
      item(toolId, `${workbuddy}\\cache`, {
        name: "cache",
        purpose: "Cache",
        size: 34 * MB,
        hours: 9,
        assessment: "safe",
        reason: "标准缓存/日志目录名",
        suggestion: "可安全删除，应用会自动重建",
      }),
    ];
  }

  if (toolId === "lingma") {
    return [
      item(toolId, `${lingma}\\logs`, {
        name: "logs",
        purpose: "Logs",
        size: 214 * MB,
        hours: 26,
        assessment: "safe-but-check",
        reason: "日志目录，App 可能仍在引用",
        suggestion: "关闭 IDE 后再清理",
      }),
    ];
  }

  if (toolId === "claude-code") {
    return [
      item(toolId, `${claude}\\projects`, {
        name: "projects",
        purpose: "Projects",
        size: 42 * MB,
        hours: 6,
        assessment: "warning",
        reason: "项目会话目录，建议先查看",
        suggestion: "只清理已结束的旧会话",
        description: "会话记录（聊天历史）",
      }),
    ];
  }

  return [];
}

export const MOCK_LOGS: LogEntry[] = [
  {
    time: new Date(Date.now() - 3 * HOUR).toISOString(),
    action: "扫描",
    target: "全部已安装工具",
    sizeHuman: "2.36 GB",
    result: "成功",
    detail: "5 个工具，24 条记录",
    toolId: "",
  },
  {
    time: new Date(Date.now() - 26 * HOUR).toISOString(),
    action: "清理",
    target: "Cursor\\logs",
    sizeHuman: "12 MB",
    result: "成功",
    detail: "已移入回收站",
    toolId: "cursor",
  },
];

// ============================================================
// 磁盘盘点 + 联接健康（浏览器预览用）
// ============================================================
const GB = 1024 * 1024 * 1024;

export const MOCK_DISK_INVENTORY: DiskInventory = {
  generatedAt: new Date().toLocaleString("zh-CN", { hour12: false }),
  disks: [
    {
      index: 0,
      model: "Samsung SSD 980 PRO 1TB",
      sizeBytes: 954 * GB,
      partitionTable: "GPT",
      partitions: [
        { number: 1, letter: "", fileSystem: "", sizeBytes: Math.round(0.1 * GB), label: "EFI 系统分区" },
        { number: 2, letter: "C:", fileSystem: "NTFS", sizeBytes: 500 * GB, label: "系统" },
        { number: 3, letter: "D:", fileSystem: "NTFS", sizeBytes: Math.round(453.9 * GB), label: "数据" },
      ],
    },
    {
      index: 1,
      model: "WDC WD20EZBX-00AYRA0",
      sizeBytes: 1863 * GB,
      partitionTable: "MBR",
      partitions: [
        { number: 1, letter: "E:", fileSystem: "NTFS", sizeBytes: 931 * GB, label: "备份" },
        { number: 2, letter: "F:", fileSystem: "exFAT", sizeBytes: 932 * GB, label: "素材" },
      ],
    },
  ],
};

export const MOCK_LINK_DIAGNOSES: LinkDiagnosis[] = [
  {
    linkPath: "C:\\Users\\Administrator\\AppData\\Roaming\\Cursor",
    targetPath: "D:\\BigData\\Cursor",
    status: "ok",
    detail: "目录联接正常，软件读取不受影响",
    movedAt: "2026-11-20 14:32:10",
  },
  {
    linkPath: "C:\\Users\\Administrator\\AppData\\Roaming\\Tencent",
    targetPath: "E:\\BigData\\Tencent",
    status: "targetMissing",
    detail: "目标目录 E:\\BigData\\Tencent 已不存在，原位置的联接指向空白",
    movedAt: "2026-11-18 09:05:44",
  },
  {
    linkPath: "C:\\Users\\Administrator\\.ollama\\models",
    targetPath: "D:\\BigData\\ollama-models",
    status: "notLink",
    detail: "原位置是普通目录，不是目录联接（可能已手工搬回）",
    movedAt: "2026-11-10 21:11:03",
  },
];

// ============================================================
// 注册表残留（浏览器预览用）
// ============================================================
const UNINSTALL_HKCU = "HKEY_CURRENT_USER\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall";
const UNINSTALL_HKLM = "HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall";

export const MOCK_REGISTRY_RESIDUE: RegistryResidue[] = [
  {
    keyPath: `${UNINSTALL_HKCU}\\{6F1E2A4C-1B7D-4E58-9C33-2A5F8B7D1E64}`,
    displayName: "Windsurf 1.2.4",
    version: "1.2.4",
    publisher: "Codeium",
    toolId: "windsurf",
  },
  {
    keyPath: `${UNINSTALL_HKLM}\\Trae`,
    displayName: "Trae (国际版) 0.9.8",
    version: "0.9.8",
    publisher: "Trae AI",
    toolId: "trae",
  },
];

/** 模拟清理报告：全部删除成功，并给出一个可点开的备份目录 */
export function mockRegistryCleanReport(keys: string[]): RegistryCleanReport {
  const stamp = new Date().toISOString().slice(0, 19).replace(/[-:T]/g, "").replace(/^(\d{8})(\d{6})$/, "$1-$2");
  return {
    removed: keys.length,
    failed: 0,
    backupDir: "C:\\Users\\Administrator\\AppData\\Roaming\\AI SpaceKeeper\\backups\\registry",
    details: keys.map((key, idx) => `${key} — 已删除（备份：${stamp}-${idx + 1}.reg）`),
  };
}
