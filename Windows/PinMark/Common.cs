global using System;
global using System.Collections.Generic;
global using System.Linq;
global using System.IO;
global using System.Threading.Tasks;
global using System.Windows;
global using System.Windows.Controls;
global using System.Windows.Input;
global using System.Windows.Media;
global using System.Windows.Media.Imaging;
global using System.Windows.Interop;
global using System.Windows.Threading;
global using System.Runtime.InteropServices;
global using Forms = System.Windows.Forms;
global using Gdi = System.Drawing;
global using static PinMark.UI;
using System.Diagnostics;
using System.Text.Json;

namespace PinMark;

static class UI
{
    internal static readonly SolidColorBrush Blue = BrushOf("#138BFF"), Ink = BrushOf("#212638"),
        Sub = BrushOf("#646F83"), Pale = BrushOf("#E7F2FF"), Paper = BrushOf("#F5F7FB");
    internal static SolidColorBrush BrushOf(string hex)
    {
        var brush = new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex));
        brush.Freeze();
        return brush;
    }

    internal static Style ButtonStyle = (Style)System.Windows.Markup.XamlReader.Parse("""
        <Style xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
               xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" TargetType="Button">
        <Setter Property="Cursor" Value="Hand"/><Setter Property="BorderThickness" Value="0"/>
        <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="surface" Background="{TemplateBinding Background}" CornerRadius="13"
                BorderThickness="{TemplateBinding BorderThickness}" BorderBrush="{TemplateBinding BorderBrush}"
                Padding="{TemplateBinding Padding}">
        <Grid><Border x:Name="hover" Margin="-4" CornerRadius="10"/>
        <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Grid></Border>
        <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="hover" Property="Background" Value="#160066EE"/></Trigger>
        <Trigger Property="IsPressed" Value="True"><Setter TargetName="surface" Property="Opacity" Value="0.68"/></Trigger>
        <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="hover" Property="BorderBrush" Value="#6493CFFF"/><Setter TargetName="hover" Property="BorderThickness" Value="2"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
        </Style>
        """);
    internal static Button Btn(object content, Action click, string? tip = null, bool accent = false)
    {
        Button b = new()
        {
            Style = ButtonStyle,
            Content = content,
            Margin = new Thickness(2),
            Padding = new Thickness(10, 8, 10, 8),
            FontSize = 14,
            FontWeight = FontWeights.SemiBold,
            Foreground = accent ? Brushes.White : Ink,
            Background = accent ? Blue : Brushes.Transparent,
            ToolTip = tip
        };
        b.Click += (_, _) => Safe(click);
        return b;
    }
    internal static TextBlock Txt(string text, double size = 14, Brush? brush = null, bool bold = false) =>
        new()
        {
            Text = text,
            FontSize = size,
            Foreground = brush ?? Ink,
            FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal,
            VerticalAlignment = VerticalAlignment.Center
        };
    internal static Border Shell(UIElement inner, Brush? background = null, double radius = 18) =>
        new()
        {
            Background = background ?? Brushes.White,
            CornerRadius = new CornerRadius(radius),
            Child = inner,
            BorderThickness = new Thickness(1),
            BorderBrush = BrushOf("#CFD8E6"),
            Margin = new Thickness(12),
            Effect = new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = 20, ShadowDepth = 3, Opacity = .22 }
        };
    internal static StackPanel Row() => new() { Orientation = Orientation.Horizontal };
    internal static void Safe(Action a) { try { a(); } catch (Exception e) { Error(e); } }
    internal static void Error(Exception e) => MessageBox.Show(e.Message, "PinMark", MessageBoxButton.OK, MessageBoxImage.Warning);
    internal static void OpenPath(string path) => Process.Start(new ProcessStartInfo(path) { UseShellExecute = true });
    internal static DispatcherTimer Later(int ms, Action f, bool repeat = false)
    {
        DispatcherTimer t = new() { Interval = TimeSpan.FromMilliseconds(ms) };
        t.Tick += (_, _) => { if (!repeat) t.Stop(); Safe(f); }; t.Start(); return t;
    }
    internal static BitmapImage Load(string path, int width = 0)
    {
        using var file = File.OpenRead(path);
        BitmapImage im = new(); im.BeginInit(); im.CacheOption = BitmapCacheOption.OnLoad;
        im.DecodePixelWidth = width; im.StreamSource = file; im.EndInit(); im.Freeze(); return im;
    }
    internal static void WritePng(string path, BitmapSource pic)
    {
        var enc = new PngBitmapEncoder(); enc.Frames.Add(BitmapFrame.Create(pic));
        Store.Atomic(path, s => enc.Save(s));
    }
    internal static void Put(object obj)
    {
        for (int i = 0; ; i++)
        {
            try { Clipboard.SetDataObject(obj, true); return; }
            catch (COMException) when (i < 3) { System.Threading.Thread.Sleep(40); }
        }
    }
    internal static void CopyImage(BitmapSource pic)
    {
        // Supply a bitmap for legacy applications and PNG for modern chat clients.
        var data = new DataObject(); data.SetImage(pic);
        var png = new PngBitmapEncoder(); png.Frames.Add(BitmapFrame.Create(pic));
        using var stream = new MemoryStream(); png.Save(stream); stream.Position = 0;
        data.SetData("PNG", stream); Put(data);
    }
    internal static Forms.Screen ScreenHere => Forms.Screen.FromPoint(Forms.Cursor.Position);
    [DllImport("user32.dll")] internal static extern bool SetWindowPos(IntPtr w, IntPtr after, int x, int y, int cx, int cy, uint flags);
    internal static void Place(Window w, Gdi.Rectangle r) => SetWindowPos(new WindowInteropHelper(w).Handle,
        new IntPtr(-1), r.Left, r.Top, r.Width, r.Height, 0x10);
    internal static void Center(Window w, Forms.Screen screen, bool top = false)
    {
        var area = screen.WorkingArea;
        var d = VisualTreeHelper.GetDpi(w);
        int x = area.Left + (area.Width - (int)(w.ActualWidth * d.DpiScaleX)) / 2;
        int y = area.Top + (top ? 0 : (area.Height - (int)(w.ActualHeight * d.DpiScaleY)) / 2);
        SetWindowPos(new WindowInteropHelper(w).Handle, new IntPtr(-1), Math.Max(x, area.Left), Math.Max(y, area.Top), 0, 0, 0x11);
    }
}

class Floating : Window
{
    internal Floating()
    {
        Title = "PinMark"; WindowStyle = WindowStyle.None; ResizeMode = ResizeMode.NoResize;
        AllowsTransparency = true; Background = Brushes.Transparent; Topmost = true; ShowInTaskbar = false;
        FontFamily = new FontFamily("Segoe UI, Microsoft YaHei UI"); UseLayoutRounding = true;
        SizeToContent = SizeToContent.WidthAndHeight; WindowStartupLocation = WindowStartupLocation.CenterScreen;
    }
}
enum Mode { Annotate, Copy, Text, Pin, Hang, Find }
record Preset(Mode Mode, string Name, string Detail, string Icon);
static class Store
{
    internal static readonly Preset[] Modes = [
        new(Mode.Annotate,"画框和标注","框选细节、画箭头，Ctrl+C 复制","\uE70F"),
        new(Mode.Copy,"直接复制","不弹窗，截完直接 Ctrl+V","\uE8C8"),
        new(Mode.Text,"添加文字","点一下图片就能写说明","\uE8D2"),
        new(Mode.Pin,"钉在桌面参考","悬浮对照，可拖动、缩放","\uE718"),
        new(Mode.Hang,"挂到晾衣绳","短暂展示新图，随时拖出去","\uE8B7"),
        new(Mode.Find,"整理和查找","安静收纳，按图中文字搜索","\uE721")];
    internal static string Home = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), "PinMark");
    internal static string Data = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PinMark");
    internal static string Pref => Path.Combine(Data, "settings.json");
    internal static string Side(string id) => Path.Combine(Data, "Edits", id + ".json");
    internal static string Original(string id) => Path.Combine(Home, id + ".png");
    internal static string Marked(string id) => Path.Combine(Home, "标注", id + ".png");
    internal static string Movie(string id) => Path.Combine(Home, "录屏", id + ".mp4");
    internal static string Id() => DateTime.Now.ToString("yyyy-MM-dd HH.mm.ss.fff") + "-" + Guid.NewGuid().ToString("N")[..6];
    internal static void Atomic(string path, Action<Stream> write)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        string tmp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try { using (var s = File.Create(tmp)) write(s); File.Move(tmp, path, true); }
        finally { File.Delete(tmp); }
    }
    internal static void Save<T>(string path, T data) => Atomic(path, s => JsonSerializer.Serialize(s, data));
    internal static T? Read<T>(string path)
    {
        try { return File.Exists(path) ? JsonSerializer.Deserialize<T>(File.ReadAllBytes(path)) : default; }
        catch (JsonException) { return default; }
        catch (IOException) { return default; }
    }
}
record Settings(Mode Mode = Mode.Annotate, bool Peek = true, bool Hover = true);
