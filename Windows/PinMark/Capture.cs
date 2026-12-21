using PixelFormat = System.Drawing.Imaging.PixelFormat;
using System.Diagnostics;
using System.Drawing.Imaging;
using System.Runtime.InteropServices.WindowsRuntime;
using Windows.Media.Core;
using Windows.Media.MediaProperties;
using Windows.Media.Transcoding;
using Windows.Storage;
using Windows.Storage.Streams;
using Rectangle = System.Drawing.Rectangle;

namespace PinMark;

static class Capture
{
    [StructLayout(LayoutKind.Sequential)]
    struct CursorInfo { public int Size, Flags; public IntPtr Handle; public Gdi.Point Position; }
    [StructLayout(LayoutKind.Sequential)]
    struct IconInfo { public int Icon, X, Y; public IntPtr Mask, Color; }
    [DllImport("user32.dll")] static extern bool GetCursorInfo(ref CursorInfo ci);
    [DllImport("user32.dll")] static extern bool GetIconInfo(IntPtr handle, out IconInfo info);
    [DllImport("user32.dll")] static extern bool DrawIconEx(IntPtr dc, int x, int y, IntPtr icon, int w, int h, uint step, IntPtr brush, uint flags);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr obj);
    internal static void Draw(Gdi.Bitmap pixels, Rectangle r, bool cursor)
    {
        using var g = Gdi.Graphics.FromImage(pixels);
        g.CopyFromScreen(r.Location, Gdi.Point.Empty, r.Size, Gdi.CopyPixelOperation.SourceCopy);
        var ci = new CursorInfo { Size = Marshal.SizeOf<CursorInfo>() };
        if (!cursor || !GetCursorInfo(ref ci) || ci.Flags != 1 || !GetIconInfo(ci.Handle, out var info)) return;
        try
        {
            var dc = g.GetHdc();
            try { DrawIconEx(dc, ci.Position.X - r.X - info.X, ci.Position.Y - r.Y - info.Y, ci.Handle, 0, 0, 0, IntPtr.Zero, 3); }
            finally { g.ReleaseHdc(dc); }
        }
        finally { DeleteObject(info.Mask); DeleteObject(info.Color); }
    }
    internal static BitmapSource Still(Rectangle r)
    {
        using var bmp = new Gdi.Bitmap(r.Width, r.Height, PixelFormat.Format32bppRgb);
        Draw(bmp, r, false);
        var data = bmp.LockBits(new Rectangle(0, 0, r.Width, r.Height), ImageLockMode.ReadOnly, bmp.PixelFormat);
        try
        {
            var img = BitmapSource.Create(r.Width, r.Height, 96, 96, PixelFormats.Bgr32, null, data.Scan0, data.Stride * r.Height, data.Stride);
            img.Freeze(); return img;
        }
        finally { bmp.UnlockBits(data); }
    }
}

// The picker is frozen. Recording uses live pixels only after this window has closed.
sealed class Picker : Floating
{
    readonly Rectangle screen;
    readonly BitmapSource still;
    readonly bool video;
    readonly GeometryDrawing shade = new();
    readonly System.Windows.Shapes.Rectangle frame = new() { Stroke = Brushes.White, StrokeThickness = 1.5, Visibility = Visibility.Hidden };
    readonly TextBlock label = Txt("", 14, Brushes.White, true);
    readonly Border hint;
    Point? start;
    internal Action<Rectangle, BitmapSource?>? Selected;
    internal Picker(Rectangle area, bool recording)
    {
        screen = area; video = recording; still = Capture.Still(area);
        SizeToContent = SizeToContent.Manual; WindowStartupLocation = WindowStartupLocation.Manual;
        Width = area.Width; Height = area.Height;
        Grid root = new(); Content = root;
        root.Children.Add(new Image { Source = still, Stretch = Stretch.Fill });
        Canvas canvas = new() { Background = Brushes.Transparent }; root.Children.Add(canvas);
        shade.Brush = BrushOf("#75081321");
        var shadeView = new System.Windows.Shapes.Path { Fill = shade.Brush };
        canvas.Children.Add(shadeView); canvas.Children.Add(frame);
        label.Text = (video ? "拖动框选，松开开始录屏" : "拖动框选截图") + "   ·   Esc 取消";
        hint = new Border { Background = BrushOf("#DE182135"), CornerRadius = new CornerRadius(14), Padding = new Thickness(16, 9, 16, 9), Child = label };
        canvas.Children.Add(hint);
        void Update(Point p)
        {
            var all = new RectangleGeometry(new Rect(0, 0, ActualWidth, ActualHeight));
            if (start is not Point a)
            {
                shadeView.Data = all;
                Canvas.SetLeft(hint, Math.Max(0, (ActualWidth - 270) / 2)); Canvas.SetTop(hint, 32); return;
            }
            var rect = new Rect(a, p);
            shadeView.Data = new CombinedGeometry(GeometryCombineMode.Exclude, all, new RectangleGeometry(rect));
            frame.Visibility = Visibility.Visible; frame.Width = rect.Width; frame.Height = rect.Height;
            Canvas.SetLeft(frame, rect.Left); Canvas.SetTop(frame, rect.Top);
            var px = Pixels(rect); label.Text = $"{px.Width} × {px.Height}";
            Canvas.SetLeft(hint, Math.Max(0, Math.Min(rect.Left, ActualWidth - 158)));
            Canvas.SetTop(hint, rect.Top > 46 ? rect.Top - 43 : Math.Min(rect.Bottom + 6, ActualHeight - 44));
        }
        Cursor = Cursors.Cross;
        SourceInitialized += (_, _) => Place(this, area);
        Loaded += (_, _) => { Place(this, area); Activate(); Update(default); };
        SizeChanged += (_, _) => Update(default);
        KeyDown += (_, e) => { if (e.Key == Key.Escape || (video && e.Key is Key.LeftShift or Key.RightShift)) Close(); };
        MouseRightButtonUp += (_, _) => Close();
        MouseLeftButtonDown += (_, e) => { start = e.GetPosition(this); CaptureMouse(); Update(start.Value); };
        MouseMove += (_, e) => { if (start != null) Update(e.GetPosition(this)); };
        MouseLeftButtonUp += (_, e) =>
        {
            if (start is not Point a) return;
            ReleaseMouseCapture(); var r = Pixels(new Rect(a, e.GetPosition(this)));
            int min = video ? 16 : 2;
            if (r.Width < min || r.Height < min) { Close(); return; }
            BitmapSource? pic = video ? null : new CroppedBitmap(still, new Int32Rect(r.X, r.Y, r.Width, r.Height));
            r = RegionMath.ToScreen(screen, r); Close(); Selected?.Invoke(r, pic);
        };
    }
    Rectangle Pixels(Rect r)
    {
        return RegionMath.Selection(r.Left, r.Top, r.Right, r.Bottom, ActualWidth, ActualHeight, screen.Width, screen.Height);
    }
}

sealed class Dimmer : Floating
{
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int index);
    [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int index, int style);
    internal Dimmer(Rectangle display, Rectangle region)
    {
        ShowActivated = false; WindowStartupLocation = WindowStartupLocation.Manual; SizeToContent = SizeToContent.Manual;
        Width = display.Width; Height = display.Height;
        var shape = new System.Windows.Shapes.Path { Fill = BrushOf("#66091522"), IsHitTestVisible = false };
        Content = shape;
        SourceInitialized += (_, _) =>
        {
            var h = new WindowInteropHelper(this).Handle;
            SetWindowLong(h, -20, GetWindowLong(h, -20) | 0x20 | 0x8000000 | 0x80);
            Place(this, display);
        };
        void Resize()
        {
            double sx = ActualWidth / display.Width, sy = ActualHeight / display.Height;
            var hole = new Rect((region.Left - display.Left - 1) * sx, (region.Top - display.Top - 1) * sy, (region.Width + 2) * sx, (region.Height + 2) * sy);
            shape.Data = new CombinedGeometry(GeometryCombineMode.Exclude,
                new RectangleGeometry(new Rect(0, 0, ActualWidth, ActualHeight)), new RectangleGeometry(hole));
        }
        SizeChanged += (_, _) => Resize(); Loaded += (_, _) => { Place(this, display); Resize(); };
    }
}

sealed class MovieWriter
{
    const uint Fps = 24;
    internal Action<Gdi.Bitmap, Rectangle, bool> DrawFrame = Capture.Draw;
    volatile bool stop, discard;
    Exception? failure;
    readonly Stopwatch clock = new();
    internal TimeSpan Elapsed => clock.Elapsed;
    internal void Finish(bool cancel = false) { if (cancel) discard = true; stop = true; }

    internal async Task<string?> Run(Rectangle region, string path)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        string temp = Path.ChangeExtension(path, "part.mp4");
        try
        {
            await Task.Run(() => Encode(region, temp));
            if (failure != null) throw failure;
            if (discard) return null;
            if (!File.Exists(temp) || new FileInfo(temp).Length < 256) throw new IOException("未收到有效画面，请稍后重试。");
            File.Move(temp, path); return path;
        }
        catch (Exception) when (discard) { return null; }
        finally { clock.Stop(); File.Delete(temp); }
    }
    async Task Encode(Rectangle r, string temp)
    {
        uint w = (uint)r.Width, h = (uint)r.Height;
        var input = VideoEncodingProperties.CreateUncompressed(MediaEncodingSubtypes.Bgra8, w, h);
        input.FrameRate.Numerator = Fps; input.FrameRate.Denominator = 1;
        var source = new MediaStreamSource(new VideoStreamDescriptor(input)) { BufferTime = TimeSpan.Zero, CanSeek = false };
        source.Starting += (_, e) => e.Request.SetActualStartPosition(TimeSpan.Zero);
        var output = MediaEncodingProfile.CreateMp4(VideoEncodingQuality.HD1080p);
        output.Audio = null;
        double scale = Math.Min(1, Math.Min(3840.0 / w, 2160.0 / h));
        output.Video.Width = (uint)(w * scale) & ~1u; output.Video.Height = (uint)(h * scale) & ~1u;
        output.Video.FrameRate.Numerator = Fps; output.Video.FrameRate.Denominator = 1;
        output.Video.Bitrate = Math.Clamp(output.Video.Width * output.Video.Height * 6u, 1500000u, 30000000u);
        var encoder = new MediaTranscoder { HardwareAccelerationEnabled = true };
        using var bmp = new Gdi.Bitmap(r.Width, r.Height, PixelFormat.Format32bppRgb);
        using var file = new FileStream(temp, FileMode.CreateNew, FileAccess.ReadWrite, FileShare.None);
        using var dest = file.AsRandomAccessStream();
        long next = 0;
        var interval = TimeSpan.FromSeconds(1.0 / Fps);
        source.SampleRequested += (_, e) =>
        {
            try
            {
                if (stop && next != 0) { e.Request.Sample = null; return; }
                if (!clock.IsRunning) clock.Start();
                var delay = TimeSpan.FromTicks(next) - clock.Elapsed;
                if (delay.TotalMilliseconds >= 1) System.Threading.Thread.Sleep(delay);
                var stamp = TimeSpan.FromTicks(Math.Max(next, clock.Elapsed.Ticks));
                DrawFrame(bmp, r, true);
                var data = bmp.LockBits(new Rectangle(0, 0, r.Width, r.Height), ImageLockMode.ReadOnly, bmp.PixelFormat);
                byte[] bytes = GC.AllocateUninitializedArray<byte>(data.Stride * r.Height);
                try { Marshal.Copy(data.Scan0, bytes, 0, bytes.Length); } finally { bmp.UnlockBits(data); }
                next = (stamp + interval).Ticks;
                var sample = MediaStreamSample.CreateFromBuffer(bytes.AsBuffer(), stamp);
                sample.Duration = interval; e.Request.Sample = sample;
            }
            catch (Exception ex) { failure = ex; e.Request.Sample = null; }
        };
        var plan = await encoder.PrepareMediaStreamSourceTranscodeAsync(source, dest, output);
        if (!plan.CanTranscode) throw new IOException($"无法启动 H.264 编码器，请检查 Windows 媒体功能。{plan.FailureReason}");
        await plan.TranscodeAsync();
        GC.KeepAlive(source);
    }
}
