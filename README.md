# Animuse — 说一句话就动起来的 AI 动画工作室（iOS）

[内置模板与预设清单](docs/BUILTIN-INVENTORY.zh.md) · [小说成片用法、Moho Pro 对照与验收缺口](docs/NOVEL-FILM-AUDIT.zh.md)

[角色表演、运镜与 Agent 调用](docs/STORY-PERFORMANCE.md) · [多场景试拍](docs/STORY-SEQUENCES.md) · [从剧情生成可编辑短片](docs/STORY-PRODUCTION.md) · [Moho 差距与 36 项验收任务](docs/MOHO-GAP-TRACKER.md)

## 小说成片与续做

在对话输入剧情后，打开「更多 → 成片」。可先编辑小说分镜、预演画面，或直接生成。预演后使用「继续成片」，会沿用本机保存的分镜、布景、原画与道具。同一任务的后续短片可以选择「沿用本任务角色」。已有原画、布景、同设计道具和可用系统音色会按角色和素材身份匹配。

开放式小说分镜可由云端提出相邻事件合镜与逗号拆镜。写回已编辑的分镜或固定逐镜时长时沿用用户切点。成片工程可在「审阅与修正镜头」查看原文片段，并对符合条件的单镜修正构图或减弱点头动作。导出默认提供 MP4，合片和其他格式放在「专业导出与合片」。

续做存档只用于本次全原创制作，按当前工程与任务保存在本机。中断后可恢复已生成资产及校验通过的小米干声，剩余付费请求仍需确认。需要对话和真实设备验收的用例已登记在 Apple 验收清单。

「长篇自动分集」先在本机按章节和剧情断点预排，确认后才逐集请求模型。每集保存独立工程、工程包和视频。中断时可继续当前集，已安装工程只差视频的情况下会重试导出。完成后按工程包容量自动生成一卷或多卷母时间轴。可在同一任务打开已交付各集。

「审阅与修正镜头」支持输入本镜的新动作。Agent 从现有骨骼、IK 手柄和图层变换轨出方案，预览前后取样，由用户应用。镜头边界、其他轨道和原有混音受保护。依赖受保护的控制器、缺少相应绑定的动作会提示调整。

Moho 原件回写会保留压缩包内的合规资源和原生字段。有编辑时只替换工程 JSON，并移除旧缩略图。动画在 Animuse 中仍按已支持的原生图层和轨道解读。

## 原生能力与 AI 调用扩展

补强 Moho 原件保护、矢量笔刷、智能骨、电影快门，以及对话中的工具调用与配音审阅。保留画布＋对话的工作区。真实模型、Moho 桌面互通及 Apple 验收的边界分别记录。

[本轮用法与验证范围](docs/NATIVE-AI-PARITY-ROUND25.md) · [Moho 对照](docs/MOHO-PARITY.md)

## 对话工作台 · 源码候选

打开工程就能在画布下方发送素材和指令。试发「做一段 6 秒的原创动画短片：雨夜里旅人走进车站」；对话看步骤，画布看制作中的镜头，成片完成后在对话播放。原生图层、骨骼、画笔和时间轴移到按需打开的工具区，不再切换到独立高级模式。

需要同时做几件事时，用「新建任务」打开独立会话，再从「任务会话」回到旧任务。每个任务保留自己的对话；任务切换不会恢复到以前的画布。模型请求以使用说明开头，再接任务约束和允许引用的上下文。

[操作与验收](docs/CONVERSATION-WORKSPACE.md) · [Moho Pro 对照与未完成项](docs/MOHO-PARITY.md)

## 2.3.0 · 动画导演（保留的分镜工具）

在「更多 → 专业编辑」里打开「手动选角与机位」：用文字描述剧情，云端模型规划原创分镜和分层矢量角色，编辑动作与机位，按镜头配乐，预演后创建工程并导出 MP4。应用不内置任何角色、场景或固定故事。

[操作说明、能力边界与验收步骤](docs/ANIMATION-DIRECTOR.md) · [原生测试](NativeTests/ProductionAgentTests.swift)

## Stage 23 制作流程与 AI 调用

本轮扩展原有 38 个局部制作项目，新增 19 个可预演编辑命令。导入 [五层示例工程](Examples/Stage23/Production.animuse-pack)，在「AI 工具」中选择「制作流程与本机预设」。输入 `检查制作流程 R06` 查看用法。

[试用与验收说明](docs/STAGE23.md) · [逐项清单](docs/STAGE23-38.csv) · [调用样例](Examples/Stage23/Commands.json) · [工具 ID](docs/STAGE23-IDS.json) · [源码检查结果](docs/STAGE23-CHECKS.txt) · [完整测试入口](Stage23Tests/run.sh)

本版待 Apple 原生编译和设备验证，保留既有状态标记。以下阶段记录用于追溯。

## Stage 22 制作工具与 AI 调用

在聊天或高级 AI 面板打开「AI 工具」。可先发 `新建色板 夜景 #102030 #FBA842`，确认预演，再发 `检查色板`。工程名称、图层名和编号以当前项目为准。云端两步选工具需显式输入 `智能编排：`。

[功能与验证报告](docs/STAGE22.md) · [154 项功能核对](docs/MOHO-PARITY.md) · [工具 ID](docs/STAGE22-IDS.json) · [本机与模拟器验收](Stage22Tests/run.sh)

此版本是源码候选。新增能力尚未完成 Swift 编译、iOS 运行和真实模型验证。使用 XcodeGen 生成工程，目标为 iOS 17 及以上。

把 Moho / Spine 那套「矢量图层 + 骨骼绑定 + 关键帧时间轴」做成 iPhone / iPad 上的触屏 App，再加一层 AI：
**用一句话描述动作，直接生成可编辑的关键帧**。全部代码是 Swift + Metal + SwiftUI，无第三方依赖。

> Animuse = **anim**ate + **Muse**（缪斯，艺术的灵感女神）：AI 是缪斯，你的一句话成为每一帧。思路借鉴 Moho / Spine 的骨骼绑定工作流，与 Lost Marble 无关，不包含其代码。

> *An AI muse for every frame.*


**生产组合更新：** [嵌套引用、组级合成与长片恢复的对标范围](docs/MOHO-PARITY.md) · [制作标注与吸附](docs/PRODUCTION-LABELS-AND-SNAP.md)。手动编辑和 AI 预演共用同一工程内核；不等于完成 Moho 无损交换、真实模型联调或 iPhone 原生压力验收。

**路径与合成更新：** 实时路径约束、动作循环和逐侧参考色，矢量与位图混合遮罩，以及有独立关键帧的二维三角变形网格。高级 AI 的工程操作与「AI 短片」分镜仍分开；[功能范围](docs/MOHO-PARITY.md)和[可重复的验收方法](docs/MOHO-ACCEPTANCE.md)分别列出未完成的兼容和真机验证。

**Pro 制作工具更新：** [当前 Moho 对标](docs/MOHO-PARITY.md) · [逐帧画格](CelExposureTests/README.md) · [工作台验收工程](Examples/ProWorkflow/README.md)。逐点动画、动作引用、图层组合、GLB 和本地多轨母带均有各自的实现范围；AI 审核先在工程副本求值再由用户确认。不是原生 .moho 工程互通，也不是已在 iPhone 上验收的 Moho 替代品。

**Parity 版：** [Moho Pro 功能清单](docs/MOHO-PARITY.md) · [验收方法](docs/MOHO-ACCEPTANCE.md) · [星台制作验收工程](Examples/Parity/README.md)。清单分别标注限制和真机验证状态，不以菜单数量宣称等价。

**Studio 更新：** [Moho Pro 对标、已补功能及真机验收范围](MOHO-PRO-BENCHMARK.md) · [新增 AI 工具](docs/STUDIO-AI.md)。

## 用法（v2.0：对话即操作）

首页以**画布 + 对话**为主。AI 可以调用已接入的动作和编辑工具；精修工具和工程设置按需打开。除了直接做新片，也可以对当前工程发出这些编辑命令：

```
让角色挥挥手，然后跳两下      ·  跳个舞                    ·  换成夜空背景
笑一下，再鞠个躬              ·  把 0 到 2 秒加快 2 倍      ·  角色往左移一点，放大一些
把角色改成红色                ·  时长改成 8 秒，一直循环     ·  修一下权重并左右镜像
给右前臂加个 IK 手柄          ·  把披风做成会撕裂的布料      ·  对这张图去背景
导出 GIF                      ·  导出视频                   ·  新建一个夜空舞台
```

- 输入框左边是**麦克风**：按住说话，说完自动发送。
- 上面一排是**建议**：点一下就试。
- **更多**：按需打开时间轴、图层、导出、工程或设置；对话仍留在画布旁。
- 三种大脑：**端侧**（iOS 26 系统模型，离线免费）/ **云端**（任意 OpenAI 兼容接口）/ **内置指令**（离线规则，开箱即用）。模型没听懂会自己换目标重试一次，再不行回落到内置指令。
- 「然后 / 接着 / 再」把新动作接在上一段后面；没有这些词就是修改当前这一段。

## 功能（v2.0）

| 模块 | 内容 |
|---|---|
| 渲染 | Metal 自写着色器：每个图层 = 带骨骼权重的贴图网格（≤4 骨/顶点）；矢量图形启动时栅格化成贴图（含渐变、阴影/发光/描边/模糊）；图像、文字、粒子同一管线；60 fps 实时预览；洋葱皮（前后各 2 帧，红/蓝着色）；渐变背景 |
| 图层 | 图像 / 矢量 / 文字 / 粒子 / 组 / Switch；**混合模式**（正片叠底/滤色/减淡/变暗/变亮）、**图层蒙版**、**一键去背景**；显示、排序、重命名、相册/PSD/视频抽帧导入、SVG 导入、道具库（14 种）、**素材管理**（替换/压缩/清理） |
| 骨骼 | 任意层级 FK、解析式双骨 IK（可翻肘/膝）、**IK 手柄**（拖手柄整条链实时跟随）、角度约束、平移/缩放轨道、自动权重 + **权重笔刷**（热力图）+ 平滑/镜像/归一化 + 一键自动绑骨、弹簧动力学（刚度/阻尼/风/地面碰撞，烘焙成关键帧）、**智能骨骼** |
| 绘制 | **手绘**（抽稀 + 平滑成贝塞尔，描边/填充/续画）、**点编辑**（拖锚点与手柄、插点、删点、开合路径）、LLM 画 SVG → **按 `<g>` 自动分层 + 自动搭骨架绑骨**、道具库、文字 |
| 时间轴 | 关键帧 + 12 种缓动 + **自定义贝塞尔曲线编辑器**（手柄 + 数值 + 多曲线并排）、**修饰器**（往复/弹跳/随机/平滑）、**多选关键帧**（拖动改时间 / 批量缓动 / 删除）、步进、循环、**标记**、音频波形条与同步播放 |
| 编辑 | **撤销 / 重做**（60 步，⌘Z）、**复制 / 粘贴 / 副本**（含骨骼链，ID 全部重映射）、**水平翻转**、**左右交换姿势** |
| 粒子 | 7 种环境粒子 + **散布画笔**（14 种精灵） |
| 导入 | 相册图片、**动画 SVG**（嵌套分组→图层层级、多段/径向渐变、`<use>` 复用、裁剪→蒙版、CSS 关键帧→轨道、步进显隐→Switch 层、按部件命名自动搭骨架）、**PSD 分层**、**图片序列逐帧**、SVG |
| 绑骨 | 自动权重 + 权重笔刷、SVG 分组自动搭骨架、**单张图自动绑骨**（透明通道 / Vision 前景实例分割；**多角色同图自动拆层分别绑骨**）、PSD 分层一键搭骨架、布料网格骨 |
| 物理 | 弹簧 + 风 + 地面 + **骨骼互碰**，烘焙成关键帧；**布料**：N×M 网格骨 + 列间耦合 + 自碰撞 + 撕裂（拉伸过度断链） |
| 口型 | 能量口型 + **音素级口型**（中/英/日/韩/西：拼音、字母组、假名→罗马字、音节拆字母） |
| 工程 | **多文档**工程库 + **iCloud 上传/下载** + **工程包 `.animuse-pack`（含音频）**；`.animuse` JSON |
| 导出 | MP4 · ProRes 4444 · GIF / APNG / WebP 动图 · 透明 PNG 序列 · PSD 分层 · **网页动画 .html**（单文件：SVG 画面 + 动作数据 + 运行时 + 声音，任何浏览器可开，可当文本改） |
| 角色 | 不内置成品角色：从图片导入后自动绑骨，或让 AI 按身体部件画原创分层矢量角色并自动搭骨架；支持手势手型（张开 / 握拳 / 指向 / 托住） |
| AI | 三种规划器：**端侧**（iOS 26 Foundation Models）/ **云端**（OpenAI 兼容，可从剪贴板读 Key）/ **内置**（零依赖中英文指令，开箱即用）。LLM 输出「预设 + 原始关键帧 + 场景操作」：动作预设（含表情、耸肩、踢腿、出拳、张望、打喷嚏、鞠躬…）、原创角色与布景绘制、内容生成、效果、镜头、物理、布料、智能骨骼、动作库、**AI 工具指令**（修权重 / 加 IK 手柄 / 变速 / 修饰器 / 混合模式 / 去背景）、**说话**（「让它说“你好”」→ 系统语音 + 口型）、**导入动画 SVG** |
| 动作库 | 保存整段关键帧为命名动作，随时应用 / 循环 |
| 口型 | 导入或录制音频 → 逐帧能量 → 嘴型开合关键帧 |

和 Moho 的逐项对照见 [docs/Moho对比与AI能力.md](docs/Moho对比与AI能力.md)。

### 新工具一句话

```
把身体上半部分绑到胸 · 头部角度限制 -30 到 30 · 尾巴加惯性，再加点风 · 在角色周围撒一些星星
对这张图单图自动绑骨 · 加个标记 冲刺 · 用 overshoot 曲线抬头
尾巴加惯性和碰撞 · 把披风做成会撕裂的布料 · 让 AI 画一个原创角色并绑骨
把角色图层改成红色 · 给角色加个发光效果 · 换个渐变背景
让它说「你好，我是小樱」 · 2 秒的时候大声喊「出发」 · 用左手指向前方，然后握拳 · 导入一个 SVG · 导出网页动画
下雪，加个标题「Hello」 · 加一层雾 · 镜头推近 2 秒
耸耸肩，踢一脚，然后鞠躬 · 开心地笑 · 把 0 到 2 秒加快 2 倍 · 修一下身体权重并左右镜像
给右前臂加个 IK 手柄 · 把云朵设成正片叠底 · 对这张图去背景 · 加个往复
```

### 一句话能做什么

```
挥挥手然后跳两下 · 左手打个招呼，然后摇摇头 · 一边走一边说话
夜空背景，星星闪烁，加个标题「Hello」，跳个舞
下雪，给角色加发光，推近镜头，再拍手
尾巴加惯性，镜头跟随 · 转头时闭眼 · 保存为动作 greet · 用动作 greet · 循环 3 遍
加一颗星星和对话气泡 · 把星星绑到头上 · 删掉云朵
```

## 云端编译（不需要 Mac）

1. 把这个目录推到一个 GitHub 仓库（`git init && git add . && git commit -m init && git push`）。
2. GitHub 仓库 → Settings → Actions → 允许 workflow；push 到 `main` 会自动跑 `.github/workflows/build.yml`：
   - job `build`：`macos-15` + 最新 Xcode，`xcodegen generate` → `xcodebuild archive`（不签名）→ 产物 **`Animuse-unsigned.ipa`**（Artifacts 里下载）。
   - job `signed`：默认关闭。想直接出可安装的签名 IPA，在仓库 Variables 里加 `SIGNED=true`，Secrets 里放 `BUILD_CERTIFICATE_BASE64`（p12 的 base64）、`P12_PASSWORD`、`KEYCHAIN_PASSWORD`（随便一串）、`BUILD_PROVISION_PROFILE_BASE64`、`TEAM_ID`、`PROFILE_NAME`。
3. Xcode Cloud 也行：新建一个 workflow 指向仓库，构建 `Animuse` scheme 即可（首次会自动跑 `xcodegen`？不会——Xcode Cloud 用的是 `.xcodeproj`，见下面「本机生成」）。

**不签名的 IPA 怎么装到手机**
- SideInstaller / SideStore：下载 IPA → 在 App 里选「签名并安装」，用你自己的 Apple ID 现签（7 天）。
- Minis 的 `ios-dev` 技能：`python3 <skill>/scripts/mk.py <project> --install` 可以直接签 + 装一个现成 IPA（见该技能文档）。
- 免费账号签出来的 App 7 天过期，重签即可；工程自动保存在 App 沙盒，重装前先用「保存副本到文件」备份。

## 本机编译（有 Mac）

```bash
brew install xcodegen
cd animuse && xcodegen generate
open Animuse.xcodeproj        # 选 Animuse target + 你的 Apple ID，Cmd+R
```

要求 Xcode 15+ / iOS 17+。端侧模型那一栏只在 **Xcode 26 + iOS 26 设备** 上出现（`#if canImport(FoundationModels)`），老系统自动回落到云端或内置。

## 用法

1. 打开即是空白工程；可点「导入示例 SVG」，或让 AI 画一个原创角色。
2. 画布上点一根骨骼选中，拖动 = 旋转；顶部工具条切 **IK**（拖末端，肘/膝按弯曲方向解算）或 **移动**；空白处拖 = 平移，双指 = 缩放，双击 = 复位视图。
3. 「AI」面板：选模型，输入「挥挥手然后跳两下」「一边走一边说话」「左手打个招呼，然后摇摇头」「跳个舞，最后眨眨眼」→ 生成。也可以点快速动作直接套预设。
4. 「时间轴」：拖标尺定位，点关键帧选中，改缓动、左右微移、删除。「属性」面板用滑块改值 = 在当前时间写关键帧。
5. 「图层」里导入图片或让 AI 画原创角色；「骨骼」里加子骨骼；在「属性」里把图层绑定到骨骼（最多 4 根，平滑/刚性）。
6. 「导出」：导入或录制音频生成口型，选格式导出，分享或存相册。

## 架构

```
Animuse/
  Core/        Geometry · Easing/CubicBezier · Track/Keyframe · Project/Layer/Bone/SmartBone/ActionClip/Marker 模型
               Pose(求值：骨骼、约束、智能骨骼、粒子) · MeshBuilder(网格+权重覆盖) · IK · PathTools(手绘/点编辑) · SVGParser(分组)
               AutoRigger · ClothRigger(布料网格+耦合+撕裂) · MaskAnalyzer(单图绑骨+连通域拆角色) · Visemes(中英日韩西口型)
               PSDParser/PSDWriter(16位/图层组/调整占位/智能对象标记) · ZipWriter/ZipReader · ProjectPack(含音频)
  Character/   MotionLibrary(22 动作 + 镜头 + 图层预设)
  AI/          PlanSpec/ActionSpec → ActionApplier · SceneActions(角色/文字/道具/粒子/效果/渐变/物理/智能骨骼/动作库/SVG/绑骨)
               ScenePlanner + BuiltInPlanner(中英文关键词) · CloudPlanner(OpenAI 兼容) · FoundationModelsPlanner(iOS 26)
  Render/      Shaders.metal(蒙皮顶点着色器) · Renderer(MTKView/离线渲染) · AssetCache(栅格化/贴图/网格) · MetalCanvas
  Audio/       LipSync(能量→口型等级) · AudioRecorder
  Export/      Exporter(AVAssetWriter / PNG 序列 / ZIP / 音视频合成 / 相册)
  App/         AppModel(状态、手势、播放、编辑、工程 IO)
  UI/          ContentView · CanvasOverlay · AIPanel · LayersPanel · BonesPanel · PropertiesPanel · TimelinePanel · ExportPanel
Tests/main.swift   纯 Swift 核心的命令行回归测试（Linux/macOS 都能跑）
```

核心层（Core / Character / AI）只依赖 Foundation，`swiftc` 可直接编译——`Tests/main.swift` 覆盖：仿射变换、轨道插值、测试人偶骨架朝向、权重归一、动作预设、口型层顺序、JSON 往返、内置规划器、目标解析、IK、ZIP 写出。

### AI 层怎么保证动作不飘

LLM 不直接摆姿势。它只选 **预设 + 参数**（目标、开始时间、时长、次数、强度、左右），预设里已经写好蓄力、过冲、回落和缓动；真要自定义再输出 `raw`（旋转/位移/缩放 + 保持 + 回弹）。所有目标名都走 `TargetResolver`：骨骼名、图层名、标签、中文别名（"左前臂"→`arm_l_fore`，"嘴"→mouth 层）都能命中，命中不到就在报告里标出来而不是静默忽略。

## 已知限制 / 下一步

- 边界：前景实例分割需 iOS 17+；布料是网格骨 + 耦合近似（撕裂=断链，不是有限元）；PSD 调整图层只保留占位、智能对象只取栅格像素；iCloud 需描述文件带 iCloud 权限（免费账号默认没有）。音素口型需系统语音识别可用。
- 端侧模型是 ~3B 级别，复杂编舞建议用云端。
- PNG 序列用 store 方式打 ZIP（PNG 本身已压缩，体积与 deflate 相当）。
- 平台：撤销/重做、复制粘贴副本、翻转、多选关键帧、IK 手柄、混合模式、蒙版、GIF/APNG/WebP、去背景、素材管理、文字排版、Pencil 压感、双指旋转、多窗口、后台栅格化、iCloud 自动同步、新手引导——全部已加；**iOS 层仍待云端首编**。
- 下一步候选：真机 profile、IK 多骨链、GIF 自适应调色板、动作库扩充。

## 专业制作工作台

- [新一轮编辑和输出工作流](docs/EDITOR-PARITY-UPDATE.md)
- [上一轮专业引擎与实际验收](docs/PROFESSIONAL-ENGINE.md)
- [上一轮可编辑功能与验证边界](docs/PRODUCTION-UPDATE.md)
- [Moho Pro 逐项对标](docs/MOHO-PARITY.md)
- [iPhone/iPad 原生验收](AppleAcceptance/README.md)
