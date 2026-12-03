// push-notify — 새 문의가 들어오면 등록된 브라우저(PC·안드로이드 휴대폰)로 알림을 보낸다.
//   부르는 곳: crm.consult 트리거 trg_consult_push(core.f_consult_push_kick) 가 pg_net 으로 · ?init=1 은 키만 만든다.
//   몇 번을 불러도 안전하다 — 누구에게 보낼지는 DB(fn_push_due)가 정하고, 고르면서 '보낸 곳' 표시를 옮긴다.
//   알림에는 내용을 싣지 않는다(빈 알림). 받은 브라우저가 자기 토큰으로 fn_notify_feed 를 읽어 띄운다(store/push-sw.js).
//   VAPID 키는 처음 부를 때 여기서 만들어 core.push_vapid 에 둔다 — 서비스 키로만 읽히고 코드·저장소에는 없다.
const SB_URL = Deno.env.get("SUPABASE_URL")!;
const SB_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const SUBJECT = "https://db.samsungat.co.kr";
const enc = new TextEncoder();

async function rpc(fn: string, args: unknown): Promise<any> {
  const res = await fetch(`${SB_URL}/rest/v1/rpc/${fn}`, {
    method: "POST",
    headers: { "Content-Type": "application/json", apikey: SB_KEY, Authorization: `Bearer ${SB_KEY}` },
    body: JSON.stringify(args ?? {}),
  });
  const txt = await res.text();
  if (!res.ok) throw new Error(`${fn}: HTTP ${res.status} ${txt.slice(0, 300)}`);
  return txt ? JSON.parse(txt) : null;
}

function b64u(buf: ArrayBuffer | Uint8Array): string {
  const b = buf instanceof Uint8Array ? buf : new Uint8Array(buf);
  let s = "";
  for (let i = 0; i < b.length; i++) s += String.fromCharCode(b[i]);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function vapidKeys(): Promise<{ pub: string; key: CryptoKey }> {
  let v = await rpc("fn_push_vapid_get", {});
  if (!v || !v.jwk) {
    const kp = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]) as CryptoKeyPair;
    const jwk = await crypto.subtle.exportKey("jwk", kp.privateKey);
    const pub = b64u(await crypto.subtle.exportKey("raw", kp.publicKey));
    await rpc("fn_push_vapid_set", { p_pub: pub, p_jwk: jwk });
    v = await rpc("fn_push_vapid_get", {});   // 동시에 만든 다른 호출이 먼저 넣었으면 그 키를 쓴다
  }
  const jwk = { ...v.jwk, key_ops: ["sign"], ext: true };
  const key = await crypto.subtle.importKey("jwk", jwk, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  return { pub: v.pub as string, key };
}

async function vapidJwt(aud: string, key: CryptoKey): Promise<string> {
  const h = b64u(enc.encode(JSON.stringify({ typ: "JWT", alg: "ES256" })));
  const p = b64u(enc.encode(JSON.stringify({ aud, exp: Math.floor(Date.now() / 1000) + 12 * 3600, sub: SUBJECT })));
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, enc.encode(`${h}.${p}`));
  return `${h}.${p}.${b64u(sig)}`;
}

const json = (o: unknown, status = 200) =>
  new Response(JSON.stringify(o), { status, headers: { "Content-Type": "application/json; charset=utf-8" } });

Deno.serve(async (req) => {
  try {
    const k = await vapidKeys();
    if (new URL(req.url).searchParams.get("init") === "1") return json({ ok: true, ready: !!k.pub });
    const due = (await rpc("fn_push_due", {})) as { id: number; endpoint: string }[];
    const ok: number[] = [], gone: number[] = [], fail: number[] = [];
    const jwts = new Map<string, string>();
    await Promise.all((due || []).map(async (d) => {
      try {
        const aud = new URL(d.endpoint).origin;
        if (!jwts.has(aud)) jwts.set(aud, await vapidJwt(aud, k.key));
        const r = await fetch(d.endpoint, {
          method: "POST",
          headers: { TTL: "3600", Urgency: "high", Authorization: `vapid t=${jwts.get(aud)}, k=${k.pub}` },
        });
        try { await r.body?.cancel(); } catch { /* 본문은 안 본다 */ }
        if (r.status === 404 || r.status === 410) gone.push(d.id);
        else if (r.ok) ok.push(d.id);
        else fail.push(d.id);
      } catch {
        fail.push(d.id);
      }
    }));
    if ((due || []).length) await rpc("fn_push_result", { p_ok: ok, p_gone: gone, p_fail: fail });
    return json({ ok: true, sent: ok.length, gone: gone.length, fail: fail.length });
  } catch (e) {
    return json({ ok: false, error: String(e).slice(0, 300) }, 500);
  }
});
