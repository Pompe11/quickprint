import Cocoa
import FinderSync

/// 让「用快印打印」直接出现在访达右键菜单里（不是塞进“服务”子菜单）
final class FinderSync: FIFinderSync {
    private static let appBundleID = "com.mingchenxian.quickprint"

    private func log(_ m: String) {
        guard let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        let url = dir.appendingPathComponent("qpfs.log")
        let line = Data("[\(Date().timeIntervalSince1970)] \(m)\n".utf8)
        if let fh = try? FileHandle(forWritingTo: url) {
            fh.seekToEndOfFile(); fh.write(line); try? fh.close()
        } else {
            try? line.write(to: url)
        }
    }

    override init() {
        super.init()
        // 监听范围：整个磁盘（沙箱里对 / 只授予只读观察，够用了）
        // iCloud 云盘的 CloudDocs 是 FileProvider 域，光写 "/" 拿不到「文稿」「桌面」里的右键回调。
        // 沙箱里通常看不到这个路径，能挂上就挂上，挂不上就靠 NSServices 兜底（见 README）。
        var roots = [URL(fileURLWithPath: "/")]
        let cloud = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        if FileManager.default.fileExists(atPath: cloud.path) { roots.append(cloud) }
        FIFinderSyncController.default().directoryURLs = Set(roots)
        let watched = FIFinderSyncController.default().directoryURLs.map(\.path).sorted().joined(separator: ",")
        log("init ok watched=[\(watched)]")
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        log("menu(for:) kind=\(menuKind.rawValue) selected=\(FIFinderSyncController.default().selectedItemURLs()?.count ?? 0)")
        guard menuKind == .contextualMenuForItems || menuKind == .contextualMenuForContainer else {
            return nil
        }
        let menu = NSMenu(title: "")
        let item = NSMenuItem(title: "用快印打印", action: #selector(printSelection(_:)), keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: "printer.fill", accessibilityDescription: nil)
        menu.addItem(item)
        return menu
    }

    @objc private func printSelection(_ sender: Any?) {
        let urls = FIFinderSyncController.default().selectedItemURLs() ?? []
        log("printSelection urls=\(urls.count)")
        guard !urls.isEmpty else { return }
        // 沙箱内的扩展没有权限直接 open 外部 .app（permErr -54），改用自定义 URL scheme 唤起快印
        let joined = urls.map { $0.path }.joined(separator: "|")
        guard let enc = joined.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let link = URL(string: "kuaiyin://print?p=\(enc)") else {
            NSSound.beep()
            return
        }
        if NSWorkspace.shared.open(link) {
            log("open scheme ok (\(urls.count) files)")
        } else {
            log("open scheme failed")
        }
    }
}
