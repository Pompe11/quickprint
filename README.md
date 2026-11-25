# 快印 QuickPrint

把一堆 PDF 拖进来，一次性打出来。macOS 小工具，单文件 Swift 源码，无第三方依赖。

![快印界面](docs/screenshot.png)

## 在访达里右键直接打印

选中几个 PDF 或图片，右键，菜单里就有「用快印打印」。点完它们会进快印的列表，确认参数后按打印。

![访达右键菜单](docs/context-menu.png)

这个菜单项由内嵌的访达扩展提供，不藏在「服务」子菜单里。两件事需要知道：

- iCloud 云盘里的项目拿不到这一项（「桌面与文档」开了同步时，文稿和桌面都算）。扩展收不到 iCloud 路径的右键回调，这时用右键 → 服务 → 用快印打印，效果一样。本地磁盘、外接盘、下载目录都正常。
- 菜单项依赖登记状态。覆盖安装 App 之后要重新登记扩展，否则它会消失，步骤见下面的「编译与安装」。

除了右键，拖到窗口里、拖到 Dock 图标上、按 ⌘O 选文件也都能用。

## 为什么做它

系统自带的批量打印（`lp -d 队列 *.pdf`、Automator、快捷指令）只能传文件名，给不了每个文件的页码范围、单双面、纸盒，也不能在打之前看一眼列表。

更麻烦的是 macOS 26/27 起，第三方 PPD 的自定义分组在打印面板里不渲染。佳能 UFR II 的 Finishing 整节消失，双面、装订边、纸盒这些选项在图形界面里点不出来。

快印绕开打印面板：读队列真实能力，自己画参数，直接交给 `lp`。

## 功能

- 拖入多个 PDF 或图片（TIFF、PNG、JPEG、HEIC）；也能 ⌘O 选，或拖一个文件夹进来递归收 PDF
- 每个文件可以单独填页码范围（`1-3,5`）。都不填时合成一个作业提交，输出连续，中间不插分隔页
- 单双面、装订边、纸盒、份数、装订、省粉，按当前队列真实支持的能力显示，不支持的选项不出现
- 纸盒显示成「纸盒 1 · A4」这样，纸型是现场向打印机问的（IPP `printer-input-tray`）
- ⌘⇧D 复制诊断信息，提 issue 时直接粘贴

## 系统要求

- macOS 14 及以上（开发机 macOS 27.3 上验证）
- 通用二进制，Apple Silicon 与 Intel 都能跑
- 编译需要 Xcode 或至少 Command Line Tools

## 编译与安装

```
./build.sh                                     # 产出 dist/快印.app，内嵌访达扩展，ad-hoc 签名
cp -R "dist/快印.app" /Applications/
xattr -cr /Applications/快印.app

APEX=/Applications/快印.app/Contents/PlugIns/QuickPrintFinder.appex
pluginkit -r "$APEX"                           # 先摘掉旧注册
pluginkit -a "$APEX"
pluginkit -e use -i com.mingchenxian.quickprint.finder
killall Finder                                 # 让访达重新加载扩展
```

放 `~/Applications` 也行，路径换成对应的即可。

覆盖安装之后要重跑 `xattr`、`pluginkit`、`killall Finder` 这几步。换掉的 bundle 在 PlugInKit 里的注册会失效，只做 `pluginkit -a` 有时登记不上，多跑一两遍或者先 `-r` 摘掉再 `-a`。查状态：

```
pluginkit -m -i com.mingchenxian.quickprint.finder -v   # 行首 + 表示已启用
```

没有开发者证书也能自己用（ad-hoc 签名）。发给别人时对方首次要右键 → 打开；想免掉这一步得用 Developer ID 签名并公证。

## 参数怎么落到打印机上

全部走 `lp` 的 PPD 私有选项，键名从 `lpoptions -p <队列> -l` 现场反查。不认识 `CNDuplex` 的机器会用 `Duplex` 这类通用名。

| 界面 | lp 选项 | 取值示例 |
| --- | --- | --- |
| 单双面 | `CNDuplex` / `Duplex` | `None`、`DuplexFront`（佳能）／`DuplexNoTumble`（CUPS 通用） |
| 装订边 | `BindEdge` / `DuplexBind` | `Left`（长边）、`Top`（短边） |
| 纸盒 | `InputSlot` / `MediaSource` | `Auto`、`Cas1`、`Cas2`、`Manual` |
| 装订 | `CNStaple` / `Staple` | `True` |
| 省粉 | `CNTonerSaving` / `TonerSave` | `True` |
| 页码范围 | `page-ranges` | `1-3,5` |
| 份数 | `-n` | 1–99 |

几个实现上的取舍：

- 队列状态用 `lpstat -e/-p/-a/-o` 的退出码和行数判断，不解析文字。CUPS 就算设了 `LANG=C` 也照样输出中文。
- 底栏的打印机名取 `lpoptions -p <队列>` 里的 `printer-info`，也就是系统设置里显示的名字；提交时仍用真实队列名。
- 纸盒只保留打印机真的报了的那些。IPP 说只有 1、2 号抽屉，PPD 里挂着的 Cas3/Cas4 就收起来。

## 结构

- `Sources/main.swift`：`PrintModel`（状态与 `submit()`）、`QueueCaps`（能力探测）、`PrintView`（SwiftUI 界面）、`MainWindowController`（NSWindow、菜单、Apple Event）
- `FinderExt/FinderSync.swift`：访达右键扩展。它是沙箱进程，不读文件内容，只把所选路径编码进 `kuaiyin://print?p=...` 唤起主程序。沙箱里直接 `NSWorkspace.open` 外部 .app 会被拒（`permErr -54`）。
- NSServices 版本保留着（右键 → 服务 → 用快印打印），扩展被关掉或在 iCloud 目录里时当备用入口。
- `build.sh` 在临时目录里编译签名，最后用 `ditto --norsrc --noextattr` 拷回项目目录。项目放在 iCloud 云盘时，FileProvider 会给 bundle 打上 `com.apple.FinderInfo` 之类的属性，codesign 会直接拒签（`resource fork, Finder information, or similar detritus not allowed`）。
- 扩展编译必须带 `-Xlinker -e -Xlinker _NSExtensionMain`，否则进程起来就退出，访达日志报 `Failed to check-in, peer may have been unloaded`。

## 排查

| 现象 | 处理 |
| --- | --- |
| 顶栏「找不到队列」 | `lpstat -e` 看不到打印机，去系统设置里重加 |
| 「队列已暂停」 | `cupsenable <队列>` |
| 参数没生效 | `lpoptions -p <队列> -l` 里要能看到 CNDuplex/BindEdge/InputSlot 这些键；看不到说明挂的是通用驱动（AirPrint / IPP Everywhere），不是厂商驱动 |
| 右键菜单不出现 | 重跑安装里的 `pluginkit` 三步；iCloud 目录换用「服务」菜单；扩展日志在 `~/Library/Containers/com.mingchenxian.quickprint.finder/Data/Library/Caches/qpfs.log` |
| 其它 | ⌘⇧D 复制诊断信息（队列名、`lp` 参数、探到的键、纸盒列表） |

## 已知限制

- 只吃 PDF 和图片，别的格式先在预览里导出 PDF
- 能力探测靠 PPD 暴露的键名，冷门厂商可能一个都认不出。此时界面只剩份数和页码范围，功能仍可用，把诊断信息贴到 issue 里可以补进候选表
- iCloud 云盘目录里没有右键菜单项，只有「服务」里的那个入口
- 不改系统打印默认值。想让预览、WPS 也默认单面，得自己执行 `lpoptions -p <队列> -o CNDuplex=None`（键名按你的驱动）

## License

MIT，见 [LICENSE](LICENSE)。
