# 第 11 轮：制作与 AI 验收

对标 [Moho Pro 14.5.1](https://moho.lostmarble.com/pages/download)。请用一份工程副本测试。完整 [逐项表](MOHO-PARITY.md) 和 [验收剧本](MOHO-ACCEPTANCE.md) 与下列新工作流分开记账，不能以新入口数量代表全功能等价。

## 从 Animuse 对话试用

1. **时间轴。** 输入「预览区间 12到47帧」设工作区间；「复制键列 骨骼 左臂,右臂 6帧起 4帧 到24帧」把对应整帧键复制到新剪辑位置，骨名改成工程中的确切名称。核对拟变更后应用，可撤销。已有键碰撞时整项拒绝。区间不会缩短作品或静默改变导出。
2. **素材。** 单独发送「导入分层 PSD」「导入动态 SVG」或「导入图片序列 每张2帧」。在本机选文件并确认；不要把文件路径放进对话。参考视频当前是抽帧，不是完整的视频剪辑轨。
3. **声音。** 对已有主音轨可用「加入主音轨」转入混音台；输入「配乐片段 柔音琴 0帧起 48帧 速度84 根音57 增益0.7 声像-0.1 避让0.75」建立可编辑的本地声音。输入 `台词草稿 小米 48帧「请回头看。」` 只生成草稿；合成须在对应面板另行确认。请在 app 本机设置服务密钥，不放进聊天、工程包或测试日志。
4. **项目。** 试「复制当前工程」或「打包当前工程」。可以对最近结果要求「保存导出副本」或「分享导出结果」；对话不会指定文件地址、收件人或发出分享。iCloud、iPad 新窗口和系统分享需目标设备验证。
5. **批渲染。** 「生成批渲染清单 2到37帧 有声」先预检选定帧区间。实测的电脑批次可混排 MP4 和图片。对话不会启动电脑进程；必须明确在电脑执行。

6. **跨镜接景。** 现有四张独立静态矢量图层的画稿边界和轴心一致时，用「同步布景灯光 甲景 甲光 到 乙景 乙光」。核对后一次复制两张画稿，保留目标镜头的构图、曝光和运动。不会创建自动链接。

## 主机可复验

```sh
bash StudioChatTests/run.sh
bash TimelineEditingTests/run.sh
bash FileDeskTests/run.sh
bash SoundStageTests/run.sh
LIQUID_PIXELS=1 bash LiquidShapeTests/run.sh
bash MovieBatchTests/run.sh
bash MohoExchangeTests/run.sh
```

需要 Swift 6 工具链。像素测试另需项目测试脚本列出的构建工具和独立解码器；MP4 依赖 FFmpeg/ffprobe。使用验证包中的 `MixedRender`，可先把 `Jobs.json` 与相应 `.animuse-pack` 放在同一目录，再执行 `animuse-render --output NewDelivery --manifest Jobs.json --dry-run`，核对后去掉 `--dry-run`。不要把仅用于测试的镜头当成影视级风格样片。照片、声音、手柄、云配音、付费模型、桌面 Moho 或 iOS Metal 的可用性不能从 Linux 测试外推。

## Apple 验收下一步

在会使用的 Mac 查看 [Apple 原生验收](../AppleAcceptance/README.md)，使用 Xcode 26+ 及 XcodeGen。先用 `--extended --list` 取精确用例；可用 `--case` 只验证本轮变更，用 `--ios-major 17` 锁定最低支持运行时。模拟器、iPhone/iPad、已授权桌面 Moho 和线上模型分别记结果；新旧机型或版本之间不互相代签。
