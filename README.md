# NGA Material

一个基于 **Google Flutter + Material Design 3（Material You）** 打造的第三方 NGA 玩家社区客户端，专为 **Android 手机与平板** 自适应阅读体验设计。

> 仓库地址：[https://github.com/celestial520/nga-material](https://github.com/celestial520/nga-material)

---

## 下载与安装

- 前往 [**Releases 页面**](https://github.com/celestial520/nga-material/releases) 下载最新的 `nga-material-v*-release.apk`（或 `app-release.apk`）。
- **固定签名与无痛升级**：所有正式 Release APK 均使用同一把固定 Release 签名密钥打包（SHA-256 指纹：`04:16:1A:28:59:04:11:CD:0A:5A:C6:2B:4F:F3:A0:0F:8F:B4:37:D9:CC:77:84:2B:D9:3A:85:D0:44:6F:02:CA`）。后续发布新版本时，**直接覆盖安装即可保留全部登录状态、收藏与本地设置，无需先卸载旧版本**。
- **应用内检查更新**：打开 App → **我的** 或 **设置** → **关于与检查更新** → 点击 **检查更新**，即可自动查询 GitHub 最新 Release、查看更新日志并跳转下载 APK。

---

## 核心特性

### 1. Google Material Design 3 与手机/平板自适应
- **手机端（`< 600dp`）**：底部 `NavigationBar` 单栏流畅浏览。
- **平板 / 大屏（`>= 600dp` / `>= 840dp`）**：左侧自适应 `NavigationRail` + **左右双栏（Master-Detail）联动**，左侧浏览帖子列表、右侧直接阅读楼层正文与回复。
- **三套 Material 3 配色预设**：
  - **NGA 经典暖黄**（护眼米黄底色 + 琥珀金强调色）
  - **Material 3 靛蓝**
  - **Material 3 青绿**
- 支持浅色 / 深色 / 跟随系统切换，以及正文字号缩放、行高调节。

### 2. 完整 NGA 协议与容错能力
- **GBK 编解码与脏 JSON 清洗**：自动转换 NGA GBK 响应、处理控制字符与脚本包装。
- **多域名与老图床兼容**：支持在 `bbs.nga.cn`、`ngabbs.com`、`nga.178.com` 之间切换；自动把已失效的 `img.nga.178.com` / `img4.ngacn.cc` 改写为 `img.nga.cn` / `img4.nga.cn`。
- **Cookie 安全隔离**：仅向 NGA 自有域名附加登录 Cookie，避免第三方外链泄露凭据。
- **帖子详情多策略降级**：`read.php` 自动按 `__output=8` → Windows Phone UA → `__output=11` → `lite=js` 依次降级容错。

### 3. UBB 富文本与社区互动
- 完整支持：`[quote]` 引用卡片与点击跳楼、`[collapse]` 动画折叠、`[s:...]` 全套表情（默认 / AC娘 / 新AC娘 / NG娘 / 潘斯特 / 外域三人组 / 企鹅）、`[dice]` 骰子、`[crypt]` RC4 加密内容解密、`[dict]` 词条弹窗、`[table]` 表格、`[album]` 相册、图片点击缩放与保存相册。
- **登录与多账号**：内置 WebView 网页登录自动抓取 Cookie，同时提供「导入 Cookies（整段粘贴 / 手动 UID+CID）」与多账号一键切换。
- **发帖与互动**：发布新主题、引用/直接回复、上传图片附件、匿名发布开关、楼层赞/踩、只看楼主、滑块跳页。
- **个性化工具**：版块收藏（本地 + 云端同步）、帖子收藏、浏览历史与已读置灰、全站/版内搜索、用户/关键词屏蔽黑名单（支持云端同步）。

---

## 技术栈

| 模块 | 选型 |
| :--- | :--- |
| UI 框架 | Flutter 3.50 + Material Design 3 (`material_ui`) |
| 状态管理 | `flutter_riverpod` |
| 网络与编码 | `dio` + `fast_gbk` |
| 本地存储 | `sembast` + `shared_preferences` |
| 富文本与媒体 | `flutter_widget_from_html_core`、`cached_network_image`、`photo_view`、`gal` |
| 登录与更新 | `flutter_inappwebview`、`package_info_plus`、`url_launcher` |

---

## 本地开发与固定签名构建

### 1. 环境要求
- Flutter SDK >= 3.50（Dart >= 3.14）
- Android SDK（API 35/36）与 JDK 17

### 2. 运行测试与编译
```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

### 3. 配置固定 Release 签名
为保证每次构建都能覆盖安装而无需卸载，仓库忽略了私钥文件，请按模板配置本地签名：
1. 复制 [android/key.properties.example](android/key.properties.example) 为 `android/key.properties`。
2. 填入你的 `.jks` 密钥库路径与密码（本机打包时将自动读取 `android/key.properties` 对 Release APK 签名）。

---

## 更新日志

### v1.1.2
- **修复部分帖子打开报 `服务端返回数据解析失败` 的问题**：
  - 全面增强 JSON 容错清洗：自动转义帖子正文或代码片段中出现的非法反斜杠转义（如 `\'`、`\s`、`\d`、不完整 `\u` 等）、清理对象/数组尾逗号、剥离 `lite=js` 尾部 `;` 及 HTML/PHP 干扰前缀，并在 GBK 解析失败时自动回退尝试 UTF-8 解码，同时给出具体错误摘要。
- **固定跳楼及返回时的屏幕居中定位**：
  - 跳转与返回均记录并按目标楼层 `PID` 精确定位，采用 `alignment: 0.5` 将目标楼层与跳回的原楼层稳定置于屏幕正中间，并伴有短暂高亮提示，解决上下漂移的问题。

### v1.1.1
- **优化帖子详情右下角返回按钮交互与统一排版**：
  - 仅在点击引用楼层跳转或点击顶部标题回到第 1 页主楼时激活返回状态（底部页码滑块主动跳页不再触发返回按钮）。
  - 激活返回状态后，右下角原地将圆角方形 `+` 按钮图标切换为 `↩` 返回图标，保持尺寸与形状完全一致，消除双按钮叠放。
  - 点击一次返回按钮即跳回原楼层并立即消失，恢复为 `+` 回复按钮。

### v1.1.0
- **复刻 Re:Source 清爽扁平帖子详情排版**：
  - 取消厚重外层卡片，采用轻量分割线布局、圆角方形头像、注册年限与发帖数（`注册X年 · 发帖 X.XK`）、右侧紧凑时间与楼层交互栏、编辑时间提示及所属版块胶囊标签。
  - 底部改用 Material 3 悬浮胶囊翻页/刷新/菜单条 + 右下角圆角方 `+` 回复按钮。
- **引用块 3 行自动折叠与独立展开**：超过 3 行的引用自动折叠并展示独立「展开 / 收起」按钮；点击展开仅展开内容不跳楼，点击引用内容或标题跳转至被引用楼层。
- **右下角纯图标跳楼返回按钮**：滑块跳页、引用跳楼或点标题回主楼后，右下角 `+` 按钮上方显示纯图标「↩」按钮，一键回到跳转前楼层。
- **点击头像弹出 6 项快捷菜单**：支持「查看资料」、「只看此人」、「发送私信（对接 NGA 私信接口）」、「关注此人」、「添加备注（同步展示于用户名旁）」及「屏蔽此人」，并在「我的」页面新增关注与备注管理。

### v1.0.2
- **新增 App 内直接下载与安装更新**：
  - 在「关于与检查更新」点击检查更新发现新版本后，支持直接在 App 内流式下载 APK，实时显示进度条、下载百分比、已下载大小与取消按钮。
  - 下载线路支持 **GitHub 官方直连** 与多条 **国内镜像加速**（`ghfast.top`、`gh-proxy.com`）一键切换。
  - 下载完成后自动通过 Android `FileProvider` 调起系统安装界面，并自动引导授予「允许安装未知应用」权限，配合固定签名直接覆盖升级。

### v1.0.1
- **修复部分版块无法进入**：兼容 NGA 后端返回的空字符串/弱类型字段（如 `ForumInfo.sub_forums`），解决「手机研究所」等版块打开报 `FormatException` 的问题。
- **大幅优化版块页面滑动帧率**：将「全部版块」重构为顶部横向分类筛选 + 原生懒加载 `CustomScrollView` / `SliverGrid`，配合图片解码尺寸限制与 `RepaintBoundary`，消除掉帧卡顿。
- **独立「列表字号」调节**：设置页拆分为「帖子列表字号缩放」与「帖子正文字号缩放」两个独立滑块，同步覆盖版块帖子列表、收藏列表、搜索列表、用户主题列表及浏览历史。
- **修复「我的」页面头像显示**：自动拉取并本地缓存当前登录用户的 NGA 头像。
- **帖子内快速导航与跳楼返回**：
  - 点击帖子顶部标题即可回到第 1 页主楼（同时记录跳转前位置）。
  - 点击楼层引用或站内楼层链接优先在当前帖子内定位到对应页与楼层并高亮；滑块跳页、引用跳楼均自动压入返回栈，可通过左下角「返回跳转前」按钮一键回到原页数和原浏览层数。

### v1.0.0
- 首次开源发布：Material Design 3 手机与平板双栏自适应客户端、三套主题预设、完整 UBB 解析、固定签名与检查更新。

---

## 致谢

- 感谢开源项目 [`loshine/flutter-nga`](https://github.com/loshine/flutter-nga)，本项目的 NGA 接口适配、GBK 清洗与 UBB 解析逻辑参考了其长期积累的实践经验。

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
