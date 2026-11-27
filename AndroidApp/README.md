# ETF拯救世界 · Android

Android 8.0 及以上可安装的阅读器，复用仓库现有页面样式、目录搜索、长文展开和图片预览逻辑。原有 macOS 应用和抓取脚本不受影响。

## 使用

- 首次启动即可阅读 APK 内的历史快照。正文可离线阅读，图片需要联网。
- 顶部「目录」支持月份折叠、标题/帖子 ID 筛选和文章跳转；系统返回键优先关闭目录或图片。
- 「更新」直接从且慢接口获取发言，无需电脑。日常检查遇到第一篇已存档帖子便停止；每 24 小时至少全量核对一次，以发现旧帖编辑或下架。全量扫描每页取 100 篇，首次成功同步建立通知基线，随后提醒新增、编辑和已不可见的发言；点击通知打开对应文章。
- 档案及内容版本保存在应用私有目录。只在完整同步成功后原子保存；两次完整扫描未找到的帖子标为不可见，旧正文仍可阅读。
- 默认开启后台检查，可在「设置」关闭。允许系统通知权限后才能收到提醒。

后台使用系统 JobScheduler，按 15 分钟周期请求检查，重启后保留任务。省电、休眠、断网、强行停止及厂商后台限制可能延迟检查；它不保证每 15 分钟准时执行。依据：[Android JobInfo 文档](https://developer.android.com/reference/android/app/job/JobInfo.Builder#setPeriodic(long))。

## 构建与安装

需要 JDK 17 或更新版本、Android SDK Platform 36、Build Tools 35.0.0、Python 3，以及可访问 Google/Maven/Gradle 仓库的网络。可直接用 Android Studio 打开本目录。

构建输入为仓库已有的 `output/qieman-post-archive.json` 和 `output/qieman-post-details.html`。它们由原有抓取与渲染脚本生成，未纳入 Git；新克隆仓库需先生成或复制这两个文件。构建只打包快照，不会执行抓取，也不会修改电脑上的归档。

```sh
cd AndroidApp
export ANDROID_HOME="$HOME/Library/Android/sdk"  # 按实际 SDK 路径调整
export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"  # macOS Android Studio
./gradlew assembleDebug lintDebug
"$ANDROID_HOME/platform-tools/adb" install -r app/build/outputs/apk/debug/app-debug.apk
```

也可把 `app/build/outputs/apk/debug/app-debug.apk` 传到手机直接安装。该 APK 使用开发签名，适用于本地使用与验证；上架前需配置自己的发布签名。

无第三方 Android 运行依赖。HTML 通过受限的 HTTPS 本地来源加载；关闭文件/内容访问、不提供 JavaScript 原生桥，远程富文本按允许标签重建并受 CSP 约束。

## 验证

```sh
# 复用仓库已有 Playwright，验证阅读器交互、窄屏布局及富文本过滤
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

原生测试覆盖归档合并、首次基线、内容历史、编辑提醒、不可见/恢复、取消及无效数据、WebView 渲染与操作、后台任务注册/取消、通知与文章入口。浏览器测试截图输出到 `build/reader-mobile.png`。
