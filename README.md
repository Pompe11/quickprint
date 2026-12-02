# 快印

Mac 上批量打 PDF 的小工具。

公司那台佳能 iR2925，在系统打印面板里看不到单双面、装订边、纸盒——macOS 26/27 不再渲染第三方 PPD 的自定义分组，佳能 UFR II 那整节 Finishing 直接没了。所以绕开面板：自己问队列支持什么，再把参数交给 `lp`。

<img src="docs/screenshot.png" width="760">

访达里选中文件，右键就能进去：

<img src="docs/context-menu.png" width="240">

## 安装

```bash
./build.sh
cp -R "dist/快印.app" /Applications/
xattr -cr /Applications/快印.app

APEX=/Applications/快印.app/Contents/PlugIns/QuickPrintFinder.appex
pluginkit -r "$APEX"
pluginkit -a "$APEX"
pluginkit -e use -i com.mingchenxian.quickprint.finder
killall Finder
```

覆盖安装后这段得重跑，`pluginkit -a` 有时一次登记不上，多跑一遍。没有开发者证书也行，ad-hoc 签名够自己用，别人第一次打开要右键 → 打开。

## 用法

- 拖 PDF、图片进来，拖文件夹也行；每个文件能单独填页码，`1-3,5` 这种
- 都不填页码就合成一个作业，连续输出，中间不插分隔页
- 单双面、装订边、纸盒、份数、装订、省粉按队列实际能力显示，没有的不出现
- 纸盒标成「纸盒 1 · A4」，纸型是问打印机要的（IPP `printer-input-tray`）
- ⌘⇧D 复制诊断信息

## 几个坑

- 队列状态看 `lpstat -e/-p/-a/-o` 的退出码和行数，不解析输出。CUPS 设了 `LANG=C` 也照样吐中文，「打印机_xxx闲置」按空格切词只会得到垃圾队列名
- iCloud 云盘里的文件没有右键菜单项，扩展收不到回调，用右键 → 服务 → 用快印打印
- 纸盒只列打印机自己报的，PPD 里多挂的 Cas3/Cas4 会收起来
- 项目放在 iCloud 目录时 codesign 会拒签，报 `resource fork, Finder information…`，所以 `build.sh` 在临时目录编译完再拷回来

## 局限

只吃 PDF 和图片；能力探测认 PPD 键名，冷门厂商可能一个都认不出，这时界面只剩份数和页码；不改系统打印默认值，想让预览、WPS 也默认单面得自己 `lpoptions -p <队列> -o CNDuplex=None`。

MIT
