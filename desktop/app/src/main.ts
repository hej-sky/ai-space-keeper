// AI SpaceKeeper · 界面逻辑
// 结构：状态 → 渲染（工具列表 / 树形表格 / 详情 / 统计）→ 交互
import {
  addCustomTool,
  cancelScan,
  checkUpdate,
  checkToolDbUpdate,
  applyToolDbUpdate,
  cleanItems,
  cleanRegistryResidue,
  diagnoseLinks,
  diskInventory,
  generateSuggestions,
  getAppVersion,
  getSettings,
  getTools,
  isTauri,
  listCommonSkills,
  listRuleFiles,
  openPath,
  openUrl,
  readLog,
  restoreLink,
  saveSettings,
  scanRegistryResidue,
  scanTools,
} from "./api";
import {
  buildGroups,
  checkState,
  collectCheckable,
  computeStats,
  formatSize,
  formatTime,
  isLocked,
  pruneToRelated,
  toggleNode,
  walk,
  type ToolGroup,
  type TreeNode,
} from "./tree";
import { DEFAULT_SETTINGS, RISK_META, type AppSettings, type CommonSkillEntry, type DiskInventory, type LinkDiagnosis, type LinkStatus, type LogEntry, type RegistryCleanReport, type RegistryResidue, type RuleToolReport, type ScanItem, type Suggestion, type ToolDbDiff, type ToolInfo } from "./types";
import { closeTransfer, initTransfer } from "./transfer";
import { initTransferCenter, openTransferCenter, type TcCandidate } from "./transfer-center";

// ============================================================
// 生产模式禁用右键菜单：WebView2 默认菜单含「重新加载 / 检查元素」等网页调试项，
// 正式版不应出现；dev 与浏览器预览保留以便调试
// ============================================================
if (!import.meta.env.DEV) {
  document.addEventListener("contextmenu", (e) => e.preventDefault());
}

// ============================================================
// 主题定义（与 design/index.html 的 8 套皮肤一一对应）
// ============================================================
interface ThemeDef {
  id: string;
  name: string;
  group: "standard" | "eye";
  bg: string;
}

// 两套体系：标准模式（鲜明高对比）/ 护眼模式（低饱和柔光）
const THEME_GROUPS: { id: ThemeDef["group"]; label: string }[] = [
  { id: "standard", label: "标准模式 · 鲜明高对比" },
  { id: "eye", label: "护眼模式 · 低饱和柔光" },
];

const THEMES: ThemeDef[] = [
  { id: "deep-blue-black", name: "星海", group: "standard", bg: "#0A0E1A" },
  { id: "obsidian-amber", name: "琥珀", group: "standard", bg: "#14100A" },
  { id: "aurora-cyan", name: "极光", group: "standard", bg: "#050F0D" },
  { id: "daylight-white", name: "晴空", group: "standard", bg: "#F0F2F5" },
  { id: "deep-classic", name: "墨夜", group: "eye", bg: "#18181E" },
  { id: "obsidian-classic", name: "暖檀", group: "eye", bg: "#121213" },
  { id: "aurora-classic", name: "苔青", group: "eye", bg: "#0F181B" },
  { id: "daylight-classic", name: "素白", group: "eye", bg: "#F5F6F8" },
];

// ============================================================
// 状态
// ============================================================
/** 行内展开面板类型 */
type PanelKind = "rules" | "skills" | "docs";

interface AppState {
  tools: ToolInfo[];
  items: ScanItem[];
  groups: ToolGroup[];
  checked: Set<string>;
  collapsed: Set<string>;
  selectedKey: string | null;
  detailOpen: boolean;
  onlyRelated: boolean;
  onlyCleanable: boolean;
  showUninstalled: boolean;
  toolFilter: string | null;
  scanning: boolean;
  scanAllMode: boolean;
  settings: AppSettings;
  logs: LogEntry[];
  nodeIndex: Map<string, TreeNode>;
  lastScanAt: number | null;
  /** 规则与技能对话框的当前页签 */
  rulesTab: PanelKind;
  /** 规则与技能对话框当前聚焦的工具（一对一：菜单在哪个工具上打开就显示哪个） */
  rulesToolId: string | null;
  /** 规则/技能/文档报告缓存；首次打开对话框时加载，失败保持 null 可重试 */
  ruleReports: RuleToolReport[] | null;
  /** 主内容区视图：扫描结果 / 常用 Skill 推荐 */
  view: "scan" | "skills";
  /** 常用 Skill 清单缓存；首次打开面板时加载 */
  commonSkills: CommonSkillEntry[] | null;
}

const state: AppState = {
  tools: [],
  items: [],
  groups: [],
  checked: new Set(),
  collapsed: new Set(),
  selectedKey: null,
  detailOpen: false,
  onlyRelated: false,
  onlyCleanable: false,
  showUninstalled: false,
  toolFilter: null,
  scanning: false,
  scanAllMode: false,
  settings: { ...DEFAULT_SETTINGS },
  logs: [],
  nodeIndex: new Map(),
  lastScanAt: null,
  rulesTab: "rules",
  rulesToolId: null,
  ruleReports: null,
  /** 主内容区视图：扫描结果 / 常用 Skill 推荐 */
  view: "scan" as "scan" | "skills",
  commonSkills: null as CommonSkillEntry[] | null,
};

// 扫描代次：点击「停止」后让旧扫描的迟到回调失效
let scanSeq = 0;

// ============================================================
// DOM 引用
// ============================================================
function $<T extends HTMLElement>(id: string): T {
  const el = document.getElementById(id);
  if (!el) throw new Error(`缺少 DOM 节点 #${id}`);
  return el as T;
}

const el = {
  toolList: $<HTMLDivElement>("toolList"),
  installCount: $<HTMLSpanElement>("installCount"),
  btnShowUninstalled: $<HTMLButtonElement>("btnShowUninstalled"),
  btnAddTool: $<HTMLButtonElement>("btnAddTool"),
  statTools: $<HTMLElement>("statTools"),
  statReclaim: $<HTMLElement>("statReclaim"),
  statRisk: $<HTMLElement>("statRisk"),
  statLocked: $<HTMLElement>("statLocked"),
  statTime: $<HTMLSpanElement>("statTime"),
  btnScanAll: $<HTMLButtonElement>("btnScanAll"),
  btnStop: $<HTMLButtonElement>("btnStop"),
  btnOnlyCleanable: $<HTMLButtonElement>("btnOnlyCleanable"),
  btnCheckAll: $<HTMLButtonElement>("btnCheckAll"),
  btnExpandAll: $<HTMLButtonElement>("btnExpandAll"),
  btnOnlyRelated: $<HTMLButtonElement>("btnOnlyRelated"),
  btnLog: $<HTMLButtonElement>("btnLog"),
  btnClean: $<HTMLButtonElement>("btnClean"),
  btnTransfer: $<HTMLButtonElement>("btnTransfer"),
  btnTransferSelected: $<HTMLButtonElement>("btnTransferSelected"),
  treeBody: $<HTMLTableSectionElement>("treeBody"),
  tableWrap: $<HTMLDivElement>("tableWrap"),
  actionbar: $<HTMLDivElement>("actionbar"),
  btnCommonSkills: $<HTMLButtonElement>("btnCommonSkills"),
  skillsPanel: $<HTMLDivElement>("skillsPanel"),
  skillsList: $<HTMLDivElement>("skillsList"),
  skillsCount: $<HTMLElement>("skillsCount"),
  btnSkillsClose: $<HTMLButtonElement>("btnSkillsClose"),
  emptyState: $<HTMLDivElement>("emptyState"),
  detailBar: $<HTMLDivElement>("detailBar"),
  detailBarText: $<HTMLSpanElement>("detailBarText"),
  detailToggle: $<HTMLSpanElement>("detailToggle"),
  detailPanel: $<HTMLDivElement>("detailPanel"),
  statusText: $<HTMLDivElement>("statusText"),
  progress: $<HTMLDivElement>("progress"),
  mqCells: $<HTMLSpanElement>("mqCells"),
  progressText: $<HTMLSpanElement>("progressText"),
  settingsOverlay: $<HTMLDivElement>("settingsOverlay"),
  themeSelect: $<HTMLSelectElement>("themeSelect"),
  themeSwatches: $<HTMLDivElement>("themeSwatches"),
  optAutoScan: $<HTMLInputElement>("optAutoScan"),
  optSilentUpdate: $<HTMLInputElement>("optSilentUpdate"),
  optToolDbUpdate: $<HTMLInputElement>("optToolDbUpdate"),
  logOverlay: $<HTMLDivElement>("logOverlay"),
  updateOverlay: $<HTMLDivElement>("updateOverlay"),
  updateText: $<HTMLParagraphElement>("updateText"),
  updateNotes: $<HTMLParagraphElement>("updateNotes"),
  toolDbOverlay: $<HTMLDivElement>("toolDbOverlay"),
  toolDbSummary: $<HTMLParagraphElement>("toolDbSummary"),
  toolDbList: $<HTMLDivElement>("toolDbList"),
  logBody: $<HTMLDivElement>("logBody"),
  addOverlay: $<HTMLDivElement>("addOverlay"),
  addName: $<HTMLInputElement>("addName"),
  addPath: $<HTMLInputElement>("addPath"),
  diskOverlay: $<HTMLDivElement>("diskOverlay"),
  sysOverview: $<HTMLDivElement>("sysOverview"),
  tabDiskInfo: $<HTMLButtonElement>("tabDiskInfo"),
  tabDiskLinks: $<HTMLButtonElement>("tabDiskLinks"),
  tabDiskRegistry: $<HTMLButtonElement>("tabDiskRegistry"),
  panelDiskInfo: $<HTMLDivElement>("panelDiskInfo"),
  panelDiskLinks: $<HTMLDivElement>("panelDiskLinks"),
  panelDiskRegistry: $<HTMLDivElement>("panelDiskRegistry"),
  diskList: $<HTMLDivElement>("diskList"),
  linkList: $<HTMLDivElement>("linkList"),
  registryList: $<HTMLDivElement>("registryList"),
  registryResult: $<HTMLDivElement>("registryResult"),
  registryResultText: $<HTMLDivElement>("registryResultText"),
  btnOpenRegBackup: $<HTMLButtonElement>("btnOpenRegBackup"),
  btnScanRegistry: $<HTMLButtonElement>("btnScanRegistry"),
  btnCleanRegistry: $<HTMLButtonElement>("btnCleanRegistry"),
  btnRefreshDisk: $<HTMLButtonElement>("btnRefreshDisk"),
  toolMenu: $<HTMLDivElement>("toolMenu"),
  rulesOverlay: $<HTMLDivElement>("rulesOverlay"),
  rulesTabs: $<HTMLDivElement>("rulesTabs"),
  rulesList: $<HTMLDivElement>("rulesList"),
  rulesTitle: $<HTMLElement>("rulesTitle"),
  btnRefreshRules: $<HTMLButtonElement>("btnRefreshRules"),
  adviceBar: $<HTMLDivElement>("adviceBar"),
  adviceList: $<HTMLDivElement>("adviceList"),
  btnAdviceClose: $<HTMLButtonElement>("btnAdviceClose"),
  toast: $<HTMLDivElement>("toast"),
};

function esc(s: string): string {
  return s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c] as string);
}

let toastTimer = 0;
function toast(message: string): void {
  el.toast.textContent = message;
  el.toast.hidden = false;
  requestAnimationFrame(() => el.toast.classList.add("show"));
  window.clearTimeout(toastTimer);
  toastTimer = window.setTimeout(() => {
    el.toast.classList.remove("show");
    window.setTimeout(() => {
      el.toast.hidden = true;
    }, 220);
  }, 2400);
}

// ============================================================
// 检测更新
// ============================================================
let updateChecking = false;
let latestDownloadUrl: string | null = null;
/** 启动静默检测的节流窗口：24 小时内不重复请求 */
const UPDATE_CHECK_INTERVAL_MS = 24 * 60 * 60 * 1000;

/** 启动时是否需要静默检测（受设置开关与 24 小时节流控制） */
function shouldSilentCheck(settings: AppSettings): boolean {
  if (!settings.checkUpdateOnStart) return false;
  const raw = settings.lastUpdateCheck;
  if (!raw) return true;
  const last = Date.parse(raw.replace(" ", "T"));
  if (Number.isNaN(last)) return true;
  return Date.now() - last >= UPDATE_CHECK_INTERVAL_MS;
}

/**
 * 检测更新。
 * silent=true（启动时）：只有「发现新版本」才弹窗，无更新/失败都静默；
 * silent=false（手动点击）：三种结果都必须有明确反馈。
 */
async function runUpdateCheck(silent: boolean): Promise<void> {
  if (updateChecking) return;
  updateChecking = true;
  const btn = $("btnCheckUpdate") as HTMLButtonElement;
  btn.disabled = true;
  try {
    const r = await checkUpdate();
    state.settings.lastUpdateCheck = r.checkedAt;
    if (r.status === "available" && r.latestVersion) {
      const alreadySeen = silent && state.settings.lastSeenVersion === r.latestVersion;
      if (!alreadySeen) {
        latestDownloadUrl = r.downloadUrl ?? r.homepage ?? null;
        el.updateText.textContent = `发现新版本 v${r.latestVersion}（当前 v${r.currentVersion}）`;
        el.updateNotes.textContent = r.notes ?? "";
        el.updateOverlay.hidden = false;
        state.settings.lastSeenVersion = r.latestVersion;
      }
    } else if (r.status === "error") {
      if (!silent) toast(r.message ?? "检测更新失败");
    } else if (!silent) {
      toast(`已是最新版本 v${r.currentVersion}`);
    }
    void saveSettings(state.settings);
  } catch (e) {
    if (!silent) toast(`检测更新失败：${e instanceof Error ? e.message : String(e)}`);
  } finally {
    updateChecking = false;
    btn.disabled = false;
  }
}

// ============================================================
// 工具库更新（远端 tools.json：新增/移除/变更 由用户确认后应用）
// ============================================================
let toolDbChecking = false;

function formatToolDbDiff(d: ToolDbDiff): string {
  const parts: string[] = [];
  if (d.added.length) parts.push(`新增 ${d.added.length} 款`);
  if (d.changed.length) parts.push(`更新 ${d.changed.length} 款`);
  if (d.removed.length) parts.push(`移除 ${d.removed.length} 款`);
  return parts.join("、") || "无变化";
}

/** 列出变更明细并等待用户确认（silent 场景同样走此对话框） */
function showToolDbDialog(d: ToolDbDiff): void {
  el.toolDbSummary.textContent = `远端工具库共 ${d.remoteTotal} 款：${formatToolDbDiff(d)}。`;
  const rows: string[] = [];
  const group = (title: string, items: string[]) => {
    if (!items.length) return;
    rows.push(`<div class="swhint"><b>${title}</b></div>`);
    for (const s of items) rows.push(`<div>· ${esc(s)}</div>`);
  };
  group("新增", d.added);
  group("定义有变更", d.changed);
  group("移除", d.removed);
  el.toolDbList.innerHTML = rows.join("");
  el.toolDbOverlay.hidden = false;
}

async function applyToolDb(): Promise<void> {
  try {
    const total = await applyToolDbUpdate();
    el.toolDbOverlay.hidden = true;
    toast(`工具库已更新（共 ${total} 款），工具列表已刷新`);
    state.tools = await getTools();
    renderAll();
  } catch (e) {
    toast(`应用工具库更新失败：${e instanceof Error ? e.message : String(e)}`);
  }
}

/**
 * 检查工具库更新。
 * silent=true（启动）：只有「有变化」才弹确认对话框，无更新/失败都静默；
 * silent=false（手动点击）：三种结果都必须有明确反馈。
 */
async function runToolDbCheck(silent: boolean): Promise<void> {
  if (toolDbChecking) return;
  toolDbChecking = true;
  const btn = $("btnToolDbUpdate") as HTMLButtonElement;
  btn.disabled = true;
  try {
    const d = await checkToolDbUpdate();
    state.settings.lastToolDbCheck = d.checkedAt;
    if (d.status === "available") {
      showToolDbDialog(d);
    } else if (d.status === "error") {
      if (!silent) toast(d.message ?? "检查工具库更新失败");
    } else if (!silent) {
      toast(`工具库已是最新（共 ${d.remoteTotal} 款工具）`);
    }
    void saveSettings(state.settings);
  } catch (e) {
    if (!silent) toast(`检查工具库更新失败：${e instanceof Error ? e.message : String(e)}`);
  } finally {
    toolDbChecking = false;
    btn.disabled = false;
  }
}

/** 启动时是否需要静默检查工具库（受开关与 24 小时节流控制） */
function shouldToolDbCheck(settings: AppSettings): boolean {
  if (settings.checkToolDbOnStart === false) return false;
  const raw = settings.lastToolDbCheck;
  if (!raw) return true;
  const last = Date.parse(raw.replace(" ", "T"));
  if (Number.isNaN(last)) return true;
  return Date.now() - last >= UPDATE_CHECK_INTERVAL_MS;
}

/** 关于对话框：版本号取自 tauri.conf.json，不在 HTML 里写死 */
async function showAbout(): Promise<void> {
  $("aboutOverlay").hidden = false;
  const ver = await getAppVersion();
  if (ver) $("aboutVer").textContent = `版本 v${ver}（桌面版）`;
}

// ============================================================
// 主题
// ============================================================
function applyTheme(id: string): void {
  const theme = THEMES.find((t) => t.id === id) ?? THEMES[0];
  document.documentElement.dataset.theme = theme.id;
  el.themeSelect.value = theme.id;
  for (const sw of Array.from(el.themeSwatches.children)) {
    sw.classList.toggle("on", (sw as HTMLElement).dataset.themeId === theme.id);
  }
}

function buildThemeControls(): void {
  el.themeSelect.innerHTML = THEME_GROUPS.map((g) => {
    const options = THEMES.filter((t) => t.group === g.id)
      .map(
        (t) =>
          `<option value="${t.id}">${esc(t.name)}${t.id === "deep-blue-black" ? "（默认）" : ""}</option>`,
      )
      .join("");
    return `<optgroup label="${esc(g.label)}">${options}</optgroup>`;
  }).join("");

  el.themeSwatches.innerHTML = THEME_GROUPS.map((g) =>
    THEMES.filter((t) => t.group === g.id)
      .map(
        (t) =>
          `<span class="sw" data-theme-id="${t.id}" style="background:${t.bg}" title="${
            g.id === "standard" ? "标准" : "护眼"
          } · ${esc(t.name)}"></span>`,
      )
      .join(""),
  ).join(`<span class="sw-sep"></span>`);

  el.themeSwatches.addEventListener("click", (e) => {
    const sw = (e.target as HTMLElement).closest<HTMLElement>(".sw");
    if (!sw?.dataset.themeId) return;
    void updateTheme(sw.dataset.themeId);
  });

  el.themeSelect.addEventListener("change", () => void updateTheme(el.themeSelect.value));
}

async function updateTheme(id: string): Promise<void> {
  applyTheme(id);
  state.settings.theme = id;
  await saveSettings(state.settings);
}

// ============================================================
// 工具列表
// ============================================================
function toolSize(toolId: string): number | null {
  const group = state.groups.find((g) => g.toolId === toolId);
  if (!group) return null;
  return group.root.item.sizeBytes;
}

function renderToolList(): void {
  const installed = state.tools.filter((t) => t.installed).length;
  el.installCount.textContent = `已安装 ${installed} / ${state.tools.length}`;

  const rows = state.tools.filter((t) => state.showUninstalled || t.installed || toolSize(t.id) !== null);
  if (rows.length === 0) {
    el.toolList.innerHTML = `<div class="side-empty">未发现已安装的 AI 工具</div>`;
    return;
  }

  el.toolList.innerHTML = rows
    .map((t) => {
      const size = toolSize(t.id);
      const cls = ["tool-row"];
      if (t.installed) cls.push("installed");
      else cls.push("uninstalled");
      if (state.toolFilter === t.id) cls.push("selected");
      // 扫描中整行锁死：不显示操作按钮、不可点击（避免误触其它工具或切换筛选打断扫描）
      if (state.scanning) cls.push("busy");
      const tag = size !== null ? formatSize(size) : t.installed ? "已安装" : "未安装";
      const row = `<div class="${cls.join(" ")}" data-tool-id="${esc(t.id)}" role="option" aria-selected="${
        state.toolFilter === t.id
      }" title="${esc(t.name)}">
        <span class="dot"></span>
        <span class="nm">${esc(t.name)}</span>
        <span class="tag2">${esc(tag)}</span>
        <span class="acts">
          <button data-tool-menu="${esc(t.id)}" type="button" ${state.scanning ? "disabled" : ""} title="工具菜单：扫描 / 转移 / 规则 / 技能 / 文档">☰ 操作</button>
        </span>
      </div>`;
      return row;
    })
    .join("");
}

/** 工具菜单定义；needInstall 的项对未安装工具置灰 */
const TOOL_MENU_ITEMS: { key: string; label: string; needInstall: boolean }[] = [
  { key: "scan", label: "🔍 扫描", needInstall: true },
  { key: "move", label: "⇄ 转移", needInstall: true },
  { key: "rules", label: "📐 规则", needInstall: false },
  { key: "skills", label: "🧩 技能", needInstall: false },
  { key: "docs", label: "📄 文档", needInstall: false },
];

/** 在按钮附近弹出（或收起）该工具的五项菜单 */
function toggleToolMenu(btn: HTMLButtonElement): void {
  const toolId = btn.dataset.toolMenu ?? "";
  if (!el.toolMenu.hidden && el.toolMenu.dataset.tool === toolId) {
    el.toolMenu.hidden = true;
    return;
  }
  const tool = state.tools.find((t) => t.id === toolId);
  if (!tool) return;
  el.toolMenu.innerHTML = TOOL_MENU_ITEMS.map((it) => {
    const disabled = it.needInstall && (!tool.installed || state.scanning);
    const title = disabled ? (!tool.installed ? "请先安装该工具" : "扫描进行中") : "";
    return `<button type="button" data-menu-action="${it.key}" data-menu-tool="${esc(toolId)}" ${
      disabled ? "disabled" : ""
    } title="${esc(title)}">${it.label}</button>`;
  }).join("");
  el.toolMenu.dataset.tool = toolId;
  const rect = btn.getBoundingClientRect();
  const menuW = 132;
  const menuH = 190;
  el.toolMenu.style.left = `${Math.max(8, Math.min(rect.left, window.innerWidth - menuW - 8))}px`;
  el.toolMenu.style.top = `${Math.max(8, Math.min(rect.bottom + 4, window.innerHeight - menuH))}px`;
  el.toolMenu.hidden = false;
}

/** 菜单动作分发：扫描/转移直达原功能，其余打开规则与技能对话框的对应页签 */
async function handleMenuAction(toolId: string, action: string): Promise<void> {
  if (action === "scan") {
    void scanOneTool(toolId);
    return;
  }
  if (action === "move") {
    // 统一走迁移中心：候选限定为该工具，默认全选，用户可在选择页增减
    const all = collectTransferCandidates();
    const cands = all.filter((c) => c.toolId === toolId);
    if (cands.length === 0) {
      toast("先扫描该工具，再从这里发起迁移");
      return;
    }
    const toolName = cands[0]?.toolName || toolId;
    openTransferCenter(cands, cands.map((c) => c.source), {
      filterLabel: toolName,
      allCandidates: all,
    });
    return;
  }
  void openRulesDialog(toolId, action as PanelKind);
}

/** 首次打开对话框时加载规则/技能/文档报告（带缓存；「刷新」清缓存重查） */
let ruleReportsLoading = false;
async function ensureRuleReports(): Promise<void> {
  if (state.ruleReports || ruleReportsLoading) return;
  ruleReportsLoading = true;
  try {
    state.ruleReports = await listRuleFiles();
  } catch (err) {
    toast(`规则数据加载失败：${errText(err)}`);
  } finally {
    ruleReportsLoading = false;
    if (!el.rulesOverlay.hidden) renderRulesList();
  }
}

/** 页签切换：只更新高亮与列表，不重新拉数据 */
function setRulesTab(kind: PanelKind): void {
  state.rulesTab = kind;
  for (const b of el.rulesTabs.querySelectorAll("button")) {
    b.classList.toggle("active", (b as HTMLElement).dataset.rulesTab === kind);
  }
}

async function openRulesDialog(toolId: string, kind: PanelKind): Promise<void> {
  state.rulesToolId = toolId;
  state.rulesTab = kind;
  const tool = state.tools.find((t) => t.id === toolId);
  el.rulesTitle.textContent = tool ? `规则与技能 · ${tool.name}` : "规则与技能";
  el.rulesOverlay.hidden = false;
  setRulesTab(kind);
  renderRulesList();
  await ensureRuleReports();
}

function renderRulesList(): void {
  const reports = state.ruleReports;
  if (!reports) {
    el.rulesList.innerHTML = diskHint("正在加载…");
    return;
  }
  const kind = state.rulesTab;
  const report = reports.find((r) => r.toolId === state.rulesToolId) ?? null;
  const pick = (r: RuleToolReport) =>
    kind === "rules" ? r.ruleFiles : kind === "skills" ? r.skillTips : r.relatedLinks;
  if (!report || pick(report).length === 0) {
    el.rulesList.innerHTML = diskHint(
      report
        ? "该工具本页暂无数据，可通过设置里的「检查工具库更新」获取最新数据"
        : "该工具暂未收录数据，可通过设置里的「检查工具库更新」获取",
    );
    return;
  }
  const countText =
    kind === "rules"
      ? `规则文件 ${report.ruleFiles.length} 条`
      : kind === "skills"
        ? `推荐 ${report.skillTips.length} 条`
        : `${report.relatedLinks.length} 条链接`;
  let body = "";
  if (kind === "rules") {
    const rows = report.ruleFiles
      .map((f) => {
        const badge = f.exists
          ? `<span class="risk safe">已配置</span>`
          : `<span class="risk risk-confirm">未配置</span>`;
        const note = f.exists ? f.purpose : f.guide || f.purpose;
        const act = f.exists
          ? `<button class="mbtn" type="button" data-open-rule="${esc(f.path)}">📂 打开</button>`
          : "";
        return `<div class="rules-row">
          <div class="rules-info"><b>${esc(f.name)}</b><div class="rules-path mono">${esc(f.path)}</div><div class="rules-note">${esc(note)}</div></div>
          <div class="rules-meta">${badge}<span class="rules-size mono${f.exists ? "" : " dim"}">${f.exists ? esc(f.sizeHuman) : "—"}</span><span class="rules-time dim">${f.exists && f.lastWrite ? esc(f.lastWrite) : "—"}</span><span class="rules-act">${act}</span></div>
        </div>`;
      })
      .join("");
    body = `<div class="rules-rows">${rows}</div>`;
  } else if (kind === "skills") {
    const tips = report.skillTips
      .map(
        (s) => `<div class="skill-tip">
          <b>${esc(s.name)}</b><span class="dim">${esc(s.purpose)}</span>
          <div class="skill-how">${esc(s.howTo)}</div>
          ${s.link ? `<a href="${esc(s.link)}" data-open-skill="${esc(s.link)}">官方文档 ↗</a>` : ""}
        </div>`,
      )
      .join("");
    body = `<div class="skill-tips">${tips}</div>`;
  } else {
    const docs = report.relatedLinks
      .map(
        (l) => `<div class="doc-row">
          <div class="doc-info"><b>${esc(l.name)}</b><div class="doc-url dim">${esc(l.url)}</div></div>
          <button class="mbtn" type="button" data-open-url="${esc(l.url)}">↗ 跳转</button>
        </div>`,
      )
      .join("");
    body = `<div class="doc-rows">${docs}</div>`;
  }
  el.rulesList.innerHTML = `<div class="rules-card">
    <div class="rules-card-head"><b>${esc(report.toolName)}</b><span class="dim">${countText}</span></div>
    ${body}
  </div>`;
}

// ============================================================
// 树形表格
// ============================================================
function visibleGroups(): ToolGroup[] {
  let groups = state.groups;
  if (state.toolFilter) groups = groups.filter((g) => g.toolId === state.toolFilter);
  if (state.onlyRelated) {
    groups = groups
      .map((g) => ({ ...g, root: { ...g.root, children: pruneToRelated(g.root.children) } }))
      .filter((g) => g.root.children.length > 0);
  }
  return groups;
}

/** 状态栏扫描进度：5 格跑马灯——2 格宽亮窗循环流动，进度由文字表达 */
function updateProgress(done: number, total: number): void {
  let cells = "";
  for (let i = 0; i < 5; i++) {
    cells += `<i style="animation-delay:${(i * 0.3).toFixed(2)}s"></i>`;
  }
  el.mqCells.innerHTML = cells;
  el.progressText.textContent = `扫描中 ${done}/${total}`;
}

function riskBadge(item: ScanItem): string {
  const meta = RISK_META[item.assessment] ?? RISK_META.unknown;
  return `<span class="risk ${meta.cls}">${meta.label}</span>`;
}

function rowHtml(node: TreeNode): string {
  const { item } = node;
  const collapsed = state.collapsed.has(node.key);
  const hasChildren = node.children.length > 0;
  const tw = hasChildren
    ? `<span class="tw${collapsed ? " collapsed" : ""}" data-tw="${esc(node.key)}"></span>`
    : `<span class="tw leaf"></span>`;
  const indent = node.depth > 0 ? `<span class="ind" style="width:${(node.depth - 1) * 16 + 6}px"></span>` : "";
  const sub = node.isTool ? `<span class="node-sub">${node.children.length} 项</span>` : "";
  const cls = [
    state.selectedKey === node.key ? "selected" : "",
    isLocked(item) ? "locked" : "",
    node.isTool ? "root-row" : "",
  ]
    .filter(Boolean)
    .join(" ");

  let html = `<tr data-key="${esc(node.key)}" class="${cls}">
    <td class="col-check"><input class="ck" type="checkbox" data-check="${esc(node.key)}" aria-label="选择 ${esc(
      item.name,
    )}" /></td>
    <td class="name" title="${esc(item.path || item.name)}"><span class="node-name">${indent}${tw}<span class="ico"></span><span class="node-label${
      node.isTool ? " root" : ""
    }">${esc(item.name)}</span>${sub}</span></td>
    <td class="num">${esc(item.sizeHuman)}</td>
    <td class="time">${esc(formatTime(item))}</td>
    <td>${riskBadge(item)}</td>
  </tr>`;

  if (hasChildren && !collapsed) {
    for (const child of node.children) {
      html += rowHtml(child);
    }
  }
  return html;
}

function renderTable(): void {
  state.nodeIndex.clear();
  const groups = visibleGroups();
  for (const g of groups) {
    walk(g.root, (n) => state.nodeIndex.set(n.key, n));
  }

  el.treeBody.innerHTML = groups.map((g) => rowHtml(g.root)).join("");

  if (groups.length === 0) {
    el.emptyState.hidden = false;
    const h3 = el.emptyState.querySelector("h3");
    const p = el.emptyState.querySelector("p");
    if (state.items.length === 0) {
      if (h3) h3.textContent = "还没有扫描结果";
      if (p) p.textContent = "点击「扫描全部」或左侧某个工具的「扫描」，查看缓存、日志、历史与会话占用的空间。";
    } else {
      if (h3) h3.textContent = "当前筛选下没有结果";
      if (p) p.textContent = "试试关闭「只看关联」或切换左侧工具，查看全部扫描结果。";
    }
  } else {
    el.emptyState.hidden = true;
  }

  syncCheckboxes();
  updateStats();
  updateDetail();
  updateActionState();
}

function syncCheckboxes(): void {
  for (const input of Array.from(el.treeBody.querySelectorAll<HTMLInputElement>("input.ck"))) {
    const node = state.nodeIndex.get(input.dataset.check ?? "");
    if (!node) continue;
    const checkable = collectCheckable(node).length > 0;
    const st = checkState(node, state.checked);
    input.disabled = !checkable;
    input.checked = st === "on";
    input.indeterminate = st === "partial";
    input.closest("tr")?.classList.toggle("locked", isLocked(node.item));
  }
}

// ============================================================
// 迁移中心：从扫描结果里挑出可搬家的目录
// ============================================================
/** 体积阈值（≥ 50 MB 的目录才值得搬到其他盘） */
const TRANSFER_MIN_BYTES = 50 * 1024 * 1024;

/** 收集可作为搬移目标的目录（目录节点、非危险项、体积达到阈值） */
function collectTransferCandidates(): TcCandidate[] {
  const out: TcCandidate[] = [];
  const visit = (n: TreeNode, toolName: string): void => {
    const it = n.item;
    if (
      it.type === "DIR" &&
      it.path &&
      it.assessment !== "danger" &&
      it.sizeBytes >= TRANSFER_MIN_BYTES
    ) {
      // 副标题优先用关联项目/说明（哈希目录名本身看不出是什么项目）
      const note = it.relatedTo || it.description || it.path;
      out.push({
        source: it.path,
        name: `${it.name} · ${toolName}`,
        note,
        sizeBytes: it.sizeBytes,
        sizeHuman: it.sizeHuman,
        toolId: it.toolId,
        toolName,
      });
    }
    for (const c of n.children) visit(c, toolName);
  };
  for (const g of state.groups) {
    for (const c of g.root.children) visit(c, g.toolName);
  }
  return out;
}

// ============================================================
// 统计 / 状态栏
// ============================================================
function updateStats(): void {
  const stats = computeStats(state.groups, state.checked);
  el.statTools.textContent = String(stats.scannedTools);
  el.statReclaim.textContent = stats.reclaimHuman;
  el.statRisk.textContent = String(stats.riskCount);
  el.statLocked.textContent = String(stats.lockedCount);
  const total = formatSize(state.groups.reduce((acc, g) => acc + g.root.item.sizeBytes, 0));
  el.statTime.textContent = state.lastScanAt
    ? `总计 ${total} · ${new Date(state.lastScanAt).toLocaleTimeString("zh-CN", { hour: "2-digit", minute: "2-digit" })}`
    : "";
  el.btnClean.disabled = state.scanning || state.checked.size === 0;
  el.btnClean.textContent = stats.checkedCount > 0 ? `🗑 清理选中（${stats.checkedCount}）` : "🗑 清理选中";
  const movable = collectTransferCandidates().filter((c) => state.checked.has(c.source));
  el.btnTransferSelected.disabled = state.scanning || movable.length === 0;
  el.btnTransferSelected.textContent =
    movable.length > 0 ? `⇄ 迁移选中（${movable.length}）` : "⇄ 迁移选中";
}

function updateActionState(): void {
  el.btnScanAll.disabled = state.scanning;
  el.btnStop.disabled = !state.scanning;
  el.btnOnlyCleanable.classList.toggle("on", state.onlyCleanable);
  el.btnOnlyRelated.classList.toggle("on", state.onlyRelated);
  const expandedAll = state.collapsed.size === 0;
  el.btnExpandAll.classList.remove("on");
  el.btnExpandAll.textContent = expandedAll ? "⬆ 收起全部" : "⬇ 展开全部";
  el.btnShowUninstalled.classList.toggle("on", state.showUninstalled);
  el.btnShowUninstalled.setAttribute("aria-pressed", String(state.showUninstalled));
  renderToolList();   // 扫描开始/结束时同步左侧列表的禁用态
}

function setStatus(text: string): void {
  el.statusText.textContent = text;
}

// ============================================================
// 详情
// ============================================================
function selectedNode(): TreeNode | null {
  if (!state.selectedKey) return null;
  return state.nodeIndex.get(state.selectedKey) ?? null;
}

function updateDetail(): void {
  const node = selectedNode();
  if (!node) {
    el.detailBar.hidden = true;
    el.detailPanel.hidden = true;
    return;
  }
  const item = node.item;
  const meta = RISK_META[item.assessment] ?? RISK_META.unknown;
  el.detailBar.hidden = false;
  el.detailBar.querySelector<HTMLElement>(".dot")?.style.setProperty(
    "background",
    item.assessment === "danger"
      ? "var(--risk-danger)"
      : item.assessment === "warning"
        ? "var(--risk-notice)"
        : item.assessment === "safe-but-check"
          ? "var(--risk-confirm)"
          : "var(--risk-safe)",
  );
  el.detailBarText.innerHTML = `<b>${esc(item.name)}</b> · ${meta.label} · <span class="mono">${esc(
    item.sizeHuman,
  )}</span>${
    item.relatedTo
      ? ` · ${esc(item.relatedTo)}<span class="hint" title="从工具自身的元数据（workspace.json、entries.json、会话文件等）反查得出：这条数据属于哪个项目、哪个原文件或哪个会话。">?</span>`
      : ""
  }`;
  el.detailToggle.textContent = state.detailOpen ? "单击收起 ▴" : "双击展开详情 ▾";

  el.detailPanel.hidden = !state.detailOpen;
  if (!state.detailOpen) return;

  const list = (node.children.length > 0 ? node.children : node.parent?.children ?? [])
    .slice()
    .sort((a, b) => b.item.sizeBytes - a.item.sizeBytes)
    .slice(0, 6);
  const usingSiblings = node.children.length === 0 && list.length > 1;
  const max = list.length > 0 ? Math.max(...list.map((c) => c.item.sizeBytes), 1) : 1;
  const bars = list.length
    ? list
        .map(
          (c) => `<div class="r"><span title="${esc(c.item.name)}">${esc(c.item.name)}</span>
        <div class="track"><div class="fill" style="width:${Math.max(2, (c.item.sizeBytes / max) * 100)}%"></div></div>
        <em>${esc(c.item.sizeHuman)}</em></div>`,
        )
        .join("")
    : `<div class="hint">该条目没有可展开的子项</div>`;

  const ops = node.isTool
    ? `<button class="mbtn primary" data-op="scan-tool" data-tool-id="${esc(item.toolId)}">🔍 扫描此工具</button>`
    : `<button class="mbtn danger" data-op="clean-one" ${isLocked(item) ? "disabled" : ""}>🗑 清理此项</button>
       <button class="mbtn" data-op="open" ${item.path ? "" : "disabled"}>📂 打开所在目录</button>
       <button class="mbtn" data-op="move" disabled title="目录联接转移将在下一阶段开放">⇄ 转移目录</button>`;

  const detail = item.description ?? item.reason;
  el.detailPanel.innerHTML = `
    <div class="col">
      <h4>深度分析</h4>
      <div class="dpath">${esc(item.path || "（工具汇总）")}</div>
      <p>${esc(detail)}</p>
      <div class="meta">
        <span>评估 <b>${meta.label}</b></span>
        <span>置信度 <b>${esc(item.confidence)}</b></span>
        <span>体积 <b>${esc(item.sizeHuman)}</b></span>
        <span>修改 <b>${esc(formatTime(item))}</b></span>
      </div>
      <div class="ops">${ops}</div>
    </div>
    <div class="col">
      <h4>${usingSiblings ? "同级构成" : "体积构成"}</h4>
      <div class="vbar">${bars}</div>
      <div class="tip">清理建议：${esc(item.suggestion || "先确认用途，再决定是否清理。")}<br />移入回收站可随时还原；已建立链接的路径会自动跳过。</div>
    </div>`;
}

// ============================================================
// 扫描
// ============================================================
function mergeItems(items: ScanItem[]): void {
  const incoming = new Set(items.map((i) => i.toolId));
  state.items = state.items.filter((i) => !incoming.has(i.toolId)).concat(items);
  state.groups = buildGroups(state.tools, state.items);
}

/** 首次扫描完成后自动勾选「可安全清理」项，让"可释放"统计有实际意义 */
function autoSelectSafe(): void {
  if (state.checked.size > 0) return;
  for (const group of state.groups) {
    walk(group.root, (node) => {
      if (!node.isTool && node.item.assessment === "safe" && node.item.path) {
        state.checked.add(node.key);
      }
    });
  }
}

async function runScan(toolIds: string[], allMode: boolean): Promise<void> {
  if (state.scanning || toolIds.length === 0) return;
  const token = ++scanSeq;
  state.scanning = true;
  state.scanAllMode = allMode;
  el.progress.hidden = false;
  updateProgress(0, toolIds.length);
  setStatus(allMode ? "正在扫描全部已安装工具…" : "正在扫描所选工具…");
  updateActionState();
  updateStats();

  const started = performance.now();
  try {
    const items = await scanTools(toolIds, {
      onProgress: (p) => {
        if (token !== scanSeq) return;
        updateProgress(p.done, p.total);
        setStatus(`正在扫描：${p.toolName}`);
      },
      onToolDone: (_toolId, toolItems) => {
        if (token !== scanSeq) return;
        mergeItems(toolItems);
        renderAll();
      },
    });
    if (token !== scanSeq) return;
    mergeItems(items);
    autoSelectSafe();
    state.lastScanAt = Date.now();
    const secs = ((performance.now() - started) / 1000).toFixed(1);
    setStatus(`扫描完成 · ${state.items.length} 条记录 · 耗时 ${secs}s`);
    toast(`扫描完成：${state.items.length} 条记录`);
    void loadSuggestions();
    renderAll();
  } catch (err) {
    if (token === scanSeq) {
      setStatus("扫描失败");
      toast(`扫描失败：${String(err)}`);
    }
  } finally {
    if (token === scanSeq) {
      state.scanning = false;
      el.progress.hidden = true;
      updateActionState();
      updateStats();
    }
  }
}

function scanAllTools(): void {
  const ids = state.tools.filter((t) => t.installed || toolSize(t.id) !== null).map((t) => t.id);
  if (state.view !== "scan") {
    state.view = "scan";
    renderView();
  }
  void runScan(ids, true);
}

async function scanOneTool(toolId: string): Promise<void> {
  if (state.scanning) {
    toast("正在扫描，请稍候");
    return;
  }
  if (state.view !== "scan") {
    state.view = "scan";
    renderView();
  }
  const tool = state.tools.find((t) => t.id === toolId);
  const token = ++scanSeq;
  state.scanning = true;
  state.scanAllMode = false;
  el.progress.hidden = false;
  updateProgress(0, 1);
  setStatus(`正在扫描：${tool?.name ?? toolId}`);
  updateActionState();
  try {
    const items = await scanTools([toolId], {
      onProgress: (p) => {
        if (token !== scanSeq) return;
        updateProgress(p.done, p.total);
      },
      onToolDone: (_id, list) => {
        if (token !== scanSeq) return;
        mergeItems(list);
        renderAll();
      },
    });
    if (token !== scanSeq) return;
    mergeItems(items);
    autoSelectSafe();
    state.lastScanAt = Date.now();
    setStatus(`扫描完成：${tool?.name ?? toolId} · ${items.length} 条记录`);
    toast(`${tool?.name ?? toolId}：${items.length} 条记录`);
    void loadSuggestions();
    renderAll();
  } catch (err) {
    if (token === scanSeq) {
      setStatus("扫描失败");
      toast(`扫描失败：${String(err)}`);
    }
  } finally {
    if (token === scanSeq) {
      state.scanning = false;
      el.progress.hidden = true;
      updateActionState();
      updateStats();
    }
  }
}

// ============================================================
// 扫描建议条（离线规则引擎，随扫描完成刷新）
// ============================================================
function renderSuggestions(list: Suggestion[]): void {
  if (list.length === 0) {
    el.adviceBar.hidden = true;
    return;
  }
  el.adviceList.innerHTML = list
    .map((s) => `<div class="advice-line"><i class="advice-dot ${esc(s.kind)}"></i><span>${esc(s.text)}</span></div>`)
    .join("");
  el.adviceBar.hidden = false;
}

async function loadSuggestions(): Promise<void> {
  try {
    renderSuggestions(await generateSuggestions(state.items));
  } catch {
    // 建议是增值信息，失败不影响主流程
    el.adviceBar.hidden = true;
  }
}

// ============================================================
// 清理 / 打开目录
// ============================================================
async function cleanPaths(paths: string[]): Promise<void> {
  if (paths.length === 0) return;
  const ok = window.confirm(`确认清理 ${paths.length} 个条目？\n\n默认移入回收站，可随时还原。`);
  if (!ok) return;
  setStatus("正在清理…");
  try {
    const res = await cleanItems(paths);
    // 父目录被清理时，其子项记录一并移除
    const removed = paths.map((p) => p.toLowerCase());
    state.items = state.items.filter((i) => {
      const target = i.path.toLowerCase();
      return !removed.some((p) => target === p || target.startsWith(`${p}\\`) || target.startsWith(`${p}/`));
    });
    state.checked = new Set();
    state.groups = buildGroups(state.tools, state.items);
    state.lastScanAt = Date.now();
    setStatus(`清理完成：${res.cleaned} 项，释放 ${res.freedHuman}`);
    toast(`已清理 ${res.cleaned} 项，释放 ${res.freedHuman}`);
    if (res.failed > 0) toast(`${res.failed} 项清理失败，请查看操作记录`);
    renderAll();
  } catch (err) {
    setStatus("清理失败");
    toast(`清理失败：${String(err)}`);
  }
}

async function cleanChecked(): Promise<void> {
  // 只取最上层被完整勾选的节点，避免父子路径重复清理
  const paths: string[] = [];
  const visit = (node: TreeNode) => {
    if (!node.isTool) {
      if (isLocked(node.item)) return;
      if (node.item.path && state.checked.has(node.key) && checkState(node, state.checked) === "on") {
        paths.push(node.item.path);
        return;
      }
    }
    for (const child of node.children) visit(child);
  };
  for (const group of state.groups) visit(group.root);
  await cleanPaths(paths);
}

// ============================================================
// 事件绑定
// ============================================================
function bindEvents(): void {
  // 工具列表（☰ 操作菜单；菜单项打开对话框或直达原功能）
  el.toolList.addEventListener("click", (e) => {
    if (state.scanning) return;   // 扫描中锁定左侧列表（按钮已 disabled，这里兜底）
    const menuBtn = (e.target as HTMLElement).closest<HTMLButtonElement>("[data-tool-menu]");
    if (menuBtn?.dataset.toolMenu) {
      toggleToolMenu(menuBtn);
      return;
    }
    const row = (e.target as HTMLElement).closest<HTMLElement>("[data-tool-id]");
    if (!row?.dataset.toolId) return;
    state.toolFilter = state.toolFilter === row.dataset.toolId ? null : row.dataset.toolId;
    renderAll();
  });

  // ☰ 菜单项点击
  el.toolMenu.addEventListener("click", (e) => {
    const item = (e.target as HTMLElement).closest<HTMLElement>("[data-menu-action]");
    if (!item?.dataset.menuAction) return;
    el.toolMenu.hidden = true;
    void handleMenuAction(item.dataset.menuTool ?? "", item.dataset.menuAction);
  });

  // 点击菜单以外区域收起菜单
  document.addEventListener("click", (e) => {
    const t = e.target as HTMLElement;
    if (!el.toolMenu.hidden && !t.closest("#toolMenu") && !t.closest("[data-tool-menu]")) {
      el.toolMenu.hidden = true;
    }
  });

  // 规则与技能对话框（三页签只读体检）
  for (const id of ["btnCloseRules", "btnRulesDone"]) {
    $(id).addEventListener("click", () => {
      el.rulesOverlay.hidden = true;
    });
  }
  el.rulesOverlay.addEventListener("click", (e) => {
    if (e.target === el.rulesOverlay) el.rulesOverlay.hidden = true;
  });
  el.rulesTabs.addEventListener("click", (e) => {
    const tab = (e.target as HTMLElement).closest<HTMLElement>("[data-rules-tab]");
    if (!tab?.dataset.rulesTab) return;
    setRulesTab(tab.dataset.rulesTab as PanelKind);
    renderRulesList();
  });
  el.btnRefreshRules.addEventListener("click", () => {
    state.ruleReports = null;
    renderRulesList();
    void ensureRuleReports();
  });
  el.rulesList.addEventListener("click", (e) => {
    const openBtn = (e.target as HTMLElement).closest<HTMLButtonElement>("[data-open-rule]");
    if (openBtn?.dataset.openRule) {
      void openPath(openBtn.dataset.openRule);
      return;
    }
    const urlBtn = (e.target as HTMLElement).closest<HTMLButtonElement>("[data-open-url]");
    if (urlBtn?.dataset.openUrl) {
      void openUrl(urlBtn.dataset.openUrl);
      return;
    }
    const linkEl = (e.target as HTMLElement).closest<HTMLAnchorElement>("[data-open-skill]");
    if (linkEl?.dataset.openSkill) {
      e.preventDefault();
      void openUrl(linkEl.dataset.openSkill);
    }
  });

  el.btnShowUninstalled.addEventListener("click", () => {
    state.showUninstalled = !state.showUninstalled;
    renderToolList();
    updateActionState();
  });

  // 表格
  el.treeBody.addEventListener("click", (e) => {
    const target = e.target as HTMLElement;
    if (target.closest("input.ck")) return;
    const tw = target.closest<HTMLElement>("[data-tw]");
    if (tw?.dataset.tw) {
      const key = tw.dataset.tw;
      if (state.collapsed.has(key)) state.collapsed.delete(key);
      else state.collapsed.add(key);
      renderTable();
      return;
    }
    const tr = target.closest<HTMLElement>("tr[data-key]");
    if (!tr?.dataset.key) return;
    state.selectedKey = tr.dataset.key;
    renderTable();
  });

  el.treeBody.addEventListener("dblclick", (e) => {
    const tr = (e.target as HTMLElement).closest<HTMLElement>("tr[data-key]");
    if (!tr?.dataset.key) return;
    state.selectedKey = tr.dataset.key;
    state.detailOpen = !state.detailOpen;
    renderTable();
  });

  el.treeBody.addEventListener("change", (e) => {
    const input = e.target as HTMLInputElement;
    if (!input.classList.contains("ck")) return;
    const node = state.nodeIndex.get(input.dataset.check ?? "");
    if (!node) return;
    toggleNode(node, input.checked, state.checked);
    renderTable();
  });

  // 详情栏
  el.detailBar.addEventListener("click", () => {
    state.detailOpen = !state.detailOpen;
    renderTable();
  });

  el.detailPanel.addEventListener("click", (e) => {
    const btn = (e.target as HTMLElement).closest<HTMLButtonElement>("[data-op]");
    if (!btn) return;
    const op = btn.dataset.op;
    const node = selectedNode();
    if (!node) return;
    if (op === "clean-one") void cleanPaths([node.item.path]);
    else if (op === "open" && node.item.path) void openPath(node.item.path);
    else if (op === "scan-tool") void scanOneTool(btn.dataset.toolId ?? node.item.toolId);
  });

  // 顶部动作
  el.btnScanAll.addEventListener("click", scanAllTools);
  el.btnStop.addEventListener("click", () => {
    scanSeq += 1;
    state.scanAllMode = false;
    void cancelScan();
    state.scanning = false;
    el.progress.hidden = true;
    setStatus("已停止扫描");
    updateActionState();
    updateStats();
  });

  el.btnOnlyCleanable.addEventListener("click", () => {
    state.onlyCleanable = !state.onlyCleanable;
    if (state.onlyCleanable) {
      for (const g of state.groups) {
        walk(g.root, (n) => {
          if (!n.isTool && (n.item.assessment === "safe" || n.item.assessment === "safe-but-check")) {
            state.checked.add(n.key);
          }
        });
      }
      setStatus("已选中全部可清理项");
    }
    renderTable();
  });

  el.btnCheckAll.addEventListener("click", () => {
    const anyChecked = state.checked.size > 0;
    state.checked.clear();
    if (!anyChecked) {
      for (const g of state.groups) {
        walk(g.root, (n) => {
          if (!n.isTool && !isLocked(n.item)) state.checked.add(n.key);
        });
      }
    }
    renderTable();
  });

  el.btnExpandAll.addEventListener("click", () => {
    if (state.collapsed.size === 0) {
      for (const g of state.groups) {
        walk(g.root, (n) => {
          if (n.children.length > 0) state.collapsed.add(n.key);
        });
      }
    } else {
      state.collapsed.clear();
    }
    renderTable();
  });

  el.btnOnlyRelated.addEventListener("click", () => {
    state.onlyRelated = !state.onlyRelated;
    renderAll();
  });

  el.btnClean.addEventListener("click", () => void cleanChecked());

  // 设置
  $("btnSettings").addEventListener("click", () => {
    el.settingsOverlay.hidden = false;
  });
  // 设置：主题与开关都是即时生效并落盘，不需要「完成」确认按钮，✕ 或 Esc 关闭即可
  $("btnCloseSettings").addEventListener("click", () => {
    el.settingsOverlay.hidden = true;
  });
  el.settingsOverlay.addEventListener("click", (e) => {
    if (e.target === el.settingsOverlay) el.settingsOverlay.hidden = true;
  });
  el.optAutoScan.addEventListener("change", () => {
    state.settings.autoScanOnStart = el.optAutoScan.checked;
    void saveSettings(state.settings);
  });
  el.optSilentUpdate.addEventListener("change", () => {
    state.settings.checkUpdateOnStart = el.optSilentUpdate.checked;
    void saveSettings(state.settings);
  });
  el.optToolDbUpdate.addEventListener("change", () => {
    state.settings.checkToolDbOnStart = el.optToolDbUpdate.checked;
    void saveSettings(state.settings);
  });
  // 检测更新：手动点击必须有反馈（无更新也要提示），启动时的静默检测不打扰用户
  $("btnCheckUpdate").addEventListener("click", () => void runUpdateCheck(false));
  $("btnToolDbUpdate").addEventListener("click", () => void runToolDbCheck(false));
  for (const id of ["btnCloseToolDb", "btnToolDbLater"]) {
    $(id).addEventListener("click", () => {
      el.toolDbOverlay.hidden = true;
    });
  }
  el.toolDbOverlay.addEventListener("click", (e) => {
    if ((e.target as HTMLElement).id === "toolDbOverlay") el.toolDbOverlay.hidden = true;
  });
  $("btnToolDbApply").addEventListener("click", () => void applyToolDb());
  for (const id of ["btnCloseUpdate", "btnUpdateLater"]) {
    $(id).addEventListener("click", () => {
      el.updateOverlay.hidden = true;
    });
  }
  el.updateOverlay.addEventListener("click", (e) => {
    if ((e.target as HTMLElement).id === "updateOverlay") el.updateOverlay.hidden = true;
  });
  $("btnUpdateOpen").addEventListener("click", () => {
    el.updateOverlay.hidden = true;
    if (latestDownloadUrl) void openUrl(latestDownloadUrl);
  });
  $("btnAbout").addEventListener("click", () => void showAbout());
  for (const id of ["btnCloseAbout", "btnAboutDone"]) {
    $(id).addEventListener("click", () => {
      $("aboutOverlay").hidden = true;
    });
  }
  $("aboutOverlay").addEventListener("click", (e) => {
    if ((e.target as HTMLElement).id === "aboutOverlay") $("aboutOverlay").hidden = true;
  });

  // 操作记录
  el.btnLog.addEventListener("click", () => void showLog());
  for (const id of ["btnCloseLog", "btnLogDone"]) {
    $(id).addEventListener("click", () => {
      el.logOverlay.hidden = true;
    });
  }
  el.logOverlay.addEventListener("click", (e) => {
    if (e.target === el.logOverlay) el.logOverlay.hidden = true;
  });
  $("btnRefreshLog").addEventListener("click", () => void showLog());

  // 添加目录
  el.btnAddTool.addEventListener("click", () => {
    el.addName.value = "";
    el.addPath.value = "";
    el.addOverlay.hidden = false;
    el.addName.focus();
  });
  for (const id of ["btnCloseAdd", "btnCancelAdd"]) {
    $(id).addEventListener("click", () => {
      el.addOverlay.hidden = true;
    });
  }
  el.addOverlay.addEventListener("click", (e) => {
    if (e.target === el.addOverlay) el.addOverlay.hidden = true;
  });
  $("btnConfirmAdd").addEventListener("click", () => void confirmAddTool());

  // 系统体检：磁盘详情 + 联接健康 + 注册表残留
  $("btnDisk").addEventListener("click", () => void openDiskDialog());
  for (const id of ["btnCloseDisk", "btnDiskDone"]) {
    $(id).addEventListener("click", closeDiskDialog);
  }
  el.diskOverlay.addEventListener("click", (e) => {
    if (e.target === el.diskOverlay) closeDiskDialog();
  });
  el.btnRefreshDisk.addEventListener("click", () => {
    // 刷新 = 三段一起重读（非 Windows 的隐藏段由 loadDiskData 内部跳过）
    void loadDiskData(true);
  });
  el.tabDiskInfo.addEventListener("click", () => setDiskTab("info"));
  el.tabDiskLinks.addEventListener("click", () => setDiskTab("links"));
  el.tabDiskRegistry.addEventListener("click", () => setDiskTab("registry"));
  el.linkList.addEventListener("click", (e) => {
    const btn = (e.target as HTMLElement).closest<HTMLButtonElement>("[data-restore-link]");
    if (btn?.dataset.restoreLink) void restoreFromLinkList(btn.dataset.restoreLink);
  });
  el.btnScanRegistry.addEventListener("click", () => void loadRegistryResidue());
  el.btnCleanRegistry.addEventListener("click", () => void cleanRegistryChecked());
  el.btnOpenRegBackup.addEventListener("click", () => void openRegistryBackup());
  el.registryList.addEventListener("change", (e) => {
    const input = e.target as HTMLInputElement;
    const key = input.dataset.regCheck;
    if (!key) return;
    if (input.checked) registryChecked.add(key);
    else registryChecked.delete(key);
    updateRegistryActions();
  });

  // 常用 Skill 推荐视图开关与条目按钮
  el.btnCommonSkills.addEventListener("click", () => {
    state.view = "skills";
    renderView();
  });
  el.btnSkillsClose.addEventListener("click", () => {
    state.view = "scan";
    renderView();
  });
  el.skillsList.addEventListener("click", (e) => {
    const dirBtn = (e.target as HTMLElement).closest<HTMLButtonElement>("[data-open-skill-dir]");
    if (dirBtn?.dataset.openSkillDir) {
      void openPath(dirBtn.dataset.openSkillDir);
      return;
    }
    const urlBtn = (e.target as HTMLElement).closest<HTMLButtonElement>("[data-open-skill-url]");
    if (urlBtn?.dataset.openSkillUrl) {
      void openUrl(urlBtn.dataset.openSkillUrl);
    }
  });

  // 建议条：手动关闭后直到下次扫描完成才重新出现
  el.btnAdviceClose.addEventListener("click", () => {
    el.adviceBar.hidden = true;
  });

  // 键盘
  document.addEventListener("keydown", (e) => {
    if (e.key === "F5") {
      e.preventDefault();
      scanAllTools();
    } else if (e.key === "Escape") {
      el.toolMenu.hidden = true;
      for (const overlay of [el.settingsOverlay, el.logOverlay, el.addOverlay, el.updateOverlay, el.diskOverlay, el.rulesOverlay]) {
        overlay.hidden = true;
      }
      closeTransfer();
    }
  });
}

async function confirmAddTool(): Promise<void> {
  const name = el.addName.value.trim();
  const path = el.addPath.value.trim();
  if (!name || !path) {
    toast("请填写名称与路径");
    return;
  }
  try {
    const tool = await addCustomTool(name, path);
    state.tools = state.tools.filter((t) => t.id !== tool.id).concat(tool);
    el.addOverlay.hidden = true;
    toast(`已添加：${tool.name}`);
    renderToolList();
    void scanOneTool(tool.id);
  } catch (err) {
    toast(`添加失败：${String(err)}`);
  }
}

async function showLog(): Promise<void> {
  el.logOverlay.hidden = false;
  try {
    state.logs = await readLog(200);
  } catch (err) {
    toast(`读取操作记录失败：${String(err)}`);
  }
  if (state.logs.length === 0) {
    el.logBody.innerHTML = `<div class="log-empty">还没有操作记录</div>`;
    return;
  }
  el.logBody.innerHTML = state.logs
    .map((log) => {
      const time = new Date(log.time);
      const hhmm = Number.isNaN(time.getTime())
        ? log.time
        : time.toLocaleString("zh-CN", { month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit" });
      return `<div class="log-row">
        <span class="t">${esc(hhmm)}</span>
        <span class="act">${esc(log.action)}</span>
        <span class="target" title="${esc(log.target)}">${esc(log.target)}</span>
        <span class="res">${esc(log.result)}${log.sizeHuman ? ` · ${esc(log.sizeHuman)}` : ""}</span>
      </div>`;
    })
    .join("");
}

// ============================================================
// 系统体检（磁盘详情 + 联接健康 + 注册表残留）
// ============================================================
type DiskTab = "info" | "links" | "registry";

/**
 * 平台判断：磁盘盘点走 PowerShell（macOS 无实现）、注册表扫描走 reg.exe，
 * 这两个页签只在 Windows 上保证有数据，其它平台隐藏、只留联接健康。
 * Tauri 各平台 WebView 的 UA 都带系统标识，前端据此判断即可。
 */
const IS_WINDOWS = /Windows/i.test(navigator.userAgent);
// 磁盘盘点：Windows 走 PowerShell，Linux 走 lsblk，仅 macOS 不支持
const CAN_DISK = /Windows|Linux/i.test(navigator.userAgent);
// 注册表：只有 Windows 有注册表，其它平台没有可清理的对象
const CAN_REGISTRY = IS_WINDOWS;

let diskTab: DiskTab = "info";
// 防重入：刷新/打开时已有请求在跑就不再叠加
let diskLoading = false;
// 注册表残留：打开对话框时预加载一次，进入页签直接复用，之后靠「扫描」按钮重扫
let registryLoading = false;
let registryScanned = false;
let registryItems: RegistryResidue[] = [];
// 勾选的注册表键（keyPath），清理成功后清空
let registryChecked = new Set<string>();
// 最近一次清理的备份目录，供「打开备份目录」使用
let registryBackupDir = "";

/** 总览条的一段：loading 显示「…」，ok/fail 显示最终文案 */
interface OvCell {
  state: "loading" | "ok" | "fail";
  text: string;
}

let ovDisk: OvCell = { state: "loading", text: "本机 …" };
let ovLinks: OvCell = { state: "loading", text: "联接 …" };
let ovRegistry: OvCell = { state: "loading", text: "注册表残留 …" };

/** 单段渲染：失败段用危险色，其它段用总览条默认色 */
function ovSegment(cell: OvCell): string {
  return cell.state === "fail" ? `<span class="ov-fail">${esc(cell.text)}</span>` : esc(cell.text);
}

/** 重绘总览条；非 Windows 的磁盘/注册表页签已隐藏，总览只保留联接段 */
function renderOverview(): void {
  const parts: string[] = [];
  if (CAN_DISK) parts.push(ovSegment(ovDisk));
  parts.push(ovSegment(ovLinks));
  if (CAN_REGISTRY) parts.push(ovSegment(ovRegistry));
  el.sysOverview.innerHTML = parts.join(" · ");
}

/** 非 Windows/Linux：隐藏磁盘详情；非 Windows：隐藏注册表残留；默认页签落到联接健康 */
function applyPlatform(): void {
  if (!CAN_DISK) {
    el.tabDiskInfo.hidden = true;
    if (diskTab === "info") diskTab = "links";
  }
  if (!CAN_REGISTRY) {
    el.tabDiskRegistry.hidden = true;
    if (diskTab === "registry") diskTab = "links";
  }
  // 先渲染一次「…」，打开对话框后由各段加载结果刷新
  renderOverview();
}

/** 联接状态 → 界面文案与徽标配色（复用 .risk 的语义色） */
const LINK_STATUS_META: Record<LinkStatus, { label: string; cls: string }> = {
  ok: { label: "正常", cls: "safe" },
  targetMissing: { label: "目标缺失", cls: "danger" },
  linkMissing: { label: "联接缺失", cls: "notice" },
  notLink: { label: "非联接目录", cls: "risk-confirm" },
};

/** 后端抛出的错误统一取可读文本（Rust 侧已是中文） */
function errText(err: unknown): string {
  return err instanceof Error ? err.message : String(err);
}

/** 对话框内的空状态 / 错误提示 */
function diskHint(text: string, isError = false): string {
  return `<div class="log-empty${isError ? " disk-err" : ""}">${esc(text)}</div>`;
}

/** 页签只切显示；注册表残留是重量级扫描，预加载过就直接复用，没扫过才补扫一次 */
function setDiskTab(tab: DiskTab): void {
  // 平台不支持的页签不可用，兜底落到联接健康
  if (tab === "info" && !CAN_DISK) tab = "links";
  if (tab === "registry" && !CAN_REGISTRY) tab = "links";
  diskTab = tab;
  const isInfo = tab === "info";
  const isLinks = tab === "links";
  const isRegistry = tab === "registry";
  el.tabDiskInfo.classList.toggle("on", isInfo);
  el.tabDiskLinks.classList.toggle("on", isLinks);
  el.tabDiskRegistry.classList.toggle("on", isRegistry);
  el.tabDiskInfo.setAttribute("aria-selected", String(isInfo));
  el.tabDiskLinks.setAttribute("aria-selected", String(isLinks));
  el.tabDiskRegistry.setAttribute("aria-selected", String(isRegistry));
  el.panelDiskInfo.hidden = !isInfo;
  el.panelDiskLinks.hidden = !isLinks;
  el.panelDiskRegistry.hidden = !isRegistry;
  if (isRegistry && !registryScanned && !registryLoading) void loadRegistryResidue();
}

function renderDiskInventory(inv: DiskInventory): void {
  if (inv.disks.length === 0) {
    el.diskList.innerHTML = diskHint("未发现磁盘信息");
    return;
  }
  el.diskList.innerHTML = inv.disks
    .map((disk) => {
      const rows = disk.partitions.length
        ? disk.partitions
            .map(
              (p) => `<tr>
            <td class="mono">${disk.index}:${p.number}</td>
            <td class="mono">${p.letter ? esc(p.letter) : `<span class="dim">无盘符</span>`}</td>
            <td>${p.fileSystem ? esc(p.fileSystem) : `<span class="dim">未知</span>`}</td>
            <td class="num">${esc(formatSize(p.sizeBytes))}</td>
          </tr>`,
            )
            .join("")
        : `<tr><td class="dim" colspan="4">该磁盘上没有可识别的分区</td></tr>`;
      return `<div class="disk-sec">
        <div class="disk-head">
          <b>${esc(disk.model)}</b>
          <span class="dim">${esc(disk.partitionTable)} · ${esc(formatSize(disk.sizeBytes))}</span>
        </div>
        <table class="disk-table">
          <thead>
            <tr><th>磁盘:分区</th><th>盘符</th><th>文件系统</th><th class="num">大小</th></tr>
          </thead>
          <tbody>${rows}</tbody>
        </table>
      </div>`;
    })
    .join("");
}

function renderLinkDiagnoses(list: LinkDiagnosis[]): void {
  if (list.length === 0) {
    el.linkList.innerHTML = diskHint("还没有搬过家：操作记录里没有搬家或建立链接的记录");
    return;
  }
  const rows = list
    .map((d) => {
      const meta = LINK_STATUS_META[d.status] ?? LINK_STATUS_META.notLink;
      // 只有状态异常的行才给「还原到原位置」
      const act =
        d.status === "ok"
          ? ""
          : `<button class="mbtn" type="button" data-restore-link="${esc(d.linkPath)}">还原到原位置</button>`;
      const moved = d.movedAt ? ` <span class="dim">（搬于 ${esc(d.movedAt)}）</span>` : "";
      return `<tr>
        <td class="mono" title="${esc(d.linkPath)}">${esc(d.linkPath)}</td>
        <td class="mono" title="${esc(d.targetPath)}">${esc(d.targetPath)}</td>
        <td><span class="risk ${meta.cls}">${meta.label}</span></td>
        <td class="note" title="${esc(d.detail)}">${esc(d.detail)}${moved}</td>
        <td class="col-act">${act}</td>
      </tr>`;
    })
    .join("");
  el.linkList.innerHTML = `<table class="disk-table links">
    <thead>
      <tr><th>原位置</th><th>目标位置</th><th>状态</th><th>说明</th><th class="col-act"></th></tr>
    </thead>
    <tbody>${rows}</tbody>
  </table>`;
}

/** 磁盘详情：独立加载，失败只影响本段与本页签，不影响联接/注册表 */
async function loadDiskSection(): Promise<void> {
  el.diskList.innerHTML = diskHint("正在读取磁盘信息…");
  try {
    const inv = await diskInventory();
    renderDiskInventory(inv);
    ovDisk = { state: "ok", text: `本机 ${inv.disks.length} 块磁盘` };
  } catch (err) {
    el.diskList.innerHTML = diskHint(`读取磁盘信息失败：${errText(err)}`, true);
    ovDisk = { state: "fail", text: "磁盘读取失败" };
  }
  renderOverview();
}

/** 联接健康：异常 = 状态不是 ok 的行（目标缺失 / 联接缺失 / 非联接目录） */
async function loadLinkSection(): Promise<void> {
  el.linkList.innerHTML = diskHint("正在检查联接健康…");
  try {
    const list = await diagnoseLinks();
    renderLinkDiagnoses(list);
    const bad = list.filter((d) => d.status !== "ok").length;
    ovLinks = { state: "ok", text: `联接 ${list.length} 条（异常 ${bad}）` };
  } catch (err) {
    el.linkList.innerHTML = diskHint(`检查联接健康失败：${errText(err)}`, true);
    ovLinks = { state: "fail", text: "联接读取失败" };
  }
  renderOverview();
}

/**
 * 并行拉取体检数据，各数据源互不牵连，一个失败不影响另一个：
 * · 打开对话框时磁盘 / 联接 / 注册表三段一起跑，哪段先完成就先更新总览；
 * · 注册表扫描较重，结果缓存在 registryItems 里供页签复用，进页签不再重扫；
 * · withRegistry=false（如联接还原后刷新）只重读磁盘与联接。
 */
async function loadDiskData(withRegistry = false): Promise<void> {
  if (diskLoading) return;
  diskLoading = true;
  el.btnRefreshDisk.disabled = true;
  ovDisk = { state: "loading", text: "本机 …" };
  ovLinks = { state: "loading", text: "联接 …" };
  if (withRegistry) ovRegistry = { state: "loading", text: "注册表残留 …" };
  renderOverview();

  const tasks: Promise<void>[] = [loadLinkSection()];
  if (CAN_DISK) tasks.push(loadDiskSection());
  if (CAN_REGISTRY && withRegistry) tasks.push(loadRegistryResidue());
  await Promise.all(tasks);

  diskLoading = false;
  el.btnRefreshDisk.disabled = false;
}

// ============================================================
// 注册表残留（第三个页签）
// ============================================================
/** 「清理选中」可用性：加载中或没勾选时禁用 */
function updateRegistryActions(): void {
  el.btnCleanRegistry.disabled = registryLoading || registryChecked.size === 0;
}

/** 渲染残留清单；空列表走空状态文案，不显示表格 */
function renderRegistry(): void {
  if (registryItems.length === 0) {
    el.registryList.innerHTML = diskHint("未发现 AI 工具的注册表残留（工具库里的程序都已安装，或没有对应卸载项）");
    updateRegistryActions();
    return;
  }
  const rows = registryItems
    .map((r) => {
      const checked = registryChecked.has(r.keyPath) ? " checked" : "";
      return `<tr>
        <td class="col-check"><input class="ck" type="checkbox" data-reg-check="${esc(r.keyPath)}"${checked} aria-label="选择 ${esc(
          r.displayName,
        )}" /></td>
        <td>${esc(r.displayName)}</td>
        <td class="mono">${r.version ? esc(r.version) : `<span class="dim">未知</span>`}</td>
        <td>${r.publisher ? esc(r.publisher) : `<span class="dim">未知</span>`}</td>
        <td class="mono" title="${esc(r.keyPath)}">${esc(r.keyPath)}</td>
      </tr>`;
    })
    .join("");
  el.registryList.innerHTML = `<table class="disk-table registry">
    <thead>
      <tr><th class="col-check"></th><th>程序名</th><th>版本</th><th>发布者</th><th>注册表键</th></tr>
    </thead>
    <tbody>${rows}</tbody>
  </table>`;
  updateRegistryActions();
}

/** 扫描注册表残留（只读）；失败给出中文错误，不清空已有勾选以外的任何状态 */
async function loadRegistryResidue(): Promise<void> {
  if (registryLoading) return;
  registryLoading = true;
  el.btnScanRegistry.disabled = true;
  el.registryList.innerHTML = diskHint("正在扫描注册表残留…");
  ovRegistry = { state: "loading", text: "注册表残留 …" };
  renderOverview();
  updateRegistryActions();
  try {
    const list = await scanRegistryResidue();
    registryItems = list;
    // 重扫后剔除已消失的键，避免清理时带上不存在的项
    const alive = new Set(list.map((r) => r.keyPath));
    registryChecked = new Set([...registryChecked].filter((key) => alive.has(key)));
    registryScanned = true;
    ovRegistry = { state: "ok", text: `注册表残留 ${list.length} 条` };
    renderRegistry();
  } catch (err) {
    registryItems = [];
    registryChecked.clear();
    el.registryList.innerHTML = diskHint(`扫描注册表残留失败：${errText(err)}`, true);
    ovRegistry = { state: "fail", text: "注册表残留读取失败" };
  } finally {
    registryLoading = false;
    el.btnScanRegistry.disabled = false;
    updateRegistryActions();
    renderOverview();
  }
}

/** 渲染上一次清理结果：删除/失败数量 + 备份目录 + 每个键的处理结果 */
function renderRegistryResult(report: RegistryCleanReport): void {
  registryBackupDir = report.backupDir;
  el.registryResult.hidden = false;
  el.registryResult.classList.toggle("err", report.failed > 0);
  const lines = [`已删除 ${report.removed} 个，失败 ${report.failed} 个；备份目录：${report.backupDir}`];
  if (report.failed > 0) {
    lines.push("失败项多为 HKLM 下的键，需要以管理员身份运行本程序后才能删除。");
  }
  lines.push(...report.details);
  el.registryResultText.innerHTML = lines.map((line) => esc(line)).join("<br>");
}

/** 清理勾选的注册表键：二次确认 → 后端备份并整键删除 → 提示结果并自动重扫 */
async function cleanRegistryChecked(): Promise<void> {
  const keys = [...registryChecked];
  if (keys.length === 0) return;
  const count = keys.length;
  const ok = window.confirm(
    `确认清理注册表残留？\n\n` +
      `· 将删除 ${count} 个注册表键（整键删除，对应卸载项会从「程序和功能」消失）\n` +
      `· 删除前会在备份目录生成 .reg 文件，可用它手工还原\n` +
      `· 注册表删除无法用回收站还原，请确认这些程序确实不再使用`,
  );
  if (!ok) return;

  el.btnCleanRegistry.disabled = true;
  try {
    const report = await cleanRegistryResidue(keys);
    registryChecked.clear();
    renderRegistryResult(report);
    const summary = `已删除 ${report.removed} 个，失败 ${report.failed} 个`;
    toast(report.failed > 0 ? `${summary}（失败项可能需要管理员权限）` : summary);
    await loadRegistryResidue();
  } catch (err) {
    toast(`清理注册表残留失败：${errText(err)}`);
  } finally {
    updateRegistryActions();
  }
}

/** 打开最近一次清理的备份目录 */
async function openRegistryBackup(): Promise<void> {
  if (!registryBackupDir) return;
  try {
    await openPath(registryBackupDir);
  } catch (err) {
    toast(`打开备份目录失败：${errText(err)}`);
  }
}

async function openDiskDialog(): Promise<void> {
  el.diskOverlay.hidden = false;
  applyPlatform();
  // 先发起三段并行预加载（registryLoading 立刻置位），再切页签，进注册表页签就不会重复扫
  const loading = loadDiskData(true);
  setDiskTab(diskTab);
  await loading;
}

function closeDiskDialog(): void {
  el.diskOverlay.hidden = true;
}

/** 把某条异常的联接还原到原位置；成功后刷新联接列表 */
async function restoreFromLinkList(link: string): Promise<void> {
  const ok = window.confirm(`确认把该目录还原到原位置？\n\n${link}\n\n会先删除联接，再把数据搬回原位置；中途失败会自动恢复联接，不会丢数据。`);
  if (!ok) return;
  try {
    const res = await restoreLink(link);
    if (!res.ok) {
      toast(`还原失败：${res.error || "未知原因"}`);
      return;
    }
    toast(`已还原到原位置：${res.sizeHuman}`);
    await loadDiskData();
  } catch (err) {
    toast(`还原失败：${errText(err)}`);
  }
}

// ============================================================
// 渲染汇总 & 启动
// ============================================================
function renderAll(): void {
  renderToolList();
  renderTable();
  renderView();
}

// ============================================================
// 常用 Skill 推荐（覆盖主内容区；数据随工具库远端覆盖层更新）
// ============================================================
function renderView(): void {
  const skills = state.view === "skills";
  el.skillsPanel.hidden = !skills;
  el.tableWrap.hidden = skills;
  el.actionbar.hidden = skills;
  if (skills) void ensureCommonSkills();
}

async function ensureCommonSkills(): Promise<void> {
  if (state.commonSkills) {
    renderSkillsList();
    return;
  }
  el.skillsList.innerHTML = diskHint("正在加载…");
  try {
    state.commonSkills = await listCommonSkills();
  } catch (err) {
    el.skillsList.innerHTML = diskHint(`加载常用 Skill 清单失败：${errText(err)}`, true);
    return;
  }
  renderSkillsList();
}

function renderSkillsList(): void {
  const list = state.commonSkills ?? [];
  el.skillsCount.textContent = `共 ${list.length} 条`;
  el.skillsList.innerHTML = list
    .map((s) => {
      const badge =
        s.kind === "builtin"
          ? s.exists
            ? `<span class="risk safe">已内置 · 就位</span>`
            : `<span class="risk risk-confirm">已内置 · 未放入</span>`
          : `<span class="risk notice">需下载</span>`;
      const act =
        s.kind === "builtin"
          ? `<button class="mbtn" type="button" data-open-skill-dir="${esc(s.absPath ?? "")}" ${
              s.exists ? "" : "disabled"
            } title="${esc(s.absPath ?? "")}">📂 打开目录</button>`
          : `<button class="mbtn" type="button" data-open-skill-url="${esc(s.target)}">↗ 前往下载</button>`;
      return `<div class="skill-entry">
        <div class="skill-entry-info">
          <b>${esc(s.name)}</b>${badge}
          <div class="skill-entry-intro">${esc(s.intro)}</div>
        </div>
        <div class="skill-entry-act">${act}</div>
      </div>`;
    })
    .join("");
}

// 左右侧栏拖拽调宽：分隔条 mousedown → 全局 mousemove 改 --sidebar-w → mouseup 记忆到 localStorage
function initSidebarResize(): void {
  const divider = document.getElementById("sideDivider");
  const workspace = document.querySelector<HTMLElement>(".workspace");
  const sidebar = document.querySelector<HTMLElement>(".sidebar");
  if (!divider || !workspace || !sidebar) return;

  // 最小宽度按「＋ 添加目录」「👁 显示未安装」两按钮单行排布实测：100+114+6+20=240，
  // 另留 8px 亚像素/字体渲染余量，避免临界值换行
  const MIN_W = 248;
  const MAX_W = 420;
  const saved = Number(localStorage.getItem("aisk.sidebarW"));
  if (saved >= MIN_W && saved <= MAX_W) {
    workspace.style.setProperty("--sidebar-w", `${saved}px`);
  }

  let dragging = false;
  let startX = 0;
  let startW = 0;

  divider.addEventListener("mousedown", (e) => {
    dragging = true;
    startX = e.clientX;
    startW = sidebar.getBoundingClientRect().width;
    divider.classList.add("active");
    document.body.classList.add("sidebar-resizing");
    e.preventDefault();
  });
  window.addEventListener("mousemove", (e) => {
    if (!dragging) return;
    const w = Math.min(MAX_W, Math.max(MIN_W, Math.round(startW + e.clientX - startX)));
    workspace.style.setProperty("--sidebar-w", `${w}px`);
  });
  window.addEventListener("mouseup", () => {
    if (!dragging) return;
    dragging = false;
    divider.classList.remove("active");
    document.body.classList.remove("sidebar-resizing");
    localStorage.setItem("aisk.sidebarW", String(Math.round(sidebar.getBoundingClientRect().width)));
  });
}

async function bootstrap(): Promise<void> {
  buildThemeControls();
  bindEvents();
  applyPlatform(); // 非 Windows 隐藏磁盘/注册表页签，并初始化总览条
  initSidebarResize();
  initTransfer(() => setStatus("搬家结果已写入操作记录 · 可重新扫描查看最新占用"));
  initTransferCenter({ openLog: () => void showLog() });
  el.btnTransfer.addEventListener("click", () => openTransferCenter(collectTransferCandidates()));
  el.btnTransferSelected.addEventListener("click", () => {
    const all = collectTransferCandidates();
    const picked = all.filter((c) => state.checked.has(c.source)).map((c) => c.source);
    openTransferCenter(all, picked);
  });

  try {
    const [settings, tools] = await Promise.all([getSettings(), getTools()]);
    state.settings = settings;
    state.tools = tools;
  } catch (err) {
    setStatus(`初始化失败：${String(err)}`);
    toast(`初始化失败：${String(err)}`);
    return;
  }

  applyTheme(state.settings.theme);
  el.optAutoScan.checked = state.settings.autoScanOnStart;
  el.optSilentUpdate.checked = state.settings.checkUpdateOnStart;
  el.optToolDbUpdate.checked = state.settings.checkToolDbOnStart !== false;
  renderAll();

  const installed = state.tools.filter((t) => t.installed).length;
  setStatus(`就绪 · 已发现 ${installed} 个已安装工具 · F5 快速扫描`);

  // 启动静默检测更新：无更新或失败都不打扰用户（受 24 小时节流）
  if (shouldSilentCheck(state.settings)) void runUpdateCheck(true);
  // 启动检查工具库更新：有变化时弹确认对话框（同样 24 小时节流）
  if (shouldToolDbCheck(state.settings)) void runToolDbCheck(true);

  if (state.settings.autoScanOnStart) {
    scanAllTools();
  } else if (!isTauri) {
    // 浏览器预览：自动跑一次模拟扫描，方便查看界面全貌
    window.setTimeout(scanAllTools, 350);
  }
}

void bootstrap();
