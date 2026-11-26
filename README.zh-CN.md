# Clash Menu Monitor

[English](README.md) | **简体中文**

原生 macOS 菜单栏 Mihomo 监控与节点选择工具。Swift + AppKit，无 Electron、网页壳或第三方运行依赖。

**[下载 macOS 版 — Apple 芯片 / Intel 通用](https://github.com/xlen13168-cpu/ClashMenuMonitor/releases/download/v0.1.2/ClashMenuMonitorCommunity-0.1.2-universal.zip)** · [版本说明](https://github.com/xlen13168-cpu/ClashMenuMonitor/releases/tag/v0.1.2) · [从源码构建](#安装与构建)

macOS 13+ · v0.1.2 预览版 · 免费开源（MIT）

> 需要已运行的 Mihomo / Clash Verge 及 Unix 控制套接字。当前为 ad-hoc 签名，尚未经过 Apple 公证，macOS 可能阻止下载版打开；已知问题见版本说明，也可按下文从源码构建。

![菜单栏浅色和深色示例：健康状态点、示例节点及固定位置的上下行速度](docs/menu-bar-preview.png)

*由应用自身的菜单栏代码使用示例数据绘制，并非真实网络连接截图。应用界面目前为中文。*

## 三步开始使用

1. 下载并解压应用 ZIP，将 `ClashMenuMonitorCommunity.app` 拖入**应用程序**。
2. 打开软件，连接已有 Mihomo Unix 套接字及运行 YAML，选择要控制的普通 **Selector** 代理组。
3. 在顶部菜单栏查看当前节点和网速；点击即可手动换节点或开启自动选择，手动选择会关闭自动模式。

本软件不提供订阅或代理服务，Codex / Google 专用组可以不配置。

如果这个工具对你有帮助，欢迎点击仓库右上角 **⭐ Star**。遇到问题可以[提交反馈](https://github.com/xlen13168-cpu/ClashMenuMonitor/issues)，请先去除敏感信息。

## 功能

- 菜单栏内容宽度为 102 点。节点名和状态点右侧分两行显示网速，上方是下载（↓），下方是上传（↑）。等宽数字右对齐，每分钟更新一次均速。
- 实时流量与详细状态收进子菜单，普通节点名称递归解析。
- 从普通 Selector 动态发现节点，保留完整手动列表和最多 6 个轮换候选。
- 延迟推荐与自动选择不依赖 Codex、Google 或独立测速端口；手动选择立即关闭自动。
- 可选监控独立 Codex / Google 组，可选 Codex 子组恢复操作。
- 可调整香港、高倍率、住宅节点的名称过滤条件。
- 可选独立下载采样，只有用户明确开启后才临时选择并恢复探测组。
- 普通切换只写选定的普通组，要求 HTTP 204 与单组、全组回读确认。

这是通用版预览 **0.1.2**，使用独立应用标识及配置目录。应用文件名为 `ClashMenuMonitorCommunity.app`，不会自动替换其他版本。

## 环境要求

- macOS 13 或更新版本。
- 已运行的 Mihomo，例如 Clash Verge Rev；必须已有 Unix 控制套接字及可读取的控制密钥。
- 仅有 TCP 控制接口的环境暂不支持。应用不创建监听、不修改系统代理、Clash 配置或端口。
- 普通组必须为 `Selector`。URLTest / Fallback 可作为可选监控组；LoadBalance 没有单一出口时显示未知。

## 首次使用

1. 打开应用，首次启动自动显示设置；也可点击菜单栏的“设置…”。
2. Clash Verge Rev 的运行 YAML 路径会预填，默认勾选“从运行 YAML 自动读取控制套接字”。每次请求前读取 `external-controller-unix`，适配 Clash Verge 2.5.8 等更新后改变的路径；字段缺失时使用界面中的备用路径，明确但无效的值会报错，不回退 TCP。其他 Mihomo 安装可通过“选择…”指定自己的运行 YAML，或取消自动读取并填写手动 Unix 套接字路径。

3. 点击“连接并读取代理组”，明确选择一个普通代理组。此步骤只读取控制接口，不切换线路。
4. Codex、Google 和下载测速可全部留空，点击“保存并应用”即可开始监控。
5. 如需自动选路，在菜单中点击“自动选择”并确认；不需要下载采样权限。每次启动、应用新设置时自动模式都关闭。

从 v0.1.0 升级会保留原设置：原先使用默认套接字路径的配置自动启用发现，自定义路径继续使用手动模式。可在设置中切换方式，再连接并保存；不会改写 Clash 配置。

应用界面目前使用中文；英文 README 中的英文按钮名是帮助理解的翻译，并非应用内语言切换。

![设置窗口，示例数据的原生离屏预览](docs/settings.png)

设置只保存在 `~/Library/Application Support/ClashMenuMonitorCommunity/settings.json`，目录权限 `0700`、文件 `0600`。其中记录本机路径、代理组名称和偏好，不包含控制密钥。保存时等待正在执行的工作及探测组恢复完成，再切换到新设置。

## 安装与构建

有发布包时，解压 ZIP 后将 `ClashMenuMonitorCommunity.app` 拖到“应用程序”再打开。没有 Dock 图标；入口在顶部菜单栏。本程序不会自行加入登录项。

从源码构建需 Apple Command Line Tools 或完整 Xcode，构建与测试脚本另需 Python 3。无需包管理器依赖。请在项目目录内运行：

```bash
xcode-select --install  # 仅当尚未安装开发工具
bash test.sh
bash build.sh          # 当前处理器架构
open dist/ClashMenuMonitorCommunity.app
```

双架构构建及本地发布包：

```bash
bash build.sh universal
bash integration-test.sh
bash preferences-test.sh
bash release.sh universal
```

`dist/` 内生成双架构 `.app`、下载 ZIP、白名单导出的源码 ZIP 和 SHA-256 校验文件。构建脚本支持 `arm64`、`x86_64`、`universal`，图标由 AppKit 矢量绘制并打包。

目前使用 ad-hoc 本机签名，没有 Developer ID 签名或 Apple 公证。其他 Mac 的安全策略可能阻止下载版本打开；优先从源码构建，不要关闭 Gatekeeper。Intel 架构已交叉编译，本机没有完成 Intel 硬件运行验收。

## 自动选择与测速

普通节点延迟每 45 秒最多测一次；候选每 15 秒最多测一个，与流量、代理组刷新串行。繁忙或流量未知时暂停主动测速。

延迟先访问 Google 的 `generate_204`，失败后再尝试 Cloudflare 的连通性地址；鉴权错误不重试。延迟不是带宽，也不能证明所有网站均可访问。探测失败不禁用手动选择。

候选最多 6 个；每 5 分钟、连续失败或订阅移除后补充。自动选择只接受近期成功、延迟不超过 1500 ms 的候选，连续两轮明显改善才切换，切换间隔至少 3 分钟。健康当前节点还需改善至少 25% 且评分差至少 150。没有有效结果时保持原选择。

可选下载采样在“筛选与下载测速”里填写三项：已有独立探测 Selector、已有 listener 名称、已有端口。应用仅接受 YAML 明确配置的 `127.0.0.1`、`mixed`、`users: []` 和匹配探测组的监听；保守解析无法确认时会拒绝测速。任何其他代理组引用探测组也会拒绝。

配置通道不会自动启用下载。菜单中再次确认后，每次向 Cloudflare 下载 1 MiB，每个节点至少间隔 10 分钟，全局滚动 10 分钟最多 5 次，单次最多 6 秒。下载后回读确认恢复原探测节点；遇到外部修改或恢复不确定时停止下载和自动选择。不要强制结束正在测速的应用。

候选有完整的新鲜下载样本时，推荐综合考虑延迟和小文件传输时间；否则统一按延迟比较，不用零填充缺失带宽。这是采样建议，不是最大带宽保证。

## 密钥与隔离

所有控制请求均发送 Bearer，密钥经匿名 stdin 管道交给系统 curl，不出现在命令行、界面和日志。优先读取所选运行 YAML；仅在无法解析时读取用户自行准备的 `~/Library/Application Support/ClashMenuMonitorCommunity/control.json`，该文件必须为当前用户所有、权限 `0600` 的常规文件，结构包含一个 `secret` 字符串。不要提交此文件。

不自动发现、上传或保存订阅地址，不输出原始服务端错误。节点显示会过滤 URL、IP 和控制字符。

Mihomo 官方说明 Unix Socket 接口本身不校验 secret；发送 Bearer 不能代替套接字文件权限。套接字权限由原客户端管理。[官方 API](https://wiki.metacubex.one/api/)、[Unix Socket 说明](https://wiki.metacubex.one/config/general/)。

普通/专用/探测组必须不同；选择的专用组不能依赖普通组。已配置的专用 Selector 会做切换前后选择值核对，URLTest / Fallback 自主选出的节点可自然变化。程序不会承诺控制其他客户端的并发操作；写结果不确定时不重试。

## 测试与故障排查

```bash
bash test.sh                 # 纯逻辑、配置权限、mock API
bash preferences-test.sh     # 原生设置控件交互与浅/深色离屏预览
bash layout-test.sh          # 菜单栏固定布局预览
bash integration-test.sh     # 先构建；临时 Unix socket 模拟服务，不访问真实 Clash
python3 Scripts/audit-public.py
```

- **待设置**：选择普通 Selector 并保存，不会猜测或自行切换某个组。
- **连接失败**：确认 Mihomo 正在运行，套接字存在、配置文件含可解析的顶层密钥。
- **没有节点**：所选组不存在、不是 Selector，或成员被筛选；到设置调整组和过滤条件。
- **无法保存**：检查应用自己的配置目录/文件所有者及权限。不要把他人的配置文件直接复制进来。
- **没有下载测速按钮**：独立测速三项未配置，这是正常状态，延迟推荐与自动选择仍可用。
- **红色但部分网站可用**：测速目标可能暂时不可达；详细状态会说明，仍可手动换线。
- **界面显示恢复未确认**：先到原 Clash 客户端核对独立探测组，不要反复点击测速。
- **菜单栏不可见**：检查可用宽度、刘海区域或菜单栏管理工具；应用没有主窗口和 Dock 图标。已观察到长时间运行后进程仍在但状态项不显示，正常退出并重新启动可恢复，具体诱因尚未定位。不要强制结束正在下载测速的应用。

卸载时先正常退出，将本应用移到废纸篓。如不再使用，可自行移除 `ClashMenuMonitorCommunity` 私有配置目录；不要删除 Clash Verge / Mihomo 的文件。若自行加入过登录项，另外移除该项。

## 开源与发布

[MIT License](LICENSE)。图标为项目自产矢量素材。项目与 Clash Verge Rev、Mihomo 或 OpenAI 没有官方隶属关系。

见 [文件清单](FILES.md)、[本次验收](docs/VALIDATION.md)、[发布步骤](docs/RELEASING.md)、[贡献说明](CONTRIBUTING.md) 和 [安全说明](SECURITY.md)。这些补充文档目前为中文。CI 提供 Apple 芯片与 Intel runner 的构建和模拟集成测试；本地生成工作流不等于 GitHub 已运行成功。
