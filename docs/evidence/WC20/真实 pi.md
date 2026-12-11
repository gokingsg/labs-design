# WC20 · 真实 pi

本轮未启用 `LABS_WC20_LIVE`，未调用真实 pi 或模型，未验证本机登录状态。

已安装并登录 pi 的环境可主动运行：

```sh
cd apps/macos
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
LABS_WC20_LIVE=1 swift test --filter 'WC20PiAgentRunnerTests/testLivePiWhenRequested'
```

该测试要求模型只回答 `OK`，并把模型名、耗时与结果写回本文件；运行器失败时只记录耗时与中文错误原因。
