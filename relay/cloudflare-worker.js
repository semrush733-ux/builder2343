// Home CCTV - Telegram relay (Cloudflare Worker)
// Forwards the app's Telegram Bot API calls to api.telegram.org,
// for networks where Telegram is blocked. Only Bot API paths are allowed.
export default {
  async fetch(request) {
    const url = new URL(request.url);
    if (!url.pathname.startsWith("/bot") && !url.pathname.startsWith("/file/bot")) {
      return new Response("Home CCTV relay is running.", { status: 200 });
    }
    const target = "https://api.telegram.org" + url.pathname + url.search;
    const headers = new Headers(request.headers);
    headers.delete("host");
    const init = {
      method: request.method,
      headers,
      body: request.method === "GET" || request.method === "HEAD" ? undefined : request.body,
      redirect: "follow",
    };
    return fetch(target, init);
  },
};
