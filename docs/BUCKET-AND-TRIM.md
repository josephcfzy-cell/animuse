# 矢量桶与修线

使用「路径点 → 矢量桶填色…」。先选填色方式或「修线」，点选局部坐标，调整容差，预演后切换「对比原图」，确认才提交。变更工程、播放头、选择、颜色或容差使旧预演失效。一次应用可整体撤销。参考 [Moho 14.5 官方工具说明](https://moho.lostmarble.com/blogs/news/moho-14-5-showtime-design-rig-and-animate-characters-live-all-the-power-of-moho-now-live) 中的 Vector、Trace、Recolor 和 Trim。

| 命令示例 | 作用与约束 |
| --- | --- |
| 原线填色 线稿 40,30 补缝 2 #825AD9 | 简单闭合路径直接改填充，不增节点。相交曲线以贝塞尔分段和临时补缝边构造可编辑面；孔反向绕行，原线保留。复合面不是与源形状永久共用节点的网格。 |
| 矢量填色 线稿 40,30 补缝 2 #825AD9 | 描摹本层轮廓，临时封堵后再回填到原边界，避免全局缩小。 |
| 跨层描摹 线稿 40,30 补缝 2 #825AD9 | 使用目标局部坐标，读取播放头处可见矢量层的变换、切换选择与描边。新形状在目标层底部；已有描边不被改写。按几何轮廓计算，不做图像遮挡合成。 |
| 画面描摹 线稿 40,30 补缝 2 #825AD9 | iOS 读取当前合成帧，按与种子像素的预乘 BGRA 各通道差 ≤16 提取连通区域。画面长边最多 1200 像素；忽略颗粒和快门多采样；不访问外部文件。结果追加到本层顶部，请将目标置于素材之前。 |
| 形状换色 线稿 40,30 #825AD9 | 更换点中位置的最上方实色，保留透明度、描边、节点与变形关键帧。渐变和共享样式拒绝改写。 |
| 同色替换 线稿 40,30 #825AD9 | 只改同层同 RGBA 填充，其他图层不变。 |
| 检查取色 线稿 40,30 | 返回命中的形状号、颜色和同层匹配数。 |
| 裁尾 线稿 10,40 容差 3 | 删除点中的悬尾至第一个交点；切段须夹在两个不同交点之间。 |
| 切段 线稿 25,40 容差 3 | 切掉两交点间一段，保留两端路径及被切曲线控制柄。 |
| 焊接 线稿 15,40 容差 3 | 把开口接到附近线段，或在交点写入重合锚点；相邻同样式开放路径可合并。不同形状的锚点不会永久联动。 |

AI 使用已有的 vector_bucket（shape 空、vector、visible、canvas、recolor、swatch），或 vector_trim（tail、cut、weld）。必须提供图层、明确模式、局部 x/y 和 value；填色需 #RRGGBB，换色 value=0。修线容差为 0.5–16 像素，补缝 0–16。解析、预演、修改和取色均在项目内完成；不把合成帧上传到模型。空白外泄、无效选择、只读引用及不安全拓扑修改会被拒绝。修线不支持已填色、特效笔触、节点动画或用作路径引导的对象。高复杂度、退化和重叠曲线不保证能自动分面。

## 复现

在工程根目录运行：
~~~sh
mkdir -p /tmp/animuse-bucket-proof
LAYER_BATCH_OUTPUT=/tmp/animuse-bucket-proof bash LayerBatchTests/run.sh
python3 LayerBatchTests/pixels.py /tmp/animuse-bucket-proof
bash StudioChatTests/run.sh
~~~

前两条检查路径、工程包和实际导出的 SVG 时间线像素。CPU 测试用已知 BGRA 输入验证描摹和逆变换，不代表 Apple 的 Metal 已经实测。后者探针为 LayerBatchAcceptanceTests/testBucketCompositedFrameAndEditableTrace。对话测试使用本地解析和模拟服务响应，不代表在线供应商联调结果。
