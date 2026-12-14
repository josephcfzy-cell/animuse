# Animuse：小米 MiMo 配音

在 **设置 → 短片声音 → 小米 MiMo 配音** 填入[小米开放平台](https://mimo.mi.com/platform/console) API Key，选择预置音色。保存不联网；可手动请求一句示例试听。然后在 **AI 短片** 的分镜检查页开启旁白、选择 **小米 MiMo**，并确认发送台词。默认仍使用系统旁白；开启小米配音不改变分镜模型，离线分镜和小米配音也可以组合。只要不选小米配音，短片不会把旁白发往小米。常规编辑器现有的“说话”指令、素材导入和录音功能未改变。

API Key 只保存在设备本地钥匙串，不写入工程包、源码、iCloud 或日志。请在 App 内输入，不要把真实密钥发到聊天里。首选普通预置音色模型 `mimo-v2.5-tts`；可选默认音色、冰糖、茉莉、苏打、白桦、Mia、Chloe、Milo、Dean。这版不上传参考录音、不做音色复刻，也不调用用户自定义网关。遇到失败可自己切回系统旁白，不会自动换服务。

这版使用开放平台的普通密钥（`sk-`）。小米的 [Token Plan](https://mimo.mi.com/docs/zh-CN/tokenplan/Token%20Plan/quick-access) 使用另一组套餐网关和 `tp-` / `ttp-` 密钥，当前未接入。

## 接口与工程行为

- 官方请求使用 HTTPS `https://api.xiaomimimo.com/v1/chat/completions`；非流式 WAV，鉴权和音频响应遵循 [小米官方 API 规范](https://mimo.mi.com/docs/zh-CN/api/audio/tts-post) 与 [预置音色指南](https://mimo.mi.com/docs/zh-CN/quick-start/usage-guide/audio/speech-synthesis-v2.5)。
- 只向小米发送要合成的台词（不发送工程、分镜图、音轨、录音或角色数据）。同一次创建中重复台词复用音频；没有后台预生成、失败自动重试或静默切回系统语音。具体配额以小米账户为准。
- 合成结果转为剪辑器使用的音频格式，按分镜时间结合口型与可选的本地配乐。太长的旁白提示编辑，不剪尾字。创建失败或取消不会切换到未完成的新工程。
- 做好的配音作为原有工程音轨的一部分，可随工程包保存、回读；在支持的设备上也走原有 MP4 导出路径。原生 Apple 环境仍需验收。

## 验收

离线模拟用不含真实密钥的测试数据检查请求结构、响应限制、WAV 解码、时序、取消及工程打包。它不能确认账户权限、真实语音效果或 iPhone 原生导出。

```sh
bash MiMoSettingsTests/run.sh
bash MiMoWireTests/run.sh
bash MiMoIntegrationTests/run.sh
bash FilmAudioTests/run-film-audio-tests.sh
```

在 Mac 上按原有方式用 XcodeGen 生成工程并签名后，建议用你的密钥先测试一句简短的中文，确认 MiMo 配音和同一台词的系统旁白都能成功，再试四镜短片、口型、配乐混音、工程包导入与有声 MP4。设备网络或代理问题先检查设备能否访问官方 API，不要关闭 HTTPS 校验。
