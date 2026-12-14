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

export async function onRequest({ request, params, env }) {
  if (!ALLOWED_METHODS.has(request.method)) {
    return new Response('Method not allowed', {
      status: 405,
      headers: { allow: 'GET, HEAD' },
    });
  }

  const segments = Array.isArray(params.path) ? params.path : [];
  if (segments[0] !== 'v2' || segments.some((s) => s === '..' || s === '.')) {
    return new Response('Not found', { status: 404 });
  }

  if (!env.LIBRARY_API_KEY) {
    return new Response('Library key is not configured', { status: 500 });
  }

  const incoming = new URL(request.url);
  const target = new URL(
    `${UPSTREAM}/${segments.map(encodeURIComponent).join('/')}`,
  );
  target.search = incoming.search;

  const headers = new Headers();
  for (const name of FORWARDED_HEADERS) {
    const value = request.headers.get(name);
    if (value) headers.set(name, value);
  }
  headers.set('x-api-key', env.LIBRARY_API_KEY);

  const upstream = await fetch(target, {
    method: request.method,
    headers,
    redirect: 'follow',
  });

  const response = new Response(upstream.body, upstream);
  response.headers.delete('set-cookie');
  return response;
}
