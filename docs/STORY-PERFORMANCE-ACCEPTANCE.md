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
