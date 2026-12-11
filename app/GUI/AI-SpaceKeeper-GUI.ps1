# AI SpaceKeeper GUI v1.0 — WinForms 图形界面
# 关键设计：扫描/清理全部在后台 Runspace 执行，UI 线程永不阻塞
# 兼容 x86 / x64 / AnyCPU（PowerShell 5.1）

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
try { [System.Windows.Forms.Application]::EnableVisualStyles() } catch {}

# 自测钩子：AI_CLEANER_FORCE_DPI=1 强制声明 DPI 感知，模拟高缩放屏幕（150%）验证布局
if ($env:AI_CLEANER_FORCE_DPI -eq '1') {
    try {
        Add-Type -Namespace Win32 -Name DpiAware -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();' -ErrorAction SilentlyContinue
        [void][Win32.DpiAware]::SetProcessDPIAware()
    } catch { }
}

# 脚本所在根目录（事件处理器里 $PSScriptRoot 为空，必须在脚本作用域先存下来）
$script:AppRoot = Split-Path $PSScriptRoot -Parent

# 深色标题栏支持（Win10 2004+，失败则忽略）
try {
    Add-Type -Namespace Win32 -Name DarkTitle -MemberDefinition @'
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);
'@
} catch {}

# 通过 bat 启动时隐藏黑色控制台窗口（不影响 WinForms 窗口显示）
if ($env:AI_CLEANER_HIDE_CONSOLE -eq '1') {
    try {
        Add-Type @"
using System;
using System.Runtime.InteropServices;
public class ConsoleHider {
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
}
"@
        $ch = [ConsoleHider]::GetConsoleWindow()
        if ($ch -ne [IntPtr]::Zero) { [void][ConsoleHider]::ShowWindow($ch, 0) }
    } catch {}
}

# 深色菜单渲染器：ContextMenuStrip 默认白底与主题不搭，用 ProfessionalRenderer 重绘。
# 颜色放静态类（编译一次），Apply-Theme 时通过 Set() 更新，再刷 renderer 即可换肤。
Add-Type -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

public static class AiskMenuTheme {
    public static Color Bg = Color.FromArgb(15, 20, 32);
    public static Color Hover = Color.FromArgb(30, 58, 138);
    public static Color Border = Color.FromArgb(42, 53, 80);
    public static Color Text = Color.FromArgb(232, 237, 245);
    public static Color TextDim = Color.FromArgb(148, 163, 184);
    public static Color Accent = Color.FromArgb(59, 130, 246);
    public static void Set(int bgR, int bgG, int bgB, int hR, int hG, int hB,
                           int boR, int boG, int boB, int tR, int tG, int tB,
                           int dR, int dG, int dB, int aR, int aG, int aB) {
        Bg = Color.FromArgb(bgR, bgG, bgB);
        Hover = Color.FromArgb(hR, hG, hB);
        Border = Color.FromArgb(boR, boG, boB);
        Text = Color.FromArgb(tR, tG, tB);
        TextDim = Color.FromArgb(dR, dG, dB);
        Accent = Color.FromArgb(aR, aG, aB);
    }
}

public class AiskMenuColors : ProfessionalColorTable {
    public override Color ToolStripDropDownBackground { get { return AiskMenuTheme.Bg; } }
    public override Color ToolStripBorder { get { return AiskMenuTheme.Bg; } }
    public override Color ImageMarginGradientBegin { get { return AiskMenuTheme.Bg; } }
    public override Color ImageMarginGradientMiddle { get { return AiskMenuTheme.Bg; } }
    public override Color ImageMarginGradientEnd { get { return AiskMenuTheme.Bg; } }
    public override Color MenuBorder { get { return AiskMenuTheme.Border; } }
    public override Color MenuItemBorder { get { return Color.Transparent; } }
    public override Color MenuItemSelected { get { return AiskMenuTheme.Hover; } }
    public override Color MenuItemSelectedGradientBegin { get { return AiskMenuTheme.Hover; } }
    public override Color MenuItemSelectedGradientEnd { get { return AiskMenuTheme.Hover; } }
    public override Color MenuItemPressedGradientBegin { get { return AiskMenuTheme.Hover; } }
    public override Color MenuItemPressedGradientEnd { get { return AiskMenuTheme.Hover; } }
    public override Color SeparatorDark { get { return AiskMenuTheme.Border; } }
    public override Color SeparatorLight { get { return AiskMenuTheme.Border; } }
    public override Color CheckBackground { get { return AiskMenuTheme.Hover; } }
    public override Color CheckSelectedBackground { get { return AiskMenuTheme.Hover; } }
    public override Color CheckPressedBackground { get { return AiskMenuTheme.Hover; } }
}

public class AiskMenuRenderer : ToolStripProfessionalRenderer {
    public AiskMenuRenderer() : base(new AiskMenuColors()) { RoundedEdges = false; }
    static GraphicsPath RoundRect(Rectangle r, int d) {
        GraphicsPath p = new GraphicsPath();
        int dd = d * 2;
        if (r.Width < dd || r.Height < dd) { p.AddRectangle(r); return p; }
        p.AddArc(r.X, r.Y, dd, dd, 180, 90);
        p.AddArc(r.Right - dd, r.Y, dd, dd, 270, 90);
        p.AddArc(r.Right - dd, r.Bottom - dd, dd, dd, 0, 90);
        p.AddArc(r.X, r.Bottom - dd, dd, dd, 90, 90);
        p.CloseFigure();
        return p;
    }
    protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e) {
        Rectangle rc = new Rectangle(Point.Empty, e.Item.Size);
        using (SolidBrush bg = new SolidBrush(AiskMenuTheme.Bg)) { e.Graphics.FillRectangle(bg, rc); }
        ToolStripMenuItem mi = e.Item as ToolStripMenuItem;
        if (mi != null && mi.Selected && mi.Enabled) {
            rc.Inflate(-2, -1);
            GraphicsPath p = RoundRect(rc, 4);
            using (SolidBrush hb = new SolidBrush(AiskMenuTheme.Hover)) { e.Graphics.FillPath(hb, p); }
            p.Dispose();
        }
    }
    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e) {
        e.TextColor = e.Item.Enabled ? AiskMenuTheme.Text : AiskMenuTheme.TextDim;
        base.OnRenderItemText(e);
    }
}
'@ -ReferencedAssemblies @('System.dll', 'System.Drawing', 'System.Windows.Forms') -ErrorAction Stop

# 菜单换肤：把当前主题色喂给渲染器（menuTools / ctxMenu 创建后与 Apply-Theme 里都会调用）
function Set-MenuTheme {
    try {
        [AiskMenuTheme]::Set($T.Bg.R, $T.Bg.G, $T.Bg.B, $T.SelBg.R, $T.SelBg.G, $T.SelBg.B,
            $T.Border.R, $T.Border.G, $T.Border.B, $T.Text.R, $T.Text.G, $T.Text.B,
            $T.TextDim.R, $T.TextDim.G, $T.TextDim.B, $T.Accent.R, $T.Accent.G, $T.Accent.B)
        foreach ($m in @($menuTools, $ctxMenu)) {
            if ($m) {
                $m.Renderer = New-Object AiskMenuRenderer
                [void]$m.Invalidate()
            }
        }
        Log "菜单深色渲染器已应用"
    } catch {
        Log "Set-MenuTheme 失败：$($_.Exception.Message)（菜单回退系统白底）"
    }
}

# 让最后一个「可见」列自动补足客户区宽度，避免表头/行右侧露出原生白块。
# 注意：部分页签在可见列后面追加了 0 宽的隐藏列（只存数据不显示），所以不能直接取 Columns 的最后一列。
function Sync-LvColumns($lv) {
    try {
        $cols = $lv.Columns
        if ($cols.Count -lt 1) { return }
        if ($lv.Tag -isnot [hashtable]) { $lv.Tag = @{} }
        if ($lv.Tag['_colSync']) { return }
        $client = $lv.ClientSize.Width
        if ($client -le 0) { return }
        $last = -1
        for ($i = ($cols.Count - 1); $i -ge 0; $i--) {
            if ($cols[$i].Width -gt 0) { $last = $i; break }
        }
        if ($last -lt 0) { return }
        $sum = 0
        for ($i = 0; $i -lt $cols.Count; $i++) {
            if ($i -ne $last) { $sum += $cols[$i].Width }
        }
        $want = $client - $sum
        if ($want -lt 40) { $want = 40 }
        if ($cols[$last].Width -eq $want) { return }
        # 改列宽可能再次触发 Resize，加个重入锁避免死循环
        $lv.Tag['_colSync'] = $true
        try { $cols[$last].Width = $want }
        finally { $lv.Tag['_colSync'] = $false }
    } catch { }
}

# TabControl 的系统页签条只在页签项范围内绘制，右侧空白和底部描边会露出系统灰白底。
# 保持紧凑页签宽度不变，用同色面板盖住右侧空白和底部描边（选中页签的下划线区域留空）。
function Add-TabStripMask($tabs, $dlg) {
    $tabs.Name = 'companionTabs'
    $mask = New-Object System.Windows.Forms.Panel
    $mask.Name = 'companionTabMask'
    $mask.BackColor = $T.Bg
    $lineL = New-Object System.Windows.Forms.Panel
    $lineL.Name = 'companionTabLineL'
    $lineL.BackColor = $T.Border
    $lineR = New-Object System.Windows.Forms.Panel
    $lineR.Name = 'companionTabLineR'
    $lineR.BackColor = $T.Border
    foreach ($c in @($mask, $lineL, $lineR)) {
        $dlg.Controls.Add($c)
        $c.BringToFront()
    }
    $dlg.Add_Shown({ Update-TabStripMask $this })
    $dlg.Add_Resize({ Update-TabStripMask $this })
    $tabs.Add_SelectedIndexChanged({
        $f = $this.FindForm()
        if ($f) { Update-TabStripMask $f }
    })
}

# 按当前页签布局重新摆放遮罩，选中页签下方保留强调色下划线
function Update-TabStripMask($form) {
    try {
        $t = $form.Controls | Where-Object { $_.Name -eq 'companionTabs' } | Select-Object -First 1
        $m = $form.Controls | Where-Object { $_.Name -eq 'companionTabMask' } | Select-Object -First 1
        $ll = $form.Controls | Where-Object { $_.Name -eq 'companionTabLineL' } | Select-Object -First 1
        $lr = $form.Controls | Where-Object { $_.Name -eq 'companionTabLineR' } | Select-Object -First 1
        if (-not ($t -and $m -and $ll -and $lr)) { return }
        if ($t.TabPages.Count -lt 1) { return }
        $last = $t.GetTabRect($t.TabPages.Count - 1)
        if ($last.Width -le 0) { return }
        $m.Left = $t.Left + $last.Right + 1
        $m.Top = $t.Top
        $m.Width = [Math]::Max(0, ($t.Left + $t.Width) - $m.Left)
        $m.Height = $last.Bottom
        $sel = $t.GetTabRect($t.SelectedIndex)
        $lineTop = $t.Top + $last.Bottom - 2
        $ll.Left = $t.Left
        $ll.Top = $lineTop
        $ll.Width = [Math]::Max(0, $sel.Left)
        $ll.Height = 4
        $lr.Left = $t.Left + $sel.Right
        $lr.Top = $lineTop
        $lr.Width = [Math]::Max(0, $t.Width - $sel.Right)
        $lr.Height = 4
    } catch { }
}

# 统一美化弹窗 ListView：深色自绘表头与行（体检 / Skill 推荐弹窗用；原生白表头与深色主题不搭）
function Set-LvStyle($lv) {
    $lv.OwnerDraw = $true
    # 双缓冲：消除 hover 增量重绘时的系统擦除闪烁（DoubleBuffered 为 protected，反射开启）
    try {
        $pb = $lv.GetType().GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'Instance,NonPublic')
        if ($pb) { $pb.SetValue($lv, $true, $null) }
    } catch { }
    # hover 追踪：实验证实 OwnerDraw 重绘的 ItemState 不含 Hot 标志（恒为 False），
    # 且 Windows 对 hot 行只做脏区增量重绘（DrawSubItem 仅触发首列），部分列停留在系统
    # hot 样式帧上 → 用户看到「hover 后文字消失、移开才恢复」。因此用 MouseMove 自行
    # 追踪悬停行，变化时失效整行逼出完整重绘（全部列的 DrawSubItem 都会触发）。
    if (-not $script:lvHoverState) { $script:lvHoverState = @{} }
    $script:lvHoverState[$lv] = -1
    $lv.Add_MouseMove({
        param($s, $e)
        $it = $s.GetItemAt($e.X, $e.Y)
        $idx = if ($it) { $it.Index } else { -1 }
        $cur = $script:lvHoverState[$s]
        if ($idx -ne $cur) {
            if ($cur -ge 0 -and $cur -lt $s.Items.Count) { $s.Invalidate($s.Items[$cur].Bounds) }
            if ($idx -ge 0 -and $it) { $s.Invalidate($it.Bounds) }
            $script:lvHoverState[$s] = $idx
        }
    })
    $lv.Add_MouseLeave({
        param($s, $e)
        $cur = $script:lvHoverState[$s]
        if ($cur -ge 0 -and $cur -lt $s.Items.Count) { $s.Invalidate($s.Items[$cur].Bounds) }
        $script:lvHoverState[$s] = -1
    })
    # Resize 可能早于本函数绑定（控件先加入容器完成了布局），因此额外在句柄创建后补一次
    $lv.Add_Resize({ Sync-LvColumns $this })
    $lv.Add_HandleCreated({
        try {
            $ref = $this
            [void]$ref.BeginInvoke([System.Windows.Forms.MethodInvoker]{ Sync-LvColumns $ref })
        } catch { }
    })
    $lv.Add_DrawColumnHeader({
        param($s, $e)
        # 列总宽不满时的右侧空白区也走本事件，e.Header 为 null，同样填深色避免白块
        $b = New-Object System.Drawing.SolidBrush($T.Surface2)
        $e.Graphics.FillRectangle($b, $e.Bounds)
        $b.Dispose()
        if (-not $e.Header) { return }
        $r = [System.Drawing.Rectangle]::new(($e.Bounds.X + 6), $e.Bounds.Y, [Math]::Max(10, ($e.Bounds.Width - 8)), $e.Bounds.Height)
        [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $e.Header.Text, $fontSmall, $r, $T.TextDim,
            ([System.Windows.Forms.TextFormatFlags]::Left -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix))
        $p = New-Object System.Drawing.Pen($T.Border)
        $e.Graphics.DrawLine($p, $e.Bounds.Left, ($e.Bounds.Bottom - 1), $e.Bounds.Right, ($e.Bounds.Bottom - 1))
        $p.Dispose()
        # 最后一列右侧的像素级空隙也补深色（不同 DPI 下表头宽度可能比客户区少 1-2px）
        $lastVisible = -1
        for ($i = ($s.Columns.Count - 1); $i -ge 0; $i--) {
            if ($s.Columns[$i].Width -gt 0) { $lastVisible = $i; break }
        }
        if ($e.ColumnIndex -eq $lastVisible) {
            $gap = $s.ClientSize.Width - $e.Bounds.Right
            if ($gap -gt 0) {
                $b2 = New-Object System.Drawing.SolidBrush($T.Surface2)
                $e.Graphics.FillRectangle($b2, $e.Bounds.Right, $e.Bounds.Top, $gap, $e.Bounds.Height)
                $b2.Dispose()
            }
        }
    })
    $lv.Add_DrawItem({
        param($s, $e)
        if ($e.ItemIndex -lt 0) { return }
        $sel = (($e.State -band [System.Windows.Forms.ListViewItemStates]::Selected) -ne 0)
        $hov = ($script:lvHoverState[$s] -eq $e.ItemIndex)
        $b = New-Object System.Drawing.SolidBrush($(if ($sel) { $T.SelBg } elseif ($hov) { $T.ScanBg } else { $T.Surface2 }))
        $e.Graphics.FillRectangle($b, $e.Bounds)
        $b.Dispose()
    })
    $lv.Add_DrawSubItem({
        param($s, $e)
        $sel = (($e.ItemState -band [System.Windows.Forms.ListViewItemStates]::Selected) -ne 0)
        $hov = ($script:lvHoverState[$s] -eq $e.Item.Index)
        $b = New-Object System.Drawing.SolidBrush($(if ($sel) { $T.SelBg } elseif ($hov) { $T.ScanBg } else { $T.Surface2 }))
        $e.Graphics.FillRectangle($b, $e.Bounds)
        $b.Dispose()
        $txt = $(if ($e.SubItem) { $e.SubItem.Text } else { '' })
        $col = $(if ($sel) { [System.Drawing.Color]::White } elseif ($e.SubItem) { $e.SubItem.ForeColor } else { $e.Item.ForeColor })
        # hover 重绘路径下 SubItem.ForeColor 可能返回空色（A=0），画出来文字不可见；兜底到行色/正文色
        if ($col.IsEmpty) {
            $col = $(if ($e.Item -and -not $e.Item.ForeColor.IsEmpty) { $e.Item.ForeColor } else { $T.Text })
        }
        $r = [System.Drawing.Rectangle]::new(($e.Bounds.X + 6), $e.Bounds.Y, [Math]::Max(10, ($e.Bounds.Width - 8)), $e.Bounds.Height)
        [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $txt, $fontBase, $r, $col,
            ([System.Windows.Forms.TextFormatFlags]::Left -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix))
    })
}

# ============ 0. 日志 ============
$logFile = Join-Path $PSScriptRoot "gui-debug.log"
"=== GUI Start $(Get-Date) ===" | Out-File $logFile -Encoding UTF8 -Force
function Log($msg) { "$(Get-Date -Format 'HH:mm:ss') $msg" | Out-File $logFile -Append -Encoding UTF8 }

# 布局自检：把对话框的真实 DPI 缩放、客户区尺寸、按钮栏与按钮实际坐标写入日志，
# 用于和用户屏幕上的实际渲染逐项核对（避免只看截图"觉得对了"就交付）
function Log-DlgDiag([string]$name, $dlg, $foot, $buttons) {
    try {
        $parts = @()
        foreach ($b in $buttons) { $parts += ("{0}=[{1},{2},{3},{4}]" -f $b.Text, $b.Left, $b.Top, $b.Width, $b.Height) }
        # 窗口实际 DPI：96 表示进程未声明 DPI 感知（被系统整体位图拉伸），144 表示 150% 原生渲染
        $wdpi = 0
        try { $gg = [System.Drawing.Graphics]::FromHwnd($dlg.Handle); $wdpi = $gg.DpiX; $gg.Dispose() } catch { }
        Log ("DIAG {0} winDpi={1} dpiScale={2} client={3}x{4} size={5}x{6} foot={7} {8}" -f `
            $name, $wdpi, $script:DpiScale, $dlg.ClientSize.Width, $dlg.ClientSize.Height, `
            $dlg.Width, $dlg.Height, $foot.Height, ($parts -join ' '))
    } catch { Log "DIAG error: $($_.Exception.Message)" }
}

try {

# ============ 全局异常捕获 ============
# UI 线程未处理异常 → 写入日志 + 友好提示，避免弹出 .NET 原始错误框
$script:crashLog = Join-Path $PSScriptRoot "gui-debug.log"
try {
    [System.Windows.Forms.Application]::SetUnhandledExceptionMode(
        [System.Windows.Forms.UnhandledExceptionMode]::CatchException)
    [System.Windows.Forms.Application]::add_ThreadException({
        param($sender, $evt)
        $ex = $evt.Exception
        $txt = "=== $(Get-Date -Format 'HH:mm:ss') [UI ThreadException] ===`r`n" + $ex.ToString()
        if ($ex.InnerException) { $txt += "`r`n--- Inner ---`r`n" + $ex.InnerException.ToString() }
        try { $txt | Out-File -LiteralPath $script:crashLog -Append -Encoding UTF8 } catch {}
        [void][System.Windows.Forms.MessageBox]::Show(
            "操作失败，详细信息已写入 GUI\gui-debug.log：`r`n`r`n$($ex.Message)",
            "AI SpaceKeeper", [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Warning)
    })
    [AppDomain]::CurrentDomain.add_UnhandledException({
        param($sender, $evt)
        try {
            "=== $(Get-Date -Format 'HH:mm:ss') [AppDomain Unhandled] ===`r`n$($evt.ExceptionObject)" |
                Out-File -LiteralPath $script:crashLog -Append -Encoding UTF8
        } catch {}
    })
} catch { }

# ============ 0.5 单实例检测 ============
# 注意：单实例互斥由 Launcher.exe 的全局 Mutex 全权负责！
# 这里【绝对不能】检测 "AI-SpaceKeeper" 进程名 —— GUI 就是被它启动的，
# 检测它必然命中 Launcher 自己 → 误判"已在运行" → 主窗口永远无法启动（血泪教训）
# 只兜底"用户直接跑 GUI.ps1 且已有一个 GUI 窗口"的场景
try {
    $guiProc = Get-Process -Name "powershell" -ErrorAction SilentlyContinue |
                Where-Object { $_.MainWindowTitle -match "AI SpaceKeeper" -and $_.Id -ne $PID }
    if ($guiProc) {
        Log "单实例：检测到已有 GUI 实例（PID=$($guiProc.Id -join ','))，激活它并退出"
        # 尝试把已有窗口拉到前台，而不是弹窗
        try {
            Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class AISKActivate {
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
}
'@ -ErrorAction SilentlyContinue
            foreach ($gp in $guiProc) {
                if ($gp.MainWindowHandle -ne 0) {
                    [void][AISKActivate]::ShowWindow($gp.MainWindowHandle, 9)  # SW_RESTORE
                    [void][AISKActivate]::SetForegroundWindow($gp.MainWindowHandle)
                }
            }
        } catch { }
        return
    }
    Log "单实例：启动干净（无其他 GUI 实例）"
} catch {
    Log "单实例检测异常（放开门槛）：$($_.Exception.Message)"
}

# ============ 1. 加载后端模块 ============
Log "PSScriptRoot = $PSScriptRoot"
$modulePath = Join-Path (Split-Path $PSScriptRoot -Parent) "SpaceKeeper.psd1"
Log "模块路径：$modulePath"

if (-not (Test-Path -LiteralPath $modulePath)) {
    [System.Windows.Forms.MessageBox]::Show("找不到模块：$modulePath", "启动失败",
        [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
    return
}

Import-Module $modulePath -Force -DisableNameChecking -ErrorAction Stop
Log "模块加载成功"

foreach ($fn in @('Get-AIToolDatabase', 'Scan-AIToolStorage', 'Clear-AIToolCache')) {
    if (-not (Get-Command -Name $fn -ErrorAction SilentlyContinue)) {
        [System.Windows.Forms.MessageBox]::Show("缺函数：$fn", "启动失败",
            [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        return
    }
}

# ============ 1.5 应用设置 ============
$script:SettingsPath = Join-Path $script:AppRoot "Data\settings.json"
$script:Settings = @{ theme = 'deep_design'; autoScanOnStart = $false; checkUpdateOnStart = $true; checkToolDbOnStart = $true }
if (Test-Path -LiteralPath $script:SettingsPath) {
    try {
        $s = Get-Content -LiteralPath $script:SettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($s.PSObject.Properties['theme'] -and $s.theme) { $script:Settings.theme = [string]$s.theme }
        if ($s.PSObject.Properties['autoScanOnStart']) { $script:Settings.autoScanOnStart = [bool]$s.autoScanOnStart }
        if ($s.PSObject.Properties['checkUpdateOnStart']) { $script:Settings.checkUpdateOnStart = [bool]$s.checkUpdateOnStart }
        if ($s.PSObject.Properties['checkToolDbOnStart']) { $script:Settings.checkToolDbOnStart = [bool]$s.checkToolDbOnStart }
    } catch { }
}
function Save-AppSettings {
    try {
        $json = $script:Settings | ConvertTo-Json -Depth 4
        [System.IO.File]::WriteAllText($script:SettingsPath, $json, (New-Object System.Text.UTF8Encoding($true)))
    } catch { }
}

# 版本号：读随包 version.json（缺失时回退 0.0.0，保证关于页/检测更新可正常显示）
$script:AppVersion = '0.0.0'
try {
    $verFile = Join-Path $script:AppRoot 'version.json'
    if (Test-Path -LiteralPath $verFile) {
        $vj = Get-Content -LiteralPath $verFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($vj.PSObject.Properties['version'] -and $vj.version) { $script:AppVersion = [string]$vj.version }
    }
} catch { }
Log "AppVersion = $script:AppVersion"

# ============ 2. 主题（皮肤）/ 字体 / 工具函数 ============
# 每个主题定义完整调色板；切换时通过颜色映射刷新全部控件
$script:ThemeDefs = @{
    # ===== 护眼主题（低饱和柔光） =====
    deep = @{
        name = '墨夜'
        Bg = 24, 24, 30;       Surface = 32, 32, 39;    Surface2 = 43, 43, 52;  Border = 54, 54, 66
        Text = 232, 232, 238;  TextDim = 138, 138, 152
        Accent = 92, 166, 255; AccentBg = 56, 104, 178
        Safe = 84, 200, 124;   Check = 226, 192, 92;    Warn = 234, 142, 92
        Danger = 236, 88, 88;  DangerBg = 148, 56, 60
        SelBg = 44, 72, 116;   ScanBg = 58, 58, 70;     Tri = 150, 156, 172
        CkFill = 52, 52, 64;   CkBorder = 124, 124, 144
        CkFill2 = 46, 46, 56;  CkBorder2 = 80, 80, 94;  CkDash = 120, 120, 138
        Hover1 = 72, 128, 210; Hover2 = 46, 88, 152
        HoverD1 = 176, 68, 72; HoverD2 = 122, 44, 48
        HoverG1 = 54, 54, 66;  HoverG2 = 38, 38, 46
        DarkTitle = 1
    }
    obsidian = @{
        name = '暖檀'
        Bg = 18, 18, 19;       Surface = 26, 26, 27;    Surface2 = 37, 37, 39;  Border = 51, 51, 54
        Text = 236, 233, 226;  TextDim = 136, 132, 124
        Accent = 236, 168, 88; AccentBg = 156, 106, 40
        Safe = 118, 202, 140;  Check = 226, 192, 92;    Warn = 234, 142, 92
        Danger = 240, 94, 94;  DangerBg = 150, 58, 58
        SelBg = 94, 64, 26;    ScanBg = 50, 50, 52;     Tri = 148, 142, 130
        CkFill = 48, 48, 50;   CkBorder = 122, 118, 110
        CkFill2 = 42, 42, 44;  CkBorder2 = 78, 76, 72;  CkDash = 116, 112, 104
        Hover1 = 190, 130, 58; Hover2 = 126, 84, 34
        HoverD1 = 182, 66, 68; HoverD2 = 126, 44, 46
        HoverG1 = 50, 50, 52;  HoverG2 = 34, 34, 36
        DarkTitle = 1
    }
    aurora = @{
        name = '苔青'
        Bg = 15, 24, 27;       Surface = 23, 35, 38;    Surface2 = 33, 48, 52;  Border = 46, 64, 68
        Text = 224, 240, 240;  TextDim = 124, 152, 154
        Accent = 82, 210, 196; AccentBg = 36, 122, 114
        Safe = 96, 206, 150;   Check = 226, 196, 96;    Warn = 236, 150, 96
        Danger = 240, 96, 96;  DangerBg = 146, 58, 58
        SelBg = 26, 92, 86;    ScanBg = 42, 60, 64;     Tri = 148, 174, 174
        CkFill = 40, 58, 62;   CkBorder = 116, 152, 154
        CkFill2 = 34, 50, 54;  CkBorder2 = 72, 100, 104; CkDash = 106, 142, 144
        Hover1 = 52, 172, 160; Hover2 = 30, 112, 104
        HoverD1 = 182, 66, 68; HoverD2 = 126, 44, 46
        HoverG1 = 46, 64, 68;  HoverG2 = 31, 45, 48
        DarkTitle = 1
    }
    daylight = @{
        name = '素白（浅色）'
        Bg = 245, 246, 248;    Surface = 255, 255, 255; Surface2 = 240, 242, 245; Border = 214, 218, 224
        Text = 32, 36, 42;     TextDim = 122, 128, 138
        Accent = 28, 118, 218; AccentBg = 28, 118, 218
        Safe = 22, 134, 86;    Check = 172, 124, 16;    Warn = 194, 100, 30
        Danger = 206, 50, 50;  DangerBg = 220, 72, 72
        SelBg = 52, 120, 210;  ScanBg = 228, 232, 238;  Tri = 148, 154, 162
        CkFill = 250, 250, 252; CkBorder = 132, 140, 152
        CkFill2 = 242, 243, 246; CkBorder2 = 172, 178, 188; CkDash = 150, 156, 164
        Hover1 = 54, 140, 230; Hover2 = 18, 90, 174
        HoverD1 = 232, 88, 88; HoverD2 = 184, 52, 52
        HoverG1 = 232, 234, 238; HoverG2 = 219, 223, 229
        DarkTitle = 0
    }
    # ===== 标准主题（鲜明高对比） =====
    deep_design = @{
        name = '星海（默认）'
        Bg = 10, 14, 26;       Surface = 15, 20, 32;    Surface2 = 22, 28, 44;  Border = 42, 53, 80
        Text = 232, 237, 245;  TextDim = 148, 163, 184
        Accent = 59, 130, 246; AccentBg = 37, 99, 235
        Safe = 16, 185, 129;   Check = 245, 158, 11;    Warn = 249, 115, 22
        Danger = 239, 68, 68;  DangerBg = 185, 28, 28
        SelBg = 30, 58, 138;   ScanBg = 35, 44, 66;     Tri = 130, 144, 168
        CkFill = 30, 38, 56;   CkBorder = 90, 105, 128
        CkFill2 = 26, 32, 48;  CkBorder2 = 70, 82, 102;  CkDash = 110, 124, 148
        Hover1 = 59, 130, 246; Hover2 = 29, 78, 216
        HoverD1 = 220, 38, 38; HoverD2 = 153, 27, 27
        HoverG1 = 30, 38, 56;  HoverG2 = 22, 28, 44
        DarkTitle = 1
    }
    obsidian_design = @{
        name = '琥珀'
        Bg = 20, 16, 10;       Surface = 26, 20, 8;     Surface2 = 34, 26, 14;  Border = 61, 46, 26
        Text = 245, 230, 211;  TextDim = 184, 168, 136
        Accent = 245, 158, 11; AccentBg = 217, 119, 6
        Safe = 132, 204, 22;   Check = 245, 158, 11;    Warn = 255, 140, 66
        Danger = 220, 38, 38;  DangerBg = 185, 28, 28
        SelBg = 120, 53, 15;   ScanBg = 45, 36, 22;     Tri = 160, 140, 110
        CkFill = 40, 32, 18;   CkBorder = 110, 102, 78
        CkFill2 = 34, 28, 16;  CkBorder2 = 80, 70, 52;  CkDash = 120, 110, 88
        Hover1 = 251, 191, 36; Hover2 = 180, 83, 9
        HoverD1 = 239, 68, 68; HoverD2 = 153, 27, 27
        HoverG1 = 40, 32, 18;  HoverG2 = 30, 24, 14
        DarkTitle = 1
    }
    aurora_design = @{
        name = '极光'
        Bg = 5, 15, 13;        Surface = 10, 26, 22;    Surface2 = 14, 34, 28;  Border = 30, 64, 53
        Text = 212, 245, 232;  TextDim = 127, 191, 168
        Accent = 16, 185, 129; AccentBg = 5, 150, 105
        Safe = 16, 185, 129;   Check = 251, 191, 36;    Warn = 20, 232, 160
        Danger = 248, 113, 113; DangerBg = 185, 45, 45
        SelBg = 6, 95, 70;     ScanBg = 18, 42, 35;     Tri = 140, 180, 165
        CkFill = 16, 38, 31;   CkBorder = 90, 140, 125
        CkFill2 = 12, 32, 26;  CkBorder2 = 70, 110, 98; CkDash = 100, 145, 132
        Hover1 = 52, 211, 153; Hover2 = 4, 120, 87
        HoverD1 = 252, 165, 165; HoverD2 = 190, 60, 60
        HoverG1 = 18, 42, 35;  HoverG2 = 12, 32, 26
        DarkTitle = 1
    }
    daylight_design = @{
        name = '晴空（浅色）'
        Bg = 240, 242, 245;    Surface = 255, 255, 255; Surface2 = 232, 235, 240; Border = 184, 192, 204
        Text = 26, 35, 50;     TextDim = 71, 85, 105
        Accent = 37, 99, 235;  AccentBg = 37, 99, 235
        Safe = 5, 150, 105;    Check = 217, 119, 6;     Warn = 8, 145, 178
        Danger = 220, 38, 38;  DangerBg = 220, 38, 38
        SelBg = 219, 234, 254; ScanBg = 226, 232, 240;  Tri = 100, 116, 139
        CkFill = 250, 250, 252; CkBorder = 132, 140, 152
        CkFill2 = 242, 243, 246; CkBorder2 = 172, 178, 188; CkDash = 150, 156, 164
        Hover1 = 59, 130, 246; Hover2 = 29, 78, 216
        HoverD1 = 239, 68, 68; HoverD2 = 185, 28, 28
        HoverG1 = 232, 235, 240; HoverG2 = 220, 225, 232
        DarkTitle = 0
    }
}

function New-Palette($def) {
    $p = @{}
    foreach ($k in $def.Keys) {
        if ($k -eq 'name') { continue }
        $rgb = $def[$k]
        $p[$k] = [System.Drawing.Color]::FromArgb([int]$rgb[0], [int]$rgb[1], [int]$rgb[2])
    }
    return $p
}

$T = New-Palette $script:ThemeDefs[$script:Settings.theme]
if (-not $T) { $T = New-Palette $script:ThemeDefs['deep_design'] }
$script:ActiveTheme = if ($script:ThemeDefs[$script:Settings.theme]) { $script:Settings.theme } else { 'deep_design' }
$script:DarkTitleValue = if ($script:ThemeDefs[$script:ActiveTheme].DarkTitle) { [int]$script:ThemeDefs[$script:ActiveTheme].DarkTitle } else { 1 }

# 字号阶梯与新版（Tauri）统一：12/14/16/18px（pt = px * 3/4，96 DPI）
$fontBase  = New-Object System.Drawing.Font("Microsoft YaHei UI", 10.5)                                # 14px 正文/按钮/表格
$fontSmall = New-Object System.Drawing.Font("Microsoft YaHei UI", 9)                                   # 12px 辅助/备注
$fontBold  = New-Object System.Drawing.Font("Microsoft YaHei UI", 10.5, [System.Drawing.FontStyle]::Bold) # 14px 加粗正文
$fontTitle = New-Object System.Drawing.Font("Microsoft YaHei UI", 13.5, [System.Drawing.FontStyle]::Bold) # 18px 主标题
$fontH2    = New-Object System.Drawing.Font("Microsoft YaHei UI", 12, [System.Drawing.FontStyle]::Bold)   # 16px 区块标题
$fontMono  = New-Object System.Drawing.Font("Consolas", 9)                                             # 12px 路径/等宽

# 按「文字实际宽度 + 左右内边距」算按钮宽度：不写死宽度，文字变长不会被截断，也不会留一大块空白
function Measure-BtnWidth([string]$text, $btn) {
    $dpi = if ($script:DpiScale) { [double]$script:DpiScale } else { 1.0 }
    $padX = [int](15 * $dpi)
    $font = if ($btn -and $btn.Font) { $btn.Font } else { $fontBase }
    $tw = [System.Windows.Forms.TextRenderer]::MeasureText($text, $font).Width
    $iconW = 0
    if ($btn -and $btn.Image) { $iconW = $btn.Image.Width + [int](6 * $script:DpiScale) }
    return [int]($tw + $iconW + $padX * 2)
}

function New-Btn([string]$text, [string]$kind, [int]$width) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text
    $b.Font = $fontBase
    if ($width -le 0) { $width = Measure-BtnWidth $text $b }   # 0/负数 = 按内容自适应
    $b.Size = New-Object System.Drawing.Size($width, 34)
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.FlatAppearance.BorderSize = 0
    $b.Font = $fontBase
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.UseVisualStyleBackColor = $false
    $b.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $b.Padding = New-Object System.Windows.Forms.Padding(6, 0, 6, 0)
    $b.Tag = $kind   # 存 kind 标记，主题切换时强制重设视觉属性
    switch ($kind) {
        'primary' {
            $b.BackColor = $T.AccentBg
            $b.ForeColor = [System.Drawing.Color]::White
            $b.FlatAppearance.BorderSize = 0
            $b.FlatAppearance.BorderColor = $T.Accent
            $b.FlatAppearance.MouseOverBackColor = $T.Hover1
            $b.FlatAppearance.MouseDownBackColor = $T.Hover2
        }
        'danger' {
            $b.BackColor = $T.DangerBg
            $b.ForeColor = [System.Drawing.Color]::White
            $b.FlatAppearance.BorderSize = 0
            $b.FlatAppearance.BorderColor = $T.Danger
            $b.FlatAppearance.MouseOverBackColor = $T.HoverD1
            $b.FlatAppearance.MouseDownBackColor = $T.HoverD2
        }
        'ghost' {
            $b.BackColor = $T.Surface2
            $b.ForeColor = $T.Text
            $b.FlatAppearance.BorderSize = 1
            $b.FlatAppearance.BorderColor = $T.Border
            $b.FlatAppearance.MouseOverBackColor = $T.HoverG1
            $b.FlatAppearance.MouseDownBackColor = $T.HoverG2
        }
        default {
            $b.BackColor = $T.Surface2
            $b.ForeColor = $T.Text
            $b.FlatAppearance.BorderSize = 1
            $b.FlatAppearance.BorderColor = $T.Border
            $b.FlatAppearance.MouseOverBackColor = $T.HoverG1
            $b.FlatAppearance.MouseDownBackColor = $T.HoverG2
        }
    }
    # WinForms FlatStyle Flat 按钮有两个渲染坑：
    # 1) Enabled=$false 时强制用 SystemColors.GrayText 画文字，忽略 ForeColor
    # 2) FlatStyle Flat 下 ForeColor 偶尔不被正确应用（系统视觉样式干扰）
    # 解决：挂 Paint 事件用 TextRenderer 强制重绘文字，背景/边框仍交给系统（保留 hover 效果）
    $b.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $r = $s.ClientRectangle
        # 先画一层 BackColor 覆盖掉系统可能用错误颜色画的文字
        # （FlatStyle Flat hover 时系统会临时改 BackColor 再触发 Paint，所以 $s.BackColor 是正确值）
        $bgBrush = New-Object System.Drawing.SolidBrush($s.BackColor)
        $g.FillRectangle($bgBrush, $r)
        $bgBrush.Dispose()
        # 重绘边框
        if ($s.FlatAppearance.BorderSize -gt 0) {
            $pen = New-Object System.Drawing.Pen($s.FlatAppearance.BorderColor, $s.FlatAppearance.BorderSize)
            $g.DrawRectangle($pen, 0, 0, $r.Width - 1, $r.Height - 1)
            $pen.Dispose()
        }
        # 确定文字颜色
        if ($s.Enabled) {
            $textColor = $s.ForeColor
        } else {
            # 禁用态：ForeColor × 0.65，比正常稍暗但远清晰于 GrayText
            $fc = $s.ForeColor
            $textColor = [System.Drawing.Color]::FromArgb(
                [Math]::Min(255, [int]($fc.R * 0.65)),
                [Math]::Min(255, [int]($fc.G * 0.65)),
                [Math]::Min(255, [int]($fc.B * 0.65)))
        }
        $flags = [System.Windows.Forms.TextFormatFlags]::HorizontalCenter -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter
        # 带图标的按钮：自行把「图标 + 文字」作为一个整体水平居中，图标按客户区高度垂直居中。
        # 为什么不用 TextImageRelation：上面的 FillRectangle 会覆盖系统绘制的图片，且文字里
        # 直接写「■」时该字符字形在微软雅黑中偏下，位图图标才能与汉字真正对齐
        if ($s.Image) {
            $gap = [int](6 * $script:DpiScale)
            # 用 GDI+ 测量文字实际宽度（TextRenderer.MeasureText 在本项目 FlatStyle 自绘下偏大，
            # 会导致图标被推到左侧、文字单独居中）
            $textW = [int][Math]::Ceiling($e.Graphics.MeasureString($s.Text, $s.Font, 1000, [System.Drawing.StringFormat]::GenericTypographic).Width)
            $iconX = [int][Math]::Round(($r.Width - ($s.Image.Width + $gap + $textW)) / 2)
            $iconY = [int][Math]::Round(($r.Height - $s.Image.Height) / 2)
            if ($s.Enabled) {
                $g.DrawImage($s.Image, $iconX, $iconY, $s.Image.Width, $s.Image.Height)
            } else {
                # 禁用态与文字同样压暗，避免图标比文字更亮
                $ia = New-Object System.Drawing.Imaging.ImageAttributes
                $cm = New-Object System.Drawing.Imaging.ColorMatrix
                $cm.Matrix33 = 0.65
                $ia.SetColorMatrix($cm)
                $g.DrawImage($s.Image, (New-Object System.Drawing.Rectangle($iconX, $iconY, $s.Image.Width, $s.Image.Height)), 0, 0, $s.Image.Width, $s.Image.Height, [System.Drawing.GraphicsUnit]::Pixel, $ia)
                $ia.Dispose()
            }
            $textRect = New-Object System.Drawing.Rectangle(($iconX + $s.Image.Width + $gap), 0, $textW, $r.Height)
            [System.Windows.Forms.TextRenderer]::DrawText($g, $s.Text, $s.Font, $textRect, $textColor, ($flags -bor [System.Windows.Forms.TextFormatFlags]::NoPadding))
            return
        }
        [System.Windows.Forms.TextRenderer]::DrawText($g, $s.Text, $s.Font, $r, $textColor, $flags)
    })
    return $b
}

function Get-RiskColor($a) {
    switch ($a) {
        'safe'           { return $T.Safe }
        'safe-but-check' { return $T.Check }
        'warning'        { return $T.Warn }
        'danger'         { return $T.Danger }
        default          { return $T.TextDim }
    }
}
function Get-RiskLabel($a) {
    switch ($a) {
        'safe'           { return "可安全清理" }
        'safe-but-check' { return "建议确认" }
        'warning'        { return "需要留意" }
        'danger'         { return "请勿删除" }
        default          { return "未知" }
    }
}
function Format-Sz([long]$bytes) {
    if ($bytes -le 0) { return "0 B" }
    $units = @('B', 'KB', 'MB', 'GB', 'TB')
    $idx = 0; $v = [double]$bytes
    while ($v -ge 1024 -and $idx -lt 4) { $v /= 1024; $idx++ }
    if ($idx -eq 0) { return "$([int]$v) B" }
    return "{0:N2} {1}" -f $v, $units[$idx]
}
function WalkNodes($nodes, [scriptblock]$action) {
    foreach ($n in $nodes) { & $action $n; if ($n.Nodes.Count -gt 0) { WalkNodes $n.Nodes $action } }
}

# ============ 3. 主窗口 ============
$form = New-Object System.Windows.Forms.Form
$form.Text = "AI SpaceKeeper · AI 空间管家"
$form.BackColor = $T.Bg
$form.ForeColor = $T.Text
$form.Font = $fontBase
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
$form.KeyPreview = $true

# 高 DPI 适配（150% 缩放屏等）：所有坐标按 96 DPI 设计基准书写，运行时整体自动缩放，
# 避免字体放大后布局被挤压（按钮被裁切、行距过密都是这个原因）
$script:DpiScale = 1.0
try { $g = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero); $script:DpiScale = $g.DpiX / 96.0; $g.Dispose() } catch { }
$form.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi

$wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
# 默认尺寸与最小尺寸一致（1000×640，小屏由 min 兜底），与桌面版「默认即最小比例」对齐
$fw = [Math]::Min(1000, [int](($wa.Width - 40) / $script:DpiScale))
$fh = [Math]::Min(640, [int](($wa.Height - 40) / $script:DpiScale))
$form.Size = New-Object System.Drawing.Size($fw, $fh)
$form.MinimumSize = New-Object System.Drawing.Size([Math]::Min(1000, $fw), [Math]::Min(640, $fh))

# 客户区顶部视觉锚点：4px accent 渐变竖条 + glow（对齐桌面端 .titlebar-bar）
# 原生标题栏是系统非客户区无法自绘，这里在客户区 y=0 画一条，视觉上紧接标题栏蓝横条
$form.Add_Paint({
    param($s, $e)
    $g = $e.Graphics
    $clientW = $s.ClientSize.Width
    if ($clientW -lt 1) { return }
    # glow：先画一层 16px 宽的半透明 Accent 条（用 Color.FromArgb 45 alpha）
    try {
        $glowBrush = New-Object System.Drawing.SolidBrush(
            [System.Drawing.Color]::FromArgb(45, $T.Accent.R, $T.Accent.G, $T.Accent.B))
        $g.FillRectangle($glowBrush, 0, 0, 16, 4)
        $glowBrush.Dispose()
    } catch { }
    # 主竖条：4px 宽，Accent 渐变到 AccentBg（从上到下 90°）
    $mainRect = New-Object System.Drawing.Rectangle(0, 0, 4, 4)
    if ($mainRect.Width -gt 0 -and $mainRect.Height -gt 0) {
        $linBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
            $mainRect, $T.Accent, $T.AccentBg, 90)
        $g.FillRectangle($linBrush, $mainRect)
        $linBrush.Dispose()
    }
})

# 窗口与任务栏图标
try {
    $icoFile = Join-Path $script:AppRoot "AI-SpaceKeeper.ico"
    if (Test-Path -LiteralPath $icoFile) {
        $form.Icon = New-Object System.Drawing.Icon($icoFile)
        # WinForms $form.Icon 只保证标题栏图标，Windows 10/11 任务栏可能显示进程 exe 默认图标
        # 用 WM_SETICON 强制设置 ICON_SMALL（任务栏/标题栏）和 ICON_BIG（Alt+Tab）
        try {
            $null = $form.Handle   # 触发窗口句柄创建
            Add-Type @"
using System; using System.Runtime.InteropServices;
public class SetIco {
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
    public const uint WM_SETICON = 0x0080;
}
"@
            $big = [System.Drawing.Icon]::FromHandle($form.Icon.Handle)
            $small = New-Object System.Drawing.Icon($big, 16, 16)
            [void][SetIco]::SendMessage($form.Handle, [SetIco]::WM_SETICON, [IntPtr]0, $small.Handle)
            [void][SetIco]::SendMessage($form.Handle, [SetIco]::WM_SETICON, [IntPtr]1, $big.Handle)
        } catch { }
    }
} catch { }

$clientW = $form.ClientSize.Width
$leftW   = 272
$rightW  = $clientW - $leftW - 5

# --- ① 主体（Fill，必须先于 Top/Bottom 添加） ---
$body = New-Object System.Windows.Forms.Panel
$body.Dock = 'Fill'
$body.BackColor = $T.Bg
$form.Controls.Add($body)

# --- 右侧（Fill） ---
$rightPanel = New-Object System.Windows.Forms.Panel
$rightPanel.Dock = 'Fill'
$rightPanel.BackColor = $T.Bg
$body.Controls.Add($rightPanel)

# 结果树（Fill，最先加到 rightPanel）
$treeItems = New-Object System.Windows.Forms.TreeView
$treeItems.Dock = 'Fill'
$treeItems.BackColor = $T.Bg
$treeItems.ForeColor = $T.Text
$treeItems.BorderStyle = 'None'
$treeItems.Font = $fontBase
$treeItems.CheckBoxes = $false
$treeItems.ItemHeight = 28
$treeItems.Indent = 18
$treeItems.ShowLines = $false
$treeItems.ShowRootLines = $false
$treeItems.ShowPlusMinus = $false
$treeItems.FullRowSelect = $true
$treeItems.HideSelection = $false
$treeItems.Scrollable = $true
$rightPanel.Controls.Add($treeItems)

# --- 自定义复选框外观（自绘 18px 圆角框，不再受系统方框限制） ---
function New-CheckStateBitmap([int]$state) {
    # 0=未选 1=已选 2=不可选（危险项）
    $bmp = New-Object System.Drawing.Bitmap(18, 18)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)

    # 圆角方框
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddArc(2, 2, 8, 8, 180, 90)
    $path.AddArc(9, 2, 8, 8, 270, 90)
    $path.AddArc(9, 9, 8, 8, 0, 90)
    $path.AddArc(2, 9, 8, 8, 90, 90)
    $path.CloseFigure()

    switch ($state) {
        1 {
            $fill = New-Object System.Drawing.SolidBrush($T.Accent)
            $g.FillPath($fill, $path)
            $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(250, 250, 255), 2.2)
            $pts = @(
                (New-Object System.Drawing.Point(5, 9)),
                (New-Object System.Drawing.Point(8, 12)),
                (New-Object System.Drawing.Point(13, 5))
            )
            $g.DrawLines($pen, $pts)
            $pen.Dispose(); $fill.Dispose()
        }
        2 {
            $fill = New-Object System.Drawing.SolidBrush($T.CkFill2)
            $pen = New-Object System.Drawing.Pen($T.CkBorder2, 1.3)
            $g.FillPath($fill, $path)
            $g.DrawPath($pen, $path)
            $dash = New-Object System.Drawing.Pen($T.CkDash, 1.8)
            $g.DrawLine($dash, 6, 9, 12, 9)
            $dash.Dispose(); $pen.Dispose(); $fill.Dispose()
        }
        default {
            $fill = New-Object System.Drawing.SolidBrush($T.CkFill)
            $pen = New-Object System.Drawing.Pen($T.CkBorder, 1.4)
            $g.FillPath($fill, $path)
            $g.DrawPath($pen, $path)
            $pen.Dispose(); $fill.Dispose()
        }
    }
    $path.Dispose()
    $g.Dispose()
    return $bmp
}

# 复选框位图按数组保存，直接以 18px 原尺寸绘制（交给系统 ImageList 会被裁成 16px）
$script:checkBitmaps = @(
    (New-CheckStateBitmap 0),
    (New-CheckStateBitmap 1),
    (New-CheckStateBitmap 2)
)
$treeItems.ItemHeight = 28  # 14px 字号 + 18px 复选框，28px 行高紧凑但不挤压

# 整行自绘：彻底摆脱系统选中色（某些系统会把选中行画成白色）
$treeItems.DrawMode = [System.Windows.Forms.TreeViewDrawMode]::OwnerDrawAll
$treeItems.Add_DrawNode({
    param($s, $e)
    $n = $e.Node
    if (-not $n) { return }
    $g = $e.Graphics
    # 顶部被滚动截断的行，e.Bounds / Node.Bounds 可能为空，用相邻行推算行位置
    $rb = $e.Bounds
    if ($rb.Height -le 0) { $rb = $n.Bounds }
    $rowTop = $rb.Top
    $rowH = $rb.Height
    if ($rowH -le 0) {
        $h = $treeItems.ItemHeight
        $nn = $n.NextVisibleNode
        if ($nn -and $nn.Bounds.Height -gt 0) {
            $rowTop = $nn.Bounds.Top - $h
            $rowH = $h
        } else {
            $pv = $n.PrevVisibleNode
            if ($pv -and $pv.Bounds.Height -gt 0) {
                $rowTop = $pv.Bounds.Top + $pv.Bounds.Height
                $rowH = $h
            } else { return }
        }
    }
    $clientW = $treeItems.ClientSize.Width

    # 行背景：选中为主题色水平渐变（左 SelBg → 右树背景，对齐桌面端 selected 行渐变）；
    # hover 行用 ScanBg 高亮；工具根行（Level 0）用 Surface 块增强层级；其余为树背景色
    $isSel = (($e.State -band [System.Windows.Forms.TreeNodeStates]::Selected) -ne 0)
    $isHover = ($null -ne $script:hoverNode -and [object]::ReferenceEquals($script:hoverNode, $n) -and -not $isSel)
    $isRoot = ($n.Level -eq 0)
    if ($isSel) {
        $rowRect = [System.Drawing.Rectangle]::new(0, $rowTop, $clientW, $rowH)
        $gradBrush = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
            $rowRect, $T.SelBg, $treeItems.BackColor, [System.Drawing.Drawing2D.LinearGradientMode]::Horizontal)
        $g.FillRectangle($gradBrush, 0, $rowTop, $clientW, $rowH)
        $gradBrush.Dispose()
    } else {
        $rowBg = if ($isHover) { $T.ScanBg }
                 elseif ($isRoot) { $T.Surface }
                 else { $treeItems.BackColor }
        $bgBrush = New-Object System.Drawing.SolidBrush($rowBg)
        $g.FillRectangle($bgBrush, 0, $rowTop, $clientW, $rowH)
        $bgBrush.Dispose()
        # 工具根行底部 1px 分隔线（对齐桌面端 root-row 行的层级分隔）
        if ($isRoot) {
            $rootLine = New-Object System.Drawing.Pen($T.Border)
            $g.DrawLine($rootLine, 0, ($rowTop + $rowH - 1), $clientW, ($rowTop + $rowH - 1))
            $rootLine.Dispose()
        }
    }
    # 选中行左侧 accent 竖条（对齐桌面端 .treegrid tbody tr.selected td:first-child）
    if ($isSel) {
        $selAccent = New-Object System.Drawing.SolidBrush($T.Accent)
        $g.FillRectangle($selAccent, 0, $rowTop, 2, $rowH)
        $selAccent.Dispose()
    }

    $baseLeft = 8 + ($n.Level * 19)

    # 展开 / 折叠三角（实心）
    if ($n.Nodes.Count -gt 0) {
        $gy = $rowTop + [int](($rowH - 9) / 2)
        if ($n.IsExpanded) {
            $pts = @(
                [System.Drawing.Point]::new($baseLeft, ($gy + 1)),
                [System.Drawing.Point]::new(($baseLeft + 9), ($gy + 1)),
                [System.Drawing.Point]::new(($baseLeft + 4), ($gy + 7))
            )
        } else {
            $pts = @(
                [System.Drawing.Point]::new(($baseLeft + 1), $gy),
                [System.Drawing.Point]::new(($baseLeft + 1), ($gy + 9)),
                [System.Drawing.Point]::new(($baseLeft + 7), ($gy + 4))
            )
        }
        $triBrush = New-Object System.Drawing.SolidBrush($T.Tri)
        $g.FillPolygon($triBrush, $pts)
        $triBrush.Dispose()
    }

    # 自绘复选框（18px 原尺寸）
    $boxX = $baseLeft + 13
    # 直接从节点数据推导复选框状态（不依赖 StateImageIndex）
    $idx = -1
    if ($n.Tag -is [PSCustomObject] -and $n.Tag.PSObject.Properties['assessment'] -and $n.Tag.assessment) {
        if ($n.Tag.assessment -eq 'danger') { $idx = 2 }
        elseif ($n.Checked) { $idx = 1 }
        else { $idx = 0 }
    }
    if ($idx -ge 0 -and $idx -lt $script:checkBitmaps.Count) {
        $g.DrawImage($script:checkBitmaps[$idx], $boxX, ($rowTop + [int](($rowH - 18) / 2)), 18, 18)
    }

    # 文字
    $textX = $boxX + 25
    $font = $treeItems.Font
    if ($n.NodeFont) { $font = $n.NodeFont }
    if ($isSel) {
        $color = [System.Drawing.Color]::White
    } elseif ($n.ForeColor.IsEmpty) {
        $color = $treeItems.ForeColor
    } else {
        $color = $n.ForeColor
    }
    $textWidth = [Math]::Max(40, $clientW - $textX - 12)
    $textRect = New-Object System.Drawing.Rectangle($textX, $rowTop, $textWidth, $rowH)
    $flags = [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor `
             [System.Windows.Forms.TextFormatFlags]::EndEllipsis -bor `
             [System.Windows.Forms.TextFormatFlags]::NoPrefix
    [System.Windows.Forms.TextRenderer]::DrawText($g, $n.Text, $font, $textRect, $color, $flags)
})

# 行 hover 高亮：MouseMove 追踪悬停节点，仅失效新旧两行，避免整树重绘抖动
$script:hoverNode = $null
$treeItems.Add_MouseMove({
    param($s, $e)
    $n = $treeItems.GetNodeAt($e.Location)
    if ($n -ne $script:hoverNode) {
        $old = $script:hoverNode
        $script:hoverNode = $n
        try { if ($old -and $old.Bounds.Height -gt 0) { $treeItems.Invalidate($old.Bounds) } } catch { }
        try { if ($n -and $n.Bounds.Height -gt 0) { $treeItems.Invalidate($n.Bounds) } } catch { }
    }
})
$treeItems.Add_MouseLeave({
    if ($script:hoverNode) {
        try { if ($script:hoverNode.Bounds.Height -gt 0) { $treeItems.Invalidate($script:hoverNode.Bounds) } } catch { }
        $script:hoverNode = $null
    }
})

# 详情卡片（Bottom）
$detailCard = New-Object System.Windows.Forms.Panel
$detailCard.Dock = 'Bottom'
$detailCard.Height = 168  # 行距放宽后底部需要更多空间
$detailCard.BackColor = $T.Surface
$rightPanel.Controls.Add($detailCard)

$detailBorder = New-Object System.Windows.Forms.Panel
$detailBorder.Dock = 'Top'
$detailBorder.Height = 1
$detailBorder.BackColor = $T.Border
$detailCard.Controls.Add($detailBorder)

$lblRisk = New-Object System.Windows.Forms.Label
$lblRisk.Text = "● 提示"
$lblRisk.AutoSize = $true
$lblRisk.Font = $fontBold
$lblRisk.ForeColor = $T.TextDim
$lblRisk.Location = New-Object System.Drawing.Point(18, 16)
$detailCard.Controls.Add($lblRisk)

$lblDetailName = New-Object System.Windows.Forms.Label
$lblDetailName.Text = "选中列表中的项目，查看评估详情"
$lblDetailName.AutoSize = $false
$lblDetailName.Height = 26  # 16px 字号行高约 22px，20 会裁切
$lblDetailName.Width = 160
$lblDetailName.Location = New-Object System.Drawing.Point(120, 15)
$lblDetailName.Font = $fontH2
$lblDetailName.ForeColor = $T.Text
$lblDetailName.AutoEllipsis = $true
$detailCard.Controls.Add($lblDetailName)

# 深度分析 / 预览（针对当前选中项）
$btnInspect = New-Btn "📊 深度分析" 'ghost' 118
$btnInspect.Size = New-Object System.Drawing.Size(118, 32)
$btnInspect.Location = New-Object System.Drawing.Point(200, 11)
$btnInspect.Enabled = $false
$btnInspect.Add_Click({ Invoke-Inspect })
$detailCard.Controls.Add($btnInspect)

# 转移目录（把目录搬到其他盘，原路径建立目录联接）
$btnMove = New-Btn "⇄ 转移目录" 'ghost' 118
$btnMove.Size = New-Object System.Drawing.Size(118, 32)
$btnMove.Location = New-Object System.Drawing.Point(104, 11)
$btnMove.Enabled = $false
$btnMove.Add_Click({ Invoke-MoveDirectory })
$detailCard.Controls.Add($btnMove)

$lblDetailDesc = New-Object System.Windows.Forms.Label
$lblDetailDesc.Text = ""
$lblDetailDesc.AutoSize = $false
$lblDetailDesc.Height = 22
$lblDetailDesc.Width = 200
$lblDetailDesc.Location = New-Object System.Drawing.Point(18, 46)
$lblDetailDesc.Font = $fontBase
$lblDetailDesc.ForeColor = $T.Safe
$lblDetailDesc.AutoEllipsis = $true
$detailCard.Controls.Add($lblDetailDesc)

$lblDetailReason = New-Object System.Windows.Forms.Label
$lblDetailReason.Text = ""
$lblDetailReason.AutoSize = $false
$lblDetailReason.Height = 22
$lblDetailReason.Width = 200
$lblDetailReason.Location = New-Object System.Drawing.Point(18, 76)
$lblDetailReason.Font = $fontBase
$lblDetailReason.ForeColor = $T.TextDim
$lblDetailReason.AutoEllipsis = $true
$detailCard.Controls.Add($lblDetailReason)

$lblDetailSuggest = New-Object System.Windows.Forms.Label
$lblDetailSuggest.Text = ""
$lblDetailSuggest.AutoSize = $false
$lblDetailSuggest.Height = 22
$lblDetailSuggest.Width = 200
$lblDetailSuggest.Location = New-Object System.Drawing.Point(18, 106)
$lblDetailSuggest.Font = $fontBase
$lblDetailSuggest.ForeColor = $T.Accent
$lblDetailSuggest.AutoEllipsis = $true
$detailCard.Controls.Add($lblDetailSuggest)

$lblDetailPath = New-Object System.Windows.Forms.Label
$lblDetailPath.Text = ""
$lblDetailPath.AutoSize = $false
$lblDetailPath.Height = 20
$lblDetailPath.Width = 200
$lblDetailPath.Location = New-Object System.Drawing.Point(18, 136)
$lblDetailPath.Font = $fontMono
$lblDetailPath.ForeColor = $T.TextDim
$lblDetailPath.AutoEllipsis = $true
$detailCard.Controls.Add($lblDetailPath)

# 详情卡内部自适应：宽度按 ClientSize 实时算（detailCard 是 Dock=Bottom，
# 创建时宽度未知，锚点会记录错误基准 → 用 Resize 事件重算，绝不用 $rightW/Anchor）
function Update-DetailLayout {
    try {
        $w = $detailCard.ClientSize.Width
        if ($w -le 0) { return }
        $textW = [Math]::Max(120, $w - 36)              # 全行文字左右各留 18
        $nameW = [Math]::Max(100, $w - 120 - 276)       # 名称行右侧避开按钮组
        $lblDetailName.Width = $nameW
        $lblDetailDesc.Width = $textW
        $lblDetailReason.Width = $textW
        $lblDetailSuggest.Width = $textW
        $lblDetailPath.Width = $textW
        $btnInspect.Location = [System.Drawing.Point]::new([Math]::Max(112, $w - 136), 12)
        $btnMove.Location = [System.Drawing.Point]::new([Math]::Max(8, $w - 262), 12)
    } catch { }
}
$detailCard.Add_Resize({ Update-DetailLayout })
Update-DetailLayout

# 顶部区域（Top，最后加 → 优先占位，不会被 Fill 吞掉）
$topArea = New-Object System.Windows.Forms.Panel
$topArea.Dock = 'Top'
$topArea.Height = 143   # 统计 44 + 按钮 57 + 建议条 38 + 余量 4（窄宽两档见 Update-ToolbarMode）
$topArea.BackColor = $T.Surface
$rightPanel.Controls.Add($topArea)

# 建议条（Dock=Top；后加的控件占最上，必须先建才能排在 statBar 之下）
$sugBar = New-Object System.Windows.Forms.Panel
$sugBar.Dock = 'Top'
$sugBar.Height = 38
$sugBar.BackColor = $T.Surface
$topArea.Controls.Add($sugBar)

$lblSuggest = New-Object System.Windows.Forms.Label
$lblSuggest.Dock = 'Fill'
$lblSuggest.BackColor = $T.Surface
$lblSuggest.ForeColor = $T.TextDim
$lblSuggest.TextAlign = 'MiddleLeft'
$lblSuggest.Padding = New-Object System.Windows.Forms.Padding(14, 0, 14, 0)
$lblSuggest.Font = $fontSmall
$lblSuggest.AutoEllipsis = $true
$lblSuggest.Text = ""
$sugBar.Controls.Add($lblSuggest)

# 统计条（Dock=Top；此处的 $rightW 尚未定义，绝不能用锚点+绝对宽度，否则永远到不了右边缘）
$statBar = New-Object System.Windows.Forms.Panel
$statBar.Dock = 'Top'
$statBar.Height = 44
$statBar.BackColor = $T.Surface
$topArea.Controls.Add($statBar)

$flowStats = New-Object System.Windows.Forms.FlowLayoutPanel
$flowStats.Dock = 'Fill'
$flowStats.BackColor = $T.Surface
$flowStats.WrapContents = $false
$flowStats.Padding = New-Object System.Windows.Forms.Padding(14, 0, 14, 0)
$statBar.Controls.Add($flowStats)

# 按钮条（Dock=Top，宽度自动撑满右栏）
$btnBar = New-Object System.Windows.Forms.Panel
$btnBar.Dock = 'Top'
$btnBar.Height = 57
$btnBar.BackColor = $T.Surface
$topArea.Controls.Add($btnBar)

$btnBorder = New-Object System.Windows.Forms.Panel
$btnBorder.Dock = 'Top'
$btnBorder.Height = 1
$btnBorder.BackColor = $T.Border
$btnBar.Controls.Add($btnBorder)

$flowLeftBtns = New-Object System.Windows.Forms.FlowLayoutPanel
$flowLeftBtns.Dock = 'Fill'
$flowLeftBtns.BackColor = $T.Surface
$flowLeftBtns.WrapContents = $false
$flowLeftBtns.Padding = New-Object System.Windows.Forms.Padding(16, 11, 0, 12)
$btnBar.Controls.Add($flowLeftBtns)

$btnScanAll = New-Btn "🔍 扫描全部" 'primary' 118
$btnScanAll.Margin = New-Object System.Windows.Forms.Padding(0, 0, 8, 0)
$btnScanAll.Add_Click({ Start-Scan @() })
$flowLeftBtns.Controls.Add($btnScanAll)

# 停止按钮：有后台任务（扫描/清理/转移）时显示，点击可中断
# 方块图标改用位图绘制：文字里直接写「■」时该字符在微软雅黑中字形偏下，
# 无法用 Padding/TextAlign 单独修正，改为 Image + TextImageRelation 由框架保证与文字垂直居中
$script:stopIcon = [System.Drawing.Bitmap]::new([int](10 * $script:DpiScale), [int](12 * $script:DpiScale))
$igStop = [System.Drawing.Graphics]::FromImage($script:stopIcon)
$igStop.Clear([System.Drawing.Color]::Transparent)
$brStop = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::White)
$igStop.FillRectangle($brStop, 0, [int](2 * $script:DpiScale), [int](10 * $script:DpiScale), [int](10 * $script:DpiScale))
$brStop.Dispose()
$igStop.Dispose()
$btnStop = New-Btn "停止" 'danger' 76
$btnStop.Image = $script:stopIcon
$btnStop.Margin = New-Object System.Windows.Forms.Padding(0, 0, 8, 0)
$btnStop.Visible = $false
$btnStop.Add_Click({
    if (-not $script:worker) { return }
    $script:workerCanceled = $true
    $btnStop.Enabled = $false
    $statusLbl.Text = "正在停止…"
    # BeginStop 异步停止管道，避免 UI 线程卡住
    try { [void]$script:worker.PS.BeginStop($null, $null) }
    catch { try { $script:worker.PS.Stop() } catch { } }
})
$flowLeftBtns.Controls.Add($btnStop)

$btnSafe = New-Btn "✅ 仅选可清理" 'ghost' 116
$btnSafe.Margin = New-Object System.Windows.Forms.Padding(0, 0, 8, 0)
$btnSafe.Add_Click({
    $script:suppressCheck = $true
    WalkNodes $treeItems.Nodes { param($n)
        if ($n.Tag -and $n.Tag -is [PSCustomObject] -and $n.Tag.assessment) {
            $n.Checked = ($n.Tag.assessment -eq 'safe')
        }
    }
    $script:suppressCheck = $false
    Sync-CheckState
    Update-CheckedInfo
})
$flowLeftBtns.Controls.Add($btnSafe)

$btnInvert = New-Btn "☑ 全选 / 反选" 'ghost' 108
$btnInvert.Margin = New-Object System.Windows.Forms.Padding(0, 0, 8, 0)
$btnInvert.Add_Click({
    $script:suppressCheck = $true
    WalkNodes $treeItems.Nodes { param($n)
        if ($n.Tag -and $n.Tag -is [PSCustomObject] -and $n.Tag.assessment -and $n.Tag.assessment -ne 'danger') {
            $n.Checked = -not $n.Checked
        }
    }
    $script:suppressCheck = $false
    Sync-CheckState
    Update-CheckedInfo
})
$flowLeftBtns.Controls.Add($btnInvert)

$script:allExpanded = $false
$btnExpand = New-Btn "⬇ 展开全部" 'ghost' 104
$btnExpand.Margin = New-Object System.Windows.Forms.Padding(0, 0, 8, 0)
$btnExpand.Add_Click({
    if ($treeItems.Nodes.Count -eq 0) { return }
    $script:allExpanded = -not $script:allExpanded
    $treeItems.BeginUpdate()
    if ($script:allExpanded) {
        WalkNodes $treeItems.Nodes { param($n) if ($n.Nodes.Count -gt 0) { $n.Expand() } }
        $btnExpand.Text = "⬆ 折叠全部"
    } else {
        WalkNodes $treeItems.Nodes { param($n) if ($n.Nodes.Count -gt 0) { $n.Collapse() } }
        $btnExpand.Text = "⬇ 展开全部"
    }
    $treeItems.EndUpdate()
})
$flowLeftBtns.Controls.Add($btnExpand)

# 只看关联（开关式按钮，视觉上比系统复选框更统一）
$script:onlyRelated = $false
$btnOnlyRelated = New-Btn "🔗 只看关联" 'ghost' 104
$btnOnlyRelated.Margin = New-Object System.Windows.Forms.Padding(0, 0, 8, 0)
$btnOnlyRelated.Add_Click({
    $script:onlyRelated = -not $script:onlyRelated
    if ($script:onlyRelated) {
        $btnOnlyRelated.BackColor = $T.AccentBg
        $btnOnlyRelated.ForeColor = [System.Drawing.Color]::White
        $btnOnlyRelated.FlatAppearance.BorderSize = 0
        $btnOnlyRelated.FlatAppearance.MouseOverBackColor = $T.Hover1
        $btnOnlyRelated.Text = "🔗 只看关联 ●"
    } else {
        $btnOnlyRelated.BackColor = $T.Surface2
        $btnOnlyRelated.ForeColor = $T.Text
        $btnOnlyRelated.FlatAppearance.BorderSize = 1
        $btnOnlyRelated.FlatAppearance.BorderColor = $T.Border
        $btnOnlyRelated.FlatAppearance.MouseOverBackColor = $T.HoverG1
        $btnOnlyRelated.Text = "🔗 只看关联"
    }
    if ($script:allScanItems) { Show-TreeNodes $script:allScanItems }
})
$flowLeftBtns.Controls.Add($btnOnlyRelated)

# 右侧按钮组：固定宽度面板 + 先定位后锚定，保证始终贴主区右边缘
# 右边距 = 14 + 竖直滚动条宽度：主区内容有滚动条时，滚动条会占掉最右 17px，
# 只留 14px 会让「清理选中」被滚动条压住/贴脸
$script:RightGroupPad = 14 + [System.Windows.Forms.SystemInformation]::VerticalScrollBarWidth
$rightBtns = New-Object System.Windows.Forms.Panel
$rightBtns.Dock = 'Right'
$rightBtns.Width = 282 + $script:RightGroupPad   # 操作记录 110 + 间隙 16 + 清理按钮最宽 156
$rightBtns.BackColor = $T.Surface
$btnBar.Controls.Add($rightBtns)

$btnLog = New-Btn "📋 操作记录" 'ghost' 110
$btnLog.Location = New-Object System.Drawing.Point(14, 12)
$btnLog.Add_Click({ Show-OperationLog })
$rightBtns.Controls.Add($btnLog)

$btnClean = New-Btn "🗑 清理选中" 'danger' 0   # 宽度=0：按「文字 + 内边距」自适应（文字会随体积变化）
$btnClean.Top = 12
$btnClean.Left = $rightBtns.Width - $btnClean.Width - $script:RightGroupPad
$btnLog.Left = $btnClean.Left - $btnLog.Width - 16   # 操作记录贴着清理按钮左侧，间距固定 16
$btnClean.Add_Click({ Start-Clean })
$rightBtns.Controls.Add($btnClean)
# 锚点最后设置：以最终坐标为基准记录右缘距离，避免早期定位值被锚点记住
$btnLog.Anchor = 'Top,Right'
$btnClean.Anchor = 'Top,Right'

# --- 窄宽模式：4 列 × 2 行等宽网格，与桌面版 4+4 工具栏同构 ---
# 单行布局所需最小宽：左组约 606 + 右组约 313 + 内边距 ≈ 940；
# btnBar 宽度不足时按钮会被 Dock=Right 的右组挤出裁切（旧 P0 问题），
# 此时切换为网格，按钮在两个容器间搬运（事件在控件上，搬移不丢）。
$gridBtns = New-Object System.Windows.Forms.TableLayoutPanel
$gridBtns.Dock = 'Fill'
$gridBtns.BackColor = $T.Surface
$gridBtns.ColumnCount = 4
$gridBtns.RowCount = 2
1..4 | ForEach-Object { [void]$gridBtns.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 25))) }
1..2 | ForEach-Object { [void]$gridBtns.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 50))) }
$gridBtns.Padding = New-Object System.Windows.Forms.Padding(12, 4, 12, 6)
$gridBtns.Visible = $false
# 加在 z 序末位：WinForms Dock 布局跳过隐藏控件，宽模式下不参与布局
$btnBar.Controls.Add($gridBtns)

$script:ToolbarNarrow = $null
function Update-ToolbarMode {
    $narrow = $btnBar.Width -lt 940
    if ($script:ToolbarNarrow -eq $narrow) { return }
    $script:ToolbarNarrow = $narrow
    if ($narrow) {
        $btnBar.Height = 100
        $topArea.Height = 186
        foreach ($b in @($btnScanAll, $btnStop, $btnSafe, $btnInvert, $btnExpand, $btnOnlyRelated, $btnLog, $btnClean)) {
            $b.Dock = 'Fill'
            $b.Margin = New-Object System.Windows.Forms.Padding(4, 4, 4, 4)
            $gridBtns.Controls.Add($b)
        }
        # 网格里「停止」常驻改禁用，避免 TLP 留空格
        $btnStop.Visible = $true
        if (-not $script:worker) { $btnStop.Enabled = $false }
        $flowLeftBtns.Visible = $false
        $rightBtns.Visible = $false
        $gridBtns.Visible = $true
    } else {
        $btnBar.Height = 57
        $topArea.Height = 143
        $gridBtns.Visible = $false
        $flowLeftBtns.Visible = $true
        $rightBtns.Visible = $true
        foreach ($b in @($btnScanAll, $btnStop, $btnSafe, $btnInvert, $btnExpand, $btnOnlyRelated)) {
            $b.Dock = 'None'
            $b.Margin = New-Object System.Windows.Forms.Padding(0, 0, 8, 0)
            $flowLeftBtns.Controls.Add($b)
        }
        foreach ($b in @($btnLog, $btnClean)) {
            $b.Dock = 'None'
            $b.Margin = New-Object System.Windows.Forms.Padding(0, 0, 8, 0)
            $rightBtns.Controls.Add($b)
        }
        # 恢复右组贴右坐标（btnClean 宽度随文字变化，回宽模式需重测）
        $btnClean.Width = Measure-BtnWidth $btnClean.Text $btnClean
        $btnClean.Top = 12
        $btnClean.Left = $rightBtns.Width - $btnClean.Width - $script:RightGroupPad
        $btnLog.Top = 12
        $btnLog.Left = $btnClean.Left - $btnLog.Width - 16
        if (-not $script:worker) { $btnStop.Visible = $false; $btnStop.Enabled = $true }
    }
}
$btnBar.Add_Resize({ Update-ToolbarMode })
$null = $form.Add_Shown({ Update-ToolbarMode })

# Dock 按 z 序逆序处理（后加的先布局、占最上）：statBar 必须排在 btnBar 之上，调到 z 序末位
$topArea.Controls.SetChildIndex($statBar, 2)

# --- 分隔线（可左右拖动调整左右栏宽度） ---
$script:dragActive = $false
$script:dragStartX = 0
$script:dragStartW = 0

$vDivider = New-Object System.Windows.Forms.Panel
$vDivider.Dock = 'Left'
$vDivider.Width = 5
$vDivider.BackColor = $T.Border
$vDivider.Cursor = [System.Windows.Forms.Cursors]::SizeWE
$vDivider.Add_MouseEnter({ $vDivider.BackColor = $T.Accent })
$vDivider.Add_MouseLeave({ if (-not $script:dragActive) { $vDivider.BackColor = $T.Border } })
$vDivider.Add_MouseDown({
    param($s, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        $script:dragActive = $true
        $script:dragStartX = [System.Windows.Forms.Cursor]::Position.X
        $script:dragStartW = $leftPanel.Width
        $vDivider.Capture = $true
        $vDivider.BackColor = $T.Accent
    }
})
$vDivider.Add_MouseMove({
    param($s, $e)
    if (-not $script:dragActive) { return }
    $delta = [System.Windows.Forms.Cursor]::Position.X - $script:dragStartX
    $newW = $script:dragStartW + $delta
    $maxW = $body.ClientSize.Width - 420
    if ($maxW -lt 240) { $maxW = 240 }
    if ($newW -lt 190) { $newW = 190 }
    if ($newW -gt $maxW) { $newW = $maxW }
    $leftPanel.Width = $newW
})
$vDivider.Add_MouseUp({
    param($s, $e)
    $script:dragActive = $false
    $vDivider.Capture = $false
    $vDivider.BackColor = $T.Border
})
$vDivider.Add_MouseDoubleClick({
    # 双击分隔线恢复默认宽度
    $leftPanel.Width = 272
})
$body.Controls.Add($vDivider)

# --- 左侧栏（Left 272，最后加 → 优先占位） ---
$leftPanel = New-Object System.Windows.Forms.Panel
$leftPanel.Dock = 'Left'
$leftPanel.Width = $leftW
$leftPanel.BackColor = $T.Surface
$body.Controls.Add($leftPanel)

$lstTools = New-Object System.Windows.Forms.TreeView
$lstTools.Dock = 'Fill'
$lstTools.BackColor = $T.Surface
$lstTools.ForeColor = $T.Text
$lstTools.BorderStyle = 'None'
$lstTools.Font = $fontBase
$lstTools.ItemHeight = 40  # 14px 字号 + 行内按钮，留足行间距（与新版 tool-row 对齐）
$lstTools.Indent = 16
$lstTools.ShowLines = $false
$lstTools.ShowRootLines = $false
$lstTools.ShowPlusMinus = $true
$lstTools.FullRowSelect = $true
$lstTools.HideSelection = $false
$lstTools.DrawMode = [System.Windows.Forms.TreeViewDrawMode]::OwnerDrawAll
$lstTools.ShowNodeToolTips = $true
$script:suppressSelectUntil = [DateTime]::MinValue
$script:toolPlans = @{}
# 扫描/搬家进行中：禁止切换左侧工具（整列表锁定），与桌面版 busy 行为一致
# 只读体检（Passive 任务）不算忙碌，不锁列表
$lstTools.Add_BeforeSelect({
    param($s, $e)
    if (Test-BgBusy) { $e.Cancel = $true }
})

$lstTools.Add_AfterSelect({
    if ([DateTime]::Now -lt $script:suppressSelectUntil) { return }
    $node = $lstTools.SelectedNode
    if (-not $node -or $node.Tag -isnot [hashtable]) { return }
    # 选节点只更新右侧详情，不自动扫描（扫描只在行内「扫描」按钮点击时触发）
    # 原逻辑是这里直接调 Start-Scan @($node.Tag.toolId)
})

# 计算行内「≡ 操作」按钮的矩形区域，给 MouseMove（手型光标）和 MouseDown（命中检测）共用
# 与桌面版一致：每行只留一个操作按钮，扫描/转移/规则/技能/文档都收进弹出的菜单
function Get-LineBtnRect([System.Windows.Forms.TreeNode]$node) {
    if (-not $node -or $node.Tag -isnot [hashtable] -or -not $node.Tag.installed) { return $null }
    $menuW = 64; $padRight = 8
    $menuX = $lstTools.ClientSize.Width - $padRight - $menuW
    $top = $node.Bounds.Top
    $h = $node.Bounds.Height
    return @{ menu = [System.Drawing.Rectangle]::new($menuX, $top, $menuW, $h) }
}

# 鼠标在行内按钮区域时显示手型光标
$lstTools.Add_MouseMove({
    param($s, $e)
    try {
        $hit = $lstTools.GetNodeAt($e.X, $e.Y)
        if (-not $hit -or $hit.Tag -isnot [hashtable]) {
            if ($lstTools.Cursor -ne [System.Windows.Forms.Cursors]::Default) { $lstTools.Cursor = [System.Windows.Forms.Cursors]::Default }
            return
        }
        $rects = Get-LineBtnRect $hit
        $onBtn = $false
        # 操作进行中按钮为禁用态，不显示手型光标
        if ($rects -and -not $script:worker -and $rects['menu'].Contains($e.X, $e.Y)) { $onBtn = $true }
        $target = if ($onBtn) { [System.Windows.Forms.Cursors]::Hand } else { [System.Windows.Forms.Cursors]::Default }
        if ($lstTools.Cursor -ne $target) { $lstTools.Cursor = $target }
    } catch {
        Log "MouseMove 异常: $($_.Exception.Message) @L$($_.InvocationInfo.ScriptLineNumber): $($_.InvocationInfo.Line.Trim())"
    }
})

# 鼠标离开列表时还原
$lstTools.Add_MouseLeave({
    if ($lstTools.Cursor -ne [System.Windows.Forms.Cursors]::Default) { $lstTools.Cursor = [System.Windows.Forms.Cursors]::Default }
})

# 点击工具行右侧的「≡ 操作」按钮：弹出操作菜单（扫描/转移/规则/技能/文档）
$lstTools.Add_MouseDown({
    param($s, $e)
    try {
        $hit = $lstTools.GetNodeAt($e.X, $e.Y)
        if (-not $hit -or $hit.Tag -isnot [hashtable]) { return }
        $rects = Get-LineBtnRect $hit
        if (-not $rects -or -not $rects['menu'].Contains($e.X, $e.Y)) { return }
        # 先选中该行（菜单按 SelectedNode 取上下文），再在按钮位置弹菜单
        $script:suppressSelectUntil = [DateTime]::Now.AddMilliseconds(500)
        $lstTools.SelectedNode = $hit
        if (-not $script:worker) { $menuTools.Show($lstTools, (New-Object System.Drawing.Point($e.X, $e.Y))) }
    } catch {
        Log "MouseDown 异常: $($_.Exception.Message) @L$($_.InvocationInfo.ScriptLineNumber): $($_.InvocationInfo.Line.Trim())"
    }
})
# 左侧工具列表自绘：分类三角 + 状态圆点 + 名称 + 行内「转移」按钮 / 「无法转移」标注
$lstTools.Add_DrawNode({
    param($s, $e)
    $n = $e.Node
    if (-not $n) { return }
    $g = $e.Graphics
    $rb = $e.Bounds
    if ($rb.Height -le 0) { return }
    $clientW = $lstTools.ClientSize.Width
    $isSel = (($e.State -band [System.Windows.Forms.TreeNodeStates]::Selected) -ne 0)
    $bg = if ($isSel) { $T.SelBg } else { $T.Surface }
    $b = New-Object System.Drawing.SolidBrush($bg)
    $g.FillRectangle($b, 0, $rb.Top, $clientW, $rb.Height)
    $b.Dispose()
    # 选中行左侧 accent 竖条（对齐桌面端 .treegrid tbody tr.selected td:first-child { box-shadow: inset 2px 0 0 accent-primary }）
    # 仅工具节点（Tag=hashtable）画，分组节点不加
    if ($isSel -and ($n.Tag -is [hashtable])) {
        $ab = New-Object System.Drawing.SolidBrush($T.Accent)
        $g.FillRectangle($ab, 0, $rb.Top, 2, $rb.Height)
        $ab.Dispose()
    }

    $x = 8 + ($n.Level * 16)
    $midY = $rb.Top + [int]($rb.Height / 2)

    # 分类节点
    if ($n.Tag -isnot [hashtable]) {
        if ($n.Nodes.Count -gt 0) {
            if ($n.IsExpanded) {
                $tri = @(
                    [System.Drawing.Point]::new($x, ($midY - 4)),
                    [System.Drawing.Point]::new(($x + 8), ($midY - 4)),
                    [System.Drawing.Point]::new(($x + 4), ($midY + 2))
                )
            } else {
                $tri = @(
                    [System.Drawing.Point]::new(($x + 1), ($midY - 4)),
                    [System.Drawing.Point]::new(($x + 1), ($midY + 4)),
                    [System.Drawing.Point]::new(($x + 7), $midY)
                )
            }
            $tb = New-Object System.Drawing.SolidBrush($T.Tri)
            $g.FillPolygon($tb, $tri)
            $tb.Dispose()
        }
        $rect = New-Object System.Drawing.Rectangle(($x + 14), $rb.Top, [Math]::Max(20, ($clientW - $x - 20)), $rb.Height)
        [System.Windows.Forms.TextRenderer]::DrawText($g, $n.Text, $fontBold, $rect, $T.TextDim,
            ([System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix))
        return
    }

    # 工具节点：状态圆点
    $installed = [bool]$n.Tag.installed
    $dotColor = if ($installed) { $T.Accent } else { $T.CkBorder2 }
    $db = New-Object System.Drawing.SolidBrush($dotColor)
    $g.FillEllipse($db, $x, ($midY - 3), 6, 6)
    $db.Dispose()

    # 与桌面版一致：右侧只有一个「≡ 操作」按钮（已安装的行），扫描/转移收进菜单
    $padRight = 8; $menuW = 64
    $rightW = $(if ($installed) { $menuW + $padRight } else { 0 })

    $nameColor = if (-not $installed) { $T.TextDim } elseif ($isSel) { [System.Drawing.Color]::White } else { $T.Text }
    $nameRect = New-Object System.Drawing.Rectangle(($x + 12), $rb.Top, [Math]::Max(20, ($clientW - $x - 16 - $rightW)), $rb.Height)
    [System.Windows.Forms.TextRenderer]::DrawText($g, $n.Text, $fontBase, $nameRect, $nameColor,
        ([System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix))

    if (-not $installed) {
        $stRect = New-Object System.Drawing.Rectangle(($clientW - 78), $rb.Top, 70, $rb.Height)
        [System.Windows.Forms.TextRenderer]::DrawText($g, "未检测到", $fontSmall, $stRect, $T.TextDim,
            ([System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::Right))
        return
    }

    $bh = 26
    $by = $rb.Top + [int](($rb.Height - $bh) / 2)
    # 操作进行中：按钮画成禁用态（灰字），明确告诉用户当前不能点
    # 只读体检（Passive 任务）不算忙碌，按钮保持正常外观
    $busy = Test-BgBusy
    $mr = New-Object System.Drawing.Rectangle(($clientW - $padRight - $menuW), $by, $menuW, $bh)
    $mb = New-Object System.Drawing.SolidBrush($T.Surface2)
    $g.FillRectangle($mb, $mr)
    $mb.Dispose()
    $mp = New-Object System.Drawing.Pen($T.Border)
    $g.DrawRectangle($mp, $mr)
    $mp.Dispose()
    [System.Windows.Forms.TextRenderer]::DrawText($g, "≡ 操作", $fontSmall, $mr, $(if ($busy) { $T.TextDim } else { $T.Text }),
        ([System.Windows.Forms.TextFormatFlags]::HorizontalCenter -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter))
})
# --- 左侧底部：常用 Skill 推荐（对齐桌面端 sidebar.skills-entry） ---
$skillBar = New-Object System.Windows.Forms.Panel
$skillBar.Dock = 'Bottom'
$skillBar.Height = 44
$skillBar.Padding = New-Object System.Windows.Forms.Padding(8, 8, 8, 8)
$skillBar.BackColor = $T.Surface
$leftPanel.Controls.Add($skillBar)

$btnSkillsBar = New-Btn "常用 Skill 推荐" 'ghost' 0
$btnSkillsBar.Dock = 'Fill'
$btnSkillsBar.Margin = New-Object System.Windows.Forms.Padding(0)
$btnSkillsBar.Font = $fontSmall
$btnSkillsBar.Height = 26
# 对齐桌面端 skills-entry：bg=Surface, fg=TextDim, border=Border
$btnSkillsBar.BackColor = $T.Surface
$btnSkillsBar.ForeColor = $T.TextDim
$btnSkillsBar.FlatAppearance.BorderSize = 1
$btnSkillsBar.FlatAppearance.BorderColor = $T.Border
# hover 近似桌面端 accent-soft，按下 SelBg
$btnSkillsBar.FlatAppearance.MouseOverBackColor = $T.ScanBg
$btnSkillsBar.FlatAppearance.MouseDownBackColor = $T.SelBg
$btnSkillsBar.Add_Click({ Show-SkillsDialog })
$skillBar.Controls.Add($btnSkillsBar)

$leftPanel.Controls.Add($lstTools)

# --- 左侧工具行：添加自定义目录 + 显示未安装开关 ---
$leftToolbar = New-Object System.Windows.Forms.Panel
$leftToolbar.Dock = 'Top'
$leftToolbar.Height = 36
$leftToolbar.BackColor = $T.Surface
$leftPanel.Controls.Add($leftToolbar)

$btnAddDir = New-Btn "添加目录" 'ghost' 96
$btnAddDir.Location = New-Object System.Drawing.Point(12, 5)
$btnAddDir.Height = 27
$btnAddDir.Font = $fontSmall
$btnAddDir.Add_Click({ Add-CustomToolDialog })
$leftToolbar.Controls.Add($btnAddDir)

$script:showUninstalled = $false
$btnShowAll = New-Btn "显示未安装" 'ghost' 108
$btnShowAll.Location = New-Object System.Drawing.Point(114, 5)
$btnShowAll.Height = 27
$btnShowAll.Font = $fontSmall
$btnShowAll.Add_Click({
    $script:showUninstalled = -not $script:showUninstalled
    if ($script:showUninstalled) {
        $btnShowAll.BackColor = $T.AccentBg
        $btnShowAll.ForeColor = [System.Drawing.Color]::White
        $btnShowAll.FlatAppearance.BorderSize = 0
        $btnShowAll.Text = "显示未安装 ●"
    } else {
        $btnShowAll.BackColor = $T.Surface2
        $btnShowAll.ForeColor = $T.Text
        $btnShowAll.FlatAppearance.BorderSize = 1
        $btnShowAll.FlatAppearance.BorderColor = $T.Border
        $btnShowAll.Text = "显示未安装"
    }
    Populate-ToolList
})
$leftToolbar.Controls.Add($btnShowAll)

# 工具行操作菜单（行内「≡ 操作」按钮与右键共用）：与桌面版五项同构 + 轻量版自有项
$menuTools = New-Object System.Windows.Forms.ContextMenuStrip
$menuTools.Font = $fontBase
$miScan = New-Object System.Windows.Forms.ToolStripMenuItem "🔍 扫描该工具"
$miScan.Add_Click({
    $n = $lstTools.SelectedNode
    if (-not ($n -and $n.Tag -is [hashtable] -and $n.Tag.toolId -and $n.Tag.installed)) { return }
    if (-not $script:worker) { Start-Scan @($n.Tag.toolId) }
})
[void]$menuTools.Items.Add($miScan)
$miMove = New-Object System.Windows.Forms.ToolStripMenuItem "⇄ 转移目录"
$miMove.Add_Click({
    $n = $lstTools.SelectedNode
    if (-not ($n -and $n.Tag -is [hashtable] -and $n.Tag.toolId -and $n.Tag.installed)) { return }
    if (-not $script:worker) { Show-TransferCenterDialog -FilterToolId "$($n.Tag.toolId)" }
})
[void]$menuTools.Items.Add($miMove)
[void]$menuTools.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miRemoveCustom = New-Object System.Windows.Forms.ToolStripMenuItem "✕ 移除此自定义目录"
$miRemoveCustom.Add_Click({
    $n = $lstTools.SelectedNode
    if ($n -and $n.Tag -is [hashtable] -and $n.Tag.custom) { Remove-CustomTool $n.Tag.toolId }
})
[void]$menuTools.Items.Add($miRemoveCustom)
$miInspectTool = New-Object System.Windows.Forms.ToolStripMenuItem "📊 深度分析该工具数据目录"
$miInspectTool.Add_Click({
    $n = $lstTools.SelectedNode
    if (-not ($n -and $n.Tag -is [hashtable] -and $n.Tag.toolId -and $n.Tag.installed)) { return }
    $t = Get-AIToolDatabase -ToolId $n.Tag.toolId | Select-Object -First 1
    if (-not $t) { return }
    foreach ($p in @($t.paths)) {
        try { $rp = Resolve-EnvironmentMacros $p.resolve } catch { continue }
        if ($rp -and (Test-Path -LiteralPath $rp)) {
            $oldCursor = [System.Windows.Forms.Cursor]::Current
            [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::WaitCursor
            try { $r = Get-AIToolInsight -Path $rp } catch { $r = $null }
            finally { [System.Windows.Forms.Cursor]::Current = $oldCursor }
            if ($r) {
                Show-InsightDialog -Title "深度分析 — $($t.name)" -Body "$($r.summary)`r`n`r`n$($r.detail)" -Path $rp
            }
            break
        }
    }
})
[void]$menuTools.Items.Add($miInspectTool)
# 与桌面版「☰ 操作」菜单同构：规则 / 技能 / 文档（只读体检，不改任何文件）
[void]$menuTools.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miRules = New-Object System.Windows.Forms.ToolStripMenuItem "规则文件体检"
$miRules.Add_Click({ Show-CompanionDialog 'rules' })
$miSkills = New-Object System.Windows.Forms.ToolStripMenuItem "技能推荐"
$miSkills.Add_Click({ Show-CompanionDialog 'skills' })
$miDocs = New-Object System.Windows.Forms.ToolStripMenuItem "官方文档"
$miDocs.Add_Click({ Show-CompanionDialog 'docs' })
[void]$menuTools.Items.Add($miRules)
[void]$menuTools.Items.Add($miSkills)
[void]$menuTools.Items.Add($miDocs)
$lstTools.ContextMenuStrip = $menuTools
$menuTools.Add_Opening({
    param($s, $e)
    $n = $lstTools.GetNodeAt($lstTools.PointToClient([System.Windows.Forms.Cursor]::Position))
    if (-not $n) { $n = $lstTools.SelectedNode }   # 程序化 Show（行内按钮）时用已选中行兜底
    if ($n) { $lstTools.SelectedNode = $n }
    $isCustom = ($n -and $n.Tag -is [hashtable] -and $n.Tag.custom)
    $isTool = ($n -and $n.Tag -is [hashtable] -and $n.Tag.toolId)
    $installed = ($isTool -and $n.Tag.installed)
    $plan = $script:toolPlans[$n.Tag.toolId]
    $miScan.Visible = [bool]$installed
    $miMove.Visible = [bool]$installed
    $miMove.Enabled = [bool]($installed -and $plan -and $plan.movable)   # 不可转移的置灰并保留提示语义
    $miRules.Visible = [bool]$isTool
    $miSkills.Visible = [bool]$isTool
    $miDocs.Visible = [bool]$isTool
    $miInspectTool.Visible = [bool]$installed
    $miRemoveCustom.Visible = [bool]$isCustom
    if (-not ($isCustom -or $isTool)) { $e.Cancel = $true }
})
# 菜单项行高舒展：统一内距（对齐桌面端菜单的呼吸感）
foreach ($it in $menuTools.Items) {
    if ($it -is [System.Windows.Forms.ToolStripMenuItem]) {
        $it.Padding = New-Object System.Windows.Forms.Padding(2, 5, 8, 5)
    }
}
Set-MenuTheme

$leftHeader = New-Object System.Windows.Forms.Panel
$leftHeader.Dock = 'Top'
$leftHeader.Height = 64  # 标题/副标题间距放宽后需要更高
$leftHeader.BackColor = $T.Surface
$leftPanel.Controls.Add($leftHeader)

# 侧栏右边分隔线（对齐桌面端 border-right: 1px border-subtle）
$sideDivider = New-Object System.Windows.Forms.Panel
$sideDivider.Dock = 'Right'
$sideDivider.Width = 1
$sideDivider.BackColor = $T.Border
$leftPanel.Controls.Add($sideDivider)

$lblLeftTitle = New-Object System.Windows.Forms.Label
$lblLeftTitle.Text = "AI 工具"
$lblLeftTitle.AutoSize = $true
$lblLeftTitle.Font = $fontH2
$lblLeftTitle.ForeColor = $T.Text
$lblLeftTitle.Location = New-Object System.Drawing.Point(18, 10)
$leftHeader.Controls.Add($lblLeftTitle)

$lblLeftCount = New-Object System.Windows.Forms.Label
$lblLeftCount.Text = "正在检测…"
$lblLeftCount.AutoSize = $true
$lblLeftCount.Font = $fontSmall
$lblLeftCount.ForeColor = $T.TextDim
$lblLeftCount.Location = New-Object System.Drawing.Point(18, 40)  # 标题 16px 行高约 22px，留 8px 间隙
$leftHeader.Controls.Add($lblLeftCount)

# --- ② 标题栏（Top） ---
$titleBar = New-Object System.Windows.Forms.Panel
$titleBar.Dock = 'Top'
$titleBar.Height = 64
$titleBar.BackColor = $T.Surface
$form.Controls.Add($titleBar)

$accentStrip = New-Object System.Windows.Forms.Panel
$accentStrip.Dock = 'Left'
$accentStrip.Width = 4
$accentStrip.BackColor = $T.Accent
# 渐变竖条：Accent → AccentBg 垂直渐变 + 光晕（对齐桌面端 .titlebar-bar 的品牌条语言）
$accentStrip.Add_Paint({
    param($s, $e)
    try {
        $r = [System.Drawing.Rectangle]::new(0, 0, $s.ClientSize.Width, $s.ClientSize.Height)
        $gb = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
            $r, $T.Accent, $T.AccentBg, [System.Drawing.Drawing2D.LinearGradientMode]::Vertical)
        $e.Graphics.FillRectangle($gb, $r)
        $gb.Dispose()
    } catch { }
})
$titleBar.Controls.Add($accentStrip)

$lblTitle = New-Object System.Windows.Forms.Label
$lblTitle.Text = "AI 空间管家"
$lblTitle.AutoSize = $true
$lblTitle.Font = $fontTitle
$lblTitle.ForeColor = $T.Text
$lblTitle.Location = New-Object System.Drawing.Point(20, 10)
$titleBar.Controls.Add($lblTitle)

$lblSub = New-Object System.Windows.Forms.Label
$lblSub.Text = "AI SpaceKeeper · AI 工具空间管理 · 智能安全分级"
$lblSub.AutoSize = $true
$lblSub.Font = $fontSmall
$lblSub.ForeColor = $T.TextDim
$lblSub.Location = New-Object System.Drawing.Point(22, 40)
$titleBar.Controls.Add($lblSub)

# --- ③ 状态栏（Bottom） ---
$statusBar = New-Object System.Windows.Forms.Panel
$statusBar.Dock = 'Bottom'
$statusBar.Height = 28
$statusBar.BackColor = $T.Surface
$form.Controls.Add($statusBar)

$statusBorder = New-Object System.Windows.Forms.Panel
$statusBorder.Dock = 'Top'
$statusBorder.Height = 1
$statusBorder.BackColor = $T.Border
$statusBar.Controls.Add($statusBorder)

$statusLbl = New-Object System.Windows.Forms.Label
$statusLbl.Text = "就绪 · F5 可快速扫描"
$statusLbl.Dock = 'Fill'
$statusLbl.Font = $fontSmall
$statusLbl.ForeColor = $T.TextDim
$statusLbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
$statusLbl.Padding = New-Object System.Windows.Forms.Padding(18, 0, 0, 0)
$statusBar.Controls.Add($statusLbl)

# 块状跑马灯（扫描时显示于状态栏右侧，与桌面版一致）：5 格轨道 2 格亮窗循环
$mqPanel = New-Object System.Windows.Forms.Panel
$mqPanel.Dock = 'Right'
$mqPanel.Width = [int](104 * $script:DpiScale)
$mqPanel.BackColor = $T.Surface
# -1 = 空闲不绘制；0-4 = 亮窗起始格（每 tick 右移 1 格循环）
$script:mqOffset = -1
$mqPanel.Add_Paint({
    param($s, $e)
    $g = $e.Graphics
    if ($script:mqOffset -lt 0) { return }
    $scale = [double]$script:DpiScale
    $cell = [int](12 * $scale); $gap = [int](4 * $scale)
    $total = (5 * $cell) + (4 * $gap)
    $x0 = [int](($s.ClientSize.Width - $total) / 2)
    $y0 = [int](($s.ClientSize.Height - $cell) / 2)
    for ($i = 0; $i -lt 5; $i++) {
        $x = $x0 + ($i * ($cell + $gap))
        if ((($i - $script:mqOffset + 5) % 5) -lt 2) {
            $b = New-Object System.Drawing.SolidBrush($T.Accent)
            $g.FillRectangle($b, $x, $y0, $cell, $cell)
            $b.Dispose()
        } else {
            $p = New-Object System.Drawing.Pen($T.CkBorder2)
            $g.DrawRectangle($p, $x, $y0, ($cell - 1), ($cell - 1))
            $p.Dispose()
        }
    }
})
$statusBar.Controls.Add($mqPanel)

# ============ 4. 后台任务框架（核心：不阻塞 UI） ============
$script:worker = $null
$script:workerCanceled = $false
$script:progress = [hashtable]::Synchronized(@{ total = 0; done = 0; current = '' })

# 主界面「忙碌」判定：只有扫描/清理/搬家这类带进度的任务才算忙碌。
# 只读体检走 Passive 任务，它占住 worker 槽位（避免与扫描并发），但不改主界面外观：
# 不显示停止按钮、不禁用工具栏、不转圈、工具列表也不锁定。
function Test-BgBusy {
    if ($null -eq $script:worker) { return $false }
    return (-not [bool]$script:worker.Passive)
}
$script:suppressCheck = $false

$script:workerTimer = New-Object System.Windows.Forms.Timer
$script:workerTimer.Interval = 250
$script:workerTimer.Add_Tick({
    if (-not $script:worker) { $script:workerTimer.Stop(); return }
    $w = $script:worker
    $elapsed = [int]((Get-Date) - $w.Started).TotalSeconds

    if (-not [bool]$w.Passive) {
        # 状态文字
        $p = $script:progress
        if ($p -and $p.total -gt 0) {
            $statusLbl.Text = "$($w.Label)  $($p.done)/$($p.total) · $($p.current)   (${elapsed}s)"
        } else {
            $statusLbl.Text = "$($w.Label)   (${elapsed}s)"
        }

        # 跑马灯（块状：2 格亮窗在 5 格轨道循环，250ms 移 1 格）
        $script:mqOffset = ($script:mqOffset + 1) % 5
        $mqPanel.Invalidate()
    }

    if (-not $w.Handle.IsCompleted) { return }

    $script:workerTimer.Stop()
    $wasCanceled = $script:workerCanceled
    $out = $null
    $errText = ''
    try {
        $out = $w.PS.EndInvoke($w.Handle)
        foreach ($er in $w.PS.Streams.Error) { $errText += "$($er.Exception.Message); " }
    } catch {
        if (-not $wasCanceled) { $errText = $_.Exception.Message }
    }
    try { $w.PS.Dispose() } catch {}
    $script:worker = $null
    $script:workerCanceled = $false
    if (-not [bool]$w.Passive) {
        $script:progress.total = 0
        $script:progress.done = 0
        $script:mqOffset = -1
        $mqPanel.Invalidate()
        if ($btnStop.Parent -eq $gridBtns) { $btnStop.Enabled = $false }   # 网格模式常驻，只禁用
        else { $btnStop.Visible = $false; $btnStop.Enabled = $true }
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
        Set-ButtonsEnabled $true
    }

    if ($wasCanceled) {
        $statusLbl.Text = "已停止 · 已取消本次操作"
        if (-not $script:allScanItems -or $script:allScanItems.Count -eq 0) { Update-Stats @() }
        return
    }
    if ($errText) { Log "worker 错误: $errText" }

    & $w.OnDone $out $errText
})

function Set-ButtonsEnabled([bool]$enabled) {
    $btnScanAll.Enabled = $enabled
    $btnSafe.Enabled = $enabled
    $btnInvert.Enabled = $enabled
    $btnClean.Enabled = $enabled
    $btnExpand.Enabled = $enabled
    # 忙碌时隐藏次要按钮（只看关联 / 展开全部），避免工具栏拥挤溢出
    $btnOnlyRelated.Visible = $enabled
    $btnExpand.Visible = $enabled
    if ($enabled) { Update-MoveButton } else { $btnMove.Enabled = $false }
    # 注意：绝不要禁用 TreeView。禁用的 TreeView 会丢弃深色 BackColor 变成白底，
    # 导致白色文字看不见（点击左侧后变白块就是这个原因）。
    # 忙碌时的锁定由 BeforeSelect 拦截 + 行内按钮灰化实现。
    $lstTools.Invalidate()
}

function Start-BgTask {
    param(
        [string]$Label,
        [string]$ScriptText,
        [object[]]$ArgList,
        [scriptblock]$OnDone,
        # Passive：只读任务（如系统体检），占住 worker 槽位但不改变主界面忙碌外观
        [switch]$Passive
    )
    if ($script:worker) {
        $statusLbl.Text = "正在处理中，请稍候…"
        return $false
    }
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($ScriptText)
    foreach ($a in $ArgList) { [void]$ps.AddArgument($a) }

    $handle = $ps.BeginInvoke()
    $script:worker = @{
        PS      = $ps
        Handle  = $handle
        Started = Get-Date
        Label   = $Label
        OnDone  = $OnDone
        Passive = [bool]$Passive
    }
    $script:workerCanceled = $false
    if (-not $Passive) {
        $script:progress.total = 0
        $script:progress.done = 0
        $script:progress.current = ''
        $script:mqOffset = 0
        $mqPanel.Invalidate()
        $btnStop.Enabled = $true
        $btnStop.Visible = $true
        $form.Cursor = [System.Windows.Forms.Cursors]::AppStarting
        Set-ButtonsEnabled $false
    }
    $script:workerTimer.Start()
    return $true
}

$script:scanScript = @'
param($ctx)
$ErrorActionPreference = 'SilentlyContinue'
Import-Module $ctx.modulePath -Force -ErrorAction Stop
$progress = $ctx.progress

if ($ctx.toolIds -and $ctx.toolIds.Count -gt 0) {
    $db = @(Get-AIToolDatabase)
    $list = @($db | Where-Object { $ctx.toolIds -contains $_.id })
} else {
    $list = @(Get-AIToolDatabase | Where-Object { $_.installed })
}

$progress.total = $list.Count
$progress.done = 0
$all = @()

foreach ($t in $list) {
    $progress.current = [string]$t.name
    try {
        $json = Scan-AIToolStorage -ToolId $t.id -JsonOutput
        if ($json -and ([string]$json).Length -gt 10) {
            $p = @($json | ConvertFrom-Json)
            if ($p.Count -eq 1 -and $p[0] -is [System.Array]) { $p = @($p[0]) }
            $all += $p
        }
    } catch { }
    $progress.done = [int]$progress.done + 1
}

return (@($all) | ConvertTo-Json -Depth 4)
'@

$script:cleanScript = @'
param($ctx)
$targets = $ctx.targets
$progress = $ctx.progress
$progress.total = $targets.Count
$progress.done = 0

Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction SilentlyContinue

$freed = [long]0
$ok = 0
$fail = 0
$skip = 0
$msgs = @()
$done = @()

foreach ($t in $targets) {
    $progress.current = [string]$t.name
    try {
        if (-not (Test-Path -LiteralPath $t.path)) {
            $progress.done = [int]$progress.done + 1
            continue
        }
        $sz = [long]$t.sizeBytes
        # 已转移的目录（目录联接）只删除链接不会释放空间，跳过以免误删真实数据
        if (Test-Path -LiteralPath $t.path -PathType Container) {
            $ti = Get-Item -LiteralPath $t.path -Force
            if ($ti.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                $skip++
                $msgs += "$($t.name) — 该目录已转移到其他位置，请到新位置清理或先删除联接"
                $done += [PSCustomObject]@{ path = $t.path; sizeBytes = $sz; toolId = $t.toolId; ok = $false; skipped = $true; error = "已转移目录，清理时跳过" }
                $progress.done = [int]$progress.done + 1
                continue
            }
        }
        # 默认移入回收站（可还原），避免误删无法恢复
        if (Test-Path -LiteralPath $t.path -PathType Container) {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory(
                $t.path,
                [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
                [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin)
        } else {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(
                $t.path,
                [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
                [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin)
        }
        if (Test-Path -LiteralPath $t.path) { throw "仍存在（可能被占用）" }
        $freed += $sz
        $ok++
        $done += [PSCustomObject]@{ path = $t.path; sizeBytes = $sz; toolId = $t.toolId; ok = $true }
    } catch {
        $fail++
        $msgs += "$($t.name) — $($_.Exception.Message)"
        $done += [PSCustomObject]@{ path = $t.path; sizeBytes = [long]$t.sizeBytes; toolId = $t.toolId; ok = $false; error = "$($_.Exception.Message)" }
    }
    $progress.done = [int]$progress.done + 1
}

[PSCustomObject]@{ freed = $freed; ok = $ok; fail = $fail; skip = $skip; msgs = $msgs; items = $done }
'@

# 目录转移：在后台 runspace 中执行（复制到新位置 + 原路径建立目录联接）
$script:moveScript = @'
param($ctx)
$ErrorActionPreference = 'Stop'
Import-Module $ctx.modulePath -Force -ErrorAction Stop
$progress = $ctx.progress
$srcs = @()
if ($ctx.sources) { $srcs = @($ctx.sources) } elseif ($ctx.source) { $srcs = @($ctx.source) }
$progress.total = $srcs.Count
$progress.done = 0
$items = @()
foreach ($s in $srcs) {
    $progress.current = (Split-Path $s -Leaf)
    try {
        $items += (Move-ToLinkedLocation -SourcePath $s -TargetParent $ctx.targetParent)
    } catch {
        $items += [PSCustomObject]@{ ok = $false; source = $s; target = ''; sizeBytes = 0; error = $_.Exception.Message }
    }
    $progress.done = [int]$progress.done + 1
}
$items
'@

# ============ 5. 界面逻辑 ============
function New-Chip([string]$text, $color) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = "● " + $text
    $l.AutoSize = $true
    $l.ForeColor = $color
    $l.Font = $fontSmall
    $l.Margin = New-Object System.Windows.Forms.Padding(0, 14, 18, 0)
    return $l
}

function Update-Stats($items) {
    $flowStats.SuspendLayout()
    $flowStats.Controls.Clear()
    if (-not $items -or $items.Count -eq 0) {
        $flowStats.Controls.Add((New-Chip "尚未扫描 · 点「扫描全部」开始" $T.TextDim))
        $flowStats.ResumeLayout()
        Update-Suggestions $null
        return
    }
    $total  = ($items | Measure-Object sizeBytes -Sum).Sum
    $safe   = ($items | Where-Object { $_.assessment -eq 'safe' } | Measure-Object sizeBytes -Sum).Sum
    $check  = ($items | Where-Object { $_.assessment -eq 'safe-but-check' } | Measure-Object sizeBytes -Sum).Sum
    $warn   = ($items | Where-Object { $_.assessment -eq 'warning' } | Measure-Object sizeBytes -Sum).Sum
    $danger = ($items | Where-Object { $_.assessment -eq 'danger' } | Measure-Object sizeBytes -Sum).Sum

    $flowStats.Controls.Add((New-Chip "共 $(Format-Sz $total)" $T.TextDim))
    $flowStats.Controls.Add((New-Chip "可清理 $(Format-Sz $safe)" $T.Safe))
    $flowStats.Controls.Add((New-Chip "建议确认 $(Format-Sz $check)" $T.Check))
    $flowStats.Controls.Add((New-Chip "需留意 $(Format-Sz $warn)" $T.Warn))
    $flowStats.Controls.Add((New-Chip "勿删 $(Format-Sz $danger)" $T.Danger))
    $flowStats.ResumeLayout()
    Update-Suggestions $items
}

# 扫描建议（离线规则引擎，与桌面版 core/suggestions.rs 同构；纯本地无联网）
# 图标用 ● ▲ ■ ◆（BMP 几何符号）：Label 的 GDI 文本渲染对 💡📦 等增补平面 emoji 无回退，会显示成方框
function Update-Suggestions($items) {
    if (-not $items -or $items.Count -eq 0) {
        $lblSuggest.Text = "● 本次扫描暂无可清理项"
        return
    }
    $sug = @()
    $safeItems = @($items | Where-Object { $_.assessment -eq 'safe' } | Sort-Object { [long]$_.sizeBytes } -Descending)
    if ($safeItems.Count -gt 0) {
        $sug += "● $($safeItems[0].parentName)$($safeItems[0].name) 占 $(Format-Sz $safeItems[0].sizeBytes)，可安全清理"
    }
    $checkItems = @($items | Where-Object { $_.assessment -eq 'safe-but-check' } | Sort-Object { [long]$_.sizeBytes } -Descending)
    if ($checkItems.Count -gt 0) {
        $sug += "▲ $($checkItems[0].parentName)$($checkItems[0].name) 占 $(Format-Sz $checkItems[0].sizeBytes)，建议确认后再清理"
    }
    $dangerItems = @($items | Where-Object { $_.assessment -eq 'danger' } | Sort-Object { [long]$_.sizeBytes } -Descending)
    if ($dangerItems.Count -gt 0 -and [long]$dangerItems[0].sizeBytes -gt 500MB) {
        $sug += "■ $($dangerItems[0].parentName)$($dangerItems[0].name) 属勿删项，可用「转移」搬去其他盘腾出空间"
    }
    if ($dangerItems.Count -gt 0) {
        $sug += "◆ 已有 $($dangerItems.Count) 项被标记勿删，列表中已禁用勾选保护"
    }
    if ($sug.Count -eq 0) { $sug += "💡 本次扫描暂无可清理项" }
    if ($sug.Count -gt 5) { $sug = $sug[0..4] }
    $lblSuggest.Text = ($sug -join '　')
}

function Show-Detail($item) {
    if (-not $item) {
        $lblRisk.Text = "● 提示"
        $lblRisk.ForeColor = $T.TextDim
        $lblDetailName.Text = "选中列表中的项目，查看评估详情"
        $lblDetailDesc.Text = ""
        $lblDetailReason.Text = ""
        $lblDetailSuggest.Text = ""
        $lblDetailPath.Text = ""
        return
    }
    $lblRisk.Text = "● " + (Get-RiskLabel $item.assessment)
    $lblRisk.ForeColor = Get-RiskColor $item.assessment
    $lblDetailName.Text = "$($item.name)   ·   $($item.sizeHuman)"
    $lblDetailName.ForeColor = $T.Text

    # 中文解释 / 关联的项目或会话（有关联时优先展示关联）
    $descText = ""
    $hasRelated = ($item.PSObject.Properties['relatedTo'] -and $item.relatedTo)
    if ($hasRelated) {
        $descText = "" + $item.relatedTo
        if ($item.PSObject.Properties['description'] -and $item.description) {
            $descText += "　｜　说明：$($item.description)"
        }
    } elseif ($item.PSObject.Properties['description'] -and $item.description) {
        $descText = "说明：$($item.description)"
    }
    $lblDetailDesc.Text = $descText

    $lblDetailReason.Text = "评估理由：$($item.reason)"
    $lblDetailSuggest.Text = "清理建议：$($item.suggestion)"
    $lblDetailPath.Text = $item.path
}

# 改清理按钮文字：宽度随之自适应，并保持「清理选中」右对齐、「操作记录」紧贴其左侧
function Set-CleanBtnText([string]$text) {
    $btnClean.Text = $text
    $btnClean.Width = Measure-BtnWidth $text $btnClean
    $btnClean.Left = $rightBtns.Width - $btnClean.Width - $script:RightGroupPad
    if ($btnLog) { $btnLog.Left = $btnClean.Left - $btnLog.Width - 16 }
}

function Update-CheckedInfo {
    $items = Get-CheckedItems
    if (-not $items -or $items.Count -eq 0) {
        Set-CleanBtnText "🗑 清理选中"
        return
    }
    $sz = ($items | Measure-Object sizeBytes -Sum).Sum
    Set-CleanBtnText "🗑 清理 $(Format-Sz $sz)"
}

function Show-InsightDialog([string]$Title, [string]$Body, [string]$Path, [switch]$Modeless) {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = $Title
    $dlg.StartPosition = 'CenterParent'
    $dlg.Size = New-Object System.Drawing.Size(940, 640)
    $dlg.MinimumSize = New-Object System.Drawing.Size(620, 400)
    $dlg.BackColor = $T.Bg
    $dlg.ForeColor = $T.Text
    $dlg.Font = $fontBase
    $dlg.ShowInTaskbar = $false
    $dlg.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
    $dlg.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi

    $dlg.Add_Shown({
        # 取消首次进入时的全选高亮，并把标题栏改成深色
        try {
            $dark = $script:DarkTitleValue
            [void][Win32.DarkTitle]::DwmSetWindowAttribute($dlg.Handle, 20, [ref]$dark, 4)
            [void][Win32.DarkTitle]::DwmSetWindowAttribute($dlg.Handle, 19, [ref]$dark, 4)
        } catch {}
        $txt.SelectionStart = 0
        $txt.SelectionLength = 0
        $btnClose.Focus()
    })

    $txt = New-Object System.Windows.Forms.TextBox
    $txt.Multiline = $true
    $txt.ReadOnly = $true
    $txt.ScrollBars = 'Both'
    $txt.WordWrap = $false
    $txt.Dock = 'Fill'
    $txt.BackColor = $T.Bg
    $txt.ForeColor = $T.Text
    $txt.BorderStyle = 'None'
    $txt.TabStop = $false
    $txt.Font = New-Object System.Drawing.Font('Consolas', 10.5)  # 与正文 14px 对齐
    $txt.Text = $Body

    $txtHost = New-Object System.Windows.Forms.Panel
    $txtHost.Dock = 'Fill'
    $txtHost.Padding = New-Object System.Windows.Forms.Padding(14, 10, 14, 10)
    $txtHost.BackColor = $T.Bg
    $txtHost.Controls.Add($txt)
    $dlg.Controls.Add($txtHost)

    $bar = New-Object System.Windows.Forms.Panel
    $bar.Dock = 'Bottom'
    $bar.Height = 54
    $bar.BackColor = $T.Surface
    $dlg.Controls.Add($bar)

    $lblTitle = New-Object System.Windows.Forms.Label
    $lblTitle.Text = $Title
    $lblTitle.Dock = 'Top'
    $lblTitle.Height = 42
    $lblTitle.TextAlign = 'MiddleLeft'
    $lblTitle.Padding = New-Object System.Windows.Forms.Padding(14, 0, 0, 0)
    $lblTitle.Font = $fontBold
    $lblTitle.ForeColor = $T.Text
    $lblTitle.BackColor = $T.Surface2
    $dlg.Controls.Add($lblTitle)

    $btnClose = New-Btn "关闭" 'primary' 96
    $btnClose.Anchor = 'Top,Right'
    $btnClose.Location = New-Object System.Drawing.Point(($dlg.ClientSize.Width - 96 - 16), 10)
    $btnClose.Add_Click({ $dlg.Close() })
    $bar.Controls.Add($btnClose)

    $btnCopy = New-Btn "📋 复制报告" 'ghost' 118
    $btnCopy.Anchor = 'Top,Right'
    $btnCopy.Location = New-Object System.Drawing.Point(($dlg.ClientSize.Width - 96 - 16 - 118 - 8), 10)
    $btnCopy.Add_Click({ try { [System.Windows.Forms.Clipboard]::SetText($Body) } catch {} })
    $bar.Controls.Add($btnCopy)

    $btnOpen = New-Btn "📂 打开位置" 'ghost' 118
    $btnOpen.Anchor = 'Top,Right'
    $btnOpen.Location = New-Object System.Drawing.Point(($dlg.ClientSize.Width - 96 - 16 - 118 - 8 - 118 - 8), 10)
    $btnOpen.Add_Click({
        if ($Path -and (Test-Path -LiteralPath $Path)) {
            if (Test-Path -LiteralPath $Path -PathType Container) { Start-Process explorer.exe "`"$Path`"" }
            else { Start-Process explorer.exe "/select,`"$Path`"" }
        }
    })
    $bar.Controls.Add($btnOpen)

    if ($Modeless) { $dlg.Show() } else { [void]$dlg.ShowDialog($form) }
    return $dlg
}

# 规则 / 技能 / 文档 三页签体检对话框（与桌面版弹窗同构，纯只读）
function Show-CompanionDialog([string]$Tab, [switch]$Modeless) {
    $n = $lstTools.SelectedNode
    if (-not ($n -and $n.Tag -is [hashtable] -and $n.Tag.toolId)) { return }
    $tool = Get-AIToolDatabase -ToolId $n.Tag.toolId | Select-Object -First 1
    if (-not $tool) { return }

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "规则与技能 · $($tool.name)"
    $dlg.StartPosition = 'CenterParent'
    $dlg.Size = New-Object System.Drawing.Size(820, 560)
    $dlg.MinimumSize = New-Object System.Drawing.Size(640, 420)
    $dlg.BackColor = $T.Bg
    $dlg.ForeColor = $T.Text
    $dlg.Font = $fontBase
    $dlg.ShowInTaskbar = $false
    try { $icoFile = Join-Path $script:AppRoot "AI-SpaceKeeper.ico"; if (Test-Path -LiteralPath $icoFile) { $dlg.Icon = New-Object System.Drawing.Icon($icoFile) } } catch { }
    $dlg.Add_Shown({
        try {
            $dark = $script:DarkTitleValue
            [void][Win32.DarkTitle]::DwmSetWindowAttribute($dlg.Handle, 20, [ref]$dark, 4)
            [void][Win32.DarkTitle]::DwmSetWindowAttribute($dlg.Handle, 19, [ref]$dark, 4)
        } catch {}
    })

    $tabs = New-Object System.Windows.Forms.TabControl
    $tabs.Dock = 'Fill'
    $tabs.BackColor = $T.Bg
    # 页签自绘：选中 = Surface2 底 + 正文色 + Accent 下划线，未选 = Bg 底 + 弱色
    $tabs.DrawMode = [System.Windows.Forms.TabDrawMode]::OwnerDrawFixed
    $tabs.SizeMode = 'Fixed'
    $tabs.ItemSize = New-Object System.Drawing.Size(112, 32)
    $tabs.Add_DrawItem({
        param($s, $e)
        if ($e.Index -lt 0) { return }
        $sel = ($s.SelectedIndex -eq $e.Index)
        $bg = $(if ($sel) { $T.Surface2 } else { $T.Bg })
        $b = New-Object System.Drawing.SolidBrush($bg)
        $e.Graphics.FillRectangle($b, $e.Bounds)
        $b.Dispose()
        $tc = $(if ($sel) { $T.Text } else { $T.TextDim })
        [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $s.TabPages[$e.Index].Text, $fontBase, $e.Bounds, $tc,
            ([System.Windows.Forms.TextFormatFlags]::HorizontalCenter -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix))
        if ($sel) {
            $ab = New-Object System.Drawing.SolidBrush($T.Accent)
            $e.Graphics.FillRectangle($ab, ($e.Bounds.X + 12), ($e.Bounds.Bottom - 3), ($e.Bounds.Width - 24), 2)
            $ab.Dispose()
        }
    })
    foreach ($def in @(@('rules', '规则文件'), @('skills', '技能推荐'), @('docs', '官方文档'))) {
        $tp = New-Object System.Windows.Forms.TabPage
        $tp.Text = $def[1]
        $tp.UseVisualStyleBackColor = $false
        $tp.BackColor = $T.Surface
        [void]$tabs.TabPages.Add($tp)
        # 外包一层带内距的 Panel：TabPage.Padding 对 Dock=Fill 子控件不生效
        $lvHost = New-Object System.Windows.Forms.Panel
        $lvHost.Dock = 'Fill'
        $lvHost.Padding = New-Object System.Windows.Forms.Padding(8)
        $lvHost.BackColor = $T.Surface
        $tp.Controls.Add($lvHost)
        $lv = New-Object System.Windows.Forms.ListView
        $lv.View = 'Details'
        $lv.FullRowSelect = $true
        $lv.MultiSelect = $false
        $lv.HideSelection = $true
        $lv.Dock = 'Fill'
        $lv.BackColor = $T.Surface2
        $lv.ForeColor = $T.Text
        $lv.BorderStyle = 'None'
        $lv.Name = "lv_$($def[0])"
        $lv.Tag = @{}
        $lvHost.Controls.Add($lv)
        Set-LvStyle $lv
    }
    $dlg.Controls.Add($tabs)
    Add-TabStripMask $tabs $dlg

    # 底部：提示 + 操作按钮（打开位置 / 跳转 / 关闭）；分隔线垫在按钮栏上沿
    $sep = New-Object System.Windows.Forms.Panel
    $sep.Dock = 'Bottom'
    $sep.Height = 1
    $sep.BackColor = $T.Border
    $dlg.Controls.Add($sep)
    $bar = New-Object System.Windows.Forms.Panel
    $bar.Dock = 'Bottom'
    $bar.Height = 54
    $bar.BackColor = $T.Surface
    $dlg.Controls.Add($bar)

    $btnClose = New-Btn "关闭" 'primary' 90
    $btnClose.Anchor = 'Top,Right'
    $btnClose.Location = New-Object System.Drawing.Point(($dlg.ClientSize.Width - 90 - 16), 11)
    $btnClose.Add_Click({ $dlg.Close() })
    $bar.Controls.Add($btnClose)

    $btnJump = New-Btn "↗ 跳转" 'ghost' 100
    $btnJump.Anchor = 'Top,Right'
    $btnJump.Location = New-Object System.Drawing.Point(($dlg.ClientSize.Width - 90 - 16 - 100 - 8), 11)
    $btnJump.Enabled = $false
    $btnJump.Add_Click({
        $lv = $tabs.SelectedTab.Controls[0].Controls[0]
        if (-not $lv) { return }
        $u = $lv.SelectedItems[0].SubItems['url'].Text
        if ($u) { Start-Process $u }
    })
    $bar.Controls.Add($btnJump)

    $btnOpen = New-Btn "📂 打开位置" 'ghost' 118
    $btnOpen.Anchor = 'Top,Right'
    $btnOpen.Location = New-Object System.Drawing.Point(($dlg.ClientSize.Width - 90 - 16 - 100 - 8 - 118 - 8), 11)
    $btnOpen.Enabled = $false
    $btnOpen.Add_Click({
        $lv = $tabs.SelectedTab.Controls[0].Controls[0]
        if (-not $lv) { return }
        $p = $lv.SelectedItems[0].SubItems['path'].Text
        if ($p -and (Test-Path -LiteralPath $p)) {
            if (Test-Path -LiteralPath $p -PathType Container) { Start-Process explorer.exe "`"$p`"" }
            else { Start-Process explorer.exe "/select,`"$p`"" }
        }
    })
    $bar.Controls.Add($btnOpen)

    # 提示标签最后加入（z 序垫底）：Dock=Fill 若先加入会把绝对定位的按钮盖住
    $lblHint = New-Object System.Windows.Forms.Label
    $lblHint.Dock = 'Fill'
    $lblHint.ForeColor = $T.TextDim
    $lblHint.Font = $fontSmall
    $lblHint.TextAlign = 'MiddleLeft'
    $lblHint.Padding = New-Object System.Windows.Forms.Padding(14, 0, 0, 0)
    $lblHint.Text = "只读体检：不会创建、修改或删除任何规则文件"
    $bar.Controls.Add($lblHint)

    # 切换页签时刷新底部按钮可用性（构造期首签加入也会触发一次，此时层级未就绪）
    $tabs.Add_SelectedIndexChanged({
        $lv = $null
        try { $lv = $this.SelectedTab.Controls[0].Controls[0] } catch { }
        if ($lv) { Sync-LvColumns $lv }
        $hasSel = ($lv -and $lv.SelectedItems.Count -gt 0)
        $pCell = $(if ($hasSel) { $lv.SelectedItems[0].SubItems['path'] } else { $null })
        $uCell = $(if ($hasSel) { $lv.SelectedItems[0].SubItems['url'] } else { $null })
        $btnOpen.Enabled = [bool]($pCell -and $pCell.Text)
        $btnJump.Enabled = [bool]($uCell -and $uCell.Text)
    })

    # --- 页 1：规则文件体检（真实文件系统状态） ---
    $lvRules = $tabs.TabPages[0].Controls[0].Controls[0]
    $c = $lvRules.Columns.Add("名称", 170); $c.Name = 'name'
    $c = $lvRules.Columns.Add("状态", 92); $c.Name = 'status'
    $c = $lvRules.Columns.Add("大小", 92); $c.Name = 'size'
    $c = $lvRules.Columns.Add("修改时间", 132); $c.Name = 'mtime'
    $c = $lvRules.Columns.Add("路径", 220); $c.Name = 'path'
    $rulesProp = $tool.PSObject.Properties['rulesFiles']
    if ($rulesProp -and $rulesProp.Value) {
        foreach ($rf in @($rulesProp.Value)) {
            $rp = $null
            try { $rp = Resolve-EnvironmentMacros $rf.path } catch { }
            $it = New-Object System.Windows.Forms.ListViewItem([string]$rf.name)
            $exists = $false; $szText = ""; $mtText = ""
            if ($rp -and (Test-Path -LiteralPath $rp)) {
                $exists = $true
                try {
                    $fi = Get-Item -LiteralPath $rp -Force
                    if ($fi.PSIsContainer) {
                        $bytes = Get-PathSize $rp
                        $szText = Format-FileSize ([long]$bytes)
                    } else { $szText = Format-FileSize $fi.Length; $mtText = $fi.LastWriteTime.ToString('yyyy-MM-dd HH:mm') }
                    $mtText = $fi.LastWriteTime.ToString('yyyy-MM-dd HH:mm')
                } catch { }
            }
            $it.SubItems.Add($(if ($exists) { "已配置" } else { "未配置" })) | Out-Null
            $it.SubItems.Add($szText) | Out-Null
            $it.SubItems.Add($mtText) | Out-Null
            $it.SubItems.Add($(if ($rp) { $rp } else { [string]$rf.path })) | Out-Null
            $it.SubItems[$it.SubItems.Count - 1].Name = 'path'
            $it.SubItems[0].Name = 'name'
            $it.SubItems[1].Name = 'status'
            $it.SubItems[2].Name = 'size'
            $it.SubItems[3].Name = 'mtime'
            $it.UseItemStyleForSubItems = $true
            if ($exists) { $it.ForeColor = $T.Text } else { $it.ForeColor = $T.TextDim }
            [void]$lvRules.Items.Add($it)
            if ($rp) { $lvRules.Tag[$it.Index] = $rp }
        }
        # 未配置项的指引写进提示行
        $lblHint.Text = "只读体检：不会创建、修改或删除任何规则文件。未配置项可在工具官网文档指引的路径创建。"
    }

    # --- 页 2：技能推荐 ---
    $lvTips = $tabs.TabPages[1].Controls[0].Controls[0]
    $c = $lvTips.Columns.Add("名称", 190); $c.Name = 'name'
    $c = $lvTips.Columns.Add("用途", 240); $c.Name = 'desc'
    $c = $lvTips.Columns.Add("获取方式", 260); $c.Name = 'acquire'
    $tipsProp = $tool.PSObject.Properties['skillTips']
    if ($tipsProp -and $tipsProp.Value) {
        foreach ($tip in @($tipsProp.Value)) {
            # tools.json 使用 purpose / howTo；兼容旧字段 desc / acquire
            $tipDesc = ''
            if ($tip.PSObject.Properties['purpose'] -and $tip.purpose) { $tipDesc = [string]$tip.purpose }
            elseif ($tip.PSObject.Properties['desc'] -and $tip.desc) { $tipDesc = [string]$tip.desc }
            $tipAcquire = ''
            if ($tip.PSObject.Properties['howTo'] -and $tip.howTo) { $tipAcquire = [string]$tip.howTo }
            elseif ($tip.PSObject.Properties['acquire'] -and $tip.acquire) { $tipAcquire = [string]$tip.acquire }
            $it = New-Object System.Windows.Forms.ListViewItem([string]$tip.name)
            $it.SubItems.Add($tipDesc) | Out-Null
            $it.SubItems.Add($tipAcquire) | Out-Null
            $it.SubItems[0].Name = 'name'; $it.SubItems[1].Name = 'desc'; $it.SubItems[2].Name = 'acquire'
            $it.SubItems.Add($(if ($tip.PSObject.Properties['url'] -and $tip.url) { [string]$tip.url } else { "" })) | Out-Null
            $it.SubItems[$it.SubItems.Count - 1].Name = 'url'
            $it.SubItems.Add($(if ($tip.PSObject.Properties['url'] -and $tip.url) { "" } else { "" })) | Out-Null
            $it.SubItems[$it.SubItems.Count - 1].Name = 'path'
            [void]$lvTips.Items.Add($it)
        }
    }

    # --- 页 3：官方文档 ---
    $lvDocs = $tabs.TabPages[2].Controls[0].Controls[0]
    $c = $lvDocs.Columns.Add("名称", 220); $c.Name = 'name'
    $c = $lvDocs.Columns.Add("链接", 500); $c.Name = 'url'
    $c = $lvDocs.Columns.Add("", 0); $c.Name = 'path'
    $c = $lvDocs.Columns.Add("", 0); $c.Name = 'desc'
    $c = $lvDocs.Columns.Add("", 0); $c.Name = 'status'
    $c = $lvDocs.Columns.Add("", 0); $c.Name = 'size'
    $c = $lvDocs.Columns.Add("", 0); $c.Name = 'mtime'
    $c = $lvDocs.Columns.Add("", 0); $c.Name = 'acquire'
    $relProp = $tool.PSObject.Properties['relatedLinks']
    if ($relProp -and $relProp.Value) {
        foreach ($rl in @($relProp.Value)) {
            $it = New-Object System.Windows.Forms.ListViewItem([string]$rl.name)
            $it.SubItems.Add([string]$rl.url) | Out-Null
            $it.SubItems[0].Name = 'name'; $it.SubItems[1].Name = 'url'
            $it.SubItems.Add("") | Out-Null; $it.SubItems[$it.SubItems.Count - 1].Name = 'path'
            $it.SubItems.Add("") | Out-Null; $it.SubItems[$it.SubItems.Count - 1].Name = 'desc'
            $it.SubItems.Add("") | Out-Null; $it.SubItems[$it.SubItems.Count - 1].Name = 'status'
            $it.SubItems.Add("") | Out-Null; $it.SubItems[$it.SubItems.Count - 1].Name = 'size'
            $it.SubItems.Add("") | Out-Null; $it.SubItems[$it.SubItems.Count - 1].Name = 'mtime'
            $it.SubItems.Add("") | Out-Null; $it.SubItems[$it.SubItems.Count - 1].Name = 'acquire'
            [void]$lvDocs.Items.Add($it)
        }
    }

    # 空数据页：显示「暂无数据」行（不编造内容）
    foreach ($pair in @(@($lvRules, ($rulesProp -and $rulesProp.Value)), @($lvTips, ($tipsProp -and $tipsProp.Value)), @($lvDocs, ($relProp -and $relProp.Value)))) {
        $lv = $pair[0]
        if (-not $pair[1]) {
            $empty = New-Object System.Windows.Forms.ListViewItem("暂无数据（该工具未收录此类内容）")
            $empty.ForeColor = $T.TextDim
            [void]$lv.Items.Add($empty)
        }
    }
    foreach ($lv in @($lvRules, $lvTips, $lvDocs)) { Sync-LvColumns $lv }
    # 显示后再补一次：部分列表在 HandleCreated 时还没拿到最终客户区宽度
    $dlg.Add_Shown({
        try { Sync-LvColumns $tabs.SelectedTab.Controls[0].Controls[0] } catch { }
    })

    # 选中行 → 启用/禁用底部按钮（不同页签的列不一致，空引用需守卫）
    foreach ($lv in @($lvRules, $lvTips, $lvDocs)) {
        $lv.Add_SelectedIndexChanged({
            $sender = $this
            $hasSel = ($sender.SelectedItems.Count -gt 0)
            $pCell = $(if ($hasSel) { $sender.SelectedItems[0].SubItems['path'] } else { $null })
            $uCell = $(if ($hasSel) { $sender.SelectedItems[0].SubItems['url'] } else { $null })
            $btnOpen.Enabled = [bool]($pCell -and $pCell.Text)
            $btnJump.Enabled = [bool]($uCell -and $uCell.Text)
        })
    }

    # 初始页签
    switch ($Tab) {
        'skills' { $tabs.SelectedIndex = 1 }
        'docs'   { $tabs.SelectedIndex = 2 }
        default  { $tabs.SelectedIndex = 0 }
    }

    if ($Modeless) { $dlg.Show() } else { [void]$dlg.ShowDialog($form) }
    return $dlg
}

# 常用 Skill 推荐对话框（与桌面版 skillsPanel 同构；本地包目录 AppRoot\Data\skills）
function Show-SkillsDialog([switch]$Modeless) {
    $cs = Get-AICommonSkills
    $skillsDir = Join-Path $script:AppRoot 'Data\skills'

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "常用 Skill 推荐"
    $dlg.StartPosition = 'CenterParent'
    $dlg.Size = New-Object System.Drawing.Size(760, 480)
    $dlg.MinimumSize = New-Object System.Drawing.Size(600, 380)
    $dlg.BackColor = $T.Bg
    $dlg.ForeColor = $T.Text
    $dlg.Font = $fontBase
    $dlg.ShowInTaskbar = $false
    try { $icoFile = Join-Path $script:AppRoot "AI-SpaceKeeper.ico"; if (Test-Path -LiteralPath $icoFile) { $dlg.Icon = New-Object System.Drawing.Icon($icoFile) } } catch { }
    $dlg.Add_Shown({
        try {
            $dark = $script:DarkTitleValue
            [void][Win32.DarkTitle]::DwmSetWindowAttribute($dlg.Handle, 20, [ref]$dark, 4)
            [void][Win32.DarkTitle]::DwmSetWindowAttribute($dlg.Handle, 19, [ref]$dark, 4)
        } catch {}
    })

    $lv = New-Object System.Windows.Forms.ListView
    $lv.View = 'Details'
    $lv.FullRowSelect = $true
    $lv.MultiSelect = $false
    $lv.HideSelection = $true
    $lv.Dock = 'Fill'
    $lv.BackColor = $T.Surface2
    $lv.ForeColor = $T.Text
    $lv.BorderStyle = 'None'
    $c = $lv.Columns.Add("名称", 190); $c.Name = 'name'
    $c = $lv.Columns.Add("状态", 100); $c.Name = 'status'
    $c = $lv.Columns.Add("类型", 70); $c.Name = 'kind'
    $c = $lv.Columns.Add("介绍", 330); $c.Name = 'desc'
    # 外包带内距的 Panel + 深色自绘表头/行
    $lvHost = New-Object System.Windows.Forms.Panel
    $lvHost.Dock = 'Fill'
    $lvHost.Padding = New-Object System.Windows.Forms.Padding(8)
    $lvHost.BackColor = $T.Bg
    $lvHost.Controls.Add($lv)
    $dlg.Controls.Add($lvHost)
    Set-LvStyle $lv

    # 分隔线垫在按钮栏上沿（Bottom 停靠：后加的在最下沿）
    $sep = New-Object System.Windows.Forms.Panel
    $sep.Dock = 'Bottom'
    $sep.Height = 1
    $sep.BackColor = $T.Border
    $dlg.Controls.Add($sep)

    $bar = New-Object System.Windows.Forms.Panel
    $bar.Dock = 'Bottom'
    $bar.Height = 54
    $bar.BackColor = $T.Surface
    $dlg.Controls.Add($bar)

    $btnClose = New-Btn "关闭" 'primary' 90
    $btnClose.Anchor = 'Top,Right'
    $btnClose.Location = New-Object System.Drawing.Point(($dlg.ClientSize.Width - 90 - 16), 11)
    $btnClose.Add_Click({ $dlg.Close() })
    $bar.Controls.Add($btnClose)

    $btnDownload = New-Btn "↗ 前往下载" 'ghost' 108
    $btnDownload.Anchor = 'Top,Right'
    $btnDownload.Location = New-Object System.Drawing.Point(($dlg.ClientSize.Width - 90 - 16 - 108 - 8), 11)
    $btnDownload.Enabled = $false
    $btnDownload.Add_Click({
        if ($lv.SelectedItems.Count -gt 0) {
            $u = $lv.SelectedItems[0].SubItems['url'].Text
            if ($u) { Start-Process $u }
        }
    })
    $bar.Controls.Add($btnDownload)

    $btnOpenDir = New-Btn "📂 打开本地目录" 'ghost' 128
    $btnOpenDir.Anchor = 'Top,Right'
    $btnOpenDir.Location = New-Object System.Drawing.Point(($dlg.ClientSize.Width - 90 - 16 - 108 - 8 - 128 - 8), 11)
    $btnOpenDir.Add_Click({
        if (-not (Test-Path -LiteralPath $skillsDir)) { [void](New-Item -ItemType Directory -Path $skillsDir -Force) }
        Start-Process explorer.exe "`"$skillsDir`""
    })
    $bar.Controls.Add($btnOpenDir)

    # 提示标签最后加入（z 序垫底）：Dock=Fill 若先加入会把绝对定位的按钮盖住
    $lblHint = New-Object System.Windows.Forms.Label
    $lblHint.Dock = 'Fill'
    $lblHint.ForeColor = $T.TextDim
    $lblHint.Font = $fontSmall
    $lblHint.TextAlign = 'MiddleLeft'
    $lblHint.Padding = New-Object System.Windows.Forms.Padding(14, 0, 0, 0)
    $lblHint.Text = "内置 Skill 放入 Data\skills\ 对应目录后自动识别为已就位"
    $bar.Controls.Add($lblHint)

    if ($cs.Error) {
        $empty = New-Object System.Windows.Forms.ListViewItem($cs.Error)
        $empty.ForeColor = $T.Warn
        [void]$lv.Items.Add($empty)
    } elseif (-not $cs.Skills -or $cs.Skills.Count -eq 0) {
        $empty = New-Object System.Windows.Forms.ListViewItem("暂无推荐数据（工具库未收录 commonSkills）")
        $empty.ForeColor = $T.TextDim
        [void]$lv.Items.Add($empty)
    } else {
        foreach ($s in $cs.Skills) {
            $kind = $(if ($s.PSObject.Properties['kind'] -and $s.kind -eq 'link') { '外链' } else { '内置' })
            $status = "";
            if ($kind -eq '内置') {
                $target = $(if ($s.PSObject.Properties['target'] -and $s.target) { [string]$s.target } else { '' })
                $p = $(if ($target) { Join-Path $skillsDir $target } else { '' })
                if ($p -and (Test-Path -LiteralPath $p)) { $status = "已就位" } else { $status = "未放入" }
            } else { $status = "需下载" }
            $it = New-Object System.Windows.Forms.ListViewItem([string]$s.name)
            $it.SubItems.Add($status) | Out-Null
            $it.SubItems.Add($kind) | Out-Null
            $it.SubItems.Add($(if ($s.PSObject.Properties['intro'] -and $s.intro) { [string]$s.intro } else { '' })) | Out-Null
            $it.SubItems[0].Name = 'name'; $it.SubItems[1].Name = 'status'; $it.SubItems[2].Name = 'kind'; $it.SubItems[3].Name = 'desc'
            $it.SubItems.Add($(if ($kind -eq '外链' -and $s.PSObject.Properties['target'] -and $s.target) { [string]$s.target } else { '' })) | Out-Null
            $it.SubItems[$it.SubItems.Count - 1].Name = 'url'
            if ($status -eq '已就位') { $it.ForeColor = $T.Safe } elseif ($status -eq '需下载') { $it.ForeColor = $T.Check } else { $it.ForeColor = $T.Text }
            [void]$lv.Items.Add($it)
        }
    }
    Sync-LvColumns $lv
    # 显示后再补一次，确保表头最后一列吃满可用宽度
    $dlg.Add_Shown({ try { Sync-LvColumns $lv } catch { } })
    $lv.Add_SelectedIndexChanged({
        $hasSel = ($lv.SelectedItems.Count -gt 0)
        $uCell = $(if ($hasSel) { $lv.SelectedItems[0].SubItems['url'] } else { $null })
        $btnDownload.Enabled = [bool]($uCell -and $uCell.Text)
    })

    if ($Modeless) { $dlg.Show() } else { [void]$dlg.ShowDialog($form) }
    return $dlg
}

function Invoke-Inspect {
    $n = $treeItems.SelectedNode
    if (-not $n -or -not $n.Tag -or -not $n.Tag.path) {
        [void][System.Windows.Forms.MessageBox]::Show("请先在右侧列表中选择一个目录或文件", "AI 空间管家", 'OK', 'Information')
        return
    }
    $path = "$($n.Tag.path)"
    $oldCursor = [System.Windows.Forms.Cursor]::Current
    [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::WaitCursor
    $statusLbl.Text = "正在分析：$path"
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $r = Get-AIToolInsight -Path $path
        $body = "$($r.summary)`r`n`r`n$($r.detail)"
    } catch {
        $body = "分析失败：$($_.Exception.Message)"
    } finally {
        [System.Windows.Forms.Cursor]::Current = $oldCursor
        $statusLbl.Text = "分析完成"
    }
    Show-InsightDialog -Title "深度分析 — $($n.Tag.name)" -Body $body -Path $path
}

# 还原已转移目录：删除联接，把数据搬回原路径（后台 runspace）
$script:restoreScript = @'
param($ctx)
$ErrorActionPreference = 'Stop'
Import-Module $ctx.modulePath -Force -ErrorAction Stop
$progress = $ctx.progress
$progress.total = 1
$progress.done = 0
$progress.current = (Split-Path $ctx.link -Leaf)
$r = Restore-TransferredDirectory -LinkPath $ctx.link
$progress.done = 1
$r
'@

# 占用检测 + 一键关闭进程；返回 $true 表示已关闭（调用方应重试原操作）
function Show-LockRetry([string[]]$Paths) {
    $paths = @($Paths | Where-Object { $_ })
    if ($paths.Count -eq 0) { return $false }
    $oldCursor = [System.Windows.Forms.Cursor]::Current
    [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::AppStarting
    $statusLbl.Text = "正在检测文件占用…"
    [System.Windows.Forms.Application]::DoEvents()
    $locks = @()
    try { $locks = @(Get-FileLockProcesses -Paths $paths) } catch { }
    [System.Windows.Forms.Cursor]::Current = $oldCursor
    if ($locks.Count -eq 0) { $statusLbl.Text = ""; return $false }

    $uniq = @($locks | Sort-Object ProcessId -Unique)
    $lines = @($uniq | ForEach-Object { "  · $($_.ProcessName).exe（PID $($_.ProcessId)）" })
    $msg = "这些文件正被以下程序占用：`n$($lines -join "`n")`n`n关闭这些程序后自动重试？`n注意：程序里未保存的数据会丢失。"
    $ans = [System.Windows.Forms.MessageBox]::Show($msg, "文件被占用",
        [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { $statusLbl.Text = ""; return $false }

    $closed = 0
    foreach ($l in $uniq) {
        if (Stop-LockProcess -ProcessId $l.ProcessId) { $closed++ }
    }
    Start-Sleep -Milliseconds 600
    $statusLbl.Text = "已关闭 $closed/$($uniq.Count) 个占用程序"
    return ($closed -gt 0)
}

# 选中目录联接 → 按钮变「还原位置」；普通目录 → 「转移目录」
function Test-NodeIsJunction([string]$Path) {
    try {
        $it = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        return (($it.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
    } catch { return $false }
}

function Update-MoveButton {
    $isDir = $false
    $isJunction = $false
    $n = $treeItems.SelectedNode
    if ($n -and $n.Tag -is [PSCustomObject]) {
        $t = $n.Tag
        $isDir = ($t.PSObject.Properties['path'] -and $t.path -and
                  $t.PSObject.Properties['type'] -and $t.type -eq 'DIR' -and
                  $t.PSObject.Properties['assessment'] -and $t.assessment)
        if ($isDir) { $isJunction = Test-NodeIsJunction "$($t.path)" }
        if ($isDir -and -not $isJunction) {
            # 普通目录：危险项不允许转移
            if ($t.assessment -eq 'danger') { $isDir = $false }
        }
    }
    if ($isJunction) {
        $btnMove.Text = "↩ 还原位置"
        $btnMove.Enabled = (-not $script:worker)
    } else {
        $btnMove.Text = "⇄ 转移目录"
        $btnMove.Enabled = ($isDir -and -not $script:worker)
    }
}

function Invoke-MoveDirectory {
    if ($script:worker) { $statusLbl.Text = "正在处理中，请稍候…"; return }

    $n = $treeItems.SelectedNode
    if (-not $n -or -not ($n.Tag -is [PSCustomObject]) -or -not $n.Tag.path) {
        [void][System.Windows.Forms.MessageBox]::Show("请先在右侧列表中选择一个目录", "AI 空间管家", 'OK', 'Information')
        return
    }
    $item = $n.Tag
    if ($item.type -ne 'DIR') {
        [void][System.Windows.Forms.MessageBox]::Show("只能转移目录，选中项是文件。", "AI 空间管家", 'OK', 'Information')
        return
    }
    if ($item.assessment -eq 'danger') {
        [void][System.Windows.Forms.MessageBox]::Show("该目录属于程序本体或插件，不建议转移。", "AI 空间管家", 'OK', 'Warning')
        return
    }
    $src = "$($item.path)"
    if (-not (Test-Path -LiteralPath $src -PathType Container)) {
        [void][System.Windows.Forms.MessageBox]::Show("目录不存在或已不可访问：`n$src", "AI 空间管家", 'OK', 'Warning')
        return
    }
    # 目录联接 → 走还原流程
    if (Test-NodeIsJunction $src) { Invoke-RestoreDirectory -LinkPath $src -ToolId "$($item.toolId)"; return }

    # 关联检查（环境变量 / 注册表）
    $oldCursor = [System.Windows.Forms.Cursor]::Current
    [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::AppStarting
    $statusLbl.Text = "正在检查环境变量与注册表关联…"
    [System.Windows.Forms.Application]::DoEvents()
    $link = $null
    try { $link = Get-PathLinkage -Path $src } catch {}
    [System.Windows.Forms.Cursor]::Current = $oldCursor

    # 选择目标位置
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "选择转移后的存放位置（建议选空间充足的磁盘，目录会自动创建）"
    $dlg.ShowNewFolderButton = $true
    if ($env:AI_CLEANER_MOVE_TARGET) { $dlg.SelectedPath = $env:AI_CLEANER_MOVE_TARGET }
    $dr = $dlg.ShowDialog($form)
    $targetParent = $dlg.SelectedPath
    $dlg.Dispose()
    if ($dr -ne [System.Windows.Forms.DialogResult]::OK -or -not $targetParent) {
        $statusLbl.Text = "已取消转移"
        return
    }
    if ("$targetParent".TrimEnd('\') -ieq (Split-Path $src -Parent)) {
        [void][System.Windows.Forms.MessageBox]::Show("目标位置与源目录的父目录相同，无需转移。", "AI 空间管家", 'OK', 'Information')
        return
    }

    # 确认信息（含关联提示）
    $msg = "即将转移目录：`n$src`n大小：$($item.sizeHuman)`n`n新位置：`n$targetParent`n（会在其中创建子目录「$(Split-Path $src -Leaf)」）`n`n转移后原路径会创建「目录联接」，仍指向同一份数据，程序和配置无需改动。"
    if ($link -and $link.envVars.Count -gt 0) {
        $names = @($link.envVars | ForEach-Object { "$($_.name)（$($_.scope)）" }) -join '、'
        $msg += "`n`n检测到环境变量引用：$names`n由于原路径保留为目录联接，这些变量无需修改；若你想彻底改用新路径，请自行把变量值改成新位置。"
    }
    if ($link -and $link.registry.Count -gt 0) {
        $names = @($link.registry | ForEach-Object { "$($_.name)" } | Select-Object -Unique) -join '、'
        $msg += "`n`n检测到注册表关联：$names`n迁移后原路径仍可用，无需修改注册表。"
    }
    if (-not ($link -and $link.hasLink)) { $msg += "`n`n未检测到环境变量或注册表直接引用该路径。" }
    $msg += "`n`n注意：转移前请完全退出对应的 AI 程序，否则文件被占用会失败。转移过程会在原位置创建目录联接，卸载/删除该工具前请先删除联接本身。`n`n确认开始转移？"

    $ans = [System.Windows.Forms.MessageBox]::Show($msg, "转移确认",
        [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    Start-MoveBatch -Sources @($src) -TargetParent $targetParent -ToolId "$($item.toolId)" -Label "正在转移目录"
}

function Invoke-LinkExisting {
    <# 模式B：原路径已空或不存在，真实数据目录已手动搬走 → 只建链接 #>
    param([string]$LinkPath = '', [string]$TargetPath = '')

    # --- 原路径 ---
    if (-not $LinkPath) {
        $n = $treeItems.SelectedNode
        if (-not $n -or -not ($n.Tag -is [PSCustomObject]) -or -not $n.Tag.path) {
            # 没有选中项且没传参数 → 让用户选
            $d = New-Object System.Windows.Forms.FolderBrowserDialog
            $d.Description = "选择原路径（软件读取的位置）"
            if ($d.ShowDialog($form) -ne 'OK') { $d.Dispose(); return }
            $LinkPath = $d.SelectedPath; $d.Dispose()
        } else {
            $LinkPath = "$($n.Tag.path)"
        }
    }
    $LinkPath = $LinkPath.TrimEnd('\')

    # --- 校验原路径 ---
    $srcExists = Test-Path -LiteralPath $LinkPath -ErrorAction SilentlyContinue
    $srcInfo = if ($srcExists) { Get-Item -LiteralPath $LinkPath -Force -ErrorAction SilentlyContinue } else { $null }
    if ($srcInfo -and ($srcInfo.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
        [void][System.Windows.Forms.MessageBox]::Show("该路径已经是链接/目录联接，无需重复创建。", "AI 空间管家", 'OK', 'Information')
        return
    }
    if ($srcExists -and $srcInfo -and -not $srcInfo.PSIsContainer) {
        [void][System.Windows.Forms.MessageBox]::Show("原路径上是一个文件，无法创建目录联接。", "AI 空间管家", 'OK', 'Warning')
        return
    }
    $children = if ($srcExists) { Get-ChildItem -LiteralPath $LinkPath -Force -ErrorAction SilentlyContinue } else { @() }
    if ($children -and $children.Count -gt 0) {
        $msg = "原路径 $LinkPath`n目前仍有 $($children.Count) 个条目（目录非空）。`n`n只建立链接要求原路径已经是空的（你已手动把数据搬走）。`n`n如果你希望工具自动帮你搬移 → 请用「空间搬家 → ① 搬家并建立链接」。"
        [void][System.Windows.Forms.MessageBox]::Show($msg, "原路径非空", 'OK', 'Warning')
        return
    }

    # --- 真实数据目录 ---
    if (-not $TargetPath) {
        [void][System.Windows.Forms.MessageBox]::Show(
            "接下来请选择你已手动把数据搬到的「真实数据目录」。`n原路径 $LinkPath 会变成指向它的目录联接。",
            "只建立链接 · 只建链接", 'OK', 'Information')
        $d = New-Object System.Windows.Forms.FolderBrowserDialog
        $d.Description = "选择真实数据目录（你已经手动搬到的位置）"
        $d.ShowNewFolderButton = $false
        if ($d.ShowDialog($form) -ne 'OK') { $d.Dispose(); return }
        $TargetPath = $d.SelectedPath; $d.Dispose()
    }
    $TargetPath = "$TargetPath".TrimEnd('\')
    if ($TargetPath -ieq $LinkPath) {
        [void][System.Windows.Forms.MessageBox]::Show("真实目录与原路径相同，无需建链接。", "AI 空间管家", 'OK', 'Information')
        return
    }
    if (-not (Test-Path -LiteralPath $TargetPath -PathType Container)) {
        [void][System.Windows.Forms.MessageBox]::Show("真实数据目录不存在：$TargetPath", "AI 空间管家", 'OK', 'Warning')
        return
    }
    $ti = Get-Item -LiteralPath $TargetPath -Force -ErrorAction SilentlyContinue
    if ($ti -and ($ti.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
        [void][System.Windows.Forms.MessageBox]::Show("真实数据目录本身是链接，请选择实际存放数据的位置。", "AI 空间管家", 'OK', 'Warning')
        return
    }

    # --- 确认 + 执行 ---
    $linkSize = Get-PathSize -Path $TargetPath
    $sizeStr = Format-FileSize $linkSize
    $msg = "即将在原路径创建目录联接：`n`n原路径：$LinkPath`n真实目录：$TargetPath`n数据大小：$sizeStr`n`n创建后程序仍会找到这份数据，就像没搬过一样。`n`n确认创建联接？"
    $ans = [System.Windows.Forms.MessageBox]::Show($msg, "只建立链接 · 确认",
        [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    $linkScript = @'
param($ctx)
$ErrorActionPreference = 'SilentlyContinue'
Import-Module $ctx.modulePath -Force -ErrorAction Stop
try {
    $null = New-LinkFromExisting -LinkPath $ctx.src -TargetPath $ctx.target
    Write-Output (ConvertTo-Json ([PSCustomObject]@{ ok = $true; link = $ctx.src; target = $ctx.target }))
} catch {
    Write-Output (ConvertTo-Json ([PSCustomObject]@{ ok = $false; error = $_.Exception.Message }))
}
'@
    $ctx = @{ src = $LinkPath; target = $TargetPath; modulePath = $modulePath }

    $statusLbl.Text = "正在创建目录联接…"
    Start-BgTask -Label "正在创建目录联接" -ScriptText $linkScript -ArgList @($ctx) -OnDone ({
        param($out)
        try {
            $json = ($out | Out-String).Trim()
            $res = $json | ConvertFrom-Json
            if ($res.ok) {
                # 记录「建链」，供「磁盘 → 联接健康」体检时还原这条搬家记录
                Add-OpLog -Action '建链' -Target "$($res.link)" -SizeBytes ([long]$linkSize) -Result 'ok' `
                    -Detail "原路径已指向 $($res.target)" -ToolId ''
                [void][System.Windows.Forms.MessageBox]::Show(
                    "目录联接已创建：`n  $($res.link)`n  → $($res.target)`n`n原路径现在指向这份数据，程序照常运行。",
                    "只建立链接 · 完成", 'OK', 'Information')
                $statusLbl.Text = "已创建目录联接 · 刷新查看"
                Invoke-Scan
            } else {
                [void][System.Windows.Forms.MessageBox]::Show("创建联接失败：$($res.error)", "AI 空间管家", 'OK', 'Error')
                $statusLbl.Text = "创建联接失败"
            }
        } catch {
            [void][System.Windows.Forms.MessageBox]::Show("创建联接失败：$($_.Exception.Message)", "AI 空间管家", 'OK', 'Error')
        }
    })
}

# 批量转移（含失败后占用检测 + 关闭进程重试）
function Start-MoveBatch([string[]]$Sources, [string]$TargetParent, [string]$ToolId, [string]$Label) {
    if ($script:worker) { return $false }
    $ctx = @{
        sources      = @($Sources)
        targetParent = $TargetParent
        toolId       = $ToolId
        modulePath   = $modulePath
        progress     = $script:progress
    }

    $ok = Start-BgTask -Label $Label -ScriptText $script:moveScript -ArgList @($ctx) -OnDone {
        param($out, $errText)
        $items = @($out)
        if ($items.Count -eq 0) {
            [void][System.Windows.Forms.MessageBox]::Show("转移失败：$errText", "转移结果",
                [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
            $statusLbl.Text = "转移失败"
            return
        }
        foreach ($it in $items) {
            $r = if ($it.ok) { 'ok' } else { 'fail' }
            $det = if ($it.ok) { "已转移到 $($it.target)（原路径保留目录联接）" } else { "$($it.error)" }
            Add-OpLog -Action 'move' -Target "$($it.source)" -SizeBytes ([long]$it.sizeBytes) -Result $r -Detail $det -ToolId $ctx.toolId
        }
        $okItems = @($items | Where-Object { $_.ok })
        $failItems = @($items | Where-Object { -not $_.ok })
        $lines = @($items | ForEach-Object {
            if ($_.ok) { "成功  $($_.source)  →  $($_.target)" } else { "失败  $($_.source)：$($_.error)" }
        })
        $msg = "转移完成 $($okItems.Count)/$($items.Count)：`n`n$($lines -join "`n")"
        $statusLbl.Text = "转移结束"

        if ($failItems.Count -gt 0) {
            $msg += "`n`n要检测占用这些文件的程序，关闭后自动重试失败项吗？"
            $ans = [System.Windows.Forms.MessageBox]::Show($msg, "转移结果",
                [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
            if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
                $failedSources = @($failItems | ForEach-Object { "$($_.source)" })
                if (Show-LockRetry $failedSources) {
                    Start-MoveBatch -Sources $failedSources -TargetParent $TargetParent -ToolId $ctx.toolId -Label $Label
                    return
                }
            }
        } else {
            [void][System.Windows.Forms.MessageBox]::Show($msg, "转移结果",
                [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        }

        $statusLbl.Text = "转移完成 · 正在刷新…"
        if ($ctx.toolId) { Start-Scan -ToolIds @($ctx.toolId) } else { Start-Scan @() }
    }
    if ($ok) { $statusLbl.Text = "$Label…" }
    return $ok
}

# 还原已转移的目录（目录联接 → 数据搬回原路径）
function Invoke-RestoreDirectory([string]$LinkPath, [string]$ToolId) {
    if ($script:worker) { $statusLbl.Text = "正在处理中，请稍候…"; return }
    $link = "$LinkPath".TrimEnd('\')

    $real = ''
    try {
        $it = Get-Item -LiteralPath $link -Force -ErrorAction Stop
        if ("$($it.LinkType)" -ne 'Junction' -or -not $it.Target) {
            [void][System.Windows.Forms.MessageBox]::Show("该目录不是目录联接，无法用此功能还原。", "AI 空间管家",
                [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            return
        }
        $real = "$($it.Target)".TrimEnd('\')
        if (-not ($real -and (Test-Path -LiteralPath $real -PathType Container))) {
            [void][System.Windows.Forms.MessageBox]::Show("联接指向的目录不存在（$real），数据可能已被移动或删除。", "AI 空间管家",
                [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
            return
        }
    } catch {
        [void][System.Windows.Forms.MessageBox]::Show("读取目录信息失败：$($_.Exception.Message)", "AI 空间管家",
            [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
        return
    }

    $msg = "该目录是之前转移生成的目录联接：`n`n$link`n  →  $real`n`n还原会把数据搬回原位置（复制完成后再删除新位置副本，中途失败自动回滚）。`n`n注意：还原前请先退出对应的 AI 程序；原位置所在磁盘需要足够空间。确认还原？"
    $ans = [System.Windows.Forms.MessageBox]::Show($msg, "还原确认",
        [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    $ctx = @{
        link       = $link
        toolId     = $ToolId
        modulePath = $modulePath
        progress   = $script:progress
    }
    $ok = Start-BgTask -Label "正在还原目录" -ScriptText $script:restoreScript -ArgList @($ctx) -OnDone {
        param($out, $errText)
        $res = $null
        if ($out -and $out.Count -gt 0) { $res = $out[0] }
        if (-not $res) {
            [void][System.Windows.Forms.MessageBox]::Show("还原失败：$errText", "还原结果",
                [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
            $statusLbl.Text = "还原失败"
            return
        }
        if ($res.ok) {
            $det = "已还原到原位置 $link，新位置副本已删除"
            if ($res.leftover) { $det += "；新位置残留被占用文件：$($res.leftover)" }
            Add-OpLog -Action 'restore' -Target $link -SizeBytes ([long]$res.sizeBytes) -Result 'ok' -Detail $det -ToolId $ctx.toolId
            $rmsg = "还原完成！`n`n数据已回到：$link`n新位置副本已删除。"
            if ($res.leftover) { $rmsg += "`n`n注意：新位置有 $($res.leftover) 个被占用文件未能删除，可稍后手动清理。" }
            [void][System.Windows.Forms.MessageBox]::Show($rmsg, "还原结果",
                [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            $statusLbl.Text = "还原完成 · 正在刷新…"
            if ($ctx.toolId) { Start-Scan -ToolIds @($ctx.toolId) } else { Start-Scan @() }
        } else {
            Add-OpLog -Action 'restore' -Target $link -SizeBytes ([long]$res.sizeBytes) -Result 'fail' -Detail "$($res.error)" -ToolId $ctx.toolId
            $rmsg = "还原失败：`n$($res.error)`n`n要检测占用程序，关闭后重试吗？"
            $ans = [System.Windows.Forms.MessageBox]::Show($rmsg, "还原结果",
                [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
            if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
                if (Show-LockRetry @($link, "$($res.realTarget)")) {
                    Invoke-RestoreDirectory -LinkPath $link -ToolId $ctx.toolId
                    return
                }
            }
            $statusLbl.Text = "还原失败"
        }
    }
    if ($ok) { $statusLbl.Text = "正在还原目录…" }
}

function Start-ToolMove([string]$ToolId) {
    if ($script:worker) { $statusLbl.Text = "正在处理中，请稍候…"; return }

    $plan = $script:toolPlans[$ToolId]
    if (-not $plan -or -not $plan.movable) {
        $why = if ($plan) { $plan.reason } else { '无法获取该工具信息' }
        [void][System.Windows.Forms.MessageBox]::Show("该工具无法转移：`n`n$why", "无法转移",
            [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        return
    }

    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "选择「$($plan.name)」数据目录的新存放位置（会自动创建同名子目录）"
    $dlg.ShowNewFolderButton = $true
    if ($env:AI_CLEANER_MOVE_TARGET) { $dlg.SelectedPath = $env:AI_CLEANER_MOVE_TARGET }
    $dr = $dlg.ShowDialog($form)
    $targetParent = $dlg.SelectedPath
    $dlg.Dispose()
    if ($dr -ne [System.Windows.Forms.DialogResult]::OK -or -not $targetParent) {
        $statusLbl.Text = "已取消转移"
        return
    }
    if ($plan.roots | Where-Object { "$targetParent".TrimEnd('\') -ieq (Split-Path $_.path -Parent) }) {
        [void][System.Windows.Forms.MessageBox]::Show("所选位置已经是这些目录的父目录，无需转移。", "提示",
            [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        return
    }

    # 环境变量 / 注册表关联检测
    $oldCursor = [System.Windows.Forms.Cursor]::Current
    [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::AppStarting
    $statusLbl.Text = "正在检查环境变量与注册表关联…"
    [System.Windows.Forms.Application]::DoEvents()
    $envNames = @()
    $regNames = @()
    foreach ($r in $plan.roots) {
        try {
            $lk = Get-PathLinkage -Path $r.path
            if ($lk) {
                if ($lk.envVars) { $envNames += @($lk.envVars | ForEach-Object { "$($_.name)（$($_.scope)）" }) }
                if ($lk.registry) { $regNames += @($lk.registry | ForEach-Object { "$($_.name)" }) }
            }
        } catch { }
    }
    [System.Windows.Forms.Cursor]::Current = $oldCursor

    $list = ($plan.roots | ForEach-Object { "  · $($_.path)" }) -join "`n"
    $msg = "即将转移「$($plan.name)」的整个应用目录：`n$list`n`n新位置：`n  $targetParent`n（每个目录会在其中创建同名子目录）`n`n转移后原路径会变成「目录联接」，程序与配置无需改动。"
    if ($envNames.Count -gt 0) {
        $msg += "`n`n检测到环境变量引用：$((@($envNames | Select-Object -Unique)) -join '、')`n原路径继续可用，变量无需修改。"
    }
    if ($regNames.Count -gt 0) {
        $msg += "`n`n检测到注册表关联：$((@($regNames | Select-Object -Unique)) -join '、')`n迁移后原路径仍可用，无需修改注册表。"
    }
    if ($envNames.Count -eq 0 -and $regNames.Count -eq 0) {
        $msg += "`n`n未检测到环境变量或注册表直接引用这些路径。"
    }
    if ($plan.blocked.Count -gt 0) {
        $bl = ($plan.blocked | ForEach-Object { "  · $($_.path)（$($_.reason)）" }) -join "`n"
        $msg += "`n`n以下目录保持原位、不会转移：`n$bl"
    }
    $msg += "`n`n注意：请先完全退出「$($plan.name)」，否则文件被占用会导致失败。确认开始转移？"

    $ans = [System.Windows.Forms.MessageBox]::Show($msg, "转移应用目录",
        [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    Start-MoveBatch -Sources @($plan.roots | ForEach-Object { $_.path }) -TargetParent $targetParent -ToolId $ToolId -Label "正在转移 $($plan.name)"
    # 工具行按钮状态可能变化，刷新方案并重绘
    try { $script:toolPlans[$ToolId] = Get-AIToolTransferPlan -ToolId $ToolId } catch { }
    $lstTools.Invalidate()
}

function Add-OpLog([string]$Action, [string]$Target, [long]$SizeBytes, [string]$Result, [string]$Detail, [string]$ToolId) {
    try {
        $logDir = Join-Path $script:AppRoot 'logs'
        if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
        $rec = [ordered]@{
            time      = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
            action    = $Action
            tool      = $ToolId
            target    = $Target
            sizeBytes = $SizeBytes
            size      = (Format-Sz $SizeBytes)
            result    = $Result
            detail    = $Detail
        }
        Add-Content -LiteralPath (Join-Path $logDir 'operations.jsonl') -Value ($rec | ConvertTo-Json -Compress) -Encoding UTF8
    } catch {}
}

# ============================================================
# 迁移中心（批量搬家）——与桌面版迁移中心同构
# 流程：① 选择目录 → ② 确认计划 → ③ 正在迁移 → ④ 迁移结果
# 单项搬移复用 Move-ToLinkedLocation（robocopy /MOVE + 目录联接 + 失败自动回滚）
# 与一次性版本升级迁移不同，这里是可反复使用的日常治理动作：
#   失败项自动回滚且可单独重试；完成后自动复查联接健康。
# ============================================================

# 批量搬移后台脚本：逐项串行执行；进度按字节加权折算（大项不糊弄人）；
# 取消只在项与项之间生效（robocopy 单次搬移不可中断）
$script:tcScript = @'
param($ctx)
$ErrorActionPreference = 'Stop'
Import-Module $ctx.modulePath -Force -ErrorAction Stop
$ui = $ctx.ui
$progress = $ctx.progress
$items = @($ctx.items)
$progress.total = $items.Count
$progress.done = 0
$ui.finished = $false
$ui.error = ''
for ($i = 0; $i -lt $items.Count; $i++) {
    if ($ui.cancel) {
        for ($j = $i; $j -lt $items.Count; $j++) {
            $ui.states[$j] = @{ status = 'cancelled'; dest = ''; error = '' }
        }
        break
    }
    $it = $items[$i]
    $ui.current = $i
    $ui.currentName = $it.name
    $progress.current = $it.name
    $ui.states[$i] = @{ status = 'running'; dest = ''; error = '' }
    try {
        $r = Move-ToLinkedLocation -SourcePath $it.source -TargetParent $it.targetParent
        $ui.states[$i] = @{ status = 'done'; dest = "$($r.target)"; error = '' }
    } catch {
        $ui.states[$i] = @{ status = 'failed'; dest = ''; error = $_.Exception.Message }
    }
    $progress.done = $i + 1
    $ui.done = $i + 1
    $ui.doneBytes = $ui.doneBytes + [long]$it.sizeBytes
    if ($ui.totalBytes -gt 0) { $ui.overall = [int](100 * $ui.doneBytes / $ui.totalBytes) } else { $ui.overall = 100 }
}
$ui.finished = $true
'@

# 工具名映射（toolId → 显示名；来自扫描后的 toolPlans）
function Get-ToolNameMap {
    $m = @{}
    try {
        if ($script:toolPlans) {
            foreach ($k in @($script:toolPlans.Keys)) { $m["$k"] = [string]$script:toolPlans[$k].name }
        }
    } catch { }
    return $m
}

# 从扫描结果收集可搬移目录：DIR、非危险项、体积 ≥ 50MB；
# 父子去重：候选 A 是候选 B 的祖先目录时丢弃 B（只搬父目录，避免重复搬移）
function Get-TransferCandidates {
    $list = @()
    $seen = @{}
    WalkNodes $treeItems.Nodes { param($n)
        $t = $n.Tag
        if ($t -and $t -is [PSCustomObject] -and
            $t.PSObject.Properties['type'] -and "$($t.type)" -eq 'DIR' -and
            $t.PSObject.Properties['path'] -and "$($t.path)" -and
            $t.PSObject.Properties['assessment'] -and "$($t.assessment)" -ne 'danger' -and
            $t.PSObject.Properties['sizeBytes'] -and [long]$t.sizeBytes -ge 50MB) {
            $k = "$($t.path)".ToLowerInvariant()
            if (-not $seen.ContainsKey($k)) { $seen[$k] = $true; $list += $t }
        }
    }
    $out = @()
    foreach ($a in $list) {
        $nested = $false
        foreach ($b in $list) {
            if ([object]::ReferenceEquals($a, $b)) { continue }
            if ("$($a.path)".StartsWith("$($b.path)\", [System.StringComparison]::OrdinalIgnoreCase)) { $nested = $true; break }
        }
        if (-not $nested) { $out += $a }
    }
    return ,$out
}

function Show-TransferCenterDialog {
    param([string]$FilterToolId = '')

    if ($script:worker) {
        if ($env:AI_CLEANER_TEST_TC) { Log "TC SKIP: worker busy"; return }
        [void][System.Windows.Forms.MessageBox]::Show("正在执行其他任务（扫描 / 清理 / 转移），请等它结束后再试。", "迁移中心",
            [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        return
    }

    $toolNames = Get-ToolNameMap
    $allCands = @(Get-TransferCandidates)
    if ($FilterToolId) {
        $cands = @($allCands | Where-Object { "$($_.toolId)" -eq $FilterToolId })
    } else {
        $cands = $allCands
    }
    # 自测演示：真实扫描没有足够大的候选时注入合成的（仅用于界面自检，不触发真实搬移）
    if ($env:AI_CLEANER_TEST_TC -and $cands.Count -eq 0) {
        $cands = @(
            [PSCustomObject]@{ path = 'C:\Users\Administrator\AppData\Roaming\Cursor\User\workspaceStorage'; name = 'workspaceStorage'; sizeBytes = 4489MB; sizeHuman = '4.2 GB'; assessment = 'safe'; toolId = 'cursor'; relatedTo = 'D:\gitee\ai-spaceKeeper'; purpose = ''; type = 'DIR' },
            [PSCustomObject]@{ path = 'C:\Users\Administrator\.cache\claude-cli-nodejs'; name = 'claude-cli-nodejs'; sizeBytes = 890MB; sizeHuman = '890 MB'; assessment = 'safe'; toolId = 'claude-code'; relatedTo = ''; purpose = '缓存'; type = 'DIR' },
            [PSCustomObject]@{ path = 'C:\Users\Administrator\AppData\Roaming\Trae CN\CachedData'; name = 'CachedData'; sizeBytes = 2480MB; sizeHuman = '2.4 GB'; assessment = 'safe'; toolId = 'trae-cn'; relatedTo = ''; purpose = ''; type = 'DIR' }
        )
        $allCands = $cands
        if ($FilterToolId) { $cands = @($cands | Where-Object { "$($_.toolId)" -eq $FilterToolId }) }
        Log "TC DEMO: injected $($cands.Count) fake candidates"
    }
    if ($cands.Count -eq 0) {
        if ($env:AI_CLEANER_TEST_TC) { Log "TC SKIP: no candidates"; return }
        [void][System.Windows.Forms.MessageBox]::Show(
            "还没有可迁移的目录。`n`n先扫描工具（体积 ≥ 50 MB 的目录才会出现在这里），`n再从标题栏「⇄ 空间搬家」或工具行「☰ 操作 → 转移」进入。", "迁移中心",
            [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        return
    }

    # ---- 对话框级状态 ----
    $stc = @{
        stage    = 'pick'
        running  = $false
        planned  = @()   # 计划项：@{source; targetParent; name; sizeBytes; sizeHuman; note; toolId}
        states   = @()   # 与 planned 平行：@{status; dest; error}
        map      = @()   # 当前批次子集 → planned 下标
        ui       = $null # 当前批次的后台同步状态
        filter   = "$FilterToolId"
        linkCheck = $null
    }
    $checked = @{}
    if ($FilterToolId) {
        foreach ($c in $cands) { $checked["$($c.path)".ToLowerInvariant()] = $true }
    }
    $targetParent = ''
    if ($env:AI_CLEANER_MOVE_TARGET) { $targetParent = "$env:AI_CLEANER_MOVE_TARGET" }

    # ---- 表单骨架（与既有对话框同一套约定：Surface 底 / FixedDialog / DPI 自适应） ----
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "AI 空间管家 · 迁移中心"
    $dlg.StartPosition = 'CenterParent'
    $dlg.Size = New-Object System.Drawing.Size(860, 640)
    $dlg.MinimumSize = New-Object System.Drawing.Size(800, 560)
    $dlg.BackColor = $T.Surface
    $dlg.ForeColor = $T.Text
    $dlg.Font = $fontBase
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
    $dlg.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    try { $icoFile = Join-Path $script:AppRoot "AI-SpaceKeeper.ico"; if (Test-Path -LiteralPath $icoFile) { $dlg.Icon = New-Object System.Drawing.Icon($icoFile) } } catch { }

    # --- 头部：标题 + 步骤指示 ---
    $lblTcTitle = New-Object System.Windows.Forms.Label
    $lblTcTitle.Text = "迁移中心"
    $lblTcTitle.Font = $fontH2
    $lblTcTitle.AutoSize = $true
    $lblTcTitle.Location = New-Object System.Drawing.Point(16, 12)
    $dlg.Controls.Add($lblTcTitle)

    $lblTcStep = New-Object System.Windows.Forms.Label
    $lblTcStep.Text = "① 选择目录"
    $lblTcStep.ForeColor = $T.Accent
    $lblTcStep.Font = $fontSmall
    $lblTcStep.AutoSize = $true
    $lblTcStep.Location = New-Object System.Drawing.Point(120, 18)
    $dlg.Controls.Add($lblTcStep)

    # --- 底部按钮栏（Dock=Bottom + FlowLayoutPanel，与系统体检等对话框一致） ---
    $foot = New-Object System.Windows.Forms.FlowLayoutPanel
    $foot.Dock = 'Bottom'
    $foot.Height = 56
    $foot.BackColor = $T.Surface
    $foot.FlowDirection = 'RightToLeft'
    $foot.Padding = New-Object System.Windows.Forms.Padding(4, 10, 16, 10)
    $dlg.Controls.Add($foot)

    # 每阶段的按钮先建好，用显隐切换（避免反复重建）
    $btnDone = New-Btn "完成" 'primary' 96
    $btnRetry = New-Btn "重试失败项" 'ghost' 110
    $btnStopRun = New-Btn "停止" 'danger' 88
    $btnGo = New-Btn "开始迁移" 'primary' 110
    $btnBack = New-Btn "上一步" 'ghost' 92
    $btnNext = New-Btn "下一步" 'primary' 110
    foreach ($b in @($btnDone, $btnRetry, $btnStopRun, $btnGo, $btnBack, $btnNext)) {
        $b.Margin = New-Object System.Windows.Forms.Padding(6, 3, 0, 3)
        $foot.Controls.Add($b)
    }
    $lnkAdvRestore = New-Object System.Windows.Forms.LinkLabel
    $lnkAdvRestore.Text = "还原搬家…"
    $lnkAdvRestore.LinkColor = $T.TextDim; $lnkAdvRestore.ActiveLinkColor = $T.Accent; $lnkAdvRestore.AutoSize = $true
    $lnkAdvLink = New-Object System.Windows.Forms.LinkLabel
    $lnkAdvLink.Text = "只建立链接（数据已手动搬走）…"
    $lnkAdvLink.LinkColor = $T.TextDim; $lnkAdvLink.ActiveLinkColor = $T.Accent; $lnkAdvLink.AutoSize = $true
    $tcSum = New-Object System.Windows.Forms.Label
    $tcSum.Text = ""
    $tcSum.ForeColor = $T.TextDim; $tcSum.AutoSize = $true
    $tcSum.Margin = New-Object System.Windows.Forms.Padding(14, 8, 14, 3)
    foreach ($c in @($lnkAdvRestore, $lnkAdvLink, $tcSum)) { $foot.Controls.Add($c) }

    # --- 内容区：四个阶段面板叠放（stageHost 内缩避开头部，Dock=Fill 会尊重 Padding） ---
    $body = New-Object System.Windows.Forms.Panel
    $body.Dock = 'Fill'
    $body.BackColor = $T.Surface
    $dlg.Controls.Add($body)
    $dlg.Controls.SetChildIndex($foot, 0)
    $stageHost = New-Object System.Windows.Forms.Panel
    $stageHost.Dock = 'Fill'
    $stageHost.BackColor = $T.Surface
    $stageHost.Padding = New-Object System.Windows.Forms.Padding(16, 44, 16, 4)
    $body.Controls.Add($stageHost)

    function New-StagePanel {
        $p = New-Object System.Windows.Forms.Panel
        $p.Dock = 'Fill'
        $p.BackColor = $T.Surface
        $stageHost.Controls.Add($p)
        return $p
    }
    $pnlPick = New-StagePanel
    $pnlPlan = New-StagePanel
    $pnlRun = New-StagePanel
    $pnlResult = New-StagePanel

    # ---- 自绘列表：勾选态 + 悬停整行高亮（复用已验证的 MouseMove 追踪方案） ----
    # 注意：事件 handler 里只引用 $s.Tag（配置包）与 script 作用域变量（$T/$fontSmall/$fontBase），
    #       不直接引用对话框局部变量——PS 事件触发时的作用域解析不可靠，中途抛异常会导致整行白绘。
    function Register-TcList {
        param($lv, [string]$Mode)   # Mode: check | status
        $lv.OwnerDraw = $true
        $lv.View = 'Details'
        $lv.FullRowSelect = $true
        $lv.MultiSelect = $false
        $lv.BorderStyle = 'None'
        $lv.HideSelection = $true
        $lv.ShowItemToolTips = $false
        try {
            $pb = $lv.GetType().GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'Instance,NonPublic')
            if ($pb) { $pb.SetValue($lv, $true, $null) }
        } catch { }
        $lv.Tag = @{ mode = $Mode; hover = -1; checked = $checked }
        $lv.Add_DrawColumnHeader({
            param($s, $e)
            try {
            $b = New-Object System.Drawing.SolidBrush($T.Surface2)
            $e.Graphics.FillRectangle($b, $e.Bounds); $b.Dispose()
            if ($e.Header) {
                $r = [System.Drawing.Rectangle]::new(($e.Bounds.X + 6), $e.Bounds.Y, [Math]::Max(10, ($e.Bounds.Width - 8)), $e.Bounds.Height)
                [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $e.Header.Text, $fontSmall, $r, $T.Tri,
                    ([System.Windows.Forms.TextFormatFlags]::Left -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter))
            }
            } catch { Log "TC DRAW ERR(header): $($_.Exception.Message)" }
        })
        $lv.Add_DrawItem({
            param($s, $e)
            try {
            if ($e.ItemIndex -lt 0) { return }
            $cfg = $s.Tag
            $bg = $T.Surface2
            if ($cfg.hover -eq $e.ItemIndex) { $bg = $T.ScanBg }
            if ($cfg.mode -eq 'check') {
                $k = "$($s.Items[$e.ItemIndex].Tag)"
                if ($cfg.checked.ContainsKey($k) -and $cfg.checked[$k]) { $bg = $T.SelBg }
            }
            $b = New-Object System.Drawing.SolidBrush($bg)
            $e.Graphics.FillRectangle($b, $e.Bounds); $b.Dispose()
            $p = New-Object System.Drawing.Pen($T.Border)
            $e.Graphics.DrawLine($p, $e.Bounds.Left, ($e.Bounds.Bottom - 1), $e.Bounds.Right, ($e.Bounds.Bottom - 1))
            $p.Dispose()
            $e.DrawDefault = $false
            } catch { Log "TC DRAW ERR(item idx=$($e.ItemIndex)): $($_.Exception.Message)"; $e.DrawDefault = $false }
        })
        $lv.Add_DrawSubItem({
            param($s, $e)
            try {
            $cfg = $s.Tag
            $it = $s.Items[$e.ItemIndex]
            $bg = $T.Surface2
            $color = $T.Text
            $text = $e.SubItem.Text
            if ($cfg.hover -eq $e.ItemIndex) { $bg = $T.ScanBg }
            if ($cfg.mode -eq 'check') {
                $k = "$($it.Tag)"
                if ($cfg.checked.ContainsKey($k) -and $cfg.checked[$k]) {
                    $bg = $T.SelBg
                    if ($e.ColumnIndex -eq 0) { $text = "✓ " + $text }
                }
                if ($e.ColumnIndex -eq 3) { $color = $T.TextDim }
            } else {
                $stt = "$($it.Tag)"
                if ($e.ColumnIndex -eq 0) {
                    switch ($stt) {
                        'done'     { $text = "✓ 已迁移"; $color = $T.Safe }
                        'running'  { $text = "● 搬移中…"; $color = $T.Accent }
                        'failed'   { $text = "✕ 失败"; $color = $T.Danger }
                        'cancelled'{ $text = "⊘ 已取消"; $color = $T.TextDim }
                        default    { $text = "○ 待迁移"; $color = $T.TextDim }
                    }
                }
                if ($e.ColumnIndex -eq 3) {
                    if ($stt -eq 'failed') { $color = $T.Warn }
                    elseif ($stt -eq 'done') { $color = $T.TextDim }
                }
            }
            $b = New-Object System.Drawing.SolidBrush($bg)
            $e.Graphics.FillRectangle($b, $e.Bounds); $b.Dispose()
            $r = [System.Drawing.Rectangle]::new(($e.Bounds.X + 6), $e.Bounds.Y, [Math]::Max(10, ($e.Bounds.Width - 8)), $e.Bounds.Height)
            $flags = [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis
            try { if ($s.Columns[$e.ColumnIndex].TextAlign -eq 'Right') { $flags = $flags -bor [System.Windows.Forms.TextFormatFlags]::Right }
                  else { $flags = $flags -bor [System.Windows.Forms.TextFormatFlags]::Left } } catch { }
            [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $text, $fontBase, $r, $color, $flags)
            $e.DrawDefault = $false
            } catch { Log "TC DRAW ERR(sub col=$($e.ColumnIndex)): $($_.Exception.Message)"; $e.DrawDefault = $false }
        })
        $lv.Add_MouseMove({
            param($s, $e)
            $cfg = $s.Tag
            $it = $s.GetItemAt($e.X, $e.Y)
            $i = if ($it) { $it.Index } else { -1 }
            if ($i -ne $cfg.hover) { $cfg.hover = $i; $s.Invalidate() }
        })
        $lv.Add_MouseLeave({
            param($s, $e)
            $cfg = $s.Tag
            if ($cfg.hover -ne -1) { $cfg.hover = -1; $s.Invalidate() }
        })
        if ($Mode -eq 'check') {
            $lv.Add_MouseDown({
                param($s, $e)
                $cfg = $s.Tag
                $it = $s.GetItemAt($e.X, $e.Y)
                if ($it) {
                    $k = "$($it.Tag)"
                    if ($cfg.checked.ContainsKey($k)) { $cfg.checked.Remove($k) } else { $cfg.checked[$k] = $true }
                    $s.Invalidate()
                    Update-PickSummary
                }
            })
        }
    }

    function Build-Columns {
        param($lv, $widths, $names, $rightCols)
        for ($i = 0; $i -lt $names.Count; $i++) {
            $ch = $lv.Columns.Add($names[$i], $widths[$i])
            if ($rightCols -contains $i) { $ch.TextAlign = 'Right' }
        }
    }

    # ================= ① 选择目录 =================
    $lblPk1 = New-Object System.Windows.Forms.Label
    $lblPk1.Text = "把占空间的大目录搬到其他盘"
    $lblPk1.Font = $fontH2
    $lblPk1.AutoSize = $true
    $lblPk1.Location = New-Object System.Drawing.Point(4, 2)
    $pnlPick.Controls.Add($lblPk1)

    $lblPk2 = New-Object System.Windows.Forms.Label
    $lblPk2.Text = "搬移后原路径保留目录联接，软件照旧能找到数据，无需改任何配置。目标盘需为 NTFS 本地磁盘。"
    $lblPk2.ForeColor = $T.TextDim
    $lblPk2.AutoSize = $true
    $lblPk2.Location = New-Object System.Drawing.Point(4, 30)
    $pnlPick.Controls.Add($lblPk2)

    $tcFilterLbl = New-Object System.Windows.Forms.Label
    $tcFilterLbl.ForeColor = $T.Accent
    $tcFilterLbl.AutoSize = $true
    $tcFilterLbl.Location = New-Object System.Drawing.Point(4, 56)
    $pnlPick.Controls.Add($tcFilterLbl)
    $tcFilterLink = New-Object System.Windows.Forms.LinkLabel
    $tcFilterLink.Text = "查看全部工具"
    $tcFilterLink.LinkColor = $T.Accent
    $tcFilterLink.AutoSize = $true
    $tcFilterLink.Location = New-Object System.Drawing.Point(120, 56)
    $pnlPick.Controls.Add($tcFilterLink)

    $lblPkTarget = New-Object System.Windows.Forms.Label
    $lblPkTarget.Text = "目标位置（会创建同名子目录）："
    $lblPkTarget.AutoSize = $true
    $lblPkTarget.Location = New-Object System.Drawing.Point(4, 88)
    $pnlPick.Controls.Add($lblPkTarget)

    $txtTcTarget = New-Object System.Windows.Forms.TextBox
    $txtTcTarget.Location = New-Object System.Drawing.Point(4, 112)
    $txtTcTarget.Width = 470
    $txtTcTarget.BorderStyle = 'FixedSingle'
    $txtTcTarget.BackColor = $T.Bg; $txtTcTarget.ForeColor = $T.Text
    $pnlPick.Controls.Add($txtTcTarget)
    if ($targetParent) { $txtTcTarget.Text = $targetParent }

    $btnTcBrowse = New-Btn "浏览" 'ghost' 76
    $btnTcBrowse.Location = New-Object System.Drawing.Point(484, 110)
    $pnlPick.Controls.Add($btnTcBrowse)

    $lblTcFree = New-Object System.Windows.Forms.Label
    $lblTcFree.ForeColor = $T.TextDim
    $lblTcFree.AutoSize = $true
    $lblTcFree.Location = New-Object System.Drawing.Point(572, 114)
    $pnlPick.Controls.Add($lblTcFree)

    $lblPkSug = New-Object System.Windows.Forms.Label
    $lblPkSug.Text = "常用位置："
    $lblPkSug.ForeColor = $T.TextDim
    $lblPkSug.AutoSize = $true
    $lblPkSug.Location = New-Object System.Drawing.Point(4, 144)
    $pnlPick.Controls.Add($lblPkSug)
    # 建议目标：除源盘外的固定磁盘根 + \AI-Data（LinkLabel 点击填入）
    try {
        $sugX = 92
        $srcRoot = [System.IO.Path]::GetPathRoot("$($cands[0].path)")
        foreach ($d in [System.IO.DriveInfo]::GetDrives()) {
            if ($sugX -gt 420) { break }
            try {
                if ($d.DriveType -ne 'Fixed' -or -not $d.IsReady) { continue }
                if ($d.RootDirectory.FullName -ieq $srcRoot) { continue }
                $sugPath = Join-Path $d.RootDirectory.FullName 'AI-Data'
                $lk = New-Object System.Windows.Forms.LinkLabel
                $lk.Text = $sugPath
                $lk.LinkColor = $T.Accent; $lk.ActiveLinkColor = $T.Accent
                $lk.AutoSize = $true
                $lk.Location = New-Object System.Drawing.Point($sugX, 144)
                $lk.Tag = $sugPath
                $lk.Add_Click({ param($s, $e) $txtTcTarget.Text = "$($s.Tag)"; Update-FreeHint })
                $pnlPick.Controls.Add($lk)
                $sugX = $sugX + $lk.PreferredWidth + 18
            } catch { }
        }
    } catch { }

    $lvPick = New-Object System.Windows.Forms.ListView
    $lvPick.Location = New-Object System.Drawing.Point(4, 170)
    $lvPick.Size = New-Object System.Drawing.Size(812, 296)
    $lvPick.BackColor = $T.Bg; $lvPick.ForeColor = $T.Text
    [void]$lvPick.Columns.Add("目录", 330)
    [void]$lvPick.Columns.Add("工具", 90)
    [void]$lvPick.Columns.Add("体积", 96); $lvPick.Columns[2].TextAlign = 'Right'
    [void]$lvPick.Columns.Add("说明", 280)
    Register-TcList $lvPick 'check'
    $pnlPick.Controls.Add($lvPick)

    $lblPkHint = New-Object System.Windows.Forms.Label
    $lblPkHint.Text = "点击行可勾选 / 取消。父目录与子目录同时被选时，只搬父目录。"
    $lblPkHint.ForeColor = $T.TextDim
    $lblPkHint.Font = $fontSmall
    $lblPkHint.AutoSize = $true
    $lblPkHint.Location = New-Object System.Drawing.Point(4, 470)
    $pnlPick.Controls.Add($lblPkHint)

    # ================= ② 确认计划 =================
    $lblPlDir = New-Object System.Windows.Forms.Label
    $lblPlDir.Font = $fontH2
    $lblPlDir.AutoSize = $true
    $lblPlDir.Location = New-Object System.Drawing.Point(4, 2)
    $pnlPlan.Controls.Add($lblPlDir)

    $lblPlTotal = New-Object System.Windows.Forms.Label
    $lblPlTotal.AutoSize = $true
    $lblPlTotal.Location = New-Object System.Drawing.Point(4, 34)
    $pnlPlan.Controls.Add($lblPlTotal)

    $lblPlWarn = New-Object System.Windows.Forms.Label
    $lblPlWarn.ForeColor = $T.Warn
    $lblPlWarn.Location = New-Object System.Drawing.Point(4, 60)
    $lblPlWarn.Size = New-Object System.Drawing.Size(812, 40)
    $pnlPlan.Controls.Add($lblPlWarn)

    $lvPlan = New-Object System.Windows.Forms.ListView
    $lvPlan.Location = New-Object System.Drawing.Point(4, 106)
    $lvPlan.Size = New-Object System.Drawing.Size(812, 360)
    $lvPlan.BackColor = $T.Bg; $lvPlan.ForeColor = $T.Text
    [void]$lvPlan.Columns.Add("目录", 330)
    [void]$lvPlan.Columns.Add("体积", 96); $lvPlan.Columns[1].TextAlign = 'Right'
    [void]$lvPlan.Columns.Add("落点（同名自动加序号）", 370)
    Register-TcList $lvPlan 'status'
    $pnlPlan.Controls.Add($lvPlan)

    # ================= ③ 正在迁移 =================
    $lblRunCur = New-Object System.Windows.Forms.Label
    $lblRunCur.Font = $fontH2
    $lblRunCur.AutoSize = $true
    $lblRunCur.Location = New-Object System.Drawing.Point(4, 2)
    $pnlRun.Controls.Add($lblRunCur)

    $tcProg = New-Object System.Windows.Forms.Panel
    $tcProg.Location = New-Object System.Drawing.Point(4, 40)
    $tcProg.Size = New-Object System.Drawing.Size(700, 14)
    $tcProg.BackColor = $T.Bg
    $pnlRun.Controls.Add($tcProg)

    $lblRunPct = New-Object System.Windows.Forms.Label
    $lblRunPct.Text = "0%"
    $lblRunPct.Font = New-Object System.Drawing.Font("Consolas", 10, [System.Drawing.FontStyle]::Bold)
    $lblRunPct.ForeColor = $T.Accent
    $lblRunPct.AutoSize = $true
    $lblRunPct.Location = New-Object System.Drawing.Point(714, 36)
    $pnlRun.Controls.Add($lblRunPct)

    $lblRunTip = New-Object System.Windows.Forms.Label
    $lblRunTip.Text = "迁移期间请不要关闭本窗口；「停止」会在当前目录搬完后生效（robocopy 单次搬移不可中断）。"
    $lblRunTip.ForeColor = $T.TextDim
    $lblRunTip.Font = $fontSmall
    $lblRunTip.AutoSize = $true
    $lblRunTip.Location = New-Object System.Drawing.Point(4, 64)
    $pnlRun.Controls.Add($lblRunTip)

    $lvRun = New-Object System.Windows.Forms.ListView
    $lvRun.Location = New-Object System.Drawing.Point(4, 92)
    $lvRun.Size = New-Object System.Drawing.Size(812, 374)
    $lvRun.BackColor = $T.Bg; $lvRun.ForeColor = $T.Text
    [void]$lvRun.Columns.Add("状态", 96)
    [void]$lvRun.Columns.Add("目录", 300)
    [void]$lvRun.Columns.Add("体积", 96); $lvRun.Columns[2].TextAlign = 'Right'
    [void]$lvRun.Columns.Add("说明", 320)
    Register-TcList $lvRun 'status'
    $pnlRun.Controls.Add($lvRun)

    # ================= ④ 迁移结果 =================
    $lblRsSum = New-Object System.Windows.Forms.Label
    $lblRsSum.Font = $fontH2
    $lblRsSum.AutoSize = $true
    $lblRsSum.Location = New-Object System.Drawing.Point(4, 2)
    $pnlResult.Controls.Add($lblRsSum)

    $lblRsCheck = New-Object System.Windows.Forms.Label
    $lblRsCheck.AutoSize = $true
    $lblRsCheck.Location = New-Object System.Drawing.Point(4, 34)
    $pnlResult.Controls.Add($lblRsCheck)

    $lvResult = New-Object System.Windows.Forms.ListView
    $lvResult.Location = New-Object System.Drawing.Point(4, 66)
    $lvResult.Size = New-Object System.Drawing.Size(812, 400)
    $lvResult.BackColor = $T.Bg; $lvResult.ForeColor = $T.Text
    [void]$lvResult.Columns.Add("状态", 96)
    [void]$lvResult.Columns.Add("目录", 300)
    [void]$lvResult.Columns.Add("体积", 96); $lvResult.Columns[2].TextAlign = 'Right'
    [void]$lvResult.Columns.Add("落点 / 原因", 320)
    Register-TcList $lvResult 'status'
    $pnlResult.Controls.Add($lvResult)

    # ================= 行为 =================
    function Format-SzLocal([long]$b) {
        try { return Format-Sz $b } catch {
            if ($b -ge 1GB) { return ("{0:N1} GB" -f ($b / 1GB)) }
            if ($b -ge 1MB) { return ("{0:N1} MB" -f ($b / 1MB)) }
            return ("{0} KB" -f [int]($b / 1KB))
        }
    }

    function Update-PickSummary {
        $cnt = 0; $bytes = [long]0
        foreach ($c in $cands) {
            if ($checked.ContainsKey("$($c.path)".ToLowerInvariant())) { $cnt++; $bytes += [long]$c.sizeBytes }
        }
        $tcSum.Text = "已选 $cnt/$($cands.Count) 项 · 合计 $(Format-SzLocal $bytes)"
        $btnNext.Enabled = ($cnt -gt 0)
    }

    function Fill-PickList {
        $lvPick.BeginUpdate()
        $lvPick.Items.Clear()
        foreach ($c in $cands) {
            $it = New-Object System.Windows.Forms.ListViewItem("$(Split-Path "$($c.path)" -Leaf)")
            $it.Tag = "$($c.path)".ToLowerInvariant()
            $tn = $toolNames["$($c.toolId)"]; if (-not $tn) { $tn = "$($c.toolId)" }
            [void]$it.SubItems.Add($tn)
            [void]$it.SubItems.Add("$($c.sizeHuman)")
            $note = ""
            if ($c.PSObject.Properties['relatedTo'] -and $c.relatedTo) { $note = "关联项目：$($c.relatedTo)" }
            elseif ($c.PSObject.Properties['purpose'] -and $c.purpose) { $note = "$($c.purpose)" }
            else { $note = "$($c.path)" }
            [void]$it.SubItems.Add($note)
            [void]$lvPick.Items.Add($it)
        }
        $lvPick.EndUpdate()
    }

    function Update-FreeHint {
        $lblTcFree.Text = ""
        $p = $txtTcTarget.Text.Trim()
        if (-not $p) { return }
        try {
            $root = [System.IO.Path]::GetPathRoot($p)
            $d = New-Object System.IO.DriveInfo($root)
            if ($d.IsReady) { $lblTcFree.Text = "剩余 $(Format-SzLocal $d.AvailableFreeSpace)" }
        } catch { }
    }

    function Build-PlanItems {
        $items = @()
        foreach ($c in $cands) {
            if (-not $checked.ContainsKey("$($c.path)".ToLowerInvariant())) { continue }
            $items += @{
                source       = "$($c.path)"
                targetParent = $targetParent
                name         = (Split-Path "$($c.path)" -Leaf)
                sizeBytes    = [long]$c.sizeBytes
                sizeHuman    = "$($c.sizeHuman)"
                note         = "$($c.relatedTo)"
                toolId       = "$($c.toolId)"
            }
        }
        return ,$items
    }

    function Render-Plan {
        $stc.planned = Build-PlanItems
        $totalBytes = [long]0
        foreach ($p in $stc.planned) { $totalBytes = $totalBytes + [long]$p.sizeBytes }
        # 方向条：源盘 → 目标盘
        $srcRoot = [System.IO.Path]::GetPathRoot("$($stc.planned[0].source)")
        $dstRoot = [System.IO.Path]::GetPathRoot($targetParent)
        $srcFree = ""; $dstFree = ""
        try { $d1 = New-Object System.IO.DriveInfo($srcRoot); if ($d1.IsReady) { $srcFree = Format-SzLocal $d1.AvailableFreeSpace } } catch { }
        try { $d2 = New-Object System.IO.DriveInfo($dstRoot); if ($d2.IsReady) { $dstFree = Format-SzLocal $d2.AvailableFreeSpace } } catch { }
        $lblPlDir.Text = "迁移方向：$srcRoot（剩余 $srcFree）   →   $targetParent（剩余 $dstFree）"
        $lblPlTotal.Text = "共 $($stc.planned.Count) 项 · 合计 $(Format-SzLocal $totalBytes)"
        $warn = "迁移前请完全退出相关 AI 软件，文件被占用会导致该项失败并自动回滚；同名目标目录会自动加序号。"
        if ($dstFree) {
            try {
                $d2 = New-Object System.IO.DriveInfo($dstRoot)
                if ($d2.AvailableFreeSpace -lt ($totalBytes + 100MB)) {
                    $warn = "目标盘空间不足：需要约 $(Format-SzLocal ($totalBytes + 100MB))，当前可用 $dstFree。请换一个目标位置。"
                    $lblPlWarn.ForeColor = $T.Danger
                } else { $lblPlWarn.ForeColor = $T.Warn }
            } catch { }
        }
        $lblPlWarn.Text = $warn
        $lvPlan.BeginUpdate(); $lvPlan.Items.Clear()
        $names = @{}
        foreach ($p in $stc.planned) {
            $dest = Join-Path $targetParent $p.name
            $suffix = ""
            if ($names.ContainsKey($dest.ToLowerInvariant())) { $suffix = "（同名，将自动加序号）" }
            $names[$dest.ToLowerInvariant()] = $true
            $it = New-Object System.Windows.Forms.ListViewItem("$($p.name)")
            $it.Tag = "pending"
            [void]$it.SubItems.Add("$($p.sizeHuman)")
            [void]$it.SubItems.Add("$dest$suffix")
            [void]$lvPlan.Items.Add($it)
        }
        $lvPlan.EndUpdate()
    }

    function Build-RunList {
        param([object[]]$Subset)
        $lvRun.BeginUpdate(); $lvRun.Items.Clear()
        foreach ($p in $Subset) {
            $it = New-Object System.Windows.Forms.ListViewItem("○ 待迁移")
            $it.Tag = "pending"
            [void]$it.SubItems.Add("$($p.name)")
            [void]$it.SubItems.Add("$($p.sizeHuman)")
            [void]$it.SubItems.Add("")
            [void]$lvRun.Items.Add($it)
        }
        $lvRun.EndUpdate()
    }

    function Start-Run {
        param([int[]]$OrigMap)
        if ($script:worker) { [void][System.Windows.Forms.MessageBox]::Show("正在执行其他任务，请稍候。", "迁移中心", 'OK', 'Information'); return }
        $subset = @()
        foreach ($ix in $OrigMap) { $subset += $stc.planned[$ix] }
        if ($subset.Count -eq 0) { return }
        $sum = [long]0
        foreach ($ix in $OrigMap) { $sum = $sum + [long]$stc.planned[$ix].sizeBytes }
        $ui = [hashtable]::Synchronized(@{
            states = @{}; current = -1; currentName = ''; done = 0
            doneBytes = [long]0; totalBytes = $sum
            overall = 0; cancel = $false; finished = $false; total = $subset.Count
        })
        $stc.ui = $ui
        $stc.map = $OrigMap
        $stc.running = $true
        Build-RunList $subset
        $lblRunPct.Text = "0%"
        $lblRunCur.Text = "正在准备…"
        $btnStopRun.Enabled = $true
        Set-Stage 'run'
        $tcTimer.Start()
        $ctx = @{ modulePath = $modulePath; ui = $ui; progress = $script:progress; items = $subset }
        $label = "正在批量迁移 $($subset.Count) 个目录"
        $ok = Start-BgTask -Label $label -ScriptText $script:tcScript -ArgList @($ctx) -OnDone {
            param($out, $errText)
            try {
                if ($dlg.IsDisposed) { $statusLbl.Text = "迁移结束（结果已写入操作记录）"; return }
                if ($errText -and -not $stc.ui.finished) {
                    for ($i = 0; $i -lt $stc.states.Count; $i++) {
                        $s = "$($stc.states[$i].status)"
                        if ($s -eq 'running' -or $s -eq 'pending') {
                            $stc.states[$i] = @{ status = 'cancelled'; dest = ''; error = '任务被强制停止，请检查源目录与目标目录' }
                        }
                    }
                }
                Finish-Run
            } catch { Log "TC OnDone error: $($_.Exception.Message)" }
        }
        if (-not $ok) { $tcTimer.Stop(); $stc.running = $false; Set-Stage 'plan' }
    }

    function Finish-Run {
        param([string]$ErrText = '')
        $stc.running = $false
        # 合并子集状态到全量列表
        for ($k = 0; $k -lt $stc.map.Count; $k++) {
            $o = $stc.map[$k]
            if ($stc.ui.states[$k]) { $stc.states[$o] = $stc.ui.states[$k] }
        }
        # 中断兜底：还没轮到的项标记取消
        for ($i = 0; $i -lt $stc.states.Count; $i++) {
            if ("$($stc.states[$i].status)" -eq 'running' -or "$($stc.states[$i].status)" -eq 'pending') {
                $stc.states[$i] = @{ status = 'cancelled'; dest = ''; error = '任务被停止，未开始搬移' }
            }
        }
        # 操作日志（与现有转移同一 action，便于「操作记录」与联接体检复用）
        for ($i = 0; $i -lt $stc.states.Count; $i++) {
            $s = $stc.states[$i]; $p = $stc.planned[$i]
            if ("$($s.status)" -eq 'pending') { continue }
            $r = switch ("$($s.status)") { 'done' { 'ok' } 'failed' { 'fail' } default { 'cancelled' } }
            $det = switch ("$($s.status)") {
                'done' { "已转移到 $($s.dest)（原路径保留目录联接）" }
                'failed' { "$($s.error)（已自动回滚）" }
                default { "未开始（取消 / 中断）" }
            }
            Add-OpLog -Action 'move' -Target "$($p.source)" -SizeBytes ([long]$p.sizeBytes) -Result $r -Detail $det -ToolId "$($p.toolId)"
        }
        # 联接体检：成功项的原路径应已是目录联接
        $okLinks = 0; $okTotal = 0
        for ($i = 0; $i -lt $stc.states.Count; $i++) {
            if ("$($stc.states[$i].status)" -eq 'done') {
                $okTotal++
                try {
                    $att = (Get-Item -LiteralPath "$($stc.planned[$i].source)" -Force).Attributes
                    if ($att -band [System.IO.FileAttributes]::ReparsePoint) { $okLinks++ }
                } catch { }
            }
        }
        $stc.linkCheck = @{ ok = $okLinks; total = $okTotal }
        # 汇总
        $okN = 0; $failN = 0; $cancelN = 0; $freed = [long]0
        for ($i = 0; $i -lt $stc.states.Count; $i++) {
            switch ("$($stc.states[$i].status)") {
                'done' { $okN++; $freed += [long]$stc.planned[$i].sizeBytes }
                'failed' { $failN++ }
                'cancelled' { $cancelN++ }
            }
        }
        $sumTxt = "迁移结果：$okN/$($stc.states.Count) 已迁移 · 原盘已释放 $(Format-SzLocal $freed)"
        if ($failN -gt 0) { $sumTxt += " · $failN 项失败（数据仍在原位置）" }
        if ($cancelN -gt 0) { $sumTxt += " · $cancelN 项已取消" }
        if ($ErrText) { $sumTxt += "`n注意：$ErrText" }
        $lblRsSum.Text = $sumTxt
        $chkTxt = "联接体检：$okLinks/$okTotal 正常 · 数据校验：源路径已清空"
        if ($okTotal -gt 0 -and $okLinks -lt $okTotal) { $lblRsCheck.ForeColor = $T.Warn } else { $lblRsCheck.ForeColor = $T.TextDim }
        $lblRsCheck.Text = $chkTxt
        $lvResult.BeginUpdate(); $lvResult.Items.Clear()
        for ($i = 0; $i -lt $stc.planned.Count; $i++) {
            $s = $stc.states[$i]; $p = $stc.planned[$i]
            $it = New-Object System.Windows.Forms.ListViewItem("$($s.status)")
            $it.Tag = "$($s.status)"
            [void]$it.SubItems.Add("$($p.name)")
            [void]$it.SubItems.Add("$($p.sizeHuman)")
            $d = switch ("$($s.status)") {
                'done' { "$($s.dest)" }
                'failed' { "已自动回滚 · $($s.error)" }
                'cancelled' { "已取消（未搬移）" }
                default { "未执行" }
            }
            [void]$it.SubItems.Add($d)
            [void]$lvResult.Items.Add($it)
        }
        $lvResult.EndUpdate()
        $btnRetry.Visible = ($failN -gt 0)
        $tcTimer.Stop()
        Set-Stage 'result'
        $statusLbl.Text = "迁移结束：$okN/$($stc.states.Count) 成功 · 已释放 $(Format-SzLocal $freed)"
    }

    # 轮询后台状态（与主窗体 workerTimer 同节奏）
    $tcTimer = New-Object System.Windows.Forms.Timer
    $tcTimer.Interval = 250
    $tcTimer.Add_Tick({
        if ($dlg.IsDisposed) { $tcTimer.Stop(); return }
        if (-not $stc.running -or -not $stc.ui) { return }
        $ui = $stc.ui
        $lblRunPct.Text = "$($ui.overall)%"
        $tcProg.Invalidate()
        if ($ui.total -gt 0) {
            $lblRunCur.Text = "正在搬移「$($ui.currentName)」… $([int]$ui.done + 1)/$($ui.total)"
        }
        # 状态行按需更新（渲染过的状态记下来，变化才重绘）
        for ($k = 0; $k -lt $stc.map.Count; $k++) {
            $o = $stc.map[$k]
            $s = $ui.states[$k]
            if (-not $s) { continue }
            if ($rendered[$k] -ne "$($s.status)") {
                $rendered[$k] = "$($s.status)"
                $row = $lvRun.Items[$k]
                if ($row) {
                    $row.Tag = "$($s.status)"
                    if ("$($s.status)" -eq 'done') { $row.SubItems[3].Text = "$($s.dest)" }
                    elseif ("$($s.status)" -eq 'failed') { $row.SubItems[3].Text = "已自动回滚 · $($s.error)" }
                    elseif ("$($s.status)" -eq 'running') { $row.SubItems[3].Text = "robocopy 搬移中…" }
                }
            }
        }
        if ([bool]$ui.finished) { Finish-Run }
    })
    $rendered = @{}

    # 阶段切换：面板显隐 + 步骤文字 + 按钮组显隐
    function Set-Stage([string]$s) {
        $stc.stage = $s
        $pnlPick.Visible = ($s -eq 'pick')
        $pnlPlan.Visible = ($s -eq 'plan')
        $pnlRun.Visible = ($s -eq 'run')
        $pnlResult.Visible = ($s -eq 'result')
        $lblTcStep.Text = switch ($s) {
            'pick'   { "① 选择目录" }
            'plan'   { "② 确认计划" }
            'run'    { "③ 正在迁移" }
            'result' { "④ 迁移结果" }
        }
        $btnNext.Visible = ($s -eq 'pick')
        $btnGo.Visible = ($s -eq 'plan')
        $btnBack.Visible = ($s -eq 'plan')
        $btnStopRun.Visible = ($s -eq 'run')
        $btnRetry.Visible = ($s -eq 'result' -and $btnRetry.Visible)
        $btnDone.Visible = ($s -eq 'result')
        $lnkAdvLink.Visible = ($s -eq 'pick')
        $lnkAdvRestore.Visible = ($s -eq 'pick')
        $tcSum.Visible = ($s -eq 'pick')
        $btnNext.Enabled = ($checked.Count -gt 0)
        $btnGo.Enabled = ($stc.planned.Count -gt 0)
    }

    # ---- 事件 ----
    $btnTcBrowse.Add_Click({
        $d = New-Object System.Windows.Forms.FolderBrowserDialog
        $d.Description = "选择迁移目标位置（会在其中创建同名子目录）"
        $d.ShowNewFolderButton = $true
        if ($txtTcTarget.Text.Trim()) { $d.SelectedPath = $txtTcTarget.Text.Trim() }
        if ($d.ShowDialog($dlg) -eq [System.Windows.Forms.DialogResult]::OK) {
            $txtTcTarget.Text = $d.SelectedPath
            Update-FreeHint
        }
        $d.Dispose()
    })
    $txtTcTarget.Add_TextChanged({ Update-FreeHint })

    $btnNext.Add_Click({
        if ($checked.Count -eq 0) { [void][System.Windows.Forms.MessageBox]::Show("先勾选要迁移的目录。", "迁移中心", 'OK', 'Information'); return }
        $targetParent = $txtTcTarget.Text.Trim()
        if (-not $targetParent) { [void][System.Windows.Forms.MessageBox]::Show("请先填写目标位置。", "迁移中心", 'OK', 'Information'); return }
        if (-not (Test-Path -LiteralPath $targetParent -PathType Container)) {
            try { [void](New-Item -ItemType Directory -Path $targetParent -Force) } catch {
                [void][System.Windows.Forms.MessageBox]::Show("目标位置不可用：$($_.Exception.Message)", "迁移中心", 'OK', 'Warning'); return
            }
        }
        Render-Plan
        if ($stc.planned.Count -eq 0) { [void][System.Windows.Forms.MessageBox]::Show("没有生成迁移计划。", "迁移中心", 'OK', 'Information'); return }
        Set-Stage 'plan'
    })
    $btnBack.Add_Click({ Set-Stage 'pick' })
    $btnGo.Add_Click({ Start-Run (0..($stc.planned.Count - 1)) })
    $btnStopRun.Add_Click({
        if ($stc.ui) { $stc.ui.cancel = $true }
        $btnStopRun.Enabled = $false
        $lblRunCur.Text = "正在停止…（会在当前目录搬完后生效）"
    })
    $btnRetry.Add_Click({
        $failedIdx = @()
        for ($i = 0; $i -lt $stc.states.Count; $i++) {
            if ("$($stc.states[$i].status)" -eq 'failed') { $failedIdx += $i }
        }
        if ($failedIdx.Count -gt 0) { Start-Run $failedIdx }
    })
    $btnDone.Add_Click({ $dlg.Close() })
    $lnkAdvLink.Add_Click({ $dlg.Close(); Show-TransferDialog -InitialMode 'link' })
    $lnkAdvRestore.Add_Click({ $dlg.Close(); Show-TransferDialog -InitialMode 'restore' })
    $tcFilterLink.Add_Click({
        $stc.filter = ''
        $cands = $allCands
        $tcFilterLbl.Visible = $false; $tcFilterLink.Visible = $false
        Fill-PickList; Update-PickSummary
    })

    $dlg.Add_FormClosing({
        param($s, $e)
        if ($stc.running) {
            $e.Cancel = $true
            [void][System.Windows.Forms.MessageBox]::Show("正在迁移，请先点「停止」再关闭（停止会在当前目录搬完后生效）。", "迁移中心",
                [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        }
    })

    # ---- 初始渲染 ----
    if ($FilterToolId) {
        $tn = $toolNames["$FilterToolId"]; if (-not $tn) { $tn = $FilterToolId }
        $tcFilterLbl.Text = "已按「$tn」筛选 ·"
        $tcFilterLink.Visible = $true
    } else {
        $tcFilterLbl.Visible = $false; $tcFilterLink.Visible = $false
    }
    Fill-PickList
    Update-FreeHint
    Update-PickSummary
    Set-Stage 'pick'

    # ---- 自测钩子：AI_CLEANER_TEST_TC=pick|plan|run|fail|result（渲染对应阶段后截屏退出）----
    $demo = "$env:AI_CLEANER_TEST_TC"
    if ($demo) {
        if ($demo -ne 'pick') {
            foreach ($c in $cands) { $checked["$($c.path)".ToLowerInvariant()] = $true }
            if (-not $targetParent) { $targetParent = 'D:\AI-Data' }
            $stc.planned = Build-PlanItems
            $stc.states = @($stc.planned | ForEach-Object { @{ status = 'pending'; dest = ''; error = '' } })
            $rendered = @{}
            $n = $stc.planned.Count
            switch ($demo) {
                'plan' { Render-Plan; Set-Stage 'plan' }
                'run' {
                    if ($n -gt 0) { $stc.states[0] = @{ status = 'done'; dest = (Join-Path $targetParent $stc.planned[0].name); error = '' } }
                    if ($n -gt 1) { $stc.states[1] = @{ status = 'running'; dest = ''; error = '' } }
                    $curIdx = if ($n -gt 1) { 1 } else { 0 }
                    $curName = $stc.planned[$curIdx].name
                    $lblRunCur.Text = "正在搬移「$curName」… $($curIdx + 1)/$n"
                    $lblRunPct.Text = "63%"
                    $stc.ui = [hashtable]::Synchronized(@{
                        states = @{}; overall = 63; current = $curIdx
                        currentName = $curName
                        done = $curIdx; total = $n; finished = $false
                    })
                    for ($k = 0; $k -lt $n; $k++) { $stc.ui.states[$k] = $stc.states[$k]; $rendered[$k] = "$($stc.states[$k].status)" }
                    Build-RunList $stc.planned
                    # demo 不跑 tick，直接把已定状态渲染到行上
                    for ($k = 0; $k -lt $n; $k++) {
                        $row = $lvRun.Items[$k]
                        if ($row) {
                            $row.Tag = "$($stc.states[$k].status)"
                            if ("$($stc.states[$k].status)" -eq 'done') { $row.SubItems[3].Text = "$($stc.states[$k].dest)" }
                            elseif ("$($stc.states[$k].status)" -eq 'running') { $row.SubItems[3].Text = "robocopy 搬移中…" }
                        }
                    }
                    $lvRun.Invalidate()
                    $tcProg.Invalidate()
                    Set-Stage 'run'
                }
                'fail' {
                    if ($n -gt 0) {
                        # 第 0 项演示失败（占用回滚），其余成功；候选不足 3 项时也能看到失败态
                        $stc.states[0] = @{ status = 'failed'; dest = ''; error = '源目录被占用：Trae.exe（PID 1234）正在使用该目录下的文件' }
                        for ($k = 1; $k -lt $n; $k++) { $stc.states[$k] = @{ status = 'done'; dest = (Join-Path $targetParent $stc.planned[$k].name); error = '' } }
                    }
                    $stc.ui = [hashtable]::Synchronized(@{ states = @{}; overall = 100; finished = $true })
                    for ($k = 0; $k -lt $n; $k++) { $stc.ui.states[$k] = $stc.states[$k] }
                    $stc.map = @(0..($n - 1))
                    $tcTimer.Stop()
                    Finish-Run
                }
                'result' {
                    for ($k = 0; $k -lt $n; $k++) { $stc.states[$k] = @{ status = 'done'; dest = (Join-Path $targetParent $stc.planned[$k].name); error = '' } }
                    $stc.ui = [hashtable]::Synchronized(@{ states = @{}; overall = 100; finished = $true })
                    for ($k = 0; $k -lt $n; $k++) { $stc.ui.states[$k] = $stc.states[$k] }
                    $stc.map = @(0..($n - 1))
                    $tcTimer.Stop()
                    Finish-Run
                }
            }
        }
        $dlg.Show($form)
        $dlg.TopMost = $true
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 700
        [void][System.Windows.Forms.Application]::DoEvents()
        try {
            # PrintWindow(flag=2) 不依赖窗口 Z 序（CopyFromScreen 会被遮挡窗口污染）
            if (-not ('GuiTcCap' -as [type])) {
                Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public struct GuiTcRect { public int Left, Top, Right, Bottom; }
public static class GuiTcCap {
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out GuiTcRect r);
}
"@ -ReferencedAssemblies @('System.dll', 'System.Drawing')
            }
            $h = $dlg.Handle
            $r = New-Object GuiTcRect
            [void][GuiTcCap]::GetWindowRect($h, [ref]$r)
            $w = $r.Right - $r.Left; $hh = $r.Bottom - $r.Top
            $bmp = New-Object System.Drawing.Bitmap($w, $hh)
            $g = [System.Drawing.Graphics]::FromImage($bmp)
            $hdc = $g.GetHdc()
            [void][GuiTcCap]::PrintWindow($h, $hdc, 2)
            $g.ReleaseHdc($hdc)
            $bmp.Save("$env:AI_CLEANER_TC_SHOT", [System.Drawing.Imaging.ImageFormat]::Png)
            $g.Dispose(); $bmp.Dispose()
            Log "CAPTURED tc $demo ${w}x${hh} -> $env:AI_CLEANER_TC_SHOT"
        } catch { Log "TC CAPTURE ERROR: $($_.Exception.Message)" }
        $dlg.Close()
        return
    }

    [void]$dlg.ShowDialog($form)
}
# ============ 全局「空间搬家」对话框 ============
function Show-TransferDialog {
    param([string]$InitialMode = 'move')
    if ($script:worker) { $statusLbl.Text = "正在处理中，请稍候…"; return }

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "空间搬家 · 无损迁移大文件夹"
    $dlg.StartPosition = 'CenterParent'
    # 高度加大：模式面板（58 + 380 = 438）必须给底部按钮栏留出空间，否则会被压住
    $dlg.Size = New-Object System.Drawing.Size(640, 566)
    $dlg.MinimumSize = New-Object System.Drawing.Size(600, 520)
    $dlg.BackColor = $T.Surface
    $dlg.ForeColor = $T.Text
    $dlg.Font = $fontBase
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
    $dlg.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false

    # --- 顶部标签 ---
    $tabMove = New-Btn "① 搬家并建立链接" 'ghost' 160
    $tabMove.Location = New-Object System.Drawing.Point(16, 12)
    $tabMove.Tag = 'mode'
    $tabMove.Add_Click({ Switch-TransferTab 'move' })
    $dlg.Controls.Add($tabMove)

    $tabLink = New-Btn "② 只建立链接" 'ghost' 140
    $tabLink.Location = New-Object System.Drawing.Point(178, 12)
    $tabLink.Tag = 'mode'
    $tabLink.Add_Click({ Switch-TransferTab 'link' })
    $dlg.Controls.Add($tabLink)

    $tabRestore = New-Btn "↩ 还原" 'ghost' 96
    $tabRestore.Location = New-Object System.Drawing.Point(320, 12)
    $tabRestore.Tag = 'mode'
    $tabRestore.Add_Click({ Switch-TransferTab 'restore' })
    $dlg.Controls.Add($tabRestore)

    # --- 三个模式面板（同一位置重叠，Visible 切换） ---
    $panelY = 58; $panelH = 380
    function Build-ModeA {
        $p = New-Object System.Windows.Forms.Panel
        $p.Location = New-Object System.Drawing.Point(16, $panelY)
        $p.Size = New-Object System.Drawing.Size(572, $panelH)
        $p.BackColor = $T.Surface
        return $p
    }
    function Build-ModeB {
        $p = New-Object System.Windows.Forms.Panel
        $p.Location = New-Object System.Drawing.Point(16, $panelY)
        $p.Size = New-Object System.Drawing.Size(572, $panelH)
        $p.BackColor = $T.Surface
        return $p
    }
    function Build-Restore {
        $p = New-Object System.Windows.Forms.Panel
        $p.Location = New-Object System.Drawing.Point(16, $panelY)
        $p.Size = New-Object System.Drawing.Size(572, $panelH)
        $p.BackColor = $T.Surface
        return $p
    }

    # 模式A
    $panelMove = Build-ModeA
    $lblMA1 = New-Object System.Windows.Forms.Label
    $lblMA1.Text = "源目录（要搬走的文件夹）："
    $lblMA1.AutoSize = $true; $lblMA1.Location = New-Object System.Drawing.Point(0, 0)
    $panelMove.Controls.Add($lblMA1)
    $txtMASrc = New-Object System.Windows.Forms.TextBox
    $txtMASrc.Location = New-Object System.Drawing.Point(0, 36)
    $txtMASrc.Width = 460; $txtMASrc.Height = 24; $txtMASrc.BorderStyle = 'FixedSingle'
    $txtMASrc.BackColor = $T.Bg; $txtMASrc.ForeColor = $T.Text
    $panelMove.Controls.Add($txtMASrc)
    $btnMASrc = New-Btn "浏览" 'ghost' 80
    $btnMASrc.Location = New-Object System.Drawing.Point(470, 36)
    $panelMove.Controls.Add($btnMASrc)
    $btnMASrc.Add_Click({ $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = "选择要搬走的源目录"; if ($d.ShowDialog($dlg) -eq 'OK') { $txtMASrc.Text = $d.SelectedPath }; $d.Dispose() })

    $lblMA2 = New-Object System.Windows.Forms.Label
    $lblMA2.Text = "目标父目录（会在其中创建同名子目录）："
    $lblMA2.AutoSize = $true; $lblMA2.Location = New-Object System.Drawing.Point(0, 84)
    $panelMove.Controls.Add($lblMA2)
    $txtMATarget = New-Object System.Windows.Forms.TextBox
    $txtMATarget.Location = New-Object System.Drawing.Point(0, 120)
    $txtMATarget.Width = 460; $txtMATarget.Height = 24; $txtMATarget.BorderStyle = 'FixedSingle'
    $txtMATarget.BackColor = $T.Bg; $txtMATarget.ForeColor = $T.Text
    $panelMove.Controls.Add($txtMATarget)
    $btnMATarget = New-Btn "浏览" 'ghost' 80
    $btnMATarget.Location = New-Object System.Drawing.Point(470, 119)
    $panelMove.Controls.Add($btnMATarget)
    $btnMATarget.Add_Click({ $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = "选择目标父目录"; if ($d.ShowDialog($dlg) -eq 'OK') { $txtMATarget.Text = $d.SelectedPath }; $d.Dispose() })

    # 提示拆成逐行 Label（WinForms 多行 Label 行距固定 ~1.2 倍不可调，挤在一起）
    $tipsMALines = @(
        "· 搬家前请先完全退出对应软件，否则文件被占用会失败",
        "· 原位置会保留目录联接，软件与配置无需任何改动",
        "· 两个盘都必须是 NTFS，目标剩余空间 > 源体积"
    )
    for ($i = 0; $i -lt $tipsMALines.Count; $i++) {
        $l = New-Object System.Windows.Forms.Label
        $l.Text = $tipsMALines[$i]
        $l.AutoSize = $true
        $l.Location = New-Object System.Drawing.Point(0, (168 + $i * 24))
        $l.Font = $fontSmall; $l.ForeColor = $T.TextDim
        $panelMove.Controls.Add($l)
    }

    $dlg.Controls.Add($panelMove)

    # 模式B
    $panelLink = Build-ModeB
    $lblMB1 = New-Object System.Windows.Forms.Label
    $lblMB1.Text = "原路径（软件读取的位置，需为空或不存在）："
    $lblMB1.AutoSize = $true; $lblMB1.Location = New-Object System.Drawing.Point(0, 0)
    $panelLink.Controls.Add($lblMB1)
    $txtLkSrc = New-Object System.Windows.Forms.TextBox
    $txtLkSrc.Location = New-Object System.Drawing.Point(0, 36)
    $txtLkSrc.Width = 460; $txtLkSrc.Height = 24; $txtLkSrc.BorderStyle = 'FixedSingle'
    $txtLkSrc.BackColor = $T.Bg; $txtLkSrc.ForeColor = $T.Text
    $panelLink.Controls.Add($txtLkSrc)
    $btnLkSrc = New-Btn "浏览" 'ghost' 80
    $btnLkSrc.Location = New-Object System.Drawing.Point(470, 36)
    $panelLink.Controls.Add($btnLkSrc)
    $btnLkSrc.Add_Click({ $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = "选择原路径（可能是空目录）"; if ($d.ShowDialog($dlg) -eq 'OK') { $txtLkSrc.Text = $d.SelectedPath }; $d.Dispose() })

    $lblMB2 = New-Object System.Windows.Forms.Label
    $lblMB2.Text = "真实数据目录（你已经手动搬到的位置）："
    $lblMB2.AutoSize = $true; $lblMB2.Location = New-Object System.Drawing.Point(0, 84)
    $panelLink.Controls.Add($lblMB2)
    $txtLkTarget = New-Object System.Windows.Forms.TextBox
    $txtLkTarget.Location = New-Object System.Drawing.Point(0, 120)
    $txtLkTarget.Width = 460; $txtLkTarget.Height = 24; $txtLkTarget.BorderStyle = 'FixedSingle'
    $txtLkTarget.BackColor = $T.Bg; $txtLkTarget.ForeColor = $T.Text
    $panelLink.Controls.Add($txtLkTarget)
    $btnLkTarget = New-Btn "浏览" 'ghost' 80
    $btnLkTarget.Location = New-Object System.Drawing.Point(470, 119)
    $panelLink.Controls.Add($btnLkTarget)
    $btnLkTarget.Add_Click({ $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = "选择真实数据目录"; if ($d.ShowDialog($dlg) -eq 'OK') { $txtLkTarget.Text = $d.SelectedPath }; $d.Dispose() })

    $tipsMB = New-Object System.Windows.Forms.Label
    $tipsMB.Text = "· 适合你已经手动把文件夹搬到其他盘的情况：原位置已空，这里只负责补建立链接"
    $tipsMB.AutoSize = $false; $tipsMB.Size = New-Object System.Drawing.Size(572, 40)
    $tipsMB.Location = New-Object System.Drawing.Point(0, 168)
    $tipsMB.Font = $fontSmall; $tipsMB.ForeColor = $T.TextDim
    $panelLink.Controls.Add($tipsMB)

    $dlg.Controls.Add($panelLink)

    # 还原
    $panelRestore = Build-Restore
    $lblRS1 = New-Object System.Windows.Forms.Label
    $lblRS1.Text = "已搬家的目录（目录联接）："
    $lblRS1.AutoSize = $true; $lblRS1.Location = New-Object System.Drawing.Point(0, 0)
    $panelRestore.Controls.Add($lblRS1)
    $txtRsLink = New-Object System.Windows.Forms.TextBox
    $txtRsLink.Location = New-Object System.Drawing.Point(0, 36)
    $txtRsLink.Width = 460; $txtRsLink.Height = 24; $txtRsLink.BorderStyle = 'FixedSingle'
    $txtRsLink.BackColor = $T.Bg; $txtRsLink.ForeColor = $T.Text
    $panelRestore.Controls.Add($txtRsLink)
    $btnRsLink = New-Btn "浏览" 'ghost' 80
    $btnRsLink.Location = New-Object System.Drawing.Point(470, 36)
    $panelRestore.Controls.Add($btnRsLink)
    $btnRsLink.Add_Click({ $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = "选择已搬家的目录联接"; if ($d.ShowDialog($dlg) -eq 'OK') { $txtRsLink.Text = $d.SelectedPath }; $d.Dispose() })

    $tipsRS = New-Object System.Windows.Forms.Label
    $tipsRS.Text = "· 还原会先删除联接，再把数据搬回原位置；中途失败会自动恢复联接，不会丢数据"
    $tipsRS.AutoSize = $false; $tipsRS.Size = New-Object System.Drawing.Size(572, 40)
    $tipsRS.Location = New-Object System.Drawing.Point(0, 92)
    $tipsRS.Font = $fontSmall; $tipsRS.ForeColor = $T.TextDim
    $panelRestore.Controls.Add($tipsRS)

    $dlg.Controls.Add($panelRestore)

    # --- 底部按钮栏：Dock=Bottom + FlowLayoutPanel 自动右对齐 ---
    # 之前用手算坐标贴底，在高 DPI / 字体变化下底边余量被吃掉，按钮被裁切或压住。
    # 改为停靠布局后，按钮永远完整落在按钮栏内，与对话框尺寸、DPI 完全解耦。
    $foot = New-Object System.Windows.Forms.Panel
    $foot.Dock = 'Bottom'
    $foot.BackColor = $T.Surface
    $flowFoot = New-Object System.Windows.Forms.FlowLayoutPanel
    $flowFoot.Dock = 'Fill'
    $flowFoot.FlowDirection = 'RightToLeft'   # 从右往左排：先加入的显示在最右
    $flowFoot.WrapContents = $false
    $flowFoot.Padding = New-Object System.Windows.Forms.Padding(0, 14, 20, 14)
    $foot.Controls.Add($flowFoot)
    $dlg.Controls.Add($foot)

    $btnClose = New-Btn "取消" 'ghost' 80
    $btnClose.Margin = New-Object System.Windows.Forms.Padding(10, 0, 0, 0)
    $btnClose.Add_Click({ $dlg.Close() })
    $flowFoot.Controls.Add($btnClose)

    $btnDoMove = New-Btn "🚚 开始搬家" 'primary' 148
    $btnDoMove.Margin = New-Object System.Windows.Forms.Padding(10, 0, 0, 0)
    $flowFoot.Controls.Add($btnDoMove)
    $btnDoMove.Add_Click({
        $src = $txtMASrc.Text.Trim(); $dst = $txtMATarget.Text.Trim()
        if (-not $src -or -not $dst) { [void][System.Windows.Forms.MessageBox]::Show("请先填写源目录和目标目录。", "空间搬家", 'OK', 'Warning'); return }
        if ($script:worker) { [void][System.Windows.Forms.MessageBox]::Show("正在执行其他任务，请稍候…", "空间搬家", 'OK', 'Information'); return }
        Start-MoveBatch -Sources @($src) -TargetParent $dst -ToolId 'transfer-dlg' -Label "正在搬移目录"
        $dlg.Close()
    })

    $btnDoLink = New-Btn "🔗 建立链接" 'primary' 148
    $btnDoLink.Margin = New-Object System.Windows.Forms.Padding(10, 0, 0, 0)
    $flowFoot.Controls.Add($btnDoLink)
    $btnDoLink.Add_Click({
        $src = $txtLkSrc.Text.Trim(); $target = $txtLkTarget.Text.Trim()
        if (-not $src -or -not $target) { [void][System.Windows.Forms.MessageBox]::Show("请先填写原路径和真实目录。", "空间搬家", 'OK', 'Warning'); return }
        Invoke-LinkExisting -LinkPath $src -TargetPath $target
        $dlg.Close()
    })

    $btnDoRestore = New-Btn "↩ 还原到原位置" 'danger' 158
    $btnDoRestore.Margin = New-Object System.Windows.Forms.Padding(10, 0, 0, 0)
    $flowFoot.Controls.Add($btnDoRestore)
    $btnDoRestore.Add_Click({
        $link = $txtRsLink.Text.Trim()
        if (-not $link) { [void][System.Windows.Forms.MessageBox]::Show("请先选择要还原的目录联接。", "空间搬家", 'OK', 'Warning'); return }
        Invoke-RestoreDirectory -LinkPath $link -ToolId 'transfer-dlg'
        $dlg.Close()
    })

    # 按钮栏高度由按钮实际高度推导（缩放后仍自带上下 14px 呼吸空间）
    $foot.Height = $btnClose.Height + 28

    # --- 切换标签（同时切换底部按钮可见性） ---
    function Switch-TransferTab($mode) {
        foreach ($c in $dlg.Controls) {
            if ($c.Tag -eq 'mode') {
                $c.BackColor = [System.Drawing.Color]::Empty
                $c.ForeColor = $T.Text
            }
        }
        if ($mode -eq 'move') { $tabMove.BackColor = $T.Accent; $tabMove.ForeColor = [System.Drawing.Color]::White }
        elseif ($mode -eq 'link') { $tabLink.BackColor = $T.Accent; $tabLink.ForeColor = [System.Drawing.Color]::White }
        else { $tabRestore.BackColor = $T.Accent; $tabRestore.ForeColor = [System.Drawing.Color]::White }
        $panelMove.Visible = ($mode -eq 'move')
        $panelLink.Visible = ($mode -eq 'link')
        $panelRestore.Visible = ($mode -eq 'restore')
        $btnDoMove.Visible  = ($mode -eq 'move')
        $btnDoLink.Visible  = ($mode -eq 'link')
        $btnDoRestore.Visible = ($mode -eq 'restore')
    }

    # 按钮初始全部隐藏，Switch 会显示对应那个
    $btnDoMove.Visible = $false
    $btnDoLink.Visible = $false
    $btnDoRestore.Visible = $false

    Switch-TransferTab $InitialMode

    # 自测钩子：AI_CLEANER_SHOT_TRANSFER=<png> 截图本对话框并自动关闭
    if ($env:AI_CLEANER_SHOT_TRANSFER) {
        $dlg.Add_Shown({
            Log-DlgDiag 'transfer' $dlg $foot @($btnClose, $btnDoMove, $btnDoLink, $btnDoRestore)
            try {
                [System.Windows.Forms.Application]::DoEvents()
                Start-Sleep -Milliseconds 300
                $r = New-Object GuiCap+RECT
                [void][GuiCap]::GetWindowRect($dlg.Handle, [ref]$r)
                $w = $r.Right - $r.Left; $hh = $r.Bottom - $r.Top
                $bmp = New-Object System.Drawing.Bitmap($w, $hh)
                $g = [System.Drawing.Graphics]::FromImage($bmp)
                $hdc = $g.GetHdc()
                [void][GuiCap]::PrintWindow($dlg.Handle, $hdc, 2)
                $g.ReleaseHdc($hdc)
                $bmp.Save($env:AI_CLEANER_SHOT_TRANSFER, [System.Drawing.Imaging.ImageFormat]::Png)
                $g.Dispose(); $bmp.Dispose()
                Log "CAPTURED transfer ${w}x${hh}"
            } catch { Log "TRANSFER CAPTURE ERROR: $($_.Exception.Message)" }
            $dlg.Close()
        })
    }

    [void]$dlg.ShowDialog($form)
    $dlg.Dispose()
}

function Show-OperationLog([switch]$Modeless) {
    $logDir = Join-Path $script:AppRoot 'logs'
    $logPath = Join-Path $logDir 'operations.jsonl'
    if (-not (Test-Path -LiteralPath $logPath)) {
        [void][System.Windows.Forms.MessageBox]::Show("还没有操作记录。`n`n扫描与清理都会记录在这里。", "操作记录",
            [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        return
    }
    $lines = @(Get-Content -LiteralPath $logPath -Encoding UTF8 -Tail 300)
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("说明：清理只是把内容移到回收站，可随时从回收站还原；确认不需要时再清空回收站。")
    [void]$sb.AppendLine("日志文件：$logPath")
    [void]$sb.AppendLine("")
    $shown = 0
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        $o = $null
        try { $o = $lines[$i] | ConvertFrom-Json } catch { continue }
        if (-not $o) { continue }
        $actionText = switch ("$($o.action)") {
            'delete' { '删除' }
            'scan'   { '扫描' }
            default  { "$($o.action)" }
        }
        $resText = if ("$($o.result)" -eq 'ok') { '成功' } else { '失败' }
        $sizeText = if ($o.size) { "  $($o.size)" } else { "" }
        $targetText = "$($o.target)"
        if ($targetText.Length -gt 90) { $targetText = $targetText.Substring(0, 87) + "..." }
        [void]$sb.AppendLine(("{0}  [{1}]  {2}{3}  {4}" -f $o.time, $actionText, $resText, $sizeText, $targetText))
        if ($o.detail) { [void]$sb.AppendLine("                           └ $($o.detail)") }
        $shown++
    }
    if ($shown -eq 0) { [void]$sb.AppendLine("（日志为空）") }
    return (Show-InsightDialog -Title "操作记录（最近 $shown 条）" -Body $sb.ToString().TrimEnd() -Path $logDir -Modeless:$Modeless)
}

function Get-NodeSuffix($item) {
    # 树行尾部追加中文解释；有关联信息时优先显示关联（更具体）
    if (-not $item) { return "" }
    $text = ""
    if ($item.PSObject.Properties['relatedTo'] -and $item.relatedTo) { $text = $item.relatedTo }
    elseif ($item.PSObject.Properties['description'] -and $item.description) { $text = $item.description }
    if (-not $text) { return "" }
    return "   —   " + $text
}

function Set-ScanResults([string]$JsonRaw) {
    $items = @()
    if ($JsonRaw -and $JsonRaw.Trim().Length -gt 5) {
        try { $items = @($JsonRaw | ConvertFrom-Json) } catch { $items = @() }
        if ($items.Count -eq 1 -and $items[0] -is [System.Array]) { $items = @($items[0]) }
    }
    Log "加载到 $($items.Count) 条"

    # 同一路径只保留一条（自动发现的语义目录可能与摘要模式重复）
    $seen = @{}
    $uniq = @()
    foreach ($it in $items) {
        $k = "$($it.path)".ToLowerInvariant()
        if ($seen.ContainsKey($k)) { continue }
        $seen[$k] = $true
        $uniq += $it
    }
    $script:allScanItems = $uniq
    Show-TreeNodes $script:allScanItems

    # 写入扫描记录
    if ($uniq.Count -gt 0) {
        $tot = ($uniq | Measure-Object sizeBytes -Sum).Sum
        $tools = @($uniq | ForEach-Object { $_.toolId } | Where-Object { $_ } | Select-Object -Unique) -join ','
        Add-OpLog -Action 'scan' -Target $tools -SizeBytes ([long]$tot) -Result 'ok' -Detail "扫描出 $($uniq.Count) 个条目" -ToolId $tools
    }
}

function Sync-CheckState {
    $script:suppressCheck = $true
    try {
        WalkNodes $treeItems.Nodes { param($n)
            if ($n.Tag -is [PSCustomObject] -and $n.Tag.assessment) {
                if ($n.Tag.assessment -eq 'danger') {
                    $n.Checked = $false
                    $n.StateImageIndex = 2
                } elseif ($n.Checked) {
                    $n.StateImageIndex = 1
                } else {
                    $n.StateImageIndex = 0
                }
            } else {
                $n.StateImageIndex = -1
            }
        }
    } finally { $script:suppressCheck = $false }
    $treeItems.Invalidate()
}

function Show-TreeNodes($items) {
    $script:suppressCheck = $true
    $treeItems.BeginUpdate()
    $treeItems.Nodes.Clear()

    $topLevel = @($items | Where-Object { $_.parentName -eq "" })
    $children = @($items | Where-Object { $_.parentName -ne "" })

    # “只显示有关联”过滤：保留有关联的子项，以及仍有这类子项的容器
    if ($script:onlyRelated) {
        $children = @($children | Where-Object { $_.relatedTo })
        $filteredTops = @()
        foreach ($c in $topLevel) {
            $cp = "$($c.path)".TrimEnd('\')
            $hit = $false
            foreach ($ch in $children) {
                if ("$(Split-Path $ch.path -Parent)".TrimEnd('\') -eq $cp) { $hit = $true; break }
            }
            if ($hit) { $filteredTops += $c }
        }
        $topLevel = $filteredTops
    }

    $groups = @($topLevel | Group-Object toolId | Sort-Object Name)

    foreach ($g in $groups) {
        $toolNode = New-Object System.Windows.Forms.TreeNode
        $displayName = $g.Name
        if ($script:toolNames -and $script:toolNames.ContainsKey($g.Name)) { $displayName = $script:toolNames[$g.Name] }
        $toolNode.Text = "●  $displayName"
        $toolNode.ForeColor = $T.Accent
        $toolNode.NodeFont = $fontBold
        $toolNode.StateImageIndex = -1

        foreach ($container in $g.Group) {
            $cn = New-Object System.Windows.Forms.TreeNode
            $cn.Text = "$($container.purpose)   ·   $($container.sizeHuman)" + (Get-NodeSuffix $container)
            $cn.ForeColor = $T.Text
            $cn.Tag = $container
            $cn.StateImageIndex = 0

            $leafName = Split-Path $container.path -Leaf
            # 按父目录路径精确匹配直属子项（比 parentName 更可靠，语义目录也能正确挂载）
            $containerPath = "$($container.path)".TrimEnd('\')
            $subs = @($children | Where-Object { "$(Split-Path $_.path -Parent)".TrimEnd('\') -eq $containerPath })
            if ($subs.Count -eq 0) { $subs = @($children | Where-Object { $_.parentName -eq $leafName }) }
            foreach ($ci in ($subs | Sort-Object riskSort, sizeBytes -Descending)) {
                $child = New-Object System.Windows.Forms.TreeNode
                $child.Text = "$($ci.name)   ·   $($ci.sizeHuman)" + (Get-NodeSuffix $ci)
                $child.ForeColor = Get-RiskColor $ci.assessment
                $child.Tag = $ci
                if ($ci.assessment -eq 'danger') {
                    $child.Checked = $false
                    $child.StateImageIndex = 2
                } elseif ($ci.assessment -eq 'safe') {
                    $child.Checked = $true
                    $child.StateImageIndex = 1
                } else {
                    $child.StateImageIndex = 0
                }
                [void]$cn.Nodes.Add($child)
            }

            if ($cn.Nodes.Count -gt 0) { [void]$toolNode.Nodes.Add($cn) }
        }

        if ($toolNode.Nodes.Count -gt 0) {
            [void]$treeItems.Nodes.Add($toolNode)
        }
    }
    $treeItems.EndUpdate()
    $script:suppressCheck = $false

    # 扫描完成后自动展开第一个工具及其容器，避免用户以为没有结果
    # 注意：不自动选中节点，否则蓝底蓝字（强调色）看不清
    $script:allExpanded = $false
    $btnExpand.Text = "⬇ 展开全部"
    Sync-CheckState
    if ($treeItems.Nodes.Count -gt 0) {
        if ($script:onlyRelated) {
            WalkNodes $treeItems.Nodes { param($n) if ($n.Nodes.Count -gt 0) { $n.Expand() } }
            $script:allExpanded = $true
            $btnExpand.Text = "⬆ 折叠全部"
        } else {
            $first = $treeItems.Nodes[0]
            $first.Expand()
            foreach ($cn in $first.Nodes) { $cn.Expand() }
        }
        $treeItems.SelectedNode = $null
        $treeItems.TopNode = $treeItems.Nodes[0]
    } else {
        $treeItems.SelectedNode = $null
    }

    Update-Stats $items
    Update-CheckedInfo
    if ($script:onlyRelated -and $treeItems.Nodes.Count -eq 0) {
        $statusLbl.Text = "已开启「只显示有关联」：本次扫描没有关联到项目/任务的条目，可关闭该开关查看全部"
    }
}

function Start-Scan {
    param([string[]]$ToolIds = @())

    if ($script:worker) {
        $statusLbl.Text = "正在处理中，请稍候…"
        return
    }
    $label = if ($ToolIds -and $ToolIds.Count -gt 0) { "正在扫描 $($ToolIds.Count) 个工具" } else { "正在扫描全部 AI 工具" }
    $ctx = @{
        modulePath = $modulePath
        progress   = $script:progress
        toolIds    = $ToolIds
    }
    $ok = Start-BgTask -Label $label -ScriptText $script:scanScript -ArgList @($ctx) -OnDone {
        param($out, $errText)
        $json = ''
        if ($out -and $out.Count -gt 0) { $json = [string]$out[0] }
        if (-not $json -or $json.Trim().Length -lt 5) {
            $statusLbl.Text = "扫描结束但没有结果" + $(if ($errText) { "（$errText）" } else { "" })
            return
        }
        Set-ScanResults $json
        $total = $treeItems.GetNodeCount($true)
        $statusLbl.Text = "扫描完成 · 共 $total 个节点 · 勾选后可点右侧「清理选中」"
    }
    if ($ok) {
        $treeItems.Nodes.Clear()
        $script:allScanItems = @()
        Update-Stats @()
        if ($flowStats.Controls.Count -gt 0) { $flowStats.Controls[0].Text = "● 正在扫描，请稍候…" }
        $statusLbl.Text = $label
    }
}

function Get-CheckedItems {
    $list = [System.Collections.ArrayList]::new()
    WalkNodes $treeItems.Nodes { param($n)
        # 只收集叶子项（parentName 非空）且非危险项；容器目录不允许整体删除
        if ($n.Checked -and $n.Tag -and $n.Tag -is [PSCustomObject] -and $n.Tag.path -and $n.Tag.assessment -and $n.Tag.assessment -ne 'danger' -and $n.Tag.parentName -ne "") {
            [void]$list.Add($n.Tag)
        }
    }
    $seen = @{}
    $final = @()
    foreach ($it in $list) {
        if (-not $seen.ContainsKey($it.path)) { $seen[$it.path] = $true; $final += $it }
    }
    return $final
}

function Start-Clean {
    if ($script:worker) { $statusLbl.Text = "正在处理中，请稍候…"; return }

    $targets = @(Get-CheckedItems)
    if ($targets.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("没有勾选任何项目。`n`n可点「仅选可清理」自动勾选绿色安全项。",
            "提示", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
        return
    }

    $totalSize = ($targets | Measure-Object sizeBytes -Sum).Sum
    $risky = @($targets | Where-Object { $_.assessment -ne 'safe' }).Count
    $msg = "即将把 $($targets.Count) 个项目移入回收站，预计释放 $(Format-Sz $totalSize)"
    if ($risky -gt 0) { $msg += "`n`n其中 $risky 个不是「可安全清理」项，建议先关闭对应 AI 程序。" }
    $msg += "`n`n内容会先进入回收站，误删可从回收站还原。确认开始清理？"

    $dr = [System.Windows.Forms.MessageBox]::Show($msg, "清理确认",
        [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($dr -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    $affected = @($targets | ForEach-Object { $_.toolId } | Where-Object { $_ } | Select-Object -Unique)
    Invoke-CleanBatch -BatchTargets $targets -AffectedTools $affected
}

# 执行一批清理（含失败后占用检测 + 关闭进程重试）
function Invoke-CleanBatch([object[]]$BatchTargets, [string[]]$AffectedTools) {
    $ctx = @{
        targets  = $BatchTargets
        progress = $script:progress
    }

    $ok = Start-BgTask -Label "正在清理" -ScriptText $script:cleanScript -ArgList @($ctx) -OnDone {
        param($out, $errText)
        $res = $null
        if ($out -and $out.Count -gt 0) { $res = $out[0] }

        if (-not $res) {
            [System.Windows.Forms.MessageBox]::Show("清理失败：$errText", "清理结果",
                [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
            $statusLbl.Text = "清理失败"
            return
        }

        # 写入操作记录
        foreach ($it in @($res.items)) {
            if (-not $it) { continue }
            if ($it.ok) {
                Add-OpLog -Action 'delete' -Target "$($it.path)" -SizeBytes ([long]$it.sizeBytes) -Result 'ok' -Detail '已移入回收站' -ToolId "$($it.toolId)"
            } else {
                Add-OpLog -Action 'delete' -Target "$($it.path)" -SizeBytes ([long]$it.sizeBytes) -Result 'fail' -Detail "$($it.error)" -ToolId "$($it.toolId)"
            }
        }

        $statusLbl.Text = "清理结束"
        $icon = [System.Windows.Forms.MessageBoxIcon]::Information
        $rmsg = "清理完成！`n`n成功：$($res.ok) 项`n失败：$($res.fail) 项`n释放空间：$(Format-Sz ([long]$res.freed))`n`n已移入回收站，可从回收站还原。"
        if ([int]$res.skip -gt 0) {
            $rmsg = "清理完成！`n`n成功：$($res.ok) 项`n跳过：$($res.skip) 项（已转移到其他位置的目录，不重复清理）`n失败：$($res.fail) 项`n释放空间：$(Format-Sz ([long]$res.freed))`n`n已移入回收站，可从回收站还原。"
        }

        if ($res.fail -gt 0) {
            $icon = [System.Windows.Forms.MessageBoxIcon]::Warning
            $lines = @($res.msgs | Select-Object -First 8) -join "`n"
            $rmsg += "`n`n失败原因（通常是程序正在运行、文件被占用）：`n$lines"
            $rmsg += "`n`n要检测占用程序，关闭后自动重试失败项吗？"

            $failedItems = @($res.items | Where-Object { -not $_.ok })
            $failedPaths = @($failedItems | ForEach-Object { "$($_.path)" })
            $failedTargets = @($BatchTargets | Where-Object { $p = "$($_.path)"; $failedPaths -contains $p })

            $ans = [System.Windows.Forms.MessageBox]::Show($rmsg, "清理结果",
                [System.Windows.Forms.MessageBoxButtons]::YesNo, $icon)
            if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
                if (Show-LockRetry $failedPaths) {
                    Invoke-CleanBatch -BatchTargets $failedTargets -AffectedTools $AffectedTools
                    return
                }
                # 未检测到占用（如已转移目录等其它原因）→ 显示原始结果
                [System.Windows.Forms.MessageBox]::Show($rmsg.Replace("`n`n要检测占用程序，关闭后自动重试失败项吗？", ""), "清理结果",
                    [System.Windows.Forms.MessageBoxButtons]::OK, $icon) | Out-Null
            }
        } else {
            [System.Windows.Forms.MessageBox]::Show($rmsg, "清理结果",
                [System.Windows.Forms.MessageBoxButtons]::OK, $icon) | Out-Null
        }

        $statusLbl.Text = "清理完成 · 正在刷新受影响工具…"
        if ($AffectedTools -and $AffectedTools.Count -gt 0) {
            Start-Scan -ToolIds $AffectedTools
        } else {
            Start-Scan @()
        }
    }
    if ($ok) { $statusLbl.Text = "正在清理…" }
    return $ok
}

function Populate-ToolList {
    $lstTools.BeginUpdate()
    $lstTools.Nodes.Clear()

    $tools = @(Get-AIToolDatabase)
    Log "拿到 $($tools.Count) 个工具"

    # toolId -> 友好名称（结果树根节点显示用）
    $script:toolNames = @{}
    foreach ($tool in $tools) { $script:toolNames[$tool.id] = $tool.name }

    $cats = @(
        @{ key = 'ai-editor';        label = "AI 代码编辑器" },
        @{ key = 'ai-cli';           label = "AI 命令行" },
        @{ key = 'ai-chat';          label = "AI 聊天" },
        @{ key = 'ai-model-runtime'; label = "本地模型" },
        @{ key = 'ai-custom';        label = "自定义目录" }
    )

    # 默认只显示已安装的工具，「显示未安装」开关打开后才显示全部
    if (-not $script:showUninstalled) { $tools = @($tools | Where-Object { $_.installed }) }

    # 计算每个已安装工具的整体目录转移方案（决定行内显示「转移」还是「无法转移」）
    $script:toolPlans = @{}
    foreach ($tool in @($tools | Where-Object { $_.installed })) {
        try { $script:toolPlans[$tool.id] = Get-AIToolTransferPlan -ToolId $tool.id } catch { }
    }

    foreach ($cat in $cats) {
        $catNode = New-Object System.Windows.Forms.TreeNode
        $catNode.Text = $cat.label
        $catNode.NodeFont = $fontBold
        $catNode.ForeColor = $T.TextDim

        foreach ($tool in @($tools | Where-Object { $_.category -eq $cat.key })) {
            $tn = New-Object System.Windows.Forms.TreeNode
            $tn.Tag = @{ toolId = $tool.id; installed = $tool.installed; custom = [bool]$tool.custom }
            $tn.Text = if ($tool.custom) { "$($tool.name) ＊" } else { $tool.name }
            $tn.ForeColor = if ($tool.installed) { $T.Text } else { $T.TextDim }
            if ($tool.installed) {
                $pl = $script:toolPlans[$tool.id]
                if ($pl -and $pl.movable) {
                    $tn.ToolTipText = "可转移的数据目录：`n" + (($pl.roots | ForEach-Object { "  " + $_.path }) -join "`n")
                } elseif ($pl) {
                    $tn.ToolTipText = "无法转移：$($pl.reason)"
                }
            }
            [void]$catNode.Nodes.Add($tn)
        }

        if ($catNode.Nodes.Count -gt 0) {
            [void]$lstTools.Nodes.Add($catNode)
            $catNode.Expand()
        }
    }
    $lstTools.EndUpdate()

    $installed = @($tools | Where-Object { $_.installed }).Count
    $lblLeftCount.Text = "$installed 个已安装 · 共 $($tools.Count) 个"
    if ($script:showUninstalled) {
        $statusLbl.Text = "已检测到 $installed 个已安装 AI 工具（含未安装显示）· 点工具行「扫描」可单独扫描"
    } else {
        $statusLbl.Text = "已检测到 $installed 个 AI 工具 · 点工具行「扫描」可单独扫描，「＋添加目录」可扫描任意文件夹"
    }
}

# ============ 自定义目录 ============
function Get-CustomToolsPath {
    return (Join-Path $script:AppRoot "Data\custom-tools.json")
}

function Add-CustomTool([string]$Name, [string]$DirPath) {
    $file = Get-CustomToolsPath
    $tools = @()
    if (Test-Path -LiteralPath $file) {
        try {
            $obj = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($obj.tools) { $tools = @($obj.tools) }
        } catch { }
    }
    # 去重：同一路径只保留一个
    $norm = $DirPath.TrimEnd('\').ToLowerInvariant()
    $tools = @($tools | Where-Object {
        $p = "$($_.paths[0].resolve)".TrimEnd('\')
        $p.ToLowerInvariant() -ne $norm
    })
    $entry = [PSCustomObject]@{
        id             = "custom-$([DateTimeOffset]::Now.ToUnixTimeSeconds())"
        name           = $Name
        category       = 'ai-custom'
        platforms      = @('windows')
        custom         = $true
        installChecks  = @(@{ type = 'directory'; path = $DirPath })
        paths          = @(@{
            name   = $Name
            type   = 'directory'
            resolve = $DirPath
            risk   = 'warning'
            note   = '自定义目录 - 清理前请自行确认内容'
        })
    }
    $out = @{ version = '1.0.0'; tools = @($tools) + @($entry) }
    $json = $out | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($file, $json, (New-Object System.Text.UTF8Encoding($true)))
    Populate-ToolList
    return $entry.id
}

function Remove-CustomTool([string]$ToolId) {
    $file = Get-CustomToolsPath
    if (-not (Test-Path -LiteralPath $file)) { return }
    try {
        $obj = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
        $remain = @($obj.tools | Where-Object { $_.id -ne $ToolId })
        $json = @{ version = '1.0.0'; tools = $remain } | ConvertTo-Json -Depth 10
        [System.IO.File]::WriteAllText($file, $json, (New-Object System.Text.UTF8Encoding($true)))
    } catch { }
    Populate-ToolList
}

function Add-CustomToolDialog {
    if ($script:worker) { $statusLbl.Text = "正在处理中，请稍候…"; return }
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "添加自定义目录"
    $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
    $dlg.ClientSize = New-Object System.Drawing.Size(440, 176)
    $dlg.BackColor = $T.Surface
    $dlg.Font = $fontBase
    $dlg.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
    $dlg.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi

    $lblN = New-Object System.Windows.Forms.Label
    $lblN.Text = "显示名称："
    $lblN.Location = New-Object System.Drawing.Point(16, 18)
    $lblN.AutoSize = $true
    $lblN.ForeColor = $T.Text
    $dlg.Controls.Add($lblN)

    $txtN = New-Object System.Windows.Forms.TextBox
    $txtN.Location = New-Object System.Drawing.Point(96, 14)
    $txtN.Size = New-Object System.Drawing.Size(324, 24)
    $dlg.Controls.Add($txtN)

    $lblP = New-Object System.Windows.Forms.Label
    $lblP.Text = "目录路径："
    $lblP.Location = New-Object System.Drawing.Point(16, 54)
    $lblP.AutoSize = $true
    $lblP.ForeColor = $T.Text
    $dlg.Controls.Add($lblP)

    $txtP = New-Object System.Windows.Forms.TextBox
    $txtP.Location = New-Object System.Drawing.Point(96, 50)
    $txtP.Size = New-Object System.Drawing.Size(250, 24)
    $dlg.Controls.Add($txtP)

    $btnBrowse = New-Btn "浏览…" 'ghost' 66
    $btnBrowse.Location = New-Object System.Drawing.Point(354, 49)
    $btnBrowse.Height = 26
    $btnBrowse.Font = $fontSmall
    $btnBrowse.Add_Click({
        $fb = New-Object System.Windows.Forms.FolderBrowserDialog
        $fb.Description = "选择要纳入管理的目录"
        if ($fb.ShowDialog($dlg) -eq [System.Windows.Forms.DialogResult]::OK) { $txtP.Text = $fb.SelectedPath }
    })
    $dlg.Controls.Add($btnBrowse)

    $lblTip = New-Object System.Windows.Forms.Label
    $lblTip.Text = "提示：会递归统计体积、评估可清理性，支持 %USERPROFILE% 等变量；右键可移除。"
    $lblTip.Location = New-Object System.Drawing.Point(16, 88)
    $lblTip.Size = New-Object System.Drawing.Size(408, 34)
    $lblTip.ForeColor = $T.TextDim
    $lblTip.Font = $fontSmall
    $dlg.Controls.Add($lblTip)

    $btnOk = New-Btn "➕ 添加并扫描" 'primary' 128
    $btnOk.Location = New-Object System.Drawing.Point(222, 130)
    $dlg.Controls.Add($btnOk)

    $btnCancel = New-Btn "取消" 'ghost' 76
    $btnCancel.Location = New-Object System.Drawing.Point(344, 130)
    $dlg.CancelButton = $btnCancel
    $dlg.Controls.Add($btnCancel)

    $btnOk.Add_Click({
        $name = $txtN.Text.Trim()
        $path = $txtP.Text.Trim()
        if (-not $name) { $name = Split-Path $path -Leaf }
        if (-not $path -or -not (Test-Path -LiteralPath $path -PathType Container)) {
            [void][System.Windows.Forms.MessageBox]::Show("目录不存在，请检查路径。", "提示",
                [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
            return
        }
        $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK
    })
    $btnCancel.Add_Click({ $dlg.DialogResult = [System.Windows.Forms.DialogResult]::Cancel })

    if ($dlg.ShowDialog($form) -ne [System.Windows.Forms.DialogResult]::OK) { $dlg.Dispose(); return }
    $name = $txtN.Text.Trim(); if (-not $name) { $name = Split-Path $txtP.Text.Trim() -Leaf }
    $path = $txtP.Text.Trim()
    $dlg.Dispose()
    $newId = Add-CustomTool -Name $name -DirPath $path
    # 自动扫描新目录
    if ($newId) { Start-Scan @($newId) }
}

# ============ 6. 事件 ============
$treeItems.Add_AfterSelect({
    $n = $treeItems.SelectedNode
    # 自绘模式下强制整树重绘，避免选中行残留旧背景
    $treeItems.Invalidate()
    if ($n -and $n.Tag -is [PSCustomObject] -and $n.Tag.path -and $n.Tag.assessment) {
        Show-Detail $n.Tag
        $btnInspect.Enabled = $true
    } else {
        Show-Detail $null
        $btnInspect.Enabled = $false
    }
    Update-MoveButton
})

# 右键菜单 + 双击 = 深度分析
$treeItems.Add_NodeMouseClick({
    param($s, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Right) { $treeItems.SelectedNode = $e.Node }
})
$treeItems.Add_NodeMouseDoubleClick({
    param($s, $e)
    if ($e.Node -and $e.Node.Tag -and $e.Node.Tag.path) { Invoke-Inspect }
})

$ctxMenu = New-Object System.Windows.Forms.ContextMenuStrip
$ctxMenu.BackColor = $T.Surface2
$ctxMenu.ForeColor = $T.Text
$ctxMenu.Font = $fontBase
$miInspect = New-Object System.Windows.Forms.ToolStripMenuItem("深度分析 / 预览")
$miInspect.Add_Click({ Invoke-Inspect })
[void]$ctxMenu.Items.Add($miInspect)
$miOpenDir = New-Object System.Windows.Forms.ToolStripMenuItem("打开所在文件夹")
$miOpenDir.Add_Click({
    $n = $treeItems.SelectedNode
    if ($n -and $n.Tag -and $n.Tag.path) {
        $p = "$($n.Tag.path)"
        if (Test-Path -LiteralPath $p -PathType Container) { Start-Process explorer.exe "`"$p`"" }
        else { Start-Process explorer.exe "/select,`"$p`"" }
    }
})
[void]$ctxMenu.Items.Add($miOpenDir)
$miMove = New-Object System.Windows.Forms.ToolStripMenuItem("转移此目录到…")
$miMove.Add_Click({ Invoke-MoveDirectory })
[void]$ctxMenu.Items.Add($miMove)
$miLink = New-Object System.Windows.Forms.ToolStripMenuItem("只建立链接（数据已手动搬走）…")
$miLink.Add_Click({ Invoke-LinkExisting })
[void]$ctxMenu.Items.Add($miLink)
$treeItems.ContextMenuStrip = $ctxMenu
Set-MenuTheme
# 自绘复选框：点击左侧状态图区域切换勾选
function Toggle-NodeCheck($node) {
    if (-not $node -or -not ($node.Tag -is [PSCustomObject]) -or -not $node.Tag.assessment) { return }
    if ($node.Tag.assessment -eq 'danger') { return }
    $newState = -not [bool]$node.Checked
    $script:suppressCheck = $true
    try {
        $node.Checked = $newState
        if ($node.Nodes.Count -gt 0) {
            WalkNodes $node.Nodes { param($n)
                if ($n.Tag -is [PSCustomObject] -and $n.Tag.assessment -ne 'danger' -and $n.Tag.parentName -ne "") {
                    $n.Checked = $newState
                }
            }
        }
    } finally { $script:suppressCheck = $false }
    Sync-CheckState
    Update-CheckedInfo
}

$treeItems.Add_MouseDown({
    param($s, $e)
    if ($e.Button -ne [System.Windows.Forms.MouseButtons]::Left) { return }
    $hit = $treeItems.HitTest($e.X, $e.Y)
    if (-not $hit.Node) { return }
    $nb = $hit.Node.Bounds
    if ($nb.Height -le 0) { return }
    # 与自绘坐标保持一致：baseLeft = 8 + level*19
    $baseLeft = 8 + ($hit.Node.Level * 19)
    # 折叠三角区域
    if ($hit.Node.Nodes.Count -gt 0) {
        $triRect = New-Object System.Drawing.Rectangle(($baseLeft - 2), $nb.Top, 14, $nb.Height)
        if ($triRect.Contains($e.X, $e.Y)) {
            if ($hit.Node.IsExpanded) { $hit.Node.Collapse() } else { $hit.Node.Expand() }
            return
        }
    }
    # 复选框区域（18px）
    $boxX = $baseLeft + 13
    $boxRect = New-Object System.Drawing.Rectangle(($boxX - 1), $nb.Top, 20, $nb.Height)
    if ($boxRect.Contains($e.X, $e.Y)) {
        Toggle-NodeCheck $hit.Node
        return
    }
})

# 键盘空格切换勾选
$treeItems.Add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Space) {
        Toggle-NodeCheck $treeItems.SelectedNode
        $e.Handled = $true
        $e.SuppressKeyPress = $true
    }
})

$form.Add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::F5) { Start-Scan @() }
})

# ============ 7. 启动 ============
Log "Step 1: Populate-ToolList"
Populate-ToolList
Update-Stats @()
Show-Detail $null

# ============ 设置 / 关于 / 检测更新 ============
# 主备双源：自建服务器优先，Gitee raw 回退（与桌面版 update.rs / tool_db.rs 同构）
$script:UpdateUrls = @(
    'https://update.spacekeeper.cn/update/version.json',
    'https://gitee.com/hejsky/ai-space-keeper/raw/master/app/version.json'
)
$script:HomePage = 'https://gitee.com/hejsky/ai-space-keeper'
$script:updateScript = @'
param($ctx)
$lastErr = $null
foreach ($u in @($ctx.urls)) {
    try { return Invoke-RestMethod -Uri $u -TimeoutSec 8 } catch { $lastErr = $_ }
}
return "ERROR:$($lastErr.Exception.Message)"
'@

# 工具库远程更新：远端源与版本更新同模式（主备双源，仓库即 CDN）
$script:ToolDbUrls = @(
    'https://update.spacekeeper.cn/update/tools.json',
    'https://gitee.com/hejsky/ai-space-keeper/raw/master/app/Data/tools.json'
)
# 后台检查脚本：拉取远端 → 校验 → 与内置库按 id 对比，输出差异对象
$script:toolDbScript = @'
param($ctx)
$checkedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
$raw = $null; $lastErr = $null
foreach ($u in @($ctx.urls)) {
    try {
        $resp = Invoke-WebRequest -Uri $u -UseBasicParsing -TimeoutSec 8 -Headers @{ 'User-Agent' = 'AI-SpaceKeeper/2.2' }
        $raw = [string]$resp.Content
        break
    } catch { $lastErr = $_ }
}
if (-not $raw) {
    return [pscustomobject]@{ Status = 'error'; Added = @(); Removed = @(); Changed = @(); RemoteTotal = 0; CheckedAt = $checkedAt; Message = "网络不可用，无法检查工具库更新：$($lastErr.Exception.Message)" }
}
$raw = $raw.TrimStart([char]0xFEFF).Trim()
try { $remoteDoc = $raw | ConvertFrom-Json } catch {
    return [pscustomobject]@{ Status = 'error'; Added = @(); Removed = @(); Changed = @(); RemoteTotal = 0; CheckedAt = $checkedAt; Message = "远端工具库格式异常，已放弃本次更新" }
}
$rTools = @($remoteDoc.tools)
if ($rTools.Count -eq 0 -or $rTools.Count -gt 100) {
    return [pscustomobject]@{ Status = 'error'; Added = @(); Removed = @(); Changed = @(); RemoteTotal = 0; CheckedAt = $checkedAt; Message = "远端工具库内容异常（工具数量 $($rTools.Count)）" }
}
foreach ($t in $rTools) {
    if (-not $t.id -or -not $t.name) {
        return [pscustomobject]@{ Status = 'error'; Added = @(); Removed = @(); Changed = @(); RemoteTotal = 0; CheckedAt = $checkedAt; Message = "远端工具库存在缺少 id 或名称的工具定义" }
    }
}
$bTools = @()
try {
    $bDoc = (Get-Content -LiteralPath $ctx.builtinPath -Raw -Encoding UTF8) | ConvertFrom-Json
    $bTools = @($bDoc.tools)
} catch { }
$added = @(); $removed = @(); $changed = @()
foreach ($rt in $rTools) {
    $b = $bTools | Where-Object { $_.id -eq $rt.id } | Select-Object -First 1
    if (-not $b) { $added += ("{0}（{1}）" -f $rt.name, $rt.id); continue }
    # 序列化字符串对比：字段顺序不同可能产生无害的「变更」误报，用户确认后应用即可
    $bj = ($b | ConvertTo-Json -Depth 12 -Compress)
    $rj = ($rt | ConvertTo-Json -Depth 12 -Compress)
    if ($bj -ne $rj) { $changed += ("{0}（{1}）" -f $rt.name, $rt.id) }
}
foreach ($b in $bTools) {
    if (-not ($rTools | Where-Object { $_.id -eq $b.id })) { $removed += ("{0}（{1}）" -f $b.name, $b.id) }
}
if (-not $added -and -not $removed -and -not $changed) {
    return [pscustomobject]@{ Status = 'upToDate'; Added = @(); Removed = @(); Changed = @(); RemoteTotal = $rTools.Count; CheckedAt = $checkedAt; Message = $null }
}
return [pscustomobject]@{ Status = 'available'; Added = $added; Removed = $removed; Changed = $changed; RemoteTotal = $rTools.Count; CheckedAt = $checkedAt; Message = $null }
'@
# 后台应用脚本：重新拉取并校验后写入覆盖层（apply 与 check 之间远端可能变化，落盘前必须再次校验）
$script:toolDbApplyScript = @'
param($ctx)
$raw = $null; $lastErr = $null
foreach ($u in @($ctx.urls)) {
    try {
        $resp = Invoke-WebRequest -Uri $u -UseBasicParsing -TimeoutSec 8 -Headers @{ 'User-Agent' = 'AI-SpaceKeeper/2.2' }
        $raw = [string]$resp.Content
        break
    } catch { $lastErr = $_ }
}
if (-not $raw) { return "ERROR:下载工具库失败：$($lastErr.Exception.Message)" }
$raw = $raw.TrimStart([char]0xFEFF).Trim()
try { $doc = $raw | ConvertFrom-Json } catch { return "ERROR:远端工具库格式异常，已放弃写入" }
$t = @($doc.tools)
if ($t.Count -eq 0 -or $t.Count -gt 100) { return "ERROR:远端工具库内容异常（工具数量 $($t.Count)）" }
foreach ($tool in $t) { if (-not $tool.id -or -not $tool.name) { return "ERROR:远端工具库存在缺少 id 或名称的工具定义" } }
[System.IO.File]::WriteAllText($ctx.destPath, $raw, (New-Object System.Text.UTF8Encoding($false)))
return "OK:$($t.Count)"
'@

function Show-AboutDialog {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "关于我们"
    $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
    $dlg.ClientSize = New-Object System.Drawing.Size(480, 360)
    $dlg.BackColor = $T.Surface
    $dlg.Font = $fontBase
    $dlg.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
    $dlg.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
    try { $icoFile = Join-Path $script:AppRoot "AI-SpaceKeeper.ico"; if (Test-Path -LiteralPath $icoFile) { $dlg.Icon = New-Object System.Drawing.Icon($icoFile) } } catch { }

    $logo = New-Object System.Windows.Forms.PictureBox
    $logo.Location = New-Object System.Drawing.Point(24, 24)
    $logo.Size = New-Object System.Drawing.Size(48, 48)
    # 关键：必须 Zoom 等比缩放——PictureBox 默认 Normal 模式会按左上角原样裁切，
    # 512px 图在 48px 框里只露出深蓝背景一角，中央的芯片图案全部被裁掉
    $logo.SizeMode = 'Zoom'
    # 品牌图加载：优先 512x512 高清 PNG（Image.FromFile 对 PNG 解码完整、清晰）
    # 退回 Icon(path,48,48)——ico 小帧量化质量差，直接 FromFile ico 只取 16px 首帧会糊成一角
    try {
        $pngPath = Join-Path $script:AppRoot "AI-SpaceKeeper.png"
        if (Test-Path -LiteralPath $pngPath) {
            $logo.Image = [System.Drawing.Image]::FromFile($pngPath)
        } else {
            $logo.Image = (New-Object System.Drawing.Icon((Join-Path $script:AppRoot "AI-SpaceKeeper.ico"), 48, 48)).ToBitmap()
        }
    } catch { }
    $dlg.Controls.Add($logo)

    $lblName = New-Object System.Windows.Forms.Label
    $lblName.Text = "AI SpaceKeeper · AI 空间管家"
    $lblName.Font = $fontTitle
    $lblName.AutoSize = $true
    $lblName.ForeColor = $T.Text
    $lblName.Location = New-Object System.Drawing.Point(88, 30)
    $dlg.Controls.Add($lblName)

    $lblVer = New-Object System.Windows.Forms.Label
    $lblVer.Text = "版本 v$script:AppVersion（绿色免安装版）"
    $lblVer.ForeColor = $T.TextDim
    $lblVer.AutoSize = $true
    $lblVer.Location = New-Object System.Drawing.Point(90, 62)
    $dlg.Controls.Add($lblVer)

    # 描述拆成三行独立 Label——WinForms Label 行距固定约 1.2 倍不可调，多行文本太密；
    # 逐行定位可把行间距放宽到 28px（14px 字行高约 19px，间隙 9px）
    $descLines = @(
        "面向多平台的 AI 应用数据空间管家：看得懂、清得安全、挪得放心。",
        "智能识别 18+ 款 AI 工具的数据目录，中文解释用途、关联项目与会话，",
        "支持风险分级、回收站可还原、目录转移（目录联接）与占用检测重试。"
    )
    for ($i = 0; $i -lt $descLines.Count; $i++) {
        $l = New-Object System.Windows.Forms.Label
        $l.Text = $descLines[$i]
        $l.ForeColor = $T.Text
        $l.AutoSize = $true
        $l.Location = New-Object System.Drawing.Point(24, (100 + $i * 28))
        $dlg.Controls.Add($l)
    }

    $lnk = New-Object System.Windows.Forms.LinkLabel
    $lnk.Text = $script:HomePage
    $lnk.LinkColor = $T.Accent
    $lnk.AutoSize = $true
    $lnk.Location = New-Object System.Drawing.Point(24, 190)
    $lnk.Add_Click({ Start-Process $script:HomePage })
    $dlg.Controls.Add($lnk)

    # 信息块同样逐行放宽（12px 字行高约 16px，间隔 22px）
    $infoLines = @(
        "作者：何必再健　邮箱：hejmail@qq.com　QQ：250744110",
        "技术栈：PowerShell 5.1 + WinForms + C# 启动器（绿色单目录，无后台服务）",
        "数据仅在本机处理，不上传任何文件；清理默认进回收站，误删可还原。"
    )
    for ($i = 0; $i -lt $infoLines.Count; $i++) {
        $l = New-Object System.Windows.Forms.Label
        $l.Text = $infoLines[$i]
        $l.ForeColor = $T.TextDim
        $l.Font = $fontSmall
        $l.AutoSize = $true
        $l.Location = New-Object System.Drawing.Point(24, (218 + $i * 22))
        $dlg.Controls.Add($l)
    }

    # --- 底部按钮栏：Dock=Bottom + FlowLayoutPanel（与空间搬家一致，杜绝贴边裁切） ---
    # 旧实现把「关闭」放在 Y=296、高 34，底边正好等于客户区高度 → 余量为 0，任何缩放下都贴边
    $foot = New-Object System.Windows.Forms.Panel
    $foot.Dock = 'Bottom'
    $foot.BackColor = $T.Surface
    $flowFoot = New-Object System.Windows.Forms.FlowLayoutPanel
    $flowFoot.Dock = 'Fill'
    $flowFoot.FlowDirection = 'RightToLeft'
    $flowFoot.WrapContents = $false
    $flowFoot.Padding = New-Object System.Windows.Forms.Padding(0, 14, 24, 14)
    $foot.Controls.Add($flowFoot)
    $dlg.Controls.Add($foot)

    $btnOk = New-Btn "关闭" 'ghost' 88
    $btnOk.Margin = New-Object System.Windows.Forms.Padding(0)
    $flowFoot.Controls.Add($btnOk)
    $dlg.CancelButton = $btnOk
    $btnOk.Add_Click({ $dlg.Close() })
    $foot.Height = $btnOk.Height + 28

    $dlg.Add_Shown({
        Log-DlgDiag 'about' $dlg $foot @($btnOk)
        $dlg.Activate()

        # 自测钩子：AI_CLEANER_SHOT_ABOUT=<png> 截图本对话框并自动关闭
        if ($env:AI_CLEANER_SHOT_ABOUT) {
            try {
                [System.Windows.Forms.Application]::DoEvents()
                Start-Sleep -Milliseconds 300
                $r = New-Object GuiCap+RECT
                [void][GuiCap]::GetWindowRect($dlg.Handle, [ref]$r)
                $w = $r.Right - $r.Left; $hh = $r.Bottom - $r.Top
                $bmp = New-Object System.Drawing.Bitmap($w, $hh)
                $g = [System.Drawing.Graphics]::FromImage($bmp)
                $hdc = $g.GetHdc()
                [void][GuiCap]::PrintWindow($dlg.Handle, $hdc, 2)
                $g.ReleaseHdc($hdc)
                $bmp.Save($env:AI_CLEANER_SHOT_ABOUT, [System.Drawing.Imaging.ImageFormat]::Png)
                $g.Dispose(); $bmp.Dispose()
                Log "CAPTURED about ${w}x${hh}"
            } catch { Log "ABOUT CAPTURE ERROR: $($_.Exception.Message)" }
            $dlg.Close()
        }
    })
    [void]$dlg.ShowDialog($form)
    $dlg.Dispose()
}

function Invoke-UpdateCheck([switch]$Silent) {
    if ($script:worker) { if (-not $Silent) { $statusLbl.Text = "正在处理中，请稍候…" }; return }
    # 关键：OnDone 是异步回调，PowerShell 脚本块【不会】捕获函数局部变量——
    # 回调里 $Silent 恒为空，"-not $Silent" 恒为 True，启动时的静默检测就会误弹窗。
    # 因此这里用脚本作用域传递静默标记（同一时刻只有一个后台任务，不存在覆盖问题）
    $script:updateCheckSilent = [bool]$Silent
    $ctx = @{ urls = $script:UpdateUrls; progress = $script:progress }
    $ok = Start-BgTask -Label "正在检测更新" -ScriptText $script:updateScript -ArgList @($ctx) -OnDone {
        param($out, $errText)
        $silentCheck = [bool]$script:updateCheckSilent
        $raw = if ($out -and $out.Count -gt 0) { $out[0] } else { $null }
        Log "update check done silent=$silentCheck raw=$raw"
        $script:Settings.lastUpdateCheck = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        Save-AppSettings

        if ("$raw" -like 'ERROR:*') {
            $msg = "检查更新失败：$(("$raw" -replace '^ERROR:', ''))`n请确认网络连接后重试。"
            if ($silentCheck) { $statusLbl.Text = "检查更新失败（网络不可用）" }
            else { [void][System.Windows.Forms.MessageBox]::Show($msg, "检测更新", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) }
            return
        }
        $remote = $null
        try { $remote = [version]"$($raw.version)" } catch { }
        $local = $null
        try { $local = [version]$script:AppVersion } catch { }
        if ($remote -and $local -and $remote -gt $local) {
            $notes = "$($raw.notes)".Trim()
            $msg = "发现新版本 v$remote（当前 v$script:AppVersion）"
            if ($notes) { $msg += "`n`n更新内容：`n$notes" }
            $msg += "`n`n要打开下载页面吗？"
            $ans = [System.Windows.Forms.MessageBox]::Show($msg, "发现新版本",
                [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Information)
            if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
                $u = "$($raw.url)"; if (-not $u) { $u = $script:HomePage }
                try { Start-Process $u } catch { }
            }
            $statusLbl.Text = "发现新版本 v$remote"
        } else {
            $statusLbl.Text = "已是最新版本 v$script:AppVersion"
            # 手动点「检测更新」必须给明确反馈，否则用户会以为按钮没反应；
            # 启动时的静默检测（-Silent）只在状态栏提示，不弹窗打扰
            if (-not $silentCheck) {
                [void][System.Windows.Forms.MessageBox]::Show(
                    "当前已是最新版本 v$script:AppVersion，无需更新。",
                    "检测更新",
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Information)
            }
        }
    }
    if ($ok -and -not $Silent) { $statusLbl.Text = "正在检测更新…" }
}

# ============ 工具库远程更新（与 Invoke-UpdateCheck 同模式） ============
function Invoke-ToolDbCheck([switch]$Silent) {
    if ($script:worker) { if (-not $Silent) { $statusLbl.Text = "正在处理中，请稍候…" }; return }
    # OnDone 是异步回调，PowerShell 脚本块不捕获函数局部变量——静默标记走脚本作用域（同 Invoke-UpdateCheck）
    $script:toolDbSilent = [bool]$Silent
    $ctx = @{
        urls        = $script:ToolDbUrls
        builtinPath = Join-Path $script:AppRoot 'Data\tools.json'
        progress    = $script:progress
    }
    $ok = Start-BgTask -Label "正在检查工具库更新" -ScriptText $script:toolDbScript -ArgList @($ctx) -OnDone {
        param($out, $errText)
        $silentCheck = [bool]$script:toolDbSilent
        $d = if ($out -and $out.Count -gt 0) { $out[0] } else { $null }
        Log "toolDb check done silent=$silentCheck status=$($d.Status)"
        $script:Settings.lastToolDbCheck = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        Save-AppSettings
        if (-not $d -or "$($d.Status)" -eq 'error') {
            $msg = if ($d -and $d.Message) { "$($d.Message)" } else { "检查工具库更新失败，请稍后重试。" }
            if ($silentCheck) { $statusLbl.Text = "工具库检查失败（网络不可用）" }
            else { [void][System.Windows.Forms.MessageBox]::Show($msg, "检查工具库更新", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) }
            return
        }
        if ("$($d.Status)" -eq 'upToDate') {
            $txt = "工具库已是最新（共 $($d.RemoteTotal) 款工具）"
            $statusLbl.Text = $txt
            # 手动检查必须给明确反馈；启动静默检查只在状态栏提示
            if (-not $silentCheck) {
                [void][System.Windows.Forms.MessageBox]::Show($txt, "检查工具库更新",
                    [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            }
            return
        }
        # available：列明细并请求确认（Yes 才应用）
        $lines = @()
        foreach ($s in @($d.Added)) { if ($s) { $lines += "新增：$s" } }
        foreach ($s in @($d.Changed)) { if ($s) { $lines += "更新：$s" } }
        foreach ($s in @($d.Removed)) { if ($s) { $lines += "移除：$s" } }
        $detail = if ($lines.Count) { ($lines -join "`r`n") } else { "无明细" }
        $msg = "远端工具库共 $($d.RemoteTotal) 款工具，与当前版本存在差异：`r`n`r`n$detail`r`n`r`n应用后工具列表立即生效。是否应用更新？"
        $ans = [System.Windows.Forms.MessageBox]::Show($msg, "发现工具库更新",
            [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Information)
        if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) { Invoke-ToolDbApply }
    }
    if ($ok -and -not $Silent) { $statusLbl.Text = "正在检查工具库更新…" }
}

function Invoke-ToolDbApply {
    if ($script:worker) { return }
    $ctx = @{
        urls     = $script:ToolDbUrls
        destPath = Join-Path $script:AppRoot 'Data\remote-tools.json'
        progress = $script:progress
    }
    $ok = Start-BgTask -Label "正在应用工具库更新" -ScriptText $script:toolDbApplyScript -ArgList @($ctx) -OnDone {
        param($out, $errText)
        $raw = if ($out -and $out.Count -gt 0) { "$($out[0])" } else { "" }
        if ($raw -like 'ERROR:*') {
            [void][System.Windows.Forms.MessageBox]::Show("$($raw -replace '^ERROR:', '')", "应用工具库更新",
                [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
            return
        }
        $total = ($raw -replace '^OK:', '')
        $statusLbl.Text = "工具库已更新（共 $total 款），列表已刷新"
        Log "toolDb applied total=$total"
        # 重新加载工具库（内置 → remote-tools.json 覆盖 → custom-tools.json）并刷新左侧列表
        Populate-ToolList
    }
}

function Apply-Theme([string]$ThemeId) {
    $def = $script:ThemeDefs[$ThemeId]
    if (-not $def) { return $false }
    $oldPal = $T   # 当前调色板（旧）
    $newPal = New-Palette $def

    # 旧色 → 新色 映射表（按 ARGB），用于非按钮控件的颜色重映射
    $map = @{}
    foreach ($k in $oldPal.Keys) {
        $ov = $oldPal[$k]; $nv = $newPal[$k]
        if ($nv -and $ov.ToArgb() -ne $nv.ToArgb()) { $map[$ov.ToArgb()] = $nv }
    }

    # 先更新 $T（调色板），按钮按 kind 强制设置时需要读到新值
    foreach ($k in $newPal.Keys) { $T[$k] = $newPal[$k] }
    $script:ActiveTheme = $ThemeId
    $script:DarkTitleValue = if ($def.DarkTitle) { [int]$def.DarkTitle } else { 1 }

    # 递归刷控件：按钮按 Tag.kind 强制重设（最可靠），非按钮按 map 映射
    function Remap-Control([System.Windows.Forms.Control]$c) {
        if ($c -is [System.Windows.Forms.Button] -and $c.Tag -is [string] -and $c.Tag) {
            $kind = $c.Tag
            $fa = $c.FlatAppearance
            switch ($kind) {
                'primary' {
                    $c.BackColor = $T.AccentBg
                    $c.ForeColor = [System.Drawing.Color]::White
                    $fa.BorderSize = 0; $fa.BorderColor = $T.Accent
                    $fa.MouseOverBackColor = $T.Hover1; $fa.MouseDownBackColor = $T.Hover2
                }
                'danger' {
                    $c.BackColor = $T.DangerBg
                    $c.ForeColor = [System.Drawing.Color]::White
                    $fa.BorderSize = 0; $fa.BorderColor = $T.Danger
                    $fa.MouseOverBackColor = $T.HoverD1; $fa.MouseDownBackColor = $T.HoverD2
                }
                default {   # ghost
                    $c.BackColor = $T.Surface2
                    $c.ForeColor = $T.Text
                    $fa.BorderSize = 1; $fa.BorderColor = $T.Border
                    $fa.MouseOverBackColor = $T.HoverG1; $fa.MouseDownBackColor = $T.HoverG2
                }
            }
            Log "Remap btn [$kind] '$($c.Text)' Back=$($c.BackColor.R),$($c.BackColor.G),$($c.BackColor.B) Fore=$($c.ForeColor.R),$($c.ForeColor.G),$($c.ForeColor.B)"
        } else {
            if ($map.ContainsKey($c.BackColor.ToArgb())) { $c.BackColor = $map[$c.BackColor.ToArgb()] }
            if ($map.ContainsKey($c.ForeColor.ToArgb())) { $c.ForeColor = $map[$c.ForeColor.ToArgb()] }
            if ($c -is [System.Windows.Forms.LinkLabel]) {
                if ($map.ContainsKey($c.LinkColor.ToArgb())) { $c.LinkColor = $map[$c.LinkColor.ToArgb()] }
            }
        }
        foreach ($child in $c.Controls) { Remap-Control $child }
    }
    foreach ($c in $form.Controls) { Remap-Control $c }

    # 开关按钮：按当前激活状态强制设置（激活 = AccentBg+White+无边框，未激活 = ghost）
    if ($script:onlyRelated) {
        $btnOnlyRelated.BackColor = $T.AccentBg
        $btnOnlyRelated.ForeColor = [System.Drawing.Color]::White
        $btnOnlyRelated.FlatAppearance.BorderSize = 0
        $btnOnlyRelated.FlatAppearance.MouseOverBackColor = $T.Hover1
        $btnOnlyRelated.FlatAppearance.MouseDownBackColor = $T.Hover2
    }
    if ($script:showUninstalled) {
        $btnShowAll.BackColor = $T.AccentBg
        $btnShowAll.ForeColor = [System.Drawing.Color]::White
        $btnShowAll.FlatAppearance.BorderSize = 0
        $btnShowAll.FlatAppearance.MouseOverBackColor = $T.Hover1
        $btnShowAll.FlatAppearance.MouseDownBackColor = $T.Hover2
    }

    # 底部 Skill 推荐按钮：颜色映射已处理 BackColor/ForeColor/BorderColor，这里补 hover 态
    $btnSkillsBar.FlatAppearance.MouseOverBackColor = $T.ScanBg
    $btnSkillsBar.FlatAppearance.MouseDownBackColor = $T.SelBg
    $sideDivider.BackColor = $T.Border
    $skillBar.BackColor = $T.Surface

    # 树节点的 ForeColor（风险配色/已安装文字色）同样按映射刷新
    function Remap-NodeColors([System.Windows.Forms.TreeNodeCollection]$nodes) {
        foreach ($n in $nodes) {
            if (-not $n.ForeColor.IsEmpty -and $map.ContainsKey($n.ForeColor.ToArgb())) { $n.ForeColor = $map[$n.ForeColor.ToArgb()] }
            if ($n.Nodes.Count -gt 0) { Remap-NodeColors $n.Nodes }
        }
    }
    Remap-NodeColors $lstTools.Nodes
    Remap-NodeColors $treeItems.Nodes

    try {
        $dv = $script:DarkTitleValue
        [void][Win32.DarkTitle]::DwmSetWindowAttribute($form.Handle, 20, [ref]$dv, 4)
        [void][Win32.DarkTitle]::DwmSetWindowAttribute($form.Handle, 19, [ref]$dv, 4)
    } catch { }

    # 重新生成复选框三态位图并重绘两棵自绘树
    try {
        $script:checkBitmaps = @((New-CheckStateBitmap 0), (New-CheckStateBitmap 1), (New-CheckStateBitmap 2))
        $script:checkImages.Images.Clear()
        foreach ($b in $script:checkBitmaps) { [void]$script:checkImages.Images.Add($b) }
    } catch { }
    $lstTools.Invalidate()
    $treeItems.Invalidate()
    $form.Invalidate($true)
    Set-MenuTheme   # 菜单渲染器跟随主题换色
    return $true
}

function Show-SettingsDialog {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "设置"
    $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
    $dlg.ClientSize = New-Object System.Drawing.Size(480, 458)
    $dlg.BackColor = $T.Surface
    $dlg.Font = $fontBase
    $dlg.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
    $dlg.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
    try { $icoFile = Join-Path $script:AppRoot "AI-SpaceKeeper.ico"; if (Test-Path -LiteralPath $icoFile) { $dlg.Icon = New-Object System.Drawing.Icon($icoFile) } } catch { }

    # --- 皮肤主题 ---
    $lblTheme = New-Object System.Windows.Forms.Label
    $lblTheme.Text = "皮肤主题"
    $lblTheme.Font = $fontH2
    $lblTheme.ForeColor = $T.Text
    $lblTheme.AutoSize = $true
    $lblTheme.Location = New-Object System.Drawing.Point(24, 20)
    $dlg.Controls.Add($lblTheme)

    $lblThemeTip = New-Object System.Windows.Forms.Label
    $lblThemeTip.Text = "选择后立即生效，并会在下次启动时记住。"
    $lblThemeTip.ForeColor = $T.TextDim
    $lblThemeTip.Font = $fontSmall
    $lblThemeTip.AutoSize = $true
    $lblThemeTip.Location = New-Object System.Drawing.Point(24, 48)
    $dlg.Controls.Add($lblThemeTip)

    $cboTheme = New-Object System.Windows.Forms.ComboBox
    $cboTheme.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
    $cboTheme.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $cboTheme.BackColor = $T.Surface2
    $cboTheme.ForeColor = $T.Text
    $cboTheme.Location = New-Object System.Drawing.Point(24, 76)
    $cboTheme.Size = New-Object System.Drawing.Size(240, 26)
    # 顺序：标准 4 在前、护眼 4 在后（与新版 Tauri 一致）
    $themeIds = @('deep_design', 'obsidian_design', 'aurora_design', 'daylight_design', 'deep', 'obsidian', 'aurora', 'daylight')
    foreach ($tid in $themeIds) { [void]$cboTheme.Items.Add($script:ThemeDefs[$tid].name) }
    $curIdx = [Array]::IndexOf($themeIds, $script:ActiveTheme)
    if ($curIdx -ge 0) { $cboTheme.SelectedIndex = $curIdx }
    $dlg.Controls.Add($cboTheme)
    $cboTheme.Add_SelectedIndexChanged({
        $tid = $themeIds[$cboTheme.SelectedIndex]
        if ($tid -and $tid -ne $script:ActiveTheme) {
            [void](Apply-Theme $tid)
            $script:Settings.theme = $tid
            Save-AppSettings
            # 刷新设置对话框自身（Apply-Theme 只刷主窗口）
            function RemapDlg([System.Windows.Forms.Control]$c) {
                $c.BackColor = $T.Surface
                if ($c -is [System.Windows.Forms.Label]) { $c.ForeColor = $T.Text; if ($c.Font -eq $fontH2) { $c.ForeColor = $T.Text } }
                if ($c -is [System.Windows.Forms.Button]) {
                    # 设置对话框里已没有主行动按钮（全部 ghost），统一用次级底色
                    $c.BackColor = $T.Surface2
                    $c.ForeColor = $T.Text
                    $c.FlatAppearance.BorderColor = $T.Border
                }
                if ($c -is [System.Windows.Forms.ComboBox]) {
                    $c.BackColor = $T.Surface2; $c.ForeColor = $T.Text
                    try { $c.BorderColor = $T.Border } catch { }
                }
                if ($c -is [System.Windows.Forms.CheckBox]) { $c.ForeColor = $T.Text; $c.BackColor = $T.Surface }
                foreach ($child in $c.Controls) { RemapDlg $child }
            }
            RemapDlg $dlg
            $dlg.Invalidate($true)
        }
    })

    # --- 启动行为 ---
    $lblStart = New-Object System.Windows.Forms.Label
    $lblStart.Text = "启动"
    $lblStart.Font = $fontH2
    $lblStart.ForeColor = $T.Text
    $lblStart.AutoSize = $true
    $lblStart.Location = New-Object System.Drawing.Point(24, 130)
    $dlg.Controls.Add($lblStart)

    $chkAutoScan = New-Object System.Windows.Forms.CheckBox
    $chkAutoScan.Text = "启动后自动扫描全部已安装工具"
    $chkAutoScan.AutoSize = $true
    $chkAutoScan.ForeColor = $T.Text
    $chkAutoScan.BackColor = $T.Surface
    $chkAutoScan.Checked = [bool]$script:Settings.autoScanOnStart
    $chkAutoScan.Location = New-Object System.Drawing.Point(24, 158)
    $dlg.Controls.Add($chkAutoScan)
    # 实时生效：勾选/取消立即写入 settings.json，不再需要「完成」按钮确认
    $chkAutoScan.Add_CheckedChanged({
        $script:Settings.autoScanOnStart = [bool]$chkAutoScan.Checked
        Save-AppSettings
    })

    $chkUpdOnStart = New-Object System.Windows.Forms.CheckBox
    $chkUpdOnStart.Text = "启动时静默检测更新（仅提示，不自动下载）"
    $chkUpdOnStart.AutoSize = $true
    $chkUpdOnStart.ForeColor = $T.Text
    $chkUpdOnStart.BackColor = $T.Surface
    $chkUpdOnStart.Checked = [bool]$script:Settings.checkUpdateOnStart
    $chkUpdOnStart.Location = New-Object System.Drawing.Point(24, 186)
    $dlg.Controls.Add($chkUpdOnStart)
    $chkUpdOnStart.Add_CheckedChanged({
        $script:Settings.checkUpdateOnStart = [bool]$chkUpdOnStart.Checked
        Save-AppSettings
    })

    $chkToolDb = New-Object System.Windows.Forms.CheckBox
    $chkToolDb.Text = "启动时检查工具库更新（有变化时列出明细，确认后应用）"
    $chkToolDb.AutoSize = $true
    $chkToolDb.ForeColor = $T.Text
    $chkToolDb.BackColor = $T.Surface
    $chkToolDb.Checked = ($script:Settings.checkToolDbOnStart -ne $false)
    $chkToolDb.Location = New-Object System.Drawing.Point(24, 214)
    $dlg.Controls.Add($chkToolDb)
    $chkToolDb.Add_CheckedChanged({
        $script:Settings.checkToolDbOnStart = [bool]$chkToolDb.Checked
        Save-AppSettings
    })

    # --- 数据与安全说明 ---
    $lblSafe = New-Object System.Windows.Forms.Label
    $lblSafe.Text = "数据与安全"
    $lblSafe.Font = $fontH2
    $lblSafe.ForeColor = $T.Text
    $lblSafe.AutoSize = $true
    $lblSafe.Location = New-Object System.Drawing.Point(24, 264)
    $dlg.Controls.Add($lblSafe)

    # 安全说明逐行放宽（同关于对话框，WinForms 多行 Label 行距固定太密）
    $safeLines = @(
        "· 清理默认移入回收站，可随时还原",
        "· 全部数据仅在本机处理，不联网上传",
        "· 操作记录保存在 Data\logs\operations.jsonl"
    )
    for ($i = 0; $i -lt $safeLines.Count; $i++) {
        $l = New-Object System.Windows.Forms.Label
        $l.Text = $safeLines[$i]
        $l.ForeColor = $T.TextDim
        $l.AutoSize = $true
        $l.Location = New-Object System.Drawing.Point(24, (294 + $i * 24))
        $dlg.Controls.Add($l)
    }

    # --- 底部按钮栏：Dock=Bottom + FlowLayoutPanel（同空间搬家/关于我们，不再手算坐标） ---
    $foot = New-Object System.Windows.Forms.Panel
    $foot.Dock = 'Bottom'
    $foot.BackColor = $T.Surface
    $flowFoot = New-Object System.Windows.Forms.FlowLayoutPanel
    $flowFoot.Dock = 'Fill'
    $flowFoot.FlowDirection = 'RightToLeft'   # 先加入的在最右
    $flowFoot.WrapContents = $false
    $flowFoot.Padding = New-Object System.Windows.Forms.Padding(0, 14, 24, 14)
    $foot.Controls.Add($flowFoot)
    $dlg.Controls.Add($foot)

    # 主题与两个开关都是实时生效，对话框不需要任何确认/关闭按钮——
    # 右上角 × 或 Esc 关闭即可（Esc 用 KeyPreview 兜住，替代原 CancelButton）
    $dlg.KeyPreview = $true
    $dlg.Add_KeyDown({ if ($_.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { $dlg.Close() } })

    # RightToLeft 流式布局里，两个按钮之间的间距取「右侧按钮的 Margin.Left」，
    # 所以间距要给先加入（显示在最右）的「关于我们」，而不是左边的「检测更新」
    $btnAbout = New-Btn "关于我们" 'ghost' 96
    $btnAbout.Margin = New-Object System.Windows.Forms.Padding(10, 0, 0, 0)
    $btnAbout.Add_Click({ Show-AboutDialog })
    $flowFoot.Controls.Add($btnAbout)

    $btnUpdate = New-Btn "🔄 检测更新" 'ghost' 114
    $btnUpdate.Margin = New-Object System.Windows.Forms.Padding(0)
    $btnUpdate.Add_Click({ Invoke-UpdateCheck })
    $flowFoot.Controls.Add($btnUpdate)

    $btnToolDb = New-Btn "🧩 检查工具库更新" 'ghost' 158
    $btnToolDb.Margin = New-Object System.Windows.Forms.Padding(10, 0, 0, 0)
    $btnToolDb.Add_Click({ Invoke-ToolDbCheck })
    $flowFoot.Controls.Add($btnToolDb)

    $foot.Height = $btnAbout.Height + 28

    $dlg.Add_Shown({
        Log-DlgDiag 'settings' $dlg $foot @($btnUpdate, $btnAbout)

        # 自测钩子：AI_CLEANER_SHOT_SETTINGS=<png>（配合 AI_CLEANER_CAPTURE）截图本对话框并自动关闭
        if ($env:AI_CLEANER_SHOT_SETTINGS) {
            try {
                [System.Windows.Forms.Application]::DoEvents()
                Start-Sleep -Milliseconds 300
                $r = New-Object GuiCap+RECT
                [void][GuiCap]::GetWindowRect($dlg.Handle, [ref]$r)
                $w = $r.Right - $r.Left; $hh = $r.Bottom - $r.Top
                $bmp = New-Object System.Drawing.Bitmap($w, $hh)
                $g = [System.Drawing.Graphics]::FromImage($bmp)
                $hdc = $g.GetHdc()
                [void][GuiCap]::PrintWindow($dlg.Handle, $hdc, 2)
                $g.ReleaseHdc($hdc)
                $bmp.Save($env:AI_CLEANER_SHOT_SETTINGS, [System.Drawing.Imaging.ImageFormat]::Png)
                $g.Dispose(); $bmp.Dispose()
                Log "CAPTURED settings ${w}x${hh}"
            } catch { Log "SETTINGS CAPTURE ERROR: $($_.Exception.Message)" }
            $dlg.Close()
        }
    })

    [void]$dlg.ShowDialog($form)
    $dlg.Dispose()
}

# ============ 系统体检（磁盘 + 联接健康 + 注册表残留，对应新版桌面版的「磁盘」） ============
# 入口按钮已改名「系统体检」：磁盘/联接/注册表残留属于同一类只读体检，统一收在这个对话框里。
#
# 【为什么下面的渲染 / 加载函数放在脚本作用域，而不是对话框内部】
# 后台读取走 Start-BgTask，它的 OnDone 回调是在任务结束后、由主窗口的定时器统一调度的，
# 执行时调用栈里没有 Show-DiskDialog 的函数作用域，取不到对话框内定义的局部函数与局部变量
# （现象就是 ThreadException：无法将“Fill-DiskList”项识别为 cmdlet、函数、脚本文件…）。
# 所以这里把渲染 / 加载函数全部提到脚本作用域，界面控件通过显式上下文 $ctx 传入；
# 回调只从 $script:healthCtx 取上下文，不依赖对话框内的任何局部名字。
$script:healthCtx = $null

# 后台读取 / 清理脚本（runspace 内重新导入模块，与扫描 / 清理一致）
$script:healthDiskScript = @'
param($ctx)
$ErrorActionPreference = 'Stop'
Import-Module $ctx.modulePath -Force -ErrorAction Stop
Get-DiskInventory
'@
$script:healthLinkScript = @'
param($ctx)
$ErrorActionPreference = 'Stop'
Import-Module $ctx.modulePath -Force -ErrorAction Stop
Get-LinkDiagnosis
'@
$script:healthRegScript = @'
param($ctx)
$ErrorActionPreference = 'Stop'
Import-Module $ctx.modulePath -Force -ErrorAction Stop
Get-RegistryResidue
'@
$script:healthClearRegScript = @'
param($ctx)
$ErrorActionPreference = 'Stop'
Import-Module $ctx.modulePath -Force -ErrorAction Stop
Clear-RegistryResidue -Keys $ctx.keys
'@

# 单段文案：加载中显示占位，失败显示「读取失败」，成功拼成「前缀 片段」
function Format-HealthSegment([string]$prefix, [string]$value, [string]$loading) {
    if ($value -eq '!fail') { return "$prefix 读取失败" }
    if ($value -eq '') { return $loading }
    return "$prefix $value"
}

# 重绘总览行：三段互不影响，某段失败 / 未完成都不妨碍其它段显示真实数字
function Update-HealthOverview($ctx) {
    $ov = $ctx.ov
    $ctx.lblOverview.Text = (@(
        (Format-HealthSegment '本机' $ov.disk '本机 … 块磁盘'),
        (Format-HealthSegment '联接' $ov.link '联接 … 条'),
        (Format-HealthSegment '注册表残留' $ov.reg '注册表残留 …')
    ) -join ' · ')
}

# 联接状态 → 文案与配色（与新版桌面版一致）
function Get-HealthLinkMeta([string]$status) {
    switch ($status) {
        'ok'            { return @{ label = '正常'; color = $T.Safe } }
        'targetMissing' { return @{ label = '目标缺失'; color = $T.Danger } }
        'linkMissing'   { return @{ label = '联接缺失'; color = $T.Warn } }
        default         { return @{ label = '非联接目录'; color = $T.Warn } }
    }
}

# 渲染：磁盘
function Set-HealthDiskRows($ctx, $inv) {
    $lvDisk = $ctx.lvDisk
    $lvDisk.BeginUpdate()
    try {
        $lvDisk.Items.Clear()
        $list = @()
        if ($inv -and $inv.PSObject.Properties['disks']) { $list = @($inv.disks) }
        $ctx.state.diskLoaded = $true
        if ($list.Count -eq 0) {
            $ctx.lblDiskStatus.Text = "未读取到磁盘信息"
            $ctx.ov.disk = '0 块磁盘'; Update-HealthOverview $ctx
            return
        }
        foreach ($d in $list) {
            # 标题行：磁盘序号 + 型号 + 分区表 + 容量，用于把分区按磁盘分组
            $head = New-Object System.Windows.Forms.ListViewItem("磁盘 $($d.index) · $($d.model)")
            [void]$head.SubItems.Add('')
            [void]$head.SubItems.Add('')
            [void]$head.SubItems.Add("$($d.partitionTable)")
            [void]$head.SubItems.Add((Format-Sz ([long]$d.sizeBytes)))
            $head.Font = $fontBold
            $head.ForeColor = $T.Accent
            [void]$lvDisk.Items.Add($head)

            $parts = @()
            if ($d.PSObject.Properties['partitions']) { $parts = @($d.partitions) }
            if ($parts.Count -eq 0) {
                $empty = New-Object System.Windows.Forms.ListViewItem("该磁盘上没有可识别的分区")
                for ($i = 0; $i -lt 4; $i++) { [void]$empty.SubItems.Add('') }
                $empty.ForeColor = $T.TextDim
                [void]$lvDisk.Items.Add($empty)
                continue
            }
            foreach ($p in $parts) {
                $letter = if ($p.letter) { "$($p.letter):" } else { '无盘符' }
                $fs = if ($p.fileSystem) { "$($p.fileSystem)" } else { '未知' }
                $row = New-Object System.Windows.Forms.ListViewItem("磁盘 $($d.index)")
                [void]$row.SubItems.Add("分区 $($p.number)")
                [void]$row.SubItems.Add($letter)
                [void]$row.SubItems.Add($fs)
                [void]$row.SubItems.Add((Format-Sz ([long]$p.sizeBytes)))
                if (-not $p.letter) { $row.ForeColor = $T.TextDim }   # 无盘符：弱化显示
                [void]$lvDisk.Items.Add($row)
            }
        }
        $ctx.lblDiskStatus.Text = "共 $($list.Count) 块磁盘 · 采集于 $($inv.generatedAt)"
        $ctx.ov.disk = "$($list.Count) 块磁盘"; Update-HealthOverview $ctx
    } finally {
        $lvDisk.EndUpdate()
    }
}

# 渲染：联接健康
function Set-HealthLinkRows($ctx, $list) {
    $ctx.state.links = @($list)
    $ctx.state.linkLoaded = $true
    $lvLink = $ctx.lvLink
    $lvLink.BeginUpdate()
    try {
        $lvLink.Items.Clear()
        if ($ctx.state.links.Count -eq 0) {
            $ctx.lblLinkStatus.Text = "还没有搬过家：操作记录里没有搬家或建立链接的记录"
            $ctx.ov.link = '0 条'; Update-HealthOverview $ctx
            return
        }
        foreach ($d in $ctx.state.links) {
            $meta = Get-HealthLinkMeta "$($d.status)"
            $row = New-Object System.Windows.Forms.ListViewItem("$($d.linkPath)")
            [void]$row.SubItems.Add("$($d.targetPath)")
            [void]$row.SubItems.Add($meta.label)
            $desc = "$($d.detail)"
            if ($d.movedAt) { $desc = "$desc（搬于 $($d.movedAt)）" }
            [void]$row.SubItems.Add($desc)
            $row.Tag = "$($d.status)"
            if ("$($d.status)" -ne 'ok') { $row.ForeColor = $meta.color }
            [void]$lvLink.Items.Add($row)
        }
        $bad = @($ctx.state.links | Where-Object { "$($_.status)" -ne 'ok' }).Count
        $ctx.lblLinkStatus.Text = "共 $($ctx.state.links.Count) 条联接记录 · 异常 $bad 条"
        $ctx.ov.link = "$($ctx.state.links.Count) 条（异常 $bad）"; Update-HealthOverview $ctx
    } finally {
        $lvLink.EndUpdate()
        Update-HealthRestoreBtn $ctx
    }
}

# 渲染：注册表残留
function Set-HealthRegRows($ctx, $list) {
    $ctx.state.reg = @($list)
    $ctx.state.regLoaded = $true
    $lvReg = $ctx.lvReg
    $lvReg.BeginUpdate()
    try {
        $lvReg.Items.Clear()
        if ($ctx.state.reg.Count -eq 0) {
            $ctx.lblRegStatus.Text = "共 0 条残留（工具库里的程序都已安装，或没有对应的卸载项）"
            $ctx.ov.reg = '0 条'; Update-HealthOverview $ctx
            return
        }
        foreach ($d in $ctx.state.reg) {
            $row = New-Object System.Windows.Forms.ListViewItem("$($d.displayName)")
            [void]$row.SubItems.Add("$($d.version)")
            [void]$row.SubItems.Add("$($d.publisher)")
            [void]$row.SubItems.Add("$($d.keyPath)")
            $row.Tag = "$($d.keyPath)"   # Tag 存注册表键，清理时直接取
            $row.ForeColor = $T.Warn
            [void]$lvReg.Items.Add($row)
        }
        $ctx.lblRegStatus.Text = "共 $($ctx.state.reg.Count) 条残留 · 只扫卸载项（Uninstall），清理前会先备份"
        $ctx.ov.reg = "$($ctx.state.reg.Count) 条"; Update-HealthOverview $ctx
    } finally {
        $lvReg.EndUpdate()
        Update-HealthClearBtn $ctx
    }
}

# 「还原选中联接」：只有选中「异常」行才可用；可用 = danger 实心，不可用 = ghost 空心
function Update-HealthRestoreBtn($ctx) {
    $btn = $ctx.btnRestore
    $sel = $ctx.lvLink.SelectedItems
    $enable = $false
    if ($sel.Count -eq 1 -and "$($sel[0].Tag)" -and "$($sel[0].Tag)" -ne 'ok') { $enable = $true }
    $btn.Enabled = $enable
    $fa = $btn.FlatAppearance
    if ($enable) {
        $btn.BackColor = $T.DangerBg
        $btn.ForeColor = [System.Drawing.Color]::White
        $fa.BorderSize = 0
        $fa.BorderColor = $T.Danger
        $fa.MouseOverBackColor = $T.HoverD1
        $fa.MouseDownBackColor = $T.HoverD2
    } else {
        $btn.BackColor = $T.Surface2
        $btn.ForeColor = $T.TextDim
        $fa.BorderSize = 1
        $fa.BorderColor = $T.Border
    }
    $btn.Invalidate()
}

# 「清理选中」：选中至少一条才可用（外观规则同上）
function Update-HealthClearBtn($ctx) {
    $btn = $ctx.btnClearReg
    $enable = ($ctx.lvReg.SelectedItems.Count -gt 0)
    $btn.Enabled = $enable
    $fa = $btn.FlatAppearance
    if ($enable) {
        $btn.BackColor = $T.DangerBg
        $btn.ForeColor = [System.Drawing.Color]::White
        $fa.BorderSize = 0
        $fa.BorderColor = $T.Danger
        $fa.MouseOverBackColor = $T.HoverD1
        $fa.MouseDownBackColor = $T.HoverD2
    } else {
        $btn.BackColor = $T.Surface2
        $btn.ForeColor = $T.TextDim
        $fa.BorderSize = 1
        $fa.BorderColor = $T.Border
    }
    $btn.Invalidate()
}

# 上一个后台任务结束后，若当前页签还没加载过，接着加载它（顺序衔接，不用定时器调度）
function Resume-HealthLoad($ctx) {
    if (-not $ctx -or $script:worker) { return }
    if ($ctx.state.tab -eq 'disk' -and -not $ctx.state.diskLoaded) { [void](Start-HealthDiskLoad $ctx); return }
    if ($ctx.state.tab -eq 'link' -and -not $ctx.state.linkLoaded) { [void](Start-HealthLinkLoad $ctx); return }
    if ($ctx.state.tab -eq 'reg' -and -not $ctx.state.regLoaded) { [void](Start-HealthRegLoad $ctx) }
}

# 加载：磁盘
function Start-HealthDiskLoad($ctx) {
    $ctx.lblDiskStatus.Text = "正在读取磁盘信息…"
    $ctx.lvDisk.Items.Clear()
    $ctx.ov.disk = ''; Update-HealthOverview $ctx
    $started = Start-BgTask -Label "正在读取磁盘信息" -ScriptText $script:healthDiskScript `
        -ArgList @(@{ modulePath = $ctx.modulePath }) -Passive -OnDone {
        param($out, $errText)
        $statusLbl.Text = "就绪 · F5 可快速扫描"
        $c = $script:healthCtx
        if (-not $c -or $c.dlg.IsDisposed) { return }
        $inv = $null
        if (@($out).Count -gt 0) { $inv = @($out)[0] }
        if ($errText) {
            $c.lblDiskStatus.Text = "读取磁盘信息失败：$("$errText".Trim())"
            $c.ov.disk = '!fail'; Update-HealthOverview $c
            $c.state.diskLoaded = $true   # 失败也算「已读过」，避免自动重试打转，用户可点「刷新」
        } elseif (-not $inv) {
            $c.lblDiskStatus.Text = "读取磁盘信息失败：没有返回结果"
            $c.ov.disk = '!fail'; Update-HealthOverview $c
            $c.state.diskLoaded = $true
        } else {
            Set-HealthDiskRows $c $inv
        }
        Resume-HealthLoad $c
    }
    if (-not $started) { $ctx.lblDiskStatus.Text = "正在处理其他任务，请稍后点「刷新」重试" }
    return $started
}

# 加载：联接健康
function Start-HealthLinkLoad($ctx) {
    $ctx.lblLinkStatus.Text = "正在检查联接健康…"
    $ctx.lvLink.Items.Clear()
    $ctx.btnRestore.Enabled = $false
    $ctx.ov.link = ''; Update-HealthOverview $ctx
    $started = Start-BgTask -Label "正在检查联接健康" -ScriptText $script:healthLinkScript `
        -ArgList @(@{ modulePath = $ctx.modulePath }) -Passive -OnDone {
        param($out, $errText)
        $statusLbl.Text = "就绪 · F5 可快速扫描"
        $c = $script:healthCtx
        if (-not $c -or $c.dlg.IsDisposed) { return }
        if ($errText) {
            $c.lblLinkStatus.Text = "检查联接健康失败：$("$errText".Trim())"
            $c.ov.link = '!fail'; Update-HealthOverview $c
            $c.state.linkLoaded = $true   # 失败也算「已读过」，避免自动重试打转
        } else {
            Set-HealthLinkRows $c @($out)
        }
        Resume-HealthLoad $c
    }
    if (-not $started) { $ctx.lblLinkStatus.Text = "正在处理其他任务，请稍后点「刷新」重试" }
    return $started
}

# 加载：注册表残留
function Start-HealthRegLoad($ctx) {
    $ctx.lblRegStatus.Text = "正在扫描注册表残留…"
    $ctx.lvReg.Items.Clear()
    Update-HealthClearBtn $ctx
    $ctx.ov.reg = ''; Update-HealthOverview $ctx
    $started = Start-BgTask -Label "正在扫描注册表残留" -ScriptText $script:healthRegScript `
        -ArgList @(@{ modulePath = $ctx.modulePath }) -Passive -OnDone {
        param($out, $errText)
        $statusLbl.Text = "就绪 · F5 可快速扫描"
        $c = $script:healthCtx
        if (-not $c -or $c.dlg.IsDisposed) { return }
        if ($errText) {
            $c.lblRegStatus.Text = "扫描注册表残留失败：$("$errText".Trim())"
            $c.ov.reg = '!fail'; Update-HealthOverview $c
            $c.state.regLoaded = $true   # 失败也算「已读过」，避免自动重试打转
        } else {
            Set-HealthRegRows $c @($out)
        }
        Resume-HealthLoad $c
    }
    if (-not $started) { $ctx.lblRegStatus.Text = "正在处理其他任务，请稍后点「扫描」重试" }
    return $started
}

function Show-DiskDialog {
    <#
    .SYNOPSIS
    「系统体检」对话框：磁盘 / 联接健康 / 注册表残留 三个页签

    .DESCRIPTION
    · 磁盘：Get-DiskInventory 的磁盘与分区清单（标题行区分磁盘）
    · 联接健康：Get-LinkDiagnosis 的搬家联接状态，可对异常行发起「还原选中联接」
    · 注册表残留：Get-RegistryResidue 的卸载项残留（只扫 Uninstall），
      可先备份再 Clear-RegistryResidue 删除选中项
    · 页签上方有一行总览：本机磁盘数 · 联接条数（异常数） · 注册表残留条数
    所有读取与清理都走 Start-BgTask 后台 Runspace，不阻塞 UI。
    #>
    if ($script:worker) { $statusLbl.Text = "正在处理中，请稍候…"; return }

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "系统体检"
    $dlg.StartPosition = 'CenterParent'
    $dlg.ClientSize = New-Object System.Drawing.Size(860, 584)
    $dlg.MinimumSize = New-Object System.Drawing.Size(760, 544)
    $dlg.BackColor = $T.Surface
    $dlg.ForeColor = $T.Text
    $dlg.Font = $fontBase
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
    $dlg.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    try { $icoFile = Join-Path $script:AppRoot "AI-SpaceKeeper.ico"; if (Test-Path -LiteralPath $icoFile) { $dlg.Icon = New-Object System.Drawing.Icon($icoFile) } } catch { }

    # 页签状态与数据缓存（hashtable 便于事件处理器里原地修改）
    # 总览三段数据按页签首次载入时回填，不额外做预加载（避免异步回调访问局部变量踩空）。
    $state = @{ tab = 'disk'; diskLoaded = $false; linkLoaded = $false; links = @(); regLoaded = $false; reg = @(); lastBackupDir = '' }

    # --- 顶部页签（同空间搬家的做法：ghost 按钮 + Tag='mode'） ---
    $tabDisk = New-Btn "💽 磁盘" 'ghost' 126
    $tabDisk.Location = New-Object System.Drawing.Point(16, 12)
    $tabDisk.Tag = 'mode'
    $tabDisk.Add_Click({ Switch-DiskTab 'disk' })
    $dlg.Controls.Add($tabDisk)

    $tabLink = New-Btn "🔗 联接健康 ?" 'ghost' 126
    $tabLink.Location = New-Object System.Drawing.Point(134, 12)
    $tabLink.Tag = 'mode'
    $tabLink.Add_Click({ Switch-DiskTab 'link' })
    $dlg.Controls.Add($tabLink)

    $tabReg = New-Btn "📝 注册表残留 ?" 'ghost' 126
    $tabReg.Location = New-Object System.Drawing.Point(252, 12)
    $tabReg.Tag = 'mode'
    $tabReg.Add_Click({ Switch-DiskTab 'reg' })
    $dlg.Controls.Add($tabReg)

    # 术语提示：悬停页签查看「联接健康 / 注册表残留」到底查什么
    $tabTip = New-Object System.Windows.Forms.ToolTip
    $tabTip.InitialDelay = 300
    $tabTip.AutoPopDelay = 20000
    $tabTip.ReshowDelay = 100
    $tabTip.SetToolTip($tabLink, "检查空间搬家后留下的目录联接是否还能读到数据：新位置的数据是否还在、原位置的链接是否还存在。发现异常可一键还原。")
    $tabTip.SetToolTip($tabReg, "只读扫描三个「卸载」注册表根键，找出属于已卸载 AI 工具的残留项。清理前会先导出 .reg 备份，备份失败则不删除。")

    # --- 总览行（页签行下方）：磁盘 / 联接 / 注册表残留 三段各自独立回填 ---
    # 段值约定：'' = 还在加载（显示「…」）；'!fail' = 读取失败；其余为可直接拼接的文案片段
    $ov = @{ disk = ''; link = ''; reg = '' }

    $lblOverview = New-Object System.Windows.Forms.Label
    $lblOverview.Location = New-Object System.Drawing.Point(16, 50)
    $lblOverview.Size = New-Object System.Drawing.Size(828, 24)
    $lblOverview.Font = $fontSmall
    $lblOverview.ForeColor = $T.TextDim
    $lblOverview.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $dlg.Controls.Add($lblOverview)

    # --- 统一的 Details 列表工厂（列宽按 96 DPI 基准书写，这里乘缩放系数） ---
    function New-DiskList([object[]]$columns) {
        $lv = New-Object System.Windows.Forms.ListView
        $lv.View = [System.Windows.Forms.View]::Details
        $lv.FullRowSelect = $true
        $lv.MultiSelect = $false
        $lv.HideSelection = $false
        $lv.GridLines = $false
        $lv.HeaderStyle = [System.Windows.Forms.ColumnHeaderStyle]::Nonclickable
        $lv.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
        $lv.BackColor = $T.Bg
        $lv.ForeColor = $T.Text
        $lv.Font = $fontBase
        $lv.Dock = 'Fill'
        foreach ($c in $columns) { [void]$lv.Columns.Add([string]$c[0], [int]([double]$c[1] * $script:DpiScale)) }
        return $lv
    }

    # 页签行占 12~46，总览行占 50~74，列表从 82 开始（底部按钮栏 Dock=Bottom）
    $panelY = 82; $panelW = 828; $panelH = 422

    # --- 页签①：磁盘 ---
    $panelDisk = New-Object System.Windows.Forms.Panel
    $panelDisk.Location = New-Object System.Drawing.Point(16, $panelY)
    $panelDisk.Size = New-Object System.Drawing.Size($panelW, $panelH)
    $panelDisk.BackColor = $T.Surface
    $dlg.Controls.Add($panelDisk)

    $lvDisk = New-DiskList -Columns @(
        @('磁盘', 260),
        @('分区', 100),
        @('盘符', 100),
        @('文件系统', 110),
        @('大小', 120)
    )
    $panelDisk.Controls.Add($lvDisk)

    $lblDiskStatus = New-Object System.Windows.Forms.Label
    $lblDiskStatus.Text = "正在读取磁盘信息…"
    $lblDiskStatus.Dock = 'Bottom'
    $lblDiskStatus.Height = 26
    $lblDiskStatus.Font = $fontSmall
    $lblDiskStatus.ForeColor = $T.TextDim
    $lblDiskStatus.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $panelDisk.Controls.Add($lblDiskStatus)

    # --- 页签②：联接健康 ---
    $panelLink = New-Object System.Windows.Forms.Panel
    $panelLink.Location = New-Object System.Drawing.Point(16, $panelY)
    $panelLink.Size = New-Object System.Drawing.Size($panelW, $panelH)
    $panelLink.BackColor = $T.Surface
    $panelLink.Visible = $false
    $dlg.Controls.Add($panelLink)

    $lvLink = New-DiskList -Columns @(
        @('原位置', 300),
        @('目标位置', 260),
        @('状态', 95),
        @('说明', 160)
    )
    $panelLink.Controls.Add($lvLink)
    $lvLink.Add_SelectedIndexChanged({ Update-HealthRestoreBtn $ctx })

    $lblLinkStatus = New-Object System.Windows.Forms.Label
    $lblLinkStatus.Text = "正在检查联接健康…"
    $lblLinkStatus.Dock = 'Bottom'
    $lblLinkStatus.Height = 26
    $lblLinkStatus.Font = $fontSmall
    $lblLinkStatus.ForeColor = $T.TextDim
    $lblLinkStatus.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $panelLink.Controls.Add($lblLinkStatus)

    # --- 页签③：注册表残留（只扫卸载项；清理前先备份，删除后无法用回收站还原） ---
    $panelReg = New-Object System.Windows.Forms.Panel
    $panelReg.Location = New-Object System.Drawing.Point(16, $panelY)
    $panelReg.Size = New-Object System.Drawing.Size($panelW, $panelH)
    $panelReg.BackColor = $T.Surface
    $panelReg.Visible = $false
    $dlg.Controls.Add($panelReg)

    $lvReg = New-DiskList -Columns @(
        @('程序名', 200),
        @('版本', 110),
        @('发布者', 200),
        @('注册表键', 310)
    )
    $lvReg.MultiSelect = $true   # 可多选，一次清理多条残留
    $panelReg.Controls.Add($lvReg)
    $lvReg.Add_SelectedIndexChanged({ Update-HealthClearBtn $ctx })

    $lblRegStatus = New-Object System.Windows.Forms.Label
    $lblRegStatus.Text = "正在扫描注册表残留…"
    $lblRegStatus.Dock = 'Bottom'
    $lblRegStatus.Height = 26
    $lblRegStatus.Font = $fontSmall
    $lblRegStatus.ForeColor = $T.TextDim
    $lblRegStatus.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $panelReg.Controls.Add($lblRegStatus)

    # --- 底部按钮栏（Dock=Bottom + FlowLayoutPanel 贴底右对齐，同空间搬家/设置） ---
    $foot = New-Object System.Windows.Forms.Panel
    $foot.Dock = 'Bottom'
    $foot.BackColor = $T.Surface
    $flowFoot = New-Object System.Windows.Forms.FlowLayoutPanel
    $flowFoot.Dock = 'Fill'
    $flowFoot.FlowDirection = 'RightToLeft'   # 先加入的显示在最右
    $flowFoot.WrapContents = $false
    $flowFoot.Padding = New-Object System.Windows.Forms.Padding(0, 14, 20, 14)
    $foot.Controls.Add($flowFoot)
    $dlg.Controls.Add($foot)

    $btnClose = New-Btn "关闭" 'ghost' 80
    $btnClose.Margin = New-Object System.Windows.Forms.Padding(10, 0, 0, 0)
    $btnClose.Add_Click({ $dlg.Close() })
    $flowFoot.Controls.Add($btnClose)

    $btnRefresh = New-Btn "🔄 刷新" 'ghost' 96
    $btnRefresh.Margin = New-Object System.Windows.Forms.Padding(10, 0, 0, 0)
    $flowFoot.Controls.Add($btnRefresh)

    $btnRestore = New-Btn "↩ 还原选中联接" 'danger' 158
    $btnRestore.Margin = New-Object System.Windows.Forms.Padding(10, 0, 0, 0)
    $btnRestore.Enabled = $false
    $btnRestore.Visible = $false
    $flowFoot.Controls.Add($btnRestore)

    # 「注册表残留」页签专用按钮（FlowDirection=RightToLeft，先加入的靠右）
    $btnOpenBackup = New-Btn "📂 打开备份目录" 'ghost' 138
    $btnOpenBackup.Margin = New-Object System.Windows.Forms.Padding(10, 0, 0, 0)
    $btnOpenBackup.Visible = $false
    $flowFoot.Controls.Add($btnOpenBackup)

    $btnClearReg = New-Btn "🗑 清理选中" 'danger' 122
    $btnClearReg.Margin = New-Object System.Windows.Forms.Padding(10, 0, 0, 0)
    $btnClearReg.Enabled = $false
    $btnClearReg.Visible = $false
    $flowFoot.Controls.Add($btnClearReg)

    $btnScanReg = New-Btn "🔍 扫描" 'ghost' 96
    $btnScanReg.Margin = New-Object System.Windows.Forms.Padding(10, 0, 0, 0)
    $btnScanReg.Visible = $false
    $flowFoot.Controls.Add($btnScanReg)

    $foot.Height = $btnClose.Height + 28

    # 渲染 / 加载函数都在脚本作用域（见本节开头说明），这里只搭界面并把控件登记进显式上下文 $ctx。
    # 后台回调通过 $script:healthCtx 取这份上下文，不再按名字访问对话框内的局部函数 / 局部变量。
    $ctx = @{
        dlg           = $dlg
        state         = $state
        ov            = $ov
        modulePath    = $modulePath
        lblOverview   = $lblOverview
        lvDisk        = $lvDisk
        lblDiskStatus = $lblDiskStatus
        lvLink        = $lvLink
        lblLinkStatus = $lblLinkStatus
        lvReg         = $lvReg
        lblRegStatus  = $lblRegStatus
        btnRestore    = $btnRestore
        btnClearReg   = $btnClearReg
        btnOpenBackup = $btnOpenBackup
        op            = @{}
    }
    $script:healthCtx = $ctx
    Update-HealthOverview $ctx

    # 清理选中：二次确认 → 后台备份+删除 → 结果提示（含备份目录）
    function Start-ClearReg {
        $keys = @()
        $names = @()
        foreach ($it in $lvReg.SelectedItems) {
            if ("$($it.Tag)") { $keys += "$($it.Tag)"; $names += "$($it.Text)" }
        }
        if ($keys.Count -eq 0) { return }
        if ($script:worker) {
            [void][System.Windows.Forms.MessageBox]::Show("正在执行其他任务，请稍候…", "注册表残留", 'OK', 'Information')
            return
        }
        $backupDir = Join-Path (Join-Path $script:AppRoot 'backups') 'registry'
        $preview = (@($names) | Select-Object -First 8) -join '、'
        if ($names.Count -gt 8) { $preview += " 等" }
        $msg = "确认删除以下 $($keys.Count) 个注册表键？`n`n程序：$preview`n`n备份目录：$backupDir`n（删除前会先把整键导出成 .reg；备份失败的那条不会删除）`n`n注册表删除无法用回收站还原，请确认备份文件已生成。"
        $ans = [System.Windows.Forms.MessageBox]::Show($msg, "注册表清理确认",
            [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }

        $ctx.op = @{ keys = $keys }
        $started = Start-BgTask -Label "正在清理注册表残留" -ScriptText $script:healthClearRegScript `
            -ArgList @(@{ keys = $keys; modulePath = $ctx.modulePath }) -OnDone {
            param($out, $errText)
            $c = $script:healthCtx
            if (-not $c -or $c.dlg.IsDisposed) { return }
            $res = $null
            if (@($out).Count -gt 0) { $res = @($out)[0] }
            if (-not $res) {
                [void][System.Windows.Forms.MessageBox]::Show("清理失败：$("$errText".Trim())", "注册表清理结果",
                    [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
                [void](Start-HealthRegLoad $c)
                return
            }
            $c.state.lastBackupDir = "$($res.backupDir)"
            $c.state.regLoaded = $false
            $lines = @($res.details)
            $rmsg = "清理完成：成功 $($res.removed) 个，失败/跳过 $($res.failed) 个。`n`n备份目录：$($res.backupDir)"
            if ($lines.Count -gt 0) {
                $rmsg += "`n`n" + ((@($lines) | Select-Object -First 10) -join "`n")
                if ($lines.Count -gt 10) { $rmsg += "`n…… 其余 $($lines.Count - 10) 条见操作记录" }
            }
            $icon = if ($res.failed -gt 0) { [System.Windows.Forms.MessageBoxIcon]::Warning } else { [System.Windows.Forms.MessageBoxIcon]::Information }
            [void][System.Windows.Forms.MessageBox]::Show($rmsg, "注册表清理结果",
                [System.Windows.Forms.MessageBoxButtons]::OK, $icon)
            $statusLbl.Text = "注册表清理完成 · 成功 $($res.removed) 个"
            $hasBackup = ("$($res.backupDir)" -ne '' -and (Test-Path -LiteralPath "$($res.backupDir)"))
            $c.btnOpenBackup.Visible = ($c.state.tab -eq 'reg' -and $hasBackup)
            [void](Start-HealthRegLoad $c)
        }
        if (-not $started) { $statusLbl.Text = "正在处理其他任务，请稍后重试" }
    }

    $btnScanReg.Add_Click({ [void](Start-HealthRegLoad $ctx) })
    $btnClearReg.Add_Click({ Start-ClearReg })
    $btnOpenBackup.Add_Click({
        $dir = "$($state.lastBackupDir)"
        if (-not $dir) { $dir = Join-Path (Join-Path $script:AppRoot 'backups') 'registry' }
        if (-not (Test-Path -LiteralPath $dir -PathType Container)) {
            $lblRegStatus.Text = "备份目录还不存在：$dir"
            return
        }
        try { Start-Process explorer.exe $dir } catch { $lblRegStatus.Text = "打开备份目录失败：$($_.Exception.Message)" }
    })

    $btnRefresh.Add_Click({
        if ($state.tab -eq 'link') { [void](Start-HealthLinkLoad $ctx) }
        elseif ($state.tab -eq 'reg') { [void](Start-HealthRegLoad $ctx) }
        else { [void](Start-HealthDiskLoad $ctx) }
    })

    # --- 页签切换（同时切换底部按钮可见性） ---
    function Switch-DiskTab([string]$tab) {
        $state.tab = $tab
        foreach ($c in $dlg.Controls) {
            if ($c.Tag -eq 'mode') {
                $c.BackColor = [System.Drawing.Color]::Empty
                $c.ForeColor = $T.Text
            }
        }
        if ($tab -eq 'disk') {
            $tabDisk.BackColor = $T.Accent; $tabDisk.ForeColor = [System.Drawing.Color]::White
        } elseif ($tab -eq 'link') {
            $tabLink.BackColor = $T.Accent; $tabLink.ForeColor = [System.Drawing.Color]::White
        } else {
            $tabReg.BackColor = $T.Accent; $tabReg.ForeColor = [System.Drawing.Color]::White
        }
        $panelDisk.Visible = ($tab -eq 'disk')
        $panelLink.Visible = ($tab -eq 'link')
        $panelReg.Visible = ($tab -eq 'reg')
        $btnRestore.Visible = ($tab -eq 'link')
        $btnScanReg.Visible = ($tab -eq 'reg')
        $btnClearReg.Visible = ($tab -eq 'reg')
        $btnOpenBackup.Visible = ($tab -eq 'reg' -and [bool]$state.lastBackupDir)
        # 各页签首次切入时按需加载；之后靠「刷新」/「扫描」按钮重读。
        # 后台任务正忙时加载函数会给出提示，任务结束后由 Resume-HealthLoad 接着加载当前页签。
        if ($tab -eq 'disk' -and -not $state.diskLoaded) { [void](Start-HealthDiskLoad $ctx) }
        if ($tab -eq 'link' -and -not $state.linkLoaded) { [void](Start-HealthLinkLoad $ctx) }
        if ($tab -eq 'reg' -and -not $state.regLoaded) { [void](Start-HealthRegLoad $ctx) }
    }

    # --- 还原选中联接：复用模块的 Restore-TransferredDirectory（同空间搬家「还原」） ---
    $btnRestore.Add_Click({
        $sel = $lvLink.SelectedItems
        if ($sel.Count -ne 1) { return }
        $row = $sel[0]
        $link = "$($row.Text)"
        $target = "$($row.SubItems[1].Text)"
        if ($script:worker) {
            [void][System.Windows.Forms.MessageBox]::Show("正在执行其他任务，请稍候…", "系统体检", 'OK', 'Information')
            return
        }
        $msg = "确认把该目录还原到原位置？`n`n原位置：$link`n目标位置：$target`n`n还原会先删除联接，再把数据搬回原位置；中途失败会自动恢复联接，不会丢数据。`n`n注意：还原前请先退出对应的 AI 程序；原位置所在磁盘需要足够空间。"
        $ans = [System.Windows.Forms.MessageBox]::Show($msg, "还原确认",
            [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }

        $ctx.op = @{ link = $link }
        $started = Start-BgTask -Label "正在还原目录" -ScriptText $script:restoreScript `
            -ArgList @(@{ link = $link; progress = $script:progress; modulePath = $ctx.modulePath }) -OnDone {
            param($out, $errText)
            $c = $script:healthCtx
            if (-not $c -or $c.dlg.IsDisposed) { return }
            $linkNow = "$($c.op.link)"
            $res = $null
            if (@($out).Count -gt 0) { $res = @($out)[0] }
            if (-not $res) {
                [void][System.Windows.Forms.MessageBox]::Show("还原失败：$("$errText".Trim())", "还原结果",
                    [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
                [void](Start-HealthLinkLoad $c)
                return
            }
            if ($res.ok) {
                $det = "已还原到原位置 $linkNow，新位置副本已删除"
                if ($res.leftover) { $det += "；新位置残留被占用文件：$($res.leftover)" }
                Add-OpLog -Action '还原' -Target $linkNow -SizeBytes ([long]$res.sizeBytes) -Result 'ok' -Detail $det -ToolId ''
                $rmsg = "还原完成！`n`n数据已回到：$linkNow`n新位置副本已删除。"
                if ($res.leftover) { $rmsg += "`n`n注意：新位置有 $($res.leftover) 个被占用文件未能删除，可稍后手动清理。" }
                [void][System.Windows.Forms.MessageBox]::Show($rmsg, "还原结果",
                    [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
                $statusLbl.Text = "还原完成 · 建议按 F5 重新扫描"
            } else {
                Add-OpLog -Action '还原' -Target $linkNow -SizeBytes ([long]$res.sizeBytes) -Result 'fail' -Detail "$($res.error)" -ToolId ''
                [void][System.Windows.Forms.MessageBox]::Show("还原失败：`n$($res.error)", "还原结果",
                    [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
                $statusLbl.Text = "还原失败"
            }
            # 无论成败都重新体检，保证列表反映当前真实状态
            [void](Start-HealthLinkLoad $c)
        }
        if (-not $started) { $statusLbl.Text = "正在处理其他任务，请稍后重试" }
    })

    Switch-DiskTab 'disk'
    Update-HealthRestoreBtn $ctx   # 初始为「不可用」外观（ghost 空心）

    # 自测钩子：AI_CLEANER_SHOT_DISK=<png> 等磁盘列表就绪后截图并自动关闭；
    # 同时给了 AI_CLEANER_SHOT_DISK_LINK 时会切到「联接健康」再截一张，
    # 再给了 AI_CLEANER_SHOT_DISK_REG 时会继续切到「注册表残留」截最后一张
    $shotMain = $env:AI_CLEANER_SHOT_DISK
    $shotLink = $env:AI_CLEANER_SHOT_DISK_LINK
    $shotReg  = $env:AI_CLEANER_SHOT_DISK_REG
    if ($shotMain) {
        function Save-DiskShot([string]$path) {
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 250
            $r = New-Object GuiCap+RECT
            [void][GuiCap]::GetWindowRect($dlg.Handle, [ref]$r)
            $w = $r.Right - $r.Left; $hh = $r.Bottom - $r.Top
            $bmp = New-Object System.Drawing.Bitmap($w, $hh)
            $g = [System.Drawing.Graphics]::FromImage($bmp)
            $hdc = $g.GetHdc()
            [void][GuiCap]::PrintWindow($dlg.Handle, $hdc, 2)
            $g.ReleaseHdc($hdc)
            $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
            $g.Dispose(); $bmp.Dispose()
            Log "CAPTURED disk ${w}x${hh} -> $path"
        }
        $shotState = @{ stage = 0; ticks = 0; busy = $false; timer = $null }
        $dlg.Add_Shown({
            Log-DlgDiag 'disk' $dlg $foot @($btnClose, $btnRefresh, $btnRestore)
            $t = New-Object System.Windows.Forms.Timer
            $t.Interval = 500
            $shotState.timer = $t
            $t.Add_Tick({
                # 防重入：截图里的 DoEvents 会让定时器再次触发
                if ($shotState.busy) { return }
                $shotState.busy = $true
                try {
                    $shotState.ticks++
                    # 磁盘列表最多等 60 次（约 30 秒）；联接体检最多等 120 次
                    if ($shotState.stage -eq 0) {
                        if ($lvDisk.Items.Count -le 0 -and $shotState.ticks -lt 60) { return }
                        Save-DiskShot $shotMain
                        $shotState.stage = 1
                        $shotState.ticks = 0
                        if ($shotLink) { Switch-DiskTab 'link' } else { $shotState.timer.Stop(); $dlg.Close() }
                    } elseif ($shotState.stage -eq 1) {
                        if (-not $state.linkLoaded -and $shotState.ticks -lt 120) { return }
                        # 自测：选中第一条异常行，顺便验证「还原选中联接」的可用态
                        foreach ($it in $lvLink.Items) {
                            if ("$($it.Tag)" -and "$($it.Tag)" -ne 'ok') { $it.Selected = $true; $lvLink.Select(); break }
                        }
                        Save-DiskShot $shotLink
                        $shotState.ticks = 0
                        if ($shotReg) {
                            $shotState.stage = 2
                            Switch-DiskTab 'reg'
                        } else {
                            $shotState.stage = 3
                            $shotState.timer.Stop(); $dlg.Close()
                        }
                    } elseif ($shotState.stage -eq 2) {
                        if (-not $state.regLoaded -and $shotState.ticks -lt 120) { return }
                        # 自测：有残留时选中第一条，顺便验证「清理选中」的可用态
                        if ($lvReg.Items.Count -gt 0) {
                            $lvReg.Items[0].Selected = $true
                            $lvReg.Select()
                        }
                        Save-DiskShot $shotReg
                        $shotState.stage = 3
                        $shotState.timer.Stop(); $dlg.Close()
                    }
                } catch {
                    Log "DISK CAPTURE ERROR: $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))"
                    try { if ($shotState.timer) { $shotState.timer.Stop() } } catch { }
                    try { $dlg.Close() } catch { }
                } finally {
                    $shotState.busy = $false
                }
            })
            $t.Start()
        })
    }
    [void]$dlg.ShowDialog($form)
    # 对话框关闭后注销上下文：此时若仍有后台读取在跑，回调会因为取不到上下文而直接返回
    $script:healthCtx = $null
    $dlg.Dispose()
}

# 标题栏右侧：空间搬家 + 系统体检 + 设置（Dock Right 自动靠右）
$btnSettingsHost = New-Object System.Windows.Forms.Panel
$btnSettingsHost.Dock = 'Right'
# Host 宽度 = 按钮(4+112+8+112+8+84=328) + 右边距 16 → 设置按钮距窗口右边缘 16px
$btnSettingsHost.Width = 344
$btnSettingsHost.BackColor = $T.Surface
$titleBar.Controls.Add($btnSettingsHost)

# --- 空间搬家按钮 ---
$btnTransfer = New-Btn "⇄ 空间搬家" 'primary' 112
$btnTransfer.Location = New-Object System.Drawing.Point(4, 15)
$btnTransfer.Dock = 'None'
$btnTransfer.Add_Click({ Show-TransferCenterDialog })
$btnSettingsHost.Controls.Add($btnTransfer)

# --- 系统体检按钮（磁盘 + 联接健康 + 注册表残留，只读体检）---
$btnDisk = New-Btn "🩺 系统体检" 'ghost' 112
$btnDisk.Location = New-Object System.Drawing.Point(124, 15)
$btnDisk.Dock = 'None'
$btnDisk.Add_Click({ Show-DiskDialog })
$btnSettingsHost.Controls.Add($btnDisk)

# --- 设置按钮（叠在系统体检右边）---
$btnSettings = New-Btn "⚙ 设置" 'ghost' 84
$btnSettings.Location = New-Object System.Drawing.Point(244, 15)
$btnSettings.Dock = 'None'
$btnSettings.Add_Click({ Show-SettingsDialog })
$btnSettingsHost.Controls.Add($btnSettings)

# 调试自测：AI_CLEANER_CAPTURE=<png> 会自动截两张图（扫描中 / 扫描后）并退出
$capPath = $env:AI_CLEANER_CAPTURE
$autoScan = $env:AI_CLEANER_AUTOSCAN
if ($capPath) {
    Add-Type @"
using System;
using System.Runtime.InteropServices;
public class GuiCap {
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
    function Save-FormShot([string]$path) {
        if ($form.WindowState -ne [System.Windows.Forms.FormWindowState]::Normal) {
            $form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
        }
        $treeItems.Invalidate()
        $treeItems.Update()
        $form.Activate()
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 350
        $h = $form.Handle
        $r = New-Object GuiCap+RECT
        [void][GuiCap]::GetWindowRect($h, [ref]$r)
        $cw = $r.Right - $r.Left
        $ch = $r.Bottom - $r.Top
        $bmp = New-Object System.Drawing.Bitmap($cw, $ch)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $hdc = $g.GetHdc()
        [void][GuiCap]::PrintWindow($h, $hdc, 2)
        $g.ReleaseHdc($hdc)
        $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
        $g.Dispose(); $bmp.Dispose()
        Log "CAPTURED $path ${cw}x${ch} state=$($form.WindowState)"
    }

    $script:capStart = $null
    $script:capDone1 = $false
    $script:capDone2 = $false
    $capTimer = New-Object System.Windows.Forms.Timer
    $capTimer.Interval = 300
    $script:capBusy = $false
    $capTimer.Add_Tick({
        # 防重入：Save-FormShot 里的 DoEvents 会让定时器再次触发。重入的那一次会看到
        # 三个 capDone 都已置位而直接关掉主窗口，后续步骤（如「系统体检」的后台读取）
        # 就失去了主窗口的 worker 定时器，表现为数据一直读不回来。
        if ($script:capBusy) { return }
        $script:capBusy = $true
        try {
            if (-not $script:capStart) { $script:capStart = Get-Date }
            $elapsed = ((Get-Date) - $script:capStart).TotalMilliseconds

            # ① 扫描进行中（验证 disabled/白底类问题）
            if (-not $script:capDone1 -and $elapsed -ge 3000) {
                $script:capDone1 = $true
                Save-FormShot ($capPath -replace '\.png$', '.during.png')
            }
            # ② 扫描完成且已有结果
            if (-not $script:capDone2 -and $null -eq $script:worker -and $treeItems.Nodes.Count -gt 0) {
                $script:capDone2 = $true
                # 自测：滚动到第一个可清理项，验证“已勾选”外观
                foreach ($tn in $treeItems.Nodes) {
                    foreach ($cn in $tn.Nodes) {
                        foreach ($ch in $cn.Nodes) {
                            if ($ch.Tag -is [PSCustomObject] -and $ch.Tag.assessment -eq 'safe') {
                                $ch.EnsureVisible()
                                $treeItems.TopNode = $ch
                                break
                            }
                        }
                    }
                }
                Save-FormShot ($capPath -replace '\.png$', '.after.png')
            }
            # ③ 选中第一项，验证详情卡片渲染
            if (-not $script:capDone3 -and $script:capDone2) {
                $script:capDone3 = $true
                if ($env:AI_CLEANER_TEST_SPLIT) { $leftPanel.Width = [int]$env:AI_CLEANER_TEST_SPLIT }
                if ($env:AI_CLEANER_TEST_FILTER -eq '1') { $btnOnlyRelated.PerformClick() }
                foreach ($tn in $treeItems.Nodes) { $tn.Expand() }
                $target = $null
                foreach ($tn in $treeItems.Nodes) {
                    foreach ($cnod in $tn.Nodes) {
                        foreach ($ch in $cnod.Nodes) {
                            if ($ch.Tag -and $ch.Tag.PSObject.Properties['relatedTo'] -and $ch.Tag.relatedTo) { $target = $ch; break }
                        }
                        if ($target) { break }
                    }
                    if ($target) { break }
                }
                if (-not $target -and $treeItems.Nodes.Count -gt 0 -and $treeItems.Nodes[0].Nodes.Count -gt 0 -and $treeItems.Nodes[0].Nodes[0].Nodes.Count -gt 0) {
                    $target = $treeItems.Nodes[0].Nodes[0].Nodes[0]
                }
                if ($target) { $target.EnsureVisible() }
                $treeItems.SelectedNode = $target
                if ($env:AI_CLEANER_TEST_CHECK -eq '1' -and $target) { Toggle-NodeCheck $target }
                Save-FormShot ($capPath -replace '\.png$', '.detail.png')

                # ④ 自测：渲染深度分析弹窗
                if ($env:AI_CLEANER_TEST_DIALOG -eq '1' -and $target -and $target.Tag.path) {
                    try {
                        $ir = Get-AIToolInsight -Path "$($target.Tag.path)"
                        $script:capDlg = Show-InsightDialog -Title "深度分析 — $($target.Tag.name)" `
                            -Body "$($ir.summary)`r`n`r`n$($ir.detail)" -Path "$($target.Tag.path)" -Modeless
                        [System.Windows.Forms.Application]::DoEvents()
                        Start-Sleep -Milliseconds 300
                        $dh = $script:capDlg.Handle
                        $dr = New-Object GuiCap+RECT
                        [void][GuiCap]::GetWindowRect($dh, [ref]$dr)
                        $dw = $dr.Right - $dr.Left; $dhh = $dr.Bottom - $dr.Top
                        $dbmp = New-Object System.Drawing.Bitmap($dw, $dhh)
                        $dg = [System.Drawing.Graphics]::FromImage($dbmp)
                        $dhdc = $dg.GetHdc()
                        [void][GuiCap]::PrintWindow($dh, $dhdc, 2)
                        $dg.ReleaseHdc($dhdc)
                        $dbmp.Save(($capPath -replace '\.png$', '.dialog.png'), [System.Drawing.Imaging.ImageFormat]::Png)
                        $dg.Dispose(); $dbmp.Dispose()
                        Log "CAPTURED dialog ${dw}x${dhh}"
                        $script:capDlg.Close()
                    } catch {
                        Log "DIALOG CAPTURE ERROR: $($_.Exception.Message)"
                    }
                }

                # ⑤ 自测：渲染操作记录弹窗
                if ($env:AI_CLEANER_TEST_LOG -eq '1') {
                    try {
                        $script:capLog = Show-OperationLog -Modeless
                        [System.Windows.Forms.Application]::DoEvents()
                        Start-Sleep -Milliseconds 300
                        $lh = $script:capLog.Handle
                        $lr = New-Object GuiCap+RECT
                        [void][GuiCap]::GetWindowRect($lh, [ref]$lr)
                        $lw = $lr.Right - $lr.Left; $lhh = $lr.Bottom - $lr.Top
                        $lbmp = New-Object System.Drawing.Bitmap($lw, $lhh)
                        $lg2 = [System.Drawing.Graphics]::FromImage($lbmp)
                        $lhdc = $lg2.GetHdc()
                        [void][GuiCap]::PrintWindow($lh, $lhdc, 2)
                        $lg2.ReleaseHdc($lhdc)
                        $lbmp.Save(($capPath -replace '\.png$', '.oplog.png'), [System.Drawing.Imaging.ImageFormat]::Png)
                        $lg2.Dispose(); $lbmp.Dispose()
                        Log "CAPTURED oplog ${lw}x${lhh}"
                        $script:capLog.Close()
                    } catch {
                        Log "OPLOG CAPTURE ERROR: $($_.Exception.Message)"
                    }
                }
                # ⑥ 自测：渲染设置对话框（内部自动截图并关闭），随后渲染关于我们 / 空间搬家对话框
                if ($env:AI_CLEANER_TEST_SETTINGS -eq '1') {
                    try { Show-SettingsDialog } catch { Log "SETTINGS DIALOG ERROR: $($_.Exception.Message)" }
                    if ($env:AI_CLEANER_SHOT_ABOUT) {
                        try { Show-AboutDialog } catch { Log "ABOUT DIALOG ERROR: $($_.Exception.Message)" }
                    }
                    if ($env:AI_CLEANER_SHOT_TRANSFER) {
                        try { Show-TransferDialog } catch { Log "TRANSFER DIALOG ERROR: $($_.Exception.Message)" }
                    }
                    # 自测：模拟手动点「检测更新」（非静默），验证无更新时会弹出提示框
                    if ($env:AI_CLEANER_TEST_UPDATE -eq '1') {
                        try { Invoke-UpdateCheck } catch { Log "UPDATE CHECK ERROR: $($_.Exception.Message)" }
                    }
                }
                # ⑦ 自测：渲染「磁盘」对话框（内部等数据就绪后截图并关闭）
                if ($env:AI_CLEANER_TEST_DISK -eq '1') {
                    try { Show-DiskDialog } catch { Log "DISK DIALOG ERROR: $($_.Exception.Message)" }
                }
                # ⑧ 自测：渲染规则/技能/文档体检弹窗（AI_CLEANER_TEST_COMPANION=rules|skills|docs）
                if ($env:AI_CLEANER_TEST_COMPANION) {
                    try {
                        $toolNode = $null
                        foreach ($ctn in $lstTools.Nodes) {
                            foreach ($tn in $ctn.Nodes) {
                                if ($tn.Tag -is [hashtable] -and $tn.Tag.toolId) { $toolNode = $tn; break }
                            }
                            if ($toolNode) { break }
                        }
                        if ($toolNode) {
                            $lstTools.SelectedNode = $toolNode
                            $script:capCompanion = Show-CompanionDialog -Tab $env:AI_CLEANER_TEST_COMPANION -Modeless
                            [System.Windows.Forms.Application]::DoEvents()
                            Start-Sleep -Milliseconds 400
                            $ch2 = $script:capCompanion.Handle
                            $cr2 = New-Object GuiCap+RECT
                            [void][GuiCap]::GetWindowRect($ch2, [ref]$cr2)
                            $cw2 = $cr2.Right - $cr2.Left; $chh2 = $cr2.Bottom - $cr2.Top
                            $cbmp = New-Object System.Drawing.Bitmap($cw2, $chh2)
                            $cg = [System.Drawing.Graphics]::FromImage($cbmp)
                            $chdc2 = $cg.GetHdc()
                            [void][GuiCap]::PrintWindow($ch2, $chdc2, 2)
                            $cg.ReleaseHdc($chdc2)
                            $cbmp.Save(($capPath -replace '\.png$', '.companion.png'), [System.Drawing.Imaging.ImageFormat]::Png)
                            $cg.Dispose(); $cbmp.Dispose()
                            Log "CAPTURED companion ${cw2}x${chh2}"
                            $script:capCompanion.Close()
                        } else { Log "COMPANION SKIP: no tool node" }
                    } catch {
                        Log "COMPANION CAPTURE ERROR: $($_.Exception.Message)"
                        Log "COMPANION AT: $($_.InvocationInfo.PositionMessage)"
                        Log "COMPANION STACK: $($_.Exception.ToString())"
                        $ie = $_.Exception.InnerException
                        while ($ie) { Log "COMPANION INNER: $($ie.ToString())"; $ie = $ie.InnerException }
                    }
                }
                # ⑨ 自测：渲染常用 Skill 推荐弹窗
                if ($env:AI_CLEANER_TEST_SKILLS -eq '1') {
                    try {
                        $script:capSkills = Show-SkillsDialog -Modeless
                        [System.Windows.Forms.Application]::DoEvents()
                        Start-Sleep -Milliseconds 400
                        $sh = $script:capSkills.Handle
                        $sr = New-Object GuiCap+RECT
                        [void][GuiCap]::GetWindowRect($sh, [ref]$sr)
                        $sw = $sr.Right - $sr.Left; $shh = $sr.Bottom - $sr.Top
                        $sbmp = New-Object System.Drawing.Bitmap($sw, $shh)
                        $sg = [System.Drawing.Graphics]::FromImage($sbmp)
                        $shdc = $sg.GetHdc()
                        [void][GuiCap]::PrintWindow($sh, $shdc, 2)
                        $sg.ReleaseHdc($shdc)
                        $sbmp.Save(($capPath -replace '\.png$', '.skills.png'), [System.Drawing.Imaging.ImageFormat]::Png)
                        $sg.Dispose(); $sbmp.Dispose()
                        Log "CAPTURED skills ${sw}x${shh}"
                        $script:capSkills.Close()
                    } catch {
                        Log "SKILLS CAPTURE ERROR: $($_.Exception.Message)"
                    }
                }
                # ⑩ 自测：弹出工具行操作菜单并截图（验证深色菜单渲染与项状态）
                if ($env:AI_CLEANER_TEST_TOOLMENU -eq '1') {
                    try {
                        $menuNode = $null
                        foreach ($ctn in $lstTools.Nodes) {
                            foreach ($tn in $ctn.Nodes) {
                                if ($tn.Tag -is [hashtable] -and $tn.Tag.installed) { $menuNode = $tn; break }
                            }
                            if ($menuNode) { break }
                        }
                        if ($menuNode) {
                            $lstTools.SelectedNode = $menuNode
                            $script:suppressSelectUntil = [DateTime]::MinValue
                            $menuTools.Show($lstTools, (New-Object System.Drawing.Point(200, 240)))
                            [System.Windows.Forms.Application]::DoEvents()
                            Start-Sleep -Milliseconds 400
                            [void][System.Windows.Forms.Application]::DoEvents()
                            # ContextMenuStrip 是分层窗口，PrintWindow 只能打到未合成层（拍出来全白失真）；
                            # 直接拍菜单所在的真实屏幕区域（含周边上下文，便于核对菜单是否真的弹出）
                            $mh = $menuTools.Handle
                            $mr2 = New-Object GuiCap+RECT
                            [void][GuiCap]::GetWindowRect($mh, [ref]$mr2)
                            $mw2 = $mr2.Right - $mr2.Left; $mh2 = $mr2.Bottom - $mr2.Top
                            $shotW = [Math]::Min($mw2 + 160, [System.Windows.Forms.Screen]::PrimaryScreen.Bounds.Width - $mr2.Left)
                            $shotH = [Math]::Min($mh2 + 160, [System.Windows.Forms.Screen]::PrimaryScreen.Bounds.Height - $mr2.Top)
                            if ($shotW -lt 50 -or $shotH -lt 50) { $shotW = $mw2; $shotH = $mh2 }
                            $mbmp = New-Object System.Drawing.Bitmap($shotW, $shotH)
                            $mg = [System.Drawing.Graphics]::FromImage($mbmp)
                            $mg.CopyFromScreen($mr2.Left, $mr2.Top, 0, 0, $mbmp.Size)
                            $mbmp.Save(($capPath -replace '\.png$', '.toolmenu.png'), [System.Drawing.Imaging.ImageFormat]::Png)
                            $mg.Dispose(); $mbmp.Dispose()
                            Log "CAPTURED toolmenu ${mw2}x${mh2} at ($($mr2.Left),$($mr2.Top)) shot=${shotW}x${shotH}"
                            $menuTools.Close()
                        } else { Log "TOOLMENU SKIP: no installed tool node" }
                    } catch {
                        Log "TOOLMENU CAPTURE ERROR: $($_.Exception.Message)"
                    }
                }
            }
            # ⑥ 自测：迁移中心（AI_CLEANER_TEST_TC=pick|plan|run|fail|result，截 AI_CLEANER_TC_SHOT 后关闭弹窗）
            # 必须等主链三张图完成后才执行；tcDemoDone 保证只跑一次（capDone3 后每个 tick 都会进这里）
            if ($env:AI_CLEANER_TEST_TC -and $script:capDone3 -and -not $script:tcDemoDone) {
                $script:tcDemoDone = $true
                try {
                    Show-TransferCenterDialog -FilterToolId "$autoScan"
                    Log "CAPTURED tc $($env:AI_CLEANER_TEST_TC)"
                } catch {
                    Log "TC DEMO ERROR: $($_.Exception.Message)"
                }
            }
            if (($script:capDone1 -and $script:capDone2 -and $script:capDone3) -or $elapsed -gt 150000) {
                $capTimer.Stop()
                $form.Close()
            }
        } catch {
            Log "CAPTURE ERROR: $($_.Exception.Message)"
            $capTimer.Stop(); $form.Close()
        } finally {
            $script:capBusy = $false
        }
    })
    $null = $form.Add_Shown({
        if ($autoScan) { Start-Scan @($autoScan) }
        $capTimer.Start()
    })
}

Log "Step 2: ShowDialog"
# 自测钩子：强制主题（在 ShowDialog 前应用，截图模式也生效）
if ($env:AI_CLEANER_THEME) { [void](Apply-Theme $env:AI_CLEANER_THEME) }
# 正常启动钩子：按设置自动扫描 + 静默检测更新（自测模式由上面自己的 Shown 处理）
if (-not $capPath -and -not $script:shownHookAttached) {
    $null = $form.Add_Shown({
        try {
            # 自测：模拟手动点「检测更新」（非静默），验证无更新时会弹出提示框
            if ($env:AI_CLEANER_TEST_UPDATE -eq '1') { Invoke-UpdateCheck; return }
            if ($script:Settings.autoScanOnStart -and -not $autoScan) { Start-Scan @() }
            elseif ($script:Settings.checkUpdateOnStart) { Invoke-UpdateCheck -Silent }
            # 工具库检查独立排队：Start-BgTask 全局单任务，等版本更新/自动扫描完成后再执行
            # （不用 workerTimer 轮询——它在 worker 空闲时是停止状态；PowerShell 事件脚本块
            #  不捕获局部变量，重试计数必须放脚本作用域）
            if ($script:Settings.checkToolDbOnStart) {
                $script:toolDbRetries = 0
                $script:toolDbQueue = New-Object System.Windows.Forms.Timer
                $script:toolDbQueue.Interval = 2000
                $script:toolDbQueue.Add_Tick({
                    try {
                        if ($script:worker) {
                            $script:toolDbRetries++
                            if ($script:toolDbRetries -gt 90) { $script:toolDbQueue.Stop() }
                            return
                        }
                        $script:toolDbQueue.Stop()
                        Invoke-ToolDbCheck -Silent
                    } catch {
                        Log "toolDb queue error: $($_.Exception.Message)"
                        try { $script:toolDbQueue.Stop() } catch { }
                    }
                })
                $script:toolDbQueue.Start()
            }
        } catch { }
    })
    $script:shownHookAttached = $true
}

# --- 最后一道保险：强制归位到主屏中心（防止上次关在屏幕外/最小化） ---
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
if ($form.WindowState -ne [System.Windows.Forms.FormWindowState]::Normal) {
    $form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
}
# 额外防止：如果窗口左上角在负坐标或超出所有屏幕边界 → 强制归位
try {
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    if ($form.Left -lt -$form.Width -or $form.Top -lt -$form.Height -or
        $form.Left -gt ($wa.Right + $form.Width) -or $form.Top -gt ($wa.Bottom + $form.Height)) {
        $form.Location = New-Object System.Drawing.Point(
            [Math]::Max(0, ($wa.Width - $form.Width) / 2 + $wa.Left),
            [Math]::Max(0, ($wa.Height - $form.Height) / 2 + $wa.Top))
        Log "窗口位置异常（可能在屏幕外），已强制归位"
    }
} catch { }

# --- FormClosing：彻底清理后台 Worker / Timer ---
# 注意：Mutex 由 C# Launcher 全程持有并负责跨版本互斥，GUI 不持有 Mutex
$form.Add_FormClosing({
    Log "FormClosing 开始清理…"
    try {
        # 1. 停后台 Worker（扫描/清理/转移）
        if ($script:worker) {
            $script:workerCanceled = $true
            try { [void]$script:worker.PS.BeginStop($null, $null) }
            catch { try { $script:worker.PS.Stop() } catch { } }
            try { $script:worker.PS.Dispose() } catch { }
            $script:worker = $null
        }
        # 2. 停 Timer
        if ($script:workerTimer) { $script:workerTimer.Stop() }
    } catch { }
    Log "FormClosing 清理完成"
})

[void]$form.ShowDialog()
Log "Step 3: ShowDialog returned"

} catch {
    Log "ERROR: $($_.Exception.Message)"
    Log "Stack: $($_.ScriptStackTrace)"
    try {
        [System.Windows.Forms.MessageBox]::Show("GUI 出错：$($_.Exception.Message)", "错误",
            [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
    } catch {}
} finally {
    if ($script:worker) { try { $script:worker.PS.Stop() } catch {} }
    Log "=== GUI End ==="
}
