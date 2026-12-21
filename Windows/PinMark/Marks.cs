using System.Globalization;
namespace PinMark;

enum Tool { Select, Box, Oval, Arrow, Line, Pen, Text }

sealed class Mark
{
    public Tool Kind { get; set; }
    public Point A { get; set; }
    public Point B { get; set; }
    public string Color { get; set; } = "#FF2739";
    public double Weight { get; set; } = 4;
    public string Text { get; set; } = "";
    public double Size { get; set; } = 26;
    public List<Point> Trail { get; set; } = [];

    internal Mark Clone() => new() { Kind = Kind, A = A, B = B, Color = Color, Weight = Weight, Text = Text, Size = Size, Trail = [.. Trail] };
    internal void Move(Vector v)
    {
        A += v; B += v;
        for (int i = 0; i < Trail.Count; i++) Trail[i] += v;
    }
    FormattedText Label(Brush color) => new(Text, CultureInfo.CurrentUICulture, FlowDirection.LeftToRight,
        new Typeface(new FontFamily("Segoe UI, Microsoft YaHei UI"), FontStyles.Normal, FontWeights.SemiBold, FontStretches.Normal),
        Size, color, 1);
    internal Rect Bounds()
    {
        if (Kind == Tool.Text) { var t = Label(Ink); return new Rect(A, new Size(t.WidthIncludingTrailingWhitespace, t.Height)); }
        var r = new Rect(A, B); if (Kind == Tool.Pen) foreach (var p in Trail) r.Union(p); return r;
    }
    internal Point[] Handles() => Kind switch
    {
        Tool.Box or Tool.Oval => [A, new(B.X, A.Y), B, new(A.X, B.Y)],
        Tool.Arrow or Tool.Line => [A, B],
        _ => []
    };
    internal void Resize(int handle, Point p)
    {
        if (handle == 0) A = p;
        else if (Kind is Tool.Line or Tool.Arrow || handle == 2) B = p;
        else if (handle == 1) { B = new(p.X, B.Y); A = new(A.X, p.Y); }
        else { B = new(B.X, p.Y); A = new(p.X, A.Y); }
    }
    static double Distance(Point a, Point b, Point p)
    {
        var v = b - a;
        if (v.LengthSquared < .01) return (a - p).Length;
        return (p - a - v * Math.Clamp(Vector.Multiply(p - a, v) / v.LengthSquared, 0, 1)).Length;
    }
    internal bool Hit(Point p, double radius)
    {
        if (Kind is Tool.Arrow or Tool.Line) return Distance(A, B, p) <= radius + Weight / 2;
        if (Kind == Tool.Pen)
        {
            for (int i = 1; i < Trail.Count; i++) if (Distance(Trail[i - 1], Trail[i], p) < radius + Weight / 2) return true;
            return false;
        }
        Rect r = Bounds(); r.Inflate(radius, radius); return r.Contains(p);
    }
    internal void Paint(DrawingContext dc)
    {
        var color = BrushOf(Color);
        var pen = new Pen(color, Weight) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round, LineJoin = PenLineJoin.Round };
        var r = new Rect(A, B);
        switch (Kind)
        {
            case Tool.Box: dc.DrawRoundedRectangle(null, pen, r, 2, 2); break;
            case Tool.Oval: dc.DrawEllipse(null, pen, r.TopLeft + new Vector(r.Width / 2, r.Height / 2), r.Width / 2, r.Height / 2); break;
            case Tool.Line:
            case Tool.Arrow:
                dc.DrawLine(pen, A, B);
                if (Kind == Tool.Arrow && (A - B).Length > 1)
                {
                    var d = A - B; double n = Math.Min(d.Length * .5, Weight * 4.6); d.Normalize();
                    var f = new Vector(-d.Y, d.X) * n * .48;
                    dc.DrawLine(pen, B, B + d * n + f); dc.DrawLine(pen, B, B + d * n - f);
                }
                break;
            case Tool.Pen:
                if (Trail.Count < 2) { dc.DrawEllipse(color, null, A, Weight / 2, Weight / 2); break; }
                var path = new StreamGeometry();
                using (var ctx = path.Open()) { ctx.BeginFigure(Trail[0], false, false); ctx.PolyLineTo(Trail, true, true); }
                dc.DrawGeometry(null, pen, path); break;
            case Tool.Text: dc.DrawText(Label(color), A); break;
        }
    }
}

// Both the editable sidecar and the exporter use original-image pixel coordinates.
sealed class Art : FrameworkElement
{
    internal readonly BitmapSource Photo;
    internal List<Mark> Items;
    internal int Choice = -1;
    internal double Zoom = 1;
    internal Mark? Current => Choice >= 0 && Choice < Items.Count ? Items[Choice] : null;
    readonly List<List<Mark>> back = [], forward = [];
    internal Art(BitmapSource pic, List<Mark> marks)
    {
        Photo = pic; Items = marks; Width = pic.PixelWidth; Height = pic.PixelHeight; ClipToBounds = true;
    }
    List<Mark> Snapshot() => Items.Select(m => m.Clone()).ToList();
    internal void Remember() { back.Add(Snapshot()); if (back.Count > 64) back.RemoveAt(0); forward.Clear(); }
    internal void Undo(bool redo = false)
    {
        var (from, to) = redo ? (forward, back) : (back, forward);
        if (from.Count == 0) return;
        to.Add(Snapshot()); Items = from[^1]; from.RemoveAt(from.Count - 1); Choice = -1; InvalidateVisual();
    }
    void Draw(DrawingContext dc)
    {
        dc.DrawImage(Photo, new Rect(0, 0, Width, Height));
        foreach (var mark in Items) mark.Paint(dc);
    }
    internal BitmapSource Composite()
    {
        if (Items.Count == 0) return Photo;
        var v = new DrawingVisual(); using (var ctx = v.RenderOpen()) Draw(ctx);
        var bitmap = new RenderTargetBitmap(Photo.PixelWidth, Photo.PixelHeight, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(v); bitmap.Freeze(); return bitmap;
    }
    protected override void OnRender(DrawingContext dc)
    {
        Draw(dc);
        if (Current is not Mark m) return;
        var bounds = m.Bounds(); bounds.Inflate(3 / Zoom, 3 / Zoom);
        dc.DrawRectangle(null, new Pen(Blue, 1.25 / Zoom) { DashStyle = DashStyles.Dash }, bounds);
        foreach (var p in m.Handles()) dc.DrawEllipse(Brushes.White, new Pen(Blue, 1.8 / Zoom), p, 4 / Zoom, 4 / Zoom);
    }
}
