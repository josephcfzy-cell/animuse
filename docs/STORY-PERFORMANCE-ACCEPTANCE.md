# editing/story-performance：统一编译与验收清单

这是待运行的验收，不是通过的报告。源码推送可使用 `[skip ci]`；等明确要求编译，再从要交付的确切 commit 开始验证并记录 SHA。模型角色分工：配置的模型 API 理解剧情、规划并选择工具；iPhone 校验参数、执行原生编辑、预演确认及保存。

## 不编译也能检查的部分

用 `bash Tests/check-story-performance-source.sh` 一次运行以下静态和独立数值检查。可选加 `--cairo`，在装有对应库时另核对图像结果。这一命令不会启动 Swift、Xcode 或模型 API。

- `python3 AppleAcceptance/run.py --extended --list`：验证列出的 XCTest 名称确实有源码。
- `python3 ConversationSurfaceTests/model_film_boundary.py`：对话、附件、工具面板、重试不丢失模型要求或本机限定。
- `python3 StudioChatTests/tool_follow_contract.py`、`python3 StudioChatTests/relative_pair_oracle.py`、`python3 BrushTests/swatches.py`：独立数值或源码核对，不执行 Swift。
- `python3 FilmAgentTests/score_contract.py`、`python3 FilmAgentTests/timed_lens_contract.py`：独立核对入点、镜头时钟及可编辑曲线的数据路径，不代表 iPhone 渲染。
- `python3 StudioChatTests/tool_swap_contract.py`、`python3 MotionTrackingTests/reseed_reference.py`、`python3 FilmAgentTests/gesture_contract.py`：交换轨迹、重选模板及逐角色情绪动作的独立核对。
- `python3 ProjectedMatteTests/oblique_contract.py --cairo`：用已有 librsvg/Cairo 交叉核对斜角透明胶片的边缘；不代替 Metal。

- `python3 StudioChatTests/tool_fade_contract.py` 与 `python3 FilmAgentTests/light_contract.py`：双层不透明度曲线及逐镜光色层的数值核对。
- `python3 MohoExchangeTests/sparse_position_proof.py <公开样本目录>`：有 [固定哈希公开样本](MOHO-EXCHANGE.md) 时独立比较原稿的位置键及字节差异。此命令只读，不执行 Swift。

- `python3 FilmAgentTests/trail_contract.py`、`python3 FilmAgentTests/handshake_contract.py` 与 `python3 StudioChatTests/tool_nod_contract.py`：衣带和尾巴骨链、双人握手和错峰表演的独立验证，不执行原生渲染。

- `python3 Tests/staged-character-contract.py`：核对定时阵风、两种抛物弧、眼白内瞳孔活动和旋转片段复用的源码边界与独立算术。

## 收到统一编译指令后

1. 先跑 `bash StudioChatTests/run.sh` 、`bash FilmAgentTests/run.sh` 、`bash MotionTrackingTests/run.sh` 和 `bash RigidStageTests/run.sh`。验证三种模型协议的拦截回放、工具回执、模型缺失/取消/错误参数无副作用、预演与撤销、成片和时间轴。拦截回放不证明实际 API 可用，不发送密钥。
2. 按 [Apple 验收说明](../AppleAcceptance/README.md) 跑扩展清单；本轮范围优先检查镜头深度遮挡及回读、双目合成（若改动）、压感笔画的实际颜色与独立 alpha、跟拍的入点和出点、模型导演配乐/运镜映射。真机还需单独跑，不以主机数值测试或模拟器结果替代。
3. 在已配置并获准使用的测试模型服务上，用合成素材跑一次完整的 Agent 任务：分镜 → 原画及编辑数据 → 预览 → 配音及混音确认 → MP4。检查导出的真实帧时钟、声音同步、角色连贯和画面效果，不把测试音或数值采样当成影视质量评审。
4. 最后再决定是否打包 IPA。记录编译、真实 API、Metal、MP4 解码各自的结果；有失败、跳过或无实机结果时不合并标成通过。


## 连续表演：20–30 秒验收样片

用同一个分层侧稿角色、搭档及一件原画道具；尽量留在一个场地，避免用切景掩盖不连续。先验证各段已支持的入口，再尝试组合。若软件明确拒绝组合，要把它记录为缺口，不把分开跑通的片段剪在一起充当端到端通过。

| 段落 | 本机工程读回 | 最终画面与声音 |
| --- | --- | --- |
| 侧走接切 | 同一角色同向走位；读取切点前一帧、间隙中点及后一帧，并逐帧核对支撑趾、踝和根组轨迹。摆动脚不当成支撑脚。 | 解码检查侧脸、脚底接地、跨切点不重置步态，不能用全景裁掉双脚。 |
| 转身、袖口遮手、递物 | 一件可编辑道具；转面时按实际握点、交接后按实际接收者，保留道具 UUID。不能凭道具图层名字或回执文字判定成功。 | 逐帧看掌端及道具；遮挡应来自有效遮挡层，不能靠隐藏道具或瞬移。接切前后的相机跳变不等于世界坐标跳变。 |
| 反打对白及重开返修 | 对照有声成片与项目，核对开口、闭口、声画起点。重开后单改一镜，逐轨对照不相关镜头、声音、道具身份和切点。 | 解码重导出版本，检查修改镜头与邻镜的边界。剪接、音轨与未修改画面不应被顺带改动。 |

负例最少包括：在采样点之间插入一个错误落脚，在接收者下一镜挪走道具一帧，以及在已保存工程修改无关轨道。先留两份未损坏的原始项目和交付文件，再从副本做负例。报告要区分「原生姿态检查」「实际导出逐帧核验」「人审画质」，三者不能互相替代。

跨镜持物回执只覆盖已完成直接递交或收回、随后同场且持有者站定的全景/双人镜。它逐帧、逐半帧及按默认快门读回同一只手与道具在舞台上的位置，允许摄影机改变构图；不把镜头切换当作物体跳动。切换场景、转角、特写、新抛接等结束这项回执，仍走各自的已有检查。旧文件不会自动获得持物回执。

### 接物后退与转身袖口：追加观察项

- 将接收者离开的动作单独写在紧挨交接的下一镜。例：「当面递交，林舟把星星递给阿宁。阿宁拿着星星向右后退一步。」同场、全景或双人、交出者不移动，接收者沿舞台横向远离 1–5 个百分点。这里是保留原来的朝向向后走，不是把转身省略成剪辑翻面。分别检查上一镜末帧、下一镜首帧、默认快门及半帧的原手掌、道具与双脚。
- 对合成的转身递交镜使用分层不透明的近袖/袖口画稿，另外准备镂空、画在手后面及半透明的反例。前侧袖口遮住握点不能被误标为空隙；已验证道具握点不意味着手部像素必然可见。应把局部原生矢量诊断和最终解码画面分开记录。

### 接物后的反应特写

例：「当面递交，林舟把星星递给阿宁。特写阿宁接稳后的反应。」只有同场、紧接完成交接且确实拍接收者的定点特写，才接续同一件道具的原手掌记录。默认是**舞台握持连续**：构图可以裁掉手，报告不能说手或道具已经入镜。确需构图证明，在该镜正文明确写「手和道具全程入镜」；本机另外核对握点和道具的投影范围。不自动改机位，也不把投影范围当作遮挡后的可见像素。切到交出者、换角色角度或增加新动作不沿用这项特写证明。

对已核验的转身递物镜做局部返修时，再核对原本测得到的握点附近矢量颜色、轮廓和绘制顺序。机位改变造成的裁切不等于改动了本机画稿；旧档、不可测的复杂合成和原有空隙不会因为缺少局部画稿证据被当成通过或新缺陷。保留原镜头的决定需来自实际测到的变化。
