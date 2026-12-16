# 多平面嵌套蒙版与传统 Gaussian

两级隔离组各自投影，读取清晰的透明度。平面模糊发生在蒙版裁切之后，主画面外的画稿在有机会通过模糊进入画面时仍保留。先有保留工程的对照：完整画外形状、将嵌套蒙版解析为等价纯色块、错误地先裁掉画外形状。两种镜头均用相同的画面坐标和独立的高斯积分参考。

```bash
out=$(mktemp -d)
ANIMUSE_GAUSSIAN_EVIDENCE="$out" bash ProjectedMatteTests/run.sh
CHROMIUM=/path/to/chromium python3 ProjectedMatteTests/gaussian_pixels.py "$out"
python3 CompositedMatteTests/metal_kernel_host.py
```

第一步可用 Swift 6.2 兼容 Swift 5，生成可编辑工程、独立 SVG 和 13 帧压缩包。第二步需要 NumPy、Pillow、Playwright 和 Chromium，读取实际输出，核对解析高斯积分、真实画外贡献、同一时间回跳和序列去包。第三步是从生产 Metal 源提取的采样公式在 CPU 上执行，包含四种扩边距离；不是 Metal 或 MPS 实机验收。Apple 验收 `testSharpMatteOverscanAffectsReceiverGaussianOnly` 需要 Xcode 与 Metal。

允许清晰双眼，但不支持双眼与虚化并用。摄影光圈、快门、文字/粒子组合来源、像素外扩、真网格、分层 PSD 等边界不变。网页拒绝 Gaussian 组合，不用清晰图冒充结果；可用受支持的纯矢量 SVG 或 iOS 单眼光栅路径。透明度取样、浏览器输出和设备高斯内核的差异不等于 Moho 完整对齐。
