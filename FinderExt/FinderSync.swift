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
        log("init ok")
        // 监听所有位置，右键任何 PDF 都能看到
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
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
