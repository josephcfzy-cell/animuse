# 从动画美术教材到 Animuse 原画

以一段原创剧情为例。傍晚，站台左上方的灯亮起。检票员先认出车窗里的朋友，抬手指向站台，停了一下，改用两根手指示意。她转向另一边时，灯仍留在原处。

## 查阅范围

下列书目依据出版社公开的介绍、前言或章节目录。具体技法依据作者公开文章、作画教程和工作室流程说明。数值参数、曲线与检验条件是本项目的实现选择。

| 资料 | 对这场戏有用的原则 | 在引擎里如何检查 |
| --- | --- | --- |
| [东映动画制作流程](https://recruit.toei-anim.co.jp/recruit_grad/production/)与[动作原画和中割示范](https://www.clipstudio.net/oekaki/archives/151955) | 先从分镜决定构图，画出决定动作含义的姿势。中间画也承担下沉、发力、腾空等作用。 | 在动作起点、停顿和终点分别检查剪影。转腕时，伸出的一指应维持到换指时刻。 |
| [Richard Williams《The Animator’s Survival Kit》](https://www.faber.co.uk/product/9780571238347-the-animators-survival-kit/)与[袁晓黎、张园园《动画运动规律》第二版](https://xuanshu.hep.com.cn/front/book/findBookDetails?bookId=6859887ce119ac9729fe51eb) | 将动作的节奏、预备、重叠和跟随分开考虑。 | 固定导演选定的时刻，逐帧核对指尖和曲线控制点。收指时小指先行，放开时拇指先起。 |
| [许盛《动画场景设计》第 2 版](https://www.tup.tsinghua.edu.cn/booksCenter/book_09441902.html)与[迪士尼动画视觉开发](https://disneyanimation.com/process/visual-development/) | 场景色调、构图和人物造型共同支持叙事。 | 让角色借用分镜已有的灯位和色样。人物换朝向后，画面中灯的位置仍然一致。 |
| [James Gurney 的 Light and Form](https://gurneyjourney.blogspot.com/2010/02/light-and-form-part-1_15.html)与[60枚的光源和人物阴影教程](https://www.clipstudio.net/oekaki/archives/149908) | 面随体积转入暗处。头发和眼睑还会遮挡下方的光，暗部的反光应弱于亮面。 | 对照额头、眼窝、颧骨和下颌四处。主光换边时，同一头型的明暗面应交换，高光保持在朝光一侧。 |
| [日式赛璐璐上色](https://www.clipstudio.net/oekaki/archives/152004)和[影色选择](https://www.clipstudio.net/oekaki/archives/151736) | 先分清底色与阴影的面积，再控制不同材质的影色。 | 保留皮肤本色。美漫用硬边暗面，日漫和国漫保留局部暖反光。单独比较柔散光与直射光的对比度。 |
| [Animation Mentor 的面部表演课](https://www.animationmentor.com/blog/tutorial-organic-facial-animation/)与[表情分解课](https://www.animationmentor.com/blog/facial-animation-101/) | 先确定角色心里的变化，再安排眉眼、下眼睑和脸颊的呼应。 | 对比认出朋友前后的眼神，确认眨眼时眼白和高光都收住，说话不会挪动整张脸。 |

## 工程取舍

在同一套人物参数下切换灯位，能隔离构图、发型、表情的影响。先检查原画的明暗分区，再检查运动中的眼神光和口型。只对引擎能重建并核对的参数化脸部应用这套处理，已有手绘和人工返修的轮廓应予保留。原画测试要看同一角色的多个角度，也要在镜头里复查前后景遮挡。

教材提出的美术目标需要人工判断。几何测试能发现穿帮、轮廓越界、动作丢失和光向错误，无法给一段成片评定艺术水准。

## 核对这一版

1. 在 `ProductionAgent.swift` 中，分镜模型负责给出 `originalLook.key` 和配色。灯位按画面左右解释。现有协议给整套原画一个主光方向，暂不模拟镜头中移动的灯。
2. 在 `DirectorPortrait.swift` 中，斜侧脸的远侧阴影采用投影后的脸宽，下颌沿用脸部轮廓。鼻影和眼神光随灯位调整。高反差美漫用连贯的暗面，柔散光会降低明暗反差。肤色和反光的检查使用工程内的 RGB 亮度估算值。
3. 在 `DirectorArt.swift` 中，成片流程只给匹配原始参数绘制结果的 `threeQuarter` 头部重新布光。纯侧面、自绘路径、已修色原画和连续转身衔接保留原流程。
4. 在 `DirectorStage.swift` 中，只有成对的参数化眼睛使用关联的眼皮褶线和下眼睑笔触。运动幅度在眼角逐渐减小。眨眼时虹膜和眼神光随眼白闭合，皮肤笔触各自保持宽度。

可运行 `ANIMUSE_KEY_ART_ONLY=1 ANIMUSE_PORTRAIT_MATRIX=1 bash FilmAgentTests/run.sh`。在 `FilmAgentTests/KeyArtChecks.swift` 中，`faceLightChecks` 用同一张脸切换光源，`pairedSpeechChecks` 核对说话和眨眼时的控制点，`longFingerChecks` 对照单镜与多镜工程的每一帧。测试使用本地文本响应。
