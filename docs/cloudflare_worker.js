// فنار الأحداث — صفحة الموبايل على Cloudflare
// تعرض نفس ملفات صفحة الموبايل المنشورة بفرع mobile بـ GitHub.
const SRC = 'https://raw.githubusercontent.com/wamirak80-cmd/Events-Lighthouse/mobile';
const TYPES = {
  html: 'text/html; charset=utf-8',
  json: 'application/json; charset=utf-8',
  webmanifest: 'application/manifest+json',
  png: 'image/png',
  pdf: 'application/pdf',
};
export default {
  async fetch(request) {
    const url = new URL(request.url);
    let path = decodeURIComponent(url.pathname);
    if (path.endsWith('/')) path += 'index.html';
    if (path.includes('..')) return new Response('Not found', { status: 404 });
    const res = await fetch(SRC + encodeURI(path), { cf: { cacheTtl: 60, cacheEverything: true } });
    if (!res.ok) return new Response('Not found', { status: 404 });
    const ext = path.split('.').pop().toLowerCase();
    const headers = new Headers();
    headers.set('content-type', TYPES[ext] || 'application/octet-stream');
    headers.set('cache-control', ext === 'json' || ext === 'html' ? 'no-cache' : 'public, max-age=300');
    return new Response(res.body, { status: 200, headers });
  },
};
