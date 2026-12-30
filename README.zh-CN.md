# BatchWitness

[English](README.md) · [本地接入](docs/consumer.md) · [八个示例与来源](examples/README.md) · [公开接口](pkg.generated.mbti) · [MIT](LICENSE)

[打开交互演示](https://dreamt-deer-waking-fish.github.io/batchwitness/) · [Mooncakes 模块](https://mooncakes.io/docs/Dreamt-Deer-Waking-Fish/batchwitness) · [构建与测试记录](https://github.com/Dreamt-Deer-Waking-Fish/batchwitness/actions/workflows/ci.yml)

**构建任务同时需要三件工具。** 换掉旧镜像后，每一件工具仍在，任意一对也有共同去处。下表里却没有一行能满足三项。检查所有工具的并集，甚至逐对检查，都会漏掉这次变化。

|候选环境|cmake|g++|gradle|
|---|:---:|:---:|:---:|
|旧版 · old|✓|✓|✓|
|新版 · x|✓|—|✓|
|新版 · y|✓|✓|—|
|新版 · z|—|✓|✓|

这个合成例子只比较清单。BatchWitness 在两个方向各找一个条目数最少的差异，列出全部可接受的来源行及每个目标的缺项，再求出保留全部原有请求需要增补的最少格数。它不推断软件能否安装。并列时只返回一个确定的代表解。

## 三步复现

安装 [MoonBit](https://www.moonbitlang.com/download/) 和 Node.js 20 或更高版本。实测版本为 `moon 0.1.20261218` 和 `moonc 1.0.0-rc3+59b6157b9`。核心只用 MoonBit 标准库，无需 npm 安装、密钥或在线服务。演示默认中文，点击顶部的 **English** 切换语言。在仓库根目录运行以下命令。

```sh
moon build --target js --release
node tools/batchwitness.mjs examples/first.json
node tools/build_demo.mjs
```

第二条命令应给出 `relation = reduced`、`lost.request = ["cmake","g++","gradle"]`、`gained = null`、`restoration.additions = 1`。给 x、y、z 任一行补上各自的缺项都只需一格，且均不超宽。g++ 只占 3 字节，比 cmake 和 gradle 都短，所以选在 x 上补 g++。

第三条命令生成 `_build/batchwitness.html`。请打开这份单页，源码里的 `demo/index.html` 只是模板。浏览器限制本地脚本时，可在仓库根目录运行 `python -m http.server 8080 --bind 127.0.0.1 --directory _build`，访问 `http://127.0.0.1:8080/batchwitness.html`，用完按 Ctrl+C 关闭。页面内嵌 MoonBit JS 后端和八个示例，可切换中英文。

1. 首屏取消 g++，目标 x 能满足余下两项。重新选择 g++，三个目标都缺一项。
2. 点“在副本上补齐并复查”。x 现在满足三项。交换方向保留模拟副本，复原会清除补项并回到初始方向。
3. 展开底部面板查看原始清单、当前输入、报告和导出预览。可以粘贴自己的清单。导出包含原始输入、修改和选择，涉及私人信息时请妥善保管。实验文件不能直接当清单导入。

## 在自己的 MoonBit 包中调用

从 Mooncakes 安装时，在工作区以外的空目录内，把下面两行存为 `moon.mod`，然后运行安装命令。

```text
name = "example/consumer"
version = "0.1.0"
```

```sh
moon add Dreamt-Deer-Waking-Fish/batchwitness@0.1.0
```

保留命令更新后的 `moon.mod`，只复制[调用示例](docs/consumer.md#install-from-mooncakes)（[GitHub 定版](https://github.com/Dreamt-Deer-Waking-Fish/batchwitness/blob/v0.1.0/docs/consumer.md#install-from-mooncakes)）中的 `moon.pkg` 和 `main.mbt`。执行 `moon run . --target wasm-gc --release` 和 `moon run . --target js --release`，每次都应输出两行 `true`。

按[四个文件的本地例子](docs/consumer.md)在 `moon.work` 中列出本地库和调用程序，在调用方的 `moon.mod` 引入模块及版本，在 `moon.pkg` 导入包。无需先发布。脚本会用文档给出的四段原文实测。

例子中同一份清单有 Linux 和 macOS 两行。只有 Linux 有 gcc，只有 macOS 有 clang。要求在一行内同时提供这两件工具时命中为空。查看[可执行查询测试](catalog_test.mbt)。

|调用|能回答的问题|
|---|---|
|`catalog`、`Catalog::matching`|指定的一组要求能落在哪些行？合法的未知名得到零行。|
|`coverage`|哪些来源行能完整迁移？按两方向区分等价、缩小、扩大和有增有减。空来源行没有请求。|
|`differences`、`verify`|哪些请求失效或新增？按项目数最少、排序后元组的 ASCII 字典序裁决。可用另一种算法核验。|
|`restore`|只向已有目标行增加条目，保住全部旧请求最少加几格？多行共用的缺口只计一次。|
|`parse_manifest`、`Manifest::encode`、`audit_json`|如何从 JSON 校验、规范化和生成可读报告？|

可运行 `moon run cmd/demo --target wasm-gc --release` 查看原生 MoonBit 示例。若只想让流水线在出现失效时停止，可运行 `node tools/batchwitness.mjs --fail-on-loss examples/first.json`，应得到相同的报告和退出码 1。正常比较为 0，非法参数或输入为 2，构建或内部错误为 3。[报告协议](docs/report.md)

## 数据约定

- 同一有限域内的任意非空子集均可作为请求，必须由一行同时满足。互斥、容量、跨行调度、版本推断、安装和实际费用不在模型内。选定某一台机器时，直接查询该行往往就够了。
- 每侧最多 8 行，每行和每个请求最多 4,096 个原始条目。标识区分大小写，长度为 1–128 个非空格可见 ASCII 字符。每侧行名唯一，两侧可以重名。手动勾选最多 8 项，全表计算使用所有条目。
- 单表标识总计最多 1 MiB，含域名和行名。双表操作先检查域是否相同，再检查两侧合计不超过 1 MiB，两次域名都要计入。重复项计入输入预算，集合语义忽略重复。校验单表时按输入顺序报告首错。`Catalog::snapshot()` 给出规范化行。回读按新的实际字节计量。[清单格式](docs/manifest.md)
- 等价只指非空请求族相同。若仍有旧请求且目标无行，返回 `NoDestination`。并列最少格数时先减少超宽行，再减少新增标识字节。用 `plan.fits_limits()` 检查规范化副本能否重放。若超限，花费更多的方案仍可能可行。补项也可能引入新组合。[补项算法](docs/repair.md)

## 验证和样例

安装 Python 3.11 或更高版本。运行 `python -B tools/verify.py`，Windows 可用 `py -3.11 -B tools/verify.py`。也可单独运行 `moon test --target wasm-gc` 与 `moon test --target js`。构建 JS 后用 `python -B tools/check_examples.py` 或 `py -3.11 -B tools/check_examples.py` 双向复算八个例子。[复验方法](docs/verification.md)

只有 Git 源码快照或模块包时，解压后运行上面的 `tools/verify.py` 即可。在工作区干净的独立 Git 仓库内还可运行 `python -B tools/check_package.py`。它在本地打包，对照 Git 跟踪清单和当前文件内容，用一份解压副本重跑全部校验，再为两个后端各解压一份，分别在新工作区内由独立项目首次调用。无需登录或发布。

先比较 Ubuntu 的三个工具，再扩大到同一时点的五类提取字段，最后保留字段规则改看当天稍后更新。最短失效请求分别含三项、两项、一项。Prefect 的三个视图检查两版锁内符合给定标签的文件名。路径分组用 Moby 的两个真实路径作假设实验。均不表示真实事故或项目方采用。[数据与提取过程](examples/README.md) · [算法与反例](docs/algorithm.md) · [压力测试](docs/measure.md)
