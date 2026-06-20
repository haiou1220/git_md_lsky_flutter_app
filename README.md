# git_md_app

这是一个个人使用的 Flutter Android Markdown 发布工具，用于把文章发布到 GitHub 私有仓库，并支持把本地图片上传到兰空图床后插入 Markdown 正文。

## 本地配置

项目不会把 GitHub Token、兰空图床 Token、图床 API 地址和 GitHub 发布地址硬编码在 `lib/main.dart` 中。真实配置放在本地文件：

```text
assets/secrets.json
```

这个文件已经加入 `.gitignore`，不会提交到 Git 仓库。

## 首次克隆后的配置步骤

1. 复制示例文件：

```powershell
Copy-Item assets\secrets.example.json assets\secrets.json
```

2. 编辑 `assets/secrets.json`，填入你自己的接口地址、GitHub 发布地址和 Token：

```json
{
  "lskyApiUrl": "https://lsky.domain.com/api/v1/upload",
  "lskyToken": "Bearer 你的兰空图床Token",
  "githubContentsApiUrl": "https://api.github.com/repos/haiou1220/flutter_test/contents",
  "githubToken": "你的GitHubToken"
}
```

配置说明：

- `lskyApiUrl` 是兰空图床上传接口地址。
- `lskyToken` 需要包含 `Bearer ` 前缀。
- `githubContentsApiUrl` 是 GitHub Contents API 的目录地址，格式为 `https://api.github.com/repos/用户名或组织名/仓库名/contents`。
- `githubToken` 只填写 Token 本体，代码里会自动拼接成 `Authorization: token xxx`。
- 推荐 GitHub 使用 Fine-grained personal access token，只给目标仓库的 `Contents: Read and write` 权限。

## 如果没有创建 secrets.json 会怎样

`pubspec.yaml` 已经声明了：

```yaml
assets:
  - assets/secrets.json
```

因此如果 `assets/secrets.json` 不存在，Flutter 编译/打包时通常会直接报资源文件缺失错误。即使运行时读取失败，App 也会在控制台打印错误，并禁用“插入图片”和“发布到 GitHub”按钮。

## 提交到 Git 时应该包含

建议提交：

```text
lib/
android/
assets/secrets.example.json
pubspec.yaml
pubspec.lock
analysis_options.yaml
.metadata
.gitignore
README.md
```

不要提交：

```text
assets/secrets.json
build/
.dart_tool/
android/local.properties
.idea/
*.iml
```


