# 渲染队列与合片 · 验收

**入口：高级模式 → 导出 → 渲染队列与合片**。点选本机已保存的工程（可重复），上移或下移，按需“追加合片”，再点“开始队列”。合片锁定顺序；移除合片任务可继续编排。每个工程在轮到它时才从工程库读取，不打开编辑器、不写回、不自动刷新外部引用。需要最新引用时，请先在源工程中刷新并保存。AI 不会自动选取或导出库中其他工程。

- 当前窗口的内存队列，最多 32 项（含合片）。前台逐项使用原生 Metal 与高画质 H.264 MP4 导出，原帧率，可选半尺寸或关闭音频。非整帧的结尾补足最后一帧；其他单次导出格式不变。
- 取消、跳过或某段失败不会阻止后面的工程渲染；合片绝不跳过缺段。先点出错片段及合片各自的“重新排队”，再开始；“整批重新排队”会使用新设置重新渲染全部片段。退到后台或停止并关闭会取消未完成任务。已完成的 MP4 在本机 Documents/Exports 中使用独立文件名；重排和清空列表不删除文件。
- 两段起，要求同导出尺寸、同帧率、每段和总时长均不超过 60 分钟。只做硬切。合片使用 AVFoundation 的 passthrough，不支持的轨道组合会失败并保留各单片，不偷偷降质重编码。整数帧计算起点；按画面区间插入音轨、补空白，保留无声段长度。提交前读取压缩视频样本，检查每个帧位恰有一个样本、时长及音轨是否存在。这不等于逐样本验证 AAC 接缝。

## 可移植测试

从仓库根目录用 Bash 和 Swift 运行：

```sh
bash BatchRenderTests/run.sh
# 2～31 个同规格真实工程包，按参数顺序
bash BatchRenderTests/run.sh /path/Shot-A.animuse-pack /path/Shot-B.animuse-pack
# 附带的星台双镜头：额外严格断言尺寸、FPS、帧数、切点和立体声 PCM 数
BATCH_VERIFY_SHOTS=1 bash BatchRenderTests/run.sh /path/Shot-A.animuse-pack /path/Shot-B.animuse-pack
```

默认测试直接编译生产队列，用可控后端检查串行、错误隔离、取消、重试、旧回调、设置快照、缺段、恶意文件名、无效输出与临时文件清理。带包模式额外经过真实 ProjectPack → 临时 DocumentLibrary → BatchProjectInput → 队列 → 合片时间表，核验原文件未改、无音频预览及缺失音频拒绝路径。测试仅在临时目录写入占位回执，不生成视频，不伪称完成了原生渲染。

## Apple 设备验收

用 XcodeGen 的 Animuse 方案运行 `AnimuseUITests/BatchRenderUITests`。普通用例从导出界面进入、重复添加、锁定、关窗再打开、解锁和清空。在干净且支持 Metal 的测试设备上，将 UI 测试环境变量 `ANIMUSE_BATCH_DEVICE=1` 打开才会执行真正的两段渲染与合片用例。请另导入两个有声工程，在二者之间插入同规格无声工程，播放并核对切点、无声区间、声道与片长，模拟后台中断后重试。Linux 无法替代真机的 SwiftUI、Metal、AVFoundation 编译和运行。

## 镜头内部恢复

时间轴的「长镜头、分段与精确定位」可编辑当前工程的间隔或跳转到帧和标记。保存后，在「渲染队列与合片」选择按工程设定，或用队列覆盖。选择「仅重排未完成项」保留已核验片段，明确整批重排和清空才放弃缓存。另执行 `bash BatchRenderTests/recipe.sh` 查看旧工程、帧数、编排和原子性检查。隔离的原生解码验证入口为 NativeAcceptanceTests/testSegmentRecoveryReassemblesGlobalFramesAndAudio。实际桌面 MP4 验证见 [镜头内部中断与恢复](../docs/REEL-RENDER.md)。
