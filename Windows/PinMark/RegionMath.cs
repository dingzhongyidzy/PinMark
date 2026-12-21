using Point = System.Drawing.Point;
using Size = System.Drawing.Size;
using System;
using System.Drawing;

namespace PinMark;

static class RegionMath
{
    // All outputs are physical, monitor-relative pixels until ToScreen is called.
    internal static Rectangle Selection(double x1, double y1, double x2, double y2,
        double viewWidth, double viewHeight, int width, int height)
    {
        if (viewWidth <= 0 || viewHeight <= 0 || width <= 0 || height <= 0) return Rectangle.Empty;
        int X(double x) => (int)Math.Round(Math.Clamp(x / viewWidth, 0, 1) * width);
        int Y(double y) => (int)Math.Round(Math.Clamp(y / viewHeight, 0, 1) * height);
        return Rectangle.FromLTRB(X(Math.Min(x1, x2)), Y(Math.Min(y1, y2)), X(Math.Max(x1, x2)), Y(Math.Max(y1, y2)));
    }
    internal static Rectangle ToScreen(Rectangle monitor, Rectangle local)
    {
        local.Offset(monitor.Location); return Rectangle.Intersect(monitor, local);
    }
    internal static Rectangle Even(Rectangle r) => new(r.X, r.Y, r.Width & ~1, r.Height & ~1);
    internal static Point? BadgePosition(Rectangle display, Rectangle r, int width, int height)
    {
        foreach (var point in new[]{new Point(r.Right-width,r.Top-height),new(r.Right-width,r.Bottom),
            new(display.Left,display.Top),new(display.Right-width,display.Bottom-height),
            new(display.Right-width,display.Top),new(display.Left,display.Bottom-height)})
        {
            var box = new Rectangle(point, new Size(width, height));
            if (display.Contains(box) && !r.IntersectsWith(box)) return point;
        }
        return null;
    }
}
