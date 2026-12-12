// Short link for the phone page: relays the GitHub Pages site unchanged.
// Deploy: npx wrangler pages deploy cloud/short_link --project-name fanar-iq --branch main
const ORIGIN = 'https://wamirak80-cmd.github.io/Events-Lighthouse';

export default {
  async fetch(request) {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return new Response('Method not allowed', { status: 405, headers: { Allow: 'GET, HEAD' } });
    }
    const url = new URL(request.url);
    const headers = new Headers();
    for (const h of ['accept', 'if-none-match', 'if-modified-since', 'range']) {
      const v = request.headers.get(h);
      if (v) headers.set(h, v);
    }
    const res = await fetch(ORIGIN + url.pathname + url.search, {
      method: request.method,
      headers,
      // Keep good answers for a minute only, and never keep an error (a file can be missing for a moment during a publish).
      cf: { cacheEverything: true, cacheTtlByStatus: { '200-299': 60, '300-599': -1 } },
    });
    const out = new Response(res.body, res);
    out.headers.set('Cache-Control', 'no-cache');
    out.headers.set('X-Robots-Tag', 'noindex, nofollow');
    out.headers.set('X-Content-Type-Options', 'nosniff');
    out.headers.set('Referrer-Policy', 'no-referrer');
    return out;
  },
};
