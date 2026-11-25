import SwiftUI
import AppKit
import Combine
import PDFKit
import UniformTypeIdentifiers

// MARK: - 选项

enum DuplexMode: String, CaseIterable, Hashable {
    case oneSided, twoSided
    var label: String { self == .oneSided ? "单面" : "双面" }
    var lpValue: String { self == .oneSided ? "None" : "DuplexFront" }
}

enum BindingEdge: String, CaseIterable, Hashable {
    case longEdge, shortEdge
    var label: String { self == .longEdge ? "长边" : "短边" }
    var lpValue: String { self == .longEdge ? "Left" : "Top" }
}

/// 队列能选的一个值（纸盒、装订位置…），value 是传给 lp 的 PPD 关键字。
struct CapChoice: Identifiable, Hashable {
    let value: String
    let label: String
    var id: String { value }
}

/// 从 CUPS 探出来的队列能力。不是照着某一台机器写死的：
/// 读的是 `lpoptions -p <queue> -l`（每台装好驱动的队列都有），
/// 所以佳能 UFR II、通用 PostScript、惠普/兄弟的 PPD 都能用同一套逻辑。
struct QueueCaps {
    var duplexKey: String?        // CNDuplex / Duplex / JCLDuplex …
    var oneSidedValue: String?    // 单面对应的值
    var duplexLongValue: String?  // 双面（长边）
    var duplexShortValue: String? // 双面（短边）；有些驱动把它编在同一个键里
    var bindKey: String?          // BindEdge（佳能另开一个键管装订边）
    var bindLongValue: String?
    var bindShortValue: String?
    var trayKey: String?          // InputSlot / MediaSource …
    var trays: [CapChoice] = []
    var stapleKey: String?
    var stapleValue: String?
    var tonerKey: String?
    var tonerValue: String?

    var hasDuplex: Bool { duplexKey != nil && oneSidedValue != nil && duplexLongValue != nil }
    var canChooseEdge: Bool { hasDuplex && (bindKey != nil || duplexShortValue != nil) }
    var hasStaple: Bool { stapleKey != nil && stapleValue != nil }
    var hasTonerSave: Bool { tonerKey != nil && tonerValue != nil }

    static let unknown = QueueCaps()
}

extension QueueCaps {
    private struct RawOption {
        let label: String
        let values: [String]
        let current: String
    }

    /// 解析 `lpoptions -p <queue> -l` 的行：
    ///   InputSlot/Paper Source: *Auto Manual Cas1 Cas2
    ///   CNDuplex/Print Style: *None DuplexFront
    static func parse(queue: String) -> QueueCaps {
        let r = Shell.run("/usr/bin/lpoptions", ["-p", queue, "-l"], env: ["LANG": "C", "LC_ALL": "C"])
        var opts: [String: RawOption] = [:]
        for line in r.out.split(separator: "\n") {
            let text = line.trimmingCharacters(in: .whitespaces)
            guard let colon = text.firstIndex(of: ":") else { continue }
            var head = String(text[..<colon])
            let tail = String(text[text.index(after: colon)...])
            var label = head
            if let slash = head.firstIndex(of: "/") {
                label = String(head[head.index(after: slash)...])
                head = String(head[..<slash])
            }
            let key = head.trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            var values: [String] = []
            var current = ""
            for token in tail.split(whereSeparator: { $0 == " " || $0 == "\t" }) {
                var t = String(token)
                if t.hasPrefix("*") { t.removeFirst(); current = t }
                if !t.isEmpty { values.append(t) }
            }
            guard !values.isEmpty else { continue }
            opts[key] = RawOption(label: label, values: values,
                                  current: current.isEmpty ? values[0] : current)
        }

        var c = QueueCaps()

        // 单双面：佳能用 CNDuplex(None/DuplexFront) + BindEdge(Left/Top…)，
        // 通用 CUPS 用 Duplex(None/DuplexNoTumble/DuplexTumble)，个别驱动只有 True/False。
        let duplexKeys = ["CNDuplex", "Duplex", "JCLDuplex", "Duplexer"]
        let singleNames = ["None", "False", "Off", "one-sided", "OneSided", "Simplex"]
        let longNames = ["DuplexFront", "DuplexNoTumble", "DuplexLongEdge", "LongEdge",
                         "TwoSidedLongEdge", "True", "On"]
        let shortNames = ["DuplexTumble", "DuplexShortEdge", "ShortEdge", "TwoSidedShortEdge"]

        if let dk = duplexKeys.first(where: { opts[$0] != nil }), let o = opts[dk] {
            c.duplexKey = dk
            c.oneSidedValue = singleNames.first { o.values.contains($0) }
            c.duplexLongValue = longNames.first { o.values.contains($0) && $0 != c.oneSidedValue }
            c.duplexShortValue = shortNames.first { o.values.contains($0) && $0 != c.duplexLongValue }
            if let bk = ["BindEdge", "DuplexBind", "BindingEdge", "JCLBindEdge"].first(where: { opts[$0] != nil }),
               let b = opts[bk] {
                c.bindKey = bk
                c.bindLongValue = ["LongEdge", "Left", "Long", "Top"].first { b.values.contains($0) }
                c.bindShortValue = ["ShortEdge", "Top", "Bottom", "Right"]
                    .first { b.values.contains($0) && $0 != c.bindLongValue }
            }
        }

        if let tk = ["InputSlot", "MediaSource", "InputTray", "PaperSource"].first(where: { opts[$0] != nil }),
           let t = opts[tk] {
            c.trayKey = tk
            c.trays = t.values.map { CapChoice(value: $0, label: trayLabel($0)) }
        }

        if let sk = ["CNStaple", "Staple", "StapleMode", "JCLStaple"].first(where: { opts[$0] != nil }),
           let s = opts[sk], let on = ["True", "On", "Staple"].first(where: { s.values.contains($0) }) {
            c.stapleKey = sk
            c.stapleValue = on
        }
        if let kk = ["CNTonerSaving", "TonerSave", "TonerSaving", "EconoMode"].first(where: { opts[$0] != nil }),
           let s = opts[kk], let on = ["True", "On"].first(where: { s.values.contains($0) }) {
            c.tonerKey = kk
            c.tonerValue = on
        }
        return c
    }

    /// 把 PPD 的关键字翻成人话：Auto→自动选择，Cas2/Tray2/Drawer2→纸盒 2，Manual/Bypass→手送台
    static func trayLabel(_ value: String) -> String {
        let v = value.lowercased()
        if v == "auto" { return "自动选择" }
        if v.contains("manual") || v.contains("bypass") || v.contains("by-pass")
            || v == "mp" || v.contains("multipurpose") { return "手送台" }
        if let firstDigit = value.firstIndex(where: { $0.isNumber }) {
            let digits = value[firstDigit...].prefix(while: { $0.isNumber })
            if !digits.isEmpty { return "纸盒 \(digits)" }
        }
        return value
    }

    /// 老版本存的是 auto/cas1/cas2/manual 这种枚举名，转成 PPD 关键字
    static func legacyTrayValue(_ old: String) -> String {
        switch old {
        case "cas1": return "Cas1"
        case "cas2": return "Cas2"
        case "cas3": return "Cas3"
        case "cas4": return "Cas4"
        case "manual": return "Manual"
        default: return "Auto"
        }
    }

    /// 顺带把纸盒里装的纸告诉用户（"纸盒 1 · A4"）。拿不到就只显示名字，不影响打印。
    static func sizeHints(queue: String) -> (numbers: [Int: String], manual: String?) {
        let v = Shell.run("/usr/bin/lpstat", ["-v", queue], env: ["LANG": "C", "LC_ALL": "C"])
        guard let host = host(fromDeviceURI: v.out) else { return ([:], nil) }
        let r = Shell.run("/usr/bin/ipptool", ["-tv", "ipp://\(host)/ipp/print", "get-printer-attributes.test"],
                          env: ["LANG": "C", "LC_ALL": "C"])
        guard let line = r.out.split(separator: "\n").first(where: { $0.contains("printer-input-tray") }),
              let eq = line.firstIndex(of: "=") else { return ([:], nil) }
        var numbers: [Int: String] = [:]
        var manual: String? = nil
        for chunk in line[line.index(after: eq)...].split(separator: ",") {
            var name = ""
            var feed = 0
            var xfeed = 0
            for pair in chunk.split(separator: ";") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                guard kv.count == 2 else { continue }
                let k = kv[0].trimmingCharacters(in: .whitespaces)
                let val = kv[1].replacingOccurrences(of: "\\ ", with: " ")
                if k == "name" { name = val }
                if k == "mediafeed" { feed = Int(val) ?? 0 }
                if k == "mediaxfeed" { xfeed = Int(val) ?? 0 }
            }
            guard let shown = paperName(feed: feed, xfeed: xfeed) else { continue }
            let lower = name.lowercased()
            if lower.contains("bypass") || lower.contains("manual") {
                manual = shown
            } else if let d = name.firstIndex(where: { $0.isNumber }) {
                let digits = name[d...].prefix(while: { $0.isNumber })
                if let n = Int(digits) { numbers[n] = shown }
            }
        }
        return (numbers, manual)
    }

    private static func host(fromDeviceURI text: String) -> String? {
        guard let r = text.range(of: "://") else { return nil }
        var rest = String(text[r.upperBound...])
        for stop in ["/", "?", " "] {
            if let i = rest.firstIndex(of: Character(stop)) { rest = String(rest[..<i]) }
        }
        if let at = rest.lastIndex(of: "@") { rest = String(rest[rest.index(after: at)...]) }
        guard !rest.isEmpty else { return nil }
        if rest.hasPrefix("127.0.0.1") || rest.hasPrefix("localhost") { return nil }
        return rest
    }

    private static func paperName(feed: Int, xfeed: Int) -> String? {
        guard feed > 0, xfeed > 0 else { return nil }
        let a = min(feed, xfeed) / 100
        let b = max(feed, xfeed) / 100
        let table: [(Int, Int, String)] = [
            (210, 297, "A4"), (148, 210, "A5"), (105, 148, "A6"),
            (297, 420, "A3"), (257, 364, "B4"), (182, 257, "B5"),
            (216, 279, "Letter"), (216, 356, "Legal"), (320, 450, "SRA3")
        ]
        for (w, h, name) in table where abs(w - a) <= 1 && abs(h - b) <= 1 { return name }
        return nil
    }
}

// MARK: - Shell

struct ShellResult { var code: Int32; var out: String; var err: String }

enum Shell {
    static func run(_ path: String, _ args: [String], env: [String: String]? = nil) -> ShellResult {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        if let env {
            var e = ProcessInfo.processInfo.environment
            for (k, v) in env { e[k] = v }
            p.environment = e
        }
        let o = Pipe(); let er = Pipe()
        p.standardOutput = o; p.standardError = er
        do { try p.run() } catch {
            return ShellResult(code: -1, out: "", err: error.localizedDescription)
        }
        let od = o.fileHandleForReading.readDataToEndOfFile()
        let ed = er.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return ShellResult(code: p.terminationStatus,
                           out: String(data: od, encoding: .utf8) ?? "",
                           err: String(data: ed, encoding: .utf8) ?? "")
    }
}

// MARK: - 文件项

struct PrintItem: Identifiable, Hashable {
    let id = UUID()
    var url: URL
    var pages: Int
    var range: String = ""
    var sizeText: String
    var thumb: NSImage?

    var name: String { url.lastPathComponent }

    var effectivePages: Int {
        let trimmed = range.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return pages }
        var total = 0
        for token in trimmed.split(separator: ",") {
            let part = token.trimmingCharacters(in: .whitespaces)
            if part.contains("-") {
                let b = part.split(separator: "-")
                if b.count == 2, let lo = Int(b[0]), let hi = Int(b[1]), hi >= lo { total += (hi - lo + 1) }
            } else if Int(part) != nil {
                total += 1
            }
        }
        return total > 0 ? min(total, pages) : pages
    }

    static func == (lhs: PrintItem, rhs: PrintItem) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

// MARK: - 模型

final class PrintModel: ObservableObject {
    /// 没存过、也探测不到默认队列时用它；空串表示「让 lpstat -e 去发现」
    static let fallbackQueue = ""
    private let d = UserDefaults.standard

    @Published var items: [PrintItem] = []
    @Published var duplex: DuplexMode = .oneSided { didSet { save() } }
    @Published var binding: BindingEdge = .longEdge { didSet { save() } }
    @Published var trayValue: String = "Auto" { didSet { save() } }
    /// 当前队列探到的能力（切队列就重探）
    @Published var caps: QueueCaps = .unknown
    @Published var capsLoaded = false
    @Published var trays: [CapChoice] = [CapChoice(value: "Auto", label: "自动选择")]
    @Published var copies: Int = 1 {
        didSet {
            let clamped = min(99, max(1, copies))
            if clamped != copies { copies = clamped; return }
            save()
        }
    }
    @Published var staple: Bool = false { didSet { save() } }
    @Published var tonerSave: Bool = false { didSet { save() } }
    @Published var queue: String = PrintModel.fallbackQueue { didSet { save(); refreshStatus(); loadCaps() } }
    @Published var queues: [String] = []
    /// 队列名 → 打印机显示名（printer-info），例如 Canon_iR2925 → 前台打印机
    @Published var queueNames: [String: String] = [:]

    func name(of queue: String) -> String {
        let n = queueNames[queue] ?? ""
        return n.isEmpty ? queue : n
    }
    @Published var statusText: String = "正在查询打印机…"
    @Published var healthy: Bool = true
    @Published var pendingJobs: Int = 0
    @Published var isPrinting = false
    @Published var banner: String? = nil
    @Published var errorText: String? = nil

    init() {
        if let v = d.string(forKey: "queue"), !v.isEmpty { queue = v }
        if let v = d.string(forKey: "duplex"), let m = DuplexMode(rawValue: v) { duplex = m }
        if let v = d.string(forKey: "binding"), let m = BindingEdge(rawValue: v) { binding = m }
        if let v = d.string(forKey: "tray"), !v.isEmpty { trayValue = v }
        else if let old = d.string(forKey: "source") { trayValue = QueueCaps.legacyTrayValue(old) }
        copies = max(1, d.integer(forKey: "copies"))
        staple = d.bool(forKey: "staple")
        tonerSave = d.bool(forKey: "tonerSave")
        // 一次性迁移：老版本默认双面，改成单面后把已存的值也翻过来（只做一次，之后听用户的）
        if !d.bool(forKey: "duplexDefaultMigrated") {
            duplex = .oneSided
            d.set(true, forKey: "duplexDefaultMigrated")
        }
        caps = QueueCaps.parse(queue: queue)
        capsLoaded = true
        applyCaps()
        loadQueues()
        refreshStatus()
        loadTraySizes()
    }

    /// 把探到的能力套到界面：纸盒列表、失效的旧选择回落到「自动」
    func applyCaps() {
        trays = caps.trays.isEmpty ? [CapChoice(value: "Auto", label: "自动选择")] : caps.trays
        if !trays.contains(where: { $0.value == trayValue }) {
            trayValue = trays.first(where: { $0.value.lowercased() == "auto" })?.value ?? trays[0].value
        }
        if !caps.canChooseEdge { binding = .longEdge }
    }

    /// 切队列时重探能力（不同 PPD 支持的选项完全不一样）
    func loadCaps() {
        let q = queue
        DispatchQueue.global(qos: .utility).async {
            let c = QueueCaps.parse(queue: q)
            DispatchQueue.main.async {
                guard q == self.queue else { return }
                self.caps = c
                self.capsLoaded = true
                self.applyCaps()
                self.loadTraySizes()
            }
        }
    }

    /// 用 IPP 问一下打印机：每个纸盒里装的是什么纸，补到标签上
    func loadTraySizes() {
        guard caps.trayKey != nil else { return }
        let q = queue
        DispatchQueue.global(qos: .utility).async {
            let hints = QueueCaps.sizeHints(queue: q)
            guard !hints.numbers.isEmpty || hints.manual != nil else { return }
            DispatchQueue.main.async {
                guard q == self.queue else { return }
                let known = Set(hints.numbers.keys)
                // 打印机只报了 1、2 号抽屉，就把 PPD 里挂着的 Cas3/Cas4 收起来——
                // 选了没有硬件的纸盒只会让作业卡在队列里。
                self.trays = self.caps.trays.compactMap { choice -> CapChoice? in
                    let lower = choice.value.lowercased()
                    if lower == "auto" { return choice }
                    if lower.contains("manual") || lower.contains("bypass") {
                        guard let size = hints.manual else { return choice }
                        return CapChoice(value: choice.value, label: choice.label + " · " + size)
                    }
                    guard let d = choice.value.firstIndex(where: { $0.isNumber }) else { return choice }
                    let digits = choice.value[d...].prefix(while: { $0.isNumber })
                    guard let n = Int(digits) else { return choice }
                    guard known.contains(n) else { return nil }
                    guard let size = hints.numbers[n] else { return choice }
                    return CapChoice(value: choice.value, label: choice.label + " · " + size)
                }
                if !self.trays.isEmpty, !self.trays.contains(where: { $0.value == self.trayValue }) {
                    self.trayValue = self.trays.first(where: { $0.value.lowercased() == "auto" })?.value
                        ?? self.trays[0].value
                }
            }
        }
    }

    func save() {
        d.set(queue, forKey: "queue")
        d.set(duplex.rawValue, forKey: "duplex")
        d.set(binding.rawValue, forKey: "binding")
        d.set(trayValue, forKey: "tray")
        d.set(copies, forKey: "copies")
        d.set(staple, forKey: "staple")
        d.set(tonerSave, forKey: "tonerSave")
    }

    var totalPages: Int { items.reduce(0) { $0 + $1.effectivePages } }

    var sheetCount: Int {
        let perCopy = items.reduce(0) { partial, item in
            let p = item.effectivePages
            return partial + (duplex == .oneSided ? p : (p + 1) / 2)
        }
        return perCopy * copies
    }

    var summaryText: String {
        if items.isEmpty { return "把 PDF 拖进来，或按 ⌘O 选择" }
        return "\(items.count) 个文件 · \(totalPages) 页 · 预计 \(sheetCount) 张纸"
    }

    var statusLine: String {
        pendingJobs > 0 ? "\(statusText) · \(pendingJobs) 个任务排队" : statusText
    }

    /// 取 CUPS 里用户可见的打印机名（系统设置里改的就是这个字段）
    private static func printerInfo(for queue: String) -> String? {
        let r = Shell.run("/usr/bin/lpoptions", ["-p", queue], env: ["LANG": "C", "LC_ALL": "C"])
        guard let range = r.out.range(of: "printer-info=") else { return nil }
        var rest = r.out[range.upperBound...]
        if rest.hasPrefix("'") {
            rest = rest.dropFirst()
            if let end = rest.firstIndex(of: "'") { return String(rest[..<end]) }
            return String(rest)
        }
        if let sp = rest.firstIndex(of: " ") { return String(rest[..<sp]) }
        return String(rest)
    }

    func loadQueues() {
        DispatchQueue.global(qos: .utility).async {
            let r = Shell.run("/usr/bin/lpstat", ["-e"], env: ["LANG": "C", "LC_ALL": "C"])
            var found: [String] = []
            for line in r.out.split(separator: "\n") {
                let s = line.trimmingCharacters(in: .whitespaces)
                if !s.isEmpty { found.append(s) }
            }
            var names: [String: String] = [:]
            for q in found {
                if let info = Self.printerInfo(for: q), !info.isEmpty { names[q] = info }
            }
            let def = Shell.run("/usr/bin/lpstat", ["-d"], env: ["LANG": "C", "LC_ALL": "C"])
            // 输出带本地化前缀（「系统默认目的位置：xxx」/「system default destination: xxx」），
            // 冒号后才是队列名；CUPS 不认 LANG=C，不能按空格切词
            let defaultQueue = def.out.components(separatedBy: CharacterSet(charactersIn: "：:"))
                .last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            DispatchQueue.main.async {
                self.queueNames = names
                self.queues = found
                guard !found.isEmpty else { return }
                if !found.contains(self.queue) {
                    self.queue = found.contains(defaultQueue) ? defaultQueue : (found.first ?? "")
                    self.save()
                }
            }
        }
    }

    func refreshStatus() {
        let q = queue
        DispatchQueue.global(qos: .utility).async {
            let exists = Shell.run("/usr/bin/lpstat", ["-p", q], env: ["LANG": "C", "LC_ALL": "C"])
            let accepting = Shell.run("/usr/bin/lpstat", ["-a", q], env: ["LANG": "C", "LC_ALL": "C"])
            let jobs = Shell.run("/usr/bin/lpstat", ["-o", q], env: ["LANG": "C", "LC_ALL": "C"])
            let jobCount = jobs.out.split(separator: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
            var text = "就绪"
            var ok = true
            if exists.code != 0 { text = "找不到队列"; ok = false }
            else if accepting.code != 0 { text = "队列已暂停"; ok = false }
            else if jobCount > 0 { text = "正在打印" }
            DispatchQueue.main.async {
                self.statusText = text
                self.healthy = ok
                self.pendingJobs = jobCount
            }
        }
    }

    func add(_ urls: [URL]) {
        var expanded: [URL] = []
        for u in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir), isDir.boolValue {
                let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil,
                                                       options: [.skipsHiddenFiles, .skipsPackageDescendants])
                while let child = e?.nextObject() as? URL {
                    if child.pathExtension.lowercased() == "pdf" { expanded.append(child) }
                }
            } else {
                expanded.append(u)
            }
        }
        let existing = Set(items.map { $0.url.standardizedFileURL.path })
        var fresh: [PrintItem] = []
        for url in expanded {
            let path = url.standardizedFileURL.path
            guard !existing.contains(path), FileManager.default.fileExists(atPath: path) else { continue }
            let ext = url.pathExtension.lowercased()
            guard ext == "pdf" || ["png", "jpg", "jpeg", "tif", "tiff", "heic"].contains(ext) else { continue }
            var pages = 1
            var thumb: NSImage? = nil
            if ext == "pdf", let doc = PDFDocument(url: url) {
                pages = max(1, doc.pageCount)
                if let page = doc.page(at: 0) {
                    thumb = page.thumbnail(of: NSSize(width: 72, height: 92), for: .cropBox)
                }
            } else {
                thumb = NSImage(contentsOf: url)
            }
            let attrs = try? FileManager.default.attributesOfItem(atPath: path)
            let bytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            let sizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            fresh.append(PrintItem(url: url, pages: pages, sizeText: sizeText, thumb: thumb))
        }
        if !fresh.isEmpty {
            items.append(contentsOf: fresh)
            flash("已加入 \(fresh.count) 个文件")
        }
    }

    func setRange(_ id: UUID, _ text: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        // 只保留数字、逗号、连字符和空格，避免把非法字符传给 lp
        let cleaned = String(text.filter { $0.isNumber || $0 == "," || $0 == "-" || $0 == " " })
        items[idx].range = String(cleaned.prefix(40))
    }

    func remove(_ id: UUID) { items.removeAll { $0.id == id } }
    func clear() { items.removeAll() }

    func flash(_ text: String) {
        banner = text
        let current = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
            if self.banner == current { self.banner = nil }
        }
    }

    /// 只发这个队列真的支持的键——不支持就不发，交给驱动自己的默认
    func commonArgs() -> [String] {
        var a: [String] = []
        if caps.hasDuplex, let key = caps.duplexKey,
           let single = caps.oneSidedValue, let long = caps.duplexLongValue {
            if duplex == .oneSided {
                a += ["-o", key + "=" + single]
            } else if binding == .shortEdge, let short = caps.duplexShortValue {
                a += ["-o", key + "=" + short]
            } else {
                a += ["-o", key + "=" + long]
            }
            if duplex == .twoSided, let bk = caps.bindKey {
                let bv = binding == .shortEdge ? caps.bindShortValue : caps.bindLongValue
                if let bv { a += ["-o", bk + "=" + bv] }
            }
        }
        if let trayKey = caps.trayKey, !trayValue.isEmpty {
            a += ["-o", trayKey + "=" + trayValue]
        }
        if staple, let k = caps.stapleKey, let v = caps.stapleValue { a += ["-o", k + "=" + v] }
        if tonerSave, let k = caps.tonerKey, let v = caps.tonerValue { a += ["-o", k + "=" + v] }
        if copies > 1 { a += ["-n", String(copies)] }
        return a
    }

    func submit() {
        guard !items.isEmpty, !isPrinting else { return }
        guard !queue.isEmpty else { errorText = "没有可用的打印队列，先去系统设置里添加打印机"; return }
        isPrinting = true
        errorText = nil
        let snapshot = items
        let q = queue
        let base = commonArgs()
        let allDefault = snapshot.allSatisfy { $0.range.trimmingCharacters(in: .whitespaces).isEmpty }
        DispatchQueue.global(qos: .userInitiated).async {
            var ok = 0
            var failures: [String] = []
            if allDefault {
                let paths = snapshot.map { $0.url.path }
                let res = Shell.run("/usr/bin/lp", ["-d", q] + base + paths, env: ["LANG": "C", "LC_ALL": "C"])
                if res.code == 0 { ok = snapshot.count }
                else { failures.append(res.err.trimmingCharacters(in: .whitespacesAndNewlines)) }
            } else {
                for item in snapshot {
                    var args = base
                    let r = item.range.trimmingCharacters(in: .whitespaces)
                    if !r.isEmpty { args += ["-o", "page-ranges=" + r] }
                    args.append(item.url.path)
                    let res = Shell.run("/usr/bin/lp", ["-d", q] + args, env: ["LANG": "C", "LC_ALL": "C"])
                    if res.code == 0 { ok += 1 }
                    else { failures.append(item.name + "：" + res.err.trimmingCharacters(in: .whitespacesAndNewlines)) }
                }
            }
            DispatchQueue.main.async {
                self.isPrinting = false
                if failures.isEmpty {
                    self.items.removeAll()
                    self.flash("已提交 \(ok) 个文件")
                } else {
                    self.flash("成功 \(ok) 个，失败 \(failures.count) 个")
                    self.errorText = failures.joined(separator: "\n")
                }
                self.refreshStatus()
            }
        }
    }
}
// MARK: - 界面

struct PrintView: View {
    @ObservedObject var model: PrintModel
    @State private var dropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            header
            content
            footer
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay { dropOverlay }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            FileDrop.load(providers) { urls in
                withAnimation(.snappy(duration: 0.25)) { model.add(urls) }
            }
            return true
        }
        .alert("部分文件提交失败", isPresented: Binding(
            get: { model.errorText != nil },
            set: { if !$0 { model.errorText = nil } }
        )) {
            Button("好", role: .cancel) { model.errorText = nil }
        } message: {
            Text(model.errorText ?? "")
        }
        .frame(minWidth: 800, minHeight: 580)
    }

    // MARK: 顶栏
    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "printer.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.tint)
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 3) {
                Text("快印").font(.system(size: 15, weight: .semibold))
                HStack(spacing: 5) {
                    Circle()
                        .fill(model.healthy ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(model.statusLine)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 12)

            if let banner = model.banner {
                Text(banner)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.tint)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
            }

            if !model.items.isEmpty {
                Button("清空") {
                    withAnimation(.snappy) { model.clear() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }

            Button(action: openPanel) {
                Label("添加文件", systemImage: "plus")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .animation(.snappy(duration: 0.22), value: model.banner)
    }

    // MARK: 列表 / 空状态
    private var content: some View {
        ZStack {
            if model.items.isEmpty {
                emptyState
                    .transition(.opacity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(model.items) { item in
                            ItemRow(item: item, model: model)
                                .transition(.asymmetric(
                                    insertion: .move(edge: .top).combined(with: .opacity),
                                    removal: .opacity.combined(with: .scale(scale: 0.97))
                                ))
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 2)
                    .padding(.bottom, 16)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.snappy(duration: 0.25), value: model.items.count)
    }

    private var emptyState: some View {
        VStack(spacing: 9) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.quaternary)
            Text("把 PDF 拖到这里")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.secondary)
            Text("可一次放入多个文件，或按 ⌘O 选择")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
        }
        .offset(y: -12)
    }

    @ViewBuilder
    private var dropOverlay: some View {
        if dropTargeted {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.accentColor.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                )
                .padding(8)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    // MARK: 底栏
    private var footer: some View {
        VStack(spacing: 12) {
            HStack(alignment: .bottom, spacing: 18) {
                FieldBox(caption: "打印机") {
                    if model.queues.isEmpty {
                        Text("未发现打印机")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 168, height: 22, alignment: .leading)
                    } else {
                        Picker("", selection: $model.queue) {
                            ForEach(model.queues, id: \.self) { Text(model.name(of: $0)).tag($0) }
                        }
                        .labelsHidden()
                        .frame(width: 168)
                    }
                }

                if !model.capsLoaded || model.caps.hasDuplex {
                    FieldBox(caption: "单双面") {
                        Picker("", selection: $model.duplex) {
                            ForEach(DuplexMode.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 132)
                    }
                }

                if model.capsLoaded && model.caps.canChooseEdge {
                    FieldBox(caption: "装订边") {
                        Picker("", selection: $model.binding) {
                            ForEach(BindingEdge.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 132)
                        .disabled(model.duplex == .oneSided)
                    }
                }

                if !model.trays.isEmpty {
                    FieldBox(caption: "纸盒") {
                        Picker("", selection: $model.trayValue) {
                            ForEach(model.trays) { Text($0.label).tag($0.value) }
                        }
                        .labelsHidden()
                        .frame(width: 150)
                    }
                }

                FieldBox(caption: "份数") {
                    HStack(spacing: 4) {
                        TextField("", value: $model.copies, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.center)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .frame(width: 38)
                        Stepper("", value: $model.copies, in: 1...99)
                            .labelsHidden()
                    }
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 14) {
                if !model.capsLoaded || model.caps.hasStaple {
                    Toggle("装订", isOn: $model.staple)
                        .toggleStyle(.checkbox)
                        .disabled(model.duplex == .oneSided)
                }
                if !model.capsLoaded || model.caps.hasTonerSave {
                    Toggle("省粉", isOn: $model.tonerSave)
                        .toggleStyle(.checkbox)
                }

                Spacer(minLength: 0)

                Text(model.summaryText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)

                Button(action: { model.submit() }) {
                    HStack(spacing: 6) {
                        if model.isPrinting { ProgressView().controlSize(.small) }
                        Text(model.isPrinting ? "提交中…" : "打印")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .frame(minWidth: 84)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(model.items.isEmpty || model.isPrinting)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
        }
    }

    private func openPanel() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        p.allowedContentTypes = [.pdf, .image]
        p.prompt = "加入"
        if p.runModal() == .OK {
            withAnimation(.snappy(duration: 0.25)) { model.add(p.urls) }
        }
    }
}

// MARK: - 小组件

struct FieldBox<Content: View>: View {
    let caption: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(caption)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.tertiary)
            content
        }
    }
}

struct ItemRow: View {
    let item: PrintItem
    @ObservedObject var model: PrintModel
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            thumbnail

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(item.pages) 页 · \(item.sizeText)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            TextField("全部", text: Binding(
                get: { item.range },
                set: { model.setRange(item.id, $0) }
            ))
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 11, design: .monospaced))
            .multilineTextAlignment(.center)
            .frame(width: 92)
            .help("页码范围，例如 1-3,5（留空为全部）")

            Button {
                withAnimation(.snappy(duration: 0.22)) { model.remove(item.id) }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(hover ? Color.secondary : Color.secondary.opacity(0.32))
            }
            .buttonStyle(.plain)
            .help("移除")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(hover ? 0.075 : 0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }

    private var thumbnail: some View {
        Group {
            if let img = item.thumb {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "doc")
                    .font(.system(size: 18))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: 42, height: 54)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
        )
    }
}

// MARK: - 拖放解析

final class FileDrop {
    static func load(_ providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) {
        let box = Box()
        let group = DispatchGroup()
        for p in providers {
            guard p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else { continue }
            group.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                if let url { box.add(url) }
                group.leave()
            }
        }
        group.notify(queue: .main) { completion(box.urls) }
    }

    private final class Box {
        private let lock = NSLock()
        private var store: [URL] = []
        func add(_ u: URL) { lock.lock(); store.append(u); lock.unlock() }
        var urls: [URL] { lock.lock(); defer { lock.unlock() }; return store }
    }
}

// MARK: - 窗口 / 菜单 / 服务

final class MainWindowController: NSWindowController {
    let model = PrintModel()

    init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        win.title = "快印"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.minSize = NSSize(width: 820, height: 600)
        win.center()
        win.setFrameAutosaveName("QuickPrintWindow")
        super.init(window: win)

        let host = NSHostingController(rootView: PrintView(model: model))
        win.contentViewController = host
        win.setContentSize(NSSize(width: 960, height: 700))
        buildMenu()
        // SwiftUI 会把第一个文本框（份数）设成第一响应者，出现蓝色焦点环；启动后清掉
        DispatchQueue.main.async { win.makeFirstResponder(nil) }
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc func openFiles() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        p.allowedContentTypes = [.pdf, .image]
        p.prompt = "加入"
        p.beginSheetModal(for: window!) { resp in
            guard resp == .OK else { return }
            self.model.add(p.urls)
        }
    }

    @objc func printAll() { model.submit() }
    @objc func clearAll() { model.clear() }

    private func buildMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu
        appMenu.addItem(withTitle: "关于快印", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏快印", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出快印", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let fileItem = NSMenuItem()
        main.addItem(fileItem)
        let fileMenu = NSMenu(title: "文件")
        fileItem.submenu = fileMenu
        let open = NSMenuItem(title: "添加文件…", action: #selector(openFiles), keyEquivalent: "o")
        open.target = self
        fileMenu.addItem(open)
        let pr = NSMenuItem(title: "打印", action: #selector(printAll), keyEquivalent: "p")
        pr.target = self
        fileMenu.addItem(pr)
        fileMenu.addItem(.separator())
        let cl = NSMenuItem(title: "清空列表", action: #selector(clearAll), keyEquivalent: "")
        cl.target = self
        fileMenu.addItem(cl)
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let editItem = NSMenuItem()
        main.addItem(editItem)
        let editMenu = NSMenu(title: "编辑")
        editItem.submenu = editMenu
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let helpItem = NSMenuItem()
        main.addItem(helpItem)
        let helpMenu = NSMenu(title: "帮助")
        helpItem.submenu = helpMenu
        let diag = NSMenuItem(title: "复制诊断信息", action: #selector(copyDiagnostics), keyEquivalent: "d")
        diag.keyEquivalentModifierMask = [.command, .shift]
        diag.target = self
        helpMenu.addItem(diag)

        NSApp.mainMenu = main
    }

    /// 提 issue 用：把当前队列能力、生成的 lp 参数一起拷到剪贴板
    @objc private func copyDiagnostics() {
        let m = model
        var lines: [String] = []
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        lines.append("快印 \(version) · macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("队列: \(m.queue) — \(m.name(of: m.queue))")
        lines.append("本次参数: lp -d \(m.queue) " + m.commonArgs().joined(separator: " "))
        lines.append("单双面: key=\(m.caps.duplexKey ?? "—") 单=\(m.caps.oneSidedValue ?? "—") 长=\(m.caps.duplexLongValue ?? "—") 短=\(m.caps.duplexShortValue ?? "—")")
        lines.append("装订边: key=\(m.caps.bindKey ?? "—") \(m.caps.bindLongValue ?? "—")/\(m.caps.bindShortValue ?? "—")")
        lines.append("纸盒: key=\(m.caps.trayKey ?? "—") " + m.trays.map { "\($0.value)=\($0.label)" }.joined(separator: ", "))
        lines.append("其它: 装订=\(m.caps.stapleKey ?? "—") 省粉=\(m.caps.tonerKey ?? "—")")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        model.flash("诊断信息已复制")
    }

    func addURLs(_ urls: [URL]) {
        model.add(urls)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}

final class ServiceProvider: NSObject {
    weak var delegate: AppDelegate?
    @objc func printFiles(_ pboard: NSPasteboard, userData: String,
                          error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let urls = pboard.readObjects(forClasses: [NSURL.self],
                                      options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else { return }
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            self.delegate?.controller?.addURLs(urls)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var controller: MainWindowController!
    private var pending: [URL] = []
    private let services = ServiceProvider()

    func applicationDidFinishLaunching(_ notification: Notification) {
        services.delegate = self
        NSApp.servicesProvider = services
        NSUpdateDynamicServices()
        controller = MainWindowController()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if !pending.isEmpty {
            let batch = pending
            pending.removeAll()
            DispatchQueue.main.async { self.controller.addURLs(batch) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let c = controller { c.addURLs(urls) } else { pending.append(contentsOf: urls) }
    }

    // MARK: - 访达扩展唤起：kuaiyin://print?p=<百分号编码的路径，用 | 分隔>

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURL(_:withReply:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL))
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        guard let raw = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: raw), url.scheme == "kuaiyin" else { return }
        let urls = Self.filesFromScheme(url)
        guard !urls.isEmpty else { return }
        NSApp.activate(ignoringOtherApps: true)
        if let c = controller { c.addURLs(urls) } else { pending.append(contentsOf: urls) }
    }

    private static func filesFromScheme(_ url: URL) -> [URL] {
        let text = url.absoluteString
        guard let range = text.range(of: "p=") else { return [] }
        let raw = String(text[range.upperBound...])
        let decoded = raw.removingPercentEncoding ?? raw
        return decoded.components(separatedBy: "|").filter { !$0.isEmpty }.map { URL(fileURLWithPath: $0) }
    }
}

// MARK: - 入口

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
