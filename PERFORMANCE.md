# 性能优化记录

本文记录 BiliLiteOHOS 在 v1.3.0 这一轮性能优化中定位到的问题、具体改动以及实测结果。所有数据来自 Mate 90 Pro Max 真机，网络正常时的单次或多次日志采样，仅作量级参考。

## 日志埋点

播放链路的 `VideoPage`、`StreamProxy` 中保留了轻量的 `[perf]` 日志，只在关键节点打点，不做逐帧、逐数据块输出：

```text
[perf] detail start bvid=...
[perf] video-info 116ms bvid=...
[perf] cover-ready 120ms
[perf] play-flow start trigger=tap
[perf] media-session ready 32ms bvid=...
[perf] playurl=163ms proxy=3ms total=...
[perf] player initialized 178ms
[perf] player prepared 1180ms
[perf] player playing 1220ms
[perf] first-frame 1708ms
[perf] proxy headers ... status=206 ...
[perf] proxy stream done bytes=...
```

查看方式：

```bash
hdc shell hilog -r            # 清空日志
# 打开视频并点击播放
hdc shell hilog -x | grep '\[perf\]'
```

## 优化前后总览

| 方向 | 优化前 | 优化后 |
| --- | --- | --- |
| 视频代理 | 拉满 1MB 分片后才回第一字节，64KB 循环拷贝发送，连接写死 `Connection: close` | 收到上游响应头即开始转发，上游数据块直接发送，客户端断开立即取消上游请求 |
| Range 支持 | `bytes=-N` 后缀范围失效，退化为从头下载 | 透传后缀范围，开放区间按 1MB 截断，响应头使用上游真实 `Content-Range` |
| 封面与首播 | 进入详情页先创建 AVSession 并下载原图封面；点击后串行执行取链接、起代理、建播放器 | 只看封面时不建会话、不下图；点击后取链接、停旧代理、建播放器、初始化会话并行 |
| 列表与图片 | 全部 `List + ForEach`，图片直接拉原图 | 8 个长列表改为 `LazyForEach`，图片按显示尺寸请求缩略图 |
| 播放期开销 | 心跳与进度每 5 秒各一次，每次进度回调刷新界面 | 心跳与进度 15 秒一次，界面进度 500ms 节流且控制栏隐藏时不刷新 |
| 启动与网络 | 多处重复初始化、重复登录校验，首次搜索串行等 3 个请求 | 初始化并发去重、登录校验缓存 5 分钟、启动预热 WBI、请求启用 gzip |

## 1. 视频流代理：流式转发 + Range 修复

**问题**

- `StreamProxy` 使用普通 `http.request` 完整拉取 1MB 分片后才向 AVPlayer 返回响应头，播放器要等整块下载完才能收到第一字节。
- 每次 `conn.send` 固定 64KB 并逐次拷贝、最多等待 16 次异步发送。
- `bytes=-N` 后缀 Range 被忽略，播放器探测文件尾部时会退化成从头下载。
- 每个 Range 请求新建上游请求并写死 `Connection: close`；拖动进度或退出后旧请求仍在继续下载。

**改动**

- 改用 `http.requestInStream`，监听 `headersReceive / dataReceive / dataEnd`，收到响应头就写回本地播放器，后续每个数据块直接转发，不再整块缓冲。
- 单次 Range 请求上限 1MB，开放区间或超大区间自动截断。
- 修复后缀 Range，响应头直接采用上游的 `Content-Range / Content-Length / Content-Type`。
- 每个本地连接维护对应的上游请求，客户端断开时立即注销事件并销毁请求。
- 对明确的视频响应先按 206/200 试发响应头（实测 `requestInStream` 的状态码回调通常晚于响应头约 200ms），状态码返回后再校验。

**实测**

- 点击播放后 `proxy` 监听启动耗时约 3ms。
- 单次代理流化后首帧时间约 1.7 秒，其中 CDN 数据到达（`prepared` 阶段）约 1.18 秒，是主要耗时。

## 2. 图片缩略图 + LazyForEach

**问题**

- 列表卡片只有一百多 vp 宽，却直接请求 1920×1080 等原图，流量、解码内存和滚动压力都很大。
- 搜索、动态、关注、历史、收藏、UP 投稿等长列表全部使用 `ForEach`，分页后会一次性创建所有节点。

**改动**

- 新增 `common/ImageUrl.ets`：对 `hdslb.com / biliimg.com` 图床按组件显示尺寸追加 `@<宽>w_<高>h_1c.webp` 后缀，`.gif` 保留原图。
- 新增 `common/ArrayDataSource.ets`：整体刷新走 `onDataReloaded`，分页追加走逐条 `onDataAdd`。
- 8 个长列表改为 `LazyForEach`：搜索视频、搜索 UP 主、动态、关注、历史、收藏夹、收藏夹内视频、UP 主投稿。

**实测**

同一张视频封面（`bfs/archive/...jpg`）的下载体积：

| 用途 | 请求地址 | 体积 |
| --- | --- | --- |
| 原图 | 原始链接 | 651 KB |
| 列表缩略图 | `@400w_256h_1c.webp` | 5.3 KB |
| 详情页封面 | `@1280w_720h_1c.webp` | 20.7 KB |

列表缩略图体积约为原图的 0.8%，详情封面约为原图的 3.2%。列表视图只渲染视口附近的节点，长列表打开速度和内存占用随之下降。

## 3. 首播链路并行化 + 媒体会话延迟初始化

**问题**

- 进入详情页时先 `await initMediaSession()`（创建并激活 AVSession、另外下载原图封面并解码）才隐藏加载状态显示封面。
- 点击播放后串行执行：停止旧代理 → 取播放地址 → 启动代理 → 创建播放器 → 等待数据。
- 列表跳转只带 `bvid`，详情接口返回前没有封面可显示。

**改动**

- 只看封面时不创建 AVSession、不下载通知封面；点击播放后才初始化媒体会话，并处理初始化期间页面退出、提前设置播放状态的情况。
- 点击播放后，取播放地址、停止旧代理、创建播放器、初始化媒体会话并行进行。
- 列表跳转视频页时带上封面与标题，详情接口返回前即可显示封面；切换合集时同步更新。

**实测**

- 封面页：`video-info 116ms` → `cover-ready 120ms`，页面阶段不再等待媒体会话。
- 点击播放：`media-session ready 32ms`、`playurl 163ms`、`proxy 3ms`、`player initialized 178ms`、`player prepared 1180ms`、`first-frame 1708ms`。
- 首帧时间由 CDN 数据到达（`prepared`）主导，并行化把取链接、建播放器、初始化会话的等待隐藏在数据加载阶段内。

## 4. 播放期心跳、进度与界面刷新节流

**问题**

- 播放中每 5 秒发一次心跳 POST，同时每 5 秒执行一次进度保存（最多 300 条进度记录做 JSON 序列化并写入 preferences）。
- `timeUpdate` 每次回调都更新 `@State currentMs`，即使控制栏已隐藏也会触发界面刷新。

**改动**

- 心跳间隔 5 秒 → 15 秒；暂停、切 P、退出、播完仍立即上报。
- 定期落盘间隔 5 秒 → 15 秒；暂停、切 P、拖动进度、退出、播完立即保存，退到后台时额外补一次落盘。
- 新增普通字段 `liveMs` 接收每次进度回调，`currentMs` 仅在控制栏显示时按 500ms 节流同步；点按显示控制栏时立即补齐当前进度。

**效果**

- 持续播放时心跳请求数降为原来的 1/3，进度序列化与写盘次数降为原来的 1/3。
- 控制栏隐藏期间不再产生进度相关的界面刷新，长时间播放的额外 CPU 与耗电开销下降。

## 5. 启动初始化去重、WBI 预热与 gzip

**问题**

- `Theme / Session / PlaySettings` 在入口 Ability 和多个 Tab 中被重复调用，没有并发去重，冷启动时并发打开同一份 preferences。
- 启动时 SearchTab 与 MineTab 各自触发一次登录校验；首次搜索要串行等待 `/spi`（buvid）→ `/nav`（WBI key）→ 搜索接口。
- JSON 接口请求未声明可接受压缩响应。

**改动**

- `Session / Theme / PlaySettings / PlaybackProgress / Blacklist` 的初始化改为缓存同一个 Promise，并发调用共享一次初始化。
- 用户信息、buvid 未变化时跳过写盘和会话通知。
- `ensureBuvid`、`fetchMixinKey`、`checkLogin` 增加并发去重；`/nav` 响应按 Cookie 缓存 60 秒，登录校验结果缓存 5 分钟，Cookie 变化或签名失效时自动失效。
- 新增启动预热：应用启动后并行获取 buvid 与 WBI key，首次搜索不再串行等待前置请求。
- JSON 请求添加 `Accept-Encoding: gzip`。

**实测**

- 重启后 `/spi`、`/nav`、黑名单与“我的”动态接口在 gzip 下均正常返回并解析，无乱码或解析失败。

## 后续可继续优化

- `StreamProxy` 对连续 Range 请求复用上游连接、缓存已下载分片，减少拖动进度后的重复下载。
- 动态流 JSON 解析移入 TaskPool，减少主线程解析大响应时的卡顿。
- 搜索、动态、历史等 Tab 缓存结果，切回时先展示旧数据再刷新。
- 页面离开或刷新时主动取消未完成的网络请求。
