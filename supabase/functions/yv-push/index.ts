// YemVideo push sender (Supabase Edge Function, name: yv-push).
//
// The database calls this whenever a notification row is made. It looks the row up, builds
// the text, encrypts it for each of the recipient's devices (Web Push, RFC 8291) and hands it
// to the browser's push service, which delivers it even when YemVideo is closed.
//
// Nothing secret is written here. The signing key is made by this function the first time it
// runs and kept in a database table that only the server can read.
//
// Deploy with "Verify JWT" switched OFF: the database authenticates with its own secret header.

const enc = new TextEncoder();

function b64url(bytes) {
  let text = "";
  const view = new Uint8Array(bytes);
  for (let i = 0; i < view.length; i++) text += String.fromCharCode(view[i]);
  return btoa(text).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
function fromB64url(text) {
  const padded = text.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((text.length + 3) % 4);
  const raw = atob(padded);
  const out = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
  return out;
}
function join(...parts) {
  let size = 0;
  parts.forEach((part) => { size += part.length; });
  const out = new Uint8Array(size);
  let at = 0;
  parts.forEach((part) => { out.set(part, at); at += part.length; });
  return out;
}

// ----- The server's own key pair (VAPID) -----
export async function makeVapidKeys() {
  const pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  const privateJwk = await crypto.subtle.exportKey("jwk", pair.privateKey);
  const publicRaw = new Uint8Array(await crypto.subtle.exportKey("raw", pair.publicKey));
  return { privateJwk, publicKey: b64url(publicRaw) };
}

async function vapidHeader(endpoint, keys, contact) {
  const key = await crypto.subtle.importKey("jwk", keys.privateJwk, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const head = b64url(enc.encode(JSON.stringify({ typ: "JWT", alg: "ES256" })));
  const body = b64url(enc.encode(JSON.stringify({
    aud: new URL(endpoint).origin,
    exp: Math.floor(Date.now() / 1000) + 12 * 3600,
    sub: contact,
  })));
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, enc.encode(head + "." + body));
  return "vapid t=" + head + "." + body + "." + b64url(signature) + ", k=" + keys.publicKey;
}

// ----- Encrypting the message for one device (aes128gcm) -----
async function hkdf(salt, ikm, info, length) {
  const key = await crypto.subtle.importKey("raw", ikm, "HKDF", false, ["deriveBits"]);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt, info }, key, length * 8));
}
export async function encryptFor(subscription, text) {
  const devicePublic = fromB64url(subscription.p256dh);
  const deviceAuth = fromB64url(subscription.auth);
  const ours = await crypto.subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, true, ["deriveBits"]);
  const ourPublic = new Uint8Array(await crypto.subtle.exportKey("raw", ours.publicKey));
  const theirs = await crypto.subtle.importKey("raw", devicePublic, { name: "ECDH", namedCurve: "P-256" }, false, []);
  const shared = new Uint8Array(await crypto.subtle.deriveBits({ name: "ECDH", public: theirs }, ours.privateKey, 256));
  const ikm = await hkdf(deviceAuth, shared, join(enc.encode("WebPush: info\0"), devicePublic, ourPublic), 32);
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const contentKey = await hkdf(salt, ikm, enc.encode("Content-Encoding: aes128gcm\0"), 16);
  const nonce = await hkdf(salt, ikm, enc.encode("Content-Encoding: nonce\0"), 12);
  const aes = await crypto.subtle.importKey("raw", contentKey, "AES-GCM", false, ["encrypt"]);
  const sealed = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv: nonce }, aes, join(enc.encode(text), new Uint8Array([2]))));
  const header = new Uint8Array(21);
  header.set(salt, 0);
  new DataView(header.buffer).setUint32(16, 4096);
  header[20] = ourPublic.length;
  return join(header, ourPublic, sealed);
}

// Only real browser push services are ever contacted.
const PUSH_HOSTS = [/^fcm\.googleapis\.com$/, /\.push\.services\.mozilla\.com$/, /\.notify\.windows\.com$/, /\.push\.apple\.com$/];
export function allowedEndpoint(endpoint, extra) {
  try {
    const url = new URL(endpoint);
    if (extra && url.origin === extra) return true;
    return url.protocol === "https:" && PUSH_HOSTS.some((host) => host.test(url.hostname));
  } catch (_err) {
    return false;
  }
}

export async function sendPush(subscription, payload, keys, contact) {
  const body = await encryptFor(subscription, JSON.stringify(payload));
  return await fetch(subscription.endpoint, {
    method: "POST",
    headers: {
      "Authorization": await vapidHeader(subscription.endpoint, keys, contact),
      "Content-Encoding": "aes128gcm",
      "Content-Type": "application/octet-stream",
      "TTL": "86400",
      "Urgency": "normal",
    },
    body,
  });
}

// ----- The database, as the server -----
function database(env) {
  const base = env("SUPABASE_URL") + "/rest/v1";
  const key = env("SUPABASE_SERVICE_ROLE_KEY");
  const headers = { "apikey": key, "Authorization": "Bearer " + key, "Content-Type": "application/json" };
  return async function call(path, options) {
    const response = await fetch(base + path, {
      method: (options && options.method) || "GET",
      headers: Object.assign({}, headers, (options && options.headers) || {}),
      body: options && options.body ? JSON.stringify(options.body) : undefined,
    });
    if (!response.ok) throw new Error("database " + response.status + ": " + (await response.text()).slice(0, 200));
    const text = await response.text();
    return text ? JSON.parse(text) : null;
  };
}

async function settings(db) {
  const rows = await db("/yv_push_private?select=*&id=eq.1");
  if (!rows || !rows.length) throw new Error("run supabase-push.sql first");
  const row = rows[0];
  // Tells the database this code knows replies and mentions (supabase-comments.sql adds the column).
  if (typeof row.function_version === "number" && row.function_version < 4) {
    try { await db("/yv_push_private?id=eq.1", { method: "PATCH", body: { function_version: 4 } }); } catch (_err) { /* tried again next time */ }
  }
  if (!row.vapid_private || !row.vapid_public) {
    const made = await makeVapidKeys();
    // Only fills an empty row, so two first calls at once cannot each make a different key.
    await db("/yv_push_private?id=eq.1&vapid_public=is.null", { method: "PATCH", body: { vapid_private: made.privateJwk, vapid_public: made.publicKey } });
    return (await db("/yv_push_private?select=*&id=eq.1"))[0];
  }
  return row;
}

function reply(status, data) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
      "Access-Control-Allow-Methods": "POST, OPTIONS",
    },
  });
}

function wording(row, actorName, title) {
  const what = row.content && row.content.indexOf("cut:") === 0 ? "cut" : "video";
  const name = actorName || "Someone";
  if (row.kind === "like") return { title: name + " liked your " + what, body: title || "" };
  if (row.kind === "comment") return { title: name + " commented on your " + what, body: row.detail || "" };
  if (row.kind === "friend_request") return { title: name + " sent you a friend request", body: "" };
  if (row.kind === "subscribe") return { title: name + " subscribed to your channel", body: "" };
  if (row.kind === "new_post") return { title: name + " posted a new " + what, body: title || "" };
  if (row.kind === "reply") return { title: name + " replied to your comment", body: row.detail || "" };
  if (row.kind === "mention") return { title: name + " mentioned you in a comment", body: row.detail || "" };
  if (row.kind === "share") return { title: name + " sent you a " + what, body: title || "" };
  if (row.kind === "collab_invite") return { title: name + " invited you to collaborate", body: title || row.detail || "" };
  if (row.kind === "collab_accepted") return { title: name + " accepted your collaboration invitation", body: title || "" };
  if (row.kind === "announcement") {
    const lines = String(row.detail || "").split("\n");
    return { title: "YemVideo: " + lines[0], body: lines.slice(1).join(" ") };
  }
  if (row.kind === "friend_accepted") return { title: name + " accepted your friend request", body: "" };
  return { title: "New notification from " + name, body: row.detail || title || "" };
}

export async function handle(request, env) {
  if (request.method === "OPTIONS") return reply(200, {});
  if (request.method !== "POST") return reply(405, { error: "POST only" });
  let input = {};
  try { input = await request.json(); } catch (_err) { /* empty body */ }
  const db = database(env);
  let config;
  try { config = await settings(db); } catch (error) { return reply(500, { error: String(error.message || error) }); }

  // The app asks for the public key (this also makes the keys the first time).
  if (input.action === "key") return reply(200, { key: config.vapid_public });

  // Everything else must come from the database trigger.
  if (!config.hook_secret || request.headers.get("x-yv-hook") !== config.hook_secret) return reply(401, { error: "not allowed" });
  const id = String(input.id || "");
  if (!/^[0-9a-f-]{36}$/i.test(id)) return reply(400, { error: "no notification id" });

  const rows = await db("/yv_notifications?select=id,recipient,actor,kind,content,detail&id=eq." + id);
  if (!rows || !rows.length) return reply(200, { sent: 0, note: "notification is gone" });
  const row = rows[0];
  const devices = await db("/yv_push_subscriptions?select=endpoint,p256dh,auth&user_id=eq." + row.recipient);
  if (!devices || !devices.length) return reply(200, { sent: 0 });

  const actors = row.actor ? await db("/yv_channels?select=name&id=eq." + row.actor) : [];
  let title = "";
  const parts = String(row.content || "").split(":");
  if (parts.length >= 3 && /^[0-9a-f-]{36}$/i.test(parts[1])) {
    const posts = await db("/yv_posts?select=title&owner=eq." + parts[1] + "&local_id=eq." + encodeURIComponent(parts.slice(2).join(":")));
    if (posts && posts.length) title = posts[0].title || "";
  }
  const text = wording(row, actors && actors.length ? actors[0].name : "", title);
  const payload = { title: text.title, body: text.body, tag: "yv-" + row.id };
  const keys = { privateJwk: config.vapid_private, publicKey: config.vapid_public };
  const testOrigin = env("YV_PUSH_TEST_ORIGIN") || "";

  let sent = 0;
  for (const device of devices) {
    if (!allowedEndpoint(device.endpoint, testOrigin)) continue;
    try {
      const answer = await sendPush(device, payload, keys, config.contact || "https://10mohamednasser10.github.io/YemVideo/");
      if (answer.status === 404 || answer.status === 410) {
        // The device no longer exists: forget it.
        await db("/yv_push_subscriptions?endpoint=eq." + encodeURIComponent(device.endpoint), { method: "DELETE" });
      } else if (answer.ok) sent++;
    } catch (_err) { /* one device failing does not stop the others */ }
  }
  return reply(200, { sent });
}

// deno-lint-ignore no-explicit-any
const runtime = (globalThis as any).Deno;
if (runtime && runtime.serve) runtime.serve((request) => handle(request, (name) => runtime.env.get(name)));
