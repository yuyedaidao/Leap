# README 演示视频：内嵌可播放，而不是下载

## Context

README 现在是「海报图 + 链接」，链接指向 `raw.githubusercontent.com/.../Docs/media/leap-demo.mp4`。实测该地址返回 `content-type: application/octet-stream`，浏览器导航即下载，所以点击等于「下载 3.9 MB 文件」。

GitHub 的内嵌视频播放器只认仓库附件（user-attachments）：把 `https://github.com/user-attachments/assets/<uuid>` 单独放一行，README 渲染成 `<video>`。仓库里提交的 mp4（raw / blob）、Release 资产链接都会被清洗掉或只给「View raw」。免费账号附件上限 10 MB，本片 3.9 MB 在范围内。

候选地址实测：

| 地址 | content-type | 点击结果 |
|---|---|---|
| `raw.githubusercontent.com/.../leap-demo.mp4` | `application/octet-stream` | 下载（当前问题） |
| `github.com/.../blob/.../leap-demo.mp4` | 文件页，客户端渲染 | 通常只有「View raw」，不保证播放 |
| `cdn.jsdelivr.net/gh/yuyedaidao/Leap@main/Docs/media/leap-demo.mp4` | `video/mp4` | 浏览器内播放（第三方 CDN） |
| `github.com/user-attachments/assets/<uuid>` | — | GitHub 原生播放器，README 内嵌 |

用户选择：内嵌播放器；附件由用户自己拖拽上传（`gh` 无上传附件接口）。

## Approach

1. 用户按下面三步把 `Docs/media/leap-demo.mp4` 上传成 GitHub 附件，给我 `https://github.com/user-attachments/assets/<uuid>`。
2. 我把 README 的视频块换成 `<video>` 标签，`src` 用附件链接，`poster` 仍指向 `Docs/media/leap-demo-poster.png`，保留原有 `width="800"` 与 alt 语义的说明文字。
3. 用渲染后的 HTML 实测标签是否被保留（GitHub 的 sanitizer 对非附件 src 会剥标签，对 poster 的处理未知），据此二选一：
   - `<video>` 保留 → 用它（能带海报封面、可控 `controls muted loop playsinline`）。
   - 标签或 poster 被剥 → 退回 GitHub 官方语法：附件链接**裸放一行**（平台自动出播放器），封面图不再出现在视频位置。

`Docs/media/leap-demo.mp4` 仍留在仓库（3.9 MB，是以后重新上传附件的源），README 不再链接它。

上传要点（给用户）：不改仓库、不提交 issue，只是借输入框拿链接；上传完成前不要复制，链接是逐步插入的。

## Files to modify

- `README.md` —— 只改演示视频这一段。
- `plans/readme-video-playback.md` —— 本计划。

## Reuse

- 现有的 `Docs/media/leap-demo-poster.png`（已随上一个提交推送，海报取自成片 t=39s）。
- 现有验证手段：`gh api -H "Accept: application/vnd.github.html" repos/yuyedaidao/Leap/readme`，返回的是渲染后的 HTML（当前输出只有两个 `<img`，可作基线对比）。

## Steps

- [x] 用户上传附件，回传 `https://github.com/user-attachments/assets/<uuid>`。
- [x] 改 `README.md`：`<a href=raw…><img poster…></a>` → `<video src="<attachment>" poster="Docs/media/leap-demo-poster.png" width="800" controls muted loop playsinline></video>`。
- [x] 提交并推送 `main`，等 GitHub 缓存刷新。

## Verification

- `gh api -H "Accept: application/vnd.github.html" repos/yuyedaidao/Leap/readme | grep -o '<video[^>]*'` 应出现 `<video` 且 `src` 为 `user-attachments`，不能残留 `raw.githubusercontent.com`。
- 若上一步标签缺失或 src 被改：换成裸附件链接一行，再跑同一条命令，应出现 `<video`。
- 浏览器打开 `https://github.com/yuyedaidao/Leap` 人工确认：播放器可见、点播放能放完整段、宽度不撑破布局。

## 执行记录（附件可见性）

首次上传是在**未提交的草稿 issue** 里拖的，附件因此只有上传者可见：匿名 `curl https://github.com/user-attachments/assets/d46f8eb7-…` 返回 404，带 `gh auth token` 请求则 302 → S3 → `video/mp4` 3901258 字节（与本地文件一致）。对照公开示例（`11cafe/jaaz` 的附件）匿名请求是 302，可见差异不在爬虫拦截，而在「附件是否已被已发布的正文引用」。

修正做法：附件必须从**已提交的仓库内容**里上传（README 网页编辑器里拖文件后直接 commit），这样匿名访问可拿到 302 签名地址，README 里的 `<video>` 才能对所有人播放。

另实测 GitHub sanitizer 会剥掉 `<video>` 上的 `width` / `poster` / `loop` / `playsinline`，只保留 `src` / `controls` / `muted`，样式由自带 class 控制；因此海报封面在内嵌播放器里不生效，与官方「裸链接一行」写法效果等价。

## 结论修正（手写 `<video>` 一定播不了）

真正的拦截来自 GitHub 页面的 CSP：`media-src github.githubassets.com user-images.githubusercontent.com secured-user-images.githubusercontent.com private-user-images.githubusercontent.com`。`https://github.com/user-attachments/assets/<uuid>` 不在名单里，手写 `<video src>` 会被浏览器拦掉，DevTools 报 `Media load rejected by URL safety check`（`MEDIA_ELEMENT_ERROR`，`networkState=3`），元素退化成 300×200 黑块。

GitHub 只把**附件裸链独占一行**这种情况渲染成播放器：它包一层 `<details open>`，并把 src 重写成 `https://private-user-images.githubusercontent.com/<uploader>/<id>-<uuid>.mp4?jwt=…`（在 media-src 白名单内）。所以 README 里只能放裸链，`poster` / `width` / `loop` 一概无法控制（空格分隔的 `<p align="center">` 外层可以保留，居中不影响播放；紧贴的 `<p>` 内联会退化成不可播的普通 `<video>`）。

最终验证：成片在真实浏览器中 `readyState=4`、`duration=54.1`、`1920×1080`、`error=null`。
