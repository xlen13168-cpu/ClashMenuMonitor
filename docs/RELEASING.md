# 发布步骤

只在独立通用版目录或源码 ZIP 解压后的目录操作，不要把外层工作区上传。

1. 检查 `LICENSE` 的许可证及版权署名是否符合维护者意愿。
2. 运行 `bash release.sh universal`，然后 `bash integration-test.sh`、`bash preferences-test.sh`。检查 `dist/` 的源码 ZIP 内容和 SHA256SUMS。
3. 如有 Apple Developer ID，在自己的签名流程中签名和公证，再重新打包计算校验和。没有时，明确标注 ad-hoc 签名和源码构建方式；不要声称已经公证。
4. 在 GitHub 账号下创建独立仓库。下面的命令会公开上传，只在内容审查完成且决定公开后执行：

```bash
git init --initial-branch=main
git add Sources Resources Scripts Tests docs .github README.md LICENSE SECURITY.md CONTRIBUTING.md CHANGELOG.md FILES.md .gitignore *.sh
git diff --cached --stat
git commit -m "Initial community preview"
gh repo create ClashMenuMonitor --public --source=. --remote=origin --push
```

5. 在 GitHub 创建 `v0.1.0` **预发布**，说明测试范围和签名限制，上传 `dist/` 中的应用 ZIP、源码 ZIP 和 SHA256SUMS.txt。不要上传 `build/`、私有配置或完整开发工作区。
6. 启用仓库的私密漏洞报告，确认 CI 在 Apple 芯片与 Intel runner 上实际通过，再考虑移除预发布标记。

本地打包不会创建 GitHub 仓库、提交 Git、上传源码或发布版本。

参考：[创建仓库](https://docs.github.com/en/repositories/creating-and-managing-repositories/creating-a-new-repository)、[管理 Releases](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository)、[macOS runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)。
