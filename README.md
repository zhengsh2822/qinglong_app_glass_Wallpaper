# 青龙客户端 · 壁纸版

> **本仓库已停止单独维护，请迁移至合并版**
>
> 原「壁纸版」已与「主题版」合并为同一个应用，四种外观（浅色 / 白色 / 深色 / 壁纸）在新版内一键切换。
>
> - 最新版本与下载：<https://github.com/zhengsh2822/qinglong_app_glass/releases>
> - 请前往新仓库下载最新正式版，可直接覆盖安装（本地账号与配置保留）。
> - 本仓库即将转为私密归档，届时本页面与历史下载链接将停止公开访问。

基于 Flutter 的青龙面板第三方客户端，支持全局可更换壁纸与液态玻璃界面。

基于 [qinglong](https://github.com/whyour/qinglong) 与 [ayoulx/qinglong-app](https://github.com/ayoulx/qinglong-app) 二次开发。

## 相关项目

- [qinglong_app_glass](https://github.com/zhengsh2822/qinglong_app_glass) — 合并版（原主题版与壁纸版已合一）

## 功能

- **壁纸系统**：渐变 / 纯色 / 相册 / 网络壁纸，模糊、蒙层、自动切换
- **液态玻璃 UI**：底部玻璃导航、顶部胶囊 Tab、统一毛玻璃卡片，支持卡片纯色模式
- **完整面板功能**：任务、环境变量、配置、脚本、订阅、依赖、日志，支持滑动操作、批量管理与正则搜索
- **仪表盘**：7 日趋势、耗时 / 次数 Top5、实时运行态、系统资源
- **AI 助手**：内置 / 远程模型 + MCP，多账号会话隔离
- **多账号**：不限账号数量，数据按账号隔离
- **备份**：本地三件套、面板 tgz、WebDAV、iCloud
- **安全与体验**：指纹 / 面容解锁、沉浸式状态栏与小白条、iOS 风格文本选择放大镜、悬浮时钟
- **长内容优化**：超长脚本惰性分块、日志尾部渲染、完整日志页

## 技术栈

- Flutter 3.50.3 / Dart 3.14.3 / Impeller
- Gradle 9.9.1 / AGP 9.5.1 / Kotlin 2.4.21 / compileSdk 37（JDK 17）
- material_ui / cupertino_ui
- Riverpod / Dio / liquid_glass_easy 5.2.0（vendored 于 packages/liquid_glass_easy）

## 构建

```bash
# Android arm64 release
./build_apk.ps1
```

需要 Flutter 3.50.3（Dart 3.14.3）与 Android SDK 37（JDK 17+），Gradle Wrapper 会自动下载 Gradle 9.9.1。

iOS 使用 GitHub Actions 云构建，产物为未签名 IPA。


## 下载

- [Releases](https://github.com/zhengsh2822/qinglong_app_glass_Wallpaper/releases)

## 致谢

- [whyour/qinglong](https://github.com/whyour/qinglong)
- [ayoulx/qinglong-app](https://github.com/ayoulx/qinglong-app)
- [yclown/ql_jd_cookie](https://github.com/yclown/ql_jd_cookie)
- [yclown/jdck-android](https://github.com/yclown/jdck-android)

## 许可证

AGPL-3.0，与上游保持一致。
