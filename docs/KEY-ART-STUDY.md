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
| [Proko 的挤压褶课程介绍](https://www.proko.com/course-lesson/intro-to-compression-half-lock-folds)、[CLIP STUDIO 的关节衣褶教程](https://www.clipstudio.net/oekaki/archives/151672)和[漫画家 Miyuli 的面料与褶皱示范](https://www.clipstudio.net/how-to-draw/archives/157926) | 先找支撑点和多出的布。弯肘时内侧受挤压，外侧沿肘尖拉紧。袖宽和面料会改变折痕的形状。 | 对比垂手、抬手中途和完全抬起的袖子。检查弯曲方向反转后，折痕与受拉的轮廓能否交换位置。 |
| [Animator Island 的视线校准](https://www.animatorisland.com/making-eyes-that-see/)、[CLIP STUDIO 的眼球与透视](https://www.clipstudio.net/oekaki/archives/156114)和[Animation Mentor 的转眼与眨眼课](https://www.animationmentor.com/blog/tutorial-animate-blinks-eye-movement/) | 两只眼睛要看向同一目标。脸部转向会改变远眼的投影，视线通常先于头部移动。 | 固定头部角度，让对方换到画面另一边。分别观察近眼、远眼，再检查眨眼前后能否看出同一个注视目标。 |

## 怎样检查一张动作原画

先缩小画面，遮掉五官和衣服的细节。检票员的手掌是否从头部轮廓里分离出来，观众能否在她换手势的瞬间看清手指？如果看不清，先检查手臂姿势、景别和前景遮挡。

再看人物和环境的光向。对照灯、鼻影和眼神光，检查转头后灯有没有跟着脸一起翻转。颜色很接近时，可以单看亮面和暗面的轮廓，确认投影交代了脸颊和下颌的体积。

最后放大关节。垂手、抬手中途、挥手停顿、放回原位各看一次。肘部要保留厚度，外侧的受力线要连贯，内侧的褶皱不能挤穿袖筒。把袖口和指尖一起放在画面里，能看出局部修形有没有误伤手势。

## 视线怎样从剧情落到原画

以“她原本在看身后的人，听到窗边的朋友叫她，转眼望过去”为例。

1. 人设的 `features` 第十项描述初始视线。新画的 `threeQuarter` 角色在确定虹膜尺寸时先为左右看留出空间。改动注视方向时，眼睛的大小应当保持稳定。
2. 在位置明确的静候、表情、点头或摇头镜头中，分镜的 `faceBeat.toward` 指向同场演员。引擎根据两人在画面里的位置和角色组的镜像状态确定局部移动方向。目标在原本视线的另一侧时，需要留出更多转眼空间。
3. `DirectorArt.swift` 从眼白的贝塞尔曲线取内接多边形，逐条边核对虹膜、颜色层和高光的所有锚点及控制柄。`DirectorStage.swift` 先给上下看留出余量，再分别计算向左、向右还能移动多少，取两眼都能达到的比例。这里的眼宽只量眼白，去掉睫毛和绘制边距。
4. 对斜侧脸来说，近眼和远眼移动的像素数不同。角色组翻转时，在画面空间检查两眼最终落点。测试再取眨眼过程中半帧的插值，检查高光是否穿出眼睑。

这里使用二维投影和同场演员的横向站位。近距离物体的三维深度、视线沿景深变化时的双眼会聚仍需单独处理。

## 工程取舍

在同一套人物参数下切换灯位，能隔离构图、发型、表情的影响。先检查原画的明暗分区，再检查运动中的眼神光和口型。只对引擎能重建并核对的参数化脸部应用这套处理，已有手绘和人工返修的轮廓应予保留。原画测试要看同一角色的多个角度，也要在镜头里复查前后景遮挡。

教材提出的美术目标需要人工判断。几何测试能发现穿帮、轮廓越界、动作丢失和光向错误，无法给一段成片评定艺术水准。

## 核对这一版

1. 在 `ProductionAgent.swift` 中，分镜模型负责给出 `originalLook.key` 和配色。灯位按画面左右解释。现有协议给整套原画一个主光方向，暂不模拟镜头中移动的灯。
2. 在 `DirectorPortrait.swift` 中，斜侧脸的远侧阴影采用投影后的脸宽，下颌沿用脸部轮廓。鼻影和眼神光随灯位调整。高反差美漫用连贯的暗面，柔散光会降低明暗反差。肤色和反光的检查使用工程内的 RGB 亮度估算值。
3. 在 `DirectorArt.swift` 中，成片流程只给匹配原始参数绘制结果的 `threeQuarter` 头部重新布光。纯侧面、自绘路径、已修色原画和连续转身衔接保留原流程。
4. 在 `DirectorStage.swift` 中，只有成对的参数化眼睛使用关联的眼皮褶线和下眼睑笔触。运动幅度在眼角逐渐减小。眨眼时虹膜和眼神光随眼白闭合，皮肤笔触各自保持宽度。
5. 在 `DirectorFigure.swift` 中，制服、飞行夹克和交领宽袖共用肘部的支撑点，宽袖留出更多布量。垂手时只留浅褶。抬手后，弯曲内侧出现一条逐渐加深的折线和一笔受光的布边，外侧折痕逐渐收细。美漫保留短排线，水墨使用笔锋分开的宽笔触。
6. 在 `DirectorStage.swift` 中，先按前臂相对上臂的转角算出衣褶和曲线控制点的目标位置，再抵消网格蒙皮将要施加的变换。结果保存在已有的关节形变轨道里。左右手共用这套算法，前臂反向弯曲时，褶皱转到另一侧。它只处理新绑定、轮廓和关节匹配原版型的袖子。自绘手臂仍按普通关节做厚度补偿。当前用剪裁估计布量，未模拟面料重量或碰撞。
7. 正面美漫角色的眼睛睁大时，眼白会分开眉骨与颧骨附近的亮暗面。让阴影沿下颌转到下巴下方，保留一块连续的暗面。验收仍使用实际可见的相邻色块，眼白的半影按原画使用的渐变采样。旧版眼白保留自己的分界位置。

可运行 `ANIMUSE_KEY_ART_ONLY=1 ANIMUSE_PORTRAIT_MATRIX=1 bash FilmAgentTests/run.sh`。在 `FilmAgentTests/KeyArtChecks.swift` 中，`faceLightChecks` 用同一张脸切换光源，`pairedSpeechChecks` 核对说话和眨眼时的控制点，`longFingerChecks` 对照单镜与多镜工程的每一帧。`sleeveChecks` 在实际蒙皮后核对双臂的静止姿势、左右弯曲、折痕是否留在袖筒内，以及手掌和手指是否保持原有动作。`pairedGazeChecks` 对照不同初始视线、镜像和目标站位下的虹膜尺寸、注视方向与眨眼插值。测试使用本地文本响应。
