# Animuse 与 Moho Pro：逐项核对记录

[Stage 23 逐项改动与验证范围](STAGE23.md) · [38 项操作示例](STAGE23-38.csv) · [本轮工具清单](STAGE23-IDS.json)

**截至 2026-12-14 · iPhone / iPad 源码候选，不是已验收的 Moho 替代品。** 适合先用自有素材和短镜头平行制作；依赖 .moho 往返、实时面捕、任意矢量拓扑动画、带透视的多点跟踪、原生 HDR 或脚本的项目不要直接迁移。原工程及外部素材请留副本。

核对基准为 [Lost Marble 下载页](https://moho.lostmarble.com/pages/download)标示的 14.5.1、[功能页](https://moho.lostmarble.com/pages/features)和 [Moho Pro 14 说明](https://moho.lostmarble.com/products/moho-pro-14)。下列范围按 [《Moho 14 用户手册》附录 A](https://manual.lostmarble.com/app/page/1H5nBqcWSrymo6DKTYfMTUXem1N3nKTXE?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)的制作任务整理，**†** 标出 [14.5 SHOWTIME 更新](https://moho.lostmarble.com/blogs/news/moho-14-5-showtime-design-rig-and-animate-characters-live-all-the-power-of-moho-now-live)中特别增加或改善的项目。另核对了 [14.5.1 更新说明](https://moho.lostmarble.com/blogs/news/moho-14-5-1-is-here-new-free-live-playback-only-mode-real-masking-for-liquid-shapes-and-more)，其中共享 Live Model 的播放模式与实时采集/制作分开，Liquid Shapes 的 Clip 蒙版另对照。按行为合并重复的窗口、工具及菜单项，不复刻原表；不是所有命令逐个一对一核验，不以行数计算完成率。AI 是 Animuse 自有工作流，不计入 Moho 覆盖。

历史基准见 [Stage 22 报告](STAGE22.md) 与[原调用目录](STAGE22-IDS.json)。Stage 23 保留原验收状态，新增代码待在 Apple 环境运行。

## 读法

- **已有**：在本项目能定位具体做法，限本行所述结果，不代表 Moho 全部选项或性能。
- **局部**：有能用的子集或替代办法，右栏写明关键差异。
- **待验**：有接口或源码，但结果主要依赖设备、权限、编解码器、云服务或尚待验证的组合；暂不列为通过。
- **缺项**：在本次核对的代码和 UI 中未找到可满足此任务的通路。参考的是最相邻的实现，不声称证明不存在任何第三方解决办法。
- **入口**按已找到的直接通路标识：手＝编辑器/项目库；聊＝对话动作或工具面板动作；镜＝AI 短片分镜；引＝导入转换；核＝引擎行为；无＝没有可确认入口。“聊”不等于“镜”；“手”不保证模型能操作同一选项；未列出的方式不主张已接通。
- **证据**是源码定位而非跑分；末列指向[验收剧本与运行方式](MOHO-ACCEPTANCE.md)。若核心、UI、设备结论有差异，以各自能验证的最小范围为准。**整表均未据此认定 iOS 真机、真实模型或专业项目交付通过。**
- [导出 CSV 与一致性校验](check-parity-matrix.py)：在项目根执行 `python3 docs/check-parity-matrix.py`；加 `--csv > parity.csv` 可在表格软件中逐项分派。加 `--require-implementation` 时，只要还有局部、缺项或待验，就以非零状态退出；它不是兼容认证。该校验不运行引擎。 用 `--compare 上一版.csv` 防止换组掩盖缺口；`--require-ai-entry` 单独列出未记载通用对话入口的制作行为，不以分镜模板充数。


## 本次可复核的制作证据

- [第 13 轮验收规则](STAGE13-EVIDENCE.md)：有对话能力的升级组另需实际命中编辑目标的 AI 执行证据，不能用入口数量代替。

- [第 12 轮功能核验规则](STAGE12-EVIDENCE.md)：状态从「局部」升到「已有」须附编辑、存档重开和输出三类证据，不以新增入口或注册测试数量代替验收。

- [第 11 轮操作与验证](STAGE11-WORKFLOWS.md)列出可直接使用的对话示例、实际文件和原生设备验收步骤。主机执行、真机功能和模型服务分别计证。

- 活路径约束、非破坏动作循环、混合遮罩、三角变形笼和多曲线编排增加了可编辑样本。绘画、动作和合成还须分开验收平台差异；AI 的结构化动作接入不等于全应用自动化。

- [原厂课程工程的本地交换检查](MOHO-EXCHANGE.md)覆盖 4 个 v1041 源工程。未修改的保留副本通过原工程 JSON 逐字节比对；对启用物理的组提示预览差异，并拒绝改写依赖轨道。此项不验证原厂桌面打开、刚体结果或渲染像素。

- [关节缝补](JOINT-PATCH.md)、[局部针骨与描点骨链](LOCAL-RIG.md)采用真实矢量路径和保存格式，网页分别在两个姿势做像素见证；原生验收不代签。Mac 可本机运行 [AppleAcceptance](../AppleAcceptance/README.md)，私有仓库可手动启动同一套模拟器检查。

- 此前加入独立动作包的两个不同骨长工程、精确换图和实际 HTML 像素对照；多轨曝光表、矢量布尔和一/双点跟踪均有可编辑测试包。[动作包说明](PORTABLE-ACTIONS.md)包含操作步骤。这些检查不等于真机兼容性。
- [风标工作台](../Examples/ProWorkflow/README.md)同一工程中核对实际逐点变形、真实曝光切换、更新一个动作源后两处活引用同步改变、图层组合应用与恢复，以及工程包和 48 kHz 立体声音轨的往返。4 秒、96 帧 MP4 来自 HTML 与 FFmpeg；不是 iPhone 原生输出，也不是线上大模型生成。

- [星台双镜](../Examples/Parity/README.md)在两段各 4 秒的工程中验证：刷新同一母版，保留本地位移和 ID；分别在第 48 和 36 帧切换骨架；保留镜头、声音并读回工程包。192 帧参考合片走网页渲染和 FFmpeg，**不是**原生队列产物，也没有调用大模型。
- [景深测试](../MultiplaneTests/main.swift)与[像素检查](../MultiplaneTests/pixels.py)核对了旧工程、关停效果、视差、分组和遮罩。5 米与 20 米的对焦交换在网页栅格化下可辨；不推定 iPhone GPU 结果相同。[移位描摹测试](../TraceGuideTests/main.swift)覆盖分侧变换、越界、关键帧、动画层祖先及焦点与骨架切点。
- 迁移优先级：先用自有两镜测姿势、遮挡、引用、口型和原生导出；其次查所需的逐点修形、动作引用、画格曝光与合成；涉及实时表演、其他工程格式或专业色彩交接时，将对应缺项视为正式替换的前置条件。
- [多角度](../RigSetTests/run.sh) 747 项断言覆盖命令、历史、IK、智能驱动、隐藏分支、PSD 可见性、HTML 和打包。[关联工程](../LinkedSceneTests/run.sh) 54 项断言与既有 480 帧工程回归覆盖本机操作和图层顺序；[对话](../StudioChatTests/run.sh) 覆盖本地规则、模拟协议、真实编辑执行、确认和撤销等检查。模拟响应与线上大模型验收分开。
- [队列检查](../BatchRenderTests/run.sh)覆盖注入的成功、失败与取消场景；星台两包用实际工程读入方式核对输入和剪辑计划（每段 96 帧、切点 96）。**没有在 iPhone 上运行原生队列、AVFoundation 合片或 Metal 预览**。表中 O13、O14 就最终交付保留“待验”。

## 1. 画稿、矢量和填色

对应附录 A 的矢量、填充、样式工具及 [14.5 绘画改进](https://moho.lostmarble.com/blogs/news/moho-14-5-showtime-design-rig-and-animate-characters-live-all-the-power-of-moho-now-live)。

| ID | 制作行为 | 状态 | 入口 | 实现与边界 | 证据 | 验收 |
| --- | --- | --- | --- | --- | --- | --- |
| D01 | 手绘、抽稀和平滑† | 已有 | 手聊 | 手绘输入和 AI 给定采样点走真实矢量构建；可按设置抽稀、平滑或闭合，而不是把图画烘成图片。 | [VectorAuthoring](../Animuse/Core/VectorAuthoring.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D02 | 描点、移动控制柄、增删锚点 | 已有 | 手聊 | 编辑器和 AI 可移动描点／控制柄、插入或删除锚点；可适用的点动画采用严格重映射，不任意更换拓扑。 | [VectorAuthoring](../Animuse/Core/VectorAuthoring.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D03 | 局部曲率、折角和手柄控制 | 已有 | 手聊 | 支持相同形状曲率、折角、控制柄及保留几何的细分。新增异构路径可编辑补间；导入参考轮廓后可在保存重开后继续拉锚点，未选形状与其他原曲线不被重写。适用有明确对应关系的轮廓，不自动重建任意面拓扑。 | [VectorAuthoring](../Animuse/Core/VectorAuthoring.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D04 | 点群缩放、旋转、斜切与透视 | 局部 | 手聊 | 新增横、纵向弯曲和带种子的节点扰动，支持基准稿或形状键。弯曲不自动增加直线节点。 增加框选、自定支点和平面四角拖设；闭合曲线全选时按透视自适应转成可编辑三次曲线并对旧键细分。实测最大局部误差低于0.02像素；局部选点和带绑定、笔刷或智能骨的拓扑变更仍受限。 Stage 23 · 基准直线和闭合边分为 2–32 段再弯曲。带蒙皮、权重、节点标签、智能修形或旧笔触的轮廓仍需先拆分。 | [Stage 23](../Animuse/Core/ContourTools.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D05 | 磁力笔与反向回到初始形† | 已有 | 手聊 | 磁力拖扫可对矢量或适用网格作推点和恢复第 0 帧，支持多种距离衰减；可编辑关键帧和真实导出已核对。不是所有复杂蒙皮或画笔的兼容。 | [VectorAuthoring](../Animuse/Core/VectorAuthoring.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D06 | 点或边的独立隐藏、裁尾焊接† | 已有 | 手聊核 | 可按个别锚点隐藏或恢复编辑柄而不抹掉笔画，并将多个独立路径的指定锚点持久绑定为可拖动、可释放的焊点；已验证逐帧节点、撤销和保存重开。未承诺任意拓扑重建或原厂所有交换格式。 | [VectorAuthoring](../Animuse/Core/VectorAuthoring.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D07 | 直线角度吸附与网格对齐† | 已有 | 手聊 | 可在平面及受支持的景深／透视视图网格和角度吸附，结合相机、图层变换和骨骼姿态反解到矢量本地节点。拖拽、精确 AI 命令、撤销、重开和回投影验证；非任意原厂蒙皮工具或 Pencil 验收。 | [CanvasSnap](../Animuse/Core/CanvasSnap.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D08 | 压感线宽 | 已有 | 手聊 | 普通自由手绘和高级画笔按节点保存压感线宽，保留中心线及控制柄，支持预演、闭合填充、文件重开和原有线型编辑。AI 直接发起压感中心线绘制。设备 Pencil 尚未实测，非等比例变换不冒称世界线宽兼容。 | [VectorBrush](../Animuse/Core/VectorBrush.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D09 | 逐点颜色、宽度曲线和随机线宽 | 局部 | 手聊 | 可编辑沿程宽度、色标、宽度倍率和宽度噪声，支持影像验证；不是对每种原始 Moho 笔刷和压力曲线的无损兼容。 Stage 23 · 按锚点之间的距离生成沿线宽度和 sRGB 渐变。对话工作台版改为按二次／三次贝塞尔实际弧长的有界近似取样，支持最多 256 个锚点；子路径间不跨空白插值，闭合接缝继承首锚点。可按每个子路径的任意弧长比例补点并写多色 RGBA/宽度和帧键，自动同步已有节点动画。受控拓扑或带旧笔锋键时不能增点，全笔刷兼容仍未完成。 | [笔锋补点](../Animuse/Core/ContourTools.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D10 | 图形笔、橡皮、笔刷纹理与分类† | 局部 | 手聊 | 实用轮廓笔、斜口、粉笔、鬃毛、叶/星、8×8 自制笔头与局部矢量擦除，支持本机预设和可编辑轮廓。无 Moho 纹理库兼容或所有材质类型。 Stage 23 · 从嵌入图片按透明度或暗度采样四级印章并生成矢量形状。现可按原图比例采样 8/16/32 格、256 级透明度或暗度、RGBA 原色，支持压感、旋转、间距与本机分类收藏；非原厂高分辨率动态笔刷库。 | [图片印章](../Animuse/Core/VectorBrush.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D11 | 手绘抖线、笔刷色彩漂移 | 已有 | 手聊 | 可编辑矢量抖线、笔刷色彩及宽度噪声有独立强度键，以秒、工程帧或实际姿态触发换纹，静止与回程可重复，原生和 AI 共用同一取样。液态组不套用手绘噪声，原厂纹理库另计。 | [VectorPointAnimation](../Animuse/Core/VectorPointAnimation.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D12 | 预制形状、道具 | 已有 | 手聊 | 七种基础几何预设有画布坐标、宽高、颜色、笔宽和适用边／尖／圈数；生成的是可编辑点，支持一次撤销与原锚点编辑，旧道具不变。真实 SVG 核验。 | [GeometryPreset](../Animuse/Core/GeometryPreset.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D13 | 文字与排版 | 已有 | 手聊 | 可设文字、粗体、斜体、字体、字距、描边宽度、文本框和对齐；属性面板与对话/AI 的 text/text_style 均可设置字距、描边宽度和文本框宽度。 | [PropertiesPanel](../Animuse/UI/PropertiesPanel.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D14 | 闭合填充和描边 | 已有 | 手聊 | 闭合路径有可编辑填描样式；可对现有形状单独改笔画宽度和颜色，支持 AI 审阅编辑，不等于各种自动桶填。 | [VectorOutlineEdit](../Animuse/Core/VectorOutlineEdit.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D15 | 填色桶：连接、补缝、可见层描摹、重着色† | 局部 | 手聊 | 本层及跨可见层追踪、可编辑区域边界、保留贝塞尔、形状或同色替换经过实际几何和像素检查。全画面 BGRA 描摹输入单测通过；iPhone Metal 输出和复杂嵌套工程仍待实机。 Stage 23 · 一次为 2–16 个区域重着色、原线填色或跨层描摹。重着色种子必须对应不同区域。新增「联动填色」：同层一个闭合凸轮廓和一条直线，可逐帧跟随源线或转成静态路径，颜色槽无重复锚点。原线填色在多曲线时仍为独立路径；不覆盖任意动态多曲线和复杂遮挡。 | [填色与联动](../Animuse/Core/VectorBucket.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D16 | 线性、径向、多色标渐变 | 已有 | 手引聊核 | 矢量填充统一编辑线性／径向焦点和 2–32 个带透明度的色标，可为几何与色标打键。使用独立 SVG 与 Chromium 比像素。独立描线材质及 Moho 格式不是本组的已验范围。 | [PaintStyleEdit](../Animuse/Core/PaintStyleEdit.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D17 | 按形状选择、调序、路径联选† | 已有 | 手聊 | 矢量层内可从锚点按连通路径扩选、整形选择和邻接分组；保持式调序键、布尔组边界和原点键保持可编辑。验证选点、保存重开及随机取帧。这里不声称支持原厂共享路径拓扑或无损互换。 | [ShapeStackEdit](../Animuse/Core/ShapeStackEdit.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D18 | 线条沿路径显露、画笔轮廓随时间变化 | 已有 | 手聊 | 线条起止和变宽轮廓可打键，连续或逐子路径正反、交替和错峰；矢量、蒙版与液态轮廓重开和输出验证，原生和 AI 同事务。原厂线型和笔刷库不承诺无损交换。 | [VectorPointAnimation](../Animuse/Core/VectorPointAnimation.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D19 | 形状实时布尔、软融合与空心描边† | 局部 | 手聊 | 闭合矢量实时合并、相减、相交、Clip、空心；增加融合半径关键帧、普通开口笔线、路径显露及隐藏段，独立解码比对实际像素。复杂笔压轮廓及所有原厂组合与 Apple 端仍未完全核对。 Stage 23 · 按帧写入 2–32 个液态融合半径键。须先建立布尔关系，任意拓扑、复合遮罩仍需原厂对照。 Round 26 · 新增「裁剪保留笔触」，可裁剪原始闭合描边、开口多色压感、显露及隐藏边；不画新剪切边，支持可重开的动态蒙版。原裁剪模式旧稿不变。 | [Stage 23](../Animuse/AI/StudioBatchEdit.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D20 | 共享样式库与批量换色 | 已有 | 手聊核 | 另有随工程保存的色板与当前选择，可从矢量层或工程内图片提取颜色。色板应用为一次性上色。 同一工程跨层关联命名填色、描边色、线宽和墨线动画样式；按通道覆盖或保样解绑。可导出带版本的样式书，在另一工程核对后应用及撤销。未承诺云端实时同步、Moho 原版笔刷库和任意渐变描边。 | [SwatchEdit](../Animuse/Core/SwatchEdit.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |
| D21 | 散布画笔 | 已有 | 手聊 | 可调精灵、范围、尺寸、颜色并另建一层，结果是粒子。 | [ToolStrip](../Animuse/UI/ToolStrip.swift) | [F01](MOHO-ACCEPTANCE.md#f01) |

## 2. 骨骼、智能驱动、物理与变形

依据 [§5.12 智能骨骼](https://manual.lostmarble.com/app/page/1IVCfA8Qu6XnErj5c6y4T2yBy0FdJ5fWrgnVehhGhDj8?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)、[§5.16 多套骨架](https://manual.lostmarble.com/app/page/1QO2dJGWUybmllOijA2WOQv7OCAQvkPJb0ZHCooLB27I?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)及 [§27.05 透视与四边形网格](https://manual.lostmarble.com/app/page/1MOOiPVj1RtDR7gBnyf2RjPIEHF09guNV7_TYhXDowCs?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)。

| ID | 制作行为 | 状态 | 入口 | 实现与边界 | 证据 | 验收 |
| --- | --- | --- | --- | --- | --- | --- |
| R01 | 新建根骨与子骨、改名、删除 | 已有 | 手聊 | 能新建根骨和子骨、改名、删除；AI 以精确目标定位，删骨只允许不牵连绑定、动画或子骨的一根本地末骨。 | [BonesPanel](../Animuse/UI/BonesPanel.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |
| R02 | FK 变换及局部角度限制 | 已有 | 手聊 | 旋转、偏移、双轴缩放；相对静止角限位。 | [Pose](../Animuse/Core/Pose.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |
| R03 | 双骨 IK 和目标手柄 | 已有 | 手聊 | 保持原双骨求解与手柄；另提供 3–16 骨数值求解、FK/IK 混合和目标动画，仍受层级与约束组合限制。 | [IK](../Animuse/Core/IK.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |
| R04 | 目标骨动画及重定目标 | 局部 | 手聊核 | 保留多段 IK 独立 FK/IK 强度、世界坐标键与旧硬切。新增长链对 1–8 个独立根手柄实时加权，可硬切、线性或平滑过渡，无需重算烘焙；命名手柄位置增删经对话审核。已覆盖保存重开、回读、撤销、角度与跨工程引用；不是任意目标或原厂约束图，Apple 真机与桌面 Moho 待验。 | [实时牵引](../Animuse/Core/IK.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |
| R05 | 骨骼重设父级动画、跳过 IK | 局部 | 手聊 | 可录离散换父/解绑，保持切点的世界姿势；可锁定指定关节的 FK 并继续解其他关节。拒绝循环与冲突，不做任意图、多目标混合。 Stage 23 · 批量写入 2–16 个保持姿态的换父和解绑切点。受既有 IK、循环、同帧冲突限制。 | [Stage 23](../Animuse/AI/StudioBatchEdit.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |
| R06 | 针骨、偏移绑定、连笔建链 | 局部 | 手聊 | 静态PNG与矢量层可做局部针骨、保留手绘权重的混合蒙皮，以及单骨刚性或2至4根普通骨的保姿偏移；继续可用笔迹建骨链。针骨上限3，动态生成画格、任意外部网格及Apple原生互通未覆盖。 Stage 23 · 叠加针场支持 8 针，独立矢量可直接创建，保留原权重。旧式四槽蒙皮仍为三针加稳定基准，需验证多针大图性能。 | [Stage 23](../Animuse/Core/LocalRigTools.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |
| R07 | 标签、颜色、控制骨隐藏 | 已有 | 手聊核 | 可对单骨或分支设置自定义标牌、RGB 和显隐；在骨骼列表或画布显示，不影响骨名、绑权和实际解算。保留删除标牌和一次撤销；只编辑本地对象。 | [RigVisibility](../Animuse/Core/RigVisibility.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |
| R08 | 图层刚性绑定及平滑蒙皮 | 已有 | 手聊 | 可自动或手选骨骼；渲染网格单顶点最多四个权重。 | [Pose](../Animuse/Core/Pose.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |
| R09 | 手工刷权重、镜像、平滑和归一 | 已有 | 手聊 | 按网格顶点刷权重并看热力图，亦可手动或在对话按编号绑定原始矢量锚点、解除逐点绑定并选择柔性骨骼子集。两种编辑不等同于相同权重算法。 | [PointRigEdit](../Animuse/Core/PointRigEdit.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |
| R10 | 自定义三角网格及四边形变形 | 局部 | 手聊核 | 同一二维三角笼可实际变形矢量与嵌入 PNG；可拆面、翻边、重定控制点、绑骨及打关键帧，另可四角透视。不是任意外部 Moho 三角网格与全部绑定方式的转换。 Stage 23 · 按同一时间样本提交 2–32 个网格控制点。不能替换已绑定顶点或任意导入网格拓扑。 | [Stage 23](../Animuse/AI/StudioBatchEdit.swift) | [F03](MOHO-ACCEPTANCE.md#f03) |
| R11 | 动态曲线弯曲、可压缩曲线 | 已有 | 手聊 | 原有矢量与 PNG 多曲线变形、压缩和骨骼驱动保留。新增共享或本地曲线的原轴关键帧（单点、切线、整轴）、原轴时间查询和多层预览，可与既有弯扭控制叠加，保留画稿与布局；iOS Metal、桌面原厂交换未实测。 | [CurverEdit](../Animuse/Core/CurverEdit.swift) | [F03](MOHO-ACCEPTANCE.md#f03) |
| R12 | 点级修形与形变目标混合 | 已有 | 手聊核 | 对同拓扑矢量的锚点与手柄记录正反角度目标、多驱动分量混合，可从已有局部帧取目标、叠加时间动画、在实际像素验证。没有跨拓扑补画。 | [SmartShapeEdit](../Animuse/Core/SmartShapeEdit.swift) | [F03](MOHO-ACCEPTANCE.md#f03) |
| R13 | 智能骨骼驱动其他属性 | 局部 | 手聊核 | 新增七轴透视与焦面、虚化、透视和物理光圈等镜头拨杆。手动试拨与 AI 进入同一编辑事务，保留源镜头键；未覆盖任意效果属性和原厂动作控制格式。 Stage 23 · 按骨骼世界角烘焙模糊、发光、描边或阴影半径。最多 121 帧，未实现全部属性的实时多轴关联。新增单形状及单个渐变色标的有符号实时驱动，形状重排、插入硬边、焊合和裁剪时重映射；预演和源画稿可分离，仍非原厂动作格式。 | [Stage 23](../Animuse/AI/StudioBatchEdit.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |
| R14 | IK 与智能骨骼同时工作 | 已有 | 聊核 | 对话可分别配置 IK 和智能骨通道；同工程实际联动求解仍保证独立子骨驱动。目标不存在时拒绝或跳过，不写冲突轨。 | [Pose](../Animuse/Core/Pose.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |
| R15 | 新建或录制智能动作的可视化拨杆 | 已有 | 手聊 | 可从选定的已存本机动作新录或扩充独立智能拨杆；正负两侧支持录制12类骨骼及图层通道、贝塞尔和换画；可原生旋转拨杆、保存重开并修改结果。快照不是任意格式原动作的动态引用或无损交换。 | [SmartShapeEdit](../Animuse/Core/SmartShapeEdit.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |
| R16 | 前后错帧约束 | 已有 | 手聊核 | 普通 FK 平移、旋转和缩放可独立跟随任意合格源骨，按工程帧率设置提前或延迟、混合和解除；保留手工键。拒绝图环与过深级联，不等同原厂脚本或任意 IK／智能通道。 | [FKFollowEdit](../Animuse/Core/FKFollowEdit.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |
| R17 | 骨骼惯性、风、地面、互碰 | 局部 | 手聊 | 圆形、矩形代理的平移碰撞、风、重力、反弹、摩擦和固定障碍可烘焙；另有质量、重力和正负错帧的骨骼五通道弹性烘焙，保留源轨。两种路径都有可编辑键、审阅、重开和实际帧；尚非任意形状的碰撞转矩、完整 Moho 物理系统或设备实时模拟。 Stage 23 · 圆形代理采用实心圆盘转动惯量和摩擦冲量，写旋转键。需中心轴，矩形仍只平移，未实现任意多边形刚体。 | [Stage 23](../Animuse/Core/RigidStage.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |
| R18 | 布料和撕裂 | 局部 | 手聊核 | 新增带钉点、碰撞和预定义可断接缝的二维布面，可预演并烘焙到可编辑的向量网格关键帧；保留旧骨链。非任意路径破面、三维织物仿真或未经证实的通用自碰撞。 Stage 23 · 定帧或应变触发后按 1–60 帧间隔逐针开缝，报告实际断开数。预设接缝和二维面，未实现任意裂口或三维自碰撞。 | [Stage 23](../Animuse/Core/ClothStage.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |
| R19 | 单图、分件图自动搭骨架 | 局部 | 手引聊 | 透明通道、前景识别或按部件名/位置估算；重叠肢体必须人工修权。 Stage 23 · 由透明度阈值识别单图并保留留白位置，批量命名骨骼。限透明单人正面近似，遮挡和重叠肢体要人工修正。 | [Stage 23](../Animuse/AI/StudioBatchEdit.swift) | [F03](MOHO-ACCEPTANCE.md#f03) |
| R20 | 已有角色不同视角 | 已有 | 手聊镜 | 用户自备正／背／侧稿可分支标记；依据既有驱动骨真实世界轨迹选角度、不受相机平移干扰，产出可编辑切点，停步保留原视角。缺少指定角度画稿时不猜图、不偷偷镜像。 | [RigSets](../Animuse/Core/RigSets.swift) | [F03](MOHO-ACCEPTANCE.md#f03) |
| R21 | 自建多套骨架切换 | 已有 | 手聊 | 独立身体枝内可嵌套表情或其他替换组；选择深层分支可原子切换完整祖先路径，休眠分支不影响输出；支持递归复制和独立关键帧，拒绝同一组内相互覆盖的分支。 | [RigSets](../Animuse/Core/RigSets.swift) | [F03](MOHO-ACCEPTANCE.md#f03) |
| R22 | 不同方向切换后的透视补间 | 已有 | 手聊核 | 配对的矢量方向稿可做逐帧透视转身，保留原有步态、嵌套表情和独立配件，支持动态形状、手调遮挡及编辑生成关键帧；不是补画未知视角或自动推断所有遮挡。 | [PerspectiveTurn](../Animuse/Core/PerspectiveTurn.swift) | [F03](MOHO-ACCEPTANCE.md#f03) |
| R23 | 叠加表演、步态与接地 | 已有 | 手聊镜 | 用户自有侧向角色可指定驱动、腿和鞋，生成精确可编辑步态；按世界坐标锁定支撑脚，跑步保留腾空，手臂可选随动。不是任意骨架自动适配、非平地求解或美术质量认证。 | [GroundedGait](../Animuse/Core/GroundedGait.swift) | [F03](MOHO-ACCEPTANCE.md#f03) |
| R24 | 单帧交换左右姿势 | 已有 | 手聊核 | 成对活动 FK 单帧镜像互换或单侧复制，兼容不同父骨与绑定竖轴／根骨轴，保留非目标整帧。原生和 AI 走同一事务；不承诺任意剪切、IK 驱动关节或子帧。 | [PoseReflectEdit](../Animuse/Core/PoseReflectEdit.swift) | [F02](MOHO-ACCEPTANCE.md#f02) |


## 3. 图层、素材、引用与合成

对应 [§10.11 引用图层](https://manual.lostmarble.com/app/page/1J1cc6oaZrOnrEX5Z2v-lDMagrvjpTO34T1p7im682Is?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3) 和附录 A 的图层工具、图层类型与媒体。

| ID | 制作行为 | 状态 | 入口 | 实现与边界 | 证据 | 验收 |
| --- | --- | --- | --- | --- | --- | --- |
| L01 | 图像、矢量、文字、粒子、分组与切换层 | 已有 | 手引聊 | 图层类型由工程模型持久化；部分需导入或通过建角色产生。 | [Project](../Animuse/Core/Project.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L02 | 显隐、改名、上下调序 | 已有 | 手聊 | 编辑器及受审核 AI 支持显隐、改名、同级上下调序；保留 ID、动画和蒙版。通常不改变深度及切换层曝光。 | [LayersPanel](../Animuse/UI/LayersPanel.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L03 | 复制、粘贴和水平翻转 | 已有 | 手聊 | 完整视觉分支可复制、跨项目暂存粘贴和水平镜像，保留位图、父子关系、适用蒙版、骨骼角度、动作和智能通道。不把音轨、动态外链或相机作为剪贴板内容；支持的引用副本明确脱离源工程。 | [LayerTransfer](../Animuse/Core/LayerTransfer.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L04 | 位置、比例、旋转、透明度 | 已有 | 手聊 | 二维图层变换、时间轴数值和关键帧。 | [PropertiesPanel](../Animuse/UI/PropertiesPanel.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L05 | 动画层筛选† | 已有 | 手聊 | 原生筛选与 AI 检查共用动画图层索引，按关键帧、修饰器、可用骨骼驱动及隐藏祖先区分，保留祖先上下文；不是逐像素运动侦测。 | [AnimatedLayerIndex](../Animuse/Core/AnimatedLayerIndex.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L06 | 多图层选区及主选切换† | 已有 | 手聊 | 2–64 层支持按包含或相交框选、手动切换主层及以主选为支点拖动、旋转、缩放和确认；保留撤销和既有只读边界。位图与文字按框，不把遮挡当作逐像素选区；不是所有编辑器工具均带框选。 | [LayerMarquee](../Animuse/Core/LayerMarquee.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L07 | 多条件标签检索、注释及分层颜色 | 已有 | 手聊核 | 支持制作注释、图层和时间轴色标、全部／任一标签、类型、保存显隐、跨名称与注释搜索、批量确认与撤销。独立于真实渲染和内部指令标签。 | [LayerMetadataEdit](../Animuse/Core/LayerMetadataEdit.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L08 | 图层构图快照、批量切换可见集合 | 已有 | 手聊 | 用 UUID 保存并恢复可见组合，可导出单组合的独立副本或把各组合的 PNG 序列按目录打包；不改变宿主图层结构和动画。 | [LayerComps](../Animuse/Core/LayerComps.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L09 | 蒙版及裁剪 | 局部 | 手聊核 | 蒙版来源可独立排除描边和压感笔触。组累计蒙版与本层蒙版可各含并集；普通隔离子组可用最多8个矢量或 PNG 原始轮廓实时入蒙版。未覆盖任意效果合成作源、Metal 与交换。 Stage 23 · 一个蒙版源追加到 2–16 个目标，可反相、只取填充。单栈仍有容量和循环限制，复杂嵌套需逐帧验证。 | [Stage 23](../Animuse/AI/StudioBatchEdit.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L10 | 混合模式 | 已有 | 手聊核 | 17 种混合；可嵌套跨景深隔离，子平面在组内排序与虚化，整组在锚定深度作为一个片段参与外部遮挡，并只应用一次不透明度、混合及蒙版。不宣称无限嵌套或所有渲染器像素完全相同。 | [GroupCompositeEdit](../Animuse/Core/Project.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L11 | 阴影、发光、描边、模糊 | 已有 | 手聊 | 普通图像、矢量和文字层的四种效果可分别打键、调色与读回。矢量样本实际保存、重开，并验证 HTML 和 SVG；限普通层效果，复杂组、粒子和部分透视组合仍不覆盖。 | [Scene](../Animuse/Core/Scene.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L12 | 关节遮缝专用 Patch 层 | 已有 | 手聊核 | 关节补片可按帧跟随矢量源的物理变形与纯色或渐变填充，保留手动配色，并可在指定图层上方编辑骨、源层和遮缝范围；源不可用时不显示悬浮色块。不等同原厂文件无损往返。 | [JointPatch](../Animuse/Core/JointPatch.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L13 | 专用骨骼层、音频层、视频层、注记层与 3D 层 | 局部 | 手聊核 | 五类专用层有真实骨架控制、音频时序/静音、可计时注释、视频抽帧与 3D 投影播放；可保存、撤销和 AI 调用。没有长视频实时解码、真正三维场景或 Moho 专用层无损往返。 Stage 23 · 多条注释、骨骼、静音视频或三维专用层按帧排布。不替换配对音轨，专用层之间的任意嵌套仍未覆盖。 | [Stage 23](../Animuse/Core/StageLanes.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L14 | 参数化粒子与环境效果 | 已有 | 手聊镜 | 可做雨雪、星光等并固定随机种子；不是流体模拟。 新增 [曲线路径粒子](../CurveParticleTests/README.md)：用独立素材画稿、按层顺序或种子随机发射、逐粒子错帧及暴露间隔。限单条开放或闭合轮廓和普通矢量素材；不含任意绑定、跨工程链接或原厂粒子图层互换。 | [Pose](../Animuse/Core/Pose.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L15 | 沿已有矢量路径运动 | 已有 | 手聊核 | 可非破坏性沿活动矢量导线做弧长动画，进度可打键，切线、法向偏移与沿线弯曲可编辑；换轮廓不丢进度键，导线改动画会实时重算。受支持图层范围内有宿主和渲染证据。 | [PathFollowEdit](../Animuse/Core/PathFollowEdit.swift) | [F05](MOHO-ACCEPTANCE.md#f05) |
| L16 | 跨工程场景引用† | 已有 | 手聊核 | 可附加本机工程或层树、嵌套快照、手动重新关联、经同意递归刷新并保留各级局部动画、解除后独立播放。支持离线；限制可见的依赖范围和层数，不声称云端协作或无限深。 另支持 [同工程实时图层引用](../LinkedSceneTests/README.md)：普通矢量、位图和文字叶图层可按通道覆盖、恢复或解除。不能把普通叶图层证据外推到整组任意递归或 .moho 实时引用；交换时展开为独立图层并提示。 | [LinkedScenes](../Animuse/Core/LinkedScenes.swift) | [F06](MOHO-ACCEPTANCE.md#f06) |
| L17 | 外部媒体实时重载、跨机器源路径 | 局部 | 手聊引 | 增加跨机同名目录分辨及明确的本地选取和分配；在换机后按相对后缀重新对应持久来源，不携带设备授权。前台筛查、用户确认与坏批次回退；不含网络跨机器常驻、云同步或 Apple 文件提供方实测。 Stage 23 · 同源媒体按编号批量补登记，核对内容指纹、素材类型、采样方式和名称冲突。只复用工程内已有的唯一同源名称标识，换机选取与刷新仍需授权及双机验证。 | [Stage 23](../Animuse/AI/StudioSourceAudit.swift) | [F06](MOHO-ACCEPTANCE.md#f06) |
| L18 | 照片导入、去背景 | 待验 | 手聊 | 图片入口与前景识别依赖 Apple 框架、权限和输入图像质量。 | [AppModel](../Animuse/App/AppModel.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L19 | 分层 Photoshop 导入 | 局部 | 手引聊 | 不同的审核模式可将来源删掉的 PSD 图层转为隐藏本地归档，保留矢量蒙版、骨架与关键帧；不将普通刷新或监测升级为结构操作。完整 PSB、调整层、智能对象、复杂冲突与 Apple 互通仍未覆盖。 Stage 23 · 按 PSD 批次和源层编号保存隔离组合，保留其余批次与当前画面的显隐。需要完整且唯一的导入记录，未新增 Photoshop 智能对象或调整层解码。 | [Stage 23](../Animuse/AI/StudioBatchEdit.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L20 | SVG 路径与图层导入 | 已有 | 手引聊 | 通过本地文件选择或 AI 发起审阅导入可编辑静态 SVG，保留基本图形、曲线弧、分组、内联填描、线性与径向边界框渐变及单级用户空间裁剪。重开可重画填色、移动裁剪；不支持通用 CSS、外部链接、脚本、嵌套裁剪、任意网页 SVG。 | [SVGScene](../Animuse/Core/SVGScene.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L21 | 动态 SVG 转轨道 | 局部 | 手引聊 | 静态编辑保留，动态SVG可转化受支持的 CSS 与声明式 SMIL 轨，包括关键姿势、变换、不透明度、同拓扑路径及受控重复或保持；不执行JS，不覆盖浏览器的任意CSS、事件或外部资源。 Stage 23 · SMIL 平移与不透明度支持 paced 距离配时。限非零相邻间距，不支持任意 SVG 动画、脚本或路径节奏。 | [Stage 23](../Animuse/Core/SVGScene.swift) | [F04](MOHO-ACCEPTANCE.md#f04) |
| L22 | 视频导入参考与图片序列 | 局部 | 手引聊 | 保留抽帧参考和图片序列，新增短电影采样、可编辑入出点、速度、倒放和原声混音。可在对话预审，读取原片要用户点选；短片是内嵌缓存，未达任意素材连续流式剪辑，也未跑原生 AVFoundation。 Stage 23 · 按帧错开放置已导入的静音影片，保留已有素材采样。配对声画仍走原有音画重剪，未支持任意变速音画同步。 | [Stage 23](../Animuse/Core/StageLanes.swift) | [F07](MOHO-ACCEPTANCE.md#f07) |
| L23 | 视频/序列运动跟踪与人脸骨架重建† | 局部 | 手聊核 | 支持 3 到 32 点加权相似变换，支持跟随、贴附和稳像，实机待验。 单点或双点 RGB 曝光跟踪新增用户明确指定的有界短遮挡恢复；采用实际重新测量，遮挡段与确认帧分开标示为可编辑数据；默认失配仍拒绝。非任意透视、非刚体重建或面部骨架。 Stage 23 · 4–8 个点可选择排除单个明显离群点，标注被排除的测量。每张最多一个，特征丢失和多个候选停下，仍非完整人脸重建。对话工作台版增加单主体本机视频面捕，写入可编辑的头部、眼口与拨杆轨；可为居中肖像创建针骨与三角网格。真实 Vision 拍摄条件待 iOS 验证。 | [视频面捕](../Animuse/Core/VideoFace.swift) | [F07](MOHO-ACCEPTANCE.md#f07) |
| L24 | 替换、压缩、清理素材 | 已有 | 手聊 | AI 可查本工程嵌入图像序号，审阅后替换、无损压缩或清理闲置；不传路径，不改原件。压缩不是跨工程、可逆的代理素材系统。 | [StudioMedia](../Animuse/AI/StudioMedia.swift) | [F06](MOHO-ACCEPTANCE.md#f06) |

## 4. 时间、动作和逐帧动画

参照 [§17.02 动作窗口](https://manual.lostmarble.com/app/page/1pvZqgdUS33LE1epBuzPOQN2wQJvE2ij2BciaXfVnrZs?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)、附录 A 的时间轴及 [14.5 洋葱皮改进](https://moho.lostmarble.com/blogs/news/moho-14-5-showtime-design-rig-and-animate-characters-live-all-the-power-of-moho-now-live)。

| ID | 制作行为 | 状态 | 入口 | 实现与边界 | 证据 | 验收 |
| --- | --- | --- | --- | --- | --- | --- |
| T01 | 播放、逐帧、循环和定位 | 已有 | 手聊 | 可在编辑器与 AI 设定和取消按帧预览区间、循环、逐帧和定位；区间可撤销、保存重开，分数帧率不会挪动原键。此区间不是导出裁剪。 | [StudioTimeline](../Animuse/AI/StudioTimeline.swift) | [F08](MOHO-ACCEPTANCE.md#f08) |
| T02 | 分轨显示和检索 | 已有 | 手聊 | 统一分轨检索覆盖图层与骨骼、相机、曝光、音频、动作、标记及轨道状态；可筛选定位到连分数时钟子帧。对话检查不改作业，定位和清除选择须确认；搜索暂态不污染保存工程。 | [TimelineFinder](../Animuse/Core/TimelineFinder.swift) | [F08](MOHO-ACCEPTANCE.md#f08) |
| T03 | 多轨打键、删键、列选与平移 | 已有 | 手聊 | 可选相机、全部、图层或骨骼；按帧新增、移动、复制和删键列，碰撞和越界整体拒绝。切换键可移动，插入只打数值变换，子帧键不挪。 | [TimelineEditing](../Animuse/Core/TimelineEditing.swift) | [F08](MOHO-ACCEPTANCE.md#f08) |
| T04 | 临近键导航、标记和回看 | 已有 | 手聊 | 时间轴可跳到相邻键，标记可命名定位。 | [TimelinePanel](../Animuse/UI/TimelinePanel.swift) | [F08](MOHO-ACCEPTANCE.md#f08) |
| T05 | 姿势快照与自动冻结 | 已有 | 手聊核 | 手动修改一根骨时可启用同一角色的姿势自动捕获，支持单帧快照和普通 FK 区间定姿，区间后恢复；AI 按帧指定同一事务。保留原有手动路径，不把 IK、Smart Bone 或动作引用错误烘焙成关键帧。 | [TimelineEditing](../Animuse/Core/TimelineEditing.swift) | [F08](MOHO-ACCEPTANCE.md#f08) |
| T06 | 推帧、缩放时间、插入空档 | 局部 | 手聊核 | 除波纹编辑及独立声音伸缩外，已确认的短片可同步重裁画面与真实双声道，并在正播或反播保留基频；保存选段原声便于重算。未覆盖任意混合轨、变速曲线、长片实时解码和 Apple 实机。 Stage 23 · 分段映射平移、旋转、缩放和透明度六条普通键轨的时间。要求首尾不变，未重采样音频、动作引用或程序化时间轨。 | [Stage 23](../Animuse/AI/StudioBatchEdit.swift) | [F08](MOHO-ACCEPTANCE.md#f08) |
| T07 | 曲线图、数值及贝塞尔手柄 | 已有 | 手聊核 | 多条数值通道可编组、同轴叠图或分栏，保存组，并在同一选择范围内精确改值、时间、缓动和贝塞尔手柄。独立核对采样；不代签原生日常触控体验。 | [CurveStudio](../Animuse/Core/CurveStudio.swift) | [F08](MOHO-ACCEPTANCE.md#f08) |
| T08 | 线性、缓入缓出、弹性、回弹 | 已有 | 手聊 | 系统定义缓动与自定义贝塞尔；离散轨单独求值。 | [Keyframes](../Animuse/Core/Keyframes.swift) | [F08](MOHO-ACCEPTANCE.md#f08) |
| T09 | 噪声、往复、平滑、弹跳 | 已有 | 手聊 | 同轨任意有效旧时间范围回指循环、邻键实时平滑和可调可复现噪声，保留弹跳与旧缓动，均可手动或用 AI 编辑，重开和输出均验证。仅数值轨，非原厂插值格式无损互通。 | [Keyframes](../Animuse/Core/Keyframes.swift) | [F08](MOHO-ACCEPTANCE.md#f08) |
| T10 | 步进、持续曝光及错格 | 已有 | 手聊核引 | 原有曝光表保留。对话及面板支持独立图层、摄影机轨和不被约束的 FK 通道，步长为 1–2,147,483,647 个工程帧，并可设相位。无关动作引用继续生效；真正覆盖该通道的动作、复杂约束、声音及换画不强行改写。主机中已检查重开和 96 帧独立画面；Apple 端未验。 | [CurveStudio](../Animuse/Core/CurveStudio.swift) | [F07](MOHO-ACCEPTANCE.md#f07) |
| T11 | 通道静音、键着色、时间序列剪辑器 | 已有 | 手聊 | 通道及换画静音、恢复和11色键标保留；序列器支持移单层、整组、显隐切段、独立音视频定长定位以及按帧移动完整配对原声与明确的联动依赖。待用户发布混音；不强移骨架代理、只读链接和程序粒子。 | [LayerSequencer](../Animuse/Core/LayerSequencer.swift) | [F08](MOHO-ACCEPTANCE.md#f08) |
| T12 | 保存并再次套用动作 | 已有 | 手聊 | 保存、再次套用及重编辑动作可保留贝塞尔范围、标签、静音、四类轨道修饰器和种子时钟；写入前检查有损范围或关键帧冲突，支持撤销、包往返和实际姿态复验。 | [Scene](../Animuse/Core/Scene.swift) | [F09](MOHO-ACCEPTANCE.md#f09) |
| T13 | 可随源修改的动作引用 | 已有 | 手聊 | 保持可重复引用的可编辑动作源，可改源关键帧或轨道并观察多个实例实时更新；也可独立化一个实例保留时序和实际画面，保存重开后仍有效。不同骨架与独立动作包的映射另在 T14 核对。 | [TimelineEditing](../Animuse/Core/TimelineEditing.swift) | [F09](MOHO-ACCEPTANCE.md#f09) |
| T14 | 动作包导入导出、跨比例重定向 | 已有 | 手聊引 | 可导入导出 Animuse 动作包，显式配对同构异名关节、图层和换图子项并按骨长重定向；独立副本保持段首画稿，链接仍随源动作更新，四类修饰器和噪声相位可重开。非 Moho 原版动作文件或持续同步，也不自动重建异构骨架。 | [PortableAction](../Animuse/Core/PortableAction.swift) | [F09](MOHO-ACCEPTANCE.md#f09) |
| T15 | 循环动作 | 已有 | 手聊核 | 可编辑动作引用持续绑定源键，独立速度、相位、倒放、循环／往返／停在最后一帧；与剪辑时钟共用停格和截断，不复制源键。验证执行和真实画面。 | [ActionCycleEdit](../Animuse/Core/ActionCycleEdit.swift) | [F09](MOHO-ACCEPTANCE.md#f09) |
| T16 | 原生逐帧绘制与曝光表 | 已有 | 手引聊 | 跨工程选择、预演后可导入可编辑矢量画稿与曝光，复用、另存为独立稿、导入未曝光画稿和按项目帧时钟重放。是本地 Animuse 库，不代称所有任意通道或原厂项目格式。 | [CelExposure](../Animuse/Core/CelExposure.swift) | [F07](MOHO-ACCEPTANCE.md#f07) |
| T17 | 洋葱皮按帧取样 | 已有 | 手聊 | 前后洋葱皮可按帧取样，范围外不读；对话可从同一本机设置面板审阅取帧配置。 | [TraceGuides](../Animuse/Core/TraceGuides.swift) | [F07](MOHO-ACCEPTANCE.md#f07) |
| T18 | 邻近关键帧磁吸† | 已有 | 手聊 | 可吸附实际邻近关键帧，含选中对象、场景焦点和骨架切换；对话通过本机编辑器配置，不改工程动画键。 | [TraceGuides](../Animuse/Core/TraceGuides.swift) | [F07](MOHO-ACCEPTANCE.md#f07) |
| T19 | 前后参考独立移位描摹† | 已有 | 手聊 | 对前后描摹参考分别平移、旋转、缩放和恢复；对话经本机工作区预览，源矢量不被移动。 | [TraceGuideSheet](../Animuse/UI/TraceGuideSheet.swift) | [F07](MOHO-ACCEPTANCE.md#f07) |
| T20 | 参考色彩和透明度† | 已有 | 手聊核 | 过去和未来参考帧可独立配色、改不透明度、保存和复位；只影响编辑器，不进成片。宿主验证着色参数和导出不变，Apple 原生预览仍待实机。 | [TraceTintEdit](../Animuse/Core/TraceTintEdit.swift) | [F07](MOHO-ACCEPTANCE.md#f07) |
| T21 | 时间轴帧率和分数帧率† | 已有 | 手聊 | 设置 [1–120 的整数帧率](HIGH-RATE-TIMELINE.md)，也可选 24000/1001、30000/1001、60000/1001。画面、片段 PTS、音频采样和快门用精确分数；29.97／59.94 显示丢帧时间码，不删除图片。旧工程和未适配交换路径有防静默降级检查。 | [FrameClock](../Animuse/Core/Project.swift) | [F08](MOHO-ACCEPTANCE.md#f08) |
| T22 | 片长和长片组织 | 已有 | 手聊镜 | 有可编辑母时间轴：最多 60 分钟，支持原工程和自包含外部镜头的入出点、重排、分镜分场、拆镜、复制及 J/L 跨镜混音。实测合片与精确采样；原生导出仍另验，外部源有容量上限。 | [FilmMaster](../Animuse/Core/Project.swift) | [F08](MOHO-ACCEPTANCE.md#f08) |


## 5. 摄影机、空间与舞台

参考 [§7.01 相机工具](https://manual.lostmarble.com/app/page/1Xd70Bmhf8aIkOuBmvv_-_JY4xA5Oz2FDJ1jN7iHubjI?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)。这里严格区分摄影机在三维空间移动、画面缩放、平行图层投影和编辑器自身的观察手势。

| ID | 制作行为 | 状态 | 入口 | 实现与边界 | 证据 | 验收 |
| --- | --- | --- | --- | --- | --- | --- |
| C01 | 水平、垂直移动和缩放 | 已有 | 手聊镜 | 二维中心与变焦可打键、调曲线，不等价焦距和摄影机 Z 轴分离。 | [TimelineEditing](../Animuse/Core/TimelineEditing.swift) | [F10](MOHO-ACCEPTANCE.md#f10) |
| C02 | 摄影机滚转、俯仰、偏航与环绕 | 局部 | 手聊 | 共用 7 条工程相机动画通道为真实三维网格按帧投影，保留网格深度视差，原生与 AI 可更新项目镜头取样。是可编辑三维源、需要重新取样的网格画面，并非任意实时全三维合成或真机验收。 Stage 23 · 一次设置水平和垂直环绕、滚转、视角及移焦。普通画布的网格快照仍须重新采样；立体输出及环绕监看按当前各眼重投影同轨网格。 | [Stage 23](../Animuse/AI/StudioBatchEdit.swift) | [F10](MOHO-ACCEPTANCE.md#f10) |
| C03 | 图层的前后距离与继承 | 已有 | 手聊 | 多平面以 10 米为基准，距离限制 2–100 米，子层可继承，非真三维几何。 | [Multiplane](../Animuse/Core/Multiplane.swift) | [F10](MOHO-ACCEPTANCE.md#f10) |
| C04 | 平移时的分层视差 | 已有 | 手聊 | 保留旧式分层视差；新增可选透视投影和分层顺序。纯平面工作流已验证，不扩展到自由 3D 模型。 | [Multiplane](../Animuse/Core/Multiplane.swift) | [F10](MOHO-ACCEPTANCE.md#f10) |
| C05 | 按深度排列和同深度次序 | 已有 | 聊核 | 依深度排序；在相同深度的本机同级可用 AI 深度和层序命令调整，外部引用和其他平面不强行交换。 新增独立的 [按相机到图层原点真实距离](C05-TRUE-DISTANCE.md) 模式，保留旧 Z 模式；主机 SVG／HTML 实际逐帧核对。不是逐像素遮挡深度缓冲。 | [Multiplane](../Animuse/Core/Multiplane.swift) | [F10](MOHO-ACCEPTANCE.md#f10) |
| C06 | 焦点转移、景深 | 局部 | 手聊核 | 加入物理光圈驱动的同网格轨焦点转移。每条孔径射线独立处理遮挡，支持前后对象变锐和变虚；可由原生与 AI 重新取样。立体输出对各眼分别按网格光圈光线重算遮挡，仍限同轨；普通画布取有限帧快照。 Stage 23 · 在相机路径之间逐帧按屈光度插值焦平面。不自动启用物理光圈，立体联合景深需实机比对。 | [Stage 23](../Animuse/AI/StudioBatchEdit.swift) | [F10](MOHO-ACCEPTANCE.md#f10) |
| C07 | 二维图层转成立体几何、挤出、物体导入 | 局部 | 手引聊 | 局部三维舞台增加按面角导入、变形后贴图和回写 OBJ UV，还有按深度计算的半透明混合；独立像素与 Blender OBJ 读回已测。不是通用材质文件导入、原生实时 3D 或无损交换。 Stage 23 · 导出逐帧变形后的全场景几何与材质。未增加通用实体建模或任意曲面导入。 | [Stage 23](../Animuse/Core/MeshStageSpace.swift) | [F10](MOHO-ACCEPTANCE.md#f10) |
| C08 | 镜头跟随、摇晃与剪辑预设 | 已有 | 手聊镜 | 新增真正考虑各主体深度和已投影边界的分层跟拍，可按镜头时段用安全构图和手持、平稳等机感，保留原机位键。范围限可求边界的原生图层、骨架与指定相机模式，不含任意视频人物检测。 | [SubjectCameraEdit](../Animuse/Core/SubjectCameraEdit.swift) | [F10](MOHO-ACCEPTANCE.md#f10) |
| C09 | 跨镜共享布景与照明 | 已有 | 手聊镜 | 在已授权工程引用内保存背景与灯光的来源和目标映射，刷新同步源画稿与支持的径向灯光帧，保留本地覆盖、每镜时差、曝光、变换和摄像机。支持恢复、脱离和另存重开；不是物理 3D 灯光或未经授权的跨机实时同步。 | [LinkedScenes](../Animuse/Core/LinkedScenes.swift) | [F11](MOHO-ACCEPTANCE.md#f11) |
| C10 | 多视图、立体左右眼与轨道视窗 | 局部 | 手聊核 | 左右眼分别投影、可调眼距和会聚距离、四画面预览与检查轨道相机。无完整任意三维场景操作，iPad 视窗未验。 Stage 23 · 预览增加逐行、逐列和棋盘交错的合成视图。交错设备需要原生分辨率和眼序校准，缩放预览仅供检查。工程镜头网格不再当作单目平面位移；双眼、主镜头和自由环绕分别重投影。未实现任意跨轨三维遮挡。 | [双眼网格取样](../Animuse/Core/StereoMeshFrame.swift) | [F10](MOHO-ACCEPTANCE.md#f10) |
| C11 | 画布手势、观察与回正 | 待验 | 手聊 | AI 可读并调整取景、定位与回正；设备手势、物理指针和触控笔仍待实测。此类操作不更改作品摄像机。 | [AppModel+EditorDesk](../Animuse/App/AppModel+EditorDesk.swift) | [F10](MOHO-ACCEPTANCE.md#f10) |
| C12 | 真实快门运动模糊、全片胶片颗粒 | 局部 | 手聊核 | 实际时间采样的快门模糊与可复现的颗粒；有机位运动和切点的真实主机像素。不是所有图层曝光和电影胶片选项，真机 Metal 未验。 Stage 23 · 三角与正弦快门透过率的逆分布时间采样，保留原均匀快门。Stage 25 · 增加双向逐行曝光和可独立固定的本地图层动画；父级、骨架和机位仍按快门求值。不含逐点曝光或完整胶片响应。 | [Stage 25](../Animuse/Core/FilmExposureRenderer.swift) | [F10](MOHO-ACCEPTANCE.md#f10) |

## 6. 声音、表演采集和实时控制

参考附录 A 的音频、视频和 [14.5 的输入与录制](https://moho.lostmarble.com/blogs/news/moho-14-5-showtime-design-rig-and-animate-characters-live-all-the-power-of-moho-now-live)。

| ID | 制作行为 | 状态 | 入口 | 实现与边界 | 证据 | 验收 |
| --- | --- | --- | --- | --- | --- | --- |
| S01 | 导入声音、录音、波形同步回放 | 待验 | 手聊 | AI 审阅后把当前声轨纳入可编辑混音；可用声音导入与录音界面。AI 不自动打开麦克风；真机权限、中断和播放未验证。 | [StudioSound](../Animuse/AI/StudioSound.swift) | [F12](MOHO-ACCEPTANCE.md#f12) |
| S02 | 音量口型 | 已有 | 手聊 | 基于真实 PCM 振幅生成离散嘴型。波形与口型时间轴支持按范围重采及修订；手动和 AI 走同一受验证入口。 | [MouthTrack](../Animuse/Core/MouthTrack.swift) | [F12](MOHO-ACCEPTANCE.md#f12) |
| S03 | 按照发音配口型 | 待验 | 手聊 | 手动、AI 可按音素提示修补指定范围并保留原有嘴型；自动语音识别仍依设备，不等于整段精确强制对齐或专用语音模型。 | [PhonemeLipSync](../Animuse/Audio/PhonemeLipSync.swift) | [F12](MOHO-ACCEPTANCE.md#f12) |
| S04 | 多条独立声轨、片段混音与自动化 | 已有 | 手聊 | 多轨剪辑与编辑保留，新增具名立体声子总线、片段改路、总线增益与声像自动化、静音和独奏；包中保留混音设置与既有母带，变更后须明确发布。限原生混音台，不包含第三方宿主插件。 | [AudioMixEngine](../Animuse/Audio/AudioMixEngine.swift) | [F12](MOHO-ACCEPTANCE.md#f12) |
| S05 | 本机生成配乐、环境声、对白避让 | 已有 | 手镜聊 | 本机程序化立体声配乐和环境声变为可重新编辑的片段，支持声像和对对白的音量避让；无外部声音资产或付费调用。 | [StudioSound](../Animuse/AI/StudioSound.swift) | [F12](MOHO-ACCEPTANCE.md#f12) |
| S06 | 系统朗读与小米 MiMo TTS | 待验 | 手镜聊 | AI 审阅后只保存待录配音及所选提供方，系统或 MiMo 合成仍由用户逐条触发；真实声音、账户和网络未验证。 | [StudioSound](../Animuse/AI/StudioSound.swift) | [F12](MOHO-ACCEPTANCE.md#f12) |
| S07 | 麦克风实时驱动任意智能骨骼† | 待验 | 手聊 | AI 可配置麦克风电平到现有骨骼/控制器的区间、灵敏度与平滑，不会开启设备或录音。物理麦克风和延时须实测。 | [StudioSound](../Animuse/AI/StudioSound.swift) | [F13](MOHO-ACCEPTANCE.md#f13) |
| S08 | 实时头部、眼口捕捉† | 待验 | 手聊 | 接入 ARKit 面部信号，选定驱动后可预览并录入动作；编辑映射可用本地合成信号验证，真机相机、遮挡和硬件支持尚未实测。 | [FacePerformance](../Animuse/Core/FacePerformance.swift) | [F13](MOHO-ACCEPTANCE.md#f13) |
| S09 | 游戏手柄按钮和摇杆映射动作† | 待验 | 手聊 | 可审阅设置伸缩范围、死区、平滑、摇杆轴或扳机到骨骼，以及已支持按钮到动作；真手柄重连、延迟和完整映射尚未验证。 | [StudioSound](../Animuse/AI/StudioSound.swift) | [F13](MOHO-ACCEPTANCE.md#f13) |
| S10 | 实时多角色录制、分层回放和虚拟摄像头† | 局部 | 手引聊 | 同一时钟录取至多 4 路输入，按角色写可编辑动作，单角重录、独奏及不携带原始传感数据的运动包回放；真实硬件待验，不支持系统虚拟摄像头。 Stage 23 · 按实例序号调节多角色表演或其他动作的混合强度。作用于已有动作，未实现系统虚拟摄像头，实时输入需设备测试。 | [Stage 23](../Animuse/AI/StudioBatchEdit.swift) | [F13](MOHO-ACCEPTANCE.md#f13) |

## 7. 文件交接、渲染和批量处理

对照附录 A 的工程、输出、渲染优化项和 [14.5 的输出变化](https://moho.lostmarble.com/blogs/news/moho-14-5-showtime-design-rig-and-animate-characters-live-all-the-power-of-moho-now-live)。不同导出器能力不互相继承。

| ID | 制作行为 | 状态 | 入口 | 实现与边界 | 证据 | 验收 |
| --- | --- | --- | --- | --- | --- | --- |
| O01 | MP4/H.264 与可选原声† | 待验 | 手聊镜 | 实现走 iOS 编码和音视频封装。参考 HTML 转码视频不能替代 iPhone 原生导出验收。 | [Exporter](../Animuse/Export/Exporter.swift) | [F14](MOHO-ACCEPTANCE.md#f14) |
| O02 | 带透明通道的 MOV | 待验 | 手聊 | 可从编辑器或 AI 指令请求 ProRes 4444 透明 MOV；硬件、编码和本机读回仍需验证，目前不含短片混音。 | [Exporter](../Animuse/Export/Exporter.swift) | [F14](MOHO-ACCEPTANCE.md#f14) |
| O03 | 透明 PNG 逐帧序列 | 待验 | 手聊 | 编辑器与 AI 序列交接可请求透明 PNG 逐帧打 ZIP；导出需确认，Apple Alpha 及顺序仍待验证。 | [Exporter](../Animuse/Export/Exporter.swift) | [F14](MOHO-ACCEPTANCE.md#f14) |
| O04 | GIF、APNG、动画 WebP | 已有 | 手聊 | GIF、APNG 和无损动画 WebP 共用有明确确认的逐帧导出链路。WebP 用内置实现不依赖设备 ImageIO 编码；独立解码检验帧序、透明、像素和分数帧时间。真实 Apple GPU 和分享仍未验。 | [AnimEncoders](../Animuse/Core/AnimEncoders.swift) | [F14](MOHO-ACCEPTANCE.md#f14) |
| O05 | 分层 PSD 输出 | 已有 | 手聊引 | 现有当前帧分层 PSD 保留；按源工程帧率选择帧区间或全片，输出含稳定 ID、Unicode 名称、组和 Alpha 的 8/16 位栅格 PSD ZIP。AI 先预检，确认后写。非原厂调整层、矢量无损往返或 Photoshop 环境运行。 | [PSDSequence](../Animuse/Export/PSDSequence.swift) | [F14](MOHO-ACCEPTANCE.md#f14) |
| O06 | 单文件网页动画 | 已有 | 手聊引 | 以独立 HTML 保存矢量画面、字幕与当前发布声轨；可选按整数或 1001 分数工程时钟逐帧保存，在可核对的对话预演后输出。单文件逐帧至多 3600 帧并有复杂度限制，旧轻量采样仍可选，非所有 Metal 成片效果。 | [HTMExport](../Animuse/Core/HTMExport.swift) | [F11](MOHO-ACCEPTANCE.md#f11) |
| O07 | 独立 SVG、SVG 序列、变宽笔触导出† | 局部 | 手聊 | 透视 SVG 保留可编辑连续和突变线性、偏心径向渐变及透明度蒙版。色标可动画，原生与 AI 可审阅导出。近裁相交、近奇异映射、预算超限、部分素材与效果仍不支持。 Stage 23 · 桌面批渲染清单可为各段附加 SVG 序列。沿用原 SVG 导出支持子集，透视近裁和效果需预检。 | [Stage 23](../Animuse/Export/MovieBatchPlan.swift) | [F14](MOHO-ACCEPTANCE.md#f14) |
| O08 | JPEG/BMP/TGA/TIFF 和逐帧变体 | 已有 | 手聊引 | 现有 JPEG/BMP/TGA/TIFF 单帧与序列保留；新选项包含 JPEG 质量、32 位透明 BMP V4、TGA RLE 与 TIFF 8/16 位 PackBits 或无压缩。AI 预检与确认、独立色彩和帧区间已验；16 位不是 HDR 原生渲染。 | [FrameDelivery](../Animuse/Export/FrameDelivery.swift) | [F14](MOHO-ACCEPTANCE.md#f14) |
| O09 | EXR 读写、浮点与色彩空间选择† | 局部 | 手引聊 | 独立 OpenEXR 核验 HALF/FLOAT、五种色彩空间及六种压缩，包括 PIZ、PXR24、B44。可选线性浮点底片保留 HDR 数值，前景仍为 BGRA8；不含全 HDR 编辑、分层、多部分或瓦片。 Stage 23 · 对话指定 EXR 首尾帧、色域、精度和压缩，支持按图层组合。底片之外仍受现有前景精度限制，需独立 OpenEXR 回读。 | [Stage 23](../Animuse/AI/StudioSequence.swift) | [F14](MOHO-ACCEPTANCE.md#f14) |
| O10 | PNG 色彩配置、跨设备管理† | 局部 | 手聊 | PNG 支持 8／16 位，直通 Alpha、sRGB／Display P3 ICC 或无配置；独立解码和色彩配置通过。仍不等同于原生宽色域编辑或所有设备一致。 Stage 23 · 对话指定 PNG 帧范围，保持 16 位和 P3 配置并核对图片数。未新增原生宽色域绘制或屏幕校准。 | [Stage 23](../Animuse/App/AppModel+StudioHandoff.swift) | [F14](MOHO-ACCEPTANCE.md#f14) |
| O11 | 立体、广播制式和分通道渲染 | 局部 | 手聊核 | 独立眼、并排／上下与红青，TIFF 和 Photo-JPEG MOV，RGB/Alpha 拆分，PAL／NTSC 逐行与 TIFF 隔行制式。MOV 默认静音，可选逐帧封装已应用的 48 kHz PCM16 双声道混音。另有 PAL/NTSC 分段独立读回；无电视交付认证。 Stage 23 · 加入逐行、逐列和棋盘交错双眼交付，电脑清单可另附 TIFF16。未完成电视制式认证，交错按双眼采样，不替代广播场序。 | [Stage 23](../Animuse/Export/StereoDelivery.swift) | [F14](MOHO-ACCEPTANCE.md#f14) |
| O12 | OBJ、glTF、FBX 与引擎资产 | 局部 | 手引聊 | 保留 GLB 和带面角 UV 的 OBJ，以及限定 48 帧的 OBJ 动画 ZIP。新增二进制 FBX 7.4，含骨架、蒙皮权重、嵌入贴图和动画，可从对话确认导出。Blender 独立读取 7 个样本；Unity 等目标及 iOS 端待验，非控制器、相机、声音、完整遮罩或 Moho 无损交接。 [GLB 多动作](GLB-EXPORT.md)可保留主时间轴与独立命名的原生动作，Blender 和 Khronos 工具已读回。此模式不等于完整变形目标、Moho 脚本和控制器互通，也不扩展 FBX 为多动作。 | [FBX](../Animuse/Export/FBXExport.swift) | [F15](MOHO-ACCEPTANCE.md#f15) |
| O13 | 批量视频、队列状态与重试† | 待验 | 手聊核 | 既有批量主机队列增加段内恢复：完整段按内容核验，损坏仅重渲必要段，保存状态和顺序；真实 H.264/AAC 已测。Apple AVFoundation 中断与压力验收仍待执行。 | [BatchRenderQueue](../Animuse/Export/BatchRenderQueue.swift) | [F15](MOHO-ACCEPTANCE.md#f15) |
| O14 | 按顺序合成多段视频 | 待验 | 手聊核 | 原有批量合片和非破坏母时间轴支持整帧裁切和 48 kHz 跨切点声音。主机已解码验证影片与 PCM，原生 AVFoundation 合成仍须实际运行。 | [NativeFilmMaster](../Animuse/Export/NativeFilmMaster.swift) | [F15](MOHO-ACCEPTANCE.md#f15) |
| O15 | 批量图像、独立进程、命令行渲染 | 局部 | 手核聊 | 同一独立进程把帧段、声音、合成配置和尺寸写入有声／静音 H.264 或图像任务；已对三种分数时钟独立解码，支持不落盘预检和取消清理。已有清单交接；对话工作台版可按本机工程名核对后真正启动 MP4 队列或重试、合片，无需再手动重建任务。不会擅自启动；主机渲染不含全部 iOS Metal 效果。 Stage 23 · 按帧段生成 MP4 任务清单，可附加逐段 SVG 或 TIFF16。最多 256 个任务，桌面端仍须预检和启动，不会在 iOS 启动外部进程。 | [对话执行](../Animuse/App/AppModel+StudioRun.swift) | [F15](MOHO-ACCEPTANCE.md#f15) |
| O16 | 渲染缓存与硬件加速 | 局部 | 核聊 | 通用动态图片工作集覆盖竖屏、嵌套切换及多帧率；AI 可检查本地纹理压力，不调整 GPU。已测的是主机容量代理指标，不是目标机显存或持续帧率。 Stage 23 · 缓存祖先可见性判断，检查采样间调入和移出数量及快门负载。仅统计驻留层集合，不是显存、帧率和耗电实测。 | [Stage 23](../Animuse/Render/RenderInputs.swift) | [F14](MOHO-ACCEPTANCE.md#f14) |
| O17 | 保存结果、系统分享和取消 | 待验 | 手聊 | 新增明确确认的保存、分享面板或取消当前单次导出；分享对象由用户选择，不自动发出。系统权限、原生导出取消和分享待真机验证。 | [AppModel+FileDesk](../Animuse/App/AppModel+FileDesk.swift) | [F14](MOHO-ACCEPTANCE.md#f14) |
| O18 | 画幅、背景和尺寸选项 | 已有 | 手聊 | 原生画布尺寸可精确输入 16–8192 像素边长，含 2K、4K Scope、UHD 等预设，可用纯色、渐变、透明背景；同一能力可通过 AI 修改。改画布不自动缩放原稿，画布尺寸不代签实际硬件编解码或广播认证。 | [ExportPanel](../Animuse/UI/ExportPanel.swift) | [F14](MOHO-ACCEPTANCE.md#f14) |


## 8. 工程、工作空间、资产库和扩展

对应附录 A 的内容、工程设置、视图、脚本、窗口和优化项。许可证、激活服务和不同操作系统的首选项不属于本次可替代的创作工具。

| ID | 制作行为 | 状态 | 入口 | 实现与边界 | 证据 | 验收 |
| --- | --- | --- | --- | --- | --- | --- |
| W01 | 多工程、自动保存、复制及冲突保护 | 已有 | 手聊 | 审阅后复制当前工程快照和本地音源，独立文档、保留原编辑器及撤销记录；防止原工程或原音源被覆盖。真实 iPad 的并发窗口另验。 | [FileDeskStorage](../Animuse/IO/FileDeskStorage.swift) | [F16](MOHO-ACCEPTANCE.md#f16) |
| W02 | 撤销、重做、快照合并† | 已有 | 手聊 | 工程历史可撤销、重做和连续触摸合并；现有 AI 会调用同一工程历史接口，不能撤回已发出的外部 API 请求。 | [Editing](../Animuse/Core/Editing.swift) | [F16](MOHO-ACCEPTANCE.md#f16) |
| W03 | iPad 多窗口 | 待验 | 手聊 | 可审阅后保存独立工程副本，请求系统在 iPad 打开新窗口；不是同一文档实时协同。真实 iPad 多窗口生命周期待验。 | [AppModel+FileDesk](../Animuse/App/AppModel+FileDesk.swift) | [F16](MOHO-ACCEPTANCE.md#f16) |
| W04 | iCloud 导入、上传及同步 | 待验 | 手聊 | 可审阅后向当前账号的 iCloud Drive 另存工程包，或从用户所选包恢复独立工程；不自动同步或读账户以外的资料。真实 iCloud 签名、上传和权限待验。 | [AppModel+FileDesk](../Animuse/App/AppModel+FileDesk.swift) | [F16](MOHO-ACCEPTANCE.md#f16) |
| W05 | 打包工程及音轨 | 已有 | 手聊 | 可审阅后打包含实际声轨的工程，或从用户选择的完整包恢复；不会自动传送、覆盖原工程或带出外链原件。 | [FileDeskStorage](../Animuse/IO/FileDeskStorage.swift) | [F16](MOHO-ACCEPTANCE.md#f16) |
| W06 | 原生 .moho 项目双向无损交接 | 局部 | 手引聊 | 主时间轴按实际帧率支持 600 秒内覆盖的画格，受采样与文件预算限制。同源 .moho 中经明确绑定的控制点、对应切线与柔性骨骼子集可编辑、重开并保留原件其余数据；AI 可直接预审这些改动。只验证限定原件结构及主机读回，仍欠原厂所有通道与桌面互开。 Stage 23 · 同源副本逐字段回写纯色或透明画布并解码比对，保留未知同级字段。只支持原件已有整数 RGBA 字段，不含渐变或完整无损双向互开。支持原层级内兄弟重排、安全延长帧范围，并在保留源帧率的前提下支持 23.976、29.97、59.94 的精确帧时基；未编辑的源数据不重写。支持经复核按帧编辑既有矢量锚点和控制柄，保持拓扑和未知数据；不接收任意增删层级、改帧率或丢失外部依赖。 | [Stage 23](../Animuse/IO/MohoOverlay.swift) | [F16](MOHO-ACCEPTANCE.md#f16) |
| W07 | 素材模板及角色向导 | 局部 | 手聊镜 | 不内置素材模板、角色原型、服装目录或固定场景：角色向导改为「从图片导入并自动绑骨」或「让 AI 按身体部件画原创分层角色并自动搭骨架」，道具为程序几何图元，场景由原创布景或导入素材提供。不含团队素材库、任意美术风格或骨架目录服务。 | [图层角色入口](../Animuse/UI/LayersPanel.swift) | [F11](MOHO-ACCEPTANCE.md#f11) |
| W08 | 多人库、权限、在线协作和审片版本 | 局部 | 手聊核 | 本机审片服务有隔离项目、角色权限、不可变版本、定帧批注、审批、恢复与回执导入。新增分数帧率回执，旧整数版本保留。AI 只写本机标注；不含生产公网和完整协同。 Stage 23 · 在选定帧段按间隔建立最多 64 个本地审片标记。沿用本机审片权限，不代表云端多人同步和审批。 | [Stage 23](../Animuse/Core/ReviewDraftNote.swift) | [F16](MOHO-ACCEPTANCE.md#f16) |
| W09 | 可编辑快捷键、面板布局与工作区预设 | 已有 | 手聊 | 37 条可自定义键盘命令，支持内置／自建工作区保存、预览和召回，面板可显隐、排序、适配位置。AI 工作区修改走本机审阅；不含任意浮动多屏，iOS 物理键尚未实测。 | [EditorDesk](../Animuse/Core/EditorDesk.swift) | [F16](MOHO-ACCEPTANCE.md#f16) |
| W10 | 用户脚本、工具扩展及自动化 | 局部 | 手聊 | 内置真实 Lua 5.4 解释器，可审查后修改轨道、关键帧和标记。AI 可引导打开本机受控模板；不运行任意模型代码或 Moho 的扩展 API。 Stage 23 · 保存、复用和预审 1–8 步本机工程编辑流程，支持 24 个预设。仅注册编辑命令，文件、录制、脚本、导出需单独操作，不兼容任意 Moho 插件。 | [Stage 23](../Animuse/AI/StudioWorkflow.swift) | [F17](MOHO-ACCEPTANCE.md#f17) |
| W11 | 摄像头/游戏控制器等硬件路由† | 待验 | 手聊 | 修复多人录制的双手柄身份因乱序或断连被重排，模拟设备和状态机已回归，保留旧录制。物理摄像头、麦克风、手柄和多设备流仍需验。 | [LiveCastMonitor](../Animuse/App/LiveCastMonitor.swift) | [F13](MOHO-ACCEPTANCE.md#f13) |
| W12 | 复杂角色、多引用、大文件的性能† | 待验 | 核聊 | AI 可读一个有界的本地工程负载报告。主机压力样本验证层和纹理使用计划，未测真实设备的帧时间、峰值内存、温升与长片稳定性。 | [RenderInputs](../Animuse/Render/RenderInputs.swift) | [F16](MOHO-ACCEPTANCE.md#f16) |

## 9. Animuse 自有的 AI 入口（单列，不抵扣 Moho 缺项）

不是所有工具都能从同一个文本框调用。分镜、聊天计划、离线关键词、设备模型和手动确认分别核对，参考[动作指令](STUDIO-AI.md)与[创作流程](../MOHO-PRO-BENCHMARK.md)。

| ID | 制作行为 | 状态 | 入口 | 实现与边界 | 证据 | 验收 |
| --- | --- | --- | --- | --- | --- | --- |
| A01 | 内置指令与画面操作 | 已有 | 聊 | 关键词和规则产生动作计划，不是实际大模型。 | [BuiltInPlanner](../Animuse/AI/BuiltInPlanner.swift) | [F17](MOHO-ACCEPTANCE.md#f17) |
| A02 | 云端规划 | 待验 | 聊镜 | 新增可选的两次请求流程，先选 ID 再填参数。第二次返回顺序不符会拒绝。 有模型请求、协议解包与校验；模拟响应不能证明线上模型的能力、稳定性或成本。 增加 Responses、Chat Completions 和 Messages 的结构化工具调用，命名工程和图层留在本机，收到工具请求后仍须审阅。模拟协议不等于线上模型已验。 | [CloudPlanner](../Animuse/AI/CloudPlanner.swift) | [F17](MOHO-ACCEPTANCE.md#f17) |
| A03 | 设备端系统模型 | 待验 | 聊镜 | 设备端生成适配可保留动作源的明确缓动及完整贝塞尔四值，拒绝截断或退回默认。主机验证共享编辑桥，不代表 Apple Foundation Models 在真实设备成功生成和调用。 | [FoundationModelsPlanner](../Animuse/AI/FoundationModelsPlanner.swift) | [F17](MOHO-ACCEPTANCE.md#f17) |
| A04 | 对话创建当前工程动作 | 已有 | 聊 | 解算目标、暂存并提交可执行计划；受限于实际接入的预设和参数。 | [PreparedPlan](../Animuse/AI/PreparedPlan.swift) | [F17](MOHO-ACCEPTANCE.md#f17) |
| A05 | 对话：发现和执行专业编辑命令 | 局部 | 聊 | 本轮增加工具目录、工程 JSON 预演、本机单项调用和按选择确认的编辑命令。打开面板后仍可能需要手动操作。 本机可按名称、ID和契约查找，通过分页和当前工程前置条件定位工具，唯一中文名可指定工具顺序。跨两种入口保留预演和撤销；未验真实模型或全部自然语言参数。 批渲染与跨工程引用可由明确的对话请求提出执行计划，用户确认后真执行；新增匿名本机数值读回和顺序执行的云端工具会话，确认前不写工程。不与未授权的本机文件、云配音或任意工程动作混跑。 | [StudioDirectory](../Animuse/AI/StudioDirectory.swift) | [F17](MOHO-ACCEPTANCE.md#f17) |
| A06 | 模板、分镜 JSON 与镜头编译 | 已有 | 聊镜引 | 对话导演可生成 6–60 秒、3–24 镜、最多 3 角色的可编辑分镜和动作，实时逐镜预览并另存工程、校验 MP4。角色与布景均由模型原创绘制，不内置模板角色或场景；已移除离线本机分镜路径，成片需要已配置的 API 模型。 | [对话导演](../Animuse/App/AppModel+FilmAgent.swift) | [F11](MOHO-ACCEPTANCE.md#f11) |
| A07 | 叠加表演和节奏 | 局部 | 镜 | 按镜头安排反应和峰值，不是自由多人物舞台调度。 | [DirectorStage](../Animuse/App/DirectorStage.swift) | [F11](MOHO-ACCEPTANCE.md#f11) |
| A08 | 审片与剪辑提示 | 局部 | 手聊镜 | 本机实际画面审片可检查透明、黑场、静帧、闪帧和画面跳变，并把真实候选合并为同帧可撤销的时间轴复核标记，既有切点和人工备注不变。仅授权后可将限量数值供模型分析，不传像素、不评判审美。 | [PictureQCNotes](../Animuse/AI/PictureQCNotes.swift) | [F11](MOHO-ACCEPTANCE.md#f11) |
| A09 | 模型重写任意工程、自动发布 | 缺项 | 无 | 有意保留边界：分镜不能自行选择文件、批准云配音、未经用户核对启动批量导出，或公开发布。 | [StudioToolScope](../Animuse/AI/StudioToolScope.swift) | [F17](MOHO-ACCEPTANCE.md#f17) |
| A10 | “创建并导出”原生链路 | 待验 | 手聊镜 | 对话或手动分镜可另存工程后启动原生 MP4，成片卡检查文件、视频画幅与音轨。未以 Apple 真机或模拟器跑完，不以主机替代。 主句可单独标注旁白或主角台词；明确指定小米 MiMo 时，先核对将外发的这句话和预计请求，再生成可编辑人声轨。多位角色可附带起始秒数，生成独立可编辑的本机语音和口型。真实 MiMo 未联调。 | [对话导出](../Animuse/App/AppModel+FilmAgent.swift) | [F14](MOHO-ACCEPTANCE.md#f14) |
| A11 | 只凭提示词生成任意角色及电影级视频 | 缺项 | 无 | 合成目标是编辑器已有或导入的资产和时间轴，不是无限的图像/视频模型或成片质量保证。 | [AppModel+FilmAgent](../Animuse/App/AppModel+FilmAgent.swift) | [F11](MOHO-ACCEPTANCE.md#f11) |



### 对话编辑审核

[StudioReview](../Animuse/AI/StudioReview.swift) 先在工程副本计算受支持的计划、显示改动，工程版本未变时才以预演的原始时点一次提交并保留撤销入口。没有自动选择文件、上传数据、替用户批准云配音或发起无人值守批渲染。此处的模拟模型证明指令进入真实执行器，不是实际模型服务稳定性证明。
