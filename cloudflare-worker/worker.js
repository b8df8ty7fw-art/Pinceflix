/**
 * PirateFlix Cloud Edge Gateway — Cloudflare Worker
 * 100 % Gratuit • Bande passante ILLIMITÉE • 100 000 req/jour • 0 ms cold start 24h/24
 *
 * Routes :
 *  - GET  /health
 *  - GET  /tts?text=...&voice=fr-FR-HenriNeural&rate=1.05   (Microsoft Edge Neural TTS v2 direct via WebSocket)
 *  - POST /hls/find-ad & /hls/prewarm-ad                    (Scanner EBML/MP4 Range: bytes=0-262143)
 *  - GET  /proxy/sub?url=...                                (Proxy CORS sous-titres)
 */

const TRUSTED_CLIENT_TOKEN = "6A5AA1D4EAFF4E9FB37E23D68491D6F4";
const CHROMIUM_FULL_VERSION = "143.0.3650.75";
const CHROMIUM_MAJOR_VERSION = "143";
const SEC_MS_GEC_VERSION = `2-${CHROMIUM_FULL_VERSION}`;
const WIN_EPOCH_SEC = 11644473600;

const SHA256_INITIAL = [0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A, 0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19];
const SHA256_STATE = [0xFD9FBEA2, 0x91243CE7, 0xBE499094, 0xCD2E1E0A, 0x6C006F49, 0x04BD35AB, 0xFEB0A7E4, 0x03EFFBD2];
const SHA256_SCHEDULE = [0xEB24BF9E, 0x1558691F, 0xA0C09EE2, 0x0CFA32BA, 0xA622EE8C, 0xD1DD9491, 0xC0DD25A0, 0xF9E70AB6, 0xF0C31573, 0x7058CE4E, 0x7188E606, 0x00E5AB33, 0xD258B060, 0x72766564];
const SHA256_K = [
  0x428A2F98, 0x71374491, 0xB5C0FBCF, 0xE9B5DBA5, 0x3956C25B, 0x59F111F1, 0x923F82A4, 0xAB1C5ED5,
  0xD807AA98, 0x12835B01, 0x243185BE, 0x550C7DC3, 0x72BE5D74, 0x80DEB1FE, 0x9BDC06A7, 0xC19BF174,
  0xE49B69C1, 0xEFBE4786, 0x0FC19DC6, 0x240CA1CC, 0x2DE92C6F, 0x4A7484AA, 0x5CB0A9DC, 0x76F988DA,
  0x983E5152, 0xA831C66D, 0xB00327C8, 0xBF597FC7, 0xC6E00BF3, 0xD5A79147, 0x06CA6351, 0x14292967,
  0x27B70A85, 0x2E1B2138, 0x4D2C6DFC, 0x53380D13, 0x650A7354, 0x766A0ABB, 0x81C2C92E, 0x92722C85,
  0xA2BFE8A1, 0xA81A664B, 0xC24B8B70, 0xC76C51A3, 0xD192E819, 0xD6990624, 0xF40E3585, 0x106AA070,
  0x19A4C116, 0x1E376C08, 0x2748774C, 0x34B0BCB5, 0x391C0CB3, 0x4ED8AA4A, 0x5B9CCA4F, 0x682E6FF3,
  0x748F82EE, 0x78A5636F, 0x84C87814, 0x8CC70208, 0x90BEFFFA, 0xA4506CEB, 0xBEF9A3F7, 0xC67178F2
];
const CS64_COEFF = [0xE82E91B1, 0x44DE24C6, 0x3BEB65BC, 0xC89C5933, 0x8D1EC211, 0x314EF5D5, 0xE92491B1, 0xF0A5B9D5, 0x06064CF3, 0xDA79FA60, 0xBED20560, 0x89F9C9F8, 0x35FA38C6, 0xCB49E3C6];
const CS64_OFF = [0xB32700D0, 0x88DFF51D, 0x29514038, 0xB328CBDF, 0xD405B4D5, 0x26E55F3C, 0x607801C6, 0x82B2C1FB, 0xFA51A3DA, 0x207CC464, 0x3C3C74F3, 0xD2D14B61, 0xBB04A2C1, 0xC5626167];

const ror = (v, n) => ((v >>> n) | (v << (32 - n))) >>> 0;
const rol16 = (v) => ((v << 16) | (v >>> 16)) >>> 0;
const s0 = (v) => (ror(v, 7) ^ ror(v, 18) ^ (v >>> 3)) >>> 0;
const s1 = (v) => (ror(v, 17) ^ ror(v, 19) ^ (v >>> 10)) >>> 0;
const mul32 = (a, b) => Math.imul(a, b) >>> 0;
const readBE = (b, o) => (((b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3]) >>> 0);
const readLE = (b, o) => ((b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24)) >>> 0);

function sha256Rounds(st, w, firstRound) {
  let [a, b, c, d, e, f, g, h] = st;
  for (let i = firstRound; i < 64; i++) {
    const k = (firstRound === 14 && i === 14) ? 0xC9DC06A7 : SHA256_K[i];
    const t1 = (h + (ror(e, 6) ^ ror(e, 11) ^ ror(e, 25)) + (g ^ (e & (f ^ g))) + k + w[i]) >>> 0;
    const t2 = ((ror(a, 2) ^ ror(a, 13) ^ ror(a, 22)) + ((a & b) | (c & (a | b)))) >>> 0;
    h = g; g = f; f = e; e = (d + t1) >>> 0;
    d = c; c = b; b = a; a = (t1 + t2) >>> 0;
  }
  return [a, b, c, d, e, f, g, h];
}

function generateSecMsGecV2(unixOverride = null) {
  const unix = unixOverride != null ? unixOverride : Date.now() / 1000;
  let secs = Math.floor(unix) + WIN_EPOCH_SEC;
  secs -= secs % 300;
  const raw = `${secs}0000000${TRUSTED_CLIENT_TOKEN}`;
  const data = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) data[i] = raw.charCodeAt(i);

  const w = new Uint32Array(64);
  w[14] = ((data[0] << 16) | (data[1] << 8) | data[2]) >>> 0;
  w[15] = readBE(data, 3);
  for (let i = 16; i < 30; i++) {
    let v = SHA256_SCHEDULE[i - 16];
    if (i - 2 >= 14) v = (v + (i === 16 ? ((s1(w[i - 2]) ^ 0x000B92C0) >>> 0) : s1(w[i - 2]))) >>> 0;
    if (i - 7 >= 14) v = (v + w[i - 7]) >>> 0;
    if (i - 15 >= 14) v = (v + (i === 29 ? ((s0(w[i - 15]) ^ 0x059C0B80) >>> 0) : s0(w[i - 15]))) >>> 0;
    w[i] = v;
  }
  w[30] = (s1(w[28]) + w[23] + s0(w[15]) + w[14] + 0xC9DC06A7 - SHA256_K[14]) >>> 0;
  for (let i = 31; i < 64; i++) w[i] = (s1(w[i - 2]) + w[i - 7] + s0(w[i - 15]) + w[i - 16]) >>> 0;
  const wrk = sha256Rounds(SHA256_STATE, w, 14);
  const state = SHA256_INITIAL.map((v, i) => (v + wrk[i]) >>> 0);

  const length = 57 + data.length;
  const padZ = (((55 - length) % 64) + 64) % 64;
  const rem = data.length - 7;
  const padded = new Uint8Array(rem + 1 + padZ + 8);
  padded.set(data.subarray(7), 0);
  padded[rem] = 0x80;
  const bits = BigInt(length) * 8n;
  for (let i = 0; i < 8; i++) padded[padded.length - 1 - i] = Number((bits >> BigInt(i * 8)) & 0xFFn);
  for (let off = 0; off < padded.length; off += 64) {
    for (let i = 0; i < 16; i++) w[i] = readBE(padded, off + i * 4);
    for (let i = 16; i < 64; i++) w[i] = (s1(w[i - 2]) + w[i - 7] + s0(w[i - 15]) + w[i - 16]) >>> 0;
    const r = sha256Rounds(state, w, 0);
    for (let i = 0; i < 8; i++) state[i] = (state[i] + r[i]) >>> 0;
  }
  const digest = new Uint8Array(32);
  for (let i = 0; i < 8; i++) {
    digest[i * 4] = (state[i] >>> 24) & 0xFF;
    digest[i * 4 + 1] = (state[i] >>> 16) & 0xFF;
    digest[i * 4 + 2] = (state[i] >>> 8) & 0xFF;
    digest[i * 4 + 3] = state[i] & 0xFF;
  }

  const keyA = (readLE(digest, 0) | 1) >>> 0;
  const keyB = (readLE(digest, 4) | 1) >>> 0;
  const facA = mul32(keyA, 0x82893933);
  const facB = mul32(keyB, 0x82893933);
  const terms = [];
  const offs = [];
  for (let i = 0; i < 14; i++) {
    terms.push(mul32(CS64_COEFF[i], i % 2 === 0 ? facA : facB));
    offs.push(CS64_OFF[i]);
  }
  const padL = (1 + data.length + 3) & ~3;
  const buf = new Uint8Array(padL);
  buf.set(data, 1);
  const words = [];
  for (let i = 0; i < padL / 4; i++) words.push(readLE(buf, i * 4));
  if (words.length % 2 !== 0) words.push(0);
  for (let i = 0; i < words.length; i++) {
    const wd = words[i];
    let tm = mul32(wd, i % 2 === 0 ? keyA : keyB);
    let of = mul32(rol16(wd), i % 2 === 0 ? 0xEF0569FB : 0xC31713DB);
    if (i === 0) {
      tm = (tm + mul32(0xF2F90B1A, facA)) >>> 0;
      of = (of + 0x0B1A0000) >>> 0;
    }
    terms.push(tm);
    offs.push(of);
  }
  let swapAcc = 0, swapLast = 0, st2 = 0, acc = 0;
  for (let i = 0; i < terms.length; i += 2) {
    const x = terms[i], y = terms[i + 1];
    let t = rol16((offs[i] + x) >>> 0);
    let q = mul32(t, 0x76F50F34);
    swapAcc = (swapAcc + ((mul32(rol16(q), 0xC3EFEA97) + q) >>> 0)) >>> 0;
    t = rol16((offs[i + 1] + y) >>> 0);
    q = mul32(t, 0x1881CE3C);
    swapLast = (mul32(rol16(q), 0x35BD1EC9) + q) >>> 0;
    swapAcc = (swapAcc + swapLast) >>> 0;
    st2 = (mul32(st2, keyA) + x) >>> 0;
    st2 = mul32(rol16(st2), 0xCF98B111);
    st2 = mul32(rol16(st2), 0x87085B9F);
    st2 = mul32(rol16(st2), 0x12CEB96D);
    st2 = mul32(rol16(st2), 0x257E1D83);
    acc = (acc + st2) >>> 0;
    t = (mul32(st2, keyB) + y) >>> 0;
    t = mul32(rol16(t), 0xA27416F5);
    t = mul32(rol16(t), 0xD38396FF);
    st2 = mul32(rol16(mul32(rol16(t), 0x7C932B89)), 0xBFA49F69);
    acc = (acc + st2) >>> 0;
  }
  const lo = (swapLast ^ st2) >>> 0;
  const hi = (swapAcc ^ acc) >>> 0;
  const csBytes = new Uint8Array([lo & 0xFF, (lo >>> 8) & 0xFF, (lo >>> 16) & 0xFF, (lo >>> 24) & 0xFF, hi & 0xFF, (hi >>> 8) & 0xFF, (hi >>> 16) & 0xFF, (hi >>> 24) & 0xFF]);
  const toHex = (arr) => Array.from(arr, b => b.toString(16).padStart(2, "0")).join("").toUpperCase();
  return `${toHex(csBytes)}-${toHex(digest)}`;
}

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, HEAD, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Range, Accept",
  "X-Content-Type-Options": "nosniff",
  "X-Frame-Options": "DENY",
  "Referrer-Policy": "no-referrer",
  "Permissions-Policy": "geolocation=(), microphone=(), camera=()"
};

const BLOCKED_PRIVATE_HOST_RE = /^(?:localhost|0\.0\.0\.0|127\.|10\.|192\.168\.|169\.254\.|172\.(?:1[6-9]|2\d|3[01])\.|\[?::1\]?|\[?::ffff:|\[?fc[0-9a-f]{2}:|\[?fd[0-9a-f]{2}:|\[?fe80:|metadata\.google\.internal$|.*\.local$|.*\.internal$|\d+$|0x[0-9a-f]+$)/i;
const BLOCKED_DANGEROUS_EXT_RE = /\.(?:torrent|exe|msi|apk|dmg|pkg|bat|cmd|sh|scr|vbs|jar|iso|dll|com|zip|rar|7z|tar|gz|php|html|htm|svg)(?:$|[?#])/i;

function isSafePublicUrl(rawUrl, allowHttp = false) {
  if (!rawUrl || typeof rawUrl !== "string") return false;
  const trimmed = rawUrl.trim();
  if (!trimmed || trimmed.length > 4096) return false;
  let u;
  try { u = new URL(trimmed); } catch { return false; }
  const proto = u.protocol.toLowerCase();
  if (allowHttp ? (proto !== "https:" && proto !== "http:") : (proto !== "https:")) return false;
  const host = (u.hostname || "").toLowerCase();
  if (!host || BLOCKED_PRIVATE_HOST_RE.test(host)) return false;
  if (BLOCKED_DANGEROUS_EXT_RE.test(u.pathname || "")) return false;
  if (/btih:|magnet:/i.test(trimmed)) return false;
  return true;
}

const DEBRID_HOST_RE = /(?:alldebrid|real-debrid|torbox|premiumize|debrid-link|aiostreams|torrentio|comet|mediafusion|stremthru|jackettio|annatar|elfhosted)/i;

async function probeSingleStreamUrl(rawUrl, isLiveTv = false) {
  const t0 = Date.now();
  if (!isSafePublicUrl(rawUrl, isLiveTv)) {
    return { ok: false, hardDead: true, status: 0, ms: 0, contentType: "", reason: "blocked_url" };
  }
  // Les liens débrideurs (AllDebrid, RealDebrid, AIOStreams...) bloquent souvent les IP datacenter Cloudflare (403/HTML)
  // alors qu'ils fonctionnent parfaitement depuis l'appareil de l'utilisateur -> ne JAMAIS les marquer HS depuis le Worker !
  if (!isLiveTv && DEBRID_HOST_RE.test(rawUrl)) {
    return { ok: true, hardDead: false, status: 200, ms: 120, contentType: "", reason: "debrid_bypass_keep" };
  }
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), isLiveTv ? 2600 : 3500);
  try {
    const isHls = isLiveTv || /\.m3u8(?:$|[?#])/i.test(rawUrl);
    const r = await fetch(rawUrl, {
      method: "GET",
      headers: {
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36",
        "Range": isHls ? "bytes=0-4095" : "bytes=0-1023",
        "Accept": "*/*"
      },
      redirect: "follow",
      signal: ctrl.signal
    });
    const ms = Date.now() - t0;
    const ct = (r.headers.get("content-type") || "").toLowerCase();
    const isHardDeadHttp = (r.status === 404 || r.status === 410 || r.status === 451) || (isLiveTv && r.status >= 500);
    if (isHardDeadHttp) {
      try { await r.body?.cancel(); } catch {}
      return { ok: false, hardDead: true, status: r.status, ms, contentType: ct, reason: `http_${r.status}` };
    }
    if (!r.ok && r.status !== 206) {
      // 401/403/405/416/429 : souvent IP datacenter ou Range refusé -> garder visible !
      try { await r.body?.cancel(); } catch {}
      return { ok: true, hardDead: false, status: r.status, ms: ms + 400, contentType: ct, reason: `uncertain_${r.status}` };
    }
    const buf = new Uint8Array(await r.arrayBuffer()).subarray(0, 4096);
    if (buf.length < 16) {
      return { ok: false, hardDead: true, status: r.status, ms, contentType: ct, reason: "empty_body" };
    }
    const headTxt = new TextDecoder("utf-8", { fatal: false }).decode(buf.subarray(0, Math.min(buf.length, 512))).trimStart();
    if (ct.includes("text/html") || ct.includes("application/xhtml") || ct.includes("application/json")) {
      const explicitDead = /not\s*found|expired|deleted|404|no\s*longer/i.test(headTxt);
      if (explicitDead || isLiveTv) {
        return { ok: false, hardDead: true, status: r.status, ms, contentType: ct, reason: "html_or_json_error" };
      }
      return { ok: true, hardDead: false, status: r.status, ms: ms + 400, contentType: ct, reason: "uncertain_html_keep" };
    }
    if (isHls && (ct.includes("mpegurl") || /\.m3u8(?:$|[?#])/i.test(rawUrl))) {
      if (!headTxt.includes("#EXTM3U")) {
        return { ok: false, hardDead: true, status: r.status, ms, contentType: ct, reason: "invalid_m3u8" };
      }
    }
    return { ok: true, hardDead: false, status: r.status, ms, contentType: ct, reason: "ok" };
  } catch (err) {
    const ms = Date.now() - t0;
    return {
      ok: !isLiveTv,
      hardDead: false,
      status: 0,
      ms: ms + 800,
      contentType: "",
      reason: err?.name === "AbortError" ? "timeout" : "network_error"
    };
  } finally {
    clearTimeout(timer);
  }
}

const AD_RE = /(?:\baudiodesc\w*|\baudio[\s._-]*desc\w*|\bdescription[\s._-]*audio|\bvisual[\s._-]*impair\w*|\bmalvoyant\w*|\bnon[\s._-]*voyant\w*|\bdvs\b|\bvf[\s._-]*ad\b|\bfrench[\s._-]*ad\b|\bfr[\s._-]*ad\b|\bad[\s._-]*(?:fr|vf|vff|fre|fra)\b|\(ad\)|\[ad\]|\b-\s*ad\b|\bad\s*-)/i;
const FR_RE = /(?:\bfr\b|\bfre\b|\bfra\b|\bfrench\b|\bfran[cç]ais\b|\bvf\b|\bvff\b|\bvfi\b|\bvfb\b|\btruefrench\b|\bquebec\b|\bvq\b)/i;

function readEbmlId(u8, st, end) {
  if (st.p >= end) return -1;
  const first = u8[st.p];
  let len = 0, mask = 0x80;
  while (mask > 0 && len < 4) { len++; if ((first & mask) !== 0) break; mask >>= 1; }
  if (!len || st.p + len > end) return -1;
  let v = 0;
  for (let i = 0; i < len; i++) v = (v * 256) + u8[st.p + i];
  st.p += len;
  return v;
}

function readEbmlSize(u8, st, end) {
  if (st.p >= end) return -1;
  const first = u8[st.p];
  let len = 0, mask = 0x80;
  while (mask > 0 && len < 8) { len++; if ((first & mask) !== 0) break; mask >>= 1; }
  if (!len || st.p + len > end) return -1;
  let v = first & (mask - 1);
  for (let i = 1; i < len; i++) v = (v * 256) + u8[st.p + i];
  st.p += len;
  return v;
}

function scanEbmlFrenchAd(u8) {
  let tracksPos = -1;
  for (let i = 0; i + 4 < u8.length; i++) {
    if (u8[i] === 0x16 && u8[i + 1] === 0x54 && u8[i + 2] === 0xAE && u8[i + 3] === 0x6B) {
      tracksPos = i + 4;
      break;
    }
  }
  if (tracksPos < 0) return null;
  const st = { p: tracksPos };
  const tracksSize = readEbmlSize(u8, st, u8.length);
  if (tracksSize < 0) return null;
  const tracksEnd = Math.min(u8.length, st.p + tracksSize);
  const dec = new TextDecoder("utf-8", { fatal: false });
  let audioIdx = 0;
  while (st.p < tracksEnd) {
    const id = readEbmlId(u8, st, tracksEnd);
    if (id < 0) break;
    const sz = readEbmlSize(u8, st, tracksEnd);
    if (sz < 0) break;
    const childEnd = Math.min(tracksEnd, st.p + sz);
    if (id === 0xAE) {
      let trackType = 0, lang = "", name = "", visualImpaired = false;
      const tc = { p: st.p };
      while (tc.p < childEnd) {
        const cid = readEbmlId(u8, tc, childEnd);
        if (cid < 0) break;
        const csz = readEbmlSize(u8, tc, childEnd);
        if (csz < 0) break;
        const valEnd = Math.min(childEnd, tc.p + csz);
        const valLen = valEnd - tc.p;
        if (cid === 0x83 && valLen >= 1 && valLen <= 4) {
          let v = 0;
          for (let k = tc.p; k < valEnd; k++) v = (v << 8) | u8[k];
          trackType = v;
        } else if ((cid === 0x22B59C || cid === 0x22B59D) && valLen > 0 && valLen < 64) {
          const s = dec.decode(u8.subarray(tc.p, valEnd)).replace(/[\0\s]+/g, " ").trim();
          if (s) lang = s;
        } else if (cid === 0x536E && valLen > 0 && valLen < 256) {
          name = dec.decode(u8.subarray(tc.p, valEnd)).replace(/\0+/g, "").trim();
        } else if (cid === 0x55AD) {
          for (let k = tc.p; k < valEnd; k++) if (u8[k] !== 0) visualImpaired = true;
        }
        tc.p = valEnd;
      }
      if (trackType === 2) {
        if (FR_RE.test(`${lang} ${name}`) && (visualImpaired || AD_RE.test(name))) {
          return { audioIndex: audioIdx, label: name || "Français (AD)" };
        }
        audioIdx++;
      }
    }
    st.p = childEnd;
  }
  return null;
}

function scanMp4FrenchAd(u8) {
  let ascii = "";
  for (let i = 0; i < u8.length; i += 16384) {
    ascii += String.fromCharCode.apply(null, u8.subarray(i, Math.min(u8.length, i + 16384)));
  }
  let idx = ascii.indexOf("trak");
  let audioIdx = 0;
  while (idx >= 0) {
    const next = ascii.indexOf("trak", idx + 4);
    const end = next > 0 ? Math.min(next, idx + 8192) : Math.min(ascii.length, idx + 8192);
    const chunk = ascii.slice(idx, end);
    if (chunk.includes("soun")) {
      if ((AD_RE.test(chunk) || /describes-video/i.test(chunk)) && FR_RE.test(chunk)) {
        return { audioIndex: audioIdx, label: "Français (AD)" };
      }
      audioIdx++;
    }
    idx = ascii.indexOf("trak", idx + 4);
  }
  return null;
}

async function probeUrlForFrenchAd(targetUrl) {
  if (!isSafePublicUrl(targetUrl, false)) return null;
  try {
    const r = await fetch(targetUrl, {
      headers: { "User-Agent": "Mozilla/5.0", Range: "bytes=0-262143" },
      redirect: "follow"
    });
    if (!r.ok) return null;
    const u8 = new Uint8Array(await r.arrayBuffer());
    if (u8.length < 64) return null;
    return (u8[0] === 0x1A && u8[1] === 0x45 && u8[2] === 0xDF && u8[3] === 0xA3)
      ? scanEbmlFrenchAd(u8)
      : scanMp4FrenchAd(u8);
  } catch {
    return null;
  }
}

function escapeXml(s) {
  return String(s || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&apos;");
}

async function synthesizeEdgeTts(text, voice, rate) {
  const gec = generateSecMsGecV2();
  const cid = crypto.randomUUID().replace(/-/g, "");
  const muid = crypto.randomUUID().replace(/-/g, "").toUpperCase();
  const url = `https://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1?TrustedClientToken=${TRUSTED_CLIENT_TOKEN}&ConnectionId=${cid}&Sec-MS-GEC=${gec}&Sec-MS-GEC-Version=${SEC_MS_GEC_VERSION}`;
  const resp = await fetch(url, {
    headers: {
      Upgrade: "websocket",
      Pragma: "no-cache",
      "Cache-Control": "no-cache",
      Origin: "chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold",
      "User-Agent": `Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/${CHROMIUM_MAJOR_VERSION}.0.0.0 Safari/537.36 Edg/${CHROMIUM_MAJOR_VERSION}.0.0.0`,
      "Accept-Language": "en-US,en;q=0.9",
      Cookie: `muid=${muid};`
    }
  });
  const ws = resp.webSocket;
  if (!ws) return null;
  ws.accept();
  const pct = Math.round((Math.max(0.5, Math.min(2.0, Number(rate) || 1.0)) - 1.0) * 100);
  const rateStr = pct >= 0 ? `+${pct}%` : `${pct}%`;
  const ts = new Date().toUTCString().replace("GMT", "GMT+0000 (Coordinated Universal Time)");
  const reqId = crypto.randomUUID().replace(/-/g, "");

  return await new Promise((resolve) => {
    const chunks = [];
    let settled = false;
    const finish = (ok) => {
      if (settled) return;
      settled = true;
      try { ws.close(1000, "done"); } catch {}
      if (!ok || !chunks.length) { resolve(null); return; }
      const total = chunks.reduce((a, b) => a + b.byteLength, 0);
      const out = new Uint8Array(total);
      let off = 0;
      for (const c of chunks) { out.set(c, off); off += c.byteLength; }
      resolve(out.byteLength >= 128 ? out : null);
    };
    const timer = setTimeout(() => finish(false), 9000);
    ws.addEventListener("message", (ev) => {
      if (typeof ev.data === "string") {
        if (ev.data.includes("Path:turn.end")) { clearTimeout(timer); finish(true); }
      } else {
        const u8 = new Uint8Array(ev.data);
        if (u8.length >= 2) {
          const hl = (u8[0] << 8) | u8[1];
          if (hl + 2 <= u8.length) {
            const hdr = new TextDecoder("ascii").decode(u8.subarray(2, 2 + hl));
            if (hdr.includes("Path:audio")) chunks.push(u8.subarray(2 + hl));
          }
        }
      }
    });
    ws.addEventListener("close", () => { clearTimeout(timer); finish(true); });
    ws.addEventListener("error", () => { clearTimeout(timer); finish(false); });

    ws.send(`X-Timestamp:${ts}\r\nContent-Type:application/json; charset=utf-8\r\nPath:speech.config\r\n\r\n{"context":{"synthesis":{"audio":{"metadataoptions":{"sentenceBoundaryEnabled":"false","wordBoundaryEnabled":"false"},"outputFormat":"audio-24khz-48kbitrate-mono-mp3"}}}}\r\n`);
    ws.send(`X-RequestId:${reqId}\r\nContent-Type:application/ssml+xml\r\nX-Timestamp:${ts}Z\r\nPath:ssml\r\n\r\n<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='fr-FR'><voice name='${escapeXml(voice || "fr-FR-HenriNeural")}'><prosody pitch='+0Hz' rate='${rateStr}' volume='+0%'>${escapeXml(text)}</prosody></voice></speak>`);
  });
}

async function resolveYoutubeTrailerIos(videoId) {
  const vid = String(videoId || "").replace(/[^A-Za-z0-9_-]/g, "").slice(0, 16);
  if (vid.length < 6) return { ok: false, error: "Invalid videoId" };
  try {
    const r = await fetch("https://www.youtube.com/youtubei/v1/player?prettyPrint=false", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "User-Agent": "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X; fr_FR)"
      },
      body: JSON.stringify({
        videoId: vid,
        context: {
          client: {
            clientName: "IOS",
            clientVersion: "20.10.4",
            deviceMake: "Apple",
            deviceModel: "iPhone16,2",
            hl: "fr",
            gl: "FR"
          }
        }
      })
    });
    const d = await r.json();
    const status = d?.playabilityStatus?.status;
    const hlsUrl = d?.streamingData?.hlsManifestUrl || "";
    const capsRaw = d?.captions?.playerCaptionsTracklistRenderer?.captionTracks || [];
    const captions = capsRaw.filter(c => c?.baseUrl).map(c => {
      const lc = String(c.languageCode || "").toLowerCase();
      const nm = c?.name?.simpleText || (c?.name?.runs || []).map(x => x.text || "").join("") || lc.toUpperCase();
      return {
        lang: lc,
        name: nm,
        isFrench: lc.startsWith("fr"),
        isAuto: c.kind === "asr",
        url: `/trailer/captions?url=${encodeURIComponent(c.baseUrl)}`
      };
    }).sort((a, b) => (a.isFrench && !a.isAuto ? 0 : a.isFrench ? 1 : !a.isAuto ? 2 : 3) - (b.isFrench && !b.isAuto ? 0 : b.isFrench ? 1 : !b.isAuto ? 2 : 3));
    if (status === "OK" && hlsUrl) {
      return {
        ok: true,
        videoId: vid,
        title: d?.videoDetails?.title || "",
        duration: Number(d?.videoDetails?.lengthSeconds || 0),
        hlsUrl,
        proxyHlsUrl: `/trailer/hls?url=${encodeURIComponent(hlsUrl)}`,
        captions
      };
    }
    return { ok: false, videoId: vid, error: `No HLS (${status})`, captions };
  } catch (e) {
    return { ok: false, videoId: vid, error: String(e?.message || e) };
  }
}

function rewriteTrailerM3u8(raw, baseUrl) {
  const wrap = (u) => `/trailer/hls?url=${encodeURIComponent(new URL(u.trim(), baseUrl).toString())}`;
  const lines = String(raw || "").split(/\r?\n/);
  const hasAvc1 = lines.some(l => l.startsWith("#EXT-X-STREAM-INF") && /avc1/i.test(l));
  const out = [];
  let skipNext = false;
  for (const line of lines) {
    const s = line.trim();
    if (skipNext) {
      if (s && !s.startsWith("#")) { skipNext = false; continue; }
      if (!s) continue;
      skipNext = false;
    }
    if (hasAvc1 && s.startsWith("#EXT-X-STREAM-INF") && !/avc1/i.test(s)) {
      skipNext = true;
      continue;
    }
    if (!s) out.push(line);
    else if (s.startsWith("#")) out.push(line.includes('URI="') ? line.replace(/URI="([^"]+)"/g, (_, u) => `URI="${wrap(u)}"`) : line);
    else out.push(wrap(s));
  }
  return out.join("\n") + "\n";
}

export default {
  async fetch(request) {
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
    const url = new URL(request.url);

    if (url.pathname === "/health") {
      return Response.json({
        ok: true,
        service: "pirateflix-cf-edge",
        version: "6.7.0",
        cloud: true,
        cinechat: true,
        neuralTts: true,
        audioDescFinder: true,
        streamProbe: true,
        subProxy: true,
        trailerEngine: true,
        unlimitedBandwidth: true
      }, { headers: CORS });
    }

    if (request.method === "POST" && url.pathname === "/cinechat/recommend") {
      const payload = await request.json().catch(() => ({}));
      const query = String(payload.query || "").trim();
      if (!query) return Response.json({ ok: false, error: "missing_query" }, { status: 400, headers: CORS });
      try {
        const llmResp = await fetch("https://text.pollinations.ai/openai", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            model: "openai",
            temperature: 0.2,
            response_format: { type: "json_object" },
            messages: [
              {
                role: "system",
                content: "Tu es CinéChat, l'assistant cinéphile officiel de PirateFlix. Identifie 12 à 20 œuvres exactes correspondant au thème demandé (priorité absolue au thème sur la date, zéro hors-sujet, zéro hallucination). Réponds UNIQUEMENT en JSON valide : {\"interpretation\":\"...\",\"results\":[{\"rank\":1,\"title_fr\":\"...\",\"original_title\":\"...\",\"year\":1976,\"media_type\":\"movie\",\"confidence\":99,\"reason\":\"...\"}]}"
              },
              { role: "user", content: query }
            ]
          })
        });
        if (llmResp.ok) {
          const data = await llmResp.json().catch(() => null);
          let txt = String(data?.choices?.[0]?.message?.content || "").trim();
          txt = txt.replace(/^```(?:json)?\s*/i, "").replace(/\s*```$/i, "").trim();
          const parsed = JSON.parse(txt);
          if (parsed && Array.isArray(parsed.results) && parsed.results.length) {
            return Response.json({ ok: true, cloud: true, interpretation: parsed.interpretation || "", results: parsed.results.slice(0, 20) }, { headers: CORS });
          }
        }
      } catch {}
      return Response.json({ ok: false, fallbackClientCloud: true }, { status: 200, headers: CORS });
    }

    if (url.pathname === "/trailer/resolve") {
      const yt = (url.searchParams.get("yt") || "").trim();
      const info = await resolveYoutubeTrailerIos(yt);
      return Response.json(info, { status: info.ok ? 200 : 404, headers: CORS });
    }

    if (url.pathname === "/trailer/hls") {
      const target = (url.searchParams.get("url") || "").trim();
      let pu;
      try { pu = new URL(target); } catch { return new Response("Invalid url", { status: 400, headers: CORS }); }
      const host = (pu.hostname || "").toLowerCase();
      if (pu.protocol !== "https:" || !(host === "googlevideo.com" || host.endsWith(".googlevideo.com"))) {
        return new Response("Forbidden host", { status: 403, headers: CORS });
      }
      const r = await fetch(target, {
        headers: { "User-Agent": "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X; fr_FR)" }
      });
      const ct = (r.headers.get("content-type") || "").toLowerCase();
      if (ct.includes("mpegurl") || target.includes("hls_playlist") || target.includes("hls_variant") || target.endsWith(".m3u8")) {
        const txt = await r.text();
        return new Response(rewriteTrailerM3u8(txt, target), {
          status: r.status,
          headers: { ...CORS, "Content-Type": "application/vnd.apple.mpegurl", "Cache-Control": "no-store" }
        });
      }
      return new Response(r.body, {
        status: r.status,
        headers: { ...CORS, "Content-Type": ct || "video/mp2t", "Cache-Control": "public, max-age=180" }
      });
    }

    if (url.pathname === "/trailer/captions") {
      const target = (url.searchParams.get("url") || "").trim();
      let pu;
      try { pu = new URL(target); } catch { return new Response("Invalid url", { status: 400, headers: CORS }); }
      if (pu.protocol !== "https:" || pu.hostname.toLowerCase() !== "www.youtube.com" || !pu.pathname.startsWith("/api/timedtext")) {
        return new Response("Forbidden captions url", { status: 403, headers: CORS });
      }
      const vttUrl = target.includes("fmt=") ? target : `${target}${target.includes("?") ? "&" : "?"}fmt=vtt`;
      const r = await fetch(vttUrl, { headers: { "User-Agent": "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X; fr_FR)" } });
      const txt = await r.text();
      return new Response(txt, {
        status: r.status,
        headers: { ...CORS, "Content-Type": "text/vtt; charset=utf-8", "Cache-Control": "public, max-age=3600" }
      });
    }

    if (request.method === "POST" && url.pathname === "/probe") {
      const payload = await request.json().catch(() => ({}));
      const urls = Array.isArray(payload.urls) ? payload.urls.slice(0, 12) : [];
      const isLiveTv = Boolean(payload.isLiveTv);
      const results = await Promise.all(urls.map(async (u, index) => {
        const res = await probeSingleStreamUrl(u, isLiveTv);
        return { index, ...res };
      }));
      return Response.json({ ok: true, results }, { headers: { ...CORS, "Cache-Control": "no-store" } });
    }

    if (url.pathname === "/tts") {
      const text = (url.searchParams.get("text") || "").trim().slice(0, 360);
      const voice = (url.searchParams.get("voice") || "fr-FR-HenriNeural").trim();
      const rate = parseFloat(url.searchParams.get("rate") || "1.0");
      if (!text) return new Response("Missing text", { status: 400, headers: CORS });
      const mp3 = await synthesizeEdgeTts(text, voice, rate);
      if (!mp3) return new Response("TTS unavailable", { status: 502, headers: CORS });
      return new Response(mp3, {
        status: 200,
        headers: { ...CORS, "Content-Type": "audio/mpeg", "Cache-Control": "public, max-age=86400" }
      });
    }

    if (request.method === "POST" && (url.pathname === "/hls/find-ad" || url.pathname === "/hls/prewarm-ad")) {
      const payload = await request.json().catch(() => ({}));
      const urls = Array.isArray(payload.urls) ? payload.urls.slice(0, 6) : [];
      if (url.pathname === "/hls/prewarm-ad") {
        return Response.json({ ok: true, queued: true }, { headers: CORS });
      }
      const results = await Promise.all(urls.map(async (u, idx) => {
        const hit = await probeUrlForFrenchAd(u);
        return hit ? { streamIndex: idx, audioIndex: hit.audioIndex, label: hit.label } : null;
      }));
      const win = results.find(Boolean);
      if (win) {
        return Response.json({ ok: true, found: true, ...win }, { headers: CORS });
      }
      return Response.json({ ok: true, found: false }, { headers: CORS });
    }

    if (url.pathname === "/proxy/sub") {
      const target = url.searchParams.get("url") || "";
      if (!isSafePublicUrl(target, false)) return new Response("Invalid or blocked url", { status: 400, headers: CORS });
      const r = await fetch(target, { headers: { "User-Agent": "Mozilla/5.0" }, redirect: "follow" });
      const cl = Number(r.headers.get("content-length") || 0);
      if (cl > 4 * 1024 * 1024) return new Response("Subtitle too large", { status: 413, headers: CORS });
      const body = await r.arrayBuffer();
      if (body.byteLength > 4 * 1024 * 1024) return new Response("Subtitle too large", { status: 413, headers: CORS });
      return new Response(body, {
        status: r.status,
        headers: { ...CORS, "Content-Type": r.headers.get("Content-Type") || "text/plain; charset=utf-8" }
      });
    }

    return new Response("Not found", { status: 404, headers: CORS });
  }
};
