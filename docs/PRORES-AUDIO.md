# 有声 ProRes 4444 MOV

在导出面板选「ProRes 4444」，打开「带声音 · 48 kHz 双声道 PCM」，再点「开始导出」。也可在对话直接发送「导出有声 ProRes」，核对并确认。默认仍为静音，可发送「导出无声 ProRes」。PCM 是成片的原始双声道声音，不是 AAC。动画工程与混音轨保持可编辑；成片只包含一条混音，不额外导出各轨。

- 若多轨混音有未应用的更改，带声音导出会停止，而不是输出旧混音。请先在多轨混音台应用最新混音。没有音轨、音频丢失或解码失败也不会悄悄改成静音。
- 使用该输出的帧率/实际帧数计算 48 kHz 时间边界。短声音后补静音；较长声音裁到工程片尾；最后一个画格保留完整时长，声音不会拖过画面。
- 快捷出片保持原有 ProRes 4444 和 Alpha 处理。压缩后视频样本与 PCM 在本机直接写入 MOV，不经 H.264 或 AAC，不重新压缩画面；既有渐变背景保持原有规则。导出结果需要用户另行分享，应用不自动上传或写入相册。
- 电影轨按 QuickTime 的实际时间值核对编码、样本顺序、完整帧数和 PCM 长度后，才移动到最终文件名。设备不支持时说明失败，不转换为不透明的替代格式。

## 验证

`ProResAudioTests/run.sh`：运行实际工程音轨、混音、PCM 写入/剪裁与对话事务。设 `PRORES_PIXELS=1` 可使用 FFmpeg/FFprobe 独立解码 ProRes 4444 MOV，并逐访问单元、Alpha 像素和 PCM 样本比较。Linux 证明媒体交付约束和应用音轨的正确性，不代替 Apple AVFoundation/Metal 验收。iOS 托管测试见 `NativeTests/ProResAudioAcceptanceTests.swift`，可从 `AppleAcceptance/run.py --extended` 运行，也可在受支持的 iPhone 上单独运行。
