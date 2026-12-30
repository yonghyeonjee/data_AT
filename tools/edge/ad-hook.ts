// 잔디 발신 웹훅(/광고비) → 광고비 현황 답장  (Supabase Edge Function `ad-hook`, verify_jwt=false · mvp_458)
// POST /functions/v1/ad-hook?k=<키>          ← 잔디가 보낸다 (JSON: text · data · keyword · roomName · writer …)
// GET  /functions/v1/ad-hook?k=<키>&q=지난달  ← 브라우저로 같은 답을 확인할 때
// 답은 잔디가 그대로 그리는 모양 { body, connectColor, connectInfo:[{title,description}] } · 반드시 200.
//   data(명령어 뒤 글자) = '' 이번 달 · '지난달' · '11월' · '2611'
// 키는 core.api_key 'ad_hook' 의 sha256 과 대조 (public.fn_ad_hook · service_role 만 호출 가능). 헤더 x-dc-key 로 줘도 된다.
// 잔디 토큰 · 쓴 사람 메일 · 전화는 데이터센터로 넘기지 않는다. 받은 요청은 raw.webhook_log (hook 'ad_status') 에 남는다.
// 아무것도 보내지 않는다 — 물은 사람에게 답만 돌려준다.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const MAX = 64 * 1024;
const json = (o: unknown, status = 200) =>
  new Response(JSON.stringify(o), { status, headers: { "Content-Type": "application/json; charset=utf-8" } });
const say = (t: string) => json({ body: t, connectColor: "#9E9E9E" }, 200);
const s = (v: unknown, n: number) => (typeof v === "string" ? v.slice(0, n) : undefined);

Deno.serve(async (req: Request) => {
  const url = new URL(req.url);
  const k = (url.searchParams.get("k") || req.headers.get("x-dc-key") || "").trim();
  if (!/^[A-Za-z0-9_-]{16,128}$/.test(k)) return json({ ok: false, error: "key" }, 403);
  if (!["POST", "GET"].includes(req.method)) return json({ ok: false, error: "method" }, 405);

  const ctype = (req.headers.get("content-type") || "").toLowerCase();
  let inb: Record<string, unknown> = {};
  if (req.method === "POST") {
    try {
      const text = await req.text();
      if (text.length > MAX) return json({ ok: false, error: "too large" }, 413);
      if (ctype.includes("application/x-www-form-urlencoded")) {
        const o: Record<string, unknown> = {};
        for (const [fk, fv] of new URLSearchParams(text)) o[fk] = fv;
        inb = typeof o.payload === "string" ? { ...o, ...JSON.parse(o.payload as string) } : o;
      } else if (text.trim()) {
        const j = JSON.parse(text);
        if (j && typeof j === "object" && !Array.isArray(j)) inb = j;
      }
    } catch { inb = {}; }
  } else {
    inb = { data: url.searchParams.get("q") || "", platform: "browser" };
  }
  const writer = inb.writer && typeof inb.writer === "object" ? (inb.writer as Record<string, unknown>) : {};
  // 데이터센터로는 이것만 넘긴다 (토큰 · 메일 · 전화 제외)
  const body = {
    keyword: s(inb.keyword, 40), data: s(inb.data, 200) ?? "", roomName: s(inb.roomName, 80),
    writer: { name: s(writer.name, 40) }, platform: s(inb.platform, 20), createdAt: s(inb.createdAt, 40),
  };
  const meta = {
    ip: req.headers.get("cf-connecting-ip") || (req.headers.get("x-forwarded-for") || "").split(",")[0].trim(),
    ua: req.headers.get("user-agent") || "",
    ctype: ctype || req.method,
  };
  const base = Deno.env.get("SUPABASE_URL")!;
  const svc = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  let r: Response;
  try {
    r = await fetch(`${base}/rest/v1/rpc/fn_ad_hook`, {
      method: "POST",
      headers: { apikey: svc, Authorization: `Bearer ${svc}`, "Content-Type": "application/json", Accept: "application/json" },
      body: JSON.stringify({ p_key: k, p_body: body, p_meta: meta }),
      signal: AbortSignal.timeout(8000),
    });
  } catch {
    return say("[광고비 현황] 데이터센터에 닿지 못했습니다. 잠시 뒤 다시 불러 주세요.");
  }
  if (!r.ok) return say(`[광고비 현황] 데이터센터가 답하지 못했습니다 (${r.status}). 잠시 뒤 다시 불러 주세요.`);
  const res = await r.json() as Record<string, unknown>;
  if (res && res.reason === "key") return json({ ok: false, error: "key" }, 403);
  if (!res || res.ok !== true || !res.reply) return say("[광고비 현황] 지금은 만들지 못했습니다. 잠시 뒤 다시 불러 주세요.");
  return json(res.reply, 200);
});
