// 扫描结果 → 树形结构 / 三态勾选 / 统计
import type { ScanItem, ToolInfo } from "./types";

export interface TreeNode {
  key: string;
  item: ScanItem;
  depth: number;
  children: TreeNode[];
  parent: TreeNode | null;
  isTool: boolean;
}

export interface ToolGroup {
  toolId: string;
  toolName: string;
  root: TreeNode;
}

export function isLocked(item: ScanItem): boolean {
  return item.assessment === "danger";
}

function depthOf(purpose: string): number {
  if (!purpose) return 0;
  return purpose.split(" > ").length - 1;
}

function riskOf(items: ScanItem[]): ScanItem["assessment"] {
  if (items.some((i) => i.assessment === "safe")) return "safe";
  if (items.some((i) => i.assessment === "safe-but-check")) return "safe-but-check";
  if (items.some((i) => i.assessment === "warning")) return "warning";
  if (items.some((i) => i.assessment === "unknown")) return "unknown";
  return "danger";
}

/** 按工具分组，并依据 purpose 的 "A > B > C" 层级还原父子关系 */
export function buildGroups(tools: ToolInfo[], items: ScanItem[]): ToolGroup[] {
  const byTool = new Map<string, ScanItem[]>();
  for (const item of items) {
    const list = byTool.get(item.toolId);
    if (list) list.push(item);
    else byTool.set(item.toolId, [item]);
  }

  const groups: ToolGroup[] = [];
  for (const tool of tools) {
    const list = byTool.get(tool.id);
    if (!list || list.length === 0) continue;

    const roots = list.filter((i) => depthOf(i.purpose) === 0);
    const total = roots.reduce((acc, i) => acc + i.sizeBytes, 0);
    const assessment = riskOf(list);

    const rootItem: ScanItem = {
      path: "",
      name: tool.name,
      type: "DIR",
      sizeBytes: total,
      sizeHuman: formatSize(total),
      lastWrite: null,
      daysOld: 0,
      toolId: tool.id,
      parentName: "",
      purpose: "",
      description: null,
      relatedTo: null,
      assessment,
      confidence: "high",
      reason: `该工具下共 ${list.length} 条扫描记录`,
      suggestion: "",
      riskSort: 0,
    };

    const root: TreeNode = {
      key: `tool:${tool.id}`,
      item: rootItem,
      depth: 0,
      children: [],
      parent: null,
      isTool: true,
    };

    const stack: TreeNode[] = [root];
    for (const item of list) {
      let depth = depthOf(item.purpose) + 1;
      if (depth > stack.length) depth = stack.length;
      while (stack.length > depth) stack.pop();
      const parent = stack[stack.length - 1] ?? root;
      const node: TreeNode = {
        key: item.path || `item:${tool.id}:${list.indexOf(item)}`,
        item,
        depth,
        children: [],
        parent,
        isTool: false,
      };
      parent.children.push(node);
      stack.push(node);
    }

    groups.push({ toolId: tool.id, toolName: tool.name, root });
  }
  return groups;
}

export function formatSize(bytes: number): string {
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

export function formatTime(item: ScanItem): string {
  if (!item.lastWrite) return "—";
  const t = new Date(item.lastWrite).getTime();
  if (Number.isNaN(t)) return "—";
  const diff = Date.now() - t;
  if (diff < 0) return "刚刚";
  const minutes = Math.floor(diff / 60000);
  if (minutes < 60) return minutes <= 1 ? "刚刚" : `${minutes} 分钟前`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours} 小时前`;
  const days = Math.floor(hours / 24);
  if (days === 1) return "昨天";
  if (days < 30) return `${days} 天前`;
  return new Date(t).toLocaleDateString("zh-CN");
}

/** 可勾选 = 非工具根节点，且不是 danger 锁定项 */
export function isCheckable(node: TreeNode): boolean {
  return !node.isTool && !isLocked(node.item);
}

export function walk(node: TreeNode, fn: (n: TreeNode) => void): void {
  fn(node);
  for (const c of node.children) walk(c, fn);
}

export function collectCheckable(node: TreeNode): string[] {
  const out: string[] = [];
  walk(node, (n) => {
    if (isCheckable(n)) out.push(n.key);
  });
  return out;
}

export type CheckState = "on" | "off" | "partial";

export function checkState(node: TreeNode, checked: Set<string>): CheckState {
  if (node.isTool) {
    const keys = collectCheckable(node);
    if (keys.length === 0) return "off";
    const on = keys.filter((k) => checked.has(k)).length;
    if (on === 0) return "off";
    return on === keys.length ? "on" : "partial";
  }
  const keys = collectCheckable(node);
  if (keys.length === 0) return checked.has(node.key) ? "on" : "off";
  const on = keys.filter((k) => checked.has(k)).length;
  if (on === 0) return "off";
  return on === keys.length ? "on" : "partial";
}

export function toggleNode(node: TreeNode, next: boolean, checked: Set<string>): void {
  for (const key of collectCheckable(node)) {
    if (next) checked.add(key);
    else checked.delete(key);
  }
}

/** 统计已勾选体积：遇到整棵勾选的节点直接累加，避免父子重复计算 */
export function checkedSize(nodes: TreeNode[], checked: Set<string>): number {
  let total = 0;
  const visit = (node: TreeNode) => {
    if (!isCheckable(node)) {
      for (const c of node.children) visit(c);
      return;
    }
    const state = checkState(node, checked);
    if (state === "on") {
      total += node.item.sizeBytes;
      return;
    }
    if (state === "partial") {
      for (const c of node.children) visit(c);
    }
  };
  for (const n of nodes) visit(n);
  return total;
}

export function checkedCount(nodes: TreeNode[], checked: Set<string>): number {
  let count = 0;
  const visit = (node: TreeNode) => {
    if (isCheckable(node) && checked.has(node.key) && checkState(node, checked) === "on") {
      count += 1;
      return;
    }
    for (const c of node.children) visit(c);
  };
  for (const n of nodes) visit(n);
  return count;
}

export interface Stats {
  scannedTools: number;
  reclaimBytes: number;
  reclaimHuman: string;
  riskCount: number;
  lockedCount: number;
  checkedCount: number;
  itemCount: number;
}

export function computeStats(groups: ToolGroup[], checked: Set<string>): Stats {
  let riskCount = 0;
  let lockedCount = 0;
  let itemCount = 0;
  for (const g of groups) {
    walk(g.root, (n) => {
      if (n.isTool) return;
      itemCount += 1;
      if (n.item.assessment === "danger") {
        lockedCount += 1;
        riskCount += 1;
      } else if (n.item.assessment === "warning") {
        riskCount += 1;
      }
    });
  }
  const roots = groups.map((g) => g.root);
  const size = checkedSize(roots, checked);
  return {
    scannedTools: groups.filter((g) => g.root.children.length > 0).length,
    reclaimBytes: size,
    reclaimHuman: formatSize(size),
    riskCount,
    lockedCount,
    checkedCount: checkedCount(roots, checked),
    itemCount,
  };
}

/** 「只看关联」：保留自身或后代带关联信息的节点 */
export function pruneToRelated(nodes: TreeNode[]): TreeNode[] {
  const kept: TreeNode[] = [];
  for (const node of nodes) {
    const children = pruneToRelated(node.children);
    if (node.item.relatedTo || children.length > 0) {
      kept.push({ ...node, children });
    }
  }
  return kept;
}
