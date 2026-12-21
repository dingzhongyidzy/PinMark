using Microsoft.Win32;
using System.Threading;
namespace PinMark;

sealed class Welcome : Floating
{
    internal Welcome(Settings settings, bool first, Action<Settings> apply)
    {
        var selected = settings.Mode;
        var outer = new StackPanel { Margin = new Thickness(24), Width = 548 };
        var title = Row(); title.Margin = new Thickness(0, 0, 0, 16);
        title.Children.Add(new Image
        {
            Source = BitmapFrame.Create(new Uri("pack://application:,,,/PinMark.ico")),
            Width = 46,
            Height = 46,
            Margin = new Thickness(0, 0, 12, 0)
        });
        var text = new StackPanel();
        text.Children.Add(Txt("截完图，你最常做什么？", 22, Ink, true));
        text.Children.Add(Txt("选一个常用动作。以后可以在托盘菜单里调整。", 14, Sub));
        title.Children.Add(text); outer.Children.Add(title);
        var grid = new System.Windows.Controls.Primitives.UniformGrid { Columns = 2, Rows = 3 };
        var choices = new List<(Mode, Button, TextBlock)>();
        void Refresh()
        {
            foreach (var (mode, b, t) in choices)
            {
                bool on = selected == mode; b.Background = on ? Pale : Brushes.White;
                b.BorderBrush = on ? Blue : BrushOf("#E0E5ED"); t.Text = on ? "✓" : "";
            }
        }
        foreach (var option in Store.Modes)
        {
            var column = new StackPanel { Width = 222, VerticalAlignment = VerticalAlignment.Center };
            var top = new DockPanel(); var check = Txt("", 17, Blue, true);
            DockPanel.SetDock(check, Dock.Right); top.Children.Add(check);
            var icon = Txt(option.Icon, 17, Blue); icon.FontFamily = new FontFamily("Segoe MDL2 Assets"); icon.Margin = new Thickness(0, 0, 9, 0);
            top.Children.Add(icon); top.Children.Add(Txt(option.Name, 16, Ink, true)); column.Children.Add(top);
            var desc = Txt(option.Detail, 13, Sub); desc.Margin = new Thickness(0, 5, 0, 0); column.Children.Add(desc);
            var b = Btn(column, () => { selected = option.Mode; Refresh(); });
            b.Height = 84; b.Margin = new Thickness(4); b.BorderThickness = new Thickness(1.5);
            grid.Children.Add(b); choices.Add((option.Mode, b, check));
        }
        Refresh(); outer.Children.Add(grid);
        var peek = new CheckBox { Content = "收回后短暂展开晾衣绳", IsChecked = settings.Peek, Margin = new Thickness(6, 14, 0, 9), FontSize = 14 };
        outer.Children.Add(peek);
        outer.Children.Add(Txt("  Ctrl + Shift + 4  框选截图      Ctrl + Shift + R  录屏 / 完成", 14, Ink, true));
        outer.Children.Add(Txt("  截图和录屏保存在「图片 / PinMark」。右键托盘图标可查看全部操作。", 13, Sub));
        var footer = new DockPanel { Margin = new Thickness(0, 18, 0, 0) };
        var ok = Btn(first ? "开始使用" : "保存设置", () => { apply(settings with { Mode = selected, Peek = peek.IsChecked == true }); Close(); }, null, true);
        ok.IsDefault = true; ok.Padding = new Thickness(20, 9, 20, 9);
        DockPanel.SetDock(ok, Dock.Right); footer.Children.Add(ok);
        var exit = Btn(first ? "退出" : "取消", Close); DockPanel.SetDock(exit, Dock.Right); footer.Children.Add(exit);
        var credit = Btn("Tendedero · Alejandro Buján ↗", () => OpenPath("https://github.com/alejandrobujan/tendedero"));
        credit.Foreground = Blue; credit.HorizontalAlignment = HorizontalAlignment.Left; credit.FontSize = 12; footer.Children.Add(credit);
        outer.Children.Add(footer);
        var fit = new Viewbox
        {
            StretchDirection = StretchDirection.DownOnly,
            MaxWidth = SystemParameters.WorkArea.Width - 16,
            MaxHeight = SystemParameters.WorkArea.Height - 16,
            Child = Shell(outer)
        };
        Content = fit; MouseLeftButtonDown += (_, e) => { if (!e.Handled) DragMove(); };
        KeyDown += (_, e) => { if (e.Key == Key.Escape) Close(); };
    }
}

sealed class Program : Application
{
    const string Instance = @"Local\PinMark.Windows.Single";
    [DllImport("user32.dll", SetLastError = true)] static extern bool RegisterHotKey(IntPtr h, int id, uint modifiers, uint key);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h, int id);
    readonly Dictionary<int, Action> actions = [];
    HwndSource? receiver;
    Forms.NotifyIcon tray = null!;
    Forms.ContextMenuStrip menu = null!;
    Settings settings = new();
    Welcome? welcome;
    Picker? picker;
    MovieWriter? movie;
    LineWindow? line;
    bool capturing, hovered;
    DispatcherTimer? hover, clock;
    readonly Dictionary<string, Editor> editors = [];
    readonly List<string> unavailable = [];
    const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    [STAThread]
    public static int Main(string[] args)
    {
        var app = new Program { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        if (args.Length == 2 && args[0] == "--self-test") return Tests.Run(app, args[1]);
        using var gate = new Mutex(true, Instance, out bool fresh);
        if (!fresh) { MessageBox.Show("PinMark 正在运行。请在任务栏右下角的托盘里右键点击图标，或按 Ctrl + Shift + 4 截图。", "PinMark"); return 0; }
        app.Startup += (_, _) =>
        {
            try { app.Begin(); }
            catch (Exception e) { Error(e); app.Shutdown(1); }
        };
        return app.Run();
    }
    void Begin()
    {
        if (!Environment.Is64BitOperatingSystem || !OperatingSystem.IsWindowsVersionAtLeast(10, 0, 19041))
        {
            MessageBox.Show("需要 Windows 10 版本 2004 或更高版本的 64 位系统。", "PinMark"); Shutdown(); return;
        }
        Directory.CreateDirectory(Store.Home);
        var saved = Store.Read<Settings>(Store.Pref);
        menu = new Forms.ContextMenuStrip();
        menu.Opening += (_, e) => { BuildMenu(); e.Cancel = false; };
        tray = new Forms.NotifyIcon { Text = "PinMark · Ctrl + Shift + 4 截图", Icon = Gdi.Icon.ExtractAssociatedIcon(Environment.ProcessPath!), ContextMenuStrip = menu };
        tray.MouseClick += (_, e) => { if (e.Button == Forms.MouseButtons.Left) Safe(() => ToggleLine(false)); };
        tray.Visible = true;
        if (saved == null || !Enum.IsDefined(saved.Mode)) { Configure(true); return; }
        settings = saved; StartKeys();
    }
    void Configure(bool first)
    {
        if (welcome != null) { welcome.Activate(); return; }
        bool confirmed = false;
        welcome = new Welcome(settings, first, s =>
        {
            Store.Save(Store.Pref, s); settings = s; confirmed = true;
            if (first) { StartKeys(); Notify("试试 Ctrl + Shift + 4 框选截图，Ctrl + Alt + T 展开晾衣绳。"); }
        });
        welcome.Closed += (_, _) => { welcome = null; if (first && !confirmed) Shutdown(); };
        welcome.Show(); welcome.Activate();
    }
    internal static HwndSource HotkeyWindow() => new(new HwndSourceParameters("PinMark.Hotkeys")
    {
        ParentWindow = new IntPtr(-3),
        WindowStyle = 0,
        Width = 0,
        Height = 0
    });
    void StartKeys()
    {
        receiver = HotkeyWindow(); receiver.AddHook(Message);
        void Register(uint flags, char key, Action act)
        {
            int id = actions.Count + 1;
            if (RegisterHotKey(receiver.Handle, id, flags | 0x4000, key)) actions.Add(id, act);
            else unavailable.Add((flags == 6 ? "Ctrl+Shift+" : "Ctrl+Alt+") + key);
        }
        Register(6, '4', () => Start(false, false)); Register(6, '3', () => Start(false, true));
        Register(6, 'R', () => Start(true, false)); Register(6, 'X', CancelRecording);
        Register(3, 'T', () => ToggleLine(false)); Register(3, 'F', () => ToggleLine(true));
        if (unavailable.Count > 0) Notify("快捷键被占用，可使用托盘菜单。" + string.Join("、", unavailable));
        hover = Later(140, () =>
        {
            var p = Forms.Cursor.Position; var area = ScreenHere.Bounds;
            bool atTop = p.Y == area.Top && Math.Abs(p.X - area.Left - area.Width / 2) < 135;
            if (settings.Hover && hovered && atTop && line == null && picker == null && movie == null && !capturing && welcome == null)
                ShowLine(false, true);
            hovered = atTop;
        }, true);
    }
    IntPtr Message(IntPtr h, int msg, IntPtr w, IntPtr l, ref bool handled)
    {
        if (msg == 0x0312 && actions.TryGetValue(w.ToInt32(), out var act)) { handled = true; Dispatcher.InvokeAsync(() => Safe(act)); }
        return IntPtr.Zero;
    }
    void Notify(string s) => tray.ShowBalloonTip(2200, "PinMark", s, Forms.ToolTipIcon.Info);
    void BuildMenu()
    {
        while (menu.Items.Count > 0) { var old = menu.Items[0]; menu.Items.RemoveAt(0); old.Dispose(); }
        Forms.ToolStripMenuItem Add(string name, Action f, string shortcut = "")
        {
            var item = new Forms.ToolStripMenuItem(name) { ShortcutKeyDisplayString = shortcut };
            item.Click += (_, _) => Dispatcher.InvokeAsync(() => Safe(f)); menu.Items.Add(item); return item;
        }
        if (receiver == null) { Add("选择截图用途…", () => Configure(true)); Add("退出 PinMark", Shutdown); return; }
        if (movie == null)
        {
            Add("框选截图", () => Start(false, false), "Ctrl+Shift+4");
            Add("截取当前屏幕", () => Start(false, true), "Ctrl+Shift+3");
            Add("框选区域录屏", () => Start(true, false), "Ctrl+Shift+R");
            Add("录制当前屏幕", () => Start(true, true));
        }
        else
        {
            Add("停止录屏并挂到晾衣绳", () => movie?.Finish(), "Ctrl+Shift+R");
            Add("取消并丢弃本次录屏", CancelRecording, "Ctrl+Shift+X");
        }
        menu.Items.Add(new Forms.ToolStripSeparator());
        Add("显示或隐藏晾衣绳", () => ToggleLine(false), "Ctrl+Alt+T");
        Add("搜索截图…", () => ToggleLine(true), "Ctrl+Alt+F");
        Add("打开截图文件夹", () => OpenPath(Store.Home));
        if (File.Exists(Card.HiddenPath))
            Add("恢复移除的卡片", () => { File.Delete(Card.HiddenPath); ShowLine(false, false); });
        Add("截图用途 · " + Store.Modes.FirstOrDefault(x => x.Mode == settings.Mode)?.Name, () => Configure(false));
        Add("鼠标停在屏幕顶部中央时展开", () =>
        {
            settings = settings with { Hover = !settings.Hover }; Store.Save(Store.Pref, settings);
        }).Checked = settings.Hover;
        Add("登录时打开", () =>
        {
            using var k = Registry.CurrentUser.CreateSubKey(RunKey);
            if (k.GetValue("PinMark") != null) k.DeleteValue("PinMark");
            else k.SetValue("PinMark", "\"" + Environment.ProcessPath + "\"");
        }).Checked = Registry.GetValue(@"HKEY_CURRENT_USER\" + RunKey, "PinMark", null) != null;
        if (unavailable.Count > 0) Add("部分快捷键被占用…", () => MessageBox.Show(string.Join("\n", unavailable), "PinMark"));
        menu.Items.Add(new Forms.ToolStripSeparator());
        Add("PinMark · 使用说明与原作", () => OpenPath("https://github.com/dingzhongyidzy/PinMark/blob/main/Windows/README.md"));
        Add("退出 PinMark", () =>
        {
            if (movie != null) { Notify("请先结束或取消录屏。"); return; }
            foreach (var ed in editors.Values.ToArray()) ed.Save();
            Shutdown();
        });
    }
    void Start(bool video, bool full)
    {
        if (movie != null) { if (video) movie.Finish(); return; }
        if (picker != null) { picker.Close(); return; }
        if (capturing || welcome != null) return;
        line?.Close(); capturing = true;
        var area = ScreenHere.Bounds;
        Later(175, () =>
        {
            try
            {
                if (full) { if (video) Record(area, area); else SaveShot(Capture.Still(area)); return; }
                picker = new Picker(area, video);
                picker.Closed += (_, _) => picker = null;
                picker.Selected = (r, image) =>
                {
                    if (image != null) Safe(() => SaveShot(image));
                    else Record(area, r);
                };
                picker.Show();
            }
            finally { capturing = false; }
        });
    }
    void CancelRecording()
    {
        if (movie != null) movie.Finish(true);
        else picker?.Close();
    }
    void SaveShot(BitmapSource image)
    {
        var id = Store.Id(); WritePng(Store.Original(id), image);
        var file = new Card(id, false, DateTime.Now);
        if (settings.Mode == Mode.Find) _ = Task.Run(file.IndexAsync);
        switch (settings.Mode)
        {
            case Mode.Copy: CopyImage(image); break;
            case Mode.Find: break;
            case Mode.Hang: ShowLine(false, true); break;
            default: Edit(id, settings.Mode); break;
        }
    }
    void Edit(string id, Mode mode)
    {
        if (editors.TryGetValue(id, out var visible)) { visible.Activate(); return; }
        var ed = new Editor(id, mode, () => { if (settings.Peek) ShowLine(false, true); });
        editors.Add(id, ed); ed.Closed += (_, _) => editors.Remove(id); ed.Show();
    }
    void ToggleLine(bool find)
    {
        if (welcome != null) { welcome.Activate(); return; }
        if (line != null && !find) { line.Close(); return; }
        ShowLine(find, false);
    }
    void ShowLine(bool search, bool peek)
    {
        if (movie != null || picker != null) return;
        line?.Close();
        line = new LineWindow(search, peek, Edit, () => ShowLine(false, true));
        line.Closed += (_, _) => line = null; line.Show();
    }
    async void Record(Gdi.Rectangle screen, Gdi.Rectangle area)
    {
        var session = new MovieWriter(); movie = session;
        Dimmer? mask = null; Floating? badge = null;
        string? saved = null;
        var oldIcon = tray.Icon;
        try
        {
            var region = RegionMath.Even(area); string id = Store.Id();
            await Task.Delay(160);
            if (!Forms.Screen.AllScreens.Any(s => s.Bounds == screen)) throw new IOException("屏幕布局已改变，请重新框选。");
            var cover = Capture.Still(region);
            if (screen != area) { mask = new Dimmer(screen, region); mask.Show(); }
            var timer = Txt("●  准备中", 13, Brushes.White, true); timer.Width = 80;
            var stop = Btn("完成", () => session.Finish(), null, true);
            var controls = Row(); controls.Children.Add(timer); controls.Children.Add(stop);
            var frame = Shell(controls, BrushOf("#EE182134")); frame.Padding = new Thickness(10, 0, 2, 0);
            badge = new Floating { Content = frame, ShowActivated = false, Opacity = 0 }; badge.Show();
            var wh = new WindowInteropHelper(badge).Handle;
            var d = VisualTreeHelper.GetDpi(badge);
            int bw = (int)Math.Ceiling(badge.ActualWidth * d.DpiScaleX) + 12, bh = (int)Math.Ceiling(badge.ActualHeight * d.DpiScaleY);
            var pos = RegionMath.BadgePosition(screen, region, bw, bh);
            if (pos.HasValue) { SetWindowPos(wh, new IntPtr(-1), pos.Value.X, pos.Value.Y, 0, 0, 0x11); badge.Opacity = 1; }
            else { badge.Close(); badge = null; }
            tray.Icon = Gdi.SystemIcons.Information;
            clock = Later(250, () =>
            {
                var now = session.Elapsed; var t = $"{(int)now.TotalMinutes:00}:{now.Seconds:00}"; timer.Text = "●  " + t; tray.Text = "PinMark · 录屏 " + t + "  Ctrl+Shift+R 完成";
            }, true);
            await Task.Delay(80);
            saved = await session.Run(region, Store.Movie(id));
            if (saved != null) WritePng(Path.ChangeExtension(saved, "png"), cover);
        }
        catch (Exception e) { mask?.Hide(); Error(e); }
        finally
        {
            clock?.Stop(); mask?.Close(); badge?.Close(); movie = null;
            tray.Icon = oldIcon; tray.Text = "PinMark · Ctrl + Shift + 4 截图";
        }
        if (saved != null) Safe(() => ShowLine(false, true));
    }
    protected override void OnExit(ExitEventArgs e)
    {
        hover?.Stop(); clock?.Stop();
        if (receiver != null) { foreach (int id in actions.Keys) UnregisterHotKey(receiver.Handle, id); receiver.Dispose(); }
        tray?.Dispose(); menu?.Dispose(); base.OnExit(e);
    }
}
