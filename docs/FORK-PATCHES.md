# Fork 补丁与上游同步

本仓库是 [shuaiplus/nodewarden](https://github.com/shuaiplus/nodewarden) 的 fork，在 `main` 上叠了少量
**不打算提交给上游**的补丁。目标：持续吃上游更新，补丁不被覆盖。

## 一句话模型

```
main = 上游 main + 一串「带 Fork-Patch trailer 的补丁提交」+「Fork-Meta 元数据提交」
```

- 补丁提交 message 必须有 `Fork-Patch: cdn-entry`
- 元数据提交用 `Fork-Meta:`
- 补丁改动处有 `[nodewarden-fork L1] fork-patch: cdn-entry` 锚点
- `wrangler.toml` / `wrangler.kv.toml` 设置 `workers_dev = false` / `preview_urls = false` / `keep_vars = true`：
  不暴露默认 workers.dev 入口，且部署时不清掉 Cloudflare 控制台里设置的明文变量

## 补丁 cdn-entry 做了什么

部署拓扑：客户端 → EdgeOne CDN（`vault.example.com`）→ Cloudflare Worker（`origin.example.net`）。

1. **对外 origin**：反向代理下 `request.url` 是源站域名（Worker 路由用的 Host），
   所以新增 `src/utils/public-origin.ts` 的 `getPublicOrigin()`，优先读
   `X-Forwarded-Host` / `X-Forwarded-Proto`。用在：
   - `src/router-public.ts`：`/config` 的 origin；`isSameOriginWriteRequest` 的同源判断
   - `src/utils/direct-upload.ts`：附件直传 URL
   - `src/utils/response.ts`：CORS 同源判断
   - `src/utils/account-passkeys.ts`：WebAuthn rpId / 允许 origin 默认值
2. **客户端 IP**：代理后 `CF-Connecting-IP` 是 CDN 节点地址。限流与审计优先读
   CDN 回源携带的 `X-EdgeOne-Client-IP`：
   - `src/services/ratelimit.ts` 的 `getClientIdentifier`
   - `src/services/audit-events.ts` 的 `auditRequestMetadata`

### 部署侧需要配的

- EdgeOne 规则引擎：回源请求加 `X-Forwarded-Host: vault.example.com`（以及可选 `X-Forwarded-Proto: https`）
- EdgeOne 网络优化：回源携带客户端 IP，头名设为 `X-EdgeOne-Client-IP`
- Cloudflare 控制台环境变量：`WEBAUTHN_RP_ID=vault.example.com`（或依赖补丁的默认值）；`JWT_SECRET` 用 Secret 类型
- EdgeOne 缓存：`/api/*`、`/identity/*`、`/notifications/*`、`/config` 不缓存
- EdgeOne WebSocket：开启

## 每日同步

`.github/workflows/sync-upstream.yml` 每天 + 手动触发：

| 判定 | 含义 | 动作 |
|---|---|---|
| NEEDED | 上游未实现 | rebase 重放补丁 |
| SUSPECT | 有痕迹 | 重放 + 告警 |
| IMPLEMENTED | 上游已实现 | 归档 → reset → 退役 |
| UNKNOWN | 结构大改 | 停手 |

编译/类型检查通过后才 `--force-with-lease` 推 main；冲突则推 `sync-conflict/<日期>` 分支并开 PR。

自检：`bash .github/scripts/detect-cdn-entry.sh --selftest`

## 退役记录

| 日期 | 补丁 | 上游实现点 | 说明 |
|---|---|---|---|
<!-- 退役记录由 workflow 自动追加 -->
