# ETF拯救世界（macOS）

一个独立的 macOS 阅读器，展示已抓取的“ETF拯救世界”全部发言。应用内包含按月目录、标题筛选、长文展开和图片查看功能。

图标采用原创的“笑脸救生圈 + 上升行情线”设计，源文件在 `Assets/AppIcon.svg`。

## 使用

```zsh
cd BrowserPage
./build_app.sh
open build/BrowserPage.app
```

构建脚本将 `../output/qieman-post-details.html` 打包进应用；应用仍放在当前项目的 `BrowserPage/build` 目录时，点击“文件 → 刷新最新发言”或按 `⌘R`，会直接读取该输出文件，不需要重新构建。若将应用移到“应用程序”目录，则会使用打包时的离线快照；要更新该副本，请重新运行 `./build_app.sh`。

可以拖动 `build/BrowserPage.app` 到“应用程序”目录后双击使用。

## 要求

- macOS 13 或更高版本
- Xcode Command Line Tools（提供 `swiftc`）
