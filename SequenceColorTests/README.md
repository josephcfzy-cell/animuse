# PNG / OpenEXR 交接与回读

**用途：**把 Animuse 当前画面交给合成软件，或把外部 EXR 静帧作为工程图层使用。应用内仍是 8 位 SDR；转换后的浮点容器不是原生 HDR 渲染。

## iPhone / iPad

1. 打开 **导出 → 格式 → PNG 序列** 或 **EXR 序列**。选原尺寸、帧率，以及当前画面、指定组合或全部组合。单组合与全部组合互斥，后者按名称分目录。默认去掉画布底色与渐变，不会删掉背景图层。关闭选项可沿用工程画布；全部组合固定透明画布。
2. PNG 选择 **sRGB / Display P3 / 不嵌入色彩配置**。均支持 8 位或 16 位直通 Alpha；16 位输出不会恢复已在 8 位读回时丢失的细节。Display P3 转换像素并附加 ICC v4 描述，不能凭空增加素材色域。无配置仍是原有 sRGB 码值，只省略色彩标记。
3. EXR 选择 **16 位 HALF / 32 位 FLOAT**、**无压缩 / ZIP / ZIPS / PIZ / PXR24 / B44**，以及 **线性 Rec.709、线性 P3-D65、线性 Rec.2020、ACEScg 或非线性 sRGB**。默认推荐半浮点、线性 Rec.709、内部 ZIP。PXR24 会量化 FLOAT；B44 会量化 HALF（含 Alpha），对 FLOAT 则不压缩。母版优先 ZIP 或 PIZ。OpenEXR 按惯例取预乘 Alpha。非线性 sRGB 只在下游明确要求时选，接收方须按 sRGB 解读；仅看色度的旧软件可能当成线性。ACEScg 为 AP1/D60 矩阵转换，不包含镜头反变换、调色或 ACES 显示变换。
4. 长镜头打开 **指定帧范围**，以导出帧率、0 起算、含首末帧。分段维持原编号（例如第 48 帧为 `frame_00048.exr`）。所有序列均无音轨；外层 ZIP32 与 EXR 内部 ZIP 是不同的两层。每包小于 4 GiB、合计不超过 65,535 张，单帧至多 9,437,184 像素。超限、部分写入失败或取消时不发布半包。
5. **图层 → ＋ → 导入 EXR** 单选本机文件，或在对话中发起后使用系统文件选择器。支持单部分 RGB(A)、相同 data/display window、1:1 像素、单位采样、无压缩 / ZIP / ZIPS / PIZ / PXR24 / B44 扫描线（不接受 B44 HALF 的非默认 pLinear）；每个通道为 HALF 或 FLOAT。默认无元数据的文件按线性 Rec.709 解释。导入前检查大小（至多 160 MiB）、窗口、色彩标记、块偏移和解压上限。导入会将线性颜色转换为 **8 位 sRGB PNG 代理图层**；可撤销，保存时内嵌，不改原件。超出 SDR 的颜色会裁切。请保留 EXR 原件用于最终调色。

## 对话发起，确认后导出

- `导出 EXR ACEScg ZIP 32位 范围0到12帧` 和 `保存成 OpenEXR ZIP 32位 ACEScg 范围0到12帧` 同义。帧号包含首尾，超出实际工程长度会拒绝。请写出位深单位，`ZIP32` 并不是位深。
- EXR 的裸 `sRGB` 沿用既有契约，表示**线性 Rec.709**；若要伽马编码，明确写 `导出 EXR 非线性 sRGB ZIP 32位` 或 `导出 EXR sRGB (gamma-encoded) ZIP 32-bit`，不能同时叠加线性浮点底片。PNG 的 sRGB 不受这一 EXR 约定影响。
- 同一动作只能指定一种色彩配置、压缩和位深。将帧范围放末尾。不接受路径、下载链接、混合编辑或隐藏的导出参数。对话提供待核对的配置，**必须另点确认**；取消、重复确认和工程版本已变都不会重复发起导出。

## 不应标记为完整对齐

按 [Moho 14.5 色彩与文件选项](https://moho.lostmarble.com/blogs/news/moho-14-5-showtime-design-rig-and-animate-characters-live-all-the-power-of-moho-now-live) 对照：PNG 三种选项与 EXR 五种颜色、两种精度已接到导出面板；另有逐行 ZIPS 和线性浮点底片叠加；不据此宣称支持分层/多部分、深度样本、瓦片、原生浮点工作画布或动态 OCIO 流程。输入来自假定 sRGB 的预乘 BGRA8 Metal 读回，源素材的设备色彩管理和显示器差异须在真机另验。不能仅凭导出文件的色彩标记推断此前所有素材已处于同一工作空间。

## 可复跑验证

- Linux 有 Swift 与 zlib 开发文件，或装好 Xcode 的 Mac：`bash SequenceColorTests/run.sh`。直接使用生产代码中的序列渲染调度、EXR/PNG 编解码器、组合快照、归档和导入历史；仅用可预测 BGRA8 代替 GPU 读回，**不计为 Apple 渲染验收**。
- 可选外部裁判：在本机 Python 环境装有 OpenEXR（官方 3.5 绑定）、NumPy、Pillow + LittleCMS 时，运行 `SEQUENCE_REFERENCE=1 bash SequenceColorTests/run.sh`。可加 `SEQUENCE_PROOF=/自选的空目录` 保留文件。独立解码 5 种色彩 × 2 种精度 × 6 种压缩的 60 份 EXR、3 种配置 × 2 种位深的 6 份 PNG、转入的代理与组合 ZIP。覆盖 PIZ、PXR24、B44 的外部混合位深样片，以及损坏、非有限样本和矛盾元数据。缺少外部包时不要把该项标成通过。
- `SequenceGrammar.swift` 测试 40 个前缀、紧凑/空格、两种 EXR 拼法、全部参数顺序、颜色、压缩及精度（57,600 条 EXR、960 条 PNG），另检查别名、错误拒绝及配置替换。另运行 `bash StudioChatTests/run.sh`，其 `sequenceController28` 用生产 `AppModel.sendChat` 和确认流程验证 366 份 EXR 导出请求、取消、重复确认、过期与拒绝。此处只记录导出请求，不能代替文件回读、在线模型或真机验收。
- 真机验收：工程内放透明黑、半透明纯红、白、RGB 色块和灰阶，上下各放不同标识。在面板分别输出 PNG、EXR，检查上下方向和 Alpha；在白、黑底合成复核边缘。选两个不同图层组合、帧 2–4，核对两个目录各三帧。导入外部 EXR 后撤销/重做，重新打开工程，检查图层、颜色与可见性。用不同日期的同名文件确认不会串读；试一次取消导出。Xcode 构建、Metal 和外部显示器观察是独立门槛。

编码参考：[OpenEXR 文件布局](https://openexr.com/en/latest/OpenEXRFileLayout.html)、[OpenEXR 色彩与 Alpha](https://openexr.com/en/latest/TechnicalIntroduction.html)、[ASWF 色彩标识](https://github.com/AcademySoftwareFoundation/ColorInterop/blob/main/Recommendations/02_DisplayColorSpaces/DisplayColorSpaces.md)、[PNG 规范](https://www.w3.org/TR/png-3/)、[Apple 原始 DEFLATE](https://developer.apple.com/documentation/compression/compression_zlib)。
