// Cloudflare Pages Function for the web app (preview.webuddhist.com).
//
// Proxies /library/v2/... to the TESTING library and adds its API key, so the
// key stays a Cloudflare secret and never reaches the browser. The web build's
// LIBRARY_API_URL is "/library" (see .github/workflows/web-preview.yml); the
// mobile apps call the library directly and don't use this.
//
// Secret: LIBRARY_API_KEY on the Pages project webuddhist-preview (Settings →
// Variables and secrets, Production). Set it with
//   npx wrangler pages secret put LIBRARY_API_KEY --project-name=webuddhist-preview
//
// `wrangler pages deploy` picks this folder up from the repository root.

// Fixed to the testing library: the web app never talks to prod.
const UPSTREAM = 'https://testing.library.webuddhist.com/api';

// The app only reads from the library (GET /v2/...). Anything else is refused,
// so the proxy can't be used to write with the key.
const ALLOWED_METHODS = new Set(['GET', 'HEAD']);

// Request headers passed on; everything else (cookies, the visitor's own
// X-API-Key) is dropped.
const FORWARDED_HEADERS = [
  'accept',
  'accept-language',
  'if-none-match',
  'if-modified-since',
];

const REDIRECT_STATUSES = new Set([301, 302, 303, 307, 308]);
const MAX_REDIRECTS = 3;

export async function onRequest({ request, env }) {
  if (!ALLOWED_METHODS.has(request.method)) {
    return new Response('Method not allowed', {
      status: 405,
      headers: { allow: 'GET, HEAD' },
    });
  }

  const segments = pathSegments(request.url);
  if (!segments || segments[0] !== 'v2') {
    return new Response('Not found', { status: 404 });
  }

  if (!env.LIBRARY_API_KEY) {
    return new Response('Library key is not configured', { status: 500 });
  }

  let target = new URL(`${UPSTREAM}/${segments.map(encodeURIComponent).join('/')}`);
  target.search = new URL(request.url).search;

  const headers = new Headers();
  for (const name of FORWARDED_HEADERS) {
    const value = request.headers.get(name);
    if (value) headers.set(name, value);
  }
  headers.set('x-api-key', env.LIBRARY_API_KEY);

  // Redirects are followed by hand. fetch's own 'follow' would resend the
  // X-API-Key header to wherever a Location points, even another host or
  // plain http. Only a redirect that stays inside the library's /api/v2 is
  // followed, always over https; anything else answers 502.
  let upstream;
  for (let hop = 0; ; hop++) {
    upstream = await fetch(target, {
      method: request.method,
      headers,
      redirect: 'manual',
    });
    if (!REDIRECT_STATUSES.has(upstream.status)) break;

    const next = hop < MAX_REDIRECTS ? sameLibraryUrl(upstream, target) : null;
    if (!next) return new Response('Bad gateway', { status: 502 });
    target = next;
  }

  const response = new Response(upstream.body, upstream);
  response.headers.delete('set-cookie');
  return response;
}

// The path after /library/, as decoded segments, or null when it isn't a
// plain path: an empty, "." or ".." segment, a bad %-escape, or a segment
// that decodes to a slash or backslash (e.g. "..%2F..%2Fv1"). Read from the
// raw URL so the check doesn't depend on how Pages decodes params.path.
function pathSegments(url) {
  const raw = new URL(url).pathname.replace(/^\/library\/?/, '');
  if (!raw) return null;
  const segments = [];
  for (const part of raw.split('/')) {
    let segment;
    try {
      segment = decodeURIComponent(part);
    } catch {
      return null;
    }
    if (
      segment === '' ||
      segment === '.' ||
      segment === '..' ||
      /[\/\\]/.test(segment)
    ) {
      return null;
    }
    segments.push(segment);
  }
  return segments;
}

// Where a redirect from the library points, forced to https, when it stays on
// the library host under /api/v2; otherwise null.
function sameLibraryUrl(response, from) {
  const location = response.headers.get('location');
  if (!location) return null;
  let next;
  try {
    next = new URL(location, from);
  } catch {
    return null;
  }
  const upstream = new URL(UPSTREAM);
  if (next.hostname !== upstream.hostname) return null;
  if (next.protocol !== 'https:' && next.protocol !== 'http:') return null;
  if (next.username || next.password) return null;
  next.protocol = 'https:';
  next.port = '';
  if (!next.pathname.startsWith(`${upstream.pathname}/v2/`)) return null;
  return next;
}
