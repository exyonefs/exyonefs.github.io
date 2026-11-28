---
title: "PHP 8.6 正式发布，Node.js 26 进入 LTS：运行时的新功能盘点"
date: 2026-11-26
categories: [devlog]
tags: [php, frontend]
---

今天是感恩节。本周内有两项运行时更新值得记录：PHP 8.6 于 11 月 19 日发布；Node.js 26 在 10 月 28 日进入长期支持，代号“Lithium”，支持至 2029 年 4 月。两者的发布窗口与感恩节重合。此外，部分开发工具在此期间提供限时折扣，例如 JetBrains 的新订阅与升级在 11 月 25 日至 12 月 2 日享受 40% 折扣。以下分别列出 PHP 8.6 与 Node.js 26 值得关注的变化。

## PHP 8.6

### 部分函数应用

部分函数应用（Partial Function Application，PFA）允许在调用函数时预先填入一部分参数，返回一个等待其余参数的闭包。PHP 8.6 用 `?` 作为占位符标记待填充的位置。

例如，`str_replace(' ', '-', ?)` 返回一个闭包，该闭包接受一个字符串参数，将其中空格替换为连字符。调用这个闭包时只需传入待处理的字符串：

```php
$makeSlug = str_replace(' ', '-', ?);
$makeSlug('Hello World'); // Hello-World
```

PFA 与 PHP 8.5 引入的管道运算符 `|>` 配合时作用更明显。管道运算符要求每一段的可调用对象恰好接收一个参数，而 PFA 正好可以把多参数函数“裁剪”成单参数形式：

```php
$output = 'Hello World' |> str_replace(' ', '-', ?) |> strtolower(...);
```

在此之前，实现同样的预填充效果需要手写闭包或箭头函数。PFA 减少的是这类样板代码，不改变函数本身的行为。

### `clamp()` 函数

`clamp()` 将数值限制在给定区间内：值在区间内时原样返回，低于下界时返回下界，高于上界时返回上界。对于需要把输入收敛到有效范围的场景，它替代了此前常见的 `max($min, min($max, $value))` 写法。

### `Time\Duration` 类

`Time\Duration` 是一个表示经过时长的 `final readonly` 类，精度为纳秒。它提供按单位创建实例的工厂方法、算术方法和比较支持。此前 PHP 没有专门的时长类型，超时、重试间隔这类语义通常用整数秒或 `DateInterval` 表达，前者丢失单位，后者面向日历日期而非纯粹的时长。`Duration` 把“一段经过的时间”变成了独立的类型。

### `Io\Poll` 轮询 API

新的轮询 API 位于 `Io\Poll` 命名空间，用于同时监测多个流上的事件，并根据操作系统选择可用的后端（如 `epoll`）。PHP 此前在 I/O 多路复用方面只有 `stream_select()`，其扩展性受限于文件描述符数量和遍历开销。新 API 首先服务于 PHP 内部——PHP-FPM 和 ZTS 模式下的信号处理——同时也向用户空间开放，ReactPHP、Amp 这类异步框架可以在底层使用它。需要注意，这个 API 本身不引入异步特性，它只是提供了比 `stream_select()` 更合适的轮询接口。

### 只读属性的默认值

在 PHP 8.6 之前，`readonly` 属性不能在声明时赋默认值，这是只读属性引入时有意设定的限制，因为带默认值的只读属性在语义上接近常量。PHP 8.4 允许在接口中定义属性钩子之后，情况发生了变化：一个类实现接口中声明的只读属性时，用一个固定的默认值来满足契约是合理的。PHP 8.6 因此允许 `readonly` 属性声明默认值。

### 会话安全默认值收紧

PHP 8.6 修改了会话相关的三个默认配置：`session.use_strict_mode` 默认为 `1`，`session.cookie_httponly` 默认为 `1`，`session.cookie_samesite` 默认为 `"Lax"`。严格模式会拒绝客户端提供的、未经服务端生成的会话 ID，`HttpOnly` 阻止脚本读取会话 Cookie，`SameSite=Lax` 限制跨站请求携带会话 Cookie。这些默认值在此前的版本中已经可以手动开启，PHP 8.6 将它们改为开箱即用的状态。

依赖跨站会话流程的应用——嵌入式组件、单点登录、跨域回调——需要检查这些新默认值是否影响现有行为。

### 性能与弃用

PHP 8.6 包含若干微基准层面的改进，涉及字符串、数组和 JSON 函数，但没有公布统一的提速比例。ZTS 模式的运行时开销约减半，JSON 编码与部分数组操作的路径有所优化。这些变化属于实现层面的调整，不对语言语义产生影响。

弃用方面，将函数命名为 `readonly`、向 `define()` 传入第三个参数、`finally` 块中的 `return` 等写法在 8.6 中被标记为弃用。弃用不等于移除，现有代码仍可运行，但会在迁移到后续版本时逐步失效。

## Node.js 26

### Temporal API 默认启用

Node.js 26 中最显著的变化是 Temporal API 不再需要实验性标志，默认可用。Temporal 是 ECMAScript 提案中用于替代 `Date` 的日期时间 API，以不可变值表示时间点、时区感知的日期时间、纯日期、纯时间和时长。

`Date` 的核心问题在于可变性、时区处理依赖本地环境、以及月份从 0 开始等历史设计。Temporal 的 `ZonedDateTime` 携带 IANA 时区标识，夏令时偏移由 API 本身处理；`Duration` 表示时长；`Instant` 表示时间戳。对于需要在服务端做跨时区计算的场景，这些类型减少了手动管理偏移量的代码。

社区反馈整体积极，也有开发者指出，此前为了弥补 `Date` 的不足已经引入了辅助库，迁移到原生 Temporal 需要相应的调整。

### V8 14.6

Node.js 26 搭载 V8 14.6.202.33，对应 Chromium 146。这个版本带来了两个语言层面的辅助方法：

`Map.prototype.getOrInsert()` 和 `getOrInsertComputed()` 实现了“存在则返回，不存在则插入默认值”的单步操作，`WeakMap` 上也有对应版本。`Iterator.concat()` 用于将多个可迭代对象串联为一个迭代器。

V8 14.6 同时对 JIT 和垃圾回收做了常规改进，但这些属于引擎内部的调整，不改变开发者可见的接口。

### Undici 8 与 HTTP/2

内置 `fetch()` 的实现升级到 Undici 8.0.2。在支持 HTTP/2 的服务端面前，多个请求可以复用同一条连接，减少建立连接的开销。API 本身没有变化，升级不需要修改调用代码。

在 Vercel Functions 等平台上，如果需要保持 HTTP/1.1，可以通过 `VERCEL_FETCH_DISABLE_H2` 环境变量关闭 HTTP/2。

### 原生 TypeScript 类型剥离稳定

Node.js 从 22.6 开始提供 TypeScript 类型剥离的实验性支持，23.6 起默认启用。Node.js 26 移除了 `--experimental-transform-types` 标志，类型剥离成为运行 `.ts` 文件的唯一内置模式，实验性警告不再出现。这意味着 `node file.ts` 可以直接运行，前提是代码只使用可擦除的类型语法，不依赖 `enum`、`namespace` 等需要代码生成的 TypeScript 特性。

### `require(esm)` 稳定

在 Node.js 26 中，从 CommonJS 同步 `require()` 一个 ESM 模块的行为已经标记为稳定。限制仍然存在：目标模块如果使用了顶层 `await`，`require()` 会抛出错误，此时需要改用动态 `import()`。这一变化降低了 CommonJS 与 ESM 混合项目中的摩擦，但并没有消除两种模块系统之间的全部差异。

### 内置 SQLite、`.env` 加载与权限模型

Node.js 26 延续了将常用外部依赖收进运行时的方向。`node:sqlite` 提供内置的 SQLite 接口，`node --env-file` 直接加载 `.env` 文件，`--watch` 和权限模型也已在当前版本线中可用。这些功能在 Node.js 24 LTS 中已经出现，Node.js 26 的 LTS 状态使它们进入长期支持的覆盖范围。

### 移除与迁移注意事项

Node.js 26 移除或弃用了一批旧接口：

- `http.Server.prototype.writeHeader()` 被完全移除，应使用 `writeHead()`。
- `_stream_readable`、`_stream_writable`、`_stream_duplex`、`_stream_transform`、`_stream_passthrough` 等内部流模块被移除。
- `module.register()` 进入运行时弃用状态。
- `--experimental-transform-types` 标志被移除。

`NODE_MODULE_VERSION` 更新为 `147`。任何包含原生插件的依赖——数据库驱动、加密库、图像处理库等——都需要针对 Node.js 26 重新编译或更新预编译二进制。此外，构建 Node.js 26 的 GCC 最低版本要求提高到 13.2。

## 升级时需要确认的事项

PHP 8.6 的会话默认值变化会影响依赖跨站 Cookie 的流程，升级前应检查单点登录、嵌入式组件和跨域回调的行为。`readonly` 属性默认值和 PFA 属于新增能力，不破坏现有代码，但弃用项会在未来的主版本中移除。

Node.js 26 的迁移成本集中在两处：原生插件需要重新编译，以及 `writeHeader()` 和 `_stream_*` 模块的移除可能影响仍然引用这些接口的代码。Temporal、Undici 8 和 `require(esm)` 属于可直接使用的能力，不需要修改现有调用。