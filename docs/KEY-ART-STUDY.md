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
| [Miyuli 的手足作画教程](https://www.clipstudio.net/how-to-draw/archives/156318)、[Proko 的手骨结构课](https://www.proko.com/course-lesson/how-to-draw-hand-bones-anatomy-for-artists/)和[手部构思示范](https://www.proko.com/course-lesson/how-to-draw-hands-from-imagination-step-by-step/) | 四指的根部和指节错落成弧。拇指沿独立方向转动，掌侧指腹和手背骨点的轮廓各有软硬。先确定能看到哪一面，再决定哪里要留出指缝。 | 同一个人张手、指向、伸出两指和握拳时，检查指缝、拇指的前后遮挡和手腕连接。替换服装后再比较指长。 |
| [CLIP STUDIO 的背景作画课](https://www.clipstudio.net/oekaki/archives/151260)和[以剪影组织风景](https://www.clipstudio.net/how-to-draw/archives/163026) | 远处的形状要能分层辨认。山体和建筑先组织成大小不同的剪影，再决定受光面和局部细节。 | 只改变光源横坐标，核对山脊、楼顶和透视地砖的位置。亮窗要在楼体之内。 |
| [大都会博物馆的中国绘画解读](https://www.metmuseum.org/exhibitions/listings/2008/anatomy-of-a-masterpiece/photo-gallery)和[王翚山水画馆藏说明](https://www.metmuseum.org/art/collection/search/49150) | 山石的轮廓、皴笔和层层淡染共同表现体积。云气可使山脚消融，前后两道山脊仍需错落。 | 查看不同山峰的坡向和笔触长短，检查渐变在相邻区域的接缝。 |
| [James Gurney 对水面倒影的讲解](https://gurneyjourney.blogspot.com/2022/05/why-are-reflections-of-bright-lights-so.html) | 亮光在水中沿垂直方向延展，横向波纹打散山体倒影。 | 让湖面引用一层远山，保持水线不变。更改被引用的山势后，倒影也应在对应的横向位置变化。 |
| [Raquel Arellano 的口唇作画课](https://www.clipstudio.net/oekaki/archives/162499)与[表情和面部结构](https://www.clipstudio.net/oekaki/archives/157957) | 嘴角、上下唇和口腔内部共同决定形状。笑时还要看眼角和眼睑的变化。 | 固定同一人设，比较平静、开心、担心、生气和惊讶。缩小到实际景别后看嘴角和眼睛能否传达同一情绪。 |
| [Animation Mentor 的对白表演课](https://www.animationmentor.com/blog/some-tips-for-animating-dialogue/)与[口型分层示范](https://www.animationmentor.com/blog/tutorial-how-to-animate-believable-lip-sync-for-dialogue-scenes/) | 先抓元音重音和下颌开合，再看嘴角、脸颊与唇的接触。 | 暂时只看下巴剪影，检查说话节奏。再打开嘴唇，检查短促闭唇时下颌有没有突然弹回。 |
| [Animation Mentor 的对白表演课](https://www.animationmentor.com/blog/tutorial-how-to-animate-believable-lip-sync-for-dialogue-scenes/)与[Toon Boom 的二维口型同步说明](https://helpcentre.toonboom.com/hc/en-ca/articles/57131031106323-About-Lip-Sync-in-2D-Animation) | 先读清开合节奏，再细化口角和唇形。使用可切换口型时也要考虑人物的情绪。 | 将同一段惊讶的表演分别放进无声反应和有对白的镜头。闭唇、元音和圆唇的时刻应由对白轨道保留。 |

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

## 口型原画与表情

“她认出了车窗里的朋友”可以分成一次短促的吸气、一次眨眼和逐渐扬起的嘴角。检查时先关闭对白，比较表情峰值和停稳时的脸，再放回对白检查口型。

- 让模型把 `features` 中的眉毛和嘴角画成角色平时的样子。用分镜 `faceBeat` 决定这一镜的情绪和变化时刻。头部朝向决定嘴唇远侧缩短多少，`anatomy.mouthWidth` 决定角色本身的嘴宽。
- `DirectorPortrait` 画四种开合。闭嘴时保留唇线和下唇反光。张口时用共用横坐标的贝塞尔曲线画唇缘、口腔、上齿和舌面。下唇活动范围更大。引擎在每列控制点的最低处量出下颌内侧的宽度，给窄下巴留出余量。
- `FilmAgentStory` 在能按参数还原整套口型时，为不同情绪分别重画每张口型，写入原有节点轨道。无声的惊讶可以张嘴吸气。带对白的镜头保留闭唇，发音时按原有轨道切换口型。手工修过或无法匹配的口型保留原画和通用表情变形。
- `DirectorStage` 根据眉眼表演调整眼睑倾斜，给虹膜留出空间。没有独立口型层的正脸，可在核对原有唇线后将表情合入头部轨道。检查眨眼前后的半帧，确认虹膜与反光留在眼白中，切镜时口型复位。

### 让下颌参与表演

[CLIP STUDIO 的面部结构课](https://www.clipstudio.net/oekaki/archives/157957)介绍了下颌相对颅骨的活动。[Animation Mentor 的对白课](https://www.animationmentor.com/blog/some-tips-for-animating-dialogue/)建议分层检查下颌、嘴角、脸颊和嘴唇。以一句“我在这里”为例，先静音看下巴的起伏，再看“我”的圆唇。单张嘴形能画对，前后两张的脸也要连得起来。

1. 分镜负责表情。无声惊讶时，吸气口型和下颌同步打开。转为笑意时，嘴角和面颊一起抬起。对白镜头中的惊讶不再额外叠加一次张口。
2. 对白沿用软件排好的口型。大开口、圆唇和微张分别驱动不同幅度。出现圆唇时，根据当时的嘴宽和朝向画第五张口型。两侧用相切的弧线转折，收小上齿露出的部分，舌面留在口腔下缘。前一帧和后一帧也参与当前下颌的计算，让下巴在嘴唇接触后仍能缓慢收回。每个镜头单独计算，切镜时复位。这里没有新增音素识别器。
3. `DirectorPortrait` 从原始画稿中核对颈部明暗、脸部外线、肤色、阴影和面颊笔触。正面下颌向下，斜侧面还会沿朝向轻微前伸再回收。轮廓、肤色和明暗分界线上的重合点采用相同位移。眼睛、鼻子、头发和衣领不跟着嘴走。
4. `DirectorStage` 与 `FilmAgentStory` 将动作合入可编辑的头部节点轨道。眼神和发丝保持原有关键帧。已有轮廓光遮片跟随头部轮廓。遇到已修改的相关路径或关键帧预算不足时，保留已有画稿和口型。

这些变化面向能还原原画的双眼参数化角色。单眼侧脸、转身递交和独立换角度的对白轨道沿用原有处理。可用 `KeyArtChecks.swift` 的 `lipActingChecks`、`jawChecks` 和 `rainPortraitChecks` 复测。

## 从手势原画到连续动作

把“她指向月台，停了一下，改用两根手指示意，另一只手握紧”分成三个姿势来检查。

1. 先看张手。`portrait.anatomy.fingerLength` 取 −10 到 10 的整数，缺省为 0。四指沿各自的根部伸出，中指最长，小指起点更靠近手腕。两手共用一套指长，画面上的倾角与远近可以不同。改穿制服、夹克或交领外套时保留这个人设参数。
2. 再看指向。分镜的手腕关键帧用 `fingers` 依次指定拇指到小指的弯曲量和张开程度。例如 `[68,0,95,98,100,0]` 让食指伸直。手腕可以转动，食指在停顿中保持伸展。抬起中指时，无名指和小指仍然收起。
3. 最后看握拳。指节先绕各自的轴转动。接近握紧时，引擎把每一指的轮廓和贝塞尔控制点逐渐移到收拢的姿势。手背侧露出指节的窄亮面，掌心侧画出叠起的指腹，拇指盖住弯曲的食指和部分中指。抓住道具时仍使用原来的抓握解算。

这套收拢轮廓针对新绘制、指根和笔画都与人设匹配的完整双手。已有手绘和修改过指形的手沿用普通关节投影。掌心或手背在画人设时确定，目前不能在同一个手势中完整翻掌。也没有用三维手指碰撞来自动纠正所有姿势。

## 远景、风向和水面

以“暮色里，云向左走，远山映进湖里，岸边的风灯在水面留下一道碎光”为例。

- `layout.lightX` 是远景光源的横坐标，范围为 −100 到 2020。省略时，从 `far` 层里选半径最大的独立 `glow`。没有合适的光晕时用画幅中心。这个位置决定云边、山体和楼侧的受光方向，近处灯具仍各自照亮附近。人物用分镜的 `originalLook.key`，两者可以不同。
- `sky` 用五段底色和四组云。云的亮边、主体、暗部和下方薄云共用风场。可在 `paint` 里用 `rise` 指定方向，负数向左，正数向右，0 保持静止。若未指定，沿用第一层 `rain` 的斜率。两者都没提供时不加云层动作。风速按云层高低分配，每段连续出镜只写首尾两个节点关键帧。单帧出镜只写一个。时间取自整部工程。
- `town` 先确定各楼的跨度和高度，再分配楼顶、受光面和窗格。调整画面灯位时，楼的轮廓和亮窗位置保持稳定。
- `ridge` 把同一条起伏的山脊分成四段渲染，共用雾色，再加四组背光山石。紧接远山的 `lake` 默认使用前面最近的非前景山脊，也可以写 `{"kind":"lake","y":673,"source":"墨岭"}`。山脚需位于水线上方 0 到 212 个画布单位内。山体倒影是静态的色块和横向笔触，变化的碎光由 `shimmer` 单独绘制。当前不计算人物、船只或手绘附加物的镜面倒影。

这些关系在生成时展开成可编辑路径。工程重开后修改单个光源的位置，需要相应调整反光路径。可在 `FilmAgentTests/KeyArtChecks.swift` 的 `skylineChecks` 中复查受光方向、倒影位置和分镜切换时的云层运动。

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

可运行 `ANIMUSE_KEY_ART_ONLY=1 ANIMUSE_PORTRAIT_MATRIX=1 bash FilmAgentTests/run.sh`。在 `FilmAgentTests/KeyArtChecks.swift` 中，`faceLightChecks` 用同一张脸切换光源，`pairedSpeechChecks` 核对说话和眨眼时的控制点，`longFingerChecks` 对照单镜与多镜工程的每一帧。`sleeveChecks` 在实际蒙皮后核对双臂的静止姿势、左右弯曲、折痕是否留在袖筒内，以及手掌和手指是否保持原有动作。`pairedGazeChecks` 对照不同初始视线、镜像和目标站位下的虹膜尺寸、注视方向与眨眼插值。`knuckleChecks` 核对换装前后和两只手的指长、拇指遮挡、抓握位置、人工返修和收指的连续性。测试使用本地文本响应。
