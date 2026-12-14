# T11 · 通道静音、关键帧标签和图层时间块

核对范围：[Moho 手册 16.13](https://manual.lostmarble.com/app/page/1s9sf5JJf_fqpx4464kzRj1licfOrGwpKSk210WUHFHQ?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)、[16.14 Sequencer](https://manual.lostmarble.com/app/page/133LndqW18iTIVws6qfk-oN-08-oU_8Tr1F-WfJGrS18?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)、[16.17](https://manual.lostmarble.com/app/page/1uL2uZf-5r0W3TswkwBluR9opkAaOvxHYcMrdy1_s2Kg?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)。这是 Animuse 对应工作流，不是 Moho 桌面程序测试。

**原生入口。** 时间轴中在通道或键菜单操作静音和颜色；动作引用面板可静音源轨。高级 → 时间轴 → 图层时间序列器：点图层，选择移动单层、整组、已配对的音画或联动组，拖动色条或填绝对帧号后点「预览此步」。可连续设置隐藏、显示及删除显隐键。「应用预览」一次提交，可以整体撤销。色条显示本层时段，画布仍遵守父层可见性、切换和遮罩。

**AI 对话。** 名称替换为工程内唯一的图层和动作名，按组发送，确认预览。可单独发送“检查图层 流光”查看起帧、显隐键和当前换画通道状态。

- 第0.5秒标记图层 流光 换画关键帧为珊瑚色；静音图层 流光 换画通道
- 解除静音图层 流光 画格通道；动作源轨 掠过 图层 流光 换画 静音
- 动作源轨 掠过 图层 流光 换画 恢复；第0.5秒标记图层 流光 画格关键帧清除
- 时间块 晨星 移动整组 4帧；时间块 晨星 隐藏 14帧；时间块 晨星 显示 20帧
- 时间块 晨星 删除显隐键 14帧
- 时间块 电影片段 1 移动音画 3帧
- 时间块 镜头组 移动联动组 2帧

**语义。** channel_mute 对 switchIndex 固定显示默认稿，包括仅由动作引用驱动的轨；source_track 静音仅停用指定源动作的这一轨，露出其下层。恢复后保留键 ID、画稿顺序和动作引用。key_label 允许已有键的 11 色及清除。静音不等于删除，曝光表仍读取原稿。sequence_layer 使用从零起算的绝对帧，shape 为 layer / tree / sync / linked / hide / show / remove。移动保留曲线，隐藏期间时间继续运行，重新显示不会从头播放。

**边界。** 普通图层、可移整组、独立的专用音频和视频层可移动；音频须另行应用混音。单独移动配对电影须明确选“移动音画”，同时平移唯一匹配的画面与原声，禁止隐式拆开。裁剪过的原声、失配或重复绑定、已错位或存在波纹源切点的配对不可直接同步移动。联动组会列出本次额外带动的图层，最多额外带动 16 个非样本层；只移动动画放置位置，不复制共享源。带骨骼轨的共享动作、只读链接、内部采样图、程序粒子、实时随机笔触及骨架代理等不强行平移。移动图层树不意味着移动独立骨骼时间轴。标签颜色名称对齐，不承诺与 Moho 显示器 RGB 完全一致。显隐切点不支持原样交换为 Moho 工程。未验 iOS 触控、Metal 和在线模型。

**复测。** 运行 CHANNEL_PIXELS=1 bash TimelineEditingTests/run.sh。设置 ANIMUSE_CHANNEL_OUTPUT 为输出目录可保留工程及 HTML。依赖 Swift、Node、Python 和 librsvg。Channels.swift 覆盖 1005 项，Sequencer.swift 覆盖单层/整组 110 项与跨层引用 196 项。channels.py 对 240 帧进行 480 处像素检查，恢复后逐帧图像字节相等；另查 48 帧整组入点和显隐间断。StudioChatTests/Timeline.swift 包括中文、本地类型检查、两种模拟模型协议、预览、拒绝过期、撤销及重开。


**配对原声扩展验收。** 先用 ANIMUSE_PERFORMANCE_EVIDENCE 指定输出目录运行 StudioChatTests/run.sh，再把 ANIMUSE_SEQUENCE_PAIRS 指向该目录的 L22-Movie 子目录运行 TimelineEditingTests/run.sh。三种实物工程依次验证原速、半速倒放、已发布母带。针对移动后的工程独立读取 ZIP、原声音源和母带，检查除目标时段与待混音标志之外没有任何字段变动；对比 48 kHz 立体声窗口和前后静音。需要 Python 3，无第三方音频解码库。


**联动组。** 「移动整组」不隐式扩大范围，有跨组引用时会拒绝。「移动联动组」才会沿选中层及其下级查找有放置实例的共享动作、依赖层和电影配对原声；间接依赖层会继续展开，重复的目标只移动一次。源内容、原声源文件、淡入淡出、增益与声像自动化保持不变。预览会列出额外目标，应用后从混音台手动发布新母带。若带动范围内有只读层、断链、剪断的配对、失配签名或超出工程片长的配对片段，整次修改都不写入。只要视频仍配对原声，专用原声层也不能单方面改区间。不自动录音、读取相册或发布。

**独立回放复核。** 令 `M` 为上述 StudioChatTests 的 `L22-Movie` 输出，`T` 为独立 TimelineEditingTests 的输出目录。运行：
```sh
python3 -B TimelineEditingTests/paired_playback.py "$M" "$T"
python3 -B TimelineEditingTests/paired_playback.py "$M" "$M" --controller
```
仅对本地测试生成的受信任网页运行（会执行 Animuse 导出播放器）。脚本独立解码 MOV、HTML、WAV 和 ZIP，核验画面从第 8 帧改到第 3 帧、16 帧倒放变速窗口及双声道脉冲。第二条另核对 4 份由聊天和高级面板真实控制器生成的编辑回执与保存包、逐帧 SVG。控制器接受编辑后，测试代码单独发布混音；不表示 AI 可以跳过用户确认。需要 FFmpeg、Node、librsvg 和 Python 3。
