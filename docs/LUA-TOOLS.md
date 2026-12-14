# Animuse 本地 Lua 工作台

这是有实际 Lua 解释器和可撤销写入的编辑工具，不是 Moho 插件宿主。不能直接调用 Moho 的应用对象、菜单、工具、渲染或第三方扩展。脚本只能使用下列 Animuse 接口。对话入口只交接内置模板，不接收模型生成的脚本、文件路径或运行授权。

## 两分钟复现

1. 在应用中导入 [Lua-Before.animuse-pack](../Examples/Lua/Lua-Before.animuse-pack)。这是 640 × 360、24 fps 的 4 秒工程，行星初始静止。把播放头移到第 0 帧。
2. 在工程列表进入「Lua 脚本工作台」，选择「模板与脚本文件 → 环绕运动」。也可在对话中单独输入 **打开 Lua 环绕**，确认后再进入工作台。其他入口为「打开 Lua 脚本工作台」（弹跳）、「打开 Lua 摇摆」（骨骼旋转）。
3. 手动阅读 [Orbit.lua](../Examples/Lua/Orbit.lua)。在「模板与脚本文件」可从系统文件选择器打开本地 .lua / .txt，也能将修改过的脚本另存。脚本不会自动执行、上传或随工程保存，退出前请自行另存。
4. 点「预演本地脚本」。这是**变更清单**，不是视频预览。应列出行星图层 98 条编辑，即第 0 到 48 帧每帧两个键。可放弃，也可选择「应用到当前工程…」并确认，回编辑器播放。第 0、12、24、36、48 帧的行星中心应依次是 (400,180)、(320,260)、(240,180)、(320,100)、(400,180)，剩余时长停住。撤销一次即回到原状。
5. 与[已写入工程](../Examples/Lua/Lua-Orbit.animuse-pack)和 [HTML 导出](../Examples/Lua/Orbit.html)对照。这些是可复算的脚本测试素材，不是线上模型的输出，不是 iPhone 录屏。每次生成使用新的 UUID。

## 接口

在脚本中先写 `local a = animuse`。数组从 **1** 开始，帧号和切换子层编号从 **0** 开始。使用 `a.layers[i].id`、`a.bones[i].id` 或 `a.camera.id` 作为对象句柄；不要把句柄存到下一次运行。字段：

- `a.frame` 当前播放头最接近的有效帧；`a.last` 末帧（不含片尾点）；`a.fps` 整数帧率。
- 每个对象有 `id / name / writable / topLevel`。图层还有 `visible / choices / cel`，其中 choices 为切换轨已有子层数量。相机还有 `hasDepth / has3D`。
- `a.get(id,channel,frame)`、`a.hasKey(id,channel,frame)` 读取运行前的轨道值或该帧是否有键；不受脚本中先前指令的影响。不是约束、动作和父子变换求解后的最终屏幕坐标。`a.canKey(id,channel)` 检查基础可写性，不能取代最终范围检查。
- `a.key(id,channel,frame,value[,easing])` 插入或替换，默认 linear。已有键保留标识和编辑色标，原有曲线替换为本次指定的缓动。支持 linear、easeIn、easeOut、easeInOut、easeInBack、easeOutBack、easeInOutBack、easeOutElastic、easeInElastic、easeOutBounce 和 easeInBounce。
- `a.bezier(id,channel,frame,value,x1,y1,x2,y2)` 写带三次贝塞尔出段的键；控制点 X 在 0–1，Y 在 −16–16 之间。`a.remove(id,channel,frame)` 删除已有键。`a.label(id,channel,frame,color)` 设置已有键颜色：red、orange、green、blue、violet，或 clear 清除颜色。
- `a.mute(id,channel,boolean)` 静音/恢复非空连续轨；`a.visible(layerID,boolean)` 更改整层可见性；`a.marker(frame,name)` 添加时间轴标记。

通道名区分大小写：

| 对象 | 通道与限制 |
|---|---|
| 骨骼或图层 | x、y 以画布局部坐标表示；rotation 为角度；scaleX、scaleY 为倍数。骨骼旋转为相对静止姿态的角度。 |
| 图层 | opacity 取 0–1。switchIndex 仅用于切换轨或画格轨，取 0 到 choices−1 的整数，只接受默认线性标识、实际为离散保持；不能静音。只能使用已有画稿，不能删除画格轨首帧。 |
| 相机 | x、y、zoom。首次设定相机中心时同时写 X 和 Y，避免另一轴跳至原点。启用多平面后可写 focus（2–100 米）。 |
| 已启用的透视镜头 | yaw、pitch、roll、orbitYaw、orbitPitch、dolly、fov。与编辑器共用[参数范围](../Animuse/Core/Multiplane.swift)，错误值会被拒绝，不自动启用镜头。 |

普通 Lua 5.4 语言运算、局部函数、表和循环可用。全局函数限于 `ipairs`、`assert`、`type` 和上述 a 的方法；`math` 提供 pi、sin、cos、tan、abs、floor、ceil、sqrt、exp、rad、deg、atan、min、max、fmod。没有标准库的其余模块。只使用自己阅读并信任的脚本。

## 写入与限制

- 脚本每次在独立的 Lua 状态中运行。脚本层不提供文件、系统、进程、网络、调试、模块加载、字节码、动态求值、协程或可捕获超时的保护调用。它没有原生项目指针，也不能直接改动编辑器。运行时限制是进程内的防护，不是系统级进程隔离。
- 文本为 1–65,536 字节 UTF-8，可带 BOM，不接受 NUL、字节码、目录或符号链接。仅通过明确的文件选择读入。Lua 堆限 4 MiB，脚本每 500 条 VM 指令检查一次，至多约 100 万条指令；用单调时钟检查 400 ms 预算。这是协作式检查，不是整个预演、文件选择或 iOS 调度的硬实时上限。
- 工程限制：1–240 fps、正时长且不超过 24 小时、骨骼与图层总数最多 1,024、单个对象名不超过 256 UTF-8 字节。单次最多 8,192 次查询、4,096 条操作，含最多 128 个标记。另设采样/写入的累计工作量上限；普通单轨至多 10,000 键，画格轨最多 4,000 切点。过长运动请分段。
- 引用对象不可写。阻止写入受现行动作、智能骨骼、IK 旋转或修饰器控制的相应通道。静音轨须先恢复。未知目标、非法时间、非有限数值、越界、冲突、脚本错误均会放弃整个草稿。
- 仅在用户再次确认时应用已经校验的候选工程，不再二次执行代码。工程切换、版本或源文本改变必须重做预演。全部写入合并到一次正常工程撤销。

## 构建与验证

随源码附 [Lua 5.4.9 核心](../Animuse/Scripting/Lua54/lua.h)，来自 [Lua 官方发行档案](https://www.lua.org/ftp/)，压缩档 SHA-256：`2335b6c582a52654f94612bf10d2f4672805d05329aa6568b1d8cd9e5c6fb8e6`。不需要网络下载或系统 Lua。仅编译上游 20 个 C 核心单元，无 lua/luac 命令行程序和标准库实现。许可见 lua.h 文末、工作台「Lua 开源许可」和 [Lua 许可页](https://www.lua.org/license.html)。[C 边界](../Animuse/Scripting/AnimuseLua.c)用上游接口的文本加载、受保护调用和[解释器指令钩子](https://www.lua.org/manual/5.4/manual.html#lua_sethook)。项目使用 XcodeGen 生成，主应用已设置桥接头。发布前须按实际用途核对 [App Store 2.5.2 等要求](https://developer.apple.com/app-store/review/guidelines/#software-requirements)，不代表已通过审核。

从仓库根运行：

```sh
bash LuaTests/run.sh
LUA_PIXELS=1 LUA_PROOF=/tmp/animuse-orbit bash LuaTests/run.sh
bash LuaTests/sanitize.sh
```

第一条编译所附 C 解释器、实际 Swift 编辑/工程/历史逻辑与测试壳，覆盖模板、保护、7 种帧率和保存后重开。第二条另需 Linux 上的 Python 3、NumPy、Node、librsvg、Cairo，解析实际导出的 SVG 在 51 个采样帧上核对光心轨迹。第三条需支持 AddressSanitizer 与 UndefinedBehaviorSanitizer 的 C 编译器。本次 Linux 容器不支持 LeakSanitizer 进程枚举，改用 `ASAN_OPTIONS=detect_leaks=0 bash LuaTests/sanitize.sh` 运行，未验证泄漏检测。Linux 无 SwiftUI、Metal 或 Apple SDK，播放、文档通知等由测试壳代替。

Apple 目标另有 [Metal 颜色及轨迹验收](../NativeTests/LuaAcceptanceTests.swift)和[本机对话交接 UI 验收](../UITests/LuaWorkbenchUITests.swift)，须在 Xcode 对应目标单独执行。进一步需在手机测试文件选择、中文输入、脚本另存、放弃与确认、撤销及工程恢复。仅凭宿主检查不能判定这些项目已通过。
