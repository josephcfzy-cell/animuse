# 星台 · 两镜制作验收

这是工程验证，不是 AI 生成的宣传样片。两镜使用同一星台母版、独立机位及各自的可编辑镜头曲线。A 镜在 2.00 秒切到侧面骨架，B 镜在 1.50 秒切；侧面有上臂与前臂两段骨骼，正面提灯用另一套关节。A 镜焦点从近栏杆到远处指示灯，B 镜从指示灯转到角色。两个工程分别带 4 秒 48 kHz 立体声合成提示音，不调用 LLM 或 TTS。

`make.sh` 会用实际工程操作 attach 两个实例、修改母版指示灯、refresh 并逐镜校验颜色、实例 ID 和本地位移不变；再验证切帧两侧的画稿和三层空间焦点，经过真实工程包保存、重开、检查音轨，导出 HTML。

## 复现

```bash
bash Examples/Parity/make.sh /tmp/animuse-parity-fixture
python3 Examples/Parity/visual.py /tmp/animuse-parity-fixture
DEPTH_PIXELS=1 bash Tests/run-parity-regressions.sh
```

需要 Swift 6、Node、Python、librsvg、Cairo、ffmpeg/libx264；接触表需 Pillow。网页渲染验收不是 Metal 或 AVFoundation 测试。拼接参考 MP4 由两镜的 HTML 输出生成，不证明 iPhone 原生合片通过。

## App 中的工程操作

1. 导入 `Observatory-Master.animuse` 到本机工程库，再用「导入工程包」打开 Shot-A 与 Shot-B。因为新设备分配的工程 ID 不同，要在「工程列表 → 工程引用 → 更多 → 重新关联同一工程的副本」选择刚导入的母版，然后刷新。迁移不依赖原设备上保存的源路径或云账号。
2. 在母版更改「母版指示灯」的形状或颜色并保存。刷新两镜的引用，检查都同步，而镜 B 的「引用组」偏移、各自镜头和角色时间轴仍不同。
3. 在「骨骼」切换普通自定义视角组；在「属性」检查相机多平面设置和图层平面距离。A 镜看从栏杆到星台，B 镜看星台到角色。可在高级编辑器用「更多 → 洋葱皮 → 移位描摹」对照相邻姿势，参考层不会导出。
4. 在「导出 → 渲染队列与合片」按 A、B 顺序加入已保存的工程，尝试输出两段及一个合片。两段是相同的 960×540、24 fps、4 秒编码网格。只有真机实际生成并检查合片后，这一步才算原生验收。
