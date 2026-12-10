// 后端桥接：Tauri 内走 invoke/事件；浏览器内走模拟数据（便于纯前端调试）
import { getVersion } from "@tauri-apps/api/app";
import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import { DEFAULT_SETTINGS, type AppSettings, type BatchItemInput, type BatchProgress, type BatchReport, type CleanResult, type CommonSkillEntry, type DiskInventory, type LinkDiagnosis, type LogEntry, type PathInspect, type RegistryCleanReport, type RegistryResidue, type RuleToolReport, type ScanItem, type ScanProgress, type Suggestion, type ToolDbDiff, type ToolInfo, type TransferProgress, type TransferResult, type UpdateCheckResult } from "./types";
import { MOCK_COMMON_SKILLS, MOCK_DISK_INVENTORY, MOCK_LINK_DIAGNOSES, MOCK_LOGS, MOCK_REGISTRY_RESIDUE, MOCK_RULE_REPORTS, MOCK_TOOLS, mockRegistryCleanReport, mockScanItems, mockSuggestions } from "./mock";

export const isTauri = typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;

const LS_SETTINGS = "aispacekeeper-settings";

function mockSettings(): AppSettings {
  try {
    const raw = localStorage.getItem(LS_SETTINGS);
    if (raw) return { ...DEFAULT_SETTINGS, ...(JSON.parse(raw) as Partial<AppSettings>) };
  } catch {
    // 忽略损坏的本地设置
  }
  return { ...DEFAULT_SETTINGS };
}

export async function getTools(): Promise<ToolInfo[]> {
  if (!isTauri) return MOCK_TOOLS;
  return invoke<ToolInfo[]>("get_tools");
}

export async function getSettings(): Promise<AppSettings> {
  if (!isTauri) return mockSettings();
  return invoke<AppSettings>("get_settings");
}

export async function saveSettings(settings: AppSettings): Promise<void> {
  if (!isTauri) {
    localStorage.setItem(LS_SETTINGS, JSON.stringify(settings));
    return;
  }
  await invoke("save_settings", { settings });
}

export interface ScanCallbacks {
  onProgress?: (p: ScanProgress) => void;
  onToolDone?: (toolId: string, items: ScanItem[]) => void;
}

export async function scanTools(toolIds: string[], cb: ScanCallbacks = {}): Promise<ScanItem[]> {
  if (isTauri) {
    interface ToolDonePayload {
      toolId: string;
      items: ScanItem[];
    }
    const offProgress = await listen<ScanProgress>("scan-progress", (e) => cb.onProgress?.(e.payload));
    const offDone = await listen<ToolDonePayload>("scan-tool-done", (e) => {
      cb.onToolDone?.(e.payload.toolId, e.payload.items);
    });
    try {
      return await invoke<ScanItem[]>("scan_tools", { toolIds });
    } finally {
      offProgress();
      offDone();
    }
  }

  // 浏览器模拟：按工具逐个产出，模拟真实扫描节奏
  const tools = MOCK_TOOLS.filter((t) => toolIds.includes(t.id));
  const all: ScanItem[] = [];
  for (let i = 0; i < tools.length; i += 1) {
    const tool = tools[i];
    await new Promise((r) => setTimeout(r, 260));
    const items = mockScanItems(tool.id);
    all.push(...items);
    cb.onToolDone?.(tool.id, items);
    cb.onProgress?.({ toolId: tool.id, toolName: tool.name, done: i + 1, total: tools.length });
  }
  return all;
}

export async function cancelScan(): Promise<void> {
  if (!isTauri) return;
  await invoke("cancel_scan");
}

// ============================================================
// 规则与技能（只读体检）+ 扫描建议（离线规则引擎）
// ============================================================
/** 规则文件体检 + 技能推荐（只读；浏览器预览返回模拟数据） */
export async function listRuleFiles(): Promise<RuleToolReport[]> {
  if (!isTauri) return MOCK_RULE_REPORTS;
  return invoke<RuleToolReport[]>("list_rule_files");
}

/** 常用 Skill 推荐清单（随工具库远端覆盖层更新；浏览器预览返回模拟数据） */
export async function listCommonSkills(): Promise<CommonSkillEntry[]> {
  if (!isTauri) return MOCK_COMMON_SKILLS;
  return invoke<CommonSkillEntry[]>("list_common_skills");
}

/** 扫描建议（纯本地规则引擎；浏览器预览用同规则的前端模拟实现） */
export async function generateSuggestions(items: ScanItem[]): Promise<Suggestion[]> {
  if (!isTauri) return mockSuggestions(items);
  return invoke<Suggestion[]>("generate_suggestions", { items });
}

export async function cleanItems(paths: string[]): Promise<CleanResult> {
  if (!isTauri) {
    const freed = 0;
    return { cleaned: paths.length, failed: 0, freedBytes: freed, freedHuman: "0 B", errors: [] };
  }
  return invoke<CleanResult>("clean_items", { paths });
}

export async function openPath(path: string): Promise<void> {
  if (!isTauri) return;
  await invoke("open_path", { path });
}

export async function readLog(limit = 200): Promise<LogEntry[]> {
  if (!isTauri) return MOCK_LOGS;
  return invoke<LogEntry[]>("read_log", { limit });
}

/** 用系统默认浏览器打开链接 */
export async function openUrl(url: string): Promise<void> {
  if (!isTauri) {
    window.open(url, "_blank", "noopener");
    return;
  }
  await invoke("open_url", { url });
}

/** 检测更新；浏览器预览返回固定「已是最新」，保证纯前端调试可用 */
export async function checkUpdate(): Promise<UpdateCheckResult> {
  if (!isTauri) {
    return {
      status: "upToDate",
      currentVersion: "2.1.0",
      latestVersion: "2.1.0",
      checkedAt: new Date().toLocaleString(),
    };
  }
  return invoke<UpdateCheckResult>("check_update");
}

/** 检查工具库更新（远端 tools.json 与内置库 diff；浏览器预览返回无更新） */
export async function checkToolDbUpdate(): Promise<ToolDbDiff> {
  if (!isTauri) {
    return { status: "upToDate", added: [], removed: [], changed: [], remoteTotal: 18, checkedAt: new Date().toLocaleString() };
  }
  return invoke<ToolDbDiff>("check_tool_db_update");
}

/** 应用工具库更新：重新拉取并校验后写入本地覆盖层，返回工具总数 */
export async function applyToolDbUpdate(): Promise<number> {
  if (!isTauri) return 18;
  return invoke<number>("apply_tool_db_update");
}

/** 当前应用版本（Tauri 内取自 tauri.conf.json，浏览器预览返回 null） */
export async function getAppVersion(): Promise<string | null> {
  if (!isTauri) return null;
  try {
    return await getVersion();
  } catch {
    return null;
  }
}

export async function addCustomTool(name: string, path: string): Promise<ToolInfo> {
  if (!isTauri) {
    return { id: `custom-${Date.now()}`, name, category: "custom", platforms: ["windows"], installed: true, pathCount: 1 };
  }
  return invoke<ToolInfo>("add_custom_tool", { name, path });
}

// ============================================================
// 空间搬家（仅桌面版可用）
// ============================================================
const DESKTOP_ONLY = "空间搬家需要桌面版才能执行（浏览器预览不支持）";

export async function pickFolder(initial?: string): Promise<string | null> {
  if (!isTauri) throw new Error(DESKTOP_ONLY);
  return invoke<string | null>("pick_folder", { initial: initial || null });
}

export async function inspectPath(path: string): Promise<PathInspect> {
  if (!isTauri) throw new Error(DESKTOP_ONLY);
  return invoke<PathInspect>("inspect_path", { path });
}

/** 进度事件只在 Tauri 内存在；浏览器下直接执行（会抛错） */
async function withTransferProgress<T>(run: () => Promise<T>, onProgress?: (p: TransferProgress) => void): Promise<T> {
  if (!isTauri) throw new Error(DESKTOP_ONLY);
  let off: (() => void) | null = null;
  if (onProgress) {
    off = await listen<TransferProgress>("transfer-progress", (e) => onProgress(e.payload));
  }
  try {
    return await run();
  } finally {
    off?.();
  }
}

export async function moveWithLink(
  source: string,
  targetParent: string,
  onProgress?: (p: TransferProgress) => void,
): Promise<TransferResult> {
  return withTransferProgress(
    () => invoke<TransferResult>("move_with_link", { source, targetParent }),
    onProgress,
  );
}

export async function linkExisting(source: string, target: string): Promise<TransferResult> {
  if (!isTauri) throw new Error(DESKTOP_ONLY);
  return invoke<TransferResult>("link_existing", { source, target });
}

export async function restoreLink(link: string, onProgress?: (p: TransferProgress) => void): Promise<TransferResult> {
  return withTransferProgress(() => invoke<TransferResult>("restore_link", { link }), onProgress);
}

// ============================================================
// 磁盘盘点 + 联接健康（只读诊断；还原复用上面的 restoreLink）
// ============================================================
/** 盘点整机磁盘与分区（只读，浏览器预览返回模拟数据） */
export async function diskInventory(): Promise<DiskInventory> {
  if (!isTauri) return MOCK_DISK_INVENTORY;
  return invoke<DiskInventory>("disk_inventory");
}

/** 体检所有空间搬家联接的健康状态（只读，浏览器预览返回模拟数据） */
export async function diagnoseLinks(): Promise<LinkDiagnosis[]> {
  if (!isTauri) return MOCK_LINK_DIAGNOSES;
  return invoke<LinkDiagnosis[]>("diagnose_links");
}

// ============================================================
// 注册表残留（只读扫描 + 备份后整键删除）
// ============================================================
/** 扫描 AI 工具的注册表残留（只读；浏览器预览返回模拟数据） */
export async function scanRegistryResidue(): Promise<RegistryResidue[]> {
  if (!isTauri) return MOCK_REGISTRY_RESIDUE;
  return invoke<RegistryResidue[]>("scan_registry_residue");
}

/** 清理注册表残留（后端先 reg export 备份，备份失败则跳过该键） */
export async function cleanRegistryResidue(keys: string[]): Promise<RegistryCleanReport> {
  if (!isTauri) return mockRegistryCleanReport(keys);
  return invoke<RegistryCleanReport>("clean_registry_residue", { keys });
}

// ============================================================
// 迁移中心：批量搬家（逐项串行 + 按字节加权进度）
// ============================================================
/** 批量迁移多个目录；进度通过 transfer-batch-progress 事件逐帧回传 */
export async function transferBatch(
  items: BatchItemInput[],
  onProgress?: (p: BatchProgress) => void,
): Promise<BatchReport> {
  if (!isTauri) throw new Error(DESKTOP_ONLY);
  let off: (() => void) | undefined;
  if (onProgress) {
    off = await listen<BatchProgress>("transfer-batch-progress", (e) => onProgress(e.payload));
  }
  try {
    return await invoke<BatchReport>("transfer_batch", { items });
  } finally {
    off?.();
  }
}

/** 请求停止批量迁移（当前正在搬的目录会搬完，剩余项标记为已取消） */
export async function cancelTransferBatch(): Promise<void> {
  if (!isTauri) return;
  await invoke("cancel_transfer_batch");
}
