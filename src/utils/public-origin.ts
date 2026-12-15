// [nodewarden-fork L0] fork-patch: cdn-entry
//
// Public origin behind a reverse proxy (EdgeOne CDN -> Cloudflare Worker).
// The proxy routes to the Worker by Host and tells us the real public origin
// through X-Forwarded-Host / X-Forwarded-Proto.

const HOST_RE = /^(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)*[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?::\d{1,5})?$/i;

function firstHeaderValue(raw: string | null): string | null {
  if (!raw) return null;
  const first = raw.split(',')[0]?.trim();
  return first ? first : null;
}

export function getPublicOrigin(request: Request, url?: URL): string {
  const base = url ?? new URL(request.url);
  const forwardedHost = firstHeaderValue(request.headers.get('x-forwarded-host'));
  if (!forwardedHost || !HOST_RE.test(forwardedHost)) return base.origin;
  const protoRaw = firstHeaderValue(request.headers.get('x-forwarded-proto'))?.toLowerCase();
  const proto = protoRaw === 'http' || protoRaw === 'https' ? protoRaw : base.protocol.replace(':', '');
  return `${proto}://${forwardedHost}`;
}

export function getPublicHostname(request: Request, url?: URL): string {
  return new URL(getPublicOrigin(request, url)).hostname;
}

// Header that the CDN is configured to set when pulling from origin.
// It must be checked before CF-Connecting-IP: with a proxy in front, Cloudflare
// sets CF-Connecting-IP to the proxy node address, not the real client.
export const PROXY_CLIENT_IP_HEADER = 'x-edgeone-client-ip';
