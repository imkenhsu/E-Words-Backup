# ETF拯救世界 · Android (V1.2)

Android 8.0 及以上可安装的独立阅读与追更应用，与 macOS V1.2 保持功能对齐，直连且慢接口获取发言并离线归档。原有 macOS 应用和抓取脚本不受影响。

## V1.2 核心能力

- **离线归档与直连同步**：
  - 首次启动即可阅读 APK 内的历史快照，正文完全离线可读，图片联网加载。
  - 点击顶部「更新」直接从且慢增量拉取最新发言（遇到第一篇已存档帖子即停止）；每 24 小时自动或通过「设置 → 完整核对归档」手动全量核对，检测旧帖编辑历史（展示「内容版本」）与下架状态（连续两次全量未找到标为「已不可见」，历史正文永久保留）。
  - 同步结果以原子写入保存在应用私有目录，已打开阅读页时原地无闪烁刷新并保留阅读位置与搜索状态；后台或自动检查发现更新时以顶部浮动横幅提示，点击「立即载入」再刷新，不打断当前阅读。
- **全文搜索与高亮跳转**：
  - 顶部「搜索」可展开原生搜索栏，支持标题、正文与帖子 ID 全文检索，实时统计命中篇数与处数，支持 `↑` / `↓` 跳转并自动展开折叠长文；目录侧边栏内搜索同步支持全文检索。
- **年月活跃度时间线与流畅阅读**：
  - 顶部采用与 macOS V1.2 一致的年份切换 + 月份发言活跃度条（Scheme A），随阅读滚动自动高亮当前年月。
  - 支持「跟随系统 / 深色 / 浅色」三态外观（原生栏、状态栏、弹窗与正文统一联动）、正文字号调节（80%–150%）、长文一键全部展开/收起、多图画廊预览（支持按钮及左右手势滑动切换）、阅读位置锚点记忆、以及系统返回键优先关闭图片/目录/搜索栏。
- **后台定时监控、最近变动与导出**：
  - 默认开启后台检查，可在「设置」中开关并调整检查频率（每 15 / 30 / 60 / 120 分钟）。
  - 首次同步建立基线后，仅提醒新增、编辑和已不可见的发言；系统通知展示摘要与文章标题，点击直达对应帖子。
  - 「设置 → 最近变动」保留最近 10 条变动记录，点击可直达对应发言；支持「打印 / 导出 PDF」。

后台使用系统 JobScheduler，最短周期受 Android 限制为 15 分钟，重启后保留任务。省电、休眠、断网、强行停止及厂商后台限制可能延迟检查；它不保证准时执行。依据：[Android JobInfo 文档](https://developer.android.com/reference/android/app/job/JobInfo.Builder#setPeriodic(long))。

## 构建与安装

需要 JDK 17 或更新版本、Android SDK Platform 36、Build Tools 35.0.0、Python 3，以及可访问 Google/Maven/Gradle 仓库的网络。可直接用 Android Studio 打开本目录。

构建输入为仓库已有的 `output/qieman-post-archive.json` 和 `output/qieman-post-details.html`。它们由原有抓取与渲染脚本生成，未纳入 Git；新克隆仓库需先生成或复制这两个文件。构建只打包基础样式与快照，不会执行抓取，也不会修改电脑上的归档。

```sh
cd AndroidApp
export ANDROID_HOME="$HOME/Library/Android/sdk"  # 按实际 SDK 路径调整
export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"  # macOS Android Studio
./gradlew assembleDebug lintDebug
"$ANDROID_HOME/platform-tools/adb" install -r app/build/outputs/apk/debug/app-debug.apk
```

也可把 `app/build/outputs/apk/debug/app-debug.apk` 传到手机直接安装。该 APK 使用开发签名，适用于本地使用与验证；上架前需配置自己的发布签名。

无第三方 Android 运行依赖。HTML 通过受限的 HTTPS 本地来源加载；关闭文件/内容访问、不提供 JavaScript 原生桥，远程富文本按白名单标签重建并受严格 CSP 约束。

## 验证

```sh
# 复用仓库已有 Playwright，验证 V1.2 阅读器交互、全文搜索、深色模式、多图画廊、更新横幅及富文本过滤
node AndroidApp/test_reader.cjs  # 从仓库根目录执行

# 从 AndroidApp 目录，连接测试设备/模拟器
./gradlew assembleDebug assembleDebugAndroidTest lintDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb install -r app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
adb shell pm grant com.zefeng.eword android.permission.POST_NOTIFICATIONS  # Android 13+
adb shell am instrument -w com.zefeng.eword.test/com.zefeng.eword.SmokeTest

# 额外验证真实联网全量同步；会更新测试设备内的应用归档
adb shell am instrument -w -e liveSync true com.zefeng.eword.test/com.zefeng.eword.SmokeTest
```

原生测试覆盖归档合并、首次基线、内容历史、编辑提醒、最近变动记录、不可见/恢复、取消及无效数据、WebView 渲染与 V1.2 交互、后台任务自定义周期注册/取消、通知与文章入口。浏览器测试截图输出到 `build/reader-mobile.png`。
