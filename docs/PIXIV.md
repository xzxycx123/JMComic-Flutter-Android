# Pixiv v0.5.2

Pixiv 继续沿用主分支默认显示的入口。设置页可关闭入口，关闭后底栏隐藏 Pixiv，深链回落首页。输入框接受数字 ID、关键词、Pixiv 官方作品链接和 Viewer 的四种作品链接。榜单从真实数据生成热门标签，双列网格继续展示榜单其余作品。

Pixiv 首页与 Dock 选中项使用蓝色。阅读器采用左右翻页，顶栏可以保存当页原图。双指缩放时画面跟随两指中点，放大后单指拖动，双击还原。

## 内容分级

默认只显示全年龄作品。在「设置 → Pixiv → R18 / R18G」打开 [Pixiv Viewer 的内容设置](https://pxve.cc/setting/contents_display)。按网站提示亲自完成验证，确认网页中的开关，点「完成」同步。若网页跳到其他页面，可点顶栏「分级设置」返回。连接失败时可切换到 `pixiv.pictures`，两个域名的验证状态相互独立。

应用只读取设置页中与开关显示一致的两项已保存偏好。验证页、加载失败或取消时保留原有分级。点「仅显示全年龄作品」可在应用内关闭分级，不改动网站设置。启用分级后，发现页提供相应标签，榜单菜单提供 R18 日榜、R18 周榜和 R18G 周榜。作品卡片和详情按镜像返回的分级显示角标。

分级开启期间使用 Viewer 资料接口，图片只在镜像图床之间回退。只对已获准的对应分级接受 `restricted_mode` 标记，其他限制、隐藏、屏蔽、未公开及未知分级仍会被过滤。以下选线规则适用于全年龄模式。

作品卡片优先请求镜像返回的 `square_medium` 缩略图，缺失时用 `medium`。开启分级并进入发现页后，会预取已启用标签的首屏榜单，每个未选中的分级榜单最多预载前 8 张小图，同时处理两张。点按已选中的标签可刷新榜单。切换分级设置时会重新校验，关闭分级后不会再预载分级榜单。

进入 R18 日榜后，也会预取 R18 周榜。搜索页按已同步的上限提供「全部分级」「全年龄」「R18」「R18G」，可叠加插画或漫画筛选。仅允许全年龄时省略单选项。关键词搜索将分级标签传给 Viewer，并按返回的实际分级逐条检查。画师作品在已加载的列表内筛选，翻页后仍应用相同条件。切换分级设置会重置选择。

## 首屏加载

开启 Pixiv 入口时，应用首页预取今日榜和前 8 张小图，进入发现页时复用同一请求。关闭入口后停止预取。网关榜单按来源和分级校验，首次读取可复用 15 分钟内的首屏记录，手动刷新会重新联网。关键词首屏仅在当前仓库的内存中保留 2 分钟，最多 12 组。清理 Pixiv 图片缓存也会清理榜单和搜索缓存。

缩略图只走保留尺寸的线路。自动模式优先通过 [PxveAPI 的代理接口](https://github.com/asadahimeka/pxve-api) 请求固定的 `https://i.pximg.net/c/…` 路径，省去 `/pximg` 跳转。全局最多同时处理 8 张小图。单张图片最多同时请求两条线路，缩略图在 180 毫秒后尝试第二条，详情和阅读器延迟 350 毫秒。拿到有效结果即取消其余请求。磁盘写入在后台排队，连续写入共用一次清理扫描。

当 Viewer 榜单或搜索结果已包含完整分页和原图地址时，应用会在内存中保留最多 120 份已通过分级、作品 ID 和页号校验的清单，有效期 3 分钟。点开作品时直接复用清单和封面。缺页、地址不完整或过期时重新请求详情。线路返回 401 或 403 时可重试。

## 资料线路

多线路模式中，当前网关在 160 毫秒内未完成时启动下一网关。官网回退延迟 1.5 秒，减少榜单逐项请求。线路报错时立即尝试下一条，取得有效结果后取消其余请求。主动取消不计入线路故障。

| 模式 | 取数顺序 |
| --- | --- |
| 自动优选 | 自定义 HTTPS 基址（已配置时）、Cocomi HibiAPI、PxveAPI、Pixiv 官网。配置 `JM_PROXY` 时先尝试官网 |
| 国内直连镜像 | 自定义 HTTPS HibiAPI 基址、Cocomi、PxveAPI |
| 国际 - Pixiv 官网 | `www.pixiv.net` 的公开 AJAX 接口与 `ranking.php` |
| 国际 - pixiv.pictures | Viewer 配套的 PxveAPI |

资料与图片各自选线和冷却。传输或格式失败的资料线路冷却 45 秒。作品被限制、缺少必要分级或属于动图时直接显示对应提示。官网榜单缺少 `xRestrict` 和 `sl`，先筛掉屏蔽或敏感条目，再分批核对候选作品详情。App API 检查 `x_restrict == 0`、`sanity_level == 2`、公开性和标签。自定义基址沿用同样的校验。两条线路都只使用公开请求，共用 Dio 工厂的 HTTP/1.1、代理和取消支持。

2026-11-29 在本任务的 Windows 出口使用 curl，禁用 curl 代理，实际取得以下响应。结果记录该出口的连通性。

| 接口 | 响应与耗时 |
| --- | --- |
| `api.cocomi.eu.org/api/pixiv` | 搜索返回 30 条。全年龄样本详情 HTTP 200，1,298 ms，日榜 HTTP 200，1,426 ms |
| `api.pxve.cc/api/pixiv` | 搜索返回 30 条。全年龄样本详情 HTTP 200，1,308 ms，日榜 HTTP 200，1,672 ms |
| `www.pixiv.net` | 公开详情和日榜 HTTP 200，约 1,370–1,400 ms |

两条网关的画师作品接口也返回了作品列表。官网画师入口取公开精选作品，HibiAPI 兼容服务支持翻页。新线路依据维护者公开的接口与路径接入。 [HibiAPI 实现](https://github.com/mixmoe/HibiAPI/blob/main/hibiapi/api/pixiv/api.py) · [PxveAPI 维护者文档](https://github.com/asadahimeka/pxve-api) · [Pixiv 作品分级](https://www.pixiv.help/hc/en-us/articles/39125149371289-What-are-work-ratings)

## 图片与缓存

在同一出口测试中，`pixiv.pictures` 主域的原路径、`/pximg/…` 和按作品 ID 拼出的短链都返回 HTTP 200 与 HTML。Viewer 的实际图片线路使用 `https://api.pxve.cc/pximg` 加官方 CDN 的原路径。样本请求返回 HTTP 301，完整响应落在 `https://i.pixiv.re` 的同一路径，最终为 HTTP 200、`image/jpeg`、27,443 字节，约 2,197 ms。

逐个移除请求头时，移除 `Origin: https://pixiv.pictures` 返回 HTTP 403。单独移除 `User-Agent`、`Referer` 或 `Accept` 仍返回 JPEG。客户端保留这四个请求头，每次跳转只接受已知 HTTPS 节点上的同一张图。品牌主域保留为作品链接入口。 [Pixiv Viewer 代理配置](https://github.com/asadahimeka/pixiv-viewer/blob/master/.env.example) · [Viewer 作品路径](https://github.com/asadahimeka/pixiv-viewer/blob/master/src/router/routes.js)

| 备用图床 | 样本响应与耗时 |
| --- | --- |
| `i.pximg.net` | JPEG，1,966 ms |
| `i.pixiv.nl` | JPEG，6,338 ms |
| `i.pixiv.re` | JPEG，6,915 ms |
| `pixiv.nl` | JPEG，3,053 ms |
| `pixiv.cat` | JPEG，3,030 ms |

`i.pixiv.nl` 和 `i.pixiv.re` 使用官方原路径。按 ID 的节点使用 `/{id}.jpg` 取首图，其余图片使用 `/{id}-{从 1 开始的页号}.jpg`。HTML、非支持的 MIME 类型、空响应、超时和非 404 的 HTTP 错误会让该图床冷却 15 秒。设置页测速显示耗时与错误原因，点选可用结果可保存首选节点。 [Pixiv.cat 后端](https://github.com/pixiv-cat/pixivcat-backend)

详情页优先显示缩略图，清晰图解码后淡入。图片缓存上限为内存 24 MiB、磁盘 128 MiB，可从 Pixiv 设置清理。长按作品卡片可以进入详情、探索作者或标签、复制链接和保存首图。原图保存把原始字节和相应的 MIME 类型交给现有保存通道。

## 动效

从 `b21f420` 选择性合入翻页外观、图片线路和大图浏览器。原气泡锚点按照固定高度贴在设置行底部，可能落在触发行外。沿用 `d45edd8` 的行内锚点、提前高度测量和收回时的勾选状态，压短去雾渐变，并在减少动态效果时关闭渐变。测试覆盖窄屏大字号、连续形变、长按松手和返回关闭气泡。Metal 使用实色菜单。

Liquid Glass 路由使用 `GlassPageTransitionsBuilder`，Metal 使用 `FadeForwardsPageTransitionsBuilder`。图片翻页的连续圆角、位移、缩放和暗角受阅读设置与系统减少动态效果控制。关闭时，按钮切页和完成滑动手势都直接跳到目标页。
