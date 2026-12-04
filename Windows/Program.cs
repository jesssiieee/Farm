using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;

namespace Farm;

static class Program
{
    [STAThread]
    static void Main()
    {
        ApplicationConfiguration.Initialize();
        Application.Run(new FarmContext());
    }
}

sealed class FarmContext : ApplicationContext
{
    private readonly NotifyIcon tray;
    private readonly FarmWindow window;
    private readonly System.Windows.Forms.Timer timer = new() { Interval = 5000 };
    private readonly UsageReader reader = new();
    private Icon? icon;
    private DateTimeOffset? latest;
    private bool refreshing;

    public FarmContext()
    {
        window = new FarmWindow();
        var menu = new ContextMenuStrip();
        menu.Items.Add("열기", null, (_, _) => ShowWindow());
        menu.Items.Add("종료", null, (_, _) => ExitThread());
        tray = new NotifyIcon { Text = "Farm", Visible = true, ContextMenuStrip = menu };
        tray.MouseClick += (_, e) => { if (e.Button == MouseButtons.Left) ShowWindow(); };
        timer.Tick += async (_, _) => await Refresh();
        timer.Start();
        _ = Refresh();
    }

    private void ShowWindow()
    {
        if (window.Visible) { window.Hide(); return; }
        var area = Screen.FromPoint(Cursor.Position).WorkingArea;
        window.Location = new Point(Math.Max(area.Left, area.Right - window.Width - 12),
                                    Math.Max(area.Top, area.Bottom - window.Height - 12));
        window.Show();
        window.Activate();
    }

    private async Task Refresh()
    {
        if (refreshing) return;
        refreshing = true;
        try
        {
            var snapshot = await Task.Run(reader.Read);
            if (window.IsDisposed) return;
            window.SetUsage(snapshot);
            var today = snapshot.Days.GetValueOrDefault(DateOnly.FromDateTime(DateTime.Now));
            var level = today switch { 0 => 0, < 100000 => 1, < 500000 => 2, < 1000000 => 3, _ => 4 };
            var next = CreateIcon(level);
            tray.Icon = next;
            icon?.Dispose();
            icon = next;
            tray.Text = $"Farm · 오늘 {today:N0} 토큰";
            if (latest is not null && snapshot.Latest > latest)
                window.HighlightUpdate();
            latest = snapshot.Latest;
        }
        finally { refreshing = false; }
    }

    private static Icon CreateIcon(int level)
    {
        using var bitmap = new Bitmap(32, 32);
        using var graphics = Graphics.FromImage(bitmap);
        graphics.SmoothingMode = SmoothingMode.AntiAlias;
        using var pen = new Pen(Color.ForestGreen, 3);
        using var brush = new SolidBrush(Color.ForestGreen);
        if (level == 0) graphics.FillEllipse(brush, 11, 19, 10, 7);
        else
        {
            graphics.DrawLine(pen, 16, 27, 16, 8);
            graphics.FillEllipse(brush, 6, 13, 10, 7);
            if (level >= 2) graphics.FillEllipse(brush, 16, 8, 10, 7);
            if (level >= 3) graphics.FillEllipse(brush, 4, 21, 10, 6);
            if (level >= 4) graphics.FillEllipse(brush, 18, 20, 10, 6);
        }
        var handle = bitmap.GetHicon();
        try { using var temp = Icon.FromHandle(handle); return (Icon)temp.Clone(); }
        finally { DestroyIcon(handle); }
    }

    [DllImport("user32.dll")]
    private static extern bool DestroyIcon(IntPtr handle);

    protected override void ExitThreadCore()
    {
        timer.Stop();
        tray.Visible = false;
        tray.Dispose();
        icon?.Dispose();
        window.Dispose();
        base.ExitThreadCore();
    }
}

sealed class FarmWindow : Form
{
    private readonly Label summary = new() { AutoSize = true, Font = new Font(SystemFonts.MessageBoxFont.FontFamily, 17, FontStyle.Bold) };
    private readonly Label detail = new() { AutoSize = true };
    private readonly Label selected = new() { AutoSize = true };
    private readonly FlowLayoutPanel grid = new() { AutoScroll = true, Width = 410, Height = 145, WrapContents = false };
    private readonly ComboBox metric = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 200 };
    private readonly Button range = new() { AutoSize = true, Text = "1년 보기" };
    private readonly ToolTip tips = new();
    private UsageSnapshot usage = new();
    private bool year;

    public FarmWindow()
    {
        Text = "Farm";
        ClientSize = new Size(450, 340);
        FormBorderStyle = FormBorderStyle.FixedToolWindow;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        var layout = new FlowLayoutPanel { Dock = DockStyle.Fill, FlowDirection = FlowDirection.TopDown, Padding = new Padding(14), WrapContents = false, AutoScroll = true };
        metric.Items.AddRange(new object[] { "오늘 토큰", "5시간 사용량", "주간 사용량" });
        metric.SelectedIndex = 0;
        metric.SelectedIndexChanged += (_, _) => UpdateSummary();
        range.Click += (_, _) => { year = !year; range.Text = year ? "4주 보기" : "1년 보기"; UpdateGrid(); };
        var quit = new Button { Text = "Farm 종료", AutoSize = true };
        quit.Click += (_, _) => Application.Exit();
        layout.Controls.AddRange(new Control[] { metric, summary, detail, range, grid, selected, quit });
        Controls.Add(layout);
        Deactivate += (_, _) => Hide();
        FormClosing += (_, e) => { if (e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); } };
    }

    public void SetUsage(UsageSnapshot snapshot)
    {
        usage = snapshot;
        UpdateSummary();
        UpdateGrid();
    }

    public void HighlightUpdate() => detail.Text = "새 사용량이 기록됐어요";

    private void UpdateSummary()
    {
        if (!usage.HasSource) { summary.Text = "Codex 기록을 찾을 수 없어요"; detail.Text = ""; return; }
        if (metric.SelectedIndex == 0)
        {
            summary.Text = $"{usage.Days.GetValueOrDefault(DateOnly.FromDateTime(DateTime.Now)):N0} 토큰";
            detail.Text = "오늘 사용량";
            return;
        }
        var period = metric.SelectedIndex == 1 ? 300 : 10080;
        if (!usage.Limits.TryGetValue(period, out var reading))
        {
            summary.Text = "사용률 기록이 없어요";
            detail.Text = "";
        }
        else if (reading.ResetsAt is { } reset && reset <= DateTimeOffset.Now)
        {
            summary.Text = "새 사용률 기록 대기 중";
            detail.Text = "";
        }
        else
        {
            summary.Text = $"{reading.Percent:0.#}%";
            detail.Text = reading.ResetsAt is { } next ? $"초기화 {next.LocalDateTime:g}" : "최근 기록";
        }
    }

    private void UpdateGrid()
    {
        grid.SuspendLayout();
        foreach (Control control in grid.Controls) control.Dispose();
        grid.Controls.Clear();
        var today = DateOnly.FromDateTime(DateTime.Now);
        var mondayOffset = ((int)DateTime.Now.DayOfWeek + 6) % 7;
        var start = today.AddDays(-(year ? 51 : 3) * 7 - mondayOffset);
        var colors = new[] { Color.FromArgb(225, 229, 224), Color.FromArgb(158, 204, 112), Color.FromArgb(97, 171, 71), Color.FromArgb(56, 133, 61), Color.FromArgb(23, 94, 43) };
        for (var week = 0; week < (year ? 52 : 4); week++)
        {
            var column = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, WrapContents = false, Width = 16, Height = 130, Margin = Padding.Empty };
            for (var d = 0; d < 7; d++)
            {
                var day = start.AddDays(week * 7 + d);
                var amount = usage.Days.GetValueOrDefault(day);
                var level = amount switch { 0 => 0, < 100000 => 1, < 500000 => 2, < 1000000 => 3, _ => 4 };
                var cell = new Button { Width = 13, Height = 13, Margin = new Padding(1), FlatStyle = FlatStyle.Flat, BackColor = day > today ? SystemColors.Control : colors[level], TabStop = false };
                cell.FlatAppearance.BorderSize = 0;
                if (day <= today)
                {
                    var label = $"{day:yyyy-MM-dd} · {amount:N0} 토큰";
                    tips.SetToolTip(cell, label);
                    cell.Click += (_, _) => selected.Text = label;
                }
                column.Controls.Add(cell);
            }
            grid.Controls.Add(column);
        }
        grid.ResumeLayout();
        grid.ScrollControlIntoView(grid.Controls[grid.Controls.Count - 1]);
    }
}
