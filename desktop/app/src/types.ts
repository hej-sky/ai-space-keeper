// 与 Rust 后端 serde 模型一一对应的类型定义

export type Assessment = "safe" | "safe-but-check" | "warning" | "danger" | "unknown";

export interface ScanItem {
  path: string;
  name: string;
  type: "DIR" | "FILE";
  sizeBytes: number;
  sizeHuman: string;
  lastWrite: string | null;
  daysOld: number;
  toolId: string;
  parentName: string;
  purpose: string;
  description: string | null;
  relatedTo: string | null;
  assessment: Assessment;
  confidence: string;
  reason: string;
  suggestion: string;
  riskSort: number;
}

export interface ToolInfo {
  id: string;
  name: string;
  category: string;
  platforms: string[];
  installed: boolean;
  pathCount: number;
}

export interface AppSettings {
  theme: string;
  autoScanOnStart: boolean;
  checkUpdateOnStart: boolean;
}

export interface ScanProgress {
  toolId: string;
  toolName: string;
  done: number;
  total: number;
}

export interface LogEntry {
  time: string;
  action: string;
  target: string;
  sizeHuman: string;
  result: string;
  detail: string;
  toolId: string;
}

export interface CleanResult {
  cleaned: number;
  failed: number;
  freedBytes: number;
  freedHuman: string;
  errors: string[];
}

export const DEFAULT_SETTINGS: AppSettings = {
  theme: "deep-blue-black",
  autoScanOnStart: false,
  checkUpdateOnStart: true,
};

// 评估等级 → 界面文案 / 样式
export const RISK_META: Record<Assessment, { label: string; cls: string }> = {
  safe: { label: "可安全清理", cls: "safe" },
  "safe-but-check": { label: "建议确认", cls: "confirm" },
  warning: { label: "需要留意", cls: "notice" },
  danger: { label: "请勿删除", cls: "danger" },
  unknown: { label: "待确认", cls: "unknown" },
};
