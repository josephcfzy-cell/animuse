# T21 · 高帧率时间轴

时间轴的帧率菜单可选 1 到 120 的任意整数。对话单独发送「设定帧率 120」，或使用 `{"preset":"frame_rate","target":"timeline","hint":"120/1"}`；用「检查帧率」核对时间码。更改的是采样率，不拉伸动画、标记或声音。母片剪辑锁定采样率；不能整帧换算的画格曝光拒绝更改。保留 24000/1001、30000/1001 和 60000/1001，不引入新的分数率。

120 fps 的一小时有 432,000 帧，最后一帧编号 431,999。时间码在 101–120 fps 下使用三位帧号。相邻的键和标记按时间戳区分。App 仅向系统请求高刷新率，实际显示受设备、能耗与渲染负载影响；输出采样不依赖屏幕刷新。GIF 仍限 50 fps，WebP 以毫秒量化绝对帧边界。逐帧网页仍限 3,600 帧；文件尺寸、内存、单项工具的独立预算不因帧率而放宽。

验证：
- `bash FrameClockTests/run.sh` 覆盖编辑命令、相邻键、预览范围、撤销重做、工程重开、受支持的 Moho 子集、母片拆镜与超限回滚。
- `bash Tools/ReelRender/build.sh /tmp/animuse-reel`，然后运行 `CLOCK_REEL=/tmp/animuse-reel bash FrameClockTests/run.sh`。主机实测 90 与 120 fps 的三镜分段、恢复、硬切合片及母片。FFmpeg/ffprobe 检查逐帧时间戳、画面顺序、声道、静音空隙、48 kHz 音画对齐。不是 iPhone 实机或 Moho 桌面验收。
- Apple 平台还须运行 NativeTests/FrameClockAcceptanceTests.swift 验证设备实际编码能力。AI 协议与本机命令的测试不代表联网模型测试。
