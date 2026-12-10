// 空间搬家：模式A（搬家+建链接）/ 模式B（只建链接）/ 还原
// 界面只做展示与确认，所有校验与执行都在 Rust 后端完成
import { inspectPath, linkExisting, moveWithLink, pickFolder, restoreLink } from "./api";
import { formatSize } from "./tree";
import type { PathInspect, TransferProgress } from "./types";

function el<T extends HTMLElement>(id: string): T {
  const node = document.getElementById(id);
  if (!node) throw new Error(`缺少 DOM 节点 #${id}`);
  return node as T;
}

// 一次性绑定的元素引用
let bound = false;
let busy = false;
let onFinished: (() => void) | null = null;

const dom = {
  overlay: () => el<HTMLDivElement>("transferOverlay"),
  tabMove: () => el<HTMLButtonElement>("tabMove"),
  tabLink: () => el<HTMLButtonElement>("tabLink"),
  tabRestore: () => el<HTMLButtonElement>("tabRestore"),
  panelMove: () => el<HTMLDivElement>("panelMove"),
  panelLink: () => el<HTMLDivElement>("panelLink"),
  panelRestore: () => el<HTMLDivElement>("panelRestore"),
  mvSource: () => el<HTMLInputElement>("mvSource"),
  mvTarget: () => el<HTMLInputElement>("mvTarget"),
  mvInspect: () => el<HTMLDivElement>("mvInspect"),
  mvConfirm: () => el<HTMLDivElement>("mvConfirm"),
  btnStartMove: () => el<HTMLButtonElement>("btnStartMove"),
  lkSource: () => el<HTMLInputElement>("lkSource"),
  lkTarget: () => el<HTMLInputElement>("lkTarget"),
  lkInspect: () => el<HTMLDivElement>("lkInspect"),
  lkConfirm: () => el<HTMLDivElement>("lkConfirm"),
  btnStartLink: () => el<HTMLButtonElement>("btnStartLink"),
  rsLink: () => el<HTMLInputElement>("rsLink"),
  rsInspect: () => el<HTMLDivElement>("rsInspect"),
  rsConfirm: () => el<HTMLDivElement>("rsConfirm"),
  btnStartRestore: () => el<HTMLButtonElement>("btnStartRestore"),
  tprog: () => el<HTMLDivElement>("tprog"),
  tprogText: () => el<HTMLSpanElement>("tprogText"),
  tprogPct: () => el<HTMLSpanElement>("tprogPct"),
  tprogFill: () => el<HTMLElement>("tprogFill"),
  tlog: () => el<HTMLDivElement>("tlog"),
  toast: () => el<HTMLDivElement>("toast"),
};

function toast(message: string): void {
  const node = dom.toast();
  node.textContent = message;
  node.hidden = false;
  requestAnimationFrame(() => node.classList.add("show"));
  window.setTimeout(() => {
    node.classList.remove("show");
    window.setTimeout(() => {
      node.hidden = true;
    }, 220);
  }, 2600);
}

function esc(s: string): string {
  return s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c] as string);
}

/** 追加一行执行日志 */
function logLine(text: string, kind: "ok" | "err" | "info" = "info"): void {
  const box = dom.tlog();
  box.hidden = false;
  const row = document.createElement("div");
  row.className = `tl ${kind}`;
  row.textContent = text;
  box.appendChild(row);
  box.scrollTop = box.scrollHeight;
}

function clearLog(): void {
  const box = dom.tlog();
  box.innerHTML = "";
  box.hidden = true;
}

// ============================================================
// 预检卡片
// ============================================================
interface Row {
  k: string;
  v: string;
  warn?: boolean;
}

function renderInspect(box: HTMLDivElement, rows: Row[], warnings: string[]): void {
  if (rows.length === 0 && warnings.length === 0) {
    box.hidden = true;
    return;
  }
  box.hidden = false;
  box.innerHTML =
    rows
      .map(
        (r) =>
          `<div class="ins-row"><span>${esc(r.k)}</span><b class="${r.warn ? "warn" : ""}">${esc(r.v)}</b></div>`,
      )
      .join("") +
    warnings.map((w) => `<div class="ins-warn">${esc(w)}</div>`).join("");
}

function volumeText(info: PathInspect): string {
  if (!info.volume) return "未知";
  return `${info.volume} ${info.volumeFormat || "未知格式"} · 可用 ${info.freeHuman}`;
}

// ============================================================
// 模式A 预检
// ============================================================
let mvTimer = 0;
let mvSourceInfo: PathInspect | null = null;
let mvTargetInfo: PathInspect | null = null;

function linkFsOk(info: PathInspect): boolean {
  const f = info.volumeFormat.toUpperCase();
  // Windows 需要 NTFS 才能建链接；macOS/Linux 用 POSIX 符号链接
  return f.includes("NTFS") || f.includes("POSIX");
}

async function refreshMove(): Promise<void> {
  const src = dom.mvSource().value.trim();
  const dst = dom.mvTarget().value.trim();
  const warnings: string[] = [];
  const rows: Row[] = [];
  mvSourceInfo = null;
  mvTargetInfo = null;

  if (src) {
    try {
      mvSourceInfo = await inspectPath(src);
    } catch (e) {
      warnings.push(`源目录检测失败：${(e as Error).message}`);
    }
  }
  if (dst) {
    try {
      mvTargetInfo = await inspectPath(dst);
    } catch (e) {
      warnings.push(`目标目录检测失败：${(e as Error).message}`);
    }
  }

  if (mvSourceInfo) {
    if (!mvSourceInfo.exists) warnings.push("源目录不存在，请重新选择");
    else if (mvSourceInfo.isLink) warnings.push("该目录已经是链接，无需再次搬家");
    rows.push({ k: "源体积", v: mvSourceInfo.sizeHuman });
    rows.push({
      k: "源所在卷",
      v: `${mvSourceInfo.volume} ${mvSourceInfo.volumeFormat || "未知格式"}`,
      warn: !linkFsOk(mvSourceInfo),
    });
  }
  if (mvTargetInfo) {
    if (!mvTargetInfo.exists) warnings.push("目标父目录不存在");
    rows.push({ k: "目标所在卷", v: volumeText(mvTargetInfo), warn: !linkFsOk(mvTargetInfo) });
    if (mvSourceInfo && mvSourceInfo.exists && mvTargetInfo.freeBytes < mvSourceInfo.sizeBytes + 100 * 1024 * 1024) {
      warnings.push("目标盘可用空间不足（需大于源体积 + 100 MB）");
    }
  }
  if (!src) warnings.push("请选择要搬走的源目录");
  if (!dst) warnings.push("请选择目标父目录");

  renderInspect(dom.mvInspect(), rows, warnings);
  const ok =
    !busy &&
    !!mvSourceInfo?.exists &&
    !mvSourceInfo.isLink &&
    !!mvTargetInfo?.exists &&
    linkFsOk(mvSourceInfo) &&
    linkFsOk(mvTargetInfo) &&
    mvTargetInfo.freeBytes >= mvSourceInfo.sizeBytes + 100 * 1024 * 1024;
  dom.btnStartMove().disabled = !ok;
}

function scheduleMoveInspect(): void {
  window.clearTimeout(mvTimer);
  mvTimer = window.setTimeout(() => void refreshMove(), 300);
  hideConfirm(dom.mvConfirm());
}

// ============================================================
// 模式B 预检
// ============================================================
let lkTimer = 0;
let lkSourceInfo: PathInspect | null = null;
let lkTargetInfo: PathInspect | null = null;

async function refreshLink(): Promise<void> {
  const src = dom.lkSource().value.trim();
  const dst = dom.lkTarget().value.trim();
  const warnings: string[] = [];
  const rows: Row[] = [];
  lkSourceInfo = null;
  lkTargetInfo = null;

  if (src) {
    try {
      lkSourceInfo = await inspectPath(src);
    } catch (e) {
      warnings.push(`原路径检测失败：${(e as Error).message}`);
    }
  }
  if (dst) {
    try {
      lkTargetInfo = await inspectPath(dst);
    } catch (e) {
      warnings.push(`真实目录检测失败：${(e as Error).message}`);
    }
  }

  if (lkSourceInfo) {
    if (lkSourceInfo.isLink) warnings.push("原路径已经是链接");
    else if (lkSourceInfo.exists && lkSourceInfo.sizeBytes > 0) warnings.push("原路径仍是非空目录，请先用模式A搬家或手动移到目标盘");
    rows.push({ k: "原路径状态", v: lkSourceInfo.exists ? (lkSourceInfo.isLink ? "已是联接" : "存在") : "不存在（可直接建立链接）" });
    rows.push({ k: "原路径所在卷", v: `${lkSourceInfo.volume} ${lkSourceInfo.volumeFormat || "未知格式"}`, warn: !linkFsOk(lkSourceInfo) });
  }
  if (lkTargetInfo) {
    if (!lkTargetInfo.exists) warnings.push("真实数据目录不存在");
    else if (lkTargetInfo.isLink) warnings.push("选择的真实目录本身是链接，请选实际存放数据的位置");
    rows.push({ k: "真实目录体积", v: lkTargetInfo.sizeHuman });
    rows.push({ k: "真实目录所在卷", v: `${lkTargetInfo.volume} ${lkTargetInfo.volumeFormat || "未知格式"}`, warn: !linkFsOk(lkTargetInfo) });
  }
  if (!src) warnings.push("请填写原路径");
  if (!dst) warnings.push("请选择真实数据目录");

  renderInspect(dom.lkInspect(), rows, warnings);
  const ok =
    !busy &&
    !!lkSourceInfo &&
    !lkSourceInfo.isLink &&
    (!lkSourceInfo.exists || lkSourceInfo.sizeBytes === 0) &&
    !!lkTargetInfo?.exists &&
    !lkTargetInfo.isLink &&
    linkFsOk(lkSourceInfo) &&
    linkFsOk(lkTargetInfo);
  dom.btnStartLink().disabled = !ok;
}

function scheduleLinkInspect(): void {
  window.clearTimeout(lkTimer);
  lkTimer = window.setTimeout(() => void refreshLink(), 300);
  hideConfirm(dom.lkConfirm());
}

// ============================================================
// 还原 预检
// ============================================================
let rsTimer = 0;
let rsInfo: PathInspect | null = null;

async function refreshRestore(): Promise<void> {
  const link = dom.rsLink().value.trim();
  const warnings: string[] = [];
  const rows: Row[] = [];
  rsInfo = null;

  if (link) {
    try {
      rsInfo = await inspectPath(link);
    } catch (e) {
      warnings.push(`检测失败：${(e as Error).message}`);
    }
  }
  if (rsInfo) {
    if (!rsInfo.exists) warnings.push("路径不存在");
    else if (!rsInfo.isLink) warnings.push("该路径不是链接，无需还原");
    else {
      rows.push({ k: "真实数据位置", v: rsInfo.linkTarget || "（读取失败）" });
      rows.push({ k: "数据体积", v: rsInfo.sizeHuman });
      rows.push({ k: "原位置所在卷", v: volumeText(rsInfo) });
    }
  }
  if (!link) warnings.push("请选择要还原的链接");

  renderInspect(dom.rsInspect(), rows, warnings);
  dom.btnStartRestore().disabled = !(!busy && rsInfo?.isLink && !!rsInfo.linkTarget);
}

function scheduleRestoreInspect(): void {
  window.clearTimeout(rsTimer);
  rsTimer = window.setTimeout(() => void refreshRestore(), 300);
  hideConfirm(dom.rsConfirm());
}

// ============================================================
// 二次确认
// ============================================================
function hideConfirm(box: HTMLDivElement): void {
  box.hidden = true;
  box.innerHTML = "";
}

function showConfirm(box: HTMLDivElement, message: string, onYes: () => void, yesLabel: string): void {
  box.hidden = false;
  box.innerHTML = `<div class="confirm-msg">${esc(message)}</div>
    <div class="confirm-acts">
      <button class="mbtn" data-confirm="no" type="button">取消</button>
      <button class="mbtn danger" data-confirm="yes" type="button">${esc(yesLabel)}</button>
    </div>`;
  box.querySelector<HTMLButtonElement>('[data-confirm="no"]')?.addEventListener("click", () => hideConfirm(box));
  box.querySelector<HTMLButtonElement>('[data-confirm="yes"]')?.addEventListener("click", () => {
    hideConfirm(box);
    onYes();
  });
}

// ============================================================
// 进度条
// ============================================================
const PHASE_LABEL: Record<TransferProgress["phase"], string> = {
  scan: "统计体积",
  move: "搬移数据",
  link: "建立联接",
  done: "完成",
};

function showProgress(p: TransferProgress): void {
  const box = dom.tprog();
  box.hidden = false;
  const pct = Math.max(0, Math.min(100, Math.round(p.percent)));
  dom.tprogFill().style.width = `${pct}%`;
  dom.tprogPct().textContent = `${pct}%`;
  const speed = p.speed > 0 ? ` · ${formatSize(p.speed)}/s` : "";
  const bytes = p.totalBytes > 0 ? ` · ${formatSize(p.copiedBytes)} / ${formatSize(p.totalBytes)}` : "";
  dom.tprogText().textContent = `${PHASE_LABEL[p.phase] ?? p.phase}${bytes}${speed}`;
}

function resetProgress(): void {
  dom.tprog().hidden = true;
  dom.tprogFill().style.width = "0%";
  dom.tprogPct().textContent = "0%";
  dom.tprogText().textContent = "准备中…";
}

function setBusy(value: boolean): void {
  busy = value;
  for (const btn of [dom.btnStartMove(), dom.btnStartLink(), dom.btnStartRestore()]) {
    btn.disabled = value;
  }
}

// ============================================================
// 执行
// ============================================================
async function runMove(): Promise<void> {
  const src = dom.mvSource().value.trim();
  const dst = dom.mvTarget().value.trim();
  setBusy(true);
  clearLog();
  logLine(`开始搬家：${src}`);
  try {
    const res = await moveWithLink(src, dst, showProgress);
    showProgress({ phase: "done", percent: 100, copiedBytes: res.sizeBytes, totalBytes: res.sizeBytes, speed: 0 });
    logLine(`完成：${res.sizeHuman} 已搬到 ${res.target}`, "ok");
    logLine("原位置已保留链接，软件照常运行", "info");
    toast("搬家完成");
    dom.mvSource().value = "";
    onFinished?.();
  } catch (e) {
    logLine(`失败：${(e as Error).message}`, "err");
    toast("搬家失败，详情见下方日志");
  } finally {
    setBusy(false);
    await refreshMove();
  }
}

async function runLink(): Promise<void> {
  const src = dom.lkSource().value.trim();
  const dst = dom.lkTarget().value.trim();
  setBusy(true);
  clearLog();
  logLine(`建立联接：${src} → ${dst}`);
  try {
    const res = await linkExisting(src, dst);
    logLine(`完成：原路径已指向 ${res.target}（${res.sizeHuman}）`, "ok");
    toast("链接已建立");
    onFinished?.();
  } catch (e) {
    logLine(`失败：${(e as Error).message}`, "err");
    toast("建立链接失败，详情见下方日志");
  } finally {
    setBusy(false);
    await refreshLink();
  }
}

async function runRestore(): Promise<void> {
  const link = dom.rsLink().value.trim();
  setBusy(true);
  clearLog();
  logLine(`开始还原：${link}`);
  try {
    const res = await restoreLink(link, showProgress);
    showProgress({ phase: "done", percent: 100, copiedBytes: res.sizeBytes, totalBytes: res.sizeBytes, speed: 0 });
    logLine(`完成：数据已从 ${res.target} 搬回原位置`, "ok");
    toast("还原完成");
    dom.rsLink().value = "";
    onFinished?.();
  } catch (e) {
    logLine(`失败：${(e as Error).message}`, "err");
    toast("还原失败，详情见下方日志");
  } finally {
    setBusy(false);
    await refreshRestore();
  }
}

// ============================================================
// 标签页 / 打开关闭
// ============================================================
type TabId = "move" | "link" | "restore";

function switchTab(tab: TabId): void {
  const map: Record<TabId, HTMLButtonElement> = {
    move: dom.tabMove(),
    link: dom.tabLink(),
    restore: dom.tabRestore(),
  };
  const panels: Record<TabId, HTMLDivElement> = {
    move: dom.panelMove(),
    link: dom.panelLink(),
    restore: dom.panelRestore(),
  };
  // 执行按钮统一放在对话框底部，切换标签页时同步显隐
  const actions: Record<TabId, HTMLButtonElement> = {
    move: dom.btnStartMove(),
    link: dom.btnStartLink(),
    restore: dom.btnStartRestore(),
  };
  for (const id of ["move", "link", "restore"] as TabId[]) {
    const on = id === tab;
    map[id].classList.toggle("on", on);
    map[id].setAttribute("aria-selected", String(on));
    panels[id].hidden = !on;
    actions[id].hidden = !on;
  }
}

export function openTransfer(): void {
  dom.overlay().hidden = false;
  resetProgress();
  clearLog();
  void refreshMove();
}

/** 从迁移中心跳转到旧面板的指定页签（只建链 / 还原等高级操作） */
export function openTransferAt(tab: "move" | "link" | "restore"): void {
  openTransfer();
  switchTab(tab);
}

/** 从左侧工具行的「转移」入口打开搬家面板，并预填源目录 */
export function openTransferWith(path: string): void {
  openTransfer();
  if (path) {
    dom.mvSource().value = path;
    void refreshMove();
  }
}

export function closeTransfer(): void {
  if (busy) {
    toast("正在执行，请等当前任务结束");
    return;
  }
  dom.overlay().hidden = true;
}

async function pick(input: HTMLInputElement, after: () => void): Promise<void> {
  try {
    const picked = await pickFolder(input.value.trim() || undefined);
    if (picked) {
      input.value = picked;
      after();
    }
  } catch (e) {
    toast((e as Error).message);
  }
}

// ============================================================
// 初始化
// ============================================================
export function initTransfer(handleFinished?: () => void): void {
  onFinished = handleFinished ?? null;
  if (bound) return;
  bound = true;

  el<HTMLButtonElement>("btnCloseTransfer").addEventListener("click", closeTransfer);
  el<HTMLButtonElement>("btnTransferDone").addEventListener("click", closeTransfer);
  dom.overlay().addEventListener("click", (e) => {
    if (e.target === dom.overlay()) closeTransfer();
  });

  dom.tabMove().addEventListener("click", () => switchTab("move"));
  dom.tabLink().addEventListener("click", () => switchTab("link"));
  dom.tabRestore().addEventListener("click", () => switchTab("restore"));

  // 模式A
  el<HTMLButtonElement>("btnPickMvSource").addEventListener("click", () => void pick(dom.mvSource(), scheduleMoveInspect));
  el<HTMLButtonElement>("btnPickMvTarget").addEventListener("click", () => void pick(dom.mvTarget(), scheduleMoveInspect));
  dom.mvSource().addEventListener("input", scheduleMoveInspect);
  dom.mvTarget().addEventListener("input", scheduleMoveInspect);
  dom.btnStartMove().addEventListener("click", () => {
    const dst = dom.mvTarget().value.trim();
    showConfirm(
      dom.mvConfirm(),
      `确认把整个文件夹搬到 ${dst} 下并建立链接？请先完全退出相关软件。`,
      () => void runMove(),
      "确认搬家",
    );
  });

  // 模式B
  el<HTMLButtonElement>("btnPickLkSource").addEventListener("click", () => void pick(dom.lkSource(), scheduleLinkInspect));
  el<HTMLButtonElement>("btnPickLkTarget").addEventListener("click", () => void pick(dom.lkTarget(), scheduleLinkInspect));
  dom.lkSource().addEventListener("input", scheduleLinkInspect);
  dom.lkTarget().addEventListener("input", scheduleLinkInspect);
  dom.btnStartLink().addEventListener("click", () => {
    showConfirm(dom.lkConfirm(), "确认在原路径建立指向真实数据目录的联接？", () => void runLink(), "确认建立");
  });

  // 还原
  el<HTMLButtonElement>("btnPickRsLink").addEventListener("click", () => void pick(dom.rsLink(), scheduleRestoreInspect));
  dom.rsLink().addEventListener("input", scheduleRestoreInspect);
  dom.btnStartRestore().addEventListener("click", () => {
    const info = rsInfo;
    showConfirm(
      dom.rsConfirm(),
      `确认把数据从 ${info?.linkTarget || "新位置"} 搬回原路径并删除联接？`,
      () => void runRestore(),
      "确认还原",
    );
  });
}
