<p align="center">
  <img src="./NodeWarden.svg" alt="NodeWarden Logo" />
</p>

<p align="center">
  Bitwarden-compatible server running on Cloudflare Workers
</p>

<p align="center">
  <a href="https://workers.cloudflare.com/"><img src="https://img.shields.io/badge/Powered%20by-Cloudflare-F38020?logo=cloudflare&logoColor=white" alt="Powered by Cloudflare" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-LGPL--3.0-2ea44f" alt="License: LGPL-3.0" /></a>
  <a href="https://github.com/shuaiplus/NodeWarden/releases/latest"><img src="https://img.shields.io/github/v/release/shuaiplus/NodeWarden?display_name=tag" alt="Latest Release" /></a>

</p>

<p align="center">
  <a href="https://t.me/NodeWarden_News">Telegram Channel</a> |
  <a href="https://t.me/NodeWarden_Official">Telegram Group</a>
</p>

<p align="center">
  <a href="./README_ZH.md">中文</a> |
  <a href="./CONTRIBUTING.md">Contributing</a> |
  <a href="https://nodewarden.app">Official wiki</a>
</p>

> **Disclaimer**  
> This project is for learning and discussion purposes only. Please back up your vault regularly.  
> This project is not affiliated with Bitwarden. Please do not report NodeWarden issues to the official Bitwarden team.

---


---

## 本 fork 的部署说明（goovoz/nodewarden）

> 本 fork 基于 [shuaiplus/nodewarden](https://github.com/shuaiplus/nodewarden)，加了一处部署拓扑补丁：
> **CDN 入口（EdgeOne 国际版）+ Cloudflare Workers 算力**，让服务在中国大陆网络可直连、免 ICP 备案。
> 上游同步 / 补丁生命周期见 [docs/FORK-PATCHES.md](./docs/FORK-PATCHES.md)。

### 实现目的

`*.workers.dev` 在中国大陆存在 DNS 污染，客户端无法直连。本 fork 用 **EdgeOne 香港/境外节点** 作为大陆可达入口，
把请求转发到 Cloudflare Worker 的自定义域名，**算力仍留在 Cloudflare**（D1、KV、Durable Objects、Assets 全部保留）。

```
客户端（Bitwarden 手机 / 桌面 / 浏览器扩展）
  │  https://vault.example.com
  ▼
EdgeOne 国际版（overseas，免费版，免备案）
  │  源站：origin.example.net（HTTPS 443，回源 Host 同名）
  │  规则：NoCache、WebSocket、X-Forwarded-Host / X-EdgeOne-Client-IP
  ▼
Cloudflare Workers（自定义域名 origin.example.net）
  ├─ D1：元数据
  ├─ Workers KV：附件 / Send 文件（≤ 25 MiB）
  ├─ Durable Objects：实时推送（NotificationsHub）、备份（BackupTransferRunner）
  └─ Assets：Web Vault
```

### 需要准备的物料

| 物料 | 说明 |
|---|---|
| GitHub fork | 本仓库（含 `Fork-Patch: cdn-entry`） |
| Cloudflare 账号 | Worker + D1 + Workers KV（免费套餐即可；如遇 CPU 限制可升 Workers Paid） |
| 托管在 Cloudflare 的域名 | 如 `example.net`（NS 指向 Cloudflare），用于给 Worker 绑自定义域名 `origin.example.net` |
| 对外域名 | 如 `example.com`，DNS 在 DNSPod，用 CNAME 指向 EdgeOne 接入地址 |
| 腾讯云国际站 + EdgeOne | 免费版，加速区域选「全球（不含中国大陆）」，免备案 |
| 环境变量 | `JWT_SECRET`（≥32 字符随机串）、`WEBAUTHN_RP_ID`（对外主机名，如 `vault.example.com`） |
| （可选）官方 Bitwarden 手机 App | 可收推送；服务端会自动注册 Bitwarden push relay |

### 部署方法

**1. Cloudflare Worker（KV 模式）**

```bash
npm ci
npx wrangler login            # 或设置 CLOUDFLARE_API_TOKEN
npx wrangler d1 create nodewarden-db            # 若尚未创建
npx wrangler kv namespace create ATTACHMENTS_KV # 把 id 填进 wrangler.kv.toml
npm run deploy:kv
```

在 Cloudflare 控制台为 Worker 添加自定义域名 `origin.example.net`。

在 Cloudflare 控制台为 Worker 设置环境变量（不要只写进代码仓库）：

- `JWT_SECRET`：**Secret（加密）** 类型，≥32 字符随机串（或 `wrangler secret put JWT_SECRET`）
- `WEBAUTHN_RP_ID`（可选）：明文变量，填对外主机名（示例 `vault.example.com`）；不设置时补丁会从 `X-Forwarded-Host` 自动推导，经 CDN 访问时 rpId 仍为对外域名

`wrangler.toml` / `wrangler.kv.toml` 设了 `keep_vars = true`，部署时不会清掉控制台里设置的明文变量；`JWT_SECRET` 作为 Secret 也不会被部署删除。

> `wrangler.toml` / `wrangler.kv.toml` 已设 `workers_dev = false` 与 `preview_urls = false`，部署后不暴露默认 `*.workers.dev` 入口。

**2. EdgeOne 国际版**

- 站点 `example.com`（CNAME 接入，区域「全球（不含中国大陆）」）
- 加速域名 `vault.example.com`
- 源站 `origin.example.net`，回源协议 HTTPS、端口 443、回源 Host 同名
- 证书：EdgeOne 免费证书（`eofreecert`）
- 站点 / 规则：
  - WebSocket：开（Timeout 300）
  - 客户端 IP 头：开，头名 `X-EdgeOne-Client-IP`
  - L7 规则：host 为 `vault.example.com` → 缓存 **NoCache**；请求头 **set** `X-Forwarded-Host: vault.example.com`、`X-Forwarded-Proto: https`
  - 上传限制 `PostMaxSize` 默认已够（≥32 MB）

**3. DNSPod 记录**

```text
vault           CNAME  <EdgeOne 分配的 CNAME>          # 控制台「加速域名」里给的接入地址
_dnsauth.vault  CNAME  <EdgeOne 分配的验证 CNAME>      # 免费证书 DNS 委派验证，保留
```

> 以上域名（`example.com` / `example.net` / `vault.example.com`）均为示例，实际部署时换成自己的域名。

**4. 验证**

```bash
curl https://vault.example.com/api/version            # 200 "2026.6.0"
curl https://vault.example.com/config                 # environment 全部为 https://vault.example.com
curl -X POST https://vault.example.com/identity/accounts/prelogin   -H 'Content-Type: application/json' -d '{"email":"probe@example.com"}'
```

客户端服务器地址填 `https://vault.example.com`。

### 补丁内容（`Fork-Patch: cdn-entry`）

- 新增 `src/utils/public-origin.ts`：`getPublicOrigin()` 优先读取 `X-Forwarded-Host` / `X-Forwarded-Proto`
- 用于：`/config` 的对外地址、同源写校验、CORS 同源判断、附件直传 URL、Passkey rpId / 允许 origin
- 限流与审计优先读取 `X-EdgeOne-Client-IP`（代理后 `CF-Connecting-IP` 是 CDN 节点地址）
- `wrangler.toml` / `wrangler.kv.toml` 关闭 `workers_dev` 与 `preview_urls`

### 上游同步

`main = 上游 main + Fork-Patch 提交 + Fork-Meta 提交`。`.github/workflows/sync-upstream.yml` 每天 19:23 UTC
检查上游：有新提交则 rebase 重放补丁，`tsc --noEmit` + `npm run build` 通过后推送；冲突推分支开 PR 交人工；
上游自行实现同等能力时自动退役并归档。详见 [docs/FORK-PATCHES.md](./docs/FORK-PATCHES.md)。

### 已知限制

- KV 模式：附件 / Send 单文件 ≤25 MiB；免费额度 1 GB 存储、1000 次写/天
- Workers Free：10 ms CPU/请求；登录路径的 PBKDF2（100k 迭代）本部署实测可通过，若出现 1102 可升级 Workers Paid
- EdgeOne 免费版「不含中国大陆」无大陆节点，延迟取决于跨境线路；`cf-ray` 落点由 Cloudflare anycast 决定，无法固定
- 组织 / 集合 / 角色、SSO / SCIM 上游未实现
- 手机推送：官方 Bitwarden App 可收（服务端自动注册 Bitwarden push relay）；第三方客户端（如 Keyguard）收不到


## Feature comparison with the official Bitwarden server

| Feature | Bitwarden Free | NodeWarden | Notes |
|---|---|---|---|
| Web vault | ✅ | ✅ | **Original Web Vault UI** |
| TOTP | ❌ | ✅ | Includes `steam://` support |
| **PWA / offline** | ❌ | ✅ | **Installable, offline** |
| **Passkey login** | ✅ | ✅ | **passwordless auth** |
| API keys | ✅ | ✅ | CLI keys; create and rotate |
| Login 2FA | ✅ | ✅ | TOTP, YubiKey, Passkey |
| 2FA recovery codes | ✅ | ✅ | One-time 2FA disable codes |
| Real-time push sync | ✅ | ✅ | All device sync |
| Attachments / Send | ✅ | ✅ | Cloudflare R2 or KV |
| Import / export | ✅ | ✅ | Bitwarden JSON / CSV / **ZIP** |
| **Cloud backup center** | ❌ | ✅ | **Scheduled WebDAV / S3 incrementals** |
| Device management | ✅ | ✅ | **Remove devices; trust controls** |
| Login requests | ✅ | ✅ | **Cross-device login approval/unlock** |
| **Multi-user** | ✅ | ✅ | Invite-code registration |
| Domain rules | ✅ | ✅ | Equivalent domains, global exclusions |
| Fill-assist | ✅ | ✅ | `POST /fill-assist`|
| Organizations / collections / roles | ✅ | ❌ | Not implemented |
| SSO / SCIM / directory | ✅ | ❌ | Not implemented |

---

## Tested clients

- ✅ Windows desktop
- ✅ Mobile app
- ✅ Browser extension
- ✅ Linux desktop
- ⚠️ macOS desktop not fully verified yet

---

## Visual quick deploy

1. Fork the NodeWarden repository to your GitHub account
2. Open [Cloudflare Workers & Pages](https://dash.cloudflare.com/?to=/:account/workers-and-pages/create)
3. Choose **Continue with GitHub** and select your fork
4. Set **build command** to `npm run build` and **deploy command** to `npm run deploy`
   - For KV mode, change the deploy command to `npm run deploy:kv`
5. After deployment finishes, open the generated Workers URL

- The default Workers hostname may be unreachable on some networks. To use a custom domain, add it in [Workers settings](https://dash.cloudflare.com/?to=/:account/workers/services/view/nodewarden/production/settings).

- If the site reports a missing `JWT_SECRET`, add it as a **Secret** in Workers settings. In production use a random string of at least 32 characters; do not use temporary or example values.

- To hide the Web Vault, add a text variable named `HIDE_WEB_VAULT` with the value `1` under **Workers settings → Variables and Secrets**. While enabled, server-hosted frontend pages and static assets return `404 Not Found`, while the login, sync, attachment, icon, notification, and other server endpoints used by Bitwarden clients remain available; an already installed or cached PWA can continue using its local frontend. Delete the variable (or change it to anything other than `1`) to restore the server-hosted Web Vault.

- In this flow you hand code to Cloudflare to build and deploy. `wrangler.toml` or `wrangler.kv.toml` in the repo defines binding names; the Worker initializes the D1 schema on first request—no manual SQL upload.


> [!TIP] 
> Default R2 vs optional KV:
>   | Storage | Card required | Max single attachment / Send file | Free tier |
>   |---|---|---|---|
>   | R2 | Yes | 100 MB (soft limit, adjustable) | 10 GB |
>   | KV | No | 25 MiB (Cloudflare limit) | 1 GB |


## FAQ

- **After forking the repository, why can't I see my repository when connecting GitHub to Cloudflare, or why do I get a 404 after selecting it?**  
  This is usually related to how the GitHub fork is identified or how Cloudflare handles repository authorization and synchronization. If the fork keeps a repository name, description, or other information that is very similar to the upstream project, it may be more likely to trigger related restrictions or issues. It is recommended to rename the repository to something different from the upstream project when creating the fork, and change the repository description as well. For example, you can rename it to `2233warden`. If you have already created the fork, you can rename the repository and update its description in the GitHub repository settings, then try connecting it to Cloudflare again.

- **I deleted my deployment and redeployed it. Why does registration require an invite code again?**  
  Deleting the Worker or redeploying it does not automatically delete the persistent data that was already created. The users, invite codes, and related configuration stored in the D1 database and KV namespace are still there, so the newly deployed Worker continues to read the existing data and enforce the invite-code requirement.  
  If you want to start completely from scratch, you need to delete the corresponding **D1 database and KV namespace** as well.

- **I configured `JWT_SECRET`, but the page still says it is missing. Why?**  
  Make sure `JWT_SECRET` is configured under **Workers → Settings → Variables and Secrets**, specifically as a **Runtime variable or Secret**, rather than under **Build variables**.  
  Build-time variables are only available during the build process. They are not available to the Worker at runtime, so the build may succeed while the application still reports that `JWT_SECRET` is missing.

- **Why does `JWT_SECRET` seem to disappear after an upgrade or redeployment?**  
  It is recommended to store `JWT_SECRET` as a **Secret** rather than as a plain-text variable. `JWT_SECRET` is a sensitive runtime credential and should not be committed to the repository.  
  If your deployment process recreates or overwrites the Worker variable configuration, ordinary variables may be affected. Secrets are more appropriate for sensitive configuration that needs to remain available across multiple deployments. If the application still reports that `JWT_SECRET` is missing after a redeployment, check **Variables and Secrets** for the current Worker and make sure the Secret is still configured.

---

## How to update

- Manual: open your fork on GitHub; when the sync banner appears, click **Sync fork** → **Update branch**




## CLI deploy

```powershell
git clone https://github.com/shuaiplus/NodeWarden.git
cd NodeWarden

npm install
npx wrangler login

# Default: R2 mode
npm run deploy

# Optional: KV mode
npm run deploy:kv

# Local development
npm run dev
npm run dev:kv
```

---


## License

LGPL-3.0 License

---

## Credits

- [Bitwarden](https://bitwarden.com/) - Original design and clients
- [Vaultwarden](https://github.com/dani-garcia/vaultwarden) - Server implementation reference
- [Cloudflare Workers](https://workers.cloudflare.com/) - Serverless platform

---

## Contributors

<a href="https://github.com/shuaiplus/nodewarden/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=shuaiplus/nodewarden" alt="NodeWarden contributors" />
</a>

## Star History

<a href="https://www.star-history.com/?repos=shuaiplus%2FNodeWarden&type=timeline&legend=top-left">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=shuaiplus/NodeWarden&type=timeline&theme=dark&legend=top-left&sealed_token=ck0AMqR8EFMjJ6tMbnGDHT5QwMpO85IUuN7i8e82zRRNPtjoLsAAFwVzxmSZwaid97wLUwy56EEiVE9M-OY0cf16bQKBrU9GaauFoOFXGq-vMqcOyk0tIc4b3o1ZGfDw9IH8o6NUxC125TJkjKSLn9fxhFUUeNr1f1El0UcAUcjsMPl_LX80qQrlvQqp" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=shuaiplus/NodeWarden&type=timeline&legend=top-left&sealed_token=ck0AMqR8EFMjJ6tMbnGDHT5QwMpO85IUuN7i8e82zRRNPtjoLsAAFwVzxmSZwaid97wLUwy56EEiVE9M-OY0cf16bQKBrU9GaauFoOFXGq-vMqcOyk0tIc4b3o1ZGfDw9IH8o6NUxC125TJkjKSLn9fxhFUUeNr1f1El0UcAUcjsMPl_LX80qQrlvQqp" />
   <img alt="Star History Chart" src="https://api.star-history.com/chart?repos=shuaiplus/NodeWarden&type=timeline&legend=top-left&sealed_token=ck0AMqR8EFMjJ6tMbnGDHT5QwMpO85IUuN7i8e82zRRNPtjoLsAAFwVzxmSZwaid97wLUwy56EEiVE9M-OY0cf16bQKBrU9GaauFoOFXGq-vMqcOyk0tIc4b3o1ZGfDw9IH8o6NUxC125TJkjKSLn9fxhFUUeNr1f1El0UcAUcjsMPl_LX80qQrlvQqp" />
 </picture>
</a>
