# BatchWitness

Linux 清单列出了 GCC，macOS 清单列出了 Clang。单独查询各有一台，若要求在同一台同时提供两项，结果为空。打开[可执行测试](catalog_test.mbt)查看完整输入与预期值。

这里处理同一有限域内可自由组合的非空请求。标识区分大小写，使用 1 到 128 个非空格可见 ASCII 字符，行名在一份清单内唯一。限制为每侧 8 行，每行和每个请求最多 4,096 项，单份清单的全部标识合计不超过 1 MiB。重复项在校验时计入成本，查询时去重等价。版本推断、互斥、容量与安装结果均不在模型内。

安装 MoonBit 和 Node.js 后，在仓库根目录依次运行 `moon test --target wasm-gc` 和 `moon test --target js`。无需第三方运行包。

[English](README.md) · [MIT](LICENSE)

校验按原始输入顺序报告首个错误。查询结果按 ASCII 行名排序，合法但未知的能力匹配零行。`snapshot()` 导出的是去重后的行，重新构造时按这次实际输入计费。原始字节数并非集合自身的属性。

## 查看迁移

调用 `@batchwitness.coverage(before, after)`。正向逐行列出能完整接住旧行的所有新行，反向交换两侧。Vacant 表示没有非空请求，Stranded 表示整行失去去处。将 GCC 与 Clang 所在的一行拆成两个互不相交的行会缩小范围，合并会扩大，同时替换能力则可能有得有失。

两侧须声明相同的域。两份原始标识合计不超过 1 MiB，两个域名分别计数。这里不评价金钱成本、安装可行性和版本高低。

先校验域，再计算字节。`PAIR_BUDGET` 限制的是一次双输入操作。一份超过 512 KiB 的合法清单与自身比较也会返回标明合计字节数的错误。Equivalent 只代表两侧能接收的非空请求族相等，空行和被覆盖的冗余行可能不同。

## 找出最短变化

`differences(before, after)` 分别报告丢失和新增方向。每个反例列出条目数最少的请求、能接收它的全部源行和每一目标行缺少的全部条件。并列时按排序后元组的 ASCII 字典序决定。[算法与反例](docs/algorithm.md) · [测试](difference_test.mbt)

## 导入清单

见[完整输入和校验规则](docs/manifest.md)。将文件内容交给 `parse_manifest` 后比较 `manifest.before` 和 `manifest.after`，再用 `manifest.encode()` 导出有序、去重的清单。

[重现两种压力样例](docs/measure.md) · [用另一种算法核验答案](docs/algorithm.md#rechecking-an-untrusted-claim)

## 计算最少补项

`restore(before, after)` 计算在现有目标行上最少加多少个条目，才能接住**全部旧请求**。共用一个缺口时只补一次。若无目标行且仍有请求，返回 `NoDestination`。计算不含安装和容量限制。按规范化清单重放前先查 `plan.fits_limits()`。并列时先减少超宽行，再减少新增字节。若仍超限，花费更多的方案可能可用。[最优性、并列和限制](docs/repair.md) · [直接枚举与回放](repair_test.mbt)

## 从文件审计一次变更

安装 MoonBit 和 Node 20 以上版本，先运行 `moon build --target js --release`，再运行 `node tools/batchwitness.mjs examples/first.json`。新清单能分别满足任意两项，但没有一行同时列出全部三项。输出的 `relation` 为 `reduced`，`lost.request` 有三个名字，恢复旧请求集合只需补一格。文件名前加 `--fail-on-loss` 可让旧请求失效时返回退出码 1。库入口为 `audit_json`。[报告字段、补项验证与退出码](docs/report.md)

## 在不同输入上复算

[八个示例及其原始来源](examples/README.md)涉及构建工具、两版锁文件的 wheel 文件名，以及假设的路径分组。依次试试 Ubuntu 三项投影、同一时点的更大提取范围和当天稍后的清单。最短失效请求分别为三项、两项、一项。前两次变的是提取范围，最后一次变的是时点。构建 JS 后运行 `python tools/check_examples.py` 即可在本地双向核对，另用独立搜索检查最少补项。
