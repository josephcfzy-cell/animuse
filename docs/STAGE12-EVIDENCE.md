# 第 12 轮：功能补齐怎么验

对标 [Moho Pro 14.5.1](https://moho.lostmarble.com/pages/download) 的同一份 143 组制作行为。某组进入「已有」时，限定为记录里验过的操作，不等于原厂菜单、文件格式或所有极端参数已经等价。

## 三段验收

1. **编辑。** 手动和 AI 要落到实际的编辑操作。要求审阅的动作在确认前不得写入，目标冲突与不兼容输入不得留下部分更改。
2. **存档。** 本地工程或工程包重开后检查曲线、时间、层身份和引用。对比原件或移除新增效果，再检查撤销及重做。
3. **输出。** 选具体帧检查实际姿态、轨道、图像或音频。把宿主渲染、原生 iOS 编解码或 Metal、桌面 Moho、真实线上模型分开登记。模拟回包可以验证指令解析与执行边界，不能验证线上模型自行生成指令。

## 附件里的可复验记录

解压代码和证据两个包。用证据包的同序 CSV 校验分组变化：

```sh
python3 docs/check-parity-matrix.py --compare "/path/to/proof/第11轮基准.csv"
python3 docs/check-feature-promotions.py "/path/to/proof/第11轮基准.csv" \
  "/path/to/proof/逐项对标.csv" "/path/to/proof" "/path/to/proof/功能升级证据.json"
```

第二条只核对逐组的文本证据、精确结果行和哈希，不运行应用，也不会把没有证据的分类变化算作验证。需要看整体的未实现或待验行为时，运行 `check-parity-matrix.py --require-implementation`；需要看对话入口时单独运行 `--require-ai-entry`。后者只检查是否留有适用范围明确的入口，不替每个参数或设备结果打勾。

Mac、iPhone/iPad 的验收入口见 [Apple 原生验收](../AppleAcceptance/README.md)。Linux 主机的 Swift 测试不能代替 Xcode 类型检查、Metal 或设备实测，未运行的结果应保留待验。不要把许可证或模型 API Key 放进工程包或聊天。
