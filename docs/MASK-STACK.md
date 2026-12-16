# 组合蒙版与混合色板

在属性面板中选择一个本地矢量、位图或文字内容层，点「蒙版 → 组合蒙版…」。一次选择 1 至 8 个不同的本地矢量或普通 PNG，按顺序设置添加、减去、相交、反相、强度并上下移动。保存才写工程，可一次撤销。选择「同时隐藏蒙版源」可以把模板从画面隐藏，不会消除它的遮罩贡献。

## 用 AI 调用

下面是给规划器的动作对象；预览后再提交。可以先「检查蒙版」。来源本身的显示开关不由 `mask_stack` 改写，源的变换与原始透明度轨道继续可编辑。

```json
{"preset":"mask_stack","target":"日光","switchTo":"日轮,蚀影,水平光栅,位图颗粒","text":"add:normal:1 subtract:normal:1 intersect:invert:1 intersect:normal:1"}
```

```json
{"preset":"blend","target":"日光","shape":"screen"}
```

明确要求移除时，`{"preset":"mask_clear","target":"日光"}` 只解绑，不删除源。旧式 `mask` 仍是替换为单源并隐藏源。颜色混合可选 normal、multiply、screen、add、darken、lighten、overlay、hard-light、soft-light、color-dodge、color-burn、difference、exclusion、hue、saturation、color、luminosity。

首项为添加时从 0 开始，其余从 1 开始。源像素 Alpha 乘源图层本地动画透明度，按需反相后再乘强度得到 s。当前值 a 更新为 a+(1−a)s、a(1−s) 或 as。透明 PNG 取 Alpha，不按亮度；黑色不透明区域仍能显示内容。显隐、父组显隐不参与取样。旧工程没有 maskStack 时仍读取 maskLayerID；旧阅读器不会执行后续蒙版项和反相，使用新混合枚举的文档需新版本。

## 验证与边界

```bash
# Swift 5 模式；像素验证另需 Python 3、Pillow、Node、librsvg、Cairo。
MASK_OUTPUT=/tmp/matte-proof MASK_PIXELS=1 bash MaskStackTests/run.sh
# 可选：安装 Python Playwright 并指向本机可运行的 Chromium。
MASK_BROWSER=/path/to/chromium python3 -B MaskStackTests/pixels.py /tmp/matte-proof
```

Eclipse.animuse 是可编辑的合成练习，含矢量日轮、运动蚀影、反向光栅和 PNG 颗粒。stack.animuse 是定量图卡。脚本按公式逐像素检查 12 帧的 Alpha，另核对不透明、半遮罩和透明背景三种混合情况。网页在浏览器中支持 17 种；本次 librsvg 不支持 CSS plus-lighter，因此其对应的 add 不计入主机 16 种验证。原生 add 仍按线性减淡计算重叠区，半透明时不等价于 CSS plus-lighter。其他新模式参考 [W3C Compositing and Blending Level 1](https://www.w3.org/TR/compositing-1/)。

本页的**普通蒙版源**直接采样图稿，不读取组内合成结果；不接受带特效的源或多骨骼、曲线、网格变形的 PNG 源。普通 PNG 可跟随一根骨骼。若要使用嵌套隔离组的实际透明度，请选「组合成」来源，见下文；普通组混合与隔离合成不是同一操作。透视拾取仍为包围框近似；[独立 SVG](FRAME-DELIVERY.md) 在三维透视下支持纯色矢量及渐变透明度蒙版投影，不支持位图蒙版。实际 iOS Metal 验收为 `MaskStackAcceptanceTests.testMixedMatteAnimationAndBlendModes`，浏览器和 Linux 主机测试不能替代它。

## 逐源排除描边与两组独立蒙版

- 在「组合蒙版」的每个矢量源，或「隔离合成 → 联动组蒙版」的矢量加减/重置来源，打开「排除描边」。原画仍可见、可继续编辑；普通线条和压感墨迹的展开带不参与采样。无填充的普通线稿贡献为零；反相仍在取样后计算。液态布尔运算已经转成实体的轮廓是填充几何，不再次剥离。此项不可用于 PNG、豁免层或带特效来源。旧工程默认保留描边。
- 输入「联动组蒙版 双窗 隐藏全部 左扇:隐加:排除描边,右扇:隐加:排除描边」替换整套规则；也可用「联动组蒙版 双窗 计入描边 左扇」或「联动组蒙版 双窗 排除描边 左扇」只切换一个既有来源。「蒙版堆栈 日光 格一,格二 添加:正常:0.5:排除描边 添加:正常:1」建立独立蒙版。两种动作分别加后缀 child:addHidden:fill、add:normal:0.5:fill。可先「检查蒙版堆栈」；提交后一步撤销。
- 继承组蒙版与本层蒙版都包含并集时，分别求覆盖率，最后相乘。每个接收层的累计采样数仍不超过八，保留旧工程的顺序和来源。不会移动或改写底层工程中的蒙版表达式。
- 验证：GROUP_PIXELS=1 bash GroupCompositeTests/run.sh；StudioChatTests/run.sh 配置 ANIMUSE_MASK_EVIDENCE 后再执行 python3 GroupCompositeTests/fill_pixels.py "$ANIMUSE_MASK_EVIDENCE" --controller。Apple 验收为 GroupCompositeAcceptanceTests.testFillOnlyAndExpressionProductInMetal；独立像素比较不代替 Metal。
- 参考 [Moho 14.2 蒙版抗锯齿说明](https://moho.lostmarble.com/blogs/news/moho-14-2-is-here-free-update-for-moho-14-owners) 与 [14.3 描边改进](https://moho.lostmarble.com/blogs/news/moho-14-3-mantis-shrimp-free-update-the-most-powerful-brushes-for-animation)。不声称与 Moho 边缘像素或交换格式完全相同。

### 隔离子组作轮廓集合

「联动组蒙版 双窗 隐藏全部 叶丛:组轮廓隐加」将双窗的隔离子组叶丛按各直接子层的原始轮廓合并，可选择组轮廓添加／隐加／隐减／重置添加／重置隐加（groupAdd、groupAddHidden、groupSubtract、groupReplace、groupReplaceHidden）。单个组角色保存在父组，改动叶丛成员时重新求值，组变换、成员变换与成员动画透明度保留。减去一个并集相当于按各子层分别减去，重叠区不会开出重复的孔。

这是原始轮廓集合，不是把离屏合成结果再当纹理：不取组透明度、子层眼睛、背景混合、滤镜或组内蒙版。只接受直接的 1 至 8 个未加蒙版、无特效的矢量和普通 PNG；每个接收层依然总计最多 8 个源。排除描边需把矢量提升为单独的轮廓源。多级嵌套作源、任意合成后的图层组、PSD/Moho 无损交换及实机显示尚不能据此认定。


### 读取实际合成结果

若需要让源组内部的蒙版、子层特效、切换和遮挡也改变外部蒙版，先把源组设为隔离合成，再在目标的「蒙版堆栈」选择该组的「组合成」来源。联动组也可给一个合格隔离子组选「组合成隐加」；「组轮廓隐加」仍只取原始轮廓。隐藏源组的眼睛不会删除它作为蒙版的贡献，但源组内部子层的眼睛仍参与求值。

对话示例：`蒙版堆栈 雨粒 雾源 添加:反相:0.7:组合成`。适用的普通粒子或曲线粒子先绘出整个发射器，再对结果应用一次蒙版与图层透明度。多平面使用清晰镜头（光圈为 0）时，可按画稿自己的深度投影后再合成透明度；立体预览和 TIFF／MOV 在各眼独立求值。支持下述单眼和双眼传统 Gaussian 景深，可与离屏快门和智能骨虚化联用，另有不带快门的有限光圈输出；粒子蒙版和像素外扩仍不支持。缝补、视频、真 3D 网格、分层 PSD 和 Moho 无损交换不能按普通隔离组处理，超出支持范围会明确拒绝。见[已合成透明度的测试与边界](../CompositedMaskTests/README.md)。

二维场景里，隔离组内的未绑定、未变形单行文字可以贡献透明度，并保留位置、透明度和文字编辑。把文字放进隔离组后，用「蒙版堆栈 红字 文字组 添加:正常:0.75:组合成」，不要把单个文字层当作普通蒙版来源。可用「查找AI工具 mask_stack」核对当前选项；是否能提交，以预演的实际来源和目标为准。多行、文字框自动折行或沿曲线变形的文字不是合成蒙版来源；开启多平面后，含文字的蒙版来源组也不能用，即使光圈为 0。要保留多平面，请用矢量图稿替换蒙版组里的文字。

### 单眼和双眼传统高斯景深

先设置矢量来源组和组合成蒙版，再用「景深强度设为12」开启传统景深。系统先按各层的深度在加宽的画面内求清晰蒙版，再对已经裁好的接收平面做高斯模糊。蒙版本身不模糊；画面外原本会从模糊边缘透入的内容不会被提前裁掉。跨深度隔离组仍在内部合成后施加组蒙版，不模拟真实摄影光圈。开启左右眼时，每只眼睛都按自己的机位重新投影、扩边和模糊。摄影高斯、文字/粒子蒙版源、像素外扩或真 3D 网格仍会被明确拒绝，不会静默改变现有相机和画稿。

支持原生单眼光栅、[立体 TIFF／MOV](STEREO-DELIVERY.md) 及正常混合、无特效、无自定义排序的纯矢量 SVG（单帧或序列）。网页尚不能保持这种扩边。用 [ProjectedMatteTests](../ProjectedMatteTests/README.md) 复核；浏览器与 iOS Metal 使用不同高斯实现，不宣称两者逐像素相同。

### 智能骨控制接收平面的虚化

例如给远处红色背景加上两级组合成窗花蒙版，近景人物保持清晰。开启传统多平面，基础虚化设为 0，焦点放在人物平面，选用本地独立控制骨「光斑」。发送：

> 智能骨通道 相机 驱动 光斑 角度60 虚化强度 增量24 线性；智能骨转盘 光斑 0.5秒 角度60 线性

从空旋转轨开始，播放到 0.25 秒时，拨杆为 30°，合成强度是 12；到 0.5 秒时变为 24。基础值和源组本身没有被烘焙。**这是镜头强度，不是给蒙版源加 24 像素模糊。** 画面先用清晰源裁切，然后按每个接收平面与焦面的距离决定模糊半径。可通过负增量把正的基础值压回 0；多根骨合并后才限制到 0…36。

- 在「检查智能骨」查看当前播放头合成值；「检查摄影设置」区分基础强度与逐采样求值。左右眼和快门子帧独立投影、扩边，回到清晰时不复用旧虚化。网页拒绝有此虚化通道的多平面组合蒙版，即使起始帧清晰。快门需要离屏光栅成片；不带快门的纯矢量镜头可用单帧或序列 SVG。
- Agent 在含多平面组合成蒙版的工程中，可用上面的精确请求先写一档 `smart_channel`，再按照顺序写同一根骨的 `smart_driver` 键。每写一步，按回执的 `verify_with_inspect_bone_pose` 指定目标和时间读回：第一步核对当前播放头、虚化档的角度/增量/缓动，后续核对每个实际旋转键和解算角。只查项目概况、另一根骨、错误时间或只完成第一步均不行。`camera_blur.gain` 是这次采样的镜头值，不是已渲染的证据。
- [Moho Pro 功能说明](https://moho.lostmarble.com/pages/features)分别列出 Smart Bones、深度蒙版、多平面镜头与景深。这里验证的是 Animuse 组合使用这些能力的方法，不代表原厂所有控制器或摄影光瞳兼容。


### 有限入瞳离屏输出

在已有多平面组合成蒙版的工程中，打开属性里的摄影景深，选择圆形或 3–11 片叶片。也可以发送：

> 有限光圈景深 焦距85mm 光圈2 感光面36mm 叶片5 角度20 宽高比1.3

叶片填 0 表示圆形。数值分别保留为可编辑镜头焦距、光圈、感光面、形状、旋转和宽高比；光圈关键帧仍可独立编辑。Agent 用精确的 `depth_lens` + `shape: pupil`，并以 `inspect_project(kind:scene)` 的 `physical_pupil` 核对所有六项设置。`evaluated_f_number` 会反映当前播放头关键帧；检查不生成媒体。`inspect_mask_stack` 的 `per_pupil_projection` 区分这个配方与先裁后虚化的传统配方。

原生单眼光栅和立体输出每眼独立用 20–44 个等面积瞳孔样本。每条光线先重投影原稿与全部蒙版来源，再应用有序蒙版和遮挡；最后在线性光下平均预乘画面。**不是分别模糊蒙版和接收图层**。编辑窗仍是裁切后虚化预览近似。离屏结果是有限采样的薄透镜近似，不是光学整机仿真。脚本复核见 [ProjectedMatteTests](../ProjectedMatteTests/README.md#有限光圈交叉深度复核)。

这一模式最多 4 个组合成来源、96 个图层，单眼最多 3,145,728 像素及 126,000,000 累计像素样本。拒绝越过画稿的镜头、无效焦面、传统智能骨虚化与活动快门的混合、自定义深度排序、真三维网格、投影文字/粒子来源及像素外扩。SVG、网页与分层交换不会烘成不正确的替代结果。关闭有限入瞳可恢复传统景深；错误不改写来源或发布不完整的导出。
