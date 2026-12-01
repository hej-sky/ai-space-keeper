using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

// AI SpaceKeeper 启动器：原生 WinExe（无控制台窗口），先显示启动画面，再以隐藏方式拉起 PowerShell GUI
static class Native
{
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, StringBuilder text, int max);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);
    [DllImport("user32.dll")] public static extern bool ReleaseCapture();
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hWnd, int msg, int wParam, int lParam);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    // Job Object：启动器死了 OS 自动杀掉所有子进程（含硬杀 taskkill）
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr CreateJobObject(IntPtr lpJobAttributes, string lpName);
    [DllImport("kernel32.dll", SetLastError = true)] public static extern bool SetInformationJobObject(IntPtr hJob, JobObjectInfoType JobObjectInformationClass, IntPtr lpJobObjectInformation, uint cbJobObjectInformationLength);
    [DllImport("kernel32.dll", SetLastError = true)] public static extern bool AssignProcessToJobObject(IntPtr hJob, IntPtr hProcess);
    [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr hObject);

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }

    public enum JobObjectInfoType { BasicLimitInformation = 2, ExtendedLimitInformation = 9 }

    [StructLayout(LayoutKind.Sequential)]
    public struct IO_COUNTERS
    {
        public ulong ReadOperationCount, WriteOperationCount, OtherOperationCount;
        public ulong ReadTransferCount, WriteTransferCount, OtherTransferCount;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct JOBOBJECT_BASIC_LIMIT_INFORMATION
    {
        public long PerProcessUserTimeLimit, PerJobUserTimeLimit;
        public uint LimitFlags;
        public IntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
        public uint ActiveProcessLimit;
        public long Affinity;
        public uint PriorityClass, SchedulingClass;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct JOBOBJECT_EXTENDED_LIMIT_INFORMATION
    {
        public JOBOBJECT_BASIC_LIMIT_INFORMATION BasicLimitInformation;
        public IO_COUNTERS IoInfo;
        public IntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed;
    }
}

class SplashForm : Form
{
    string status = "正在启动，请稍候…";
    int phase = 0;
    Image brandImage = null;
    System.Windows.Forms.Timer anim;

    public SplashForm()
    {
        FormBorderStyle = FormBorderStyle.None;
        StartPosition = FormStartPosition.CenterScreen;
        Size = new Size(560, 300);
        BackColor = Color.FromArgb(20, 20, 26);
        DoubleBuffered = true;
        ShowInTaskbar = false;
        Text = "AI SpaceKeeper 启动中";
        TopMost = true;
        try { this.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
        // 启动画面品牌图标：优先使用与 exe 同目录的 ico，缺失时退回 exe 内嵌图标
        try
        {
            string ico = System.IO.Path.Combine(Application.StartupPath, "AI-SpaceKeeper.ico");
            brandImage = System.IO.File.Exists(ico)
                ? System.Drawing.Image.FromFile(ico)
                : System.Drawing.Icon.ExtractAssociatedIcon(Application.ExecutablePath).ToBitmap();
        }
        catch { }
        FormClosed += delegate { if (brandImage != null) { brandImage.Dispose(); brandImage = null; } };
        try
        {
            using (var path = RoundedRect(new Rectangle(0, 0, Width, Height), 16))
                Region = new Region(path);
        }
        catch { }

        anim = new System.Windows.Forms.Timer();
        anim.Interval = 55;
        anim.Tick += delegate { phase = (phase + 1) % 24; Invalidate(); };
        anim.Start();

        MouseDown += delegate(object s, MouseEventArgs e)
        {
            if (e.Button == MouseButtons.Left)
            {
                Native.ReleaseCapture();
                Native.SendMessage(Handle, 0xA1, 0x2, 0);
            }
        };
    }

    static GraphicsPath RoundedRect(Rectangle r, int radius)
    {
        var p = new GraphicsPath();
        int d = radius * 2;
        p.AddArc(r.X, r.Y, d, d, 180, 90);
        p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }

    public void SetStatus(string s) { status = s; Invalidate(); }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;

        using (var bg = new LinearGradientBrush(new Rectangle(0, 0, Width, Height),
                   Color.FromArgb(30, 30, 38), Color.FromArgb(17, 17, 22), 45f))
            g.FillRectangle(bg, ClientRectangle);

        // 品牌图标（使用实际应用图标，避免启动画面与 exe 图标不一致）
        var logo = new Rectangle(40, 44, 64, 64);
        if (brandImage != null)
        {
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.DrawImage(brandImage, logo);
        }
        else
        {
            using (var lp = RoundedRect(logo, 16))
            using (var lg = new LinearGradientBrush(logo, Color.FromArgb(110, 168, 254), Color.FromArgb(64, 116, 210), 45f))
            {
                g.FillPath(lg, lp);
            }
            using (var f = new Font("Segoe UI", 21, FontStyle.Bold))
            using (var tb = new SolidBrush(Color.White))
            {
                var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
                g.DrawString("AI", f, tb, logo, sf);
            }
        }

        using (var f = new Font(PickFont(), 19, FontStyle.Bold))
        using (var tb = new SolidBrush(Color.FromArgb(238, 240, 246)))
            g.DrawString("AI SpaceKeeper", f, tb, 124, 42);

        using (var f = new Font(PickFont(), 9.5f))
        using (var tb = new SolidBrush(Color.FromArgb(140, 145, 158)))
            g.DrawString("AI 空间管家 · AI 工具空间管理 · 绿色免安装版", f, tb, 126, 84);  // 与 19pt 标题（行高约25px）留足 17px 间隙

        using (var pen = new Pen(Color.FromArgb(46, 46, 56)))
            g.DrawLine(pen, 40, 132, Width - 40, 132);

        using (var f = new Font(PickFont(), 10))
        using (var tb = new SolidBrush(Color.FromArgb(176, 182, 196)))
            g.DrawString(status, f, tb, 40, 150);

        // 三点动画
        for (int i = 0; i < 3; i++)
        {
            int active = phase % 12 / 4;
            var c = i == active ? Color.FromArgb(110, 168, 254) : Color.FromArgb(64, 64, 78);
            using (var b = new SolidBrush(c))
                g.FillEllipse(b, 42 + i * 18, 182, 9, 9);
        }

        // 底部进度条
        var track = new Rectangle(40, 220, Width - 80, 4);
        using (var tp = RoundedRect(track, 2))
        using (var tb2 = new SolidBrush(Color.FromArgb(38, 38, 48)))
            g.FillPath(tb2, tp);

        int bw = (int)(track.Width * 0.32);
        int bx = track.X + (int)((track.Width - bw) * (phase / 23.0));
        var bar = new Rectangle(bx, track.Y, bw, 4);
        using (var bp = RoundedRect(bar, 2))
        using (var bg2 = new LinearGradientBrush(new Rectangle(bar.X, bar.Y, Math.Max(bar.Width, 2), 4),
                    Color.FromArgb(110, 168, 254), Color.FromArgb(72, 128, 214), 0f))
            g.FillPath(bg2, bp);

        using (var f = new Font(PickFont(), 8.5f))
        using (var tb = new SolidBrush(Color.FromArgb(96, 100, 112)))
            g.DrawString("首次启动加载模块约 1-2 秒；清理内容会先进入回收站", f, tb, 40, 250);
    }

    static string PickFont()
    {
        using (var test = new FontFamily("Microsoft YaHei UI"))
            return "Microsoft YaHei UI";
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing && anim != null) anim.Dispose();
        base.Dispose(disposing);
    }
}

static class Program
{
    static IntPtr foundMain = IntPtr.Zero;
    // 全局唯一互斥量名：旧版/新版 Tauri 共用，保证整个产品任意时刻只允许一个实例
    const string MutexName = "Global\\AI_SpaceKeeper_SingleInstance_v2";

    [STAThread]
    static void Main()
    {
        Application.EnableVisualStyles();

        // --- 单实例检测 ---
        bool createdNew;
        var mutex = new Mutex(true, MutexName, out createdNew);
        if (!createdNew)
        {
            // 已有实例在运行，找到它的主窗口并激活到前台
            var hwnd = FindExistingMainWindow();
            if (hwnd != IntPtr.Zero)
            {
                Native.ShowWindow(hwnd, 9);          // SW_RESTORE
                Native.SetForegroundWindow(hwnd);
            }
            else
            {
                // Mutex 被占但找不到可见窗口：多半是残留实例的窗口在屏幕外/不可见
                MessageBox.Show(
                    "AI SpaceKeeper 已有一个实例在运行，但其窗口不可见。\n\n" +
                    "请结束已运行的实例后再启动：\n" +
                    "任务管理器 → 找到 AI-SpaceKeeper / Windows PowerShell 进程 → 结束任务",
                    "AI SpaceKeeper", MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
            mutex.Dispose();
            return;
        }

        IntPtr jobHandle = IntPtr.Zero;
        try
        {
            string dir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
            string script = Path.Combine(Path.Combine(dir, "GUI"), "AI-SpaceKeeper-GUI.ps1");
            if (!File.Exists(script))
            {
                MessageBox.Show("找不到 GUI\\AI-SpaceKeeper-GUI.ps1\n请确认 AI-SpaceKeeper.exe 与 GUI 目录在同一文件夹。\n\n" + script,
                    "AI SpaceKeeper", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return;
            }

            var splash = new SplashForm();
            splash.Show();
            Application.DoEvents();

            // 创建一个完全隐藏的常驻窗口 — 让启动器进程有主窗口标题（任务管理器可见），
            // 同时保持 Application.Run 消息循环活着，直到 GUI 子进程退出
            var host = new Form();
            // 标题【不能】以 "AI SpaceKeeper" 开头：FindExistingMainWindow 按
            // StartsWith("AI SpaceKeeper") 找已运行的主窗口，若 host 同名，
            // 第二实例会去"激活"这个藏在屏幕外的 1x1 隐形窗口 → 用户什么都看不到
            host.Text = "aisk-host-bg";
            host.ShowInTaskbar = false;
            host.WindowState = FormWindowState.Minimized;
            host.FormBorderStyle = FormBorderStyle.None;
            host.StartPosition = FormStartPosition.Manual;
            host.Location = new Point(-32000, -32000);
            host.Size = new Size(1, 1);
            host.Show();

            string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),
                                     @"System32\WindowsPowerShell\v1.0\powershell.exe");
            if (!File.Exists(ps)) ps = "powershell.exe";

            var psi = new ProcessStartInfo(ps, "-NoProfile -STA -ExecutionPolicy Bypass -File \"" + script + "\"");
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.WorkingDirectory = dir;

            Process proc;
            try { proc = Process.Start(psi); }
            catch (Exception ex)
            {
                splash.SetStatus("启动失败：" + ex.Message);
                MessageBox.Show("无法启动 PowerShell：\n" + ex.Message, "AI SpaceKeeper", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return;
            }

            // 把 GUI 子进程加入 Job Object，标记 KillOnJobClose
            // → 启动器不管怎么死（正常关 / taskkill / 崩溃 / 关机），OS 都自动杀掉 GUI 子进程
            if (jobHandle == IntPtr.Zero) jobHandle = Native.CreateJobObject(IntPtr.Zero, "AI_SpaceKeeper_Job_v1");
            if (jobHandle != IntPtr.Zero)
            {
                var info = new Native.JOBOBJECT_EXTENDED_LIMIT_INFORMATION();
                info.BasicLimitInformation.LimitFlags = 0x2000; // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
                int size = Marshal.SizeOf(info);
                IntPtr ptr = Marshal.AllocHGlobal(size);
                try
                {
                    Marshal.StructureToPtr(info, ptr, false);
                    Native.SetInformationJobObject(jobHandle, Native.JobObjectInfoType.ExtendedLimitInformation, ptr, (uint)size);
                }
                finally { Marshal.FreeHGlobal(ptr); }
                // 加入子进程（若子进程已属于其他 Job 会失败，忽略即可）
                try { Native.AssignProcessToJobObject(jobHandle, proc.Handle); } catch { }
            }

            var sw = Stopwatch.StartNew();
            var poll = new System.Windows.Forms.Timer();
            poll.Interval = 250;
            poll.Tick += delegate
            {
                if (sw.Elapsed.TotalSeconds > 45)
                {
                    poll.Stop();
                    splash.Close();
                    return;
                }
                if (proc == null) return;
                try
                {
                    if (proc.HasExited)
                    {
                        poll.Stop();
                        splash.SetStatus("启动失败，请查看 GUI\\gui-debug.log");
                        var t = new System.Windows.Forms.Timer(); t.Interval = 1800;
                        t.Tick += delegate { t.Stop(); splash.Close(); };
                        t.Start();
                        return;
                    }
                }
                catch { }

                if (foundMain == IntPtr.Zero && proc != null)
                    foundMain = FindWindowPrefix("AI SpaceKeeper", (uint)proc.Id);
                if (foundMain != IntPtr.Zero)
                {
                    poll.Stop();
                    try { poll.Dispose(); } catch { }
                    // Splash 彻底关闭，让 host 成为启动器进程的唯一主窗口
                    // Application.Run() 无参会继续挂在 host 上（host Visible=false 但 Handle 存在）
                    splash.Close();
                }
            };
            poll.Start();

            // GUI 子进程退出时，启动器也自动退出（这样任务管理器里不会残留）
            proc.EnableRaisingEvents = true;
            proc.Exited += delegate
            {
                // Exited 在后台线程触发，用 host（常驻窗口）BeginInvoke 切回 UI 线程
                try { host.BeginInvoke(new Action(() => { Application.Exit(); })); }
                catch { Application.Exit(); }
            };

            // Splash 被关（启动失败场景）也要退出
            splash.FormClosed += delegate
            {
                try { poll.Stop(); } catch { }
                try { poll.Dispose(); } catch { }
                // 但启动失败不立即退出 — 等 proc.Exited（如果 proc 还活着）
            };

            // Application.Run(host) — 明确挂在常驻隐藏窗口上
            // host 不 Close 就永远活着；proc.Exited 时 Application.Exit() 触发 finally 清理
            Application.Run(host);
        }
        finally
        {
            try { mutex.ReleaseMutex(); } catch { }
            mutex.Dispose();
            if (jobHandle != IntPtr.Zero)
            {
                try { Native.CloseHandle(jobHandle); } catch { }
            }
        }
    }

    /// <summary>枚举所有窗口，找标题以 "AI SpaceKeeper" 开头的可见主窗口（任何进程）
    /// 且必须有合理尺寸（宽高 >= 300），排除隐形/占位窗口</summary>
    static IntPtr FindExistingMainWindow()
    {
        IntPtr result = IntPtr.Zero;
        Native.EnumWindows(delegate(IntPtr h, IntPtr l)
        {
            if (!Native.IsWindowVisible(h)) return true;
            Native.RECT wr;
            Native.GetWindowRect(h, out wr);
            if (wr.Right - wr.Left < 300 || wr.Bottom - wr.Top < 200) return true;  // 太小 = 隐形占位窗口
            var sb = new StringBuilder(512);
            Native.GetWindowText(h, sb, sb.Capacity);
            string t = sb.ToString();
            if (t.StartsWith("AI SpaceKeeper", StringComparison.Ordinal))
            {
                result = h;
                return false;
            }
            return true;
        }, IntPtr.Zero);
        return result;
    }

    static IntPtr FindWindowPrefix(string prefix, uint pid)
    {
        IntPtr result = IntPtr.Zero;
        Native.EnumWindows(delegate(IntPtr h, IntPtr l)
        {
            if (!Native.IsWindowVisible(h)) return true;
            uint wpid;
            Native.GetWindowThreadProcessId(h, out wpid);
            if (wpid != pid) return true;
            var sb = new StringBuilder(512);
            Native.GetWindowText(h, sb, sb.Capacity);
            string t = sb.ToString();
            if (t.StartsWith(prefix, StringComparison.Ordinal))
            {
                result = h;
                return false;
            }
            return true;
        }, IntPtr.Zero);
        return result;
    }
}
