import Foundation

func pm(_ zh: String, _ en: String) -> String {
  let language = Bundle.preferredLocalizations(from: ["en", "zh-Hans"]).first ?? "en"
  return language.hasPrefix("zh") ? zh : en
}

enum CaptureMode: String, CaseIterable, Identifiable {
  case annotate, copy, text, pin, hang, find
  var id: String { rawValue }
  var title: String {
    switch self {
    case .annotate: return pm("画框和标注", "Annotate")
    case .copy: return pm("直接复制", "Copy immediately")
    case .text: return pm("添加文字", "Add text")
    case .pin: return pm("钉在桌面参考", "Float for reference")
    case .hang: return pm("挂到晾衣绳", "Hang on the line")
    case .find: return pm("整理和查找", "Collect and search")
    }
  }
  var symbol: String {
    switch self {
    case .annotate: return "pencil.tip.crop.circle"
    case .copy: return "doc.on.doc"
    case .text: return "text.bubble"
    case .pin: return "pin"
    case .hang: return "photo.on.rectangle"
    case .find: return "magnifyingglass"
    }
  }
  var hint: String {
    switch self {
    case .annotate: return pm("框选细节、画箭头，⌘C 复制", "Draw boxes and arrows, then ⌘C.")
    case .copy: return pm("不弹窗，截完直接 ⌘V", "Paste with ⌘V. No pop-up.")
    case .text: return pm("点一下图片就能写说明", "Click the image and start typing.")
    case .pin: return pm("悬浮对照，可拖动、缩放", "Move or zoom a floating reference.")
    case .hang: return pm("短暂展示新图，随时拖出来", "Show the line briefly. Drag to share.")
    case .find: return pm("安静收纳，按图中文字搜索", "Search text in recent captures.")
    }
  }
  var edits: Bool { self == .annotate || self == .text }
  var floats: Bool { edits || self == .pin }
  static let key = "pinmark.captureMode"
  static func current(_ d: UserDefaults = .standard) -> Self {
    if let raw = d.string(forKey: key), let mode = Self(rawValue: raw) { return mode }
    // Migrate the 0.3 combination without changing any defaults on upgrade.
    guard d.bool(forKey: "lineFirst") else { return .annotate }
    if !d.bool(forKey: "quietHang") { return .hang }
    return d.bool(forKey: "copyScreenshots") ? .copy : .find
  }
  func apply(_ d: UserDefaults = .standard) {
    d.set(rawValue, forKey: Self.key)
    d.set(!edits, forKey: "lineFirst")
    d.set(self == .copy, forKey: "copyScreenshots")
    d.set(self != .hang, forKey: "quietHang")
  }
  static let credit = "Based on Tendedero by Alejandro Buján (MIT) · https://tendedero.app/"
  static let upstream = URL(string: "https://github.com/alejandrobujan/tendedero")!
  static func describe(_ d: UserDefaults = .standard) -> String {
    let mode = current(d)
    return
      "mode=\(mode.rawValue) autoCopy=\(d.bool(forKey:"copyScreenshots")) peek=\(!d.bool(forKey:"quietHang")) setupComplete=\(d.bool(forKey:"inboxOffered"))"
  }

  // An agent can change the next capture without opening a second GUI or
  // touching the user's clipboard, screenshot destination or current drafts.
  static func command(_ args: [String], defaults d: UserDefaults = .standard) -> Int32? {
    guard let option = args.first, option.hasPrefix("--") else { return nil }
    let usage = "PinMark --mode | --list-modes | --set-mode annotate|copy|text|pin|hang|find"
    switch option {
    case "--list-modes":
      for m in allCases { print("\(m.rawValue)  \(m.title)  \(m.hint)") }
    case "--mode" where args.count == 1:
      d.synchronize()
      print(describe(d))
    case "--set-mode" where args.count == 2:
      guard let mode = Self(rawValue: args[1]) else {
        print(usage)
        return 64
      }
      mode.apply(d)
      guard d.synchronize() else { return 1 }
      print(describe(d))
      print(
        d.bool(forKey: "inboxOffered")
          ? pm("下次截图生效。", "Applies on the next capture.")
          : pm("打开 PinMark 确认截图保存设置。", "Open PinMark to confirm capture settings."))
    case "--help": print(usage)
    default:
      print(usage)
      return 64
    }
    print(credit)
    print(
      pm(
        "在「更多晾衣绳选项」探索原作功能。也可以让 Codex 按你的习惯继续调整。",
        "Explore More line options or ask Codex to adapt the workflow further."))
    return 0
  }
}
