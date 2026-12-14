# 《钟楼还亮着》｜用同一份分镜检查侧身行走与镜头衔接

这是一个 **14 秒、4 镜、1920 × 1080、24 fps** 的回归样例。新旧版均读取同一个 `LastLight.storyboard.json`：不指定新字段来强制侧身或锁定布景，不改步幅、速度或镜头时长。原始输入是手写的分镜，不是一次在线大模型调用。声音取自应用本地合成的双声道配乐与环境声，没有旁白，不调用 MiMo。

| 帧号（从 0 起） | 时间 | 画面检查 |
| --- | --- | --- |
| 000–119 | 0–5 秒 | 高架下全身行走。看脸、躯干、膝与鞋尖的方向，跟踪同一只脚接地后相对地面的位移。 |
| 120–191 | 5–8 秒 | 推近听雨。留意切点两侧的视线、远处钟楼与高架。 |
| 192–287 | 8–12 秒 | 换到天台再次行走。检查相同城市地标、近远景视差和行进方向。 |
| 288–335 | 12–14 秒 | 拉开，角色抬手。检查停步、朝向及地标有没有无故跳位。 |

## 在 iPhone 上复现

- 直接编辑：在 **文稿 → 导入工程包** 选 `LastLight.animuse-pack`。声音和工程数据都在包里。
- 从分镜重建：**AI 短片 → 宽银幕 16:9 → 场景衔接：自动 → 片长：自定 14 秒**。打开“用外部大模型”，把本目录里的 JSON 粘贴到“分镜 JSON”，点“预览粘贴的分镜”。保持角色朝向自动，开启“原创配乐与环境声”，关闭旁白，再点“创建新工程”。

## 用源码复现

从项目根目录执行。需 Swift 6 工具链（Swift 5 语言模式）；仅生成工程包、WAV 和 HTML 时，命令前加 `RENDER_MOVIE=0`。制作 MP4 还需 Python 3.10+、Node.js、librsvg ≥ 2.46、Cairo、带 libx264/AAC 的 FFmpeg 及 ffprobe。静帧表与上下对照需 Pillow；对照条默认使用 Debian 的 Noto Sans CJK Bold，其他系统可在 `compare.py` 命令末尾加 `--font /path/to/Chinese-Bold.ttf`。

```sh
bash Examples/Stage/make-stage.sh Examples/Stage/Generated/new

# 可选：抽查同一步的中间帧、切点两侧、末帧
python3 Examples/Cinema/render.py Examples/Stage/Generated/new/LastLight.preview.html \
    Examples/Stage/Generated/check.jpg --board 0 34 38 42 46 119 120 166 191 192 248 287 288 312 335

# 可选：用本地保存的旧版源码复现 A/B。旧版也必须支持宽银幕、配乐和同一 HTML 播放器。
bash Examples/Stage/make-stage.sh Examples/Stage/Generated/old /path/to/trusted/previous/animuse
python3 Examples/Stage/compare.py Examples/Stage/Generated/old Examples/Stage/Generated/new \
    Examples/Stage/Generated/LastLight-AB.mp4
```

`main.swift` 调用应用的分镜解析、导演、配乐和工程打包代码，读回工程包校验工程与音轨，再调用 `HTMExport`。参考 MP4 由 **Animuse 导出的 HTML 播放器** 逐帧求值，使用 librsvg/Cairo 光栅化，再通过 FFmpeg 编码。它不是 iPhone 录屏，也不是 Metal 或 AVFoundation 真机导出。图层、矢量渐变和边缘采样在不同渲染器上可能有差异。

对照版上方 A 为旧版，下方 B 为新版。两路按同一方式等比缩为 1280 × 720，未经裁切、变速、补帧、调色；画面外各占 80 像素标注镜头和帧号。只复制 B 的 AAC 声轨，避免叠音。`compare.py` 拒绝不同的分镜、重复的同一成片和不匹配的音画时长，核对 336 帧的显示时间戳。项目包含随机 UUID，不要求两次生成的工程文件逐字节一致。
