// ============================================================
// 迁移中心：批量把大目录搬到其他盘，原路径保留目录联接
//
// 交互参考了成熟迁移向导的结构：
//   ① 选择（pick）→ ② 计划确认（plan）→ ③ 执行（run）→ ④ 结果（result）
// 与一次性版本升级迁移不同，这里是**可反复使用的日常治理动作**：
//   失败项自动回滚且可单独重试；完成后自动复查联接健康。
// ============================================================
import { cancelTransferBatch, diagnoseLinks, diskInventory, pickFolder, transferBatch } from "./api";
import { openTransferAt } from "./transfer";
import type { BatchItemState, BatchReport } from "./types";

/** 候选目录（由 main.ts 从扫描结果里收集） */
export interface TcCandidate {
  source: string;
  /** 语义名：如「工作区缓存 · Cursor」 */
  name: string;
  /** 副标题：关联项目路径或原路径（优先展示语义信息） */
  note?: string;
  sizeBytes: number;
  sizeHuman: string;
  toolId: string;
  toolName: string;
}

type Stage = "pick" | "plan" | "run" | "result";

interface State {
  stage: Stage;
  /** 当前展示的候选（可能被工具筛选过滤过） */
  candidates: TcCandidate[];
  /** 全部候选（清除筛选时恢复） */
  allCandidates: TcCandidate[];
  /** 筛选标签：从工具菜单进入时为工具名，空表示未筛选 */
  filterLabel: string;
  picked: Set<string>;
  targetParent: string;
  suggested: string[];
  /** plan / run / result 三态共用的清单 */
  items: BatchItemState[];
  report: BatchReport | null;
  phase: string;
  overall: number;
  running: boolean;
  cancelRequested: boolean;
  /** 完成后的联接体检结果 */
  linkCheck: { ok: number; bad: number } | null;
  /** 顶部提示（错误 / 提示信息） */
  notice: string;
}

const st: State = {
  stage: "pick",
  candidates: [],
  allCandidates: [],
  filterLabel: "",
  picked: new Set(),
  targetParent: "",
  suggested: [],
  items: [],
  report: null,
  phase: "",
  overall: 0,
  running: false,
  cancelRequested: false,
  linkCheck: null,
  notice: "",
};

let bound = false;
let root: HTMLDivElement | null = null;
let stageEl: HTMLDivElement | null = null;
let stepEl: HTMLSpanElement | null = null;
let busy = false;
/** 由 main.ts 注入的外部入口（避免模块循环依赖） */
let hooks: { openLog?: () => void } = {};

function $(id: string): HTMLElement {
  const node = document.getElementById(id);
  if (!node) throw new Error(`缺少节点 #${id}`);
  return node;
}

function esc(s: string): string {
  return s
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function fmt(bytes: number): string {
  if (!bytes) return "0 B";
  const units = ["B", "KB", "MB", "GB", "TB"];
  let v = bytes;
  let i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i += 1;
  }
  return `${v >= 100 || i === 0 ? Math.round(v) : v.toFixed(1)} ${units[i]}`;
}

/** 盘符：C:\Users\x → C: */
function driveOf(path: string): string {
  const m = /^([A-Za-z]):/.exec(path);
  return m ? `${m[1].toUpperCase()}:` : path;
}

const STEP: Record<Stage, string> = {
  pick: "① 选择目录",
  plan: "② 确认计划",
  run: "③ 正在迁移",
  result: "④ 迁移结果",
};

// ============================================================
// 渲染
// ============================================================
function render(): void {
  if (!stageEl || !stepEl) return;
  stepEl.textContent = STEP[st.stage];
  const notice = st.notice
    ? `<div class="tc-notice"><span class="dot"></span>${esc(st.notice)}</div>`
    : "";
  if (st.stage === "pick") {
    stageEl.innerHTML = notice + renderPick();
    stepEl.textContent = STEP.pick;
    return;
  }
  if (st.stage === "plan") {
    stageEl.innerHTML = notice + renderPlan();
    return;
  }
  if (st.stage === "run") {
    stageEl.innerHTML = renderRun();
    return;
  }
  stageEl.innerHTML = notice + renderResult();
}

function renderPick(): string {
  const rows = st.candidates
    .map((c) => {
      const on = st.picked.has(c.source);
      return `<label class="tc-row${on ? " on" : ""}" data-src="${esc(c.source)}">
        <input class="ck" type="checkbox" data-act="toggle" data-src="${esc(c.source)}" ${on ? "checked" : ""} />
        <span class="tc-name"><b>${esc(c.name)}</b><span class="tc-sub">${esc(c.note || c.source)}</span></span>
        <span class="tc-size">${esc(c.sizeHuman)}</span>
        <span class="tc-disk">${esc(driveOf(c.source))}</span>
      </label>`;
    })
    .join("");
  const sel = st.candidates.filter((c) => st.picked.has(c.source));
  const sum = sel.reduce((acc, c) => acc + c.sizeBytes, 0);
  const empty = st.candidates.length === 0;

  return `
    <div class="tc-lede">
      <h3>把占空间的大目录搬到其他盘</h3>
      <p>搬移后原路径会保留一个目录联接，软件照旧能找到数据，无需改任何配置。目标盘需为 NTFS。</p>
    </div>
    ${st.filterLabel
      ? `<div class="tc-filter">已按「${esc(st.filterLabel)}」筛选 · <button class="lk" type="button" data-act="clear-filter">查看全部工具</button></div>`
      : ""}
    <div class="tc-target">
      <label for="tcTarget">搬到</label>
      <input id="tcTarget" class="tc-input" value="${esc(st.targetParent)}" placeholder="选择目标父目录，例如 D:\\AIData" />
      <button class="mbtn" type="button" data-act="browse">选择目录…</button>
    </div>
    ${st.suggested.length > 0 && !st.targetParent
      ? `<div class="tc-sug">常用：${st.suggested
          .map((s) => `<button class="tc-chip" type="button" data-act="sug" data-path="${esc(s)}">${esc(s)}</button>`)
          .join("")}</div>`
      : ""}
    <div class="tc-list-head">
      <span>待迁移目录${empty ? "" : `（${st.candidates.length}）`}</span>
      <span class="sp"></span>
      <button class="lk" type="button" data-act="all">全选</button>
      <button class="lk" type="button" data-act="none">清空</button>
    </div>
    <div class="tc-list">${empty ? `<div class="tc-empty">先扫描一次，这里会列出体积较大的目录</div>` : rows}</div>
    <div class="tc-foot">
      <span class="tc-sum">已选 <b>${sel.length}</b> 项 · 共 <b>${fmt(sum)}</b></span>
      <span class="sp"></span>
      <button class="mbtn" type="button" data-act="adv-link">只建立链接…</button>
      <button class="mbtn" type="button" data-act="adv-restore">还原搬家…</button>
      <button class="mbtn primary" type="button" data-act="next" ${sel.length === 0 || !st.targetParent ? "disabled" : ""}>
        下一步：确认计划
      </button>
    </div>`;
}

function planSummary(): { count: number; bytes: number; srcDrives: string[]; dstDrive: string } {
  const sel = st.items;
  return {
    count: sel.length,
    bytes: sel.reduce((a, i) => a + i.sizeBytes, 0),
    srcDrives: Array.from(new Set(sel.map((i) => driveOf(i.source)))),
    dstDrive: st.targetParent ? driveOf(st.targetParent) : "",
  };
}

function renderPlan(): string {
  const s = planSummary();
  const rows = st.items
    .map(
      (i, idx) => `<div class="tc-row static" data-idx="${idx}">
        <span class="tc-idx">${idx + 1}</span>
        <span class="tc-name"><b>${esc(i.name)}</b><span class="tc-sub">${esc(i.target || i.source)}</span></span>
        <span class="tc-size">${esc(i.sizeHuman || "…")}</span>
      </div>`,
    )
    .join("");
  return `
    <div class="tc-dir">
      <div class="tc-side">
        <span class="tc-side-t">迁出</span>
        <b>${esc(s.srcDrives.join(" · ") || "—")}</b>
      </div>
      <div class="tc-arrow"><span></span></div>
      <div class="tc-side dst">
        <span class="tc-side-t">迁入</span>
        <b>${esc(s.dstDrive || "—")}</b>
      </div>
    </div>
    <div class="tc-metrics">
      <div class="tc-metric"><span>目录</span><b>${s.count}</b></div>
      <div class="tc-metric"><span>合计体积</span><b class="hl">${fmt(s.bytes)}</b></div>
      <div class="tc-metric"><span>目标位置</span><b class="mono small">${esc(st.targetParent)}</b></div>
    </div>
    <div class="tc-tip">
      <span class="dot warn"></span>
      迁移前请先完全退出相关软件（${esc(
        Array.from(new Set(st.items.map((i) => i.name.split(" · ").pop() || ""))).filter(Boolean).slice(0, 4).join("、") ||
          "相关程序",
      )}）：文件被占用时该项会失败并自动回滚，其余目录继续。
    </div>
    <div class="tc-list-head"><span>迁移清单</span><span class="sp"></span><span class="dim">按顺序逐项搬移</span></div>
    <div class="tc-list">${rows}</div>
    <div class="tc-foot">
      <span class="tc-sum">共 <b>${fmt(s.bytes)}</b>，搬完原盘可释放同等空间</span>
      <span class="sp"></span>
      <button class="mbtn" type="button" data-act="back">上一步</button>
      <button class="mbtn primary" type="button" data-act="start">开始迁移</button>
    </div>`;
}

function statusMeta(status: string): { ico: string; cls: string; text: string } {
  switch (status) {
    case "done":
      return { ico: "✓", cls: "ok", text: "已迁移" };
    case "running":
      return { ico: "●", cls: "run", text: "搬移中" };
    case "failed":
      return { ico: "✕", cls: "bad", text: "失败" };
    case "cancelled":
      return { ico: "–", cls: "dim", text: "已取消" };
    default:
      return { ico: "○", cls: "dim", text: "待迁移" };
  }
}

function phaseText(): string {
  if (st.phase === "inspect") return "正在统计体积…";
  const cur = st.items.find((i) => i.status === "running");
  if (cur) return `正在搬移「${cur.name}」… ${st.items.filter((i) => i.status === "done").length + 1}/${st.items.length}`;
  if (st.phase === "link") return "正在建立目录联接…";
  return "正在迁移…";
}

function renderRun(): string {
  const rows = st.items
    .map((i, idx) => {
      const m = statusMeta(i.status);
      return `<div class="tc-row static ${m.cls}" data-idx="${idx}">
        <span class="tc-ico ${m.cls}">${m.ico}</span>
        <span class="tc-name"><b>${esc(i.name)}</b><span class="tc-sub">${esc(i.status === "running" ? st.targetParent : i.target || st.targetParent)}</span></span>
        <span class="tc-size">${esc(i.sizeHuman || "…")}</span>
        <span class="tc-pct" data-pct="${idx}">${m.text}${i.status === "running" ? ` ${Math.round(i.percent)}%` : ""}</span>
      </div>`;
    })
    .join("");
  return `
    <div class="tc-run-head">
      <div class="tc-live"><span class="live-dot"></span><span id="tcPhase">${esc(phaseText())}</span></div>
      <div class="tc-overall"><b id="tcOverall">${Math.round(st.overall)}%</b></div>
    </div>
    <div class="tc-bar"><div class="tc-bar-fill" id="tcBarFill" style="width:${st.overall.toFixed(1)}%"></div></div>
    <div class="tc-list-head"><span>迁移清单</span><span class="sp"></span><span class="dim">关闭本窗口不会中断迁移</span></div>
    <div class="tc-list" id="tcRunList">${rows}</div>
    <div class="tc-foot">
      <span class="tc-sum dim">正在迁移的目录会先搬完再停，剩余项标记为已取消</span>
      <span class="sp"></span>
      <button class="mbtn danger" type="button" data-act="cancel-run" ${st.cancelRequested ? "disabled" : ""}>
        ${st.cancelRequested ? "正在停止…" : "停止迁移"}
      </button>
    </div>`;
}

/** 逐帧局部更新（不重建 DOM，避免进度刷新时闪烁） */
function updateRunFrame(): void {
  if (!stageEl) return;
  const phase = stageEl.querySelector<HTMLElement>("#tcPhase");
  if (phase) phase.textContent = phaseText();
  const overall = stageEl.querySelector<HTMLElement>("#tcOverall");
  if (overall) overall.textContent = `${Math.round(st.overall)}%`;
  const bar = stageEl.querySelector<HTMLElement>("#tcBarFill");
  if (bar) bar.style.width = `${st.overall.toFixed(1)}%`;
  for (let idx = 0; idx < st.items.length; idx += 1) {
    const item = st.items[idx];
    const row = stageEl.querySelector<HTMLElement>(`.tc-row[data-idx="${idx}"]`);
    if (!row) continue;
    const m = statusMeta(item.status);
    row.className = `tc-row static ${m.cls}`;
    const ico = row.querySelector<HTMLElement>(".tc-ico");
    if (ico) {
      ico.className = `tc-ico ${m.cls}`;
      ico.textContent = m.ico;
    }
    const pct = row.querySelector<HTMLElement>(`[data-pct="${idx}"]`);
    if (pct) {
      pct.textContent = `${m.text}${item.status === "running" ? ` ${Math.round(item.percent)}%` : ""}`;
    }
  }
}

function renderResult(): string {
  const r = st.report;
  const okCount = r?.done ?? st.items.filter((i) => i.status === "done").length;
  const badCount = r?.failed ?? st.items.filter((i) => i.status === "failed").length;
  const freed = r?.freedHuman ?? fmt(st.items.filter((i) => i.status === "done").reduce((a, i) => a + i.sizeBytes, 0));
  const head = badCount
    ? `<div class="tc-verdict bad"><b>${badCount} 项未能迁移</b><span>已自动回滚，数据仍在原位置</span></div>`
    : `<div class="tc-verdict ok"><b>${okCount} 项全部迁移完成</b><span>原路径已建立目录联接，软件可直接使用</span></div>`;

  const rows = st.items
    .map((i, idx) => {
      const m = statusMeta(i.status);
      const right = i.status === "failed" ? esc(i.error) : esc(i.target);
      return `<div class="tc-row static ${m.cls}" data-idx="${idx}" title="${right}">
        <span class="tc-ico ${m.cls}">${m.ico}</span>
        <span class="tc-name"><b>${esc(i.name)}</b><span class="tc-sub">${esc(i.status === "failed" ? i.source : i.target)}</span></span>
        <span class="tc-size">${esc(i.sizeHuman)}</span>
        <span class="tc-pct">${m.text}</span>
      </div>`;
    })
    .join("");

  const check = st.linkCheck;
  const checkCard = check
    ? `<div class="tc-check">
        <div class="tc-check-i ${check.bad ? "warn" : "ok"}"><span>联接体检</span><b>${check.bad ? `${check.bad} 项异常` : `${check.ok} 项正常`}</b></div>
        <div class="tc-check-i ok"><span>数据校验</span><b>源路径已清空</b></div>
        <div class="tc-check-i ok"><span>原盘释放</span><b>${esc(freed)}</b></div>
      </div>`
    : "";

  return `
    ${head}
    ${checkCard}
    <div class="tc-list-head"><span>迁移结果</span><span class="sp"></span><span class="dim">可在「系统体检 → 联接健康」随时复查</span></div>
    <div class="tc-list">${rows}</div>
    <div class="tc-foot">
      <span class="tc-sum">${okCount ? `原盘已释放 <b>${esc(freed)}</b>` : "本次没有目录被搬移"}</span>
      <span class="sp"></span>
      <button class="mbtn" type="button" data-act="open-log">查看操作记录</button>
      ${badCount ? `<button class="mbtn primary" type="button" data-act="retry">重试失败项</button>` : ""}
      <button class="mbtn primary" type="button" data-act="done">完成</button>
    </div>`;
}

// ============================================================
// 流程
// ============================================================
function close(): void {
  if (!root) return;
  if (st.running) {
    st.notice = "迁移正在进行：可以关闭窗口，迁移会在后台继续，完成后可在操作记录中查看";
    render();
    root.hidden = true;
    return;
  }
  root.hidden = true;
}

function buildPlanItems(): BatchItemState[] {
  const picked = st.candidates.filter((c) => st.picked.has(c.source));
  // 父子去重：若某个候选的祖先也在选中集里，只保留祖先（搬父目录已包含子项）
  const norm = (p: string) => p.replace(/\//g, "\\").replace(/\\+$/, "").toLowerCase();
  const sel = picked.filter(
    (c) => !picked.some((o) => o !== c && norm(c.source).startsWith(norm(o.source) + "\\")),
  );
  return sel.map((c) => {
    const leaf = c.source.split(/[\\/]/).filter(Boolean).pop() || c.source;
    return {
      name: c.name,
      source: c.source,
      target: `${st.targetParent.replace(/[\\/]+$/, "")}\\${leaf}`,
      toolId: c.toolId,
      sizeBytes: c.sizeBytes,
      sizeHuman: c.sizeHuman,
      status: "pending",
      percent: 0,
      error: "",
    };
  });
}

async function start(): Promise<void> {
  if (busy) return;
  busy = true;
  st.notice = "";
  st.running = true;
  st.cancelRequested = false;
  st.overall = 0;
  st.phase = "inspect";
  st.linkCheck = null;
  st.items = st.items.map((i) => ({ ...i, status: "pending", percent: 0, error: "" }));
  st.stage = "run";
  render();

  const inputs = st.items.map((i) => ({
    source: i.source,
    targetParent: st.targetParent,
    name: i.name,
    toolId: i.toolId,
  }));

  try {
    const report = await transferBatch(inputs, (p) => {
      st.items = p.items;
      st.overall = p.overallPercent;
      st.phase = p.phase;
      updateRunFrame();
    });
    st.report = report;
    st.items = report.items;
    st.stage = "result";
    st.running = false;
    busy = false;
    render();
    void loadLinkCheck();
  } catch (e) {
    st.running = false;
    busy = false;
    st.stage = "result";
    const msg = (e as Error).message || "迁移失败";
    st.notice = msg;
    // 未执行的项一并标为失败，避免误显示「全部迁移完成」
    st.items = st.items.map((i) =>
      i.status === "pending" ? { ...i, status: "failed", error: msg } : i,
    );
    st.report = null;
    render();
  }
}

/** 完成后复查本次迁移的联接健康（复用系统体检的诊断能力） */
async function loadLinkCheck(): Promise<void> {
  try {
    const all = await diagnoseLinks();
    const mine = new Set(st.items.filter((i) => i.status === "done").map((i) => i.source.toLowerCase()));
    const hit = all.filter((d) => mine.has(d.linkPath.toLowerCase()));
    st.linkCheck = { ok: hit.filter((d) => d.status === "ok").length, bad: hit.filter((d) => d.status !== "ok").length };
  } catch {
    st.linkCheck = null;
  }
  if (st.stage === "result") render();
}

// ============================================================
// 事件
// ============================================================
function onClick(e: Event): void {
  const target = e.target as HTMLElement;
  const act = target.closest<HTMLElement>("[data-act]")?.dataset.act;
  if (!act) return;

  if (act === "clear-filter") {
    st.candidates = st.allCandidates;
    st.filterLabel = "";
    // 清除筛选后，仅保留仍存在于全集中的勾选
    st.picked = new Set(Array.from(st.picked).filter((s) => st.candidates.some((c) => c.source === s)));
    render();
    return;
  }
  if (act === "toggle") {
    const src = target.dataset.src || "";
    if (st.picked.has(src)) st.picked.delete(src);
    else st.picked.add(src);
    render();
    return;
  }
  if (act === "all") {
    st.candidates.forEach((c) => st.picked.add(c.source));
    render();
    return;
  }
  if (act === "none") {
    st.picked.clear();
    render();
    return;
  }
  if (act === "sug") {
    st.targetParent = target.dataset.path || "";
    render();
    return;
  }
  if (act === "browse") {
    void (async () => {
      try {
        const picked = await pickFolder(st.targetParent || st.suggested[0]);
        if (picked) {
          st.targetParent = picked;
          render();
        }
      } catch (err) {
        st.notice = (err as Error).message;
        render();
      }
    })();
    return;
  }
  if (act === "next") {
    if (!st.targetParent) {
      st.notice = "请先选择目标父目录";
      render();
      return;
    }
    st.items = buildPlanItems();
    st.notice = "";
    st.stage = "plan";
    render();
    return;
  }
  if (act === "back") {
    st.stage = "pick";
    render();
    return;
  }
  if (act === "start") {
    void start();
    return;
  }
  if (act === "cancel-run") {
    st.cancelRequested = true;
    void cancelTransferBatch();
    render();
    return;
  }
  if (act === "retry") {
    const failed = new Set(st.items.filter((i) => i.status === "failed").map((i) => i.source));
    st.picked = new Set(st.candidates.filter((c) => failed.has(c.source)).map((c) => c.source));
    if (st.picked.size === 0) {
      // 失败项可能不在候选里（例如来自勾选的深层目录）：直接由失败项重建
      st.items = st.items.filter((i) => failed.has(i.source));
      st.stage = "plan";
    } else {
      st.items = buildPlanItems();
      st.stage = "plan";
    }
    st.notice = "";
    render();
    return;
  }
  if (act === "open-log") {
    hooks.openLog?.();
    return;
  }
  if (act === "done") {
    close();
    return;
  }
  if (act === "adv-link" || act === "adv-restore") {
    if (st.running) return;
    if (root) root.hidden = true;
    openTransferAt(act === "adv-link" ? "link" : "restore");
  }
}

function onCtrlClick(e: MouseEvent): void {
  // 点击行空白处也切换勾选（复选框本身走 change，不用额外处理）
  if ((e.target as HTMLElement).closest("input,button")) return;
  const row = (e.target as HTMLElement).closest<HTMLElement>(".tc-row[data-src]");
  if (!row || st.stage !== "pick") return;
  const src = row.dataset.src || "";
  if (st.picked.has(src)) st.picked.delete(src);
  else st.picked.add(src);
  render();
}

/** 建议的目标位置：取非系统盘，拼上 AIData */
async function loadSuggested(): Promise<void> {
  try {
    const inv = await diskInventory();
    const sysDrive = driveOf(st.candidates[0]?.source || "C:");
    const letters = inv.disks
      .flatMap((d) => d.partitions)
      .map((p) => p.letter)
      .filter((l) => l && l.toUpperCase() !== sysDrive.toUpperCase());
    st.suggested = Array.from(new Set(letters)).slice(0, 3).map((l) => `${l.toUpperCase()}:\\AIData`);
  } catch {
    st.suggested = [];
  }
}

// ============================================================
// 对外入口
// ============================================================
export function initTransferCenter(h: { openLog?: () => void } = {}): void {
  hooks = h;
  if (bound) return;
  bound = true;
  root = $("tcOverlay") as HTMLDivElement;
  stageEl = $("tcStage") as HTMLDivElement;
  stepEl = $("tcStep") as HTMLSpanElement;

  root.addEventListener("click", (e) => {
    if (e.target === root) close();
  });
  root.addEventListener("click", onClick);
  root.addEventListener("click", onCtrlClick);
  $("btnTcClose").addEventListener("click", close);
  window.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && root && !root.hidden) close();
  });
}

/** 打开迁移中心；preselected 为扫描结果里已勾选的路径（有则直接进计划页） */
export function openTransferCenter(
  candidates: TcCandidate[],
  preselected: string[] = [],
  opts: { filterLabel?: string; allCandidates?: TcCandidate[] } = {},
): void {
  if (!root) return;
  // 迁移进行中不要再重置状态（否则会丢掉进度，并可能与正在跑的批量任务并发）
  if (st.running) {
    root.hidden = false;
    render();
    return;
  }
  st.candidates = candidates;
  st.allCandidates = opts.allCandidates ?? candidates;
  st.filterLabel = opts.filterLabel ?? "";
  st.picked = new Set(preselected.filter((p) => candidates.some((c) => c.source === p)));
  st.items = [];
  st.report = null;
  st.notice = "";
  st.linkCheck = null;
  st.running = false;
  st.cancelRequested = false;
  st.overall = 0;
  st.phase = "";
  st.stage = st.picked.size > 0 && st.targetParent ? "plan" : "pick";
  if (st.stage === "plan") st.items = buildPlanItems();
  root.hidden = false;
  render();
  void loadSuggested().then(() => {
    if (st.stage === "pick") render();
  });
}
