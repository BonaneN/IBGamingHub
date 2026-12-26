// Cloudflare Worker: a free front door for the Vercel site, for networks that cannot reach *.vercel.app.
// Settings -> Variables: UPSTREAM = https://your-project.vercel.app   PROXY_SECRET = a long random text (same on Vercel)
export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const upstream = new URL(env.UPSTREAM);
    url.protocol = upstream.protocol;
    url.host = upstream.host;

    const headers = new Headers(request.headers);
    headers.delete('cookie');
    // Tell the app who is really calling, proven with the shared secret, so wrong-code limits stay per person.
    headers.set('x-ibg-proxy', env.PROXY_SECRET || '');
    headers.set('x-ibg-client-ip', request.headers.get('cf-connecting-ip') || '');

    // Requests here are small JSON, so the body is read whole.
    const body = ['GET', 'HEAD'].includes(request.method) ? undefined : await request.arrayBuffer();
    const res = await fetch(url.toString(), { method: request.method, headers, body, redirect: 'manual' });
    return new Response(res.body, { status: res.status, statusText: res.statusText, headers: res.headers });
  },
};
