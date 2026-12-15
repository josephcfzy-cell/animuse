# 纯手机开发：快速调试

原有 Build iOS（Release Archive）、Simulator preview、UI tests 与 Apple acceptance 流程不变。

## Fast Debug IPA

在仓库 Actions → Fast Debug IPA → Run workflow，选择代码所在分支。
也可以创建 dev 或 dev/xxx 分支，之后向这些分支提交 App 源码会自动执行 Fast Debug；main 的 push 仍然执行原有 Release 构建。

在成功运行的 Artifacts 下载 Animuse-debug-unsigned-ipa，解压得到 Animuse-debug-unsigned.ipa，沿用已有签名和安装方式。它不是已签名的安装包，也不适合正式发布。覆盖安装前备份工程，保持签名身份及实际 bundle ID 一致。

Debug 使用无优化 Swift 增量编译和直接 build，不执行 archive。首次仍需完整编译，后续尝试复用同一平台和工具链的编译缓存；GitHub runner 路径、文件时间戳及 Xcode 版本变化都可能导致重新编译，速度须实测。遇到怀疑缓存导致的异常，手动运行时打开 clean。缓存不会跨设备与模拟器混用。

## Quick Preview

Actions → Quick Preview → Run workflow → 选择 scenario。
只启动一个预览场景，不遍历全部场景；选择 record 可额外录制约 8 秒视频。只有 export-html 会等待并收集网页导出，最多额外等待 75 秒。
在 Artifacts 查看截图、可选 MP4、编译日志。该流程仍需云端编译，但无需真机签名安装。
原生 Metal 性能、设备独占功能和系统端侧模型仍需真机测试。

## 何时仍需 Release

正式分发、检查 Release 优化差异或验证发布签名时，继续使用 Build iOS。
修改 Swift/Metal 仍需重新编译；Lua 工作台可直接在 App 内编辑和预演本地脚本，不必构建 IPA。
