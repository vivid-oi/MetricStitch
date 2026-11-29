# MetricStitch

MoonBit 增量指标累积、检查点恢复与有界乱序处理库，采用 Apache-2.0。
适合遥测网关、本地指标代理和离线 OTLP 排障工具开发者。

## 快速运行

仓库验证工具链为 `moonc 0.10.19+bee578715`。从仓库根目录运行：

```sh
moon update
moon run --target wasm examples/counter
moon run --target wasm examples/reorder
moon run --target wasm cli -- replay-to examples/session.json session-receipt.json
moon run --target wasm cli -- inspect session-receipt.json
moon run --target wasm cli -- export session-receipt.json session-otlp.json
```

输出文件必须尚不存在。示例包含连续两段 Counter、Gauge、显式桶 Histogram；
第二段 Counter 累积为 7.5、Histogram 数量为 4、Gauge 为 11。
样例由官方 OTLP 示例改编，数值与区间为演示数据，来源见 [SOURCES](SOURCES.md)。

## 接入自己的 MoonBit 模块

在自己的 MoonBit 模块中添加注册表依赖：

```sh
moon add vivid-oi/metricstitch@0.4.0
```

在 `moon.pkg` 导入 `"vivid-oi/metricstitch"`。源码工作区仍可使用 `moon.work`
同时列入本库与自己的模块。现成独立模块演示：

```sh
moon -C integration run --target wasm consumer
moon run checks/package.mbtx
moon run checks/registry.mbtx
```

第二条会打包、审查归档内容，在临时目录解包后运行测试并供独立模块使用。
第三条用于发布后验证，从注册表安装到无工作区覆盖的干净模块，检查关键源码
并在 Wasm、Wasm-GC、JavaScript 实际运行。检查命令均不会发布新版本。
外部依赖首次解析需要网络；Unix 环境需要 `unzip`，
Windows 使用系统 `tar`。完整类型和方法见 [公开接口](pkg.generated.mbti)。

## 能力与边界

| 已实现能力 | 明确限制 |
|---|---|
| 非负 Int64／有限非负 Double 单调 Sum 累积 | 不接受负增量或同序列数值种类切换 |
| 显式桶和指数 Histogram 累积，Gauge 校验透传 | 指数 scale -10..20；零阈值变化明确拒绝；未知字段不丢弃 |
| 原子请求与序列回放、检查点、回执、安全文件输出 | 单写者顺序由调用方保证；不保证恰好一次交付 |
| 稳定错误码与带索引的诊断路径 | `check` 返回第一项语义错误；语法和 I/O 错误走 stderr |
| 类型化点及 OTLP 的有界乱序缓冲、载荷绑定和完整恢复 | 调用方推进 watermark；原有严格入口行为不变 |
| 状态统计与显式归档 | 调用方负责持久化、归档路由和送达确认 |
| 不重叠状态归档合并，保留累计起点与最后重试窗口 | 任意重叠身份明确拒绝，不自动相加 |
| 显式直方图精确粗化及状态迁移 | 目标边界必须是原边界的子集，不插值 |
| NDJSON 流式回放、接续与原子文件导出 | 单行 4 MB；接续由调用方提供剩余记录 |
| 完整缺口诊断及原始 OTLP 指标上下文 | 不推测未知序列缺失的起点 |
| 相邻相同元数据分组合并 | 不聚合点值、不重排、不删除空容器 |
| 检查点逐序列、逐字段差异报告 | 明确预算，不作为血缘证明或状态补丁 |
| 原始 NDJSON 与回执成对核验 | 需要可信源文件与续接种子，不认证送达 |

核心支持 Wasm、Wasm-GC、JavaScript、Native；异步 CLI 支持 Wasm、Native。
CI 在 Linux、macOS、Windows 实际运行原生测试、示例和回放。

## 进一步验证

- [真实 Collector 接入与独立消费模块](docs/collector.md)：固定 0.166.0，
  仅回环网络，无需私有监控平台。
- [乱序处理契约与恢复流程](docs/reordering.md)：容量、窗口、冲突、失败回滚。
- [现有 OTLP 文件的乱序工作流](docs/otlp-reordering.md)：保留元数据、保存回执、恢复与导出。
- [缺口定位与补采](docs/pending-diagnostics.md)、[流式回放](docs/streaming.md)、[OTLP 分组压缩](docs/compaction.md)。
- [精确粗化](docs/coarsening.md)、[归档合并](docs/state-handoff.md)：完整 API、示例与拒绝条件。
- [检查点比较](docs/state-diff.md)、[成对回放核验](docs/replay-audit.md)：定位恢复差异与错误回执。
- [规模与基准方法](docs/performance.md)：记录实测条件和剩余复制成本。
- [兼容性与发布步骤](docs/release.md)：接口、检查点与打包验证范围。

网络接收、多写者协调尚未实现。指数直方图范围见[详细契约](docs/exponential.md)。
