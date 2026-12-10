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
  /** 工具根目录（安装检测路径展开），用于「转移」预填；取不到为 null */
  rootPath?: string | null;
}

export interface AppSettings {
  theme: string;
  autoScanOnStart: boolean;
  checkUpdateOnStart: boolean;
  /** 启动时是否检查工具库更新（远端 tools.json 有变化时提示） */
  checkToolDbOnStart?: boolean;
  /** 上次检测更新时间（本地时间串），用于启动时的 24 小时节流 */
  lastUpdateCheck?: string | null;
  /** 上次检查工具库更新时间（本地时间串），同样 24 小时节流 */
  lastToolDbCheck?: string | null;
  /** 已提示过的新版本号，避免同一版本反复弹窗 */
  lastSeenVersion?: string | null;
}

/** 工具库更新检查结果；status 为业务态，网络失败也走 "error" 而不是抛异常 */
export interface ToolDbDiff {
  status: "upToDate" | "available" | "error";
  /** 新增工具，元素为「中文名（id）」 */
  added: string[];
  removed: string[];
  changed: string[];
  remoteTotal: number;
  checkedAt: string;
  message?: string | null;
}

/** 检测更新结果；status 为业务态，网络失败也走 "error" 而不是抛异常 */
export interface UpdateCheckResult {
  status: "upToDate" | "available" | "error";
  currentVersion: string;
  latestVersion?: string | null;
  notes?: string | null;
  downloadUrl?: string | null;
  homepage?: string | null;
  checkedAt: string;
  message?: string | null;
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

// ============================================================
// 空间搬家（搬移 + 目录联接）
// ============================================================
export interface PathInspect {
  exists: boolean;
  isDir: boolean;
  isLink: boolean;
  linkTarget: string;
  sizeBytes: number;
  sizeHuman: string;
  volume: string;
  volumeFormat: string;
  freeBytes: number;
  freeHuman: string;
}

export interface TransferProgress {
  phase: "scan" | "move" | "link" | "done";
  percent: number;
  copiedBytes: number;
  totalBytes: number;
  speed: number;
}

export interface TransferResult {
  ok: boolean;
  source: string;
  target: string;
  sizeBytes: number;
  sizeHuman: string;
  error: string;
}

// ============================================================
// 磁盘盘点 + 联接健康（只读诊断）
// ============================================================
/** 整机磁盘盘点结果 */
export interface DiskInventory {
  disks: DiskInfo[];
  /** 采集时间，如 2026-12-01 10:00:00 */
  generatedAt: string;
}

/** 一块物理磁盘 */
export interface DiskInfo {
  /** 磁盘序号（Windows 的 DiskNumber） */
  index: number;
  /** 型号，取不到时为「未知磁盘」 */
  model: string;
  /** 容量（字节） */
  sizeBytes: number;
  /** 分区表类型：GPT / MBR / 未知 */
  partitionTable: string;
  partitions: PartitionInfo[];
}

/** 磁盘上的一个分区 */
export interface PartitionInfo {
  number: number;
  /** 盘符；空串表示没有盘符（Linux 下为挂载点） */
  letter: string;
  /** 文件系统，如 NTFS / ext4 */
  fileSystem: string;
  sizeBytes: number;
  /** 卷标，取不到时为空串 */
  label: string;
}

/** 联接健康状态：正常 / 目标目录丢失 / 原位置联接丢失 / 原位置已不是联接 */
export type LinkStatus = "ok" | "targetMissing" | "linkMissing" | "notLink";

/** 单条搬家的当前健康状态 */
export interface LinkDiagnosis {
  /** 原位置（应为目录联接） */
  linkPath: string;
  /** 搬家后的目标目录 */
  targetPath: string;
  status: LinkStatus;
  /** 可直接展示给用户的中文说明 */
  detail: string;
  /** 日志里的搬家时间，取不到为 null */
  movedAt?: string | null;
}

// ============================================================
// 注册表残留（只扫卸载项；删除整键，先备份）
// ============================================================
/** 一条命中的注册表残留项 */
export interface RegistryResidue {
  /** 形如 HKEY_LOCAL_MACHINE\SOFTWARE\...\Uninstall\{GUID} */
  keyPath: string;
  displayName: string;
  version: string;
  publisher: string;
  /** 命中的工具库 id */
  toolId: string;
}

/** 注册表清理结果汇总 */
export interface RegistryCleanReport {
  removed: number;
  failed: number;
  /** 备份目录（其中按时间生成 .reg 文件） */
  backupDir: string;
  /** 每个键一行中文结果 */
  details: string[];
}

// ============================================================
// 规则与技能（只读体检）+ 扫描建议（离线规则引擎）
// ============================================================
/** 一条规则文件的本机真实状态 */
export interface RuleFileStatus {
  name: string;
  /** 展开后的绝对路径 */
  path: string;
  purpose: string;
  /** 未配置时的指导说明（去哪里创建） */
  guide: string;
  exists: boolean;
  isDir: boolean;
  sizeHuman: string;
  lastWrite: string | null;
}

/** 一条技能/规则推荐（仅展示与指引） */
export interface SkillTipView {
  name: string;
  purpose: string;
  howTo: string;
  link: string | null;
}

/** 一条官方文档链接（仅展示与跳转） */
export interface RelatedLinkView {
  name: string;
  url: string;
}

/** 常用 Skill 推荐条目（全局清单，随工具库远端覆盖层更新） */
export interface CommonSkillEntry {
  name: string;
  intro: string;
  /** "builtin"（本地包内置，target 为应用数据目录 skills/ 下的子目录名）或 "link"（外部下载地址） */
  kind: "builtin" | "link";
  target: string;
  /** 仅 builtin：本地目录是否已放入；link 为 null */
  exists: boolean | null;
  /** 仅 builtin：绝对路径（打开目录用）；link 为 null */
  absPath: string | null;
}

/** 按工具分组的规则与技能报告 */
export interface RuleToolReport {
  toolId: string;
  toolName: string;
  installed: boolean;
  ruleFiles: RuleFileStatus[];
  skillTips: SkillTipView[];
  relatedLinks: RelatedLinkView[];
}

/** 一条扫描建议；kind 用于配色与图标 */
export type SuggestionKind = "clean" | "confirm" | "move" | "caution" | "info";

export interface Suggestion {
  kind: SuggestionKind;
  text: string;
}

// 评估等级 → 界面文案 / 样式
export const RISK_META: Record<Assessment, { label: string; cls: string }> = {
  safe: { label: "可安全清理", cls: "safe" },
  "safe-but-check": { label: "建议确认", cls: "risk-confirm" },
  warning: { label: "需要留意", cls: "notice" },
  danger: { label: "请勿删除", cls: "danger" },
  unknown: { label: "待确认", cls: "unknown" },
};

// ============================================================
// 迁移中心：批量搬家
// ============================================================
/** 批量迁移的一项（提交给后端） */
export interface BatchItemInput {
  source: string;
  targetParent: string;
  name: string;
  toolId: string;
}

/** 批量迁移的单项状态（后端逐帧回传） */
export interface BatchItemState {
  name: string;
  source: string;
  /** 真实数据目录：执行前为预估落点，执行后为实际位置 */
  target: string;
  toolId: string;
  sizeBytes: number;
  sizeHuman: string;
  /** pending / running / done / failed / cancelled */
  status: string;
  percent: number;
  error: string;
}

/** 批量迁移进度（transfer-batch-progress 事件） */
export interface BatchProgress {
  index: number;
  total: number;
  /** inspect / move / link / done */
  phase: string;
  overallPercent: number;
  items: BatchItemState[];
}

/** 批量迁移结果（命令返回值） */
export interface BatchReport {
  items: BatchItemState[];
  done: number;
  failed: number;
  cancelled: boolean;
  freedBytes: number;
  freedHuman: string;
}
