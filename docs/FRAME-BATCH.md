# 分任务批渲染 · O15 / O16 / W12

清单支持同一队列里的有声或静音 H.264、单帧、图像序列和按图层组合输出。每项有独立的工程、格式、帧范围及尺寸。画面来自 Animuse 工程求值，不是把预先制作的视频换封装。

## 从对话开始

1. 打开当前镜头，对助手说「生成批渲染清单 2到37帧 有声」。没有已发布音轨时请先应用混音，或指定「静音」。从 0 编号，含末帧，因此这里是 36 帧。查看帧钟、尺寸、声音和任务内容。收到清单不会执行渲染、打开外部路径或上传音画。
2. 二选一：
   - **确认在本机渲染并打包**：从当前工程的只读快照导出帧段，而不是套用已存的母剪辑。ZIP 内为 Cut.mp4、首帧半尺寸 First.jpg、透明末帧 Last.tiff 及 Jobs.json。仅在全部成功后发布，ZIP32 小于 4 GiB。导出面板可取消、另存或分享。工程改变后原提案失效。
   - **保存 Jobs.json**：只导出文字清单。另存当前便携工程包为 Scene.animuse-pack，与清单放在同一目录；有声任务必须打包当前音轨。清单不含工程、音频或内容哈希，重放前核对工程版本。expectClock 能阻止帧率错配，不能辨别同帧率的不同工程。
3. 「检查渲染缓存」按离屏导出使用的选择逻辑计算当前帧图层驻留需求。「检查工程负载」在当前帧之外按复杂度最多再抽 24 帧，报告驻留范围、抽样峰值帧及工程结构。它们不创建 GPU 上下文、不改变设备设置，不能代替仪器测量。

iOS 使用 Metal / AVFoundation，视频宽高向下取偶数且至少为 16；桌面版使用 librsvg / Cairo，视频向右或下补白到偶数像素。混合清单预检会拒绝超预算粒子；桌面透视输出限纯色及可投影的渐变矢量和矢量蒙版，不支持的帧会在生成时拒绝；需要这些原生效果时，请走原有 iOS 输出面板。桌面位图继承[独立 SVG 限制](FRAME-DELIVERY.md)，不保证和设备字体、混合、景深或滤镜完全相同。

## 桌面重放

位图需要 Swift、librsvg 2.46+、Cairo、GObject，macOS 构建还需 pkg-config。MP4 另外需要已安装的 FFmpeg（含 libx264 和 AAC）和 ffprobe，查找目录为 /usr/bin、/opt/homebrew/bin、/usr/local/bin。目标文件系统应支持硬链接。

```bash
bash Tools/FrameRender/build.sh ./animuse-render
./animuse-render --output Output --manifest Jobs.json --dry-run
./animuse-render --output Output --manifest Jobs.json
```

也可以自己编辑清单。例如：

```json
{
  "version": 1,
  "jobs": [
    {"source":"Scene.animuse-pack","format":"mp4","first":2,"last":37,"audio":true,"expectClock":"30000/1001"},
    {"source":"Scene.animuse-pack","format":"jpg","frame":2,"scale":0.5,"quality":92},
    {"source":"Scene.animuse-pack","format":"tiff","frame":37,"transparent":true},
    {"source":"镜头二.animuse","format":"mp4","audio":false,"scale":0.75},
    {"source":"镜头二.animuse","format":"svg","frame":24}
  ]
}
```

- 最多 256 项，清单不超过 512 KiB，工程文件不超过 160 MiB。只能指定与清单同目录的文件名，不接受路径、URL、符号链接工程、命令或编解码器选项。输出目录由操作者指定。
- `frame` 选单帧图像，`first` 与 `last` 成对指定范围，也可省略以输出整个镜头。图像格式为 svg、jpg、bmp、tga、tiff。图像可设 `split:true` 按已保存的图层组合输出，序列可以 `loose:true` 用目录代替 ZIP。位图缩放为 0.5、0.75 或 1。
- MP4 仅用清单提交，必须明确 `audio:true` 或 `audio:false`。时长每项最多 60 分钟，画面 H.264 / yuv420p，剩余透明度合成至白底。不接受图像专用选项。帧钟支持整数 1–120 和 24000/1001、30000/1001、60000/1001。
- 有声项只使用与当前轨道匹配的包内音频，不沿外链取文件。支持 WAV、M4A、AAC、MP3、AIFF 和 FLAC，具体解码受本地 FFmpeg 构建限制。未发布的混音、缺失或错配的声轨不会自动降为静音。桌面将整轨重采样到 48 kHz 后，按首帧和末帧后一帧的绝对位置分别四舍五入切片，尾部不足补零，输出双声道 AAC。设备母剪按切片自身帧数定长；分数帧率时两种取整相差至多一个采样帧。
- 预检仅做结构、资源签名、任务范围、程序存在性和目标冲突检查，不创建输出，也不会试解码全部音频或保证编码器可用。正式输出先写私有临时目录，检查视频轨、帧数、时间基、尺寸和音轨后才发布 MP4。重名拒绝覆盖；单项失败不撤销其他已完成项目。每项输出一行 JSON 回执。退出码 0 成功、1 部分失败、2 参数错误、130 取消。

## 可重复验收

另需 Python 3、NumPy 和 Pillow。每组证据用新的空目录：

```bash
ANIMUSE_JOB_EVIDENCE="$PWD/build/frame-batch" bash FrameBatchTests/run.sh
ANIMUSE_MOVIE_EVIDENCE="$PWD/build/movies" bash MovieBatchTests/run.sh
```

如需复验**聊天实际生成**的清单，在上次测试中保留 AI 证据，再把该目录传到媒体验收：

```bash
ANIMUSE_PERFORMANCE_EVIDENCE="$PWD/build/chat" bash StudioChatTests/run.sh
ANIMUSE_RENDER_CHAT="$PWD/build/chat/O15-O16-W12" \
ANIMUSE_MOVIE_EVIDENCE="$PWD/build/movies-chat" bash MovieBatchTests/run.sh
```

脚本用外部解码器逐帧检查时间戳和画面运动，对比双声道信号和原音的相关性、错位量与尾部补零；另查实际编码中的 SIGTERM 取消、不覆盖、损坏/错配输入。控制器测试复用 AppModel 的确认、过期拒绝、打包、取消与回滚逻辑，主机以 Cairo/FFmpeg 代替 Metal/AVFoundation。实际设备另跑 [MixedDeliveryAcceptanceTests](../NativeTests/MixedDeliveryAcceptanceTests.swift)，并测长片耗时、显存、发热与系统文件选择器；不能用主机成绩替代。
