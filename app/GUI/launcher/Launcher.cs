using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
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

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }
}

class SplashForm : Form
{
    string status = "正在启动，请稍候…";
    int phase = 0;
    Timer anim;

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
        try
        {
            using (var path = RoundedRect(new Rectangle(0, 0, Width, Height), 16))
                Region = new Region(path);
        }
        catch { }

        anim = new Timer();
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

        // 品牌方块
        var logo = new Rectangle(40, 44, 64, 64);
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

        using (var f = new Font(PickFont(), 19, FontStyle.Bold))
        using (var tb = new SolidBrush(Color.FromArgb(238, 240, 246)))
            g.DrawString("AI SpaceKeeper", f, tb, 124, 46);

        using (var f = new Font(PickFont(), 9.5f))
        using (var tb = new SolidBrush(Color.FromArgb(140, 145, 158)))
            g.DrawString("AI 空间管家 · AI 工具空间管理 · 绿色免安装版", f, tb, 126, 78);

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

    [STAThread]
    static void Main()
    {
        Application.EnableVisualStyles();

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

        string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),
                                 @"System32\WindowsPowerShell\v1.0\powershell.exe");
        if (!File.Exists(ps)) ps = "powershell.exe";

        var psi = new ProcessStartInfo(ps, "-NoProfile -STA -ExecutionPolicy Bypass -File \"" + script + "\"");
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;      // 关键：子进程完全没有控制台窗口
        psi.WorkingDirectory = dir;

        Process proc;
        try { proc = Process.Start(psi); }
        catch (Exception ex)
        {
            splash.SetStatus("启动失败：" + ex.Message);
            MessageBox.Show("无法启动 PowerShell：\n" + ex.Message, "AI SpaceKeeper", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return;
        }

        var sw = Stopwatch.StartNew();
        var poll = new Timer();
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
                    var t = new Timer(); t.Interval = 1800;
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
                splash.Close();
            }
        };
        poll.Start();

        Application.Run(splash);
    }

    static IntPtr FindWindowPrefix(string prefix, uint pid)
    {
        IntPtr result = IntPtr.Zero;
        Native.EnumWindows(delegate(IntPtr h, IntPtr l)
        {
            if (!Native.IsWindowVisible(h)) return true;
            uint wpid;
            Native.GetWindowThreadProcessId(h, out wpid);
            if (wpid != pid) return true;       // 只认自己拉起的子进程窗口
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
