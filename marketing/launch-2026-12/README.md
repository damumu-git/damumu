# 搭木木发布与宣传素材 · 2026-12-01

打开 `index.html` 按平台和版本筛选原图，独立文案在 `宣传文案.txt`。
本批以中文受众和韩国本地生活为定位，延续现有晴空蓝标记与资源圆体。

## 文件与用途

| 目录 | 数量 | 用途 / 尺寸 |
| --- | --- | --- |
| app-store/iphone-medium | 6 | iPhone 中屏，1179 × 2556 |
| app-store/iphone-large | 6 | iPhone 大屏，1290 × 2796 |
| app-store/ipad-13 | 3 | iPad 13 英寸，2064 × 2752 |
| app-store/icon-1024.png | 1 | 原有品牌商店图标，1024 × 1024 |
| google-play/screenshots | 6 | Android 手机截图，1080 × 2340 |
| google-play/feature-1024x500.png | 1 | Google Play 横幅，1024 × 500 |
| google-play/icon-512.png | 1 | 原有品牌图标，512 × 512 |
| xiaohongshu/A、B | 12 | 六个主题各两版，1080 × 1440 |
| douyin/A、B | 12 | 六个主题各两版，1080 × 1920 |
| video | 2 | A、B 版，各 18 秒，1080 × 1920 / 30fps MP4 |
| previews | 5 | 商店、小红书 A/B、抖音 A/B 总览图 |
| photos | 6 | 内置 image_gen 生成的写真底图 |
| screenshots | 9 | 当前 Flutter 组件渲染的原始界面，含三张 iPad |

主题按编号为咖啡桌游、汉江骑行、羽毛球、看展、陶艺和街区摄影散步。
A 版在图内保留完整宣传标题、说明及兴趣标签，B 版仅保留简洁标题和品牌识别。
`宣传文案.txt` 为每个主题提供两种平台、两种版本的标题、正文及话题，共 24 组。

## 商店提交前核对

尺寸依据 2026-12-01 查询的 [Apple 截图规格](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
和 [Google Play 展示素材规格](https://support.google.com/googleplay/android-developer/answer/9866151?hl=en)。
项目的 iOS 配置支持 iPhone/iPad，因此同时提供 iPad 大屏素材。

商店图来自当前源码的真实组件，活动、昵称、消息均为本地虚构示例，不包含生产用户资料。
它们不是从签名 iOS/Android 安装包或真机截取。提交审核前须用实际发布包确认界面、
功能可用状态、原生登录以及相应尺寸栏位。不能用美化图代替发布包一致性核验，也不承诺
仅满足文件尺寸就一定通过审核。本批只有中文素材，其他语言需另行本地化。

金额始终为预计线下人均支出，平台不代收或托管。群聊以已获资格的活动成员场景展示。
没有加入尚未上线的支付、安全会面、保证匹配或虚构用户规模等宣传。

## 社交平台与视频

照片人物与场景为 AI 生成，不是用户证言或真实活动纪实；成图附有小字说明。
发布时仍应按渠道要求使用 AI 内容标识。图片中没有伪造下载二维码或商店上架徽章。
网站在公开开放后再增加实际可用入口，未上架前不要配“已上架”等文字。

视频是六张成图的淡入淡出剪辑，有已入图的文案，没有真人动作生成或口型驱动。
两版均为 H.264 / yuv420p，含静音 AAC 音轨，无配音、无音乐。可上传后在平台内选用
授权音乐，口播参考在 `video/配音与字幕.txt`。视频已完整解码验证。

## 重新制作

`campaign.json` 管理文案，`prompts.txt` 保存生成方向，`render.mjs` 管理原生 HTML/CSS 排版。
照片使用内置 image_gen，未调用收费 API。排版工具不修改产品页面或线上数据。

从仓库根目录先准备本地工具：

```powershell
npm install --prefix .agent-work/campaign-runtime --no-audit --no-fund playwright
python -m pip install --target .agent-work/campaign-runtime/python imageio-ffmpeg
```

App 截图导出（在 `app` 目录）：

```powershell
flutter test test/marketing_capture_test.dart --no-pub --dart-define=EXPORT_MARKETING=true
```

再从仓库根目录执行：

```powershell
node marketing/launch-2026-12/render.mjs
python marketing/launch-2026-12/video.py
```

需要本机 Chrome，路径可通过 `CHROME_PATH` 覆盖。导出依赖仓库中已授权的资源圆体，
字体无需另行安装。总览 HTML 可独立查看导出图片；重新渲染须保留仓库字体及品牌源文件。
本批无数据库迁移、服务器设置变更或自动发布操作。
