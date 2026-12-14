# 风标工作台 · 可编辑的制作验收

这是 4 秒技术验收，不是影视成片或真实大模型生成。它演示三个不同的时间行为：

- 橙色风袋是同一张矢量图的路径点与控制柄插值；不是移动整张贴图，也不是在网页上替换一段视频。
- 青色信号点是同一个动作源摆了两次。改源动作后，两处都变，原图层的 (X) 轨并未被烘焙。
- 金色星火按曝光切点换普通矢量画稿。任一画稿都可选中重画；同一格会保持到下一个切点。

另外预存了「只检查风袋」图层组合。查验时可以应用再恢复，而不必删除其他图层，工程也保留立体声音轨。这个项目没有装入有价服务凭据；多轨编辑和 GLB 另有专项回归，不把这段 MP4 当作它们的设备验收。

```bash
bash Examples/ProWorkflow/make.sh /tmp/animuse-pro-workbench
python3 Examples/ProWorkflow/render.py /tmp/animuse-pro-workbench
bash Tests/run-pro-regressions.sh
```

本地构建需要 Swift 6；运行参考 MP4 还需要 Node、Python、Pillow、FFmpeg、librsvg、Cairo。代码先写原生工程包并重新打开，再导出 HTML；参考 MP4 由实际 HTML 画面和同一音轨进行编码。这不等于 iPhone 真机 Metal 渲染、AVFoundation 录制或 Xcode 构建。使用最新版工程需要先另存副本，不要用旧版回存带有新编辑数据的文件。
