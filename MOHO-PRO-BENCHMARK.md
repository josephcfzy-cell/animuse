# Animuse Studio：Moho Pro 对标与验收

> 本页为 Studio 版本留档。Parity 版本请看[当前对标清单](docs/MOHO-PARITY.md)。

参考 Lost Marble 的 [Pro 功能说明](https://moho.lostmarble.com/products/moho-pro-14)、[用户手册附录 A](https://manual.lostmarble.com/app/page/1H5nBqcWSrymo6DKTYfMTUXem1N3nKTXE?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)、[功能对照](https://moho.lostmarble.com/pages/features)、[14.5 SHOWTIME 更新](https://moho.lostmarble.com/blogs/news/moho-14-5-showtime-design-rig-and-animate-characters-live-all-the-power-of-moho-now-live)和[安装版本](https://moho.lostmarble.com/pages/buy)。以下是工作流对标，不是文件格式兼容承诺。官网安装版本为 14.5.1，基线涵盖 Pro 14 及 14.5 增量特性。

| 制作环节 | Moho Pro 官方能力 | Animuse 状态与验收 |
| --- | --- | --- |
| 骨架与蒙皮 | 骨架层级、FK/IK、目标骨、Pin Bone、骨骼约束、网格 | 有 FK/双骨 IK、手柄、自动权重、权重笔刷、图像/PSD/矢量自动绑骨。骨骼种类、网格编辑和可组合约束未对齐；应以复杂腕肩与关节遮挡作为样例。 |
| 多角度角色 | Vitruvian 在一组控制内切换不同画稿及其骨架；网格也可模拟转体 | 已有侧身骨架和视角控制；新增叠加表演节拍。不是任意角度连续转身，也没有通用的整套骨架分组切换。下一步用自定义角色做一段正面→四分之三→背面切换，确保脚与道具不跳变。 |
| 变形与动作复用 | Smart Bones、Actions、动画关系、延迟约束 | 有智能骨骼、动作库、弹簧动力学；本轮补了可编辑表演节拍；对话能力增加冻结、运镜和延迟跟随，并接通已有智能骨骼的六种输出。IK 已求解关节优先，子骨骼仍可受智能骨骼驱动。仍缺等价的普适变形驱动编辑器、引用动作和实时延迟约束。 |
| 时间轴 | Graph Mode、常用关键帧姿态命令、逐帧编辑、彩色键等 | 有自定义曲线、多选、动作标记、洋葱皮和图片逐帧序列。本轮增加姿势打键、相机各轨、关键帧导航、整列选择、避开冲突的移动和数值曲线编辑；仍缺原生逐帧绘制的完整 X-sheet 和同级曲线工具。 |
| 绘制与合成 | 矢量绘制、笔刷、Liquid Shapes、深层蒙版、特效 | 有矢量路径编辑、渐变描边、蒙版/混合、粒子与 PSD/SVG。无同级高级形状布尔动画、笔刷和复杂合成。导入 PSD 不应承诺保留所有调整图层或智能对象。 |
| 相机与场景 | 3D 相机、多平面、景深、深度位移、Reference Layers | 有二维镜头、可编辑视差和灯光；已有兼容城市背景的相邻镜头连续性。灯塔湾用于验收同一地标在不同机位中保留。不是 3D 相机、光学景深，也没有链接多个镜头/文档的源引用资产更新。 |
| 声音与输出 | 专业输出及批渲染，14.5 加了带色彩配置的 EXR/PNG；另支持 glTF | 有 24 fps 宽银幕、H.264/AAC、透明 PNG、ProRes 4444、网页输出和含音轨工程包。新增在审片后直接保存工程并启动 MP4，不代表 EXR、色彩管理、批渲染和渲染层通道等价。ProRes 当前不含短片混音。 |
| 扩展、实时动画 | Lua、控制器输入、面部跟踪和动作录制到时间轴 | 暂不对齐。Animuse 的 LLM 能力是受约束的编辑与编排，不是可执行脚本或实时面捕。 |
| AI 分镜与直出 | 此处不是 Moho 的对等功能 | Animuse 接受云端、受支持设备的端侧模型、外部 JSON 和离线模板。模型建议景别、动作、角色角度、时机、表演和声音风格；编辑器严格校验和编译成时间轴，用户仍拥有资产与工程。 |

手册关键章节：[§5.12 智能骨骼](https://manual.lostmarble.com/app/page/1IVCfA8Qu6XnErj5c6y4T2yBy0FdJ5fWrgnVehhGhDj8?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)、[§5.16 维特鲁威骨骼](https://manual.lostmarble.com/app/page/1QO2dJGWUybmllOijA2WOQv7OCAQvkPJb0ZHCooLB27I?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)、[§7.01 相机工具](https://manual.lostmarble.com/app/page/1Xd70Bmhf8aIkOuBmvv_-_JY4xA5Oz2FDJ1jN7iHubjI?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)、[§10.11 引用图层](https://manual.lostmarble.com/app/page/1J1cc6oaZrOnrEX5Z2v-lDMagrvjpTO34T1p7im682Is?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)、[§17.02 动作](https://manual.lostmarble.com/app/page/1pvZqgdUS33LE1epBuzPOQN2wQJvE2ij2BciaXfVnrZs?p=1UxA8Gi5DttJku9AmFlSpO0gJw4U9flX3)。附录的行数不是独立功能总量，不以行数或百分比宣称完成度。

## 用一条短片验收，而不是数菜单

1. **表演**：走跑镜头有脚下接触，二级表演在对应镜头发生，嘴型不被表演覆盖。人物轮廓、表情和动机能在真实播放中看清。
2. **连续性**：保持建筑地标、屏幕方向和明暗关系；同一地点的切镜不把世界重搭成另一处。
3. **可编辑**：动作、分镜、相机和环境仍为工程内容，重开工程包能播放，局部修改可撤销。
4. **声音**：配乐风格随同一部短片的基调，不跨镜误启用不同场地；系统旁白和小米 MiMo 的开关由用户决定。MiMo 配音仍需确认。
5. **导出**：回放 MP4，核对尺寸、精确帧数、无掉帧与音轨；检查取消/失败时工程仍在。不通过测量即可证明的审美与真机交付，分别记录。
6. **AI 真实性**：离线模板、模拟模型响应、真实 LLM、iPhone 原生导出是四项不同的测试。模拟响应必须走同样的请求解包、验证和工程编译；手工分镜走真实渲染链不等于线上大模型已验收。

## 本轮进入方式

- 「AI 短片 → 分镜预览」在镜头动作上叠加「表演节拍」，选前／中／后段。可从「剪辑检查」选回镜头，核对走跑特写、运动方向、镜头覆盖和长台词；建议不会偷偷改稿或阻止创作。
- 打开「原创配乐与环境声」后可选声音风格，并试听所选镜头最多 4 秒的本机混音；不会自动开启旁白或消耗 API 额度。「创建后立即导出高画质 MP4」默认为关；启用后要显式点「创建并导出」。程序先提交并保存可编辑工程，再按工程帧率启动现有原生编码器。仍可从分享按钮拿到文件，未经用户操作不会写相册或外发。
- 旧分镜可以省略 `acting`、`actingTiming` 和 `scoreStyle`。任何分镜不能用 JSON 自行开启付费配音、发布、访问文件或触发导出。

**未达等价项优先顺序**：可复用角色角度／变形与约束 → 跨镜共享资产和更深的镜头系统 → 原生逐帧手绘／合成 → 色彩管理、批量输出和长片组织。发布前还需在 iPhone 上测试 Apple 模型、配音、Metal 回放、取消和有声原生导出。

## 复测

Linux/macOS 上可运行 `bash Tests/run-studio-regressions.sh` 做确定性回归；分镜模拟走真实请求解包和工程编译，不访问真实模型。另可运行 `bash Examples/Studio/make-studio.sh` 重出《有船回港》的项目包、HTML 和有声 MP4。此方式使用浏览器动画导出数据，由 headless 渲染和 FFmpeg 编码；不是 iPhone 原生编码器。Xcode 可用时，再运行 `ShortFilmUITests.testExplicitShortFilmMP4Delivery` 等 iOS 用例，并用真实服务与真机补全验收。
