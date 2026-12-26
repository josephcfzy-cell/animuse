# 内置模板与预设清单

> 这里记录了旧版工程、手动工具和兼容格式。新建小说的模型绘制统一通过[逐笔指令检查](MODEL-DRAWING.zh.md)。库存道具、旧量体和透视笔刷不能替代云端未画出的路径。

核对范围为 `editing/story-performance` 分支的生产源码和 [Xcode 资源清单](../Animuse.xcodeproj/project.pbxproj)。以下按用途分别计数。同一图案可同时用于道具、粒子和笔尖，不能把各栏相加当作独立素材数。

## 新建工程和随包示例

- **成套模板为 0**。没有预制角色、换装库、成套场景、固定剧情分镜或可套用的成品工程。[清理记录](STOCK-TEMPLATE-REMOVAL.md)列出的旧版 19 套工程模板、13 个场景绘制函数和固定故事均已移除。测试用的几何人偶和示例分镜未放入应用资源。
- [新建工程](../Animuse/Character/SampleProject.swift)默认为 1080×1920、透明背景、4 秒。可将自己的素材导入工程，或配置模型绘制原创分层素材。
- **1 份动画示例**。[挥手的机器人 SVG](../Animuse/Resources/Sample-animated.svg)有分层和 CSS 动画。在对话框输入「导入示例 SVG」即可调用 [importSampleSVG](../Animuse/App/AppModel+Speech.swift)。舞台已有骨骼或可渲染内容时先新建工程。它用于演示导入，成片流程不会自动把它当作演员。

## 38 个动作预设

[MotionLibrary.catalog](../Animuse/Character/MotionLibrary.swift) 定义目标和名称。执行时给现有骨骼、图层或摄影机写关键帧。具体效果依赖目标的骨骼命名、绑定和表情层。快捷按钮只列出其中一部分。[云端规划提示](../Animuse/AI/Planner.swift)从目录读取骨骼和图层动作名。

| 目标与数量 | 指令名和用途 |
|---|---|
| 骨骼 28 | wave 挥手、nod 点头、shake 摇头、tilt 歪头、jump 跳跃、walk 走路、run 跑步、dance 跳舞、bounce 弹跳、spin 转圈、point 指向前方、clap 拍手、breathe 呼吸、squash 挤压拉伸、surprise 惊讶、think 思考、tailwag 尾巴摆动、enter 入场、exit 出场、noise 随机抖动、shrug 耸肩、kick 踢腿、punch 出拳、sit 蹲下或坐下、stand 站起来、look_around 左右张望、sneeze 打喷嚏、bow 鞠躬 |
| 图层 7 | talk 说话、blink 眨眼、look 眼神（提示词：left、right、up、down）、pop 弹入（含 out 则结尾消失）、float 漂浮、gesture 手型（point、fist、hold、open）、expression 表情（happy、sad、surprised、angry、neutral） |
| 镜头 3 | camera_push 推镜（含 out 则拉远）、camera_shake 镜头晃动、camera_follow 镜头跟随 |

## 绘制和场景

| 类别 | 数量 | 名称 |
|---|---|---|
| 几何形状 | 7 | rectangle 矩形、ellipse 椭圆、triangle 三角形、polygon 规则多边形、star 星形、arrow 箭头、spiral 螺旋线 |
| 道具 | 17 | star 星星、heart 爱心、arrow 箭头、bubble 对话气泡、cloud 云朵、bolt 闪电、sparkle 闪光、dot 圆点、ring 圆环、drop 雨滴、snowflake 雪花、flower 小花、moon 月亮、note 音符、leaf 叶、petal 花瓣、crate 箱子 |
| 粒子 | 9 | rain 雨、snow 雪、stars 星星、confetti 彩纸、bubbles 气泡、hearts 爱心、fireflies 萤火、leaves 落叶、petals 花瓣 |
| 图层效果 | 4 | shadow 阴影、glow 发光、outline 描边、blur 模糊 |
| 渐变背景 | 4 | 夜空 #0B1D3A→#2B1055、日落 #FF7E5F→#FEB47B、天空 #7FC8F8→#E0F4FF、薄荷 #0F9B8E→#D7FFEC |
| 矢量笔尖 | 9 | blob 融合笔、freehand 压感线、chisel 扁锋、chalk 粉彩、bristle 干刷、leaf 叶片、star 星芒、stamp 自绘印章、eraser 矢量橡皮 |

[图层菜单](../Animuse/UI/LayersPanel.swift)可选几何图形、道具及全部 9 种粒子。[本机指令](../Animuse/AI/ScenePlanner.swift)用「添加花瓣」放单个道具，用「花瓣」生成粒子。自绘印章需要用户提供图案。

核对位置包括 [GeometryPreset.Kind](../Animuse/Core/GeometryPreset.swift)、[PropFactory.names](../Animuse/Core/PropFactory.swift)、[ParticleSettings.named 与 LayerEffects.named](../Animuse/Core/Scene.swift)、[VectorBrush.Tip](../Animuse/Core/VectorBrush.swift)。效果只计有名称的快捷配置。

## 脚本、绑定与导演

- [Lua 工作台](../Animuse/Scripting/LuaProgram.swift)带 3 个可编辑脚本模板，分别为图层弹跳（bounce）、骨骼摇摆（shake）、环绕运动（orbit）。脚本使用受控接口。
- [VideoFace.portrait](../Animuse/Core/VideoFaceRig.swift)有 1 套正面头像绑定方案。用户提供居中裁切的头像，程序按相对位置建立 6×8 变形笼和控制骨骼。
- [DirectorBoard](../Animuse/App/ProductionAgent.swift)提供下面的镜头和动作词表，另有 4 种音乐提示（felt、strings、pulse、bed）和 3 种光色（amber、cool、neutral）。模型按原文组合这些元素。词表和前述关键帧动作有重叠。

- 7 种镜头选项包括全景、推进、双人、主角、对手、中间角色、拉远。
- 21 种表演选项包括静候、前行、前行挥手、蓄力、扑跃、闪避、反击、回望、退场、挥手、点头、摇头、鞠躬、抛出、接住、表情、握手、共同抬举、共同搬运、共同推拉、拥抱。

## 工程和界面设置

| 类别 | 数量 | 选项 |
|---|---|---|
| 画幅 | 10 | 竖屏 1080×1920、方形 1080×1080、720p、1080p、DCI 2K、2K Scope、UHD、DCI 4K、4K Scope、UHD 8K |
| 帧率 | 16 | 12、15、24、25、30、48、50、60、72、90、96、100、120，以及 23.976、29.97、59.94 |
| 工作区 | 4 | 原画、绑定、剪辑、审片（只读）；另外可保存 16 个自定义工作区 |
| 轨道组配色 | 16 | 16 个固定色值 |
| 吸附 | 7 | 关闭、8/16/32 px 网格、15°/45° 角度、16 px 网格与 45° 组合 |

对应 [CanvasFormat](../Animuse/Core/CanvasFormat.swift)、[FrameClock](../Animuse/Core/Project.swift)、[EditorDesk](../Animuse/Core/EditorDesk.swift)、[CurveStudio](../Animuse/Core/CurveStudio.swift) 和 [CanvasSnap](../Animuse/Core/CanvasSnap.swift)。用户收藏、保存的动作和工作区、追踪时选取的图像模板以及 Agent 工具总数均未计入内置创作素材。
