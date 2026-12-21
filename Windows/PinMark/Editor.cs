namespace PinMark;

sealed class Editor : Floating
{
    readonly string id;
    readonly Art art;
    readonly Canvas canvas;
    readonly Border viewport;
    readonly StackPanel bar = Row();
    readonly Dictionary<Tool, Button> buttons = [];
    readonly Action stored;
    readonly double baseZoom, limit;
    Tool tool;
    string color = "#FF2739";
    double weight;
    TextBox? text;
    Mark? editing;
    Point origin, last;
    bool drawing, changed;
    int handle = -1;
    internal Editor(string key, Mode mode, Action onStore)
    {
        id = key; stored = onStore;
        var list = Store.Read<List<Mark>>(Store.Side(id)) ?? [];
        art = new Art(Load(Store.Original(id)), list);
        canvas = new Canvas { Width = art.Width, Height = art.Height }; canvas.Children.Add(art);
        viewport = new Border { Child = canvas, CornerRadius = new CornerRadius(13), ClipToBounds = true, HorizontalAlignment = HorizontalAlignment.Center };
        viewport.SizeChanged += (_, _) => viewport.Clip = new RectangleGeometry(new Rect(viewport.RenderSize), 12, 12);
        var work = SystemParameters.WorkArea;
        limit = Math.Min((work.Width - 60) / art.Width, (work.Height - 134) / art.Height);
        baseZoom = Math.Min(limit, Math.Max(1, Math.Min(420 / art.Width, 210 / art.Height)));
        weight = Math.Clamp(3 / baseZoom, 2, 12);
        Zoom(baseZoom);
        var stack = new StackPanel { Margin = new Thickness(6) };
        stack.Children.Add(viewport);
        var host = new Viewbox
        {
            Stretch = Stretch.Uniform,
            StretchDirection = StretchDirection.DownOnly,
            MaxWidth = Math.Max(300, work.Width - 64),
            Child = bar,
            Margin = new Thickness(2, 6, 2, 0)
        };
        stack.Children.Add(host);
        Content = Shell(stack, BrushOf("#FBF1F3F7"));
        bar.Children.Add(ToolIcon("\uE718", "取消钉住，保存并收回晾衣绳", Save, Blue, Pale));
        void Add(Tool t, string symbol, string name, bool glyph = true)
        {
            var b = ToolIcon(symbol, name, () => SetTool(t), Ink, Brushes.Transparent, glyph);
            buttons.Add(t, b); bar.Children.Add(b);
        }
        Add(Tool.Select, "\uE8B0", "选择、移动或调整标注");
        Add(Tool.Box, "▢", "矩形", false); Add(Tool.Oval, "○", "椭圆", false);
        Add(Tool.Arrow, "↗", "箭头", false); Add(Tool.Line, "╱", "直线", false);
        Add(Tool.Pen, "\uED63", "手绘"); Add(Tool.Text, "Aa", "文字", false);
        var format = Btn("格式", () => { }); format.Click += (_, _) => ShowFormat(format); bar.Children.Add(format);
        bar.Children.Add(ToolIcon("\uE7A7", "撤销  Ctrl+Z", () => { Commit(); art.Undo(); }));
        bar.Children.Add(ToolIcon("\uE711", "放弃本次编辑", Close));
        var copy = Btn("复制   Ctrl+C", Copy, "复制并收起", true); copy.Padding = new Thickness(19, 9, 19, 9);
        bar.Children.Add(copy); bar.HorizontalAlignment = HorizontalAlignment.Center;
        SetTool(list.Count != 0 || mode == Mode.Pin ? Tool.Select : mode == Mode.Text ? Tool.Text : Tool.Box);
        if (mode == Mode.Pin)
        {
            host.Visibility = Visibility.Collapsed;
            viewport.ToolTip = "拖动移动 · 滚轮缩放 · 双击标注 · 右键收回";
        }
        MouseDoubleClick += (_, e) =>
        {
            if (host.Visibility == Visibility.Collapsed) { host.Visibility = Visibility.Visible; viewport.ToolTip = null; e.Handled = true; }
        };
        MouseLeftButtonDown += (_, e) => { if (!e.Handled && e.ButtonState == MouseButtonState.Pressed) DragMove(); };
        art.MouseLeftButtonDown += (s, e) =>
        {
            e.Handled = true;
            if (host.Visibility == Visibility.Collapsed || Keyboard.Modifiers.HasFlag(ModifierKeys.Alt))
            {
                if (e.ClickCount == 1) DragMove(); else { host.Visibility = Visibility.Visible; viewport.ToolTip = null; }
                return;
            }
            Commit(); Focus(); Begin(e.GetPosition(art), e.ClickCount);
        };
        art.MouseMove += (_, e) => { if (art.IsMouseCaptured) Move(e.GetPosition(art)); };
        art.MouseLeftButtonUp += (_, _) => End();
        art.MouseRightButtonUp += (_, e) =>
        {
            Commit();
            art.Choice = Hit(e.GetPosition(art)); art.InvalidateVisual();
            ContextMenu menu = new();
            if (art.Current != null) Item(menu, "删除标注", Delete);
            Item(menu, "继续编辑", () => { host.Visibility = Visibility.Visible; SetTool(Tool.Select); });
            Item(menu, "复制", Copy); Item(menu, "收回晾衣绳", Save); menu.IsOpen = true;
        };
        MouseWheel += (_, e) => Zoom(Math.Clamp(art.Zoom * (e.Delta > 0 ? 1.14 : 1 / 1.14), Math.Min(baseZoom, .08), Math.Max(baseZoom, Math.Min(6, limit))));
        PreviewKeyDown += Keys;
        Loaded += (_, _) => { Center(this, ScreenHere); Activate(); Focus(); };
    }

    static Button ToolIcon(string symbol, string tip, Action fn, Brush? fg = null, Brush? bg = null, bool glyph = true)
    {
        var t = Txt(symbol, glyph ? 17 : 20, fg ?? Ink); t.HorizontalAlignment = HorizontalAlignment.Center; if (glyph) t.FontFamily = new FontFamily("Segoe MDL2 Assets");
        var b = Btn(t, fn, tip); b.Width = 39; b.Height = 39; b.Padding = new Thickness(2); b.Background = bg ?? Brushes.Transparent; return b;
    }
    internal static void Item(ContextMenu m, string title, Action f)
    {
        var i = new MenuItem { Header = title }; i.Click += (_, _) => Safe(f); m.Items.Add(i);
    }
    void Zoom(double scale)
    {
        art.Zoom = scale; canvas.LayoutTransform = new ScaleTransform(scale, scale);
        canvas.HorizontalAlignment = HorizontalAlignment.Left; canvas.VerticalAlignment = VerticalAlignment.Top;
        viewport.Width = art.Width * scale; viewport.Height = art.Height * scale; art.InvalidateVisual();
    }
    void SetTool(Tool t)
    {
        Commit(); tool = t; art.Choice = -1; art.InvalidateVisual();
        art.Cursor = t == Tool.Text ? Cursors.IBeam : t == Tool.Select ? Cursors.Arrow : Cursors.Cross;
        foreach (var (k, b) in buttons)
        {
            b.Background = t == k ? BrushOf("#FFDFE2") : Brushes.Transparent;
            ((TextBlock)b.Content).Foreground = t == k ? BrushOf(color) : Ink;
        }
    }
    void ShowFormat(Button target)
    {
        Commit();
        var menu = new ContextMenu { PlacementTarget = target, Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom };
        void Apply(Action<Mark> edit)
        {
            if (art.Current is Mark mark) { art.Remember(); edit(mark); art.InvalidateVisual(); }
            ((TextBlock)buttons[tool].Content).Foreground = BrushOf(color);
        }
        foreach (var (hex, name) in new[] { ("#FF2739", "红色"), ("#FF9500", "橙色"), ("#138BFF", "蓝色"), ("#12AD6A", "绿色"), ("#181B27", "黑色"), ("#FFFFFF", "白色") })
        {
            var i = new MenuItem { Header = name, Icon = new Border { Background = BrushOf(hex), CornerRadius = new CornerRadius(7), Width = 14, Height = 14, BorderBrush = Brushes.Silver, BorderThickness = new Thickness(1) } };
            i.Click += (_, _) => { color = hex; Apply(m => m.Color = hex); }; menu.Items.Add(i);
        }
        menu.Items.Add(new Separator());
        foreach (int size in new[] { 2, 4, 7 }) Item(menu, "线宽   " + size, () => { weight = size / baseZoom; Apply(m => m.Weight = weight); });
        foreach (int size in new[] { 14, 20, 28, 36 }) Item(menu, "字号   " + size, () => { font = size / baseZoom; Apply(m => m.Size = font); });
        menu.IsOpen = true;
    }
    double font;
    int Hit(Point p) => art.Items.FindLastIndex(x => x.Hit(p, 5 / art.Zoom));
    void Begin(Point p, int count)
    {
        handle = -1; drawing = false; changed = false; last = p;
        if (tool == Tool.Text) { StartText(p, null); return; }
        if (tool == Tool.Select)
        {
            if (art.Current is Mark mark) handle = Array.FindIndex(mark.Handles(), h => (p - h).Length < 9 / art.Zoom);
            if (handle < 0) art.Choice = Hit(p);
            art.InvalidateVisual();
            if (art.Current == null) { DragMove(); return; }
            if (count >= 2 && art.Current.Kind == Tool.Text) { StartText(art.Current.A, art.Current); return; }
        }
        else
        {
            drawing = true; art.Remember();
            art.Items.Add(new Mark { A = p, B = p, Kind = tool, Color = color, Weight = weight, Trail = [p] }); art.Choice = art.Items.Count - 1;
        }
        art.CaptureMouse();
    }
    void Move(Point p)
    {
        if (art.Current is not Mark m) return;
        p = new Point(Math.Clamp(p.X, 0, art.Width), Math.Clamp(p.Y, 0, art.Height));
        if (p == last) return;
        if (!drawing && !changed) art.Remember();
        changed = true;
        if (drawing) { m.B = p; if (m.Kind == Tool.Pen) m.Trail.Add(p); }
        else if (handle >= 0) m.Resize(handle, p);
        else m.Move(p - last);
        last = p; art.InvalidateVisual();
    }
    void End()
    {
        if (!art.IsMouseCaptured) return;
        art.ReleaseMouseCapture();
        if (drawing && !changed && tool != Tool.Pen) art.Items.RemoveAt(art.Choice);
        if (drawing) art.Choice = -1;
        drawing = false; art.InvalidateVisual();
    }
    void StartText(Point p, Mark? existing)
    {
        editing = existing; origin = p;
        text = new TextBox
        {
            Text = existing?.Text ?? "",
            FontSize = existing?.Size ?? (font > 0 ? font : 20 / baseZoom),
            FontWeight = FontWeights.SemiBold,
            Foreground = BrushOf(existing?.Color ?? color),
            BorderBrush = Blue,
            BorderThickness = new Thickness(1 / art.Zoom),
            MinWidth = Math.Min(art.Width, 115 / art.Zoom),
            MaxWidth = art.Width,
            Background = Brushes.White,
            VerticalContentAlignment = VerticalAlignment.Center
        };
        Canvas.SetLeft(text, Math.Max(0, Math.Min(p.X, art.Width - text.MinWidth)));
        Canvas.SetTop(text, Math.Max(0, Math.Min(p.Y, art.Height - text.FontSize * 1.5)));
        canvas.Children.Add(text); text.Focus(); text.SelectAll();
    }
    void Commit(bool cancel = false)
    {
        if (text == null) return;
        string s = text.Text.Trim(); double size = text.FontSize;
        canvas.Children.Remove(text); text = null;
        if (!cancel && s.Length > 0)
        {
            art.Remember();
            var m = editing ?? new Mark { Kind = Tool.Text, Color = color, A = origin, B = origin, Size = size };
            m.Text = s;
            if (editing == null)
            {
                var bounds = m.Bounds(); m.Move(new Vector(Math.Min(0, art.Width - bounds.Right), Math.Min(0, art.Height - bounds.Bottom)));
                m.A = new Point(Math.Max(0, m.A.X), Math.Max(0, m.A.Y)); art.Items.Add(m);
            }
            art.InvalidateVisual();
        }
        editing = null;
    }
    void Delete()
    {
        if (art.Current == null) return;
        art.Remember(); art.Items.RemoveAt(art.Choice); art.Choice = -1; art.InvalidateVisual();
    }
    void Keys(object sender, KeyEventArgs e)
    {
        if (text != null)
        {
            if (e.Key == Key.C && Keyboard.Modifiers == ModifierKeys.Control && text.SelectionLength == 0) { Safe(Copy); e.Handled = true; return; }
            if (e.Key is Key.Return or Key.Escape) { Commit(e.Key == Key.Escape); Focus(); e.Handled = true; }
            return;
        }
        bool ctrl = Keyboard.Modifiers.HasFlag(ModifierKeys.Control);
        if (ctrl && e.Key == Key.C) Safe(Copy);
        else if (ctrl && e.Key == Key.Z) art.Undo(Keyboard.Modifiers.HasFlag(ModifierKeys.Shift));
        else if (ctrl && e.Key == Key.Y) art.Undo(true);
        else if (e.Key == Key.Escape) Safe(Save);
        else if (e.Key is Key.Delete or Key.Back) Delete();
        else if (art.Current is Mark m && e.Key is Key.Left or Key.Right or Key.Down or Key.Up)
        {
            art.Remember(); m.Move(e.Key switch { Key.Left => new Vector(-1, 0), Key.Right => new Vector(1, 0), Key.Up => new Vector(0, -1), _ => new Vector(0, 1) });
            art.InvalidateVisual();
        }
        else return;
        e.Handled = true;
    }
    void Copy() { Commit(); CopyImage(art.Composite()); Close(); }
    internal void Save()
    {
        Commit();
        if (art.Items.Count > 0 || File.Exists(Store.Side(id)))
        {
            WritePng(Store.Marked(id), art.Composite()); Store.Save(Store.Side(id), art.Items);
        }
        Close(); stored();
    }
}
