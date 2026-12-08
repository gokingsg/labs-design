# Alpha 回放夹具

`MockAlphaTransport(directory:)` 读取本目录下所有 `*.json`，一个文件描述一个工作流。回放结果一律标记 `mock = true`，**不得当作真实平台输出**（docs/19 D6，AGENTS 硬规则 4）。

| 字段 | 必填 | 说明 |
|---|---|---|
| `workflowId` | 是 | 工作流 id，回放按它匹配 |
| `notes` | 建议 | 数据来源；手写样例要写明「不是真实平台输出」 |
| `access` | 否 | `accepted` / `accountExpired` / `webAppDisabled` / `accountDenied` / `noPublishedVersion` / `unreachable`；缺省为 `unreachable` |
| `run` | 否 | 非流式结果体 `{status, outputs, elapsed_time_ms, request_id, error:{message}}` |
| `stream` | 否 | SSE 帧数组 `[{event, data}]`；遇到终止帧（`workflow.completed`、`auth.*`、`node.aborted` 等，规则同 `workflow-stream.js`）停止 |
| `upload` | 否 | `{fileId}`，上传任意文件都返回它 |
| `files` | 否 | `{<fileId>: {mime, base64}}`，供下载 |

只有 `stream` 时，`run()` 取终止帧作为结果；只有 `run` 时，`runStream()` 合成一帧 `workflow.completed`。

真实账号可用后（D6），可把平台的真实响应脱敏后另存为夹具，`notes` 写明录制日期与工作流版本。
