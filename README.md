<p align="center">
  <img width="128" src="docs/icon.png" alt="快印图标">
</p>

<h1 align="center">快印</h1>

<p align="center">把一堆 PDF 一次打出来。单双面、纸盒、页码，每个文件可以不一样。</p>

<p align="center">
  <a href="https://github.com/Pompe11/quickprint/releases/latest"><img alt="Download" src="https://img.shields.io/badge/download-latest-brightgreen?style=flat-square"></a>
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-black?style=flat-square&logo=apple">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-lightgrey?style=flat-square"></a>
</p>

<img src="docs/screenshot.png" width="760">

## 为什么不用系统打印面板

macOS 26/27 不再渲染第三方 PPD 的自定义分组，佳能 UFR II 那一整节 Finishing 直接消失，双面、装订边、纸盒在面板里点不出来。系统自带的批量打印又只认文件名，给不了每个文件的页码和份数。

快印不碰面板，自己去问队列支持什么，再把参数交给 `lp`。

## 安装

从 [Releases](https://github.com/Pompe11/quickprint/releases/latest) 下 `QuickPrint-1.0.zip`，解压后拖进「应用程序」。

首次打开要右键 → 打开（ad-hoc 签名，没公证）。然后登记一次访达扩展：

```bash
APEX=/Applications/快印.app/Contents/PlugIns/QuickPrintFinder.appex
pluginkit -r "$APEX"
pluginkit -a "$APEX"
pluginkit -e use -i com.mingchenxian.quickprint.finder
killall Finder
```

覆盖安装后这段要重跑，`pluginkit -a` 有时一次登记不上，多跑一遍。

### 自己编译

```bash
./build.sh
```

产物在 `dist/`，需要 Xcode。

## 用法

访达里选中文件右键，一级菜单里就有「用快印打印」：

<img src="docs/context-menu.png" width="240">

- 拖 PDF、图片进来，拖文件夹也行，会递归找 PDF
- 每个文件能单独填页码，`1-3,5` 这种；都不填就合成一个作业，输出连续不插分隔页
- 单双面、装订边、纸盒、份数、装订、省粉，按队列实际能力显示，没有的选项不出现
- 纸盒标成「纸盒 1 · A4」，纸型是问打印机要的（IPP `printer-input-tray`）
- ⌘⇧D 复制诊断信息，提 issue 时贴上

## 常见问题

**右键菜单里没有「用快印打印」**  
扩展没登记上。重跑安装里那四条命令；看状态用 `pluginkit -m -i com.mingchenxian.quickprint.finder -v`，行首有 `+` 才是启用的。

**iCloud 云盘里的文件没有这一项**  
「桌面与文档」开着同步时，文稿和桌面都算 iCloud，扩展收不到这些路径的回调。用右键 → 服务 → 用快印打印，效果一样。本地磁盘、外接盘、下载目录都正常。

**参数点了没反应**  
`lpoptions -p <队列> -l` 里得能看到 `CNDuplex`、`InputSlot` 这些键。看不到说明挂的是 AirPrint / IPP Everywhere 通用驱动，不是厂商驱动，功能会退化成分数和页码。

**顶栏显示找不到队列**  
`lpstat -e` 里没有打印机，去系统设置里重加。

## 已知限制

只吃 PDF 和图片。能力探测认 PPD 键名，冷门厂商可能一个都认不出。不改系统打印默认值；想让预览、WPS 也默认单面，自己跑 `lpoptions -p <队列> -o CNDuplex=None`。

## License

MIT
