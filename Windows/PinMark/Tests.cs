// Runs only with --self-test in a disposable test directory. No user history, desktop
// screenshots or clipboard contents are included in the report.
namespace PinMark;

static class Tests
{
    internal static int Run(Program app, string path)
    {
        var report = new List<string>();
        void Check(bool ok, string note)
        {
            if (!ok) throw new InvalidOperationException(note);
            report.Add("OK " + note);
        }
        string temp = Directory.CreateTempSubdirectory("PinMark-Test-").FullName;
        Store.Home = Path.Combine(temp, "images"); Store.Data = Path.Combine(temp, "data");
        app.Startup += async (_, _) =>
        {
            try
            {
                foreach (var p in Store.Modes)
                {
                    var cfg = new Settings(p.Mode); Store.Save(Store.Pref, cfg);
                    Check(Store.Read<Settings>(Store.Pref) == cfg, "settings " + p.Mode);
                }
                var screen = new Gdi.Rectangle(-1440, 0, 1440, 900);
                var region = RegionMath.Even(new Gdi.Rectangle(-1260, 42, 521, 389));
                Check(region == new Gdi.Rectangle(-1260, 42, 520, 388), "region preserves offset");
                var pos = RegionMath.BadgePosition(screen, region, 172, 64);
                Check(pos.HasValue && !region.IntersectsWith(new Gdi.Rectangle(pos.Value, new Gdi.Size(172, 64))), "timer outside video");
                Check(RegionMath.BadgePosition(screen, screen, 172, 64) == null, "full screen has no overlay");
                var image = new WriteableBitmap(640, 360, 96, 96, PixelFormats.Bgr32, null);
                image.WritePixels(new Int32Rect(0, 0, 640, 360), Enumerable.Repeat((byte)255, 640 * 360 * 4).ToArray(), 640 * 4, 0);
                string id = Store.Id();
                WritePng(Store.Original(id), image);
                var mark = new Mark { Kind = Tool.Arrow, A = new(15, 15), B = new(65, 65) };
                var art = new Art(image, [mark]);
                art.Remember(); mark.Move(new Vector(8, 12)); mark.Resize(1, new Point(90, 90));
                Check(mark.A == new Point(23, 27) && mark.Hit(new Point(90, 90), 2), "drag & resize");
                art.Undo(); Check(art.Items[0].A == new Point(15, 15), "undo");
                art.Undo(true); Check(art.Items[0].B == new Point(90, 90), "redo");
                art.Items.Add(new Mark { Kind = Tool.Text, A = new Point(200, 200), Text = "PinMark 测试" });
                foreach (var tool in new[] { Tool.Box, Tool.Oval, Tool.Line, Tool.Pen })
                    art.Items.Add(new Mark { Kind = tool, A = new(80, 50), B = new(260, 130), Trail = [new(52, 11), new(49, 120)] });
                Store.Save(Store.Side(id), art.Items);
                var restored = Store.Read<List<Mark>>(Store.Side(id))!;
                Check(restored.Count == 6 && restored[0].B == new Point(90, 90) && restored[1].Text == "PinMark 测试", "reopen editable layers");
                var output = art.Composite(); WritePng(Store.Marked(id), output);
                var pixels = new byte[4]; output.CopyPixels(new Int32Rect(150, 50, 1, 1), pixels, 4, 0);
                Check(pixels[2] > 200 && pixels[1] < 150, "red stroke rendered");
                Check(Card.All().Single().SearchText.Contains("测试"), "card & search");
                Card.All().Single().HideCard();
                Check(!Card.All().Any() && File.Exists(Store.Original(id)), "hide without deleting");
                File.Delete(Card.HiddenPath);
                using var source = Program.HotkeyWindow();
                Check(source.Handle != IntPtr.Zero, "hotkey message window");
                var setup = new Welcome(new(), true, _ => { }); setup.Show(); setup.UpdateLayout();
                Check(setup.ActualHeight > 100, "setup"); setup.Close();
                var editor = new Editor(id, Mode.Annotate, () => { }); editor.Show(); editor.UpdateLayout(); editor.Save();
                Check(Load(Store.Marked(id)).PixelWidth == 640, "editor saves full resolution");
                var shelf = new LineWindow(false, false, (_, _) => { }, () => { }); shelf.Show(); shelf.UpdateLayout();
                Check(shelf.ActualWidth > 200, "clothesline"); shelf.Close();
                if (Environment.GetEnvironmentVariable("PINMARK_TEST_MEDIA") == "1")
                {
                    foreach (bool cancel in new[] { false, true })
                    {
                        var movie = new MovieWriter();
                        int frames = 0;
                        movie.DrawFrame = (image, _, _) =>
                        {
                            using var g = Gdi.Graphics.FromImage(image);
                            g.Clear(Gdi.Color.CornflowerBlue);
                            g.FillRectangle(Gdi.Brushes.White, frames * 4, 50, 42, 22);
                            if (++frames == 12) movie.Finish(cancel);
                        };
                        string file = Store.Movie(Store.Id());
                        string? saved = await movie.Run(new Gdi.Rectangle(0, 0, 320, 180), file);
                        Check(frames >= 12, "submitted synthetic frames");
                        if (cancel) Check(saved == null && !File.Exists(file), "discard video");
                        else
                        {
                            var bytes = File.ReadAllBytes(file);
                            Check(bytes.Length > 512 && System.Text.Encoding.ASCII.GetString(bytes, 4, 4) == "ftyp", "MP4 container");
                        }
                    }
                }
                report.Add("PASS");
                app.Shutdown(0);
            }
            catch (Exception ex) { report.Add(ex.ToString()); app.Shutdown(1); }
        };
        app.DispatcherUnhandledException += (_, e) => { report.Add(e.Exception.ToString()); e.Handled = true; app.Shutdown(1); };
        try { return app.Run(); }
        finally { File.WriteAllLines(path, report); Directory.Delete(temp, true); }
    }
}
