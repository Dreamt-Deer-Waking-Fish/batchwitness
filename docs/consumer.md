# Use BatchWitness as a library · 接入示例

## Install from Mooncakes

Create an empty directory outside any Moon workspace. Save these two lines as `moon.mod` in that directory. No template or local checkout is needed. 在任何 Moon 工作区以外新建空文件夹，在里面新建只有以下两行的 `moon.mod`。

```text
name = "example/consumer"
version = "0.1.0"
```

```sh
moon add Dreamt-Deer-Waking-Fish/batchwitness@0.1.0
```

Keep the updated `moon.mod`. Copy the contents of **only** the `consumer/moon.pkg` and `consumer/main.mbt` blocks below into `moon.pkg` and `main.mbt` next to it. Run both commands in the same directory. Both runs should print `true` twice.

在该目录运行上述安装命令。保留更新后的 `moon.mod`，只把下文的 `consumer/moon.pkg` 和 `consumer/main.mbt` 两段分别存成同目录的 `moon.pkg` 和 `main.mbt`。运行下面两条命令，每次都应输出两行 `true`。使用本地源码时，按下一节另建工作区。

```sh
moon run . --target wasm-gc --release
moon run . --target js --release
```

## Use a local checkout · 本地接入

Start with a new parent folder containing the checkout as `library` and an empty sibling `consumer`. Name the folders exactly as shown, or change the entries in the workspace file. This uses local modules. No published registry dependency is required.

在空目录下将本项目的源码文件夹命名为 `library`，旁边另建 `consumer`。在父目录和子目录按下列相对路径新建四个纯文本文件。模块名、版本与本仓库的 `moon.mod` 一致。它们在本地工作区内解析，不必先发布。下游测试直接使用下面的四段内容。

### `moon.work`

```text
members = ["library", "consumer"]
```

### `consumer/moon.mod`

```text
name = "example/consumer"
version = "0.1.0"
import { "Dreamt-Deer-Waking-Fish/batchwitness@0.1.0" }
```

### `consumer/moon.pkg`

```text
import { "Dreamt-Deer-Waking-Fish/batchwitness" }
pkgtype(kind: "executable")
```

### `consumer/main.mbt`

```mbt
fn main {
  let hosts : Array[@batchwitness.Row] = [
    { id: "linux", items: ["gcc"] },
    { id: "mac", items: ["clang"] },
  ]
  guard @batchwitness.catalog("tools", hosts, Independent) is Ok(c) else {
    abort("invalid inventory")
  }
  let original : Array[@batchwitness.Row] = [
    { id: "both", items: ["gcc", "clang"] },
  ]
  guard @batchwitness.catalog("tools", original, Independent) is Ok(old) else {
    abort("invalid original inventory")
  }
  guard @batchwitness.impact(old, c) is Ok(change) else {
    abort("comparison failed")
  }
  guard change.full.totals.kept.equal_int(2) &&
    change.full.totals.lost.equal_int(1) &&
    change.retained.totals.kept.equal_int(2) &&
    change.retained.totals.lost.equal_int(1) &&
    change.retained.totals.gained.is_zero() &&
    change.retained.by_size[1].lost.equal_int(1) &&
    change.full.totals.gained.is_zero() else {
    abort("unexpected counts")
  }
  guard @batchwitness.restore(old, c) is Ok(Minimum(plan)) else {
    abort("missing plan")
  }
  guard plan.additions == 1 && plan.fits_limits() else {
    abort("expected one feasible addition")
  }
  println(c.matching(["gcc"]) == Ok(["linux"]))
  println(c.matching(["gcc", "clang"]) == Ok([]))
}
```

From the parent folder, run the following commands. 从父目录开始执行。

```sh
cd consumer
moon run . --target wasm-gc --release --frozen
moon run . --target js --release --frozen
```

Each run prints two lines. 每次运行应输出两行。

```text
true
true
```

The old row offers three requests. The split preserves the two singletons and loses exactly one pair. The program checks the [exact totals and the size-two count](impact.md) and a [one-cell repair](repair.md) before printing the two query results. Only the Linux row supplies gcc. Neither row supplies both tools, so the second list of matches is empty and both checks print true.

原来一行可以满足三个非空请求。拆分后两种单项都在，唯一的双项组合失效。程序先核对总数、第二档失效数及补一格就能恢复的方案，再打印两项查询结果。第一项只有 Linux 行能满足。第二项要求在同一行找到两件工具，命中行应为空，所以第二个断言也为真。若要换成自己的清单，先核对 [输入约束](manifest.md) 与 [公开接口](../pkg.generated.mbti)。

From the original project root, `python -B tools/cross_backend.py` recreates this consumer inside the ignored `_build` folder, checks these exact outputs on both backends, then compares complete reports. 它只在构建目录内写入测试用例，不修改上面的文档或你的消费端项目。
