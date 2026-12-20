# Loon 书源网络分流

固定规则地址：

<https://raw.githubusercontent.com/baili168/mtsk-open-source/book-sources/loon/source-routing.list>

在 Loon → 配置 → 规则 → 远程规则中添加上面的地址。文件里 `PROXY` 是占位策略名，导入后改成你实际的代理策略组。

## 当前分流

| 策略 | 书源／域名 |
|---|---|
| 代理 | 威视TV、夜读集、格格党 |
| 直连 | 555影视、韩小圈、奇优影院、泥视频、独播库、哈密瓜动漫、GetAV、黑猫动漫、全网高清影视、EcoHub、Y5影院、看看鸭 |
| 直连 | 其余小说、漫画、听书源 |

说明：

- 这是按当前源站域名维护的清单，不是“所有播放 CDN 都自动代理”。
- 如果某个源的播放 CDN 用了别的域名，需要在 `source-routing.list` 里补一条。
- 69书吧已切换到 `www.69shuba.cc`，按直连处理；旧 `www.69shuba.com` 仍返回 403。
- 斋书苑保留原始 `zsyxs.cc`，当前按直连处理；如果你的网络需要代理，把该条改成 `PROXY`。

## 维护

1. 改 `source-routing.list` 中的 `DOMAIN-SUFFIX,域名,PROXY|DIRECT`。
2. 提交到 `book-sources` 分支并推送。
3. Loon 更新远程规则即可，不需要重导书源。
