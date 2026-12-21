using Windows.Media.Editing;
using Windows.Media.MediaProperties;
using Windows.Media.Transcoding;
using Windows.Storage;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;
using System.Windows.Media.Animation;
using System.Collections.Specialized;
namespace PinMark;

sealed record Card(string Id, bool Video, DateTime Created)
{
    internal string Source => Video ? Store.Movie(Id) : Store.Original(Id);
    internal string Path => !Video && File.Exists(Store.Marked(Id)) ? Store.Marked(Id) : Source;
    internal string Preview => Video ? System.IO.Path.ChangeExtension(Source, "png") : Path;
    internal string SearchText
    {
        get
        {
            if (Video) return Id + " 视频 录屏 MP4";
            var marks = Store.Read<List<Mark>>(Store.Side(Id));
            var index = Store.Read<string>(Index);
            return Id + " " + index + " " + (marks == null ? "" : "标注 " + string.Join(" ", marks.Select(m => m.Text)));
        }
    }
    string Index => System.IO.Path.Combine(Store.Data, "Index", Id + ".json");
    internal async Task IndexAsync()
    {
        if (Video || File.Exists(Index)) return;
        try
        {
            var engine = OcrEngine.TryCreateFromUserProfileLanguages();
            if (engine == null) return;
            using var source = await (await StorageFile.GetFileFromPathAsync(Source)).OpenReadAsync();
            var decoder = await Windows.Graphics.Imaging.BitmapDecoder.CreateAsync(source);
            double ratio = Math.Min(1, Math.Min(2200, OcrEngine.MaxImageDimension) / (double)Math.Max(decoder.PixelWidth, decoder.PixelHeight));
            var size = new BitmapTransform { ScaledWidth = Math.Max(1, (uint)(decoder.PixelWidth * ratio)), ScaledHeight = Math.Max(1, (uint)(decoder.PixelHeight * ratio)) };
            using var bitmap = await decoder.GetSoftwareBitmapAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Ignore,
                size, ExifOrientationMode.IgnoreExifOrientation, ColorManagementMode.DoNotColorManage);
            var result = await engine.RecognizeAsync(bitmap);
            Store.Save(Index, result.Text + " " + result.Text.Replace(" ", ""));
        }
        catch (Exception) {/* Optional Windows language packs or OCR services may be unavailable. */}
    }
    internal void Copy()
    {
        if (Video) { var data = new DataObject(); data.SetFileDropList(new StringCollection { Path }); Put(data); }
        else CopyImage(Load(Path));
    }
    internal static string HiddenPath => System.IO.Path.Combine(Store.Data, "hidden.json");
    internal void HideCard()
    {
        var hidden = Store.Read<HashSet<string>>(HiddenPath) ?? [];
        hidden.Add(System.IO.Path.GetFileName(Source));
        Store.Save(HiddenPath, hidden);
    }
    internal static List<Card> All()
    {
        var entries = new List<Card>();
        var hidden = Store.Read<HashSet<string>>(HiddenPath) ?? [];
        foreach (bool video in new[] { false, true })
        {
            string dir = video ? System.IO.Path.Combine(Store.Home, "录屏") : Store.Home;
            if (!Directory.Exists(dir)) continue;
            foreach (var file in Directory.EnumerateFiles(dir, video ? "*.mp4" : "*.png"))
            {
                if (hidden.Contains(System.IO.Path.GetFileName(file))) continue;
                string id = System.IO.Path.GetFileNameWithoutExtension(file);
                if (id.EndsWith(".part", StringComparison.OrdinalIgnoreCase) || id.StartsWith('.')) continue;
                entries.Add(new Card(id, video, File.GetCreationTime(file)));
            }
        }
        return entries.OrderByDescending(e => e.Created).ToList();
    }
}

sealed class LineWindow : Floating
{
    readonly StackPanel cards = Row();
    readonly ScrollViewer scroll;
    readonly TextBox query = new()
    {
        Width = 270,
        FontSize = 15,
        Margin = new Thickness(5),
        Padding = new Thickness(8, 5, 8, 5),
        VerticalContentAlignment = VerticalAlignment.Center,
        BorderThickness = new Thickness(0),
        Background = Paper
    };

    readonly Action<string, Mode> edit;
    readonly Action refresh;
    readonly List<Card> files;
    DispatcherTimer? single, pause;
    bool busy;
    int page;
    internal LineWindow(bool find, bool peek, Action<string, Mode> open, Action show)
    {
        edit = open; refresh = show; files = Card.All();
        Width = Math.Min(1120, SystemParameters.WorkArea.Width - 20); SizeToContent = SizeToContent.Height; ShowActivated = !peek;
        var root = new StackPanel(); Content = root;
        var controls = Row(); controls.HorizontalAlignment = HorizontalAlignment.Center;
        controls.Children.Add(Txt("PinMark", 15, Ink, true));
        if (find)
        {
            query.ToolTip = "文件名、日期、标注文字、图中文字";
            controls.Children.Add(Txt("    搜索", 13, Sub)); controls.Children.Add(query);
            query.TextChanged += (_, _) => { pause?.Stop(); pause = Later(220, () => { page = 0; Populate(); }); };
        }
        controls.Children.Add(Btn("打开文件夹", () => OpenPath(Store.Home)));
        controls.Children.Add(Btn("×", Close, "收起晾衣绳"));
        var head = Shell(controls, Brushes.White, 20); head.Padding = new Thickness(16, 0, 3, 0);
        head.HorizontalAlignment = HorizontalAlignment.Center; head.Margin = new Thickness(4, 3, 4, 0);
        root.Children.Add(head);
        root.Children.Add(new Border { Height = 2, Background = BrushOf("#A38A7B"), Margin = new Thickness(12, 4, 12, 0) });
        scroll = new ScrollViewer
        {
            Content = cards,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
            VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
            Height = 172,
            Background = BrushOf("#01000000")
        };
        cards.HorizontalAlignment = HorizontalAlignment.Center; scroll.HorizontalContentAlignment = HorizontalAlignment.Center;
        scroll.PreviewMouseWheel += (_, e) => { scroll.ScrollToHorizontalOffset(scroll.HorizontalOffset - e.Delta); e.Handled = true; };
        root.Children.Add(scroll);
        Loaded += (_, _) =>
        {
            Center(this, ScreenHere, true); Populate();
            root.RenderTransform = new TranslateTransform();
            root.RenderTransform.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(-100, 0, TimeSpan.FromMilliseconds(200))
            {
                EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut }
            });
            if (find) { Activate(); query.Focus(); _ = IndexMissing(); }
            if (peek) Later(2800, () => { if (IsVisible && !IsMouseOver && !busy) Close(); });
        };
        MouseLeave += (_, _) => { if (peek) Later(550, () => { if (IsVisible && !busy && !IsMouseOver) Close(); }); };
        Closed += (_, _) => { pause?.Stop(); single?.Stop(); };
        KeyDown += (_, e) => { if (e.Key == Key.Escape) Close(); };
    }
    async Task IndexMissing()
    {
        int count = 0;
        foreach (var c in files.Take(150))
        {
            if (!IsVisible) return;
            await Task.Run(c.IndexAsync);
            if (++count % 10 == 0 && IsVisible && query.Text.Length > 0 && !busy) Populate();
        }
        if (IsVisible && !busy && query.Text.Length > 0) Populate();
    }
    void Populate()
    {
        cards.Children.Clear();
        var term = query.Text.Trim();
        var found = files.Where(x => term.Length == 0 || x.SearchText.Contains(term, StringComparison.CurrentCultureIgnoreCase))
            .Skip(page * 40).Take(41).ToList();
        if (found.Count == 0)
        {
            cards.Children.Add(Shell(Txt(term.Length == 0 ? "   按 Ctrl + Shift + 4，挂上第一张截图   " : "   没有匹配的截图或录屏   ", 14, Sub), null, 15));
        }
        if (page > 0) cards.Children.Add(Btn("上一页", () => { page--; Populate(); }));
        foreach (var f in found.Take(40)) cards.Children.Add(Thumbnail(f));
        if (found.Count == 41) cards.Children.Add(Btn("下一页", () => { page++; Populate(); }));
        scroll.ScrollToLeftEnd();
    }
    Border Thumbnail(Card card)
    {
        var inner = new StackPanel { Margin = new Thickness(5) };
        var pic = new Grid { Height = 91, Width = 137, ClipToBounds = true, Background = Paper };
        pic.Clip = new RectangleGeometry(new Rect(0, 0, 137, 91), 9, 9);
        try { pic.Children.Add(new Image { Source = Load(card.Preview, 310), Stretch = Stretch.UniformToFill }); } catch (Exception) { }
        if (card.Video) pic.Children.Add(new Border
        {
            Background = BrushOf("#AC0C1B33"),
            Width = 34,
            Height = 34,
            CornerRadius = new CornerRadius(17),
            VerticalAlignment = VerticalAlignment.Center,
            HorizontalAlignment = HorizontalAlignment.Center,
            Child = new TextBlock { Text = "▶", Foreground = Brushes.White, FontSize = 16, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center }
        });
        inner.Children.Add(pic);
        var stamp = Txt(card.Created.ToString("MM/dd  HH:mm") + (card.Video ? "   MP4" : "   PNG"), 12, Sub);
        stamp.Margin = new Thickness(5, 4, 0, 1); inner.Children.Add(stamp);
        var face = Shell(inner); face.Margin = new Thickness(8, 10, 8, 8);
        var g = new Grid(); g.Children.Add(face);
        g.Children.Add(new Border
        {
            Width = 11,
            Height = 25,
            Background = BrushOf("#D0B093"),
            BorderBrush = BrushOf("#9A7954"),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(4),
            VerticalAlignment = VerticalAlignment.Top,
            Margin = new Thickness(0, -5, 0, 0),
            IsHitTestVisible = false
        });
        var holder = new Border
        {
            Child = g,
            VerticalAlignment = VerticalAlignment.Top,
            Cursor = Cursors.Hand,
            ToolTip = "单击复制 · 双击打开 · 右键或长按查看更多 · 拖出文件",
            RenderTransformOrigin = new Point(.5, 0),
            RenderTransform = new RotateTransform(cards.Children.Count % 2 == 0 ? -2 : 2)
        };
        holder.MouseEnter += (_, _) => holder.RenderTransform = new RotateTransform(0);
        holder.MouseLeave += (_, _) => holder.RenderTransform = new RotateTransform(-1.7);
        void Use() { Close(); if (card.Video) OpenPath(card.Path); else edit(card.Id, Mode.Annotate); }
        var menu = new ContextMenu();
        Editor.Item(menu, "复制", () => { card.Copy(); Close(); });
        Editor.Item(menu, card.Video ? "播放视频" : "继续编辑", Use);
        if (card.Video) Editor.Item(menu, "裁剪录屏…", () => { Close(); TrimWindow.Start(card, refresh); });
        else Editor.Item(menu, "钉在桌面", () => { Close(); edit(card.Id, Mode.Pin); });
        Editor.Item(menu, "打开所在文件夹", () => OpenPath(Path.GetDirectoryName(card.Path)!));
        Editor.Item(menu, "从绳上移除，保留文件", () => {
            card.HideCard(); files.Remove(card); page = 0; Populate();
        });
        menu.Opened += (_, _) => { single?.Stop(); busy = true; }; menu.Closed += (_, _) => busy = false;
        holder.ContextMenu = menu;
        Point down = default; DispatcherTimer? hold = null;
        holder.MouseLeftButtonDown += (_, e) =>
        {
            single?.Stop(); hold?.Stop();
            if (e.ClickCount == 2) { Safe(Use); return; }
            down = e.GetPosition(holder); holder.CaptureMouse(); busy = true;
            hold = Later(520, () => { if (holder.IsMouseCaptured) { holder.ReleaseMouseCapture(); menu.IsOpen = true; } });
        };
        holder.MouseMove += (_, e) =>
        {
            if (!holder.IsMouseCaptured || (e.GetPosition(holder) - down).Length < 7) return;
            hold?.Stop(); holder.ReleaseMouseCapture();
            try { DragDrop.DoDragDrop(holder, new DataObject(DataFormats.FileDrop, new[] { card.Path }), DragDropEffects.Copy); }
            finally { busy = false; if (IsVisible) Close(); }
        };
        holder.MouseLeftButtonUp += (_, _) =>
        {
            if (!holder.IsMouseCaptured) return;
            hold?.Stop(); holder.ReleaseMouseCapture(); busy = false;
            single = Later(Forms.SystemInformation.DoubleClickTime, () => { card.Copy(); Close(); });
        };
        return holder;
    }
}

sealed class TrimWindow : Window
{
    internal static async void Start(Card file, Action done)
    {
        try
        {
            var clip = await MediaClip.CreateFromFileAsync(await StorageFile.GetFileFromPathAsync(file.Source));
            new TrimWindow(clip, file, done).Show();
        }
        catch (Exception ex) { Error(ex); }
    }
    TrimWindow(MediaClip clip, Card file, Action done)
    {
        Title = "PinMark · 裁剪录屏"; WindowStartupLocation = WindowStartupLocation.CenterScreen;
        Width = 590; SizeToContent = SizeToContent.Height; ResizeMode = ResizeMode.NoResize;
        var panel = new StackPanel { Margin = new Thickness(20) }; Content = panel;
        var player = new MediaElement { Source = new Uri(file.Source), LoadedBehavior = MediaState.Manual, Height = 285 };
        panel.Children.Add(player);
        var status = Txt("调整起点和终点，另存为新视频", 14, Sub); panel.Children.Add(status);
        double seconds = clip.OriginalDuration.TotalSeconds;
        var a = new Slider { Maximum = seconds, Margin = new Thickness(0, 10, 0, 6) };
        var b = new Slider { Maximum = seconds, Value = seconds };
        panel.Children.Add(a); panel.Children.Add(b);
        var save = Btn("保存副本", () => { }, null, true);
        var preview = Btn("预览", () => { player.Position = TimeSpan.FromSeconds(a.Value); player.Play(); });
        var row = Row(); row.Children.Add(preview); row.Children.Add(save); panel.Children.Add(row);
        void Update(double value)
        {
            player.Pause(); player.Position = TimeSpan.FromSeconds(value);
            save.IsEnabled = preview.IsEnabled = b.Value - a.Value > .08;
            status.Text = $"从 {a.Value:0.00} 秒到 {b.Value:0.00} 秒";
        }
        a.ValueChanged += (_, _) => Update(a.Value); b.ValueChanged += (_, _) => Update(b.Value);
        var timer = Later(60, () => { if (player.Position.TotalSeconds >= b.Value) player.Pause(); }, true);
        Loaded += (_, _) => player.Pause(); Closed += (_, _) => { timer.Stop(); player.Close(); };
        save.Click += async (_, _) =>
        {
            panel.IsEnabled = false; status.Text = "正在保存…"; player.Pause();
            var id = Store.Id(); var path = Store.Movie(id); var tmp = Path.ChangeExtension(path, "part.mp4");
            try
            {
                var composition = new MediaComposition();
                clip.TrimTimeFromStart = TimeSpan.FromSeconds(a.Value); clip.TrimTimeFromEnd = TimeSpan.FromSeconds(seconds - b.Value);
                composition.Clips.Add(clip);
                var folder = await StorageFolder.GetFolderFromPathAsync(Path.GetDirectoryName(tmp)!);
                var output = await folder.CreateFileAsync(Path.GetFileName(tmp));
                var profile = MediaEncodingProfile.CreateMp4(VideoEncodingQuality.HD1080p); profile.Audio = null;
                var props = clip.GetVideoEncodingProperties(); profile.Video.Width = props.Width; profile.Video.Height = props.Height;
                var result = await composition.RenderToFileAsync(output, MediaTrimmingPreference.Precise, profile);
                if (result != TranscodeFailureReason.None) throw new IOException("裁剪失败 " + result);
                File.Move(tmp, path);
                if (File.Exists(file.Preview)) File.Copy(file.Preview, Path.ChangeExtension(path, "png"));
                if (IsLoaded) Close(); done();
            }
            catch (Exception ex) { panel.IsEnabled = true; status.Text = "无法保存，请重试"; Error(ex); }
            finally { Safe(() => File.Delete(tmp)); }
        };
    }
}
