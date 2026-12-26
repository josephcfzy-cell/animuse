# Apple 原生验收：本机或手动启动的 GitHub Actions

这是测试入口，不是已通过的报告。需要一台安装了 **Xcode 26+、XcodeGen、Python 3** 的 Mac。模拟器需本机已装 iOS 17+ 运行时且能用 Metal；实机需开发者模式、配对、解锁及已配好的测试签名。先在工程根目录运行：

```bash
python3 AppleAcceptance/run.py --list
python3 AppleAcceptance/run.py
```

第二条命令会在临时目录生成专用测试工程，启动全新 iPhone 模拟器，按当前清单运行宿主 XCTest 与界面测试，结束时只清理本次创建的模拟器。原工程、个人模拟器及生产 App 的 Bundle ID 不变。也可以运行：

```bash
python3 AppleAcceptance/run.py --ipad
python3 AppleAcceptance/run.py --extended
python3 AppleAcceptance/run.py --production --list
python3 AppleAcceptance/run.py --production
```

`--production` 跑小说成片专项用例。30 秒样片从分镜预演续做到可编辑工程与有声 MP4，核验 720 帧、双场景、混音回读和分阶段耗时。LLM 请求由本机协议替身应答，有声用例使用设备上的英语系统语音。另有用例核对对手反应、握手返修隔离、抬手／下蹲／点头姿态、正背面切换的快门采样、镜内画面突变和跨集记录。新增用例覆盖连续转身的中间画格、所有形状帧的原画修正、分层移焦、镜头返修版本恢复和 Moho 角色附件。专项清单还覆盖背面转身对白与同一件道具、补画后的刚性绑定与智能修形、母片重排缓存、Moho 原生旋转值回写。峰值常驻内存来自整个 App 进程，耗时覆盖本次续做。

`--extended` 追加清单内的原生像素和界面用例：运行 `--extended --list` 查看准确的测试名和总数。它们不替代下面的像素/解码验收。可与 `--ipad` 或真机参数组合。Xcode 需安装 **Metal Toolchain**，可先在 Xcode → Settings → Components 检查。没有 GPU、未编译着色器、编码器不可用都会导致对应验收失败，没有截图或 HTML 代签。

复测单项时，从上述列表复制完整测试名。可重复传入 `--case`，它与 `--extended`、`--production` 互斥。回测最低支持版本时用 `--ios-major` 指定已装的 Simulator 大版本；缺该版本会停止，不会悄悄改用新版。示例：

```bash
python3 AppleAcceptance/run.py --ios-major 17 \
  --case AnimuseNativeTests/NativeAcceptanceTests/testMP4AndThreeCutReelDecodeWithAudioGaps
```

票据的 `selection` 区分 `focused`、`smoke`（默认清单）、`production` 和 `extended`。单项通过只确认所选用例；不能替全部 Apple 项目或完整 Moho 迁移代签。

## 双人段落：转身、袖口遮手、递交与对话正反打

```bash
python3 AppleAcceptance/run.py --list \
  --case AnimuseNativeTests/DialogueHandoffSequenceTests/testSequenceClockOwnershipAndUnsupportedSameShot \
  --case AnimuseNativeTests/DialogueHandoffSequenceTests/testEditableSequenceKeepsGripAndSpeechAcrossIsolatedRetake
```

第一项检查固定 12 秒／288 帧的 7 镜分镜、唯一道具的归属、交接采样帧，以及拒绝擅自合并原文分开的转身和递交。第二项在同一个可编辑工程中检查双人建立镜与两句正反打、转身中间画格、绑定袖口对掌部的几何覆盖、两人握持及返修的镜头隔离。它使用测试原画和确定性口型，不请求模型或 TTS，也不导出成片。去掉 `--list` 才会运行原生 XCTest；清单通过不代表原生用例通过。

要签收真实成片，还需从最终 MP4 逐帧回读 122/132/167（转身前、中、后）与 222/234/254（递出、同持、接过）帧，核对正反打视线方向、近手与袖口的合成前后关系、交接后不跳位，和两句声音的起止及口型。返修只改选中的对白镜，比较非目标镜原生轨道与输出画面、音轨；首轮须保留修订前后工程及同一帧率的审片证据。上述 XCTest 不替代成片或艺术质量验收。

同镜先转正面、站稳后递交另有两个可选原生用例：

```bash
python3 AppleAcceptance/run.py --list \
  --case AnimuseNativeTests/DialogueHandoffSequenceTests/testAuthoredTurnThenGiveRequiresSettledSilentFrontView \
  --case AnimuseNativeTests/DialogueHandoffSequenceTests/testSameShotTurnThenGiveReopensWithOnePropAndVerifiedPalms
```

这组用静音样本检查原文明确要求的同镜组合：前一镜已同场原地持物，递出者转正面，转身结束后用不少于 48 帧完成递交；合计至少 70 帧。四镜样本的第 3 镜为 `96..<192`：过渡 `99..<117`，F117 展示已转好的原画，`118..<192` 为交接区间，F155 起由接手者持同一个道具。审片采样为 F116/F154/F155。测试会重开工程并检查两侧角色分别递出、过渡标记与原生掌端、共享握持与次镜归属。背向、接手者转身、反序、收回或缺前一镜明确持物仍应拒绝。此原生夹具不验证 Metal 最终像素、音频或美术质量。

接手者尾部对白独立验收：

```bash
python3 AppleAcceptance/run.py --list \
  --case AnimuseNativeTests/DialogueHandoffSequenceTests/testSettledRecipientVoicePreservesReopenedPropAndPalms
```

仅接手者可在该镜取得道具后的安全窗口发声，不能用递出者、转身中、取得道具前或跨镜角色对白代替。这个样本的窗口是 `156..<191`，一条显式定在 F168 的接手者对白可用 `168..<191`，F169–173 有原生口型换格；最后一帧保留闭口。工程重开后检查口型仍绑定接手者，同时核对道具身份、各段掌端与其他轨道未变。用的是确定性测试口型，不测真实语音合成、成品音画同步或艺术质量。

## 没有本机 Mac：可在私有 GitHub 仓库手动跑模拟器

将源码合入你自己的仓库后，可以在 Actions 选择 **Apple acceptance (source candidate)**，手动运行 iPhone 或 iPad 模拟器。选择平台与测试范围，不会自动执行或发布 App。工作流选择 Xcode 26.3，权限只读，使用隔离测试 app，不读 API Key，不签名/发布，保存 14 天的测试日志和结果包。仓库为公开时要先检查工作流运行日志、工件的可见范围，只使用合成验收素材。自托管或缺少 Xcode/Metal 的环境应使用本机验收；模拟器成绩不能替代真机。参考 [GitHub 托管的 macOS 15 软件清单](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-Readme.md)。

## 真机，不覆盖自己的 App

预先在 Xcode 配好独立的测试开发签名和标识符（含两个测试 bundle 和 XCUITest Runner）。输入测试设备的真实 UDID、10 位 Team ID 和**专用测试应用**标识符。仅在允许新建工程及写入本地样本的测试设备上运行；该应用的数据会保留，重复验收前建议使用干净的测试容器。脚本不向开发者门户申请证书，不抹除真机，也不自动卸载应用。

```bash
python3 AppleAcceptance/run.py --device "$TEST_UDID" --team "$TEAM_ID" --bundle "$TEST_APP_ID"
```

`TEST_APP_ID` 应为类似 `com.yourteam.animuse.acceptance` 的独立标识符；生产标识符会被拒绝。测试用副本不带生产 iCloud 权限。请在终端本机填写参数，无需把设备 ID、签名密钥或任何 API Key 发给别人。默认清单的界面对话用例用 `-planner.kind builtin` 选择内置指令。小说成片验收使用合成素材和本机协议替身。不要在此脚本里加入真实密钥。

## 结果如何判定

每次运行在 `build/apple-acceptance/<本次编号>/` 留下独立的 `xcodebuild.log`、`tests.xcresult`、结果树和 `receipt.json`。在 Xcode 中打开 `tests.xcresult` 查看失败步骤、界面截图、可编辑测试工程包与 4 秒测试片附件。日志及结果包可能含本地路径和设备标识，只保存在本机，分享前请先检查。环境预检失败时不会生成虚假的测试结果。

只有 xcodebuild 成功、结果树中**所选每一项恰好通过一次**、没有跳过/预期失败、目标设备与平台匹配、隔离副本在构建前与记录的源码哈希相符，且期间源码和隔离工程配置未改变，才写入 PASS。缺少检查项、结果结构不兼容、超时或找不到设备均不会判通过。真机与模拟器的结果**分别记录**。不要仅凭编译成功、截图、附件文件名、UI 的“分享”按钮或票据里的帧数作判断。

| 测试 | 核对内容 |
|---|---|
| 内置四指令与原生画面 | 新建画格轨、12 帧起 8 帧空白、图层组合、矢量点键。查 0→0／12→1／20→0，拒绝过期操作、单次撤销及重做、坏命令回滚、磁盘重开和真实 Metal 采样。 |
| 液态形状 | 两个可编辑矩形并、减、交、裁剪。重开后读取 Metal 的重叠区和两侧 BGRA 与透明度。 |
| 图像跟踪 | 12 张含位移纹理的 PNG，由 iOS ImageIO 解码，内置指令分析后检查 24 帧含留格的 X/Y 位移；遮挡后不能写入残轨。不是任意实拍素材跟踪。 |
| 图像序列 | 通过 Exporter 导出、开 ZIP 并解码 ACEScg 浮点 EXR 及 Display P3 PNG，检查像素、透明度和描述文件。输入仍为 SDR 8 位渲染；不证明 HDR 或全流程浮点精度。 |
| MP4 和合片 | 原生导出 320×180、24 fps、4 秒有声与静音各一，再拼接有声／静音／有声。验证 H.264、完整解码 96＋96＋288 个视频帧的显示时间和移动位置，PCM 抽查片头片尾提示音以及静默窗口。 |
| ProRes 4444 + 48 kHz PCM（扩展） | 使用 iOS 原生 Metal 和 AVFoundation，核对透明像素/未经重编的逐帧访问单元和准确的双声道样本，检查取消与已过期混音。要求设备支持 ProRes 编码；Linux FFmpeg 结果不代替该用例。 |
| 对话写入 | 在真正的对话框下指令，试取消再应用；检查前后预演。用只读图层检查确认撤销、重做、退后台落盘和重启后曝光切点。 |
| 导出权限边界 | 输入“导出 EXR ACEScg”，确认出现待确认页，点取消；不启动自动导出。 |

这套测试只覆盖指定行为，不覆盖云端 LLM、MiMo 付费请求、麦克风、生产签名、iCloud、长片性能、真实 .moho 工程往返或影视级美术质量。完整场景另见 [验收剧本](../docs/MOHO-ACCEPTANCE.md)。

### 小说预演的真机手动检查

另开测试工程，选好 GLM‑5.4，只粘贴[海玻璃](../FilmAgentTests/sets/glm54-seaglass.json)的正文，选择预演。此项会请求线上模型，独立于上面的自动化结果。

1. 等待时核对制作卡的当前阶段、同阶段重试和累计请求数。记录是否可以滚动、展开步骤和取消。检查保存进度时长及主线程响应情况。
2. 结束后从结果卡回看，拖动到非样本帧上，逐帧前后翻。核对镜号、动作、帧号、时间和缩略图高亮。用 ¼×、½×、1× 检查切镜两侧、单镜循环和末帧暂停。快速来回拖动后画面应停在最后选择的帧上。暂停后应能看清细节。
3. 点「看抽样图」，核对原预演画面和省略提示，选取另一镜，再点「逐帧回看」核对帧号。切到后台再回来应暂停。观察内存峰值，触发内存警告后确认回看工程和专用渲染器被释放，仍可查看抽样图。回看期间不应产生模型请求、视频文件或新的作品存档。
4. 收起卡片，从「更多 → 成片」再次回看，切换到另一个任务后不能看到上一份预演。另测存储不足和存档已替换，确认看到警告且不会误续别的任务。检查本机文件保护开启时的恢复行为。记录设备、系统、失败步骤和耗时，避免在附件里包含密钥或私有正文。

## Linux 也能跑的两项自检

```bash
python3 -B AppleAcceptance/test_runner.py
bash AppleAcceptance/check-portable.sh
```

第一项仅检查验收脚本自身：错误平台、跳过、重复、缺项、隔离副本等。第二项用 Swift 编译生产核心，实际执行同一内置指令事务、回滚、重新解码、96 个姿态、WAV 提示音及像素检测器的正反例。**人工构造的字节不是设备渲染结果；Linux 通过不等于 iOS 通过。** 也可以指定 `SWIFTC=/path/to/swiftc`。

工具参考：[Apple 命令行工具文档](https://developer.apple.com/documentation/xcode/xcode-command-line-tool-reference) · [Xcode 16.3 的 xcresulttool 说明](https://developer.apple.com/documentation/xcode-release-notes/xcode-16_3-release-notes) · [XcodeGen 项目配置](https://github.com/yonaskolb/XcodeGen/blob/master/Docs/ProjectSpec.md)。

新增原生项：用真实 Metal 验证点群移动，并逐字节比对当前帧透明 PNG。此用例未在 Linux 上运行。
