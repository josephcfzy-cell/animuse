# Moho Pro 14.5.1 对照：如何读这 38 组

基准为 [Lost Marble 官方版本](https://moho.lostmarble.com/pages/download)、[功能页](https://moho.lostmarble.com/pages/features)、[附录 A](https://docs.google.com/document/d/1PWM7-42ANwV0rrD07HCJRFeLpvt2aPATwohtI0HONZ4/export?format=txt) 和对应手册章节。审计从 GitHub 提交 [`7a804db`](https://github.com/josephcfzy-cell/animuse/commit/7a804db9146af604524398d5853f89b65e7d0737) 的 38 行出发，不用行数计算完成百分比。

| 审计分类 | 原标为「局部」 | 如何后续验收 |
| --- | ---: | --- |
| 至少一个官方工作流仍有具体差距 | 34 | 按真实行为比较，不以新增入口或近似功能抵消差距 |
| 未找到同范围的 Moho 官方功能 | 3 | R18 布料撕裂、R19 单图/分件自动搭全身骨架、L21 现有动态 SVG 转时间轨，作为产品扩展跟踪 |
| PNG 核心选项已有，验证范围需要拆开 | 1 | O10 核对 Display P3、sRGB、无配置；主机编码与 Apple 渲染、跨设备显示是不同验收 |

不应因口径变化把任何一行自动提升为完整。W08 比较的是原厂团队素材库及跨机目录引用，不把公网权限和审批当 Moho 的功能。O12 以 [14.4 起的引擎交接](https://moho.lostmarble.com/blogs/news/free-update-export-to-video-game-engines-with-the-moho-14-4-side-quest) 为准；旧 FBX/OBJ 只是兼容路径，不能代替现代 glTF、动作和合条件的智能骨骼形变目标。普通重新导出 `.moho` 与限定原件回写也不是同一能力。

每次关闭缺口至少区分：生产操作、对话入口是参数化执行还是面板交接、实际保存/重开/输出、测试平台。iOS 编译通过并不证明真机 Metal、桌面 Moho 互开或线上模型通过。保持 [对照表](MOHO-PARITY.md) 中未达成的范围可见。
