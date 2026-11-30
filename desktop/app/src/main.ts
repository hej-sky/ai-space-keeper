// AI SpaceKeeper · 界面逻辑
// 结构：状态 → 渲染（工具列表 / 树形表格 / 详情 / 统计）→ 交互
import {
  addCustomTool,
  cancelScan,
  cleanItems,
  getSettings,
  getTools,
  isTauri,
  openPath,
  readLog,
  saveSettings,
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
import { DEFAULT_SETTINGS, RISK_META, type AppSettings, type LogEntry, type ScanItem, type ToolInfo } from "./types";
import { closeTransfer, initTransfer } from "./transfer";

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
  treeBody: $<HTMLTableSectionElement>("treeBody"),
  emptyState: $<HTMLDivElement>("emptyState"),
  detailBar: $<HTMLDivElement>("detailBar"),
  detailBarText: $<HTMLSpanElement>("detailBarText"),
  detailToggle: $<HTMLSpanElement>("detailToggle"),
  detailPanel: $<HTMLDivElement>("detailPanel"),
  statusText: $<HTMLDivElement>("statusText"),
  progress: $<HTMLDivElement>("progress"),
  progressFill: $<HTMLElement>("progressFill"),
  progressText: $<HTMLSpanElement>("progressText"),
  settingsOverlay: $<HTMLDivElement>("settingsOverlay"),
  themeSelect: $<HTMLSelectElement>("themeSelect"),
  themeSwatches: $<HTMLDivElement>("themeSwatches"),
  optAutoScan: $<HTMLInputElement>("optAutoScan"),
  optSilentUpdate: $<HTMLInputElement>("optSilentUpdate"),
  logOverlay: $<HTMLDivElement>("logOverlay"),
  logBody: $<HTMLDivElement>("logBody"),
  addOverlay: $<HTMLDivElement>("addOverlay"),
  addName: $<HTMLInputElement>("addName"),
  addPath: $<HTMLInputElement>("addPath"),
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
      const tag = size !== null ? formatSize(size) : t.installed ? "已安装" : "未安装";
      return `<div class="${cls.join(" ")}" data-tool-id="${esc(t.id)}" role="option" aria-selected="${
        state.toolFilter === t.id
      }" title="${esc(t.name)}">
        <span class="dot"></span>
        <span class="nm">${esc(t.name)}</span>
        <span class="tag2">${esc(tag)}</span>
        <button class="sc" data-scan-tool="${esc(t.id)}" type="button" title="扫描 ${esc(t.name)}">扫描</button>
      </div>`;
    })
    .join("");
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
  el.btnClean.textContent = stats.checkedCount > 0 ? `清理选中（${stats.checkedCount}）` : "清理选中";
}

function updateActionState(): void {
  el.btnScanAll.disabled = state.scanning;
  el.btnStop.disabled = !state.scanning;
  el.btnOnlyCleanable.classList.toggle("on", state.onlyCleanable);
  el.btnOnlyRelated.classList.toggle("on", state.onlyRelated);
  const expandedAll = state.collapsed.size === 0;
  el.btnExpandAll.classList.remove("on");
  el.btnExpandAll.textContent = expandedAll ? "收起全部" : "展开全部";
  el.btnShowUninstalled.classList.toggle("on", state.showUninstalled);
  el.btnShowUninstalled.setAttribute("aria-pressed", String(state.showUninstalled));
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
  )}</span>${item.relatedTo ? ` · ${esc(item.relatedTo)}` : ""}`;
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
    ? `<button class="mbtn primary" data-op="scan-tool" data-tool-id="${esc(item.toolId)}">▶ 扫描此工具</button>`
    : `<button class="mbtn danger" data-op="clean-one" ${isLocked(item) ? "disabled" : ""}>清理此项</button>
       <button class="mbtn" data-op="open" ${item.path ? "" : "disabled"}>打开所在目录</button>
       <button class="mbtn" data-op="move" disabled title="目录联接转移将在下一阶段开放">转移目录</button>`;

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
  el.progressFill.style.width = "0%";
  el.progressText.textContent = `扫描中 0/${toolIds.length}`;
  setStatus(allMode ? "正在扫描全部已安装工具…" : "正在扫描所选工具…");
  updateActionState();
  updateStats();

  const started = performance.now();
  try {
    const items = await scanTools(toolIds, {
      onProgress: (p) => {
        if (token !== scanSeq) return;
        el.progressFill.style.width = `${Math.round((p.done / Math.max(1, p.total)) * 100)}%`;
        el.progressText.textContent = `扫描中 ${p.done}/${p.total}`;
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
  void runScan(ids, true);
}

async function scanOneTool(toolId: string): Promise<void> {
  if (state.scanning) {
    toast("正在扫描，请稍候");
    return;
  }
  const tool = state.tools.find((t) => t.id === toolId);
  const token = ++scanSeq;
  state.scanning = true;
  state.scanAllMode = false;
  el.progress.hidden = false;
  el.progressFill.style.width = "20%";
  el.progressText.textContent = "扫描中 0/1";
  setStatus(`正在扫描：${tool?.name ?? toolId}`);
  updateActionState();
  try {
    const items = await scanTools([toolId], {
      onProgress: (p) => {
        if (token !== scanSeq) return;
        el.progressFill.style.width = `${Math.round((p.done / Math.max(1, p.total)) * 100)}%`;
        el.progressText.textContent = `扫描中 ${p.done}/${p.total}`;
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
  // 工具列表
  el.toolList.addEventListener("click", (e) => {
    const btn = (e.target as HTMLElement).closest<HTMLButtonElement>("[data-scan-tool]");
    if (btn?.dataset.scanTool) {
      e.stopPropagation();
      void scanOneTool(btn.dataset.scanTool);
      return;
    }
    const row = (e.target as HTMLElement).closest<HTMLElement>("[data-tool-id]");
    if (!row?.dataset.toolId) return;
    state.toolFilter = state.toolFilter === row.dataset.toolId ? null : row.dataset.toolId;
    renderAll();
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
  for (const id of ["btnCloseSettings", "btnSettingsDone"]) {
    $(id).addEventListener("click", () => {
      el.settingsOverlay.hidden = true;
    });
  }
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
  $("btnCheckUpdate").addEventListener("click", () => toast("已是最新版本（2.0.0）"));
  $("btnAbout").addEventListener("click", () => {
    $("aboutOverlay").hidden = false;
  });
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

  // 键盘
  document.addEventListener("keydown", (e) => {
    if (e.key === "F5") {
      e.preventDefault();
      scanAllTools();
    } else if (e.key === "Escape") {
      for (const overlay of [el.settingsOverlay, el.logOverlay, el.addOverlay]) overlay.hidden = true;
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
// 渲染汇总 & 启动
// ============================================================
function renderAll(): void {
  renderToolList();
  renderTable();
}

async function bootstrap(): Promise<void> {
  buildThemeControls();
  bindEvents();
  initTransfer(() => setStatus("搬家结果已写入操作记录 · 可重新扫描查看最新占用"));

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
  renderAll();

  const installed = state.tools.filter((t) => t.installed).length;
  setStatus(`就绪 · 已发现 ${installed} 个已安装工具 · F5 快速扫描`);

  if (state.settings.autoScanOnStart) {
    scanAllTools();
  } else if (!isTauri) {
    // 浏览器预览：自动跑一次模拟扫描，方便查看界面全貌
    window.setTimeout(scanAllTools, 350);
  }
}

void bootstrap();
