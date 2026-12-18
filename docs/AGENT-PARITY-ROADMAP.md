# Animuse / Moho Pro 14.5.1 — Agent 与对齐验收计划

基准：当前 editing/phone-polish 分支的 MOHO-PARITY.md（143 项专业工作流 + 11 项 AI）。本轮没有改变该矩阵的状态，不以增加入口宣称 Moho 对齐。

## 本轮实现（待编译）

- Agent 需要用户配置支持工具调用的模型 API，由模型理解目标、规划并选工具。Animuse 在本机执行、核对及提交。缺少 API 配置不自动降级为固定编辑；发送「查看本机指令」可查看另行明确选择的离线快捷方式。
- 现有编辑目录动态搜索、分页、参数契约、工程数值检查；模型可逐次调用，读取实际原生结果并修正。
- 每次只允许一个已描述、经过现有参数和请求范围验证的可编辑操作。临时项目副本；每步通过原生校验，失败可修正同一工具。完成后需复查工程，整轮一次提交与撤销；取消、预算超限或未完成不提交。
- 预算：24 次模型调用、8 个成功编辑、240 秒；需进一步验证真实服务、成本、设备性能及实际视觉质量。尚不包含逐像素视觉 Agent。
- 不发送原始素材、文件路径或密钥；项目标签经过限制。外部文件、付费、设备录制、分享和发布仍使用各自授权。删除/模板替换/解除外部媒体不进入该自动编辑路径。
- 通用 Agent 尚只接入可预演编辑契约，不代表所有面板、设备、导出和跨项目命令都能自动执行。既有导演、离线和手动工具通路保留。

## 待完成与验收

每条局部/待验项必须独立关闭：原生编辑、保存重开、输出验证、手动入口、Agent 实际工具回执、真机测试。不得将仅可打开面板标为自动执行。下表按既有账本保留状态，不是新增完成声明。

| ID | 能力 | 当前状态 |
|---|---|---|
| D04 | 点群缩放、旋转、斜切与透视 | 局部 |
| D09 | 逐点颜色、宽度曲线和随机线宽 | 局部 |
| D10 | 图形笔、橡皮、笔刷纹理与分类† | 局部 |
| D15 | 填色桶：连接、补缝、可见层描摹、重着色† | 局部 |
| D19 | 形状实时布尔、软融合与空心描边† | 局部 |
| R04 | 目标骨动画及重定目标 | 局部 |
| R05 | 骨骼重设父级动画、跳过 IK | 局部 |
| R06 | 针骨、偏移绑定、连笔建链 | 局部 |
| R10 | 自定义三角网格及四边形变形 | 局部 |
| R13 | 智能骨骼驱动其他属性 | 局部 |
| R17 | 骨骼惯性、风、地面、互碰 | 局部 |
| R18 | 布料和撕裂 | 局部 |
| R19 | 单图、分件图自动搭骨架 | 局部 |
| L09 | 蒙版及裁剪 | 局部 |
| L13 | 专用骨骼层、音频层、视频层、注记层与 3D 层 | 局部 |
| L17 | 外部媒体实时重载、跨机器源路径 | 局部 |
| L18 | 照片导入、去背景 | 待验 |
| L19 | 分层 Photoshop 导入 | 局部 |
| L21 | 动态 SVG 转轨道 | 局部 |
| L22 | 视频导入参考与图片序列 | 局部 |
| L23 | 视频/序列运动跟踪与人脸骨架重建† | 局部 |
| T06 | 推帧、缩放时间、插入空档 | 局部 |
| C02 | 摄影机滚转、俯仰、偏航与环绕 | 局部 |
| C06 | 焦点转移、景深 | 局部 |
| C07 | 二维图层转成立体几何、挤出、物体导入 | 局部 |
| C10 | 多视图、立体左右眼与轨道视窗 | 局部 |
| C11 | 画布手势、观察与回正 | 待验 |
| C12 | 真实快门运动模糊、全片胶片颗粒 | 局部 |
| S01 | 导入声音、录音、波形同步回放 | 待验 |
| S03 | 按照发音配口型 | 待验 |
| S06 | 系统朗读与小米 MiMo TTS | 待验 |
| S07 | 麦克风实时驱动任意智能骨骼† | 待验 |
| S08 | 实时头部、眼口捕捉† | 待验 |
| S09 | 游戏手柄按钮和摇杆映射动作† | 待验 |
| S10 | 实时多角色录制、分层回放和虚拟摄像头† | 局部 |
| O01 | MP4/H.264 与可选原声† | 待验 |
| O02 | 带透明通道的 MOV | 待验 |
| O03 | 透明 PNG 逐帧序列 | 待验 |
| O07 | 独立 SVG、SVG 序列、变宽笔触导出† | 局部 |
| O09 | EXR 读写、浮点与色彩空间选择† | 局部 |
| O10 | PNG 色彩配置、跨设备管理† | 局部 |
| O11 | 立体、广播制式和分通道渲染 | 局部 |
| O12 | OBJ、glTF、FBX 与引擎资产 | 局部 |
| O13 | 批量视频、队列状态与重试† | 待验 |
| O14 | 按顺序合成多段视频 | 待验 |
| O15 | 批量图像、独立进程、命令行渲染 | 局部 |
| O16 | 渲染缓存与硬件加速 | 局部 |
| O17 | 保存结果、系统分享和取消 | 待验 |
| W03 | iPad 多窗口 | 待验 |
| W04 | iCloud 导入、上传及同步 | 待验 |
| W06 | 原生 .moho 项目双向无损交接 | 局部 |
| W07 | 素材模板及角色向导 | 局部 |
| W08 | 多人库、权限、在线协作和审片版本 | 局部 |
| W10 | 用户脚本、工具扩展及自动化 | 局部 |
| W11 | 摄像头/游戏控制器等硬件路由† | 待验 |
| W12 | 复杂角色、多引用、大文件的性能† | 待验 |
| A02 | 云端规划 | 待验 |
| A03 | 设备端系统模型 | 待验 |
| A05 | 对话：发现和执行专业编辑命令 | 局部 |
| A07 | 叠加表演和节奏 | 局部 |
| A08 | 审片与剪辑提示 | 局部 |
| A09 | 模型重写任意工程、自动发布 | 缺项 |
| A10 | “创建并导出”原生链路 | 待验 |
| A11 | 只凭提示词生成任意角色及电影级视频 | 缺项 |

## 优先顺序

1. P0: 真机基本命令、模型连通性、分屏/主题、保存和撤销；通用 Agent 的协议回放和失败原子性。
2. P1: 矢量拓扑与联动填色、智能骨通用属性驱动、IK/网格和多级蒙版；添加同一原生契约、检查工具、可编辑工程样例。
3. P2: Moho/PSD/游戏引擎资产、浮点渲染和长片；用真实 Moho、目标引擎及原生像素和媒体解码核对。
4. P3: 实时表演、设备输入、可分享角色、Agent 分镜/绘制/绑定/动画/检查/导出一体化；外部授权只在必要边界触发。

所有阶段保持手机界面上下分屏、独立开发分支，用户明确要求后再构建 IPA。

## 本轮 R13 增量

六个实时图层效果通道已接入原生 smart_channel、拨杆 UI、Metal 与 SVG/HTML 求值。仅独立未绑骨的矢量/图片/文字层；其余智能骨属性与真机验证仍未关闭。Agent 工具说明支持逐页读取，不再截断长契约。未运行编译或设备验收，矩阵状态保持不变。

## D04 增量：跨形状统一仿射

新增同层多个完整矢量形状的共享支点缩放、旋转、斜切、平移，基准稿或当前形状帧，保留拓扑、控制柄和原关键帧。原生点群面板新增多形状选取，AI 使用 point_group 的 from=-1（switchTo 为形状编号列表；空值=全部），例如「点群 角色 全部形状 缩放 1.2,1.2」。部分选取含焊接点的画稿拒绝，跨形状透视及任意跨形状节点子集仍待实现。本轮新增数值、原子性与回读测试，未执行编译验收。

## Agent 几何观察增量

新增 inspect_geometry：对唯一矢量层分页返回形状和命令索引、锚点/贝塞尔控制柄实际局部坐标。inspect_project 同时返回安全名称对应 UUID，用于重复命名区分；敏感标签不返回 UUID。工具不传递完整工程、素材或文件路径。原生数值读回不等于视觉审片，待编译与真实模型验收。

## D04 增量：跨形状统一透视

原有多形状统一仿射扩展为统一四角透视：所有选中的完整形状共享同一个源矩形和单应变换；有理贝塞尔曲线复用原有误差界自适应分割，全层共享节点预算，原稿和历史形状键同步精确分割；一次事务提交。手动点群工具及 point_perspective from=-1 共用该实现。任意跨形状部分锚点组合仍未实现，选区存在跨形状焊接节点时保守拒绝部分形状操作。新增几何、历史帧、拒绝与回读测试，未执行编译或真机验收。

## Agent 时间采样增量

inspect_geometry 增加绝对片段时间（秒），shape=-2 分页读取形状键时间、缓动和 hold，shape=-1 列出该时刻形状，非负编号读取该时间的原稿局部坐标。拒绝超出片段范围的时间。新增指定时间点读回及只读测试。当前不是最终渲染后的骨骼/镜头坐标，也不是图像审片；仍待编译和真实模型验收。

## D04 增量：跨形状任意锚点

点群面板新增跨形状锚点选择、框选、反选、统一仿射与四角透视。原生编辑按形状/命令索引识别点，自动扩展闭合重复端点和显式焊接结点；只移动选中锚点及其所属控制柄，完整入选曲段复用已有误差界细分及历史帧重排。AI 使用 point_group / point_perspective 的 from=-2、switchTo="0:1,2:4"。空的 AI 选区拒绝，不会误变换全部。新增局部节点、闭合缝、控制柄、无效索引及回读测试。待编译和真机验证；复杂绑定、动态笔锋等需拓扑重排的组合仍保守拒绝。

## D09 增量：已动画笔锋的弧长补点

逐点颜色/宽度/透明度工具不再一律拒绝已有笔锋关键帧的路径。精确重映射旧端点记录与隐藏线段，新增锚点按原稿弧长在两端点的已有时间并集生成笔锋样本，保留形状关键帧 ID/时间、笔锋动画时间和遮挡边。颜色使用既有 8-bit sRGB 插值；变形过程中的弧长变化、带随机动态笔锋和绑定拓扑仍有限制，不宣称像素无损。现有手动/AI pressureKnots 接口自动复用。添加关键帧/隐藏边/回读测试，未运行编译或真机验收。

新增 Agent inspect_ink：按绝对时间及页码读取指定矢量形状的源笔锋颜色、宽度、隐藏边、书写范围、笔宽倍率、流向及噪声设置，用于编辑前后数值核对，不代表最终渲染像素。新增只读测试，未运行。

## D10 增量：64 格图像印章与 Agent 压感落笔

图片印章手动采样扩展到 64 格，保留原始比例及 8-bit 透明度/原色，连续同色矩形合并策略和 8192 命令笔迹预算不变。较复杂 64 格印章仍可能拒绝，需降低采样格数。增加 brush_stroke 原生专业编辑契约，模型提交 1–128 个世界坐标与压力样本，支持融合笔、压感线、扁锋、粉彩、干刷、叶片、星芒、8×8 自绘印章，复用 VectorBrush.apply 的图层变换、画格和事务验证。未接入 AI 图片素材采样及橡皮删除授权；非 Moho 原厂笔刷库兼容。增加预设回读、64格覆盖和 AI 数值校验测试，未运行编译或真机验收。

## D15 增量：凹轮廓与多段共线联动填色

联动区域支持简单直边凹多边形，以及 2–130 条路径命令的共线顺序分割线；仍须恰好两次穿过轮廓。保留原角色、色槽与节点关键帧格式，原生/导出共用求值。自交、回折、非共线分割线及多区域歧义帧拒绝或暂隐。任意凹贝塞尔、多条相交曲线与跨层动态填色仍未实现。新增凹形双侧填色、节点动画、折线暂隐与回读测试，未编译验收。

Agent 新增 inspect_bucket：指定时间及局部坐标检查联动源槽、色块生成状态、命令数和实际原生实色命中，区分未命中/描边附近、保护样式与不可用。更新专业工具契约及发现说明。该检查不是最终像素、遮罩或跨层可见性分析；新增有效帧与折线暂隐的只读测试，未运行。

## D19 增量：复合贝塞尔液态运算路径

新增 liquid_path 结构化原生编辑：绝对局部 M/L/Q/C/Z 路径语法，多闭合轮廓和反向内孔，支持合并、相减、相交、融合、裁剪及保留笔触裁剪。严格完整解析，保留源控制柄，拒绝资源、外部文件、未闭合填充和超预算；透明填充加笔触的 clip_ink 支持开口贝塞尔。原生液态面板新增复合圆环（反向内轮廓），可调整既有运算关系。旧工程格式不变；已存在形状键/权重时仍拒绝新增拓扑。新增解析、复合路径、开放笔迹、事务与回读测试，未运行编译或真机验收。

Agent 新增 inspect_liquid：指定时间及源形状编号求值完整运算组，返回当前融合/接缝半径、源范围、有效轮廓数、命令数、实际局部轮廓边界。分组索引基于源路径，避免保留笔触展开后索引偏移；不是最终屏幕像素或蒙皮后的轮廓。新增完全相减/移动后恢复的数值测试，未运行。

## R04 增量：双段多目标 IK 与真实求解回读

显式多目标链从 3–16 扩展到 2–16 段；两段手臂和腿可沿用独立目标、权重过渡、FK/IK 混合与关节限制，旧解析双骨 IK 保留。手动面板、ik_chain 工具和工程验证同步扩展。Agent 新增 inspect_ik，按绝对时间读取原生 Pose 的骨末端、加权目标、世界像素残差、参与手柄及权重。新用例覆盖双段链、多目标过渡、回读及只读观察。任意重叠约束图仍不支持；未运行编译或真机验收。

## R05 增量：同帧原子父级交接

新增 IK.parentCuts 同时提交 1–16 根骨骼的新父级，统一事件时间，验证最终图（包含后续切换）后以同一个切换前 Pose 重算受影响键。支持原本逐根执行会产生中间循环的父子反转；真正循环仍拒绝，保留绑定矩阵和已有内部 IK 链约束。手动父级面板支持两根同步交接，AI bone_parent shape=batch 支持 2–16 个显式 UUID 映射。新增姿态连续性、循环拒绝、AI 事务和工程回读用例，尚未编译验收。任意内部 IK 链换父及连续父级混合仍未完成。

## R06 增量：针骨绑定中心与 Agent 原生控制

新增针骨 rest-space 重新定位与半径事务，保留位移关键帧、重算旧式权重或叠加针场的作用中心，绝对位置随新中心偏移；不改当前帧姿态。手动半径面板新增中心数值输入；AI local_pin 支持 create/move/radius/center，复用原生编辑，禁止删除。仍限制独立针骨、单图层绑定、已有网格/逐点绑定/复杂效果组合；针数与骨数预算不变。新增回读、位移键保留及拒绝测试，未执行编译验收。

## R10 增量：自定义内部三角拓扑与 Agent 网格观察

新增归一化内部顶点及显式三角索引创建入口，固定四角矩形外边界，最多512顶点/1024面，利用原有拓扑与姿态验证；拒绝缺面、重复面、翻面、越界索引及替换已有动画网格。手动面板提供文本拓扑预览及事务写入，AI cage_topology 创建（受工具参数长度限制）。inspect_cage 分页读取源顶点、面索引、当前关键控制坐标及骨骼作用后的实际网格坐标。复用现有矢量/PNG变形，不引入外部文件；仍不支持任意非矩形边界、孔洞、导入 Moho 原始拓扑或带动画网格重拓扑。新增控制点、非法拓扑、拒绝替换与工程回读测试，未执行编译验收。


## Agent 原生 Moho 交换预检增量

通用工具模型新增 `inspect_moho_exchange(page)`：直接复用 `MohoPreflight.inspect` 对当前临时工程的实际检查，每页最多 8 条原生风险代码、级别及计数，分别统计省略、近似、限制。目录 `inspect.moho` 提示对应读取工具。此工具不读取外部文件、素材内容、原件指纹，不确认导出；结果不能当作编辑成功证据或桌面 Moho 通过证明。新增原生回执及非法页码/路径回归用例，尚未运行完整工程测试。此增量不关闭 Moho 交换缺口。


## 通用 Agent 显式只读检查模式

`Agent：只读检查：检查当前工程的 Moho 交换风险、骨架和时间轴`（也支持英文 `Agent: read-only audit:`）。自由描述的审计仍需配置支持工具调用的模型 API，由本机 Agent 执行；仅暴露已有数值检查、发现、契约和预检，以及 `finish_inspection`。原生 Stage 再次阻止编辑、导出审批、面板操作和普通编辑完成。成功的原生数据回执才可完成审计；目录发现不算证据。报告区分实际调用记录和模型解读，原工程保持不变，不把数值检查当作像素审片。新增只读权限、证据、完成及不变性回归，未运行完整工程测试。

### Native audit evidence retention

Read-only Agent reports retain successful native JSON receipts in call order, separately from model interpretation. Each receipt is limited to 2048 bytes and the list to the existing 24-call budget. A session that exhausts its call budget without finishing reports incomplete status while retaining collected evidence. These are structural measurements, not rendered-pixel or desktop Moho verification.

Scene inspection exposes the exact frame-rate numerator and denominator, frame count, zero-based last frame and native SMPTE last-frame timecode. The legacy fps field remains nominal for compatibility; Agent frame calculations must use the rational clock. This does not change the story generator's fixed 24 fps production clock.

`inspect_frame_address(frame)` resolves a zero-based existing picture to native start and exclusive end seconds, SMPTE timecode and rational rate. It is available in read-only audits, never moves the playhead and cannot satisfy edit verification. Out-of-range frames are rejected rather than clamped.

`inspect_bone_motion` samples up to eight consecutive existing frames using the native rational clock and evaluated Pose, reporting active state and world head/tail coordinates. It is a diagnostic only, not a substitute for specialized contact/transition verification or rendered review.

Bone motion inspection also reports head/tail traveled distance, peak speed and peak finite-difference acceleration in native stage units and seconds. Inactive frames break derivative continuity; insufficient samples omit unavailable metrics. No artistic pass/fail threshold is inferred.

Motion peak diagnostics include absolute zero-based end-frame addresses: speed spans the preceding frame and acceleration spans the preceding two frames. Equal peaks select the earliest valid sample. Zero motion retains a valid address; missing samples do not. Nonfinite derivatives are rejected before aggregation.

`inspect_bone_motion_limits` compares one evaluated endpoint against explicit positive finite speed and acceleration limits over 3–8 frames. Reports outside limits for observed violations, within limits only for a complete derivative window, otherwise insufficient evidence. Peak frame addresses are in metrics. It does not choose artistic thresholds or repair keys.

Motion limit receipts now enumerate every violating speed and acceleration end-frame in the sampled window, not only the peak. Speed intervals span one preceding frame, acceleration intervals span two; inactive gaps never generate violations. Equality remains within the explicit limit.

Native CurveStudio explicit Bezier handle and easing edits clear the selected key's previous procedural segment motion, preventing a stale smooth/noise/cycle override from surviving a replacement interpolation. Unselected keys remain untouched. Regression fixtures cover smooth-to-Bezier and smooth-to-linear replacement.

Native CurveStudio transform canonicalizes near-integral frame timestamps through FrameClock.seconds rather than division by the floating rate. Intentional subframe edits remain unquantized. Regression cases cover all three supported fractional production rates.

Explicit non-Bezier easing clears obsolete control points; switching back to Bezier initializes standard handles rather than resurrecting an old curve. Regression covers the round trip and uses a rate-relative three-frame displacement for fractional clock fixtures.

Native CurveStudio now provides an atomic smoothValues operation for selected authored scalar interior keys. Time-weighted neighbor chords use the original track snapshot; strength is (0,1], key times and identities remain unchanged, endpoints are skipped, and locked or procedural tracks are rejected. This is a core editing primitive, not yet exposed as a new Agent or UI operation. Regression fixtures cover simultaneous edits and rollback on invalid strength.

Selected-key value smoothing is now exposed in the native Curve Studio panel with an explicit strength field and draft preview. CurveSession uses its existing transactional history for undo/redo; the original document is unchanged until Apply. Tests cover draft equivalence, undo/redo and invalid input rollback. Agent registration is still pending.

Reviewed native curve_transform now supports smoothValues on explicit 曲线组数值平滑 GROUP FROM到TO秒 强度 S commands. Uses the saved group and exact range/strength, strict argument projection, private draft, review and the existing Agent literal-action gate. No autonomous threshold selection or automatic retry is claimed. Group regression checks cover core equivalence and invalid strength rollback.

Agent explicit value smoothing now requires inspect_curve_smoothing after staging. The native tool replays the literal requested operation on the original project and compares the entire result to the staged project, rejecting mismatches and missing edits. Generic inspection cannot substitute for this proof; finish and seal require the exact receipt. This is deterministic authored-project verification, not an independent world-space or rendered-quality assessment. Negative regression checks cover pre-edit proof and premature completion.

Agent `inspect_bone_motion_comparison` compares original and staged world-space bone endpoint motion over the same 3–8 frames and unchanged rational frame rate. Complete finite derivative coverage is required to classify improved, regressed, mixed or unchanged peak speed/acceleration; incomplete data remains insufficient. This optional comparison cannot substitute for exact authored smoothing proof, and does not automatically approve or reject an artistic edit. Tests cover the numeric classification and pre-edit rejection.

Explicit curve smoothing may append `；运动验收 BONE head|tail FIRST COUNT` (bone name without spaces or UUID, zero-based FIRST, COUNT 3–8). Agent requires an improved original/staged peak comparison for exactly that address plus deterministic authored replay before finish/seal; mixed, unchanged, regressed or insufficient data cannot satisfy the gate. Malformed claimed suffix blocks the edit. A blocked run discards the private draft. This opt-in gate does not guarantee artistic improvement or select repair ranges autonomously. Parser and premature completion regression cases added.

Explicit automatic smoothing uses `曲线组数值平滑 GROUP FROM到TO秒 强度 自动；运动验收 BONE head|tail FIRST COUNT`. The Agent must call inspect_curve_smoothing_candidates before applying the chosen strength. Four independent native candidate copies (0.25, 0.5, 0.75, 1.0) are evaluated on the exact original/staged endpoint window. Only improved candidates qualify; rank by peak acceleration, then peak speed, then smallest strength (iteration order). No candidate changes the current draft. Without a winner, no literal edit can be prepared. Existing authored replay and motion acceptance gates still apply. Parser and invalid group checks added; no full integration test yet.

Optional explicit motion acceptance suffix `偏差上限 N` (finite nonnegative stage units) adds a corresponding sampled endpoint maximum-position-deviation constraint. Candidate selection and final Agent acceptance both enforce this limit; missing trajectory data cannot satisfy it. Without an explicit suffix there is no trajectory cap. This protects only the requested endpoint and sampled frames, not full pose or off-window motion. Added parser and deviation regression checks.

Motion acceptance optionally appends `保护骨骼 A,B` after `偏差上限 N`, for 1–4 exact bone names without spaces or UUIDs. Candidate evaluation and final native comparison require both evaluated endpoints of every protected bone within the same deviation limit across every requested sample. Missing, ambiguous, duplicate identity, inactive, nonfinite or absent endpoints cannot pass. This is a bounded multi-bone preservation constraint, not whole-body retargeting. Added parser regression checks; full native integration verification pending.

Added a native Agent stage integration fixture for automatic smoothing: a three-frame root translation spike, independent protected bone, bounded trajectory deviation, exact tool contract discovery, rejected substituted strength, actual draft edit, required replay and motion acceptance, final seal, and no-winner case. The fixture is wired into the existing host suite; execution on the Apple build environment remains pending.

Added read-only `inspect_bone_motion_scan` for 3–120 consecutive frames, explicit positive speed/acceleration thresholds, compact violation counts and strongest normalized peak. Recommends a contiguous 3–8-frame window only when actual derivative samples and neighboring active frames support it. No repair or approval is implied, and the existing exact smoothing/acceptance workflow remains separate. Added late-peak, quiet-motion and inactive-gap regression cases.

## 自然语言剧情交付入口增量

扩展已有剧情成片语法，支持「请把下面的剧情直接生成一部影视级动画短片」后换行正文，以及「帮我制作一段电影级的2D动画视频，剧情如下：」等肯定交付请求。复用原有剧情解析、对白、显式片长、离线和预演限制，不扩大裸剧情、教程、分镜或素材编辑的成片授权。增加 FilmAgentTests 路由和时长回归。独立 Swift 正则用例已验证；完整工程、模型、渲染和真机仍待验，不改变 Moho 对齐状态或影视质量声明。

## Agent 运镜连续帧检查增量

新增 inspect_camera_motion(first_frame,count)：以项目真实有理帧时钟逐帧读取 3–120 个已存在画格的 Pose.camera，分别计算相机中心位移速度/加速度和 log2 变焦档位的变化速度/加速度，返回峰值绝对末帧、首末位置、变焦范围及多平面帧数。复用原生运动统计，拒绝非有限参数、非法帧窗、额外字段；支持只读检查，不满足编辑封存门槛，不读取外部资源。此结果不代表像素运动、3D 光学或审片通过。新增有理帧率、数值读回、非法输入与只读事务回归；尚未执行完整工程编译和真机验收。

## 剧情逐镜小数秒精确时钟增量

逐镜时长增加 1.5秒、2.5秒、2秒 等自然写法、全角数字与每项重复单位，使用整数分子/分母转换 24 fps 帧数，不舍入、不混用单位。每镜至少24帧、3–24镜、总长6–60整秒的现有约束保留；不落在画格上的小数须使用精确帧数。增加分镜时钟、Agent路由及非法输入回归；Linux 独立 Swift 解析验证通过（6种有效、8种无效时钟），完整工程和成片验收未运行。未提升 Moho 对齐评级。

## Agent 连续帧构图检查增量

新增 `inspect_layer_framing(target,first_frame,count,safe_margin_px)`：在原生有理帧时钟下逐帧评估可绘制图层的二维静态边界代理，区分完全在安全画框内、部分越界、完全越界、隐藏和不可用，给出各类别首帧、最严重画格和越界面积比例。拒绝非法窗口、边距及额外字段；多平面投影不推断覆盖；不替代骨骼变形、遮挡及最终像素验证。Agent 可在调整机位或主体前后比较同一窗口；该工具只读，不能作为编辑验收凭据。Linux 独立 Swift 几何检查 8 例通过，新增项目级回归用例尚待完整工程执行。不提升 Moho 对齐评级。

## 成片逐帧入镜与对白摄影机事务

DirectorStage 原生角色入镜门槛从每镜首中末三帧改为检查全部画格（最多1440帧），使用项目帧时钟、画布尺寸及实际求值变换，明确报告首次缺席的镜号、帧号和角色。仍是可绘制边界代理，不是像素审片。对白自动全景改用候选 Project，先验证时钟、镜头边界、口型档位和活动区间，再验证未调整镜头的逐帧摄影机轨道值及口型入镜，全部通过才替换原工程；失败不留下半改摄影机。增加中途出镜、正常入镜、非法口型及倒序镜头回归；本次未执行完整工程编译或成片回归。完整 Moho 对齐未验收。

## C02 / Agent 单镜精确构图增量

在已有受硬切保护的平面单镜工具 `shot_reframe` 增加 compose（指定中心和倍率整镜固定）及 path（明确起止中心和倍率）；复用原生曲线分段及编辑事务，保留关键帧 ID、标签、时间和邻镜子帧，拒绝越界机位、缺失参数和与原请求不一致的模型动作。工具发现/严格参数解码同步加入新模式。新增本地命令、模型契约、原生曲线子帧及 Agent 前置读回测试；完整工程尚未执行。不是完整3D摄像机对齐或自动构图返修。


## Agent 多主体安全构图增量

扩展 `shot_reframe / fit`：明确指定 1–4 个唯一可绘制图层（名称或 UUID，逗号分隔），每镜最多 120 帧。每帧仅构建一次原生 Pose，逐主体检查有效透明度及变换后的静态边界，再求所有主体所有画格的共同安全构图。候选机位保持画布内，明确拒绝画布边缘无法达到指定像素边距的情形。Agent 读回增加主体数与按请求顺序的逐主体越界帧数，不发送图层名称；任一主体隐藏、身份重复、不可求值或候选复检失败均不修改。保留原有单主体模式、硬切保护和审核事务。新增双主体、重复身份、非法列表、隐藏、边缘与 Agent 精确参数回归用例。完整工程及真机验收未执行；不等同于角色组自动识别或最终像素审片。


## Agent 角色组安全构图增量

`shot_reframe / fit` 扩展到明确指定的普通组或切换组（1–4 个根目标、总计最多 64 个可绘制叶图层、每根最多 256 个后代、120 帧）。通过 parentID 层级和原生 Pose 有效透明度，逐帧合并每个根的可见后代边界；隐藏后代、未激活切换绘图不纳入，但明确指定的单图层或整个根在任意画格缺席即拒绝。禁止组与子层重复选取、重叠根及空组。保持原有硬切保护、共同安全框和候选复检。Agent 增加每根叶层数量和组标志，不发送后代名称。新增嵌套切换、隐藏根、切换至越界绘图、重复选取与回执回归用例；完整工程未编译执行。边界仍为变换后的静态代理，不代表实际蒙皮、切换插值形状、遮挡或渲染像素。


## Agent 构图求值几何增量

自动构图与 inspect_layer_framing 共用原生求值几何边界：矢量使用 VectorPointPose.renderedArt 后应用图层世界变换，覆盖骨骼、节点关键帧、Smart Bone 形状修正、切换插值及可求值路径；图片/弯曲文字使用 CurverImageGrid，单骨非网格图片/文字包含刚性绑定偏移。粒子、不可求值几何、空绘图、超出几何预算及多平面投影不提供成功凭据。只读检查若部分帧隐藏，不再将剩余在框帧当作完整通过。新增骨骼位移导致出框、自动返修及只读同源几何用例。几何边界仍不是实际像素、遮挡、图层特效、纹理网格或渲染质量证明；完整工程编译与真机验收未执行。


## Agent 动态跟拍增量

新增 `shot_reframe / follow`（「单镜构图 第2镜 自动跟拍 Actor 边距20」）：1–4 个明确主体，最多 240 帧且叶层×帧数≤7680。通过逐帧求值边界求共同可行的固定倍率，再在横纵安全中心区间内进行反向可达性约束及正向选点；横纵速度分别限制为每秒 1.5 倍画布宽/高。仅重写已有同步、整帧相机键，保留全部 ID、时间、标签和硬切边界；使用线性分段，不插入额外键。候选必须经每个真实画格的原生几何覆盖复检，否则拒绝；不承诺所有可行轨迹都能被已有键表示，不代表加速度平滑或像素验收。Agent 回执同步区分 fit/follow，增加候选尾端机位，并沿用精确请求/编辑前后证明。新增固定机位不可行而动态跟拍可行、速度限制、关键帧身份、邻镜及 Agent 回归。完整工程、真机与成片验收未执行。


## Agent 平滑跟拍增量

新增明确指令「单镜构图 第2镜 平滑跟拍 Actor 边距20」(`smoothFollow`)；保留原 fit/follow 模式。沿用 240 帧、7680 叶层帧预算与既有同步整帧相机关键帧。相邻曲段共享速度切线，反向与停顿使用零切线，写入时间轴线性的单调三次 Bezier 曲线。对实际曲线用导数控制点凸包计算连续速度和加速度的保守上界，横纵分别不得超过每秒 1.5 倍画布尺寸及每秒² 8 倍尺寸；不通过则尝试较宽固定倍率，仍不通过即拒绝。候选须通过原生全部画格覆盖复检；Agent 前后回执提供 [横速度上界,横加速度上界,纵速度上界,纵加速度上界]，完成时同时要求几何和曲线验收。不承诺加速度连续或像素审片；未执行完整 Apple 工程与真机测试。


## 平滑跟拍直线可行域回退

保留已有 smoothFollow 与原生连续导数验收。新增有界直线可行域求解：对逐帧安全中心区间两两消元，求满足所有帧及速度上限的斜率区间，优先最小绝对速度，再取可行截距。现有主体中心候选在同倍率失败时，尝试双轴或单轴匀速/静止候选，最多四种组合；所有候选仍保持既有键时间、身份、切点，并经实际曲线采样、连续导数和原生几何复验。普通 follow 同步在候选返回前检查稀疏键插值覆盖。新增静止、匀速、反向不可行、速度超限、重复时钟及导数回归。完整 Xcode 工程、真机与成片验收未执行；不承诺任意非线性轨迹都有解。


## 导演成片与编辑器统一求值构图质检

- 将既有编辑器 2D 求值几何边界移入 Core 的 EvaluatedFraming，保持原 Agent 工具契约与原生调用。剧情导演逐帧角色入镜检查、对白口型画框检查改用同一求值边界，含矢量节点、骨骼及支持的图片网格变形；按组蒙版解析排除仅用于遮罩的成员。
- 保留近景的部分角色可见语义、对白跨镜例外与候选工程事务保护。无法证明可见时区分几何不可核对与确定出框，不以静态原稿冒充变形后的画面；此项仍不是像素遮挡或渲染审片。
- 新增骨骼单帧出框、骨骼移动口型触发拉远及保持原骨骼/图层的回归用例。完整 Xcode/真机及成片集成测试尚未执行。


## 对白构图最小拉远优先

- 在已有逐帧口型求值检查之后，按出框口型相对原摄影机中心的水平/垂直距离计算每镜头统一缩放上限。优先仅缩小既有独立线性/留格镜头的 zoom 曲线，保留原 x/y 运镜、关键帧身份、时间、标签和缓动及相对倍率变化。
- 每个候选镜头逐帧限制 zoom 不低于 1、不增加原倍率且不露出画布外；不可行时沿用既有全景返修。跨镜锁定保护、非目标帧不变验证及最终口型复检均保留，失败不写回工程。此为固定中心的保守统一倍率策略，不是全局构图最优化或像素级验收。
- 新增局部拉远、关键帧元数据、相对推镜和既有全景回退测试源码，尚未执行完整 Xcode/真机集成测试。


## 对白构图恒定机位偏移优先

- 对所有实际说话画格（包含原先未出框的口型）求恒定二维机位偏移交集，再叠加目标镜头全部画格的画布视口约束。优先尝试最接近零的可行偏移，仅改动独立普通相机中心关键帧的数值，保留原倍率、相对运镜和关键帧元数据；不可行则继续既有统一拉远或全景回退。
- 保持跨镜锁定、非目标镜头不变和最终逐帧口型复检，失败不写回。不是像素审片，也不保证所有未说话角色保持原构图。新增恒定偏移、相对横移保留和对侧说话画格阻止偏移的回归用例；完整 Xcode/真机测试尚未运行。


## 对白返修保留原入镜演员

- 原生导演交付路径传入按演员名称、根组层级及导演顺序精确核对的演员 UUID。对每个待返修镜头逐帧捕获原本入镜演员的一处有效几何交集证据，静默演员也纳入；不强行要求原来不在画面的演员出现。
- 平移候选若让原入镜演员的证据消失，继续尝试局部拉远或全景。全部调整后再次核对原入镜证据及原有对白、非目标镜头保护。失败不写回。保留近景“至少一处可见几何交集”语义，不承诺原画面可见比例、像素遮挡或美术质量。未知可见几何保守拒绝。非导演成片路径仍使用原对白检查范围。
- 修正进度界面把所有返修误报为全景的问题。新增静默演员阻止不安全平移的测试源码；完整工程编译、真机及集成测试尚未执行。


## 对白平移与拉远联合返修

- 在独立平移、独立统一拉远均不可行之后，加入最多 24 个统一倍率候选的降序搜索。每个候选同时求所有有效对白口型、原入镜演员证据以及整镜画布边界的恒定机位偏移交集，保留既有关键帧和相对运镜。不是连续全局最优化；有限搜索无解时沿用全景回退。
- 候选必须再次核对每个有效口型和演员证据；缓存本轮原入镜证据供最终检查，避免重复几何求值。原跨镜锁定、非目标镜头校验和事务失败保护保持不变。
- 新增单独平移和拉远均不可行但联合可行的回归测试，检查倍率、平移轨迹和关键帧身份。完整 Xcode/真机及成片集成测试尚未执行。


## 对白联合构图连续可行区间

- 将原 24 档倍率网格改为倒数倍率 r 的连续区间求解：每轴机位偏移上下界为 r 的仿射函数，消元得到所有上下界配对的线性约束。合并同斜率的重复约束，取横纵轴可行区间交集，优先最小 r（尽量保留原倍率）；不可编辑轴强制零偏移。仍只支持统一倍率与恒定偏移，不是任意轨迹的全局优化。
- 候选保留原关键帧，使用实际曲线再次核对画布、对白、原入镜演员和非目标镜头；数值误差或不可行时按既有安全回退。新增窄区间、矛盾区间及平行不可行约束回归。


## 对白返修最终整帧/子帧保护

- 新增最终独立摄影机验收：仅允许 x/y/zoom 三条曲线改变，非目标镜头及目标镜头边界之外的关键帧身份、标签、缓动、轨道元数据和其他工程内容保持原样。
- 每帧检查 0、1/4、1/2、3/4 四个时间点，非目标镜头采样完全一致，含切镜前的出镜间隔；目标镜头采样不得超出画布、不得放大原镜头或低于全景倍率。整帧额外通过原生 Pose 核对最终相机。仍为有限子帧采样，不代表任意时间或最终像素验证。
- 新增相邻镜头子帧泄漏、独立硬切、画布越界、关键帧身份、非相机内容和意外推近回归用例。完整工程和真机测试尚未执行。


## R04：Agent IK 连续画格残差检查

新增只读 `inspect_ik_range(target,first_frame,count,tolerance_px)`，按精确工程时钟逐帧（1–120）读取原生 Pose 的 IK 末端及当前加权目标；报告峰值及最早峰值帧、平均残差、超容差/缺失帧连续区间、混合影响范围和部分影响帧数。零/部分 IK 影响下的目标偏离仍是测量值，不是求解器故障或艺术失败判断。缺失目标不重新分配权重、不当作通过；有超限证据优先报告超限，否则缺失则证据不足。该工具不能满足编辑观察/验收门槛，不写工程，不代表像素或全身 IK 验证。新增原生求值、分数帧率、非法请求、缺失手柄与只读回归源码；未运行完整工程测试。


## 剧情直出入口及 IK 密集异常证据

- 剧情交付入口识别「根据一段剧情文字直出影视级视频：」「请把以下剧情文本，一键直出成片：」等明确肯定的交付头，沿用现有导演、对白、时钟与 Agent 路径。原分镜、否定指令和无明确交付边界的限制保持。新增入口正反例；不增加模型绘画、任意剧本理解或成片质量保证。
- `inspect_ik_range` 增加从 `first_frame` 开始的逐帧 `frame_states`（W=容差内，O=超差，M=缺失）。绝对区间数组超过 2048 字节回执预算时改用无损字符序列，保留统计与结论，不截断异常或将缺失判为通过。新增原生残差、全缺失与高帧号交替状态回归用例；仍是只读诊断，不是编辑或像素验收。
- 未运行完整工程、Apple 真机、Moho 对照或成片审片；矩阵状态不提升，不打包 IPA。


## 角色组逐帧构图检查与剧情总时钟

- `inspect_layer_framing` 接受普通组和切换组，按原生有效透明度及求值几何合并可见可绘制后代；最多 64 个叶层、256 个后代、7680 叶层帧。增加逐帧状态 I/C/O/H/U；全隐藏或几何未知不当作通过，拒绝多平面投影，不改变工程或编辑验收门槛。新增嵌套组、隐藏叶层及全隐藏组回归。
- 剧情正文未声明片长时，只按请求默认时长及分镜/对白估算，不再把人物等待等动作内部的秒数当整片时长；保留前置明确片长和逐镜时间表的优先级。不代表动作内部时长已被精确实现。
- 未执行完整工程及 Apple 真机测试，不提升矩阵状态，不打包 IPA。


## 智能骨标量轨 Agent 原生只读检查

- 新增 inspect_smart_channels（每页三轨）与 inspect_smart_channel（每页四档）：骨骼、图层、摄影机的现代 SmartChannelTrack；返回属性、形状/渐变色标范围、驱动 UUID、原生求值角度、同引擎 sampleDial 的加性贡献、正负档位、缓动、导入保持/贝塞尔/窗口与本次权重。无有效驱动不假定零度；不传原始素材或私有标签。
- 回执是已存档位及单轨采样贡献，不是最终属性、旧式 Smart Bone 动作、形状节点修正、像素验收或写入确认；只读诊断不满足 Agent 编辑观察门槛。新增负角分支、精确档位权重、只读模式及非法参数回归源码。
- 未执行完整 Xcode 工程/真机及 Moho 对照验收，不提升矩阵状态，不打包 IPA。


## 智能骨节点修形的原生 Agent 查询

- 新增 inspect_smart_shapes 和 inspect_smart_shape_point，按原生全局 PointEditing 索引定位锚点/手柄，分页读取驱动、正负档位、拓扑、稀疏位移、强度、缓动与插值权重；通过原生 sampleDial 和 smartOffsets 区分单轨贡献与所有驱动的叠加修形，报告蒙皮/摄影机前的实际局部修形坐标。
- 不把不存在的稀疏位移当成已存节点；驱动不可用时不假定零角；拓扑不匹配拒绝错误对应。只读诊断不满足编辑验收门槛。增加双驱动、负分支、强度、稀疏节点、权限及非法参数回归源码。
- 现有 smart_shape/smart_capture 原生写入仍保留；本轮不扩展写入授权、不宣称所有智能骨动作或像素验证完成。未运行完整 Apple 工程测试，不打包 IPA。


## 智能骨节点写入的专用验收门槛

- 对 smart_shape / smart_capture / smart_shape_remove，Agent 接收原生写入时独立重放同一请求及原有实时引用同步，对比整个候选工程；拒绝非请求变化。新增 inspect_smart_shape_stop 按图层、驱动、正负角度回读全部修形轨道的匹配结果，回执 verify_with 指向确切地址。通用工程检查、其他节点或相反角度不能封存该次编辑；未验证不允许下次写入或完成。
- 增加原生写入、通用检查拒绝、错误分支拒绝及准确回读后封存的回归源码。验收的是原稿修形数据，不是最终像素。尚未运行完整 Apple 编译/真机或 Moho 对照验收；不打包 IPA。


## 智能骨标量属性写入的专用验收

- 新增 inspect_smart_channel_stop，按实际目标、驱动、属性、正负角度及绘画范围精确读取已存档位，区分全层/形状/色标；返回实际值、缓动、保持与自定义曲线信息。普通 smart_channel / smart_channel_remove 执行后独立重放并对比整个候选工程，必须用准确回执验收后才允许继续编辑或完成。保留已有导入 Moho 位置及受保护摄影机模糊工作流的专用验收，不混用回执。
- 回归源码覆盖骨骼轴写入、错误轴/角度/普通工程读取拒绝、局部色彩档位删除及全层档位保留。验证已存数据，不代表最终像素或全属性 Moho 兼容。尚未运行完整 Apple 工程测试，不打包 IPA。


## 智能拨杆关键帧与动作录制的专用验收

- 新增 inspect_smart_driver_key / inspect_smart_record，普通转盘关键帧与动作录制必须使用确切原生回执验收，未验收不得继续写入或完成。转盘重放只匹配新增关键帧 UUID，保留旧键身份及元数据，并检查真实局部驱动角；动作录制独立重放新建/沿用驱动、全部候选工程及源动作保留，区分实际录制档位和既有同向档位。新建拨杆重放可使用候选的新 UUID，普通调用仍随机生成 UUID。保留原导入 Moho 旋转与特殊摄影机模糊验收。
- 回归源码覆盖新驱动录制、源动作保留、错误分支拒绝、初始中立键与新终点键、错误时间拒绝及准确回读后封存。未运行完整 Apple 工程/真机及 Moho 对照验收，不打包 IPA。


## 多末端 IK 联合诊断与返修前后比较

- 新增 inspect_ik_group_range / inspect_ik_group_comparison，明确指定 2–4 个唯一 IK 末端，同一原生姿态按项目精确帧钟采样；逐末端及全组保留状态，缺失不算通过，部分 FK/IK 权重单列。对比要求实际暂存编辑、相同帧钟及原末端 ID，以显式最小变化阈值分类残差改善/恶化/不变/缺失，同时报告目标与末端移动及权重变化。目标改变导致的残差降低不等于保持接触；诊断不满足编辑授权或像素验收门槛。
- 组范围支持 120 帧，对比支持 60 帧，兼顾 2KiB 安全回执。增加双末端、精确帧钟、缺失目标和重复末端的回归源码。尚未运行完整 Apple 编译及测试，不打包 IPA。


## 多末端原子锁地返修

- 新增原生 repairPlantGroup 及 Agent 精确命令 IK锁地修正 FIRST 其他 SECOND,THIRD 12到24帧 容差0.5；2–4 个独立全权重 IK 末端，各自保留原第一帧接触锚点。拒绝共享手柄、祖先链冲突、缺失数据及不合规轨道；一次草稿内逐链修正、整体逐帧复检原锚点和相邻帧，仅允许独占手柄 XY 变化，任一失败不发布。
- inspect_plant_group 接入 before/after 授权及写入回执。新增三链、已有合格链保留、第二链失败回滚、命令与只读检查测试源码。本轮不实现耦合全身求解或像素接触推断，未运行完整 Apple 工程测试，不打包 IPA。


## 多末端移动握持原子修正

- 扩展原生多末端修正到 2–4 条独立全权重 IK 链跟随同一独立矢量/图像道具的不同局部仿射锚点。每个末端使用明确的偏移，拒绝重复锚点、冲突链及不可达目标；仅手柄 XY 可变，逐帧验证原道具锚点与相邻帧，整体失败不发布。
- 新增 inspect_grip_group 与 IK握持修正 FIRST 其他 SECOND,THIRD 跟随 PROP 接触 -20,0 20,0 0,10 12到24帧 容差0.5 精确命令，接入 Agent 同一地址前后验收。共用 verifyGroupContact 原生证据，避免重新采样掩盖移动目标变化。新增三链、错误偏移、不可达回滚及 Agent 验收测试源码；尚未执行完整 Apple 工程测试，不打包 IPA。不代表身体碰撞或耦合全身 IK 求解。


## 角色间定向骨端接触返修

- 扩展原生 repairPlant 以明确的独立参考骨末端为移动接触目标，支持握手、牵手等已指定骨端的局部动作返修。禁止自引用、被修正链祖先依赖；仅独占 IK 手柄 XY 可变，逐帧比较原参考骨端、相邻帧和新末端，失败回滚。非耦合全身求解，不推断接触点或像素接触。
- 新增 inspect_bone_contact 与 IK握持修正 HandA 跟随骨端 HandB 12到24帧 容差0.5 精确命令，接入 Agent 原生前后验收及独立证据。增加参考轨迹保持、错误参考、不可达及依赖冲突回滚测试源码。完整 Apple 编译/测试未运行，不打包 IPA。


## 双向角色骨端接触原子返修

- 新增 repairMutualContact：两条明确、独立、全权重 IK 链按原工程每帧骨端中点共同移动。显式限移，拒绝共享手柄、祖先冲突、非线性手柄轨、不可达/超限结果；仅双方独占手柄 XY 可变，保留相邻帧。逐帧验收原中点、真实骨端距离和双方最大位移，任何失败整体回滚。不是共享关节或全身耦合求解。
- 新增精确命令 IK握持修正 HandA 双向 HandB 12到24帧 容差0.5 限移40，接入原有 inspect_bone_contact 前后验收与必填限移字段。新增双向中点、限移拒绝、第二链失败回滚及 Agent 验收测试源码。完整 Apple 工程测试未运行，不打包 IPA。


## 根骨支撑与双脚接触联合修正

- 新增 repairSupportContacts：显式左右支撑时段、原第一帧接触锚点在地面容差内、独立全权重双脚 IK 链且同属根骨。先在同一草稿修复漂移，再修根骨 X 支撑越界；独立验证原锚点、摆动脚端点、根骨高度、根骨和脚位移上限及相邻帧，任何失败回滚。仅允许根骨 X 和两个独占手柄 XY 变化。非物理质心或动态全身求解，不推断站姿或任意离地脚的落点。
- 在支撑参照修正精确命令新增 脚限移N 后缀，Agent 使用同一 inspect_support_balance 前后验收，增加原生联合修正、限移拒绝、第二链失败回滚及 Agent 回归源码。完整 Apple 工程测试未执行，不打包 IPA。


## 步态候选漂移原子返修

- 新增 repairGaitDrift / verifyGaitDrift，显式请求才允许根据已声明地面、速度、最短连续帧、漂移与限移参数冻结原几何候选时段并修复累计漂移。逐帧复检原候选锚点、候选边界及状态、未返修帧、摆动脚、相邻帧及最大位移；仅两独占 IK 手柄 XY 可变，失败整体回滚。拒绝共享关节、非全权重、缺失证据等情况。
- 新增 IK步态漂移修正 LEFT 右脚 RIGHT 6到24帧 地面160 地差1 速限20 最短3帧 容差0.5 限移20 精确命令，inspect_gait_candidates 增加 candidate_drift_status（仅候选累计漂移，非整体步态或物理接触）。Agent 必须同一地址前后验收。新增限移、摆动保护和错误阈值回执测试源码；完整 Apple 工程测试未运行，不打包 IPA。


## 剧情成片：内置侧身步态原生交付验收与原文补镜映射

- 成片最终可编辑工程在替换旧工程前，按原分镜帧钟、角色站位、连续行走接切及原生 ProfileStep 目标逐帧复检实际根图层与双脚图层变换；仅内置侧身角色，明确 0.005 舞台像素容差，缺失或错误脚点拒绝交付，报告演员帧/贴地样本/最大误差。不是渲染像素、任意骨架或物理质心验收；不自动修改未授权动画。
- 单句中镜/双句尾镜的补镜映射统一，场景、对白及场景召回按真实原文索引，禁止合成开场伪造此前到访。新增长镜、工程重开、篡改脚点拒绝及短剧情映射回归源码；尚未运行完整 Apple 工程测试，不打包 IPA。


## 文字层样式编辑与端侧提示对齐

- 新增原生 `text_style` 场景动作与 Agent 工具契约：按目标文字层名或唯一文字层修改文本、颜色、描边、字号、斜体、粗体、对齐和字体族，按提示词恢复正体/常规/对齐/无描边，并同步重算文字包围盒。内置场景规划器可把「把标题改成斜体」等指令直接路由为 `text_style`，不误建新文字层；补充 StudioChatTests 与核心运行时检查。
- 端侧 `StudioDeviceBrief` 与 FoundationModels 参数说明移除已删除的内置角色、内置场景与换装入口，补充 `text_style` 和当前道具/粒子形状。完整 Apple 工程编译与测试未运行，不打包 IPA。
- 扩展 `text` / `text_style` 的 `tracking`（字距）、`strokeWidth`（描边宽度）和 `boxWidth`（文本框换行宽度）字段，端侧生成参数同步支持；`text_style` 增加 `nowrap` / 不换行恢复单行。场景规划器可解析「字距改成 0.12」「描边宽度设为 0.1」「文本框宽度改为 320」「改成不换行」等指令，并在创建文字时应用这些参数。文字包围盒估算计入字距与换行。新增核心运行时与 StudioChatTests 回归源码，Linux 核心测试 426 PASS / 0 FAIL，类型检查 0 errors。
