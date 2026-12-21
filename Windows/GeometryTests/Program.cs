using System;
using System.Drawing;
using static PinMark.RegionMath;

static void Assert(bool b) { if (!b) throw new Exception("Geometry invariant failed"); }
var random = new Random(42);
int total = 0;
foreach (var screen in new[]{new Rectangle(-1920,0,1920,1080),new Rectangle(0,-2160,3840,2160),
    new Rectangle(0,0,1366,768),new Rectangle(1920,-230,1080,1920)})
    foreach (double scale in new[] { 1, 1.25, 1.5, 1.75, 2, 2.5 })
    {
        var w = screen.Width / scale;
        var h = screen.Height / scale;
        Rectangle Drag(double x, double y, double x2, double y2) => Selection(x, y, x2, y2, w, h, screen.Width, screen.Height);
        Assert(ToScreen(screen, Drag(w + 1, h + 1, -4, -4)) == screen);
        Assert(Drag(120 / scale, 90 / scale, 33 / scale, 15 / scale) == new Rectangle(33, 15, 87, 75));
        Assert(BadgePosition(screen, screen, 200, 54) == null);
        for (int i = 0; i < 500; i++)
        {
            int x = random.Next(-40, screen.Width + 40), y = random.Next(-40, screen.Height + 40);
            int x2 = random.Next(1, screen.Width), y2 = random.Next(1, screen.Height);
            var rect = Drag(x / scale, y / scale, x2 / scale, y2 / scale);
            Assert(rect == Drag(x2 / scale, y2 / scale, x / scale, y / scale));
            var physical = ToScreen(screen, rect);
            var even = Even(physical);
            Assert(physical.Contains(even) && even.Width % 2 == 0 && even.Height % 2 == 0);
            Assert(screen.Contains(physical));
            var size = new Size((int)(175 * scale), (int)(62 * scale));
            if (BadgePosition(screen, even, size.Width, size.Height) is Point p)
            {
                var box = new Rectangle(p, size);
                Assert(screen.Contains(box) && !box.IntersectsWith(even));
            }
            total++;
        }
    }
Console.WriteLine($"PASS {total} selection and recording cases");
