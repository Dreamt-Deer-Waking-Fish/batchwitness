# BatchWitness

**换了构建环境，还有一台机器能接下整个任务吗？** BatchWitness 是一个用 MoonBit 写的清单比较库。它能找到最短的失效请求，精确计算有多少种搭配发生变化，并给出保住全部旧请求最少要补的格子。

[动手试三件工具](https://dreamt-deer-waking-fish.github.io/batchwitness/#zh/first) · [离线网页版](https://github.com/Dreamt-Deer-Waking-Fish/batchwitness/releases/download/v0.1.0/batchwitness.html) · [SHA256SUMS](https://github.com/Dreamt-Deer-Waking-Fish/batchwitness/releases/download/v0.1.0/SHA256SUMS) · [Mooncakes](https://mooncakes.io/docs/Dreamt-Deer-Waking-Fish/batchwitness) · [English](README.md)

| 同一任务需要三件工具 | cmake | g++ | gradle |
| --- | :---: | :---: | :---: |
| 旧表 · old | ✓ | ✓ | ✓ |
| 新表 · x | ✓ | — | ✓ |
| 新表 · y | ✓ | ✓ | — |
| 新表 · z | — | ✓ | ✓ |

新表里任意两件都能在一行里找齐，三件一起却不行。打开演示，取消 **g++**，就能看到 **x** 满足请求。重新勾选它，点「在副本上补齐并复查」。只给 **x** 补上这一格，全部七种非空请求就都能满足。点「复原」回到最初的比较。

## 两个逐项比较容易漏掉的变化

| 打开固定样本 | 要检查的组合 | 结果 |
| --- | --- | --- |
| [Ubuntu 构建镜像文档](https://dreamt-deer-waking-fish.github.io/batchwitness/#zh/runner-day) | 两边都有的 142 个名称，两两搭配 | 原本可用的 **6,792** 对里有 **29** 对失效。Ansible 2.21.6 和 Ant 1.10.15 仍然分别在列，却再也找不到共同的一行。 |
| [Prefect 锁文件](https://dreamt-deer-waking-fish.github.io/batchwitness/#zh/wheel-broad) | 放宽 wheel 文件名标签条件后，从 343 个包名里任选三项 | **6,666,891** 种三项组合里，恰好 **1** 组首次满足。`pywin32`、`pyyaml-ft` 和 `ray` 现在能在 W13 同时找到。 |

把 Ubuntu 的范围切到「全部名称」，失效的双项组合会增加到 **2,197** 对，因为此时还计入了名称本身消失的情况。两种统计使用完全相同的清单。[八个示例、来源版本和提取规则](examples/README.md)

这些样本只比较公开文档里的记录。每行列出彼此独立的条件，匹配成功不能保证真的能安装或运行。网页加载完即可离线使用，清单仅在页面内处理。导出全表实验会包含原始输入，分享前请留意其中的私有数据。

## 换成自己的清单

在网页中点「自定义清单」，粘贴这份[输入](examples/first.json)，每次改一格。请求中的所有名称必须出现在**同一行**，才能判为满足。

```json
{
  "format": "batchwitness/1",
  "domain": "tools",
  "semantics": "independent",
  "before": [{"id": "old", "items": ["cmake", "g++", "gradle"]}],
  "after": [
    {"id": "x", "items": ["cmake", "gradle"]},
    {"id": "y", "items": ["cmake", "g++"]},
    {"id": "z", "items": ["g++", "gradle"]}
  ]
}
```

## 从源码运行

安装 [MoonBit](https://www.moonbitlang.com/download/) 和 Node.js 20 或更新版本。库只依赖 MoonBit 标准库，无需安装 npm 包。在源码根目录执行以下命令。

```sh
moon build --target js --release
node tools/batchwitness.mjs examples/first.json
node tools/build_demo.mjs
```

报告中 `relation = reduced`，`lost.request = ["cmake","g++","gradle"]`，`gained = null`，`restoration.additions = 1`。三种补一格的方案中，补 `g++` 占用的字节最少。打开 `_build/batchwitness.html` 即可操作，页面顶部可切换中英文。

```sh
node tools/batchwitness.mjs --impact examples/runner-day.json
node tools/batchwitness.mjs --impact --fail-on-loss examples/wheel-broad.json
node tools/batchwitness.mjs --fail-on-loss examples/first.json
```

1. 第一条返回两种范围的统计，`retained.bySize[1].lost` 是字符串 `"29"`。下标 1 对应每组两项。组合数以十进制字符串返回，避免精度损失。
2. 第二条退出码为 **0**。新支持的请求增加了，旧请求仍然全部可用。
3. 第三条能正常输出报告，退出码为 **1**。门禁始终检查**全部名称、全部项数**的失效。输入或用法错误返回 **2**，构建或内部错误返回 **3**。路径写成 `-` 可读标准输入。

[输入限制](docs/manifest.md) · [审计报告与 CI 门禁](docs/report.md) · [精确计数与实例](docs/impact.md)

## 在 MoonBit 中接入

在任何 Moon 工作区以外新建一个空目录，把下面两行保存为 `moon.mod`，再执行安装命令。

```text
name = "example/consumer"
version = "0.1.0"
```

```sh
moon add Dreamt-Deer-Waking-Fish/batchwitness@0.1.0
```

保留更新后的 `moon.mod`。打开[可运行示例](docs/consumer.md#install-from-mooncakes)（[固定版本](https://github.com/Dreamt-Deer-Waking-Fish/batchwitness/blob/v0.1.0/docs/consumer.md#install-from-mooncakes)），只取其中 `consumer/moon.pkg` 和 `consumer/main.mbt` 两段，分别存为同目录的 `moon.pkg` 和 `main.mbt`。

```sh
moon run . --target wasm-gc --release
moon run . --target js --release
```

两个后端各输出两行 `true`。程序会检查拆开一行后的组合变化和最少补项数。[同一个示例](docs/consumer.md)也可以用本地源码接入。

| MoonBit 接口 | 可以回答的问题 |
| --- | --- |
| `catalog`、`coverage` | 哪些目标行可以独自接下某一来源行的所有请求？ |
| `differences` | [最短失效或新增请求](docs/algorithm.md)是什么？在哪些行满足？其他行各缺什么？ |
| `impact` | 各有多少种组合保留、失效、新增？可查看每组 1 至 8 项的明细，以及覆盖所有项数的非空可用组合总计。 |
| `restore` | 想保住**所有**旧请求，至少要[给目标行补几格](docs/repair.md)？模拟前先检查 `plan.fits_limits()`。 |
| `parse_manifest`、`audit_json`、`impact_json` | 如何通过 JSON 字符串接入这些能力？ |

[公开接口](pkg.generated.mbti)支持每侧最多 8 行，每行最多 4,096 个原始条目。一次比较的标识符字节预算是 1 MiB。名称区分大小写，采用不含空格的可见 ASCII。重复项占用输入预算，计算集合时只算一份。任何非空子集都可以作为请求。补项可能额外放开某些组合，实际环境也未必允许这样的调整。

## 验证与扩展

用 `moon run cmd/demo --target wasm-gc --release` 运行纯 MoonBit 示例。准备 Python 3.11 以上版本和 Node 20 以上版本后，执行 `python -B tools/verify.py`。Windows 也可使用 `py -3.11 -B tools/verify.py`。在干净的 Git 仓库中还能执行 `python -B tools/check_package.py`。验证会对照 JS 与 Wasm-GC、运行文档里的下游程序，并用独立算法检查反例、计数和补项成本。

[验证方法与工具链](docs/verification.md) · [CI 记录](https://github.com/Dreamt-Deer-Waking-Fish/batchwitness/actions/workflows/ci.yml) · [实测数据](docs/measure.md) · [MIT](LICENSE) · [第三方声明](docs/verification.md#sources-and-limits)
