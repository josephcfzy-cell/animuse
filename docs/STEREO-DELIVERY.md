# 立体摄影机、四视图与左右眼交付 · C10 / O11

## 一次实际操作

1. 在「属性 → 多平面与景深」分别把前景、主角和背景放在 4、10、25 米。距离继承父组，层序在每个景深平面内保持；开启多平面会改变不同深度之间的遮挡顺序。
2. 「导出 → 立体摄影机 · 四视图与输出」。同步查看左右眼、主镜头、独立工作区环绕，或切换到双眼 / 红青监看。帧滑块一起更新四个视窗，环绕和俯仰只改变第四窗，不在工程写关键帧。预览是缩小的原画幅，不是隔行或补边之后的最终像素。
3. 设置 0–400 毫米眼距、2–100 米零视差距离、眼序和布局。选择「保存立体设置到工程」启用多平面并持久化，单步撤销；「清除」仅删立体设置，不删既有景深、关键帧。未保存的更改也能用来一次性输出。常规编辑和普通导出继续用中央镜头。
4. AI 编辑命令为 `stereo_set`：target=camera，from=眼距毫米，to=零视差米，shape=pair / sideBySide / topBottom / anaglyph，hint=normal / swap。另有 `stereo_clear`。对 AI 说「打开立体输出」仅打开同一面板；帧号、格式、写文件和分享仍由人确认。
5. 选择全部或从 0 起、包含末帧的**输出制式时间线**。改变制式会重置范围。点击「确认并导出」。只在本机生成，不自动分享。默认静音，选择 MOV 后可勾选「包含已应用的双声道混音」。支持取消；归档未完成不会变成可分享的文件。

### 可编辑三维网格

先启用三维镜头，然后在「三维网格」启用「按工程三维镜头逐帧取样」。例如对话发送「三维镜头 偏航 0；三维投影 立体搭景 工程镜头 0.42」，再发送「立体相机 眼距400毫米 会聚10米 独立」。可用「检查立体相机」核对已保存参数，单独发送「打开立体输出」进入监看。眼距 400 mm 用于近、远视差校准，并非舒适观看的默认设置。

- 立体监看和 TIFF／MOV 输出从每只眼重投影原网格，按眼处理网格内部遮挡、透明材质和透视正确 UV。主镜头和自由环绕监看各自投影。启用网格景深时，每眼分别求有限光圈下的遮挡。隔行两场与摄影快门的采样时刻分别解析相机和对焦；本轨画稿姿势仍按原有曝光切换，最后一张可保持。
- 保留原始工程图层、关键帧、PNG 及材质。普通单目画布与普通输出使用已有快照，改机位后仍要重新生成；不会把立体试拍写进工程。独立模型相机不自动改成工程镜头。
- 仅支持未重定时、原投影片身份完整的关联工程镜头轨。若某眼超出投影片、载体被独立变形、源图被替换或取样超预算，会明确停止，不给出假立体输出。各网格内部按几何深度处理；跨网格轨或网格与普通图层仍按载体层合成，不是共享 Z 缓冲的全 3D 场景。

## 光学与输出

- 各眼都是独立计算的姿势和镜头，不是整张图片平移。普通多平面采用 60° 基准焦距，透视强度只改变纸片缩放。三维摄影机会沿滚转后的镜头右轴平移双眼，通过偏轴主点修正形成平行视锥，偏航、环绕、仰角、推轨和变焦都沿用工程关键帧。零视差距离 D 沿光轴量取，并非世界 Z 或对焦轨。未交换眼序时，缩放前视差 x左−x右 = 焦距像素 × 眼距米 × (1/光轴深度 − 1/D)。跨层蒙版使用各自眼位做射线交点。
- **独立 TIFF** 每眼单独目录。同样可选原分辨率左右并排、上下、红青三种合成。红青取左红、右绿蓝，Alpha 取两眼最大值。TIFF 为 8 位直通 RGBA，可另外输出逐通道灰度 R/G/B/A；这是颜色与透明度拆分，不是 Z、法线、光照或深度合成 AOV。ZIP32 预估上限 4 GiB，含 `stereo.json` 帧号、像素宽高比、场序、帧率和通道说明。非方形像素在合成软件中按清单设置。
- **Photo-JPEG MOV** 使用原工程的 Swift JPEG 4:4:4 编码器，质量 94，黑底、逐行、单视频轨，不是双轨 MV-HEVC。并排和上下的正常眼序有 `st3d` 布局标记，红青及故意交换眼序时不做误导标记。普通播放器可能仅显示并排像素；实际 Apple 设备的解码与显示尚待验收。单帧不超过 9,437,184 像素。
- **MOV 混音** 仅读取本工程当前应用的 48 kHz 双声道 PCM16 WAV（标准 44 字节头）。请先在混音器应用变更。不会按模型给出的路径读取外来音频。分段按首帧和末帧下一帧的绝对时刻分别四舍五入到采样边界，截取不足的尾部补零；缺文件、未应用更新、格式不符或整个选区无声源时停止，不自动退回静音。音频按小块写入临时文件，完成后才移动到最终位置。不适用于 TIFF 或独立命令行的静音演示。对话可打开面板，混音开关仍须手动确认。
- **4:3 标清适配** 按原比例补边。PAL：每眼 720×576、像素比 16:15、25 帧/秒；NTSC：720×480、像素比 8:9、30000/1001 帧/秒。TIFF 另有 576i 上场优先、480i 下场优先，第二场重新按半帧时刻采样，再交织行。不是对同一帧复制奇偶行，也不承诺广播电平、BT.601 或电视台播出合规认证。

## 独立复测

需 Swift、librsvg 和 Cairo。完整像素复验另需 Python 3、NumPy、Pillow、ffmpeg、ffprobe。使用独立空目录保留校准工程、拂晓工程、影片及验收数据。

```bash
STEREO_PIXELS=1 STEREO_PROOF="$PWD/stereo-proof" bash StereoDeliveryTests/run.sh
bash Tools/StereoRender/build.sh ./animuse-stereo
./animuse-stereo stereo-proof/Daybreak.animuse day.mov --scale 0.5
./animuse-stereo stereo-proof/calibration.animuse eyes.zip --layout pair --channels --range 1:3
./animuse-stereo stereo-proof/calibration.animuse fields.zip --standard ntscI --range 3:3
```

Swift 控制器在主机以 librsvg/Cairo 替换 Metal 读回；主机命令行继承[独立 SVG 的限制](FRAME-DELIVERY.md)，透视镜头支持纯色及可投影的渐变矢量路径和矢量蒙版；立体参考工具另外对已验证的工程镜头网格作逐像素逆投影，不支持任意位图或透视下的图层特效。独立图像复验解码 55 张 TIFF 和 53 个 MOV 帧，逐通道比对透明度及颜色，校准近、零、远和蒙版视差，检查两种隔行场序、左右交换、零眼距、打断清理和不覆盖。三维偏轴矩阵另有数值检验。另用 FFmpeg 逐样本核对控制器生成的有声 MOV，覆盖原始帧率、PAL、NTSC 跨段拼接、双声道次序、尾部静音和默认无声导出。实际 iOS Metal / ImageIO / AVFoundation 验收见 [StereoDeliveryAcceptanceTests](../NativeTests/StereoDeliveryAcceptanceTests.swift)。仍需设备测试不同颜色环境下的眼序、性能、交互、长序列内存与取消。不是任意多机位独立可编辑时间线，也不是多实体共享深度缓冲。

参考：[Moho Pro 官方功能](https://moho.lostmarble.com/pages/features)、[Moho 13.5 官方立体渲染说明](https://lostmarble.com/manual/13.5/Moho%20Users%20Manual.pdf#page=402)、[Moho 官方工作区工具](https://www.lostmarble.com/moho/manual/workspace_tools.html)、[Apple QuickTime 视频样本](https://developer.apple.com/documentation/quicktime-file-format/video_sample_description)、[Google 立体布局标记](https://github.com/google/spatial-media/blob/master/docs/spherical-video-v2-rfc.md)。
