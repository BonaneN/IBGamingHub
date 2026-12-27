// IB Hub front door on Cloudflare Pages: the site is static files, and only /api/* runs this (see _routes.json).
// Pages settings: UPSTREAM (the backend URL), PROXY_SECRET (same value on the backend, so wrong-code limits stay per person).
export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (!url.pathname.startsWith('/api/')) return env.ASSETS.fetch(request);

    const upstream = new URL(env.UPSTREAM);
    url.protocol = upstream.protocol;
    url.host = upstream.host;

    const headers = new Headers(request.headers);
    headers.delete('cookie');
    headers.set('x-ibg-proxy', env.PROXY_SECRET || '');
    headers.set('x-ibg-client-ip', request.headers.get('cf-connecting-ip') || '');

    // Requests here are small JSON, so the body is read whole.
    const body = ['GET', 'HEAD'].includes(request.method) ? undefined : await request.arrayBuffer();
    try {
      const res = await fetch(url.toString(), { method: request.method, headers, body, redirect: 'manual' });
      return new Response(res.body, { status: res.status, statusText: res.statusText, headers: res.headers });
    } catch {
      return new Response(JSON.stringify({ ok: false, error: 'offline', message: 'The server did not answer. Try again.' }),
        { status: 502, headers: { 'content-type': 'application/json', 'cache-control': 'no-store' } });
    }
  },
};
