# BiliLiteOHOS

一个极简的鸿蒙原生 B 站客户端，全部使用 **ArkTS + ArkUI** 编写，只保留登录、搜索、播放和个人数据这几件事。

## 项目优势

### 鸿蒙原生

- 纯 ArkTS / ArkUI，不依赖 Flutter、React Native 或 WebView 套壳，直接运行在 HarmonyOS 的方舟运行时上。
- 接入鸿蒙原生能力：
  - `@kit.UIDesignKit` 的 `HdsTabs` 悬浮胶囊底栏与 `ImmersiveMaterial` 沉浸光感材质（不支持时自动回退到背景模糊）；
  - 全应用默认沉浸式布局，内容延伸到状态栏与底部导航条下方；
  - `SymbolGlyph` 系统符号图标与按压回弹动画；
  - `AVSessionKit` 媒体会话 + `BackgroundTasksKit` 长时任务，支持后台播放与系统媒体控制；
  - `ArkWeb` 网页扫码登录，自动读取 Cookie 完成登录态同步；
  - 深浅色主题、多主题色实时切换。
- 零第三方依赖：`oh-package.json5` 的 `dependencies` 为空，没有额外引入任何三方库或原生 so。

### 极致轻量

| 指标 | BiliLiteOHOS | 历史 Flutter 版（PiliPlus 鸿蒙） |
| --- | --- | --- |
| 安装包（signed HAP） | 约 **1.2 MB** | 约 **33.5 MB** |
| 源码体积（不含构建产物） | 约 **0.28 MB**，38 个文件 | `lib` 19 MB + `assets` 8.1 MB |
| 业务代码 | 21 个 `.ets`，约 8,600 行 | 1,408 个 `.dart`，约 46 万行 |
| 第三方依赖 | 0 | Flutter 引擎及大量 pub 包 |

- 安装包体积约为历史版本的 **1/28**，减小 **96%** 以上。
- 没有内置渲染引擎和庞大的资源包，安装快、占空间小、内存压力低。

## 性能

v1.3.0 完成了一轮针对性的性能优化，完整的数据、日志埋点与复现方式见 [PERFORMANCE.md](./PERFORMANCE.md)。

- 视频代理改为流式转发：收到上游响应头即开始下发，修复后缀 Range，拖动进度或退出时立即取消上游下载。
- 图片按显示尺寸请求缩略图：同一张封面原图 651 KB，列表缩略图 5.3 KB，详情封面 20.7 KB；8 个长列表改用 `LazyForEach`。
- 首播链路并行化、媒体会话延迟到点击播放时再初始化；列表跳转带入封面，进入详情页可立即显示。
- 心跳与进度保存间隔 5 秒改为 15 秒，播放进度界面刷新按 500ms 节流且控制栏隐藏时不刷新。
- 启动初始化与登录校验并发去重并缓存，启动预热 buvid / WBI key，JSON 请求启用 gzip。

真机实测点击播放后 `playurl` 约 160ms、`player initialized` 约 180ms、首帧约 1.7 秒（主要耗时在 CDN 数据到达）。

## 功能

### 登录

- 网页扫码登录：内置 ArkWeb 打开 B 站登录页，登录后自动读取并保存 Cookie。
- 粘贴 Cookie 登录：支持手动粘贴浏览器中的完整 Cookie（需包含 `SESSDATA`）。
- 登录态仅保存在本机，支持随时退出登录。

### 搜索

- 视频 / UP 主双类型搜索，分页加载更多。
- 输入框支持直接输入 BV 号。
- 最近搜索记录。
- 黑名单过滤：被拉黑的 UP 主及其视频在搜索结果中自动隐藏，本地缓存优先、后台同步。

### 播放

- 竖屏详情页 + 全屏横屏播放，支持「铺满 / 适应」画面比例切换。
- 悬浮式播放控制层，点击画面显示/隐藏。
- 双击暂停 / 继续，长按临时 3 倍速播放。
- 播放时保持屏幕常亮。
- 后台播放与系统媒体控制（AVSession），切到后台或锁屏后可继续播放。
- 断点续播：自动保存播放进度，再次打开从上次位置继续；播放完成后自动清除。
- 观看进度与心跳上报，同步到 B 站历史记录。
- CDN 测速与线路选择：设置页可并发测速各主流视频 CDN 节点（首包延迟 + 速率），一键选用最快线路，选择本地持久化并应用到后续播放。
- 合集与分 P：
  - 分 P 采用可折叠网格，合集采用可折叠列表，内容过多时限制最大高度并支持内部滚动；
  - 当前播放项高亮；
  - 播放结束后显示「下一 P」按钮，一键继续。
- UP 主信息卡片：展示投稿时间与 BV 号，可关注 / 取关、拉黑当前 UP 主，点击卡片进入 UP 主投稿页。

### UP 主投稿页

- 展示 UP 主投稿视频列表，支持分页加载。
- 显示投稿时间与播放量，可直接关注 / 取关、拉黑 / 取消拉黑。

### 我的

- 登录用户信息卡片。
- 动态、视频、关注、历史、收藏五个分区。
- 观看历史自动刷新。
- 分类卡片与空状态引导，下拉/滚动加载更多。

### 设置

- 多主题色预设 + 深色 / 浅色模式。
- 后台播放开关。
- CDN 线路：显示当前线路，点击打开面板测速并选择 CDN 节点。
- 一键清理缓存并显示占用大小。
- 账号登录 / 退出。
- 版本信息。

## 下载与安装

GitHub Releases 中提供未签名的 HAP 包（`BiliLiteOHOS-<版本>-unsigned.hap`）。鸿蒙应用需要签名后才能安装，未签名包无法直接安装到设备，可以通过以下方式使用：

1. 使用 AutoSign 等鸿蒙签名工具，登录华为账号后对下载的 HAP 签名，再安装到设备。
2. 或者克隆仓库，使用 DevEco Studio 打开，在 `File > Project Structure > Signing Configs` 勾选自动签名后直接 Run。
3. 也可以用命令行构建（需先配置好本机签名）：

```bash
hvigorw assembleHap --mode module -p product=default --no-daemon
```

构建产物位于 `entry/build/default/outputs/default/`，其中 `entry-default-signed.hap` 可直接安装，`entry-default-unsigned.hap` 为未签名版本。

## 项目结构

```
entry/src/main/ets/
├── common/                 公共能力
│   ├── BiliApi.ets         B 站接口封装（搜索、详情、合集、关注、历史等）
│   ├── Session.ets         登录态与 Cookie 管理
│   ├── Blacklist.ets       黑名单本地缓存与同步
│   ├── PlaybackProgress.ets 播放进度持久化
│   ├── MediaSession.ets    AVSession / 后台播放 / 系统媒体控制
│   ├── StreamProxy.ets     本地流代理，处理播放请求所需的请求头
│   ├── PlaySettings.ets    播放相关设置
│   ├── Theme.ets           主题色、深浅色、沉浸式窗口模式管理
│   ├── Material.ets        沉浸光感 / 背景模糊材质
│   ├── Formatters.ets      时间、播放量等格式化工具
│   └── AppIcons.ets        自绘图标
├── components/             首页三个标签页
│   ├── SearchTab.ets       搜索页
│   ├── MineTab.ets         我的页
│   └── SettingsTab.ets     设置页
├── pages/
│   ├── HomePage.ets        首页（悬浮玻璃底栏容器）
│   ├── VideoPage.ets       视频详情与播放页
│   ├── UpPage.ets          UP 主投稿页
│   └── LoginPage.ets       登录页
└── entryability/
    └── EntryAbility.ets    应用入口
```

## 说明

- 本项目是非官方的个人学习 / 自用客户端，与哔哩哔哩官方无关。
- 接口来自 B 站公开 Web 端接口，账号 Cookie 仅保存在本机，不会上传到任何第三方服务器。
- 请遵守平台规则，仅用于个人正常使用，不要用于商业用途或大规模抓取。
- 本项目由历史 Flutter 版鸿蒙客户端（PiliPlus）精简重写而来，只保留核心功能并做了界面轻量化。
