# 快印

办公室那台佳能 iR2925，在 Mac 上想一次打掉一堆 PDF，一直很别扭。

系统自带的批量打印只认文件名——`lp -d 队列 *.pdf`、Automator、快捷指令都是这样。单双面、纸盒、每个文件各自的页码范围，得自己在命令行里补；打之前也看不到要打什么。后来 macOS 26/27 又添一层：第三方 PPD 的自定义分组在打印面板里不渲染了，佳能 UFR II 那整节 Finishing 直接消失，双面、装订边、纸盒在图形界面里点不出来（Canon 社区里 imageCLASS 的用户在报同样的事）。

所以写了这个。不碰打印面板，自己去问队列支持什么，再把参数原样交给 `lp`。

![快印界面](docs/screenshot.png)

## 在访达右键打

选中几个 PDF 或图片，右键，一级菜单里就有「用快印打印」。

![访达右键菜单](docs/context-menu.png)

菜单项是内嵌的访达扩展加的，不在「服务」子菜单里。有两个坑得先讲明白。

iCloud 云盘里的文件没有这一项。「桌面与文档」开着同步时，文稿和桌面都算 iCloud。扩展收不到这些路径的右键回调，`menu(for:)` 压根不触发，日志里干干净净。我试过把 CloudDocs 路径单独加进监听范围，也加过 `home-relative-path.read-only` 的临时例外，沙箱里都看不到那个目录，作罢。这类文件就用右键 → 服务 → 用快印打印，效果一样。本地磁盘、外接盘、下载目录都正常。

菜单项还依赖登记状态。覆盖安装 App 之后注册会失效，要重新登记，不然它就消失了，步骤见下面的编译安装。

不想用右键也行：拖进窗口、拖到 Dock 图标上、⌘O 选文件，都能进列表。

## 它做什么

- 拖进来一堆 PDF 或图片（TIFF、PNG、JPEG、HEIC）。拖文件夹也行，会递归找里面的 PDF
- 每个文件能单独填页码，`1-3,5` 这种写法。都不填就合成一个作业发出去，打印连续，中间不插分隔页
- 单双面、装订边、纸盒、份数、装订、省粉，按当前队列真正支持的能力显示，队列没有的选项不出现
- 纸盒标成「纸盒 1 · A4」这样，纸型是现场问打印机要的（IPP 的 `printer-input-tray`），不是从 PPD 里抄的
- ⌘⇧D 复制一份诊断信息，提 issue 时直接贴

## 环境

macOS 14 及以上，开发机是 macOS 27.3。通用二进制，Apple Silicon 和 Intel 都能跑。编译要 Xcode；只有 Command Line Tools 会缺 SwiftUI 的宏插件，报 `plugin for module 'SwiftUIMacros' not found`。

## 编译安装

```
./build.sh                                     # 产出 dist/快印.app，内嵌访达扩展，ad-hoc 签名
cp -R "dist/快印.app" /Applications/
xattr -cr /Applications/快印.app

APEX=/Applications/快印.app/Contents/PlugIns/QuickPrintFinder.appex
pluginkit -r "$APEX"                           # 先把旧的登记摘掉
pluginkit -a "$APEX"
pluginkit -e use -i com.mingchenxian.quickprint.finder
killall Finder                                 # 让访达重新加载
```

放 `~/Applications` 也行，路径跟着换。

覆盖安装之后这几步要重跑一遍。换掉的 bundle 在 PlugInKit 里的登记会失效，而且只做 `pluginkit -a` 有时一次登记不上，多跑一两遍，或者先 `-r` 摘掉再 `-a`。看登记状态：

```
pluginkit -m -i com.mingchenxian.quickprint.finder -v   # 行首有 + 就是启用了
```

没有开发者证书也能自己用，ad-hoc 签名就够。发给别人时对方首次得右键 → 打开；想省掉这一步只能用 Developer ID 签名再公证。

## 参数落在哪

全走 `lp` 的 PPD 私有选项，键名从 `lpoptions -p <队列> -l` 现场反查。机器不认 `CNDuplex` 就退回 `Duplex` 这类通用名。

| 界面 | lp 选项 | 取值示例 |
| --- | --- | --- |
| 单双面 | `CNDuplex` / `Duplex` | `None`、`DuplexFront`（佳能）／`DuplexNoTumble`（CUPS 通用） |
| 装订边 | `BindEdge` / `DuplexBind` | `Left`（长边）、`Top`（短边） |
| 纸盒 | `InputSlot` / `MediaSource` | `Auto`、`Cas1`、`Cas2`、`Manual` |
| 装订 | `CNStaple` / `Staple` | `True` |
| 省粉 | `CNTonerSaving` / `TonerSave` | `True` |
| 页码范围 | `page-ranges` | `1-3,5` |
| 份数 | `-n` | 1–99 |

下面几条是写的时候撞出来的，不是设计出来的：

- 队列状态看 `lpstat -e/-p/-a/-o` 的退出码和行数，不解析输出。CUPS 就算设了 `LANG=C` 也照样吐中文，「打印机_xxx闲置」这种串按空格切词只会得到一串垃圾队列名，还会被写进偏好设置。
- 底栏显示的打印机名取 `lpoptions -p <队列>` 里的 `printer-info`，也就是你在系统设置里改的那个名字。真正提交还是用队列名。
- 纸盒只列打印机自己报了的。IPP 说只有 1、2 号抽屉，PPD 里多挂着的 Cas3/Cas4 就收起来。

## 代码在哪

- `Sources/main.swift`：一个文件装完。`PrintModel` 管状态和 `submit()`，`QueueCaps` 负责探测能力，`PrintView` 是 SwiftUI 界面，`MainWindowController` 包窗口、菜单和 Apple Event
- `FinderExt/FinderSync.swift`：右键扩展。沙箱进程，不读文件内容，只把选中的路径编码进 `kuaiyin://print?p=...` 去唤起主程序——沙箱里直接 `NSWorkspace.open` 外部 .app 会被拒，报 `permErr -54`
- NSServices 那条留着（右键 → 服务 → 用快印打印），扩展被关掉或者在 iCloud 目录里时顶上
- `build.sh` 在临时目录里编译签名，最后用 `ditto --norsrc --noextattr` 拷回来。项目要是放在 iCloud 云盘里，FileProvider 会给 bundle 打上 `com.apple.FinderInfo` 之类的属性，codesign 直接拒签，报 `resource fork, Finder information, or similar detritus not allowed`
- 扩展必须带 `-Xlinker -e -Xlinker _NSExtensionMain` 编译。不加的话进程起来就退出，访达日志里是 `Failed to check-in, peer may have been unloaded`

## 出问题先看这张表

| 现象 | 处理 |
| --- | --- |
| 顶栏「找不到队列」 | `lpstat -e` 看不到打印机，去系统设置里重加 |
| 「队列已暂停」 | `cupsenable <队列>` |
| 参数没生效 | `lpoptions -p <队列> -l` 里得能看到 CNDuplex/BindEdge/InputSlot 这些键，看不到说明挂的是通用驱动（AirPrint / IPP Everywhere），不是厂商驱动 |
| 右键菜单不出现 | 重跑安装里那几条 `pluginkit`；iCloud 目录换「服务」菜单；扩展日志在 `~/Library/Containers/com.mingchenxian.quickprint.finder/Data/Library/Caches/qpfs.log` |
| 其它 | ⌘⇧D 复制诊断信息，里面有队列名、`lp` 参数、探到的键、纸盒列表 |

## 做不到的

- 只吃 PDF 和图片，别的格式先在预览里导 PDF
- 能力探测是认 PPD 的键名，冷门厂商可能一个都认不出。这时界面只剩份数和页码，还能用，但把诊断信息贴进 issue 我才能补进候选表
- iCloud 云盘目录里没有右键菜单项，只有「服务」里的那个入口
- 不改系统打印默认值。想让预览、WPS 也默认单面，得自己 `lpoptions -p <队列> -o CNDuplex=None`，键名按你的驱动来

## License

MIT。
