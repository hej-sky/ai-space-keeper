// 后端桥接：Tauri 内走 invoke/事件；浏览器内走模拟数据（便于纯前端调试）
import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import { DEFAULT_SETTINGS, type AppSettings, type CleanResult, type LogEntry, type ScanItem, type ScanProgress, type ToolInfo } from "./types";
import { MOCK_LOGS, MOCK_TOOLS, mockScanItems } from "./mock";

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

export async function addCustomTool(name: string, path: string): Promise<ToolInfo> {
  if (!isTauri) {
    return { id: `custom-${Date.now()}`, name, category: "custom", platforms: ["windows"], installed: true, pathCount: 1 };
  }
  return invoke<ToolInfo>("add_custom_tool", { name, path });
}
