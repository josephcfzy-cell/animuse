# Animuse Stage 22 功能核对与试用指南

2026 年 12 月 14 日 · 基于上传的 Stage 21 iOS 源码 · 对照 Moho Pro 14.5.1

本轮新增了工程色板、点群弯曲、节点扰动、多点跟踪，以及可搜索、可组合的 AI 工具目录。**尚未完成 Moho Pro 全部功能对齐，也没有验证 AI 能操作每个界面控件。** 当前交付为 Swift 源码候选，需在 Apple 环境完成编译和运行验收。

## 先试一个能撤销的编辑

源码包内附有 `Examples/Stage22/FourPoints.animuse-pack`。在工程库导入副本后，可直接使用下列「星」和「序列」。示例包含一个 10 节点矢量星、8 张内嵌测试图和一张「试色」色板。建议在未改动的副本中发送下方的四点跟踪指令，末次曝光相对首帧的水平位移应为 105 个画布单位。示例已检查 ZIP、JSON 结构与图片内容，仍待 iOS 读取验证。

在聊天或高级 AI 面板点击「AI 工具」。先选内置指令，在有矢量稿的项目里输入 `检查矢量层`。以下示例中的「星」代表唯一的矢量图层名。把它换成实际名称，确认第 0 个形状是可编辑的实色填充。每行单独发送。

```text
新建色板 夜景 #102030 #FBA842 #FAECCC；色板上色 星 0 填充 夜景 1
检查色板
第1秒横向弯曲 星 0:全部 45度
检查AI回执
```

第一行会在工程副本上新建并应用色板。确认后第 0 个形状使用色号 1，即 #FBA842。前两步合在一次提交中，撤销一次即可同时撤回。第三行要求镜头至少 1 秒且图形具有水平跨度。弯曲会写入形状键。修改色板本身不会回改画稿，需要长期联动时使用已有的共享样式。

## 对照官方手册后的改动

| 核对依据 | Stage 22 的实现 | 适用范围 |
|---|---|---|
| [§3.17 Bend Points](https://manual.lostmarble.com/app/page/1H5nBqcWSrymo6DKTYfMTUXem1N3nKTXE?p=10elkDxl0c7bDDSkFkps4GNDZcvVKVO5etEcOkdQhwi4) | 横、纵两轴有符号圆弧弯曲，按锚点处的局部变换同步调整贝塞尔手柄 | 角度绝对值不超过 300°。会折叠的变形被拒绝。直线不会自动细分，节点稀疏时应先增加节点 |
| [§3.18 Noise](https://manual.lostmarble.com/app/page/1H5nBqcWSrymo6DKTYfMTUXem1N3nKTXE?p=1pbzjBAFoI7zwCkq75NZtlI0Z0DHWT6iuvytwIRmOqfw) | 按半径和种子扰动选中节点。控制柄随锚点同移，重复闭合点沿用起点位移 | 基准稿和形状键均可编辑。保持拓扑，已有形状键或绘制权重时不覆盖基准稿 |
| [§13.05 Swatches](https://manual.lostmarble.com/app/page/1H5nBqcWSrymo6DKTYfMTUXem1N3nKTXE?p=1y6a4YhCu7dJSC80Ziv8ZAdLY83fr3S1TdSV0Kir_YIA) 与 [14.5.1 更新](https://moho.lostmarble.com/blogs/news/moho-14-5-1-is-here-new-free-live-playback-only-mode-real-masking-for-liquid-shapes-and-more) | 工程保存多张色板和当前选择。支持输入色值、读取矢量色和从内嵌图片归纳主色 | 每个工程最多 24 张，每张最多 64 色。图片按可见面积取最多 24 种不透明 sRGB 主色。没有导入原厂色板文件或保留原图的任意位置采样 |
| [§8.05 Video Tracking](https://manual.lostmarble.com/app/page/1H5nBqcWSrymo6DKTYfMTUXem1N3nKTXE?p=1em1JICKopIi5v0um5VprB-d4XmBx96_edfxYG9MY1pU) | 保留单点位移和双点旋转缩放。新增 3–8 点加权拟合、贴附、跟随与反向稳像。选点和补间状态进入预览 | 同一刚体，最多 180 张曝光。标记间距至少 12 个分析像素，拟合残差超过 3.5 个分析像素时整批拒绝。无法做透视求解、多物体分离、面部重建或无限标记 |
| [§16.06 插值](https://manual.lostmarble.com/app/page/1H5nBqcWSrymo6DKTYfMTUXem1N3nKTXE?p=1upoA3RHGx-9S4pDkwdZ61s5VApfIwaIsdPlH-ooy1UA) | 核查原项目的数值缓动、贝塞尔、噪声、往复、平滑、步进和回指循环 | 保留原实现。没有证明同一组键在两款软件里逐帧数值一致 |

本轮参考了[官方版本页](https://moho.lostmarble.com/pages/download)、[手册附录 A](https://manual.lostmarble.com/app/page/1H5nBqcWSrymo6DKTYfMTUXem1N3nKTXE?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)及 [14.5 SHOWTIME 发布说明](https://moho.lostmarble.com/blogs/news/moho-14-5-showtime-design-rig-and-animate-characters-live-all-the-power-of-moho-now-live)。附录包含标题、分组和重复行，不能用表格行数作为功能总数。这里的限制和阈值属于 Animuse 的实现。

## AI 能怎样调用

工程内的 `docs/STAGE22-IDS.json` 按组列出了静态提取的标识。发送 `检查AI工具` 可以查看运行时清单、当前工程前置条件、顺序调用目录和未映射 ID。静态清单的数量表示源码中有对应标识。同一功能可能同时具有编辑、检查、面板等多个入口。

| 调用范围 | 源码数量 | 执行规则 |
|---|---:|---|
| 工程编辑 | 331 | 包含 203 个专业操作、其他编辑、相机兼容入口和动作预设。通过工具目录发起的修改先预演，再确认。部分命令要求精确原句或必须单独发送 |
| 检查与复核 | 69 | 按工程快照查询。像素检查需本机渲染，把审片结果写为标记需要另行确认 |
| 原生编辑命令 | 37 | 对接已有编辑器命令。提交前复核工程、选区、播放头和粘贴内容。保存工程只接受本机明确请求 |
| 本机面板 | 53 | 用户确认后打开界面。部分界面依赖已选图层或骨骼。打开面捕、Lua、模型、导出等面板不代表已经采集、运行或导出 |
| 工作区、工程文件、媒体 | 34、9、19 | 独立的本机请求，保留原来的文件选择器、权限、预演和确认流程 |

### 三种输入方式

- **直接指定工具。** 发送 `查找AI工具 色板` 或 `检查AI工具 point_bend`。在目录中添加 1–4 个工具，填写目标。示例为 `仅用工具 swatch_new,swatch_apply：新建色板 夜景 #102030 #FBA842；色板上色 星 0 填充 夜景 1`。
- **智能编排。** 云端模式可试 `智能编排：把天空的背景改成深蓝 #123456，再给角色做挥手动作`。本地能直接解析的编辑可以跳过模型。其他云端请求最多分两轮选 ID 和填参数，可能产生两次推理费用。发送给所选服务的内容可包括提示、图层名、骨骼名、帧率和有限的工程摘要。选择顺序、参数和原生检查不通过时拒绝写入。内置规则和端侧模型仍受各自解析能力及长度限制。
- **结构化调用。** 下方每一行都是一条本机输入。工程编辑最多 8 步，不能夹带文件、设备或导出操作。本机单项调用同时核对 ID 和原句。JSON 入口位于应用内，未开放网络服务。

```text
工具调用 {"request":"新建色板 晨光 #13435A #FFE299","actions":[{"preset":"swatch_new","target":"晨光","text":"#13435A #FFE299"}]}
本机工具 {"tool":"inspect.swatches","request":"检查色板"}
本机工具 {"tool":"panel.tracker","request":"打开面板 运动跟踪"}
本机工具 {"tool":"command.duplicate","request":"执行编辑命令 duplicate"}
```

### 新增操作示例

层名、形状、色号、节点命令序号和坐标需要根据实际工程替换。形状和色号从 0 开始。跟踪使用首张曝光的归一化坐标，左上角为原点。末尾的“遮挡补间最多2张”为可选设置，默认丢点时停止。不要照抄坐标作为真实画面的测量值。

```text
提取色板 暮色 来自 背景图
选用色板 暮色
色板上色 星 0,1 描边 暮色 0
替换色板 暮色 #102030 #FBA842
删除色板 暮色
基准节点扰动 星 0:1,2 半径 6 种子 17
第1秒纵向弯曲 星 0:全部 -35度
多点跟踪 序列 0.25,0.48+0.625,0.48+0.25,0.2+0.625,0.2 到 星
多点贴附 序列 0.25,0.48+0.625,0.48+0.25,0.2 到 星 遮挡补间最多2张
多点稳像 序列 0.25,0.48+0.625,0.48+0.25,0.2
```

## 验证结果与剩余差距

**本次已运行的检查**包括 154 行清单与 17 组验收引用、原项目的 14 个 Python 测试、编辑 ID 与参数说明的静态对应、面板及编辑命令映射。独立 Python 计算检查了 120 组相似变换和 48 个弯曲偏导值。对生成的 16 张四点 PNG 做独立像素匹配，正常组最大拟合残差为 0，单点漂移组最大残差为 7 像素。这些结果只证明样本和参考算法符合预期。

**尚未运行** Swift 编译、iOS 模拟器或真机、Metal 像素测试、真实云端模型及 Apple 端侧模型。当前环境没有 Swift 工具链或 Xcode。已加入 Swift 回归测试、两种模型协议的模拟响应和原生验收测试。未生成安装包，未向外部模型发送工程。

在项目根目录运行以下命令。第一行仅需要 Python 和 Bash。第二行需要 Mac、Xcode、XcodeGen 和 iOS 模拟器，也可在仓库手动触发 “Stage 22 editor and AI acceptance” 工作流。脚本会重新生成 Xcode 工程。

```bash
bash Stage22Tests/run.sh --source-only
bash Stage22Tests/run.sh
```

原项目 `docs/MOHO-PARITY.md` 和 `docs/STAGE22-PARITY.csv` 将需求归为 143 项制作行为与 11 项 AI 行为。制作行为中 87 项标记为已有、38 项局部实现、18 项待验。AI 行为中 3 项已有、3 项局部实现、2 项缺项、3 项待验。状态保留原验收口径。新增代码不据此提升状态。

| 仍需继续的范围 | 先验证什么 |
|---|---|
| 液态形状与复杂蒙版 D19、L09 | 多层嵌套、复杂笔触、软边与透明度叠加，在编辑器和实际输出中逐帧检查 |
| 变形绑定与动力学 R10、R13、R17、R18 | 自定义网格、智能骨驱动范围、碰撞、撕裂和长镜头稳定性 |
| 实时演出 S10 | 真实设备的面捕、音频、多人录制、叠加回放和外部直播输出 |
| 工程交换 W06 和输出 O09、O12、O15 | 使用授权的原生 .moho 样本往返、浮点色彩、3D 格式和批量渲染验证 |
| 模型调用 A02、A03、A05 | 用真实服务测试复杂中文请求、选错工具、超长项目、取消、重试和权限拒绝。按 ID 记录成功与失败，不能把面板打开计为最终任务完成 |

源代码入口集中在 `Animuse/Core/PointGroupEdit.swift`、`SwatchEdit.swift`、`MotionTracking.swift` 和 `Animuse/AI/StudioDrawing.swift`、`StudioDirectory.swift`、`StudioBridge.swift`。聊天与高级面板共享 `Animuse/App/AppModel+Chat.swift` 的提交逻辑。新增检查位于 `Stage22Tests`、`StudioChatTests/Stage22.swift`、`MotionTrackingTests` 和 `NativeTests/Stage22AcceptanceTests.swift`。
