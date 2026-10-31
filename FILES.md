# 文件清单

通用版独立于已有定制版；源码导出按白名单选择，不包含外层工作区、已安装应用或本机配置。

0.1.1 更新范围：Sources 下的 Configuration、Control、Core、App、Preferences；Tests 下的 main、SettingsUITests、SocketSwitch、socket_integration；版本声明、双语 README、CHANGELOG、验证记录、此清单和设置预览图。应用 ZIP、源码 ZIP 和 SHA256SUMS 由 release.sh / Scripts/package-release.py 生成，仅附加到 GitHub Release，不提交构建目录。

| 范围 | 用途 |
| --- | --- |
| Sources/Configuration.swift | 可选代理组、连接参数、隔离校验、0600 私有配置读写 |
| Sources/Preferences.swift | 原生首次设置、连接与代理组选择、筛选及可选测速配置 |
| Sources/Core.swift | 节点解析、过滤、格式化、健康防抖、切换 ACK |
| Sources/Control.swift | 密钥读取、带超时的 curl Unix Socket 请求 |
| Sources/Candidates.swift | 轮换候选、推荐、自动意图撤销及节流 |
| Sources/ProbeDownload.swift | 可选独立下载通道隔离检查及恢复 |
| Sources/Monitor.swift | 串行监控引擎与快照 |
| Sources/App.swift | NSStatusItem、菜单、设置应用与任务协调 |
| Sources/StatusContentView.swift | 固定宽度状态视图 |
| Sources/main.swift | 首次配置加载、GUI 与只读诊断入口 |
| Resources/Info.plist | 独立 bundle ID、图标、macOS 版本 |
| Scripts/make-icon.swift | 自产矢量图标及多尺寸导出 |
| Scripts/make-readme-preview.swift | 使用实际菜单栏绘制代码及示例数据生成首页预览 |
| Scripts/public_files.py | 公开源文件白名单 |
| Scripts/audit-public.py | 可移植的公开内容初步扫描 |
| Scripts/package-release.py | app ZIP、源码 ZIP、SHA-256 校验 |
| Tests/main.swift | 原有逻辑与通用配置、隔离、权限测试 |
| Tests/SettingsUITests.swift | 原生控件交互及离屏截图测试 |
| Tests/status-layout.swift | 固定布局浅/深色预览 |
| Tests/SocketSwitch.swift | 实际 curl 的模拟切换客户端 |
| Tests/socket_integration.py | 临时 Unix Socket 控制端模拟器 |
| build.sh / release.sh | 当前/双架构编译、签名、打包 |
| test.sh / preferences-test.sh / layout-test.sh / integration-test.sh | 各项本地测试入口 |
| .github/workflows/ci.yml | GitHub 上的 macOS 原生构建和模拟测试 |
| README.md / README.zh-CN.md | 英文首页与中文说明，顶部提供语言切换链接 |
| LICENSE / SECURITY.md / CONTRIBUTING.md / CHANGELOG.md | 面向公开用户的许可、安全、贡献与更新说明 |
| docs/ | 示例数据预览、验收与发布说明 |

本地生成文件位于 build/ 与 dist/：编译器缓存、测试二进制、图标集、预览图、双架构 .app、ZIP、SHA256SUMS.txt。它们不会进入源码 ZIP；应用 ZIP 只含 Community app 包。默认不执行真实控制接口测试，不创建 GitHub 仓库或发布版本。
