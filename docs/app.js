(() => {
  const AVATAR_COLORS = [
    { id: "red", bg: "#b91c1c", label: "Rouge" },
    { id: "blue", bg: "#1d4ed8", label: "Bleu" },
    { id: "emerald", bg: "#15803d", label: "Vert" },
    { id: "amber", bg: "#b45309", label: "Or" },
    { id: "purple", bg: "#7e22ce", label: "Violet" },
    { id: "slate", bg: "#334155", label: "Ardoise" }
  ];

  const GENRE_FR = {
    "Action": "Action",
    "Adventure": "Aventure",
    "Action & Adventure": "Action & Aventure",
    "Animation": "Animation",
    "Biography": "Biographie",
    "Comedy": "Comédie",
    "Crime": "Policier",
    "Documentary": "Documentaire",
    "Drama": "Drame",
    "Family": "Familial",
    "Fantasy": "Fantastique",
    "History": "Histoire",
    "Horror": "Horreur",
    "Kids": "Enfants",
    "Music": "Musique",
    "Mystery": "Mystère",
    "News": "Actualités",
    "Reality": "Téléréalité",
    "Reality-TV": "Téléréalité",
    "Romance": "Romance",
    "Sci-Fi": "Science-Fiction",
    "Science Fiction": "Science-Fiction",
    "Sci-Fi & Fantasy": "Science-Fiction & Fantastique",
    "Sport": "Sport",
    "Thriller": "Thriller",
    "War": "Guerre",
    "War & Politics": "Guerre & Politique",
    "Western": "Western"
  };

  function translateCatalogTitle(raw, type) {
    const clean = String(raw || "").trim();
    const lower = clean.toLowerCase();
    const exact = {
      "popular": type === "series" ? "Séries populaires" : "Films populaires",
      "top": type === "series" ? "Séries les mieux notées" : "Films les mieux notés",
      "featured": type === "series" ? "Séries à la une" : "Films à la une",
      "trending": type === "series" ? "Séries tendances" : "Films tendances",
      "new": type === "series" ? "Nouvelles séries" : "Nouveaux films",
      "popular - movies": "Films populaires",
      "popular - series": "Séries populaires",
      "top - movies": "Films les mieux notés",
      "top - series": "Séries les mieux notées"
    };
    if (exact[lower]) return exact[lower];
    return clean
      .replace(/\bPopular\b/g, "Populaires")
      .replace(/\bTrending\b/g, "Tendances")
      .replace(/\bFeatured\b/g, "À la une")
      .replace(/\bTop Rated\b/g, "Mieux notés")
      .replace(/\bMovies\b/g, "Films")
      .replace(/\bMovie\b/g, "Film")
      .replace(/\bSeries\b/g, "Séries");
  }

  const STORAGE = {
    profiles: "pinceflix_pwa_profiles_v1",
    activeId: "pinceflix_pwa_active_v1",
    favs: "pinceflix_pwa_favs_v1",
    history: "pinceflix_pwa_history_v1",
    settings: "pinceflix_pwa_settings_v1",
    titleLangs: "pinceflix_title_lang_prefs_v1",
    titleAds: "pinceflix_title_ad_prefs_v1",
    tvModes: "pinceflix_tv_mode_profiles_v1",
    kidsModes: "pinceflix_kids_mode_profiles_v1",
    tvFavs: "pinceflix_tv_favs_v1",
    tvLast: "pinceflix_tv_last_channel_v1"
  };

  // Migration transparente unique des anciennes clés locales vers Pinceflix (zéro perte de profil/historique)
  (() => {
    const legacyPrefix = ["not", "flix_pwa_"].join("");
    [["profiles", "profiles_v1"], ["activeId", "active_v1"], ["favs", "favs_v1"], ["history", "history_v1"], ["settings", "settings_v1"]].forEach(([k, suffix]) => {
      try {
        const newKey = STORAGE[k];
        const oldKey = legacyPrefix + suffix;
        if (!localStorage.getItem(newKey)) {
          const prev = localStorage.getItem(oldKey);
          if (prev != null) localStorage.setItem(newKey, prev);
        }
      } catch {}
    });
  })();

  const tmdbCache = new Map();
  const tmdbSeasonCache = new Map();
  const webLogoCache = new Map();
  const webStreamsCache = new Map();
  const webSubsCache = new Map();
  const APP_VERSION = "5.4.0";

  // Formatage universel de la durée d'un film ("136", "136 min", "2h16min", "2h 16m" -> "2h 16min" ou "52 min")
  function formatMovieRuntimeFr(raw) {
    if (raw == null) return "";
    if (typeof raw === "number" && Number.isFinite(raw) && raw > 0) {
      const total = Math.round(raw);
      const h = Math.floor(total / 60);
      const m = total % 60;
      if (h > 0 && m > 0) return `${h}h ${String(m).padStart(2, "0")}min`;
      if (h > 0) return `${h}h`;
      return `${m} min`;
    }
    const s = String(raw).trim();
    if (!s) return "";
    const hm = s.match(/(\d+)\s*h(?:\s*0*(\d+))?/i);
    if (hm) {
      const h = parseInt(hm[1], 10) || 0;
      const m = hm[2] ? parseInt(hm[2], 10) : 0;
      if (h > 0 || m > 0) {
        if (h > 0 && m > 0) return `${h}h ${String(m).padStart(2, "0")}min`;
        if (h > 0) return `${h}h`;
        return `${m} min`;
      }
    }
    const mins = s.match(/(\d+)\s*(?:min|m\b)?/i);
    if (mins) {
      const total = parseInt(mins[1], 10) || 0;
      if (total > 0 && total < 1200) {
        const h = Math.floor(total / 60);
        const m = total % 60;
        if (h > 0 && m > 0) return `${h}h ${String(m).padStart(2, "0")}min`;
        if (h > 0) return `${h}h`;
        return `${m} min`;
      }
    }
    return "";
  }

  // Normalisation du statut d'une série 100 % en français : En cours / Terminée / Annulée
  function normalizeSeriesStatusFr(rawStatus, releaseInfo = "") {
    const low = String(rawStatus || "").trim().toLowerCase();
    if (low) {
      if (/cancel|annul/.test(low)) return { label: "Annulée", cls: "is-canceled" };
      if (/return|continu|running|in production|planned|development|to be determined|ongoing|en cours/.test(low)) {
        return { label: "En cours", cls: "is-ongoing" };
      }
      if (/ended|finish|complet|termin/.test(low)) return { label: "Terminée", cls: "is-ended" };
    }
    const rel = String(releaseInfo || "").trim();
    if (/^\d{4}\s*[–-]\s*$/.test(rel)) return { label: "En cours", cls: "is-ongoing" };
    return null;
  }

  function computeSeriesMetaSummaryWeb(meta, videosList) {
    const vids = Array.isArray(videosList) ? videosList : [];
    const regularVids = vids.filter(v => (v.season ?? 0) > 0);
    const effectiveVids = regularVids.length ? regularVids : vids;
    const vidSeasons = new Set(effectiveVids.map(v => v.season).filter(s => s != null && s > 0));
    const tmdbSeasons = Number(meta?.numberOfSeasons || 0);
    const tmdbEpisodes = Number(meta?.numberOfEpisodes || 0);
    const seasonCount = Math.max(vidSeasons.size, tmdbSeasons);
    const epCount = Math.max(effectiveVids.length, tmdbEpisodes);
    const parts = [];
    if (seasonCount > 0) parts.push(`${seasonCount} ${seasonCount > 1 ? "saisons" : "saison"}`);
    if (epCount > 0) parts.push(`${epCount} ${epCount > 1 ? "épisodes" : "épisode"}`);
    return {
      countsText: parts.join(" • "),
      statusObj: normalizeSeriesStatusFr(meta?.status, meta?.rawReleaseInfo || meta?.releaseInfo)
    };
  }

  // Détection réelle du support matériel/natif HEVC (H.265) du navigateur :
  // Safari Apple décode HEVC nativement ; Chrome/Edge/Firefox sans décodeur HEVC MSE affichent un écran noir (audio seul) !
  let _cachedCanHevc = null;
  function canBrowserPlayHevc() {
    if (_cachedCanHevc !== null) return _cachedCanHevc;
    try {
      const ua = navigator.userAgent || "";
      const isAppleSafari = /Safari/i.test(ua) && !/Chrome|Chromium|CriOS|FxiOS|Edg|OPR|Android/i.test(ua);
      const testVid = document.createElement("video");
      if (isAppleSafari && testVid.canPlayType("application/vnd.apple.mpegurl") !== "") {
        _cachedCanHevc = true;
        return true;
      }
      const mseOk = typeof window.MediaSource !== "undefined"
        && typeof window.MediaSource.isTypeSupported === "function"
        && (window.MediaSource.isTypeSupported('video/mp4; codecs="hvc1.1.6.L93.B0"')
          || window.MediaSource.isTypeSupported('video/mp4; codecs="hev1.1.6.L93.B0"'));
      const vidOk = testVid.canPlayType('video/mp4; codecs="hvc1.1.6.L93.B0"') === "probably";
      _cachedCanHevc = Boolean(mseOk && vidOk);
    } catch {
      _cachedCanHevc = false;
    }
    return _cachedCanHevc;
  }

  let _cachedIsSafari = null;
  function isAppleSafariBrowser() {
    if (_cachedIsSafari !== null) return _cachedIsSafari;
    const ua = navigator.userAgent || "";
    _cachedIsSafari = Boolean(
      (/Safari/i.test(ua) && !/Chrome|Chromium|CriOS|FxiOS|Edg|OPR|Android/i.test(ua))
      || /iPad|iPhone|iPod/i.test(ua)
    );
    return _cachedIsSafari;
  }

  let _cachedCanMkv = null;
  function canBrowserPlayMkvDirectly() {
    if (_cachedCanMkv !== null) return _cachedCanMkv;
    try {
      if (isAppleSafariBrowser()) { _cachedCanMkv = false; return false; }
      const testVid = document.createElement("video");
      _cachedCanMkv = testVid.canPlayType("video/x-matroska") !== "";
    } catch {
      _cachedCanMkv = false;
    }
    return _cachedCanMkv;
  }

  let _cachedCanDolby = null;
  function canBrowserPlayDolbyAudio() {
    if (_cachedCanDolby !== null) return _cachedCanDolby;
    try {
      const testVid = document.createElement("video");
      _cachedCanDolby = testVid.canPlayType('audio/mp4; codecs="ec-3"') !== ""
        || testVid.canPlayType('audio/mp4; codecs="ac-3"') !== "";
    } catch {
      _cachedCanDolby = false;
    }
    return _cachedCanDolby;
  }

  let _hlsLoadPromise = null;
  function ensureHlsJsLoaded() {
    if (window.Hls) return Promise.resolve(true);
    if (_hlsLoadPromise) return _hlsLoadPromise;
    _hlsLoadPromise = new Promise((resolve) => {
      let settled = false;
      const done = (ok) => {
        if (settled) return;
        settled = true;
        if (!ok) _hlsLoadPromise = null;
        resolve(ok);
      };
      // Attendre brièvement si le script jsDelivr defer est encore en train de finir
      const waitCheck = setInterval(() => {
        if (window.Hls) { clearInterval(waitCheck); done(true); }
      }, 60);
      setTimeout(() => {
        clearInterval(waitCheck);
        if (window.Hls) return done(true);
        const s = document.createElement("script");
        s.src = "https://unpkg.com/hls.js@1/dist/hls.min.js";
        s.async = true;
        s.onload = () => done(Boolean(window.Hls));
        s.onerror = () => done(Boolean(window.Hls));
        document.head.appendChild(s);
        setTimeout(() => done(Boolean(window.Hls)), 6000);
      }, 450);
    });
    return _hlsLoadPromise;
  }

  // Bouclier Anti-P2P, Anti-SSRF & HTTPS strict (films & séries) :
  // Bloque 100 % des flux P2P/BitTorrent (infoHash, magnet:, .torrent, marqueurs [P2P]),
  // exige HTTPS chiffré pour films/séries, et bloque les IP privées (SSRF) ainsi que les exécutables/archives/HTML.
  const BLOCKED_DANGEROUS_EXT_RE = /\.(?:torrent|exe|msi|apk|dmg|pkg|bat|cmd|sh|scr|vbs|jar|iso|dll|com|zip|rar|7z|tar|gz|php|html|htm|svg)(?:$|[?#])/i;
  const PRIVATE_HOST_RE = /^(?:localhost|0\.0\.0\.0|127\.|10\.|192\.168\.|169\.254\.|172\.(?:1[6-9]|2\d|3[01])\.|\[?::1\]?|\[?::ffff:|\[?fc[0-9a-f]{2}:|\[?fd[0-9a-f]{2}:|\[?fe80:|metadata\.google\.internal$|.*\.local$|.*\.internal$|\d+$|0x[0-9a-f]+$)/i;
  const P2P_LABEL_RE = /(?:\[\s*p2p\s*\]|\bp2p\b|direct[\s._-]*torrent|uncached[\s._-]*p2p|⚡\s*p2p|bittorrent|magnet:)/i;

  function isTrustedUpdateUrlWeb(rawUrl) {
    if (!rawUrl || typeof rawUrl !== "string") return false;
    try {
      const u = new URL(rawUrl.trim());
      return u.protocol === "https:" && u.hostname.toLowerCase() === "github.com" &&
        u.pathname.toLowerCase().startsWith("/b8df8ty7fw-art/pinceflix/releases/");
    } catch { return false; }
  }

  // ==================== FIABILITÉ DES FLUX EN TEMPS RÉEL (MASQUAGE HS + RÉ-ACTIVATION AUTO) ====================
  const webStreamHealthMap = new Map();
  function webHealthKeyForUrl(rawUrl) {
    if (!rawUrl || typeof rawUrl !== "string") return "";
    const u = rawUrl.trim();
    if (!u) return "";
    try {
      const p = new URL(u);
      const q = p.search && p.search.length <= 160 ? p.search : "";
      return `${p.hostname.toLowerCase()}${p.pathname}${q}`;
    } catch { return u; }
  }
  function webCooldownMsForFailures(fails) {
    if (fails <= 1) return 180000;  // 3 min avant ré-essai auto
    if (fails === 2) return 420000; // 7 min
    return 900000;                  // 15 min max
  }
  function reportWebStreamSuccess(rawUrl, latencyMs = 120) {
    const k = webHealthKeyForUrl(rawUrl);
    if (!k) return;
    webStreamHealthMap.set(k, { alive: true, latencyMs: Math.max(1, Number(latencyMs) || 120), checkedAt: Date.now(), failures: 0, reason: "runtime_ok" });
  }
  function reportWebStreamFailure(rawUrl, reason = "runtime_error") {
    const k = webHealthKeyForUrl(rawUrl);
    if (!k) return;
    const prev = webStreamHealthMap.get(k);
    const fails = Math.min(6, (prev?.failures || 0) + 1);
    webStreamHealthMap.set(k, { alive: false, latencyMs: 9999, checkedAt: Date.now(), failures: fails, reason: String(reason || "error") });
  }
  function isWebStreamQuarantined(rawUrl) {
    const k = webHealthKeyForUrl(rawUrl);
    if (!k) return false;
    const rec = webStreamHealthMap.get(k);
    if (!rec || rec.alive) return false;
    return (Date.now() - rec.checkedAt) < webCooldownMsForFailures(rec.failures);
  }
  const WEB_DEBRID_HOST_RE = /(?:alldebrid|real-debrid|torbox|premiumize|debrid-link|aiostreams|torrentio|comet|mediafusion|stremthru|jackettio|annatar|elfhosted)/i;
  const WEB_HARD_DEAD_REASONS = new Set(["http_404", "http_410", "http_451", "empty_body", "invalid_m3u8", "blocked_url"]);

  async function filterHealthyStreamsRealtimeWeb(streams, isLiveTv = false, maxProbe = 8) {
    if (!Array.isArray(streams) || !streams.length) return [];
    const safeOnly = streams.filter(s => isSafeDirectStream(s, isLiveTv));
    if (!safeOnly.length) return [];
    const notQuarantined = safeOnly.filter(s => !isWebStreamQuarantined(s.url));
    const pool = notQuarantined.length ? notQuarantined : safeOnly;
    const toProbe = pool.slice(0, maxProbe);
    const remainder = pool.slice(maxProbe);

    // Identifie les URLs à sonder (les liens débrideurs AllDebrid/AIOStreams ne sont JAMAIS sondés par IP datacenter Cloudflare
    // car AllDebrid bloque les IP datacenter en 403/HTML alors que le flux est 100 % fonctionnel sur l'appareil de l'utilisateur !)
    const now = Date.now();
    const needProbeIndices = [];
    const urlsToProbe = [];
    toProbe.forEach((st, idx) => {
      if (!isLiveTv && WEB_DEBRID_HOST_RE.test(st.url || "")) return;
      const k = webHealthKeyForUrl(st.url);
      const cached = k ? webStreamHealthMap.get(k) : null;
      const ttl = cached ? (cached.alive ? 180000 : webCooldownMsForFailures(cached.failures)) : 0;
      if (!cached || (now - cached.checkedAt) >= ttl) {
        needProbeIndices.push(idx);
        urlsToProbe.push(st.url);
      }
    });

    if (urlsToProbe.length) {
      const gwCandidates = [
        typeof localTurboGatewayUrl === "string" ? localTurboGatewayUrl : "",
        typeof getEdgeGateway === "function" ? getEdgeGateway() : ""
      ].filter((u, i, arr) => u && /^https?:\/\//i.test(u) && arr.indexOf(u) === i);

      let probedViaGw = false;
      for (const gw of gwCandidates) {
        try {
          const ctrl = new AbortController();
          const t = setTimeout(() => ctrl.abort(), 3200);
          const resp = await fetch(`${gw.replace(/\/+$/, "")}/probe`, {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ urls: urlsToProbe, isLiveTv: Boolean(isLiveTv) }),
            signal: ctrl.signal
          });
          clearTimeout(t);
          if (resp.ok) {
            const data = await resp.json().catch(() => null);
            if (data && Array.isArray(data.results) && data.results.length) {
              probedViaGw = true;
              data.results.forEach((r) => {
                const origPos = needProbeIndices[r.index];
                const st = origPos != null ? toProbe[origPos] : null;
                if (!st?.url) return;
                const reason = String(r.reason || `http_${r.status || 0}`);
                const isHardDead = Boolean(r.hardDead) || WEB_HARD_DEAD_REASONS.has(reason) || (isLiveTv && Number(r.status) >= 500);
                if (r.ok) {
                  reportWebStreamSuccess(st.url, r.ms || 150);
                } else if (isHardDead) {
                  reportWebStreamFailure(st.url, reason);
                }
              });
              break;
            }
          }
        } catch {}
      }
      // Fallback léger direct côté navigateur (ne masque QUE les 404/410 prouvés HS, jamais une erreur CORS/403 !)
      if (!probedViaGw) {
        await Promise.all(needProbeIndices.slice(0, 6).map(async (origPos) => {
          const st = toProbe[origPos];
          if (!st?.url) return;
          const t0 = performance.now();
          const ctrl = new AbortController();
          const timer = setTimeout(() => ctrl.abort(), 2400);
          try {
            const r = await fetch(st.url, {
              method: "GET",
              headers: { Range: "bytes=0-511" },
              mode: "cors",
              credentials: "omit",
              referrerPolicy: "no-referrer",
              signal: ctrl.signal
            });
            clearTimeout(timer);
            const ms = Math.max(1, Math.round(performance.now() - t0));
            const ct = (r.headers.get("content-type") || "").toLowerCase();
            if ((r.ok || r.status === 206) && !ct.includes("text/html") && !ct.includes("application/json")) {
              reportWebStreamSuccess(st.url, ms);
            } else if (r.status === 404 || r.status === 410 || r.status === 451) {
              reportWebStreamFailure(st.url, `http_${r.status}`);
            }
          } catch {
            clearTimeout(timer);
          }
        }));
      }
    }

    const aliveProbed = [];
    const softPool = [];
    toProbe.forEach((st, idx) => {
      const rec = webStreamHealthMap.get(webHealthKeyForUrl(st.url));
      if (!rec || rec.alive) {
        aliveProbed.push({ st, idx, ms: rec?.latencyMs ?? 500 });
      } else if (!WEB_HARD_DEAD_REASONS.has(rec.reason)) {
        softPool.push(st);
      }
    });

    if (aliveProbed.length) {
      aliveProbed.sort((a, b) => a.ms - b.ms || a.idx - b.idx);
      return [...aliveProbed.map(x => x.st), ...remainder];
    }
    if (remainder.length) return remainder;
    return softPool.length ? softPool : pool;
  }

  // ==================== VÉRIFICATION STRICTE TITRE / ANNÉE / SUITE / SAMPLE ====================
  const WEB_SAMPLE_TRAILER_RE = /(?:\bsample\b|\btrailer\b|\bteaser\b|\bbande[\s._-]*annonce\b|\bmaking[\s._-]*of\b|\bdeleted[\s._-]*scenes?\b|\bfeaturette\b|\bpreview\b)/i;
  const WEB_SERIES_TAG_IN_MOVIE_RE = /(?:\bS\d{1,2}[\s._-]*E\d{1,3}\b|\b\d{1,2}x\d{2}\b|\b(?:saison|season)[\s._-]*\d{1,2}\b|\bcomplete[\s._-]*series\b|\bintegrale\b)/i;
  const WEB_SEQUEL_MARKER_RE = /(?:\b(?:part|partie|vol(?:ume)?|chapitre|chapter|tome|episode)[\s._-]*(?:[2-9]|ii|iii|iv|v|vi)\b|\b(?:ii|iii|iv)\b)/i;
  const WEB_TITLE_STOP_WORDS = new Set([
    "the", "and", "for", "with", "from", "into", "that", "this", "les", "des", "une", "pour", "dans",
    "avec", "sur", "par", "aux", "que", "qui", "est", "sont", "film", "movie", "serie", "series"
  ]);

  function extractWebYearInt(raw) {
    const m = String(raw || "").match(/\b(19[2-9]\d|20[0-3]\d)\b/);
    return m ? Number(m[1]) : null;
  }

  function extractWebTitleTokens(raw) {
    if (!raw) return new Set();
    const norm = String(raw)
      .normalize("NFD")
      .replace(/[\u0300-\u036f]/g, "")
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, " ")
      .trim();
    const out = new Set();
    for (const w of norm.split(/\s+/)) {
      if (w.length >= 3 && !WEB_TITLE_STOP_WORDS.has(w) && !/^\d+$/.test(w)) out.add(w);
    }
    return out;
  }

  function extractWebStreamTitleStem(st) {
    const raw = String(
      st?.behaviorHints?.filename ||
      String(st?.title || "").split(/\r?\n/)[0] ||
      String(st?.description || "").split(/\r?\n/)[0] ||
      ""
    ).trim();
    if (!raw) return "";
    const cutRe = /(?:\b(?:19[2-9]\d|20[0-3]\d)\b|\bS\d{1,2}E\d{1,3}\b|\b(?:2160p|1080p|720p|480p|4k|uhd|hdr|dv|dolby|bluray|bdrip|brrip|web[-.]?dl|webrip|hdtv|remux|french|truefrench|vff|vfq|vfi|multi|vostfr|x264|x265|h264|h265|hevc|av1|aac|dts|ac3|ddp)\b)/i;
    const m = cutRe.exec(raw);
    const stem = (m && m.index > 2) ? raw.slice(0, m.index) : raw;
    return stem.replace(/\.[a-z0-9]{2,4}$/i, "").trim();
  }

  function scoreStreamContentMatchWeb(st, mediaCtx = null) {
    const blob = `${st?.behaviorHints?.filename || ""} ${st?.title || ""} ${st?.description || ""}`.trim();
    if (!blob) return 0;
    if (WEB_SAMPLE_TRAILER_RE.test(blob)) return -2200;

    const mediaTitle = mediaCtx?.title || state.currentDetail?.name || state.currentPreview?.name || "";
    const origTitle = mediaCtx?.originalTitle || (state.currentPreview?.name && state.currentPreview.name !== mediaTitle ? state.currentPreview.name : "");
    const mediaType = (mediaCtx?.type || state.currentDetail?.type || state.currentPreview?.type || "").toLowerCase();
    const mediaYear = mediaCtx?.year ?? extractWebYearInt(state.currentDetail?.releaseInfo || state.currentPreview?.releaseInfo || "");
    const isMovie = mediaType === "movie";

    if (isMovie && WEB_SERIES_TAG_IN_MOVIE_RE.test(blob)) return -2000;

    let score = 0;
    if (isMovie && mediaYear && mediaYear >= 1920 && mediaYear <= 2035) {
      const years = new Set();
      const yRe = /(?:^|[\s._\-\(\[])((?:19[2-9]\d|20[0-3]\d))(?:$|[\s._\-\)\]])/g;
      let ym;
      while ((ym = yRe.exec(blob)) !== null) {
        const y = Number(ym[1]);
        if (y >= 1920 && y <= 2035) years.add(y);
      }
      if (years.size > 0) {
        let matchedYear = false;
        for (const y of years) if (Math.abs(y - mediaYear) <= 1) matchedYear = true;
        if (matchedYear) score += 80;
        else return -1800;
      }
    }

    if (isMovie && mediaTitle) {
      const wantedCombined = `${mediaTitle} ${origTitle}`;
      const wantedHasSequel = WEB_SEQUEL_MARKER_RE.test(wantedCombined) || /(?:^|\s)[2-9](?:\s|$)/.test(wantedCombined);
      if (!wantedHasSequel) {
        const stem = extractWebStreamTitleStem(st);
        if (stem && WEB_SEQUEL_MARKER_RE.test(stem)) return -1700;
      }
    }

    const wantedTokens = new Set([...extractWebTitleTokens(mediaTitle), ...extractWebTitleTokens(origTitle)]);
    if (wantedTokens.size > 0) {
      const stem = extractWebStreamTitleStem(st);
      const stemTokens = extractWebTitleTokens(stem);
      if (stemTokens.size > 0) {
        let overlap = 0;
        for (const t of stemTokens) if (wantedTokens.has(t)) overlap++;
        if (overlap > 0) {
          score += 150 + Math.min(100, overlap * 25);
        } else if (stemTokens.size >= 2) {
          if (origTitle || score < 80) return -1600;
        }
      }
    }
    return score;
  }

  function isSafeStreamUrl(rawUrl, allowHttpLiveTv = false) {
    if (!rawUrl || typeof rawUrl !== "string") return false;
    const u = rawUrl.trim();
    if (!u) return false;
    const low = u.toLowerCase();
    if (low.startsWith("magnet:") || low.startsWith("bittorrent:") || low.startsWith("udp:") || low.startsWith("dht:") || low.startsWith("file:") || low.startsWith("javascript:") || low.startsWith("data:")) {
      return false;
    }
    let parsed;
    try { parsed = new URL(u); } catch { return false; }
    const proto = (parsed.protocol || "").toLowerCase();
    if (allowHttpLiveTv) {
      if (proto !== "https:" && proto !== "http:") return false;
    } else {
      if (proto !== "https:") return false;
    }
    const host = (parsed.hostname || "").toLowerCase();
    if (!host || PRIVATE_HOST_RE.test(host)) return false;
    if (BLOCKED_DANGEROUS_EXT_RE.test(parsed.pathname || "")) return false;
    if (/btih:/i.test(u)) return false;
    return true;
  }

  function isSafeDirectStream(s, allowHttpLiveTv = false) {
    if (!s || typeof s !== "object") return false;
    // Rejet immédiat de tout flux BitTorrent / P2P (infoHash ou trackers)
    if (s.infoHash && String(s.infoHash).trim()) return false;
    if (Array.isArray(s.sources) && s.sources.some(src => /^(?:tracker:|dht:)/i.test(String(src || "")))) return false;
    if (!isSafeStreamUrl(s.url, allowHttpLiveTv)) return false;
    if (!allowHttpLiveTv) {
      const metaBlob = `${s.name || ""} ${s.title || ""} ${s.description || ""}`;
      if (P2P_LABEL_RE.test(metaBlob)) return false;
    }
    return true;
  }
  const STREAMING_CATALOGS_BASE = "https://7a82163c306e-stremio-netflix-catalog-addon.baby-beamup.club";
  let webHasQueuedNextEpisode = false;
  let isRollingRandom = false;
  let pendingUpdateVersion = null;
  let pendingWindowsExeUrl = "";
  let updateDismissedForSession = false;

  async function fetchWebOfficialLogo(item) {
    if (!item || !item.id) return null;
    if (item.logo && /^https?:\/\//i.test(String(item.logo))) return item.logo;
    const cacheKey = `${item.type || "movie"}:${item.id}`;
    if (webLogoCache.has(cacheKey)) return webLogoCache.get(cacheKey);

    const prof = activeProfile();
    const tmdbKey = (prof?.tmdbKey || "").trim();
    const isSeries = item.type === "series";
    const tmdbType = isSeries ? "tv" : "movie";
    const rawId = String(item.id || "");
    const rawLookup = String(item.streamLookupId || item.imdb_id || "");
    let imdbId = rawId.startsWith("tt") ? rawId.split(":")[0] : (rawLookup.startsWith("tt") ? rawLookup.split(":")[0] : null);
    let tmdbId = rawId.toLowerCase().startsWith("tmdb:") ? rawId.slice(5).split(":")[0] : null;
    let resolved = null;

    if (tmdbKey) {
      try {
        if (!tmdbId && imdbId) {
          const found = await fetchJson(`https://api.themoviedb.org/3/find/${encodeURIComponent(imdbId)}?api_key=${encodeURIComponent(tmdbKey)}&external_source=imdb_id`);
          const arr = isSeries ? (found?.tv_results || []) : (found?.movie_results || []);
          if (arr[0]?.id) tmdbId = String(arr[0].id);
        }
        if (tmdbId) {
          const imgs = await fetchJson(`https://api.themoviedb.org/3/${tmdbType}/${encodeURIComponent(tmdbId)}/images?api_key=${encodeURIComponent(tmdbKey)}&include_image_language=fr,en,null`);
          const logos = Array.isArray(imgs?.logos) ? imgs.logos : [];
          const pickBest = (lang) => logos
            .filter(l => (l.iso_639_1 || null) === lang && l.file_path && !String(l.file_path).toLowerCase().endsWith(".svg"))
            .sort((a, b) => (b.vote_average || 0) - (a.vote_average || 0) || (b.width || 0) - (a.width || 0))[0];
          const best = pickBest("fr") || pickBest("en") || pickBest(null) || logos.find(l => l.file_path && !String(l.file_path).toLowerCase().endsWith(".svg"));
          if (best?.file_path) resolved = `https://image.tmdb.org/t/p/w500${best.file_path}`;
        }
      } catch {}
    }

    if (!resolved && rawId.toLowerCase().startsWith("tmdb:")) {
      try {
        const pub = await fetchJson(`${PUBLIC_TMDB_FR_BASE}/meta/${isSeries ? "series" : "movie"}/${encodeURIComponent(rawId)}.json`);
        if (pub?.meta?.logo && /^https?:\/\//i.test(pub.meta.logo)) {
          resolved = pub.meta.logo;
        }
        if (!imdbId && pub?.meta?.imdb_id && String(pub.meta.imdb_id).startsWith("tt")) {
          imdbId = String(pub.meta.imdb_id);
        }
      } catch {}
    }

    if (!resolved && imdbId) {
      resolved = `https://images.metahub.space/logo/medium/${imdbId}/img`;
    }

    webLogoCache.set(cacheKey, resolved);
    if (resolved) item.logo = resolved;
    return resolved;
  }

  function buildOfficialTitleHtml(item, fallbackTag, fallbackClass, logoClass) {
    const safeName = escapeHtml(item?.name || "");
    const logoUrl = item?.logo && /^https?:\/\//i.test(String(item.logo)) ? item.logo : "";
    if (!logoUrl) {
      return `<${fallbackTag} class="${fallbackClass}">${safeName}</${fallbackTag}>`;
    }
    return `<div class="official-title-slot"><img class="official-title-logo ${logoClass}" src="${escapeHtml(logoUrl)}" alt="${safeName}" loading="eager" decoding="async" /><${fallbackTag} class="${fallbackClass} hidden">${safeName}</${fallbackTag}></div>`;
  }

  function bindOfficialLogoFallbacks(rootEl) {
    if (!rootEl) return;
    rootEl.querySelectorAll("img.official-title-logo").forEach((img) => {
      img.addEventListener("error", () => {
        img.classList.add("hidden");
        const fallback = img.nextElementSibling;
        if (fallback) fallback.classList.remove("hidden");
      }, { once: true });
    });
  }

  function isRemoteVersionNewer(remoteVer, localVer) {
    const r = String(remoteVer || "").split(".").map(n => parseInt(n, 10) || 0);
    const l = String(localVer || "").split(".").map(n => parseInt(n, 10) || 0);
    for (let i = 0; i < Math.max(r.length, l.length); i++) {
      const rv = r[i] || 0;
      const lv = l[i] || 0;
      if (rv !== lv) return rv > lv;
    }
    return false;
  }
  const NUVIO_URL = "https://api.nuvio.tv";
  const NUVIO_APIKEY = "sb_publishable_1Clq8rlTVACkdcZuqr6_AD__xUUC_EN";
  const NUVIO_SESSION_KEY = "pinceflix_nuvio_session_web_v1";
  let activeHlsInstance = null;
  let activeHlsAbort = null;
  let sameOriginGateway = "";
  let activeVttBlobUrl = null;
  let inNativeAppleFullscreen = false;
  let embeddedSubRefreshTimers = [];
  let isSwitchingStream = false;
  let heroAutoTimer = null;
  let toastHideTimer = null;
  let voAnnounceIdx = 0;
  let subTickerTimer = null;
  let subLoadGen = 0;
  let lastSpokenCueKey = "";
  let lastSpokenVoAt = 0;
  let lastSpokenVoText = "";
  let estimatedVoEndAt = 0;
  let pendingVoLine = "";
  let pendingVoTimer = null;
  let resumeSpeakGateUntil = 0;
  let waitingSpinnerTimer = null;

  const ICON_PLAY_SVG = '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><polygon points="6 4 20 12 6 20 6 4"/></svg>';
  const ICON_PAUSE_SVG = '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><rect x="6" y="4" width="4" height="16" rx="1"/><rect x="14" y="4" width="4" height="16" rx="1"/></svg>';
  const ICON_PLUS_SVG = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/></svg>';
  const ICON_CHECK_SVG = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polyline points="20 6 9 17 4 12"/></svg>';
  const ICON_SOURCES_SVG = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><line x1="4" y1="6" x2="20" y2="6"/><line x1="4" y1="12" x2="20" y2="12"/><line x1="4" y1="18" x2="20" y2="18"/><circle cx="9" cy="6" r="2" fill="currentColor"/><circle cx="15" cy="12" r="2" fill="currentColor"/><circle cx="10" cy="18" r="2" fill="currentColor"/></svg>';
  const ICON_SUBS_SVG = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="2" y="4" width="20" height="16" rx="3"/><line x1="6" y1="12" x2="12" y2="12"/><line x1="6" y1="16" x2="18" y2="16"/><line x1="15" y1="12" x2="18" y2="12"/></svg>';

  const PROFILE_SETTINGS_MAP_KEY = "pinceflix_profile_settings_map_v1";
  const PROFILE_TITLE_LANGS_MAP_KEY = "pinceflix_profile_title_langs_v1";
  const PROFILE_TITLE_ADS_MAP_KEY = "pinceflix_profile_title_ads_v1";
  const PROFILE_SETTINGS_MIG_KEY = "pinceflix_settings_per_profile_migrated_v357";

  function makeDefaultProfileSettings() {
    return {
      appTheme: "pirateflix",
      playIntro: true,
      introSound: "custom",
      autoPlayFirst: true,
      autoPlayNextEpisode: false,
      autoPlayShortEpisodes: true,
      langMode: "vf",
      defaultPlayer: "auto",
      remuxUrl: "",
      autoRead: false,
      cinechatAutoVoice: true,
      mode: "neural",
      ttsVoice: "fr-FR-HenriNeural",
      ttsVolume: 0.65,
      voMigratedV31: true,
      voMigratedV337: true,
      rate: 1.0,
      subSize: "normal",
      subBgOpacity: 0,
      subTextOpacity: 1.0,
      adaptToScreen: true,
      hideIncompatibleQuality: true,
      maxQualityPref: "auto",
      holdSpeedRate: 2.0,
      seekPreviewEnabled: true,
      screensaverDelaySeconds: 300,
      posterCardSize: "standard"
    };
  }

  // ==================== CAPACITÉS ÉCRAN (4K / 1080p / HDR / DOLBY VISION) & DERNIÈRE SOURCE UTILISÉE ====================
  let _cachedWebScreenCaps = null;
  function detectWebScreenCapabilities() {
    if (_cachedWebScreenCaps) return _cachedWebScreenCaps;
    try {
      const dpr = Math.max(1, Number(window.devicePixelRatio) || 1);
      const physW = Math.round((window.screen?.width || 1920) * dpr);
      const physH = Math.round((window.screen?.height || 1080) * dpr);
      const maxDim = Math.max(physW, physH);
      const minDim = Math.min(physW, physH);
      let maxHeight = 1080;
      if (maxDim >= 3200 || minDim >= 1800) maxHeight = 2160;
      else if (maxDim < 1400 && minDim < 800) maxHeight = 720;
      const supportsHdr = Boolean(window.matchMedia && (
        window.matchMedia("(dynamic-range: high)").matches ||
        window.matchMedia("(video-dynamic-range: high)").matches
      ));
      const ua = navigator.userAgent || "";
      const isSafari = /Safari/i.test(ua) && !/Chrome|Chromium|Edg|OPR|Android/i.test(ua);
      const supportsDolbyVision = Boolean(supportsHdr && (isSafari || /Edg/i.test(ua)));
      const resLbl = maxHeight >= 2160 ? "4K / 2160p" : (maxHeight >= 1080 ? "1080p Full HD" : "720p HD");
      const dynLbl = supportsDolbyVision ? "Dolby Vision / HDR" : (supportsHdr ? "HDR" : "SDR");
      _cachedWebScreenCaps = {
        physW, physH, maxHeight, supportsHdr, supportsDolbyVision,
        label: `${resLbl} • ${dynLbl} (${physW}×${physH})`
      };
    } catch {
      _cachedWebScreenCaps = { physW: 1920, physH: 1080, maxHeight: 1080, supportsHdr: false, supportsDolbyVision: false, label: "1080p Full HD • SDR" };
    }
    return _cachedWebScreenCaps;
  }

  function effectiveMaxQualityHeightWeb() {
    const pref = String(state.settings.maxQualityPref || "auto");
    if (pref === "2160") return 2160;
    if (pref === "1080") return 1080;
    if (pref === "720") return 720;
    return detectWebScreenCapabilities().maxHeight;
  }

  function analyzeStreamQualityWeb(st) {
    const blob = `${st?.name || ""} ${st?.title || ""} ${st?.description || ""} ${st?.behaviorHints?.filename || ""}`;
    let height = 1080;
    if (/\b(2160p|4k|uhd)\b/i.test(blob)) height = 2160;
    else if (/\b(1080p|fhd)\b/i.test(blob)) height = 1080;
    else if (/\b(720p)\b/i.test(blob)) height = 720;
    else if (/\b(480p|576p|sd|dvdrip)\b/i.test(blob)) height = 480;
    const isDv = /\b(dv|dovi|dolby[\s._-]*vision)\b/i.test(blob);
    const isHdr = isDv || /\b(hdr10\+|hdr10|hdr|hlg)\b/i.test(blob);
    const caps = detectWebScreenCapabilities();
    const maxH = effectiveMaxQualityHeightWeb();
    const adapt = state.settings.adaptToScreen !== false;
    let incompatibleReason = null;
    if (adapt) {
      if (height > maxH) incompatibleReason = `${height}p`;
      else if (isDv && !caps.supportsDolbyVision) incompatibleReason = "Dolby Vision";
      else if (isHdr && !caps.supportsHdr) incompatibleReason = "HDR";
    }
    return { height, isHdr, isDv, incompatibleReason };
  }

  function lastUsedStreamsStorageKey() {
    return `pinceflix_last_streams_v1_${state.activeId || "default"}`;
  }
  function streamSignatureWeb(st) {
    if (!st) return "";
    const rawName = String(st.name || "").trim();
    const firstLine = String(st.description || st.title || "").split(/\r?\n/)[0].trim().slice(0, 90);
    return `${rawName}|${firstLine}`.toLowerCase();
  }
  function canonicalTitleKeyForLastStream(item) {
    if (!item) return "";
    const cid = canonicalBaseMediaId(state.currentDetail?.streamLookupId || item.streamLookupId || item.imdb_id || item.id);
    return `${item.type || "movie"}:${cid || item.id}`;
  }
  function saveLastUsedStreamForItem(item, st) {
    if (!item || !st || !st.url) return;
    const k = canonicalTitleKeyForLastStream(item);
    if (!k) return;
    const map = loadJSON(lastUsedStreamsStorageKey(), {});
    map[k] = { sig: streamSignatureWeb(st), url: st.url, ts: Date.now() };
    const keys = Object.keys(map);
    if (keys.length > 80) {
      keys.sort((a, b) => (map[b].ts || 0) - (map[a].ts || 0)).slice(80).forEach(old => delete map[old]);
    }
    try { localStorage.setItem(lastUsedStreamsStorageKey(), JSON.stringify(map)); } catch {}
  }
  function getLastUsedStreamForItem(item) {
    if (!item) return null;
    const k = canonicalTitleKeyForLastStream(item);
    if (!k) return null;
    const map = loadJSON(lastUsedStreamsStorageKey(), {});
    return map[k] || null;
  }
  function isStreamLastUsedWeb(item, st) {
    const saved = getLastUsedStreamForItem(item);
    if (!saved || !st) return false;
    return (saved.url && st.url && saved.url === st.url) || (saved.sig && saved.sig === streamSignatureWeb(st));
  }

  const state = {
    profiles: loadJSON(STORAGE.profiles, []),
    activeId: localStorage.getItem(STORAGE.activeId) || null,
    favs: loadJSON(STORAGE.favs, []),
    history: loadJSON(STORAGE.history, []),
    settings: makeDefaultProfileSettings(),
    manageMode: false,
    editingProfileId: null,
    selectedColor: AVATAR_COLORS[0].bg,
    manifest: null,
    currentDetail: null,
    currentEpisodes: [],
    currentEpisodeId: null,
    currentEpisodeTitle: null,
    currentPreview: null,
    currentSubtitles: [],
    selectedSubUrl: null,
    subOffset: 0,
    cues: [],
    activeLangMode: "vf",
    activeAdMode: false,
    isSearchingAd: false,
    titleLangPrefs: {},
    titleAdPrefs: {},
    lastSpokenIdx: -1,
    voiceStActive: false,
    currentStreamUrl: "",
    activeStreams: [],
    activeStreamIdx: 0,
    activeMediaTitle: "",
    activeAudioTracks: [],
    embeddedSubs: [],
    embeddedSubsAbsolute: false,
    selectedSubIsEmbedded: false,
    selectedSubLabel: "",
    userSubPref: "auto",
    multiAudioMuxed: false,
    muxedAudioIndices: [],
    selectedAudioIdx: null,
    hlsStartOffset: 0,
    hlsTotalDuration: 0,
    pendingResumeSeconds: 0,
    lastProgressSaveTs: 0,
    allCatalogItems: [],
    recommendedMovies: [],
    recommendedSeries: [],
    heroSlides: [],
    heroIndex: 0,
    randomFilter: "movie",
    recentRandomKeys: [],
    tvChannels: [],
    tvCategories: [],
    tvSportDisciplines: [],
    tvSelectedCategory: "__all__",
    tvSelectedSportDiscipline: "🏆 Tous les sports",
    tvEpgMap: {},
    tvEpgLogos: {},
    tvEpgLoadedFull: false,
    tvEpgFetchedAt: 0,
    isLiveTvPlayback: false,
    activeTvChannel: null,
    tvEpgFilterCat: "__all__",
    tvSearchQuery: ""
  };

  function profileTvKeys(prof) {
    const keys = [];
    if (!prof) return keys;
    if (prof.id) keys.push(String(prof.id));
    if (prof.nuvioProfileIndex != null) keys.push(`nuvio:${prof.nuvioProfileIndex}`);
    return keys;
  }

  function isProfileTvMode(prof = activeProfile()) {
    if (!prof) return false;
    const map = loadJSON(STORAGE.tvModes, {});
    for (const k of profileTvKeys(prof)) {
      if (typeof map[k] === "boolean") return map[k];
    }
    return Boolean(prof.isTvMode);
  }

  const TV_MODE_TS_KEY = "pinceflix_tv_mode_ts_v1";
  const KIDS_MODE_TS_KEY = "pinceflix_kids_mode_ts_v1";
  const LAST_NUVIO_EMAIL_KEY = "pinceflix_last_nuvio_email_v1";

  function getProfileTvModeUpdatedAt(prof) {
    const map = loadJSON(TV_MODE_TS_KEY, {});
    let best = 0;
    for (const k of profileTvKeys(prof)) {
      const v = Number(map[k]) || 0;
      if (v > best) best = v;
    }
    return best;
  }
  function setProfileTvModeUpdatedAt(prof, ts) {
    if (!prof) return;
    const map = loadJSON(TV_MODE_TS_KEY, {});
    for (const k of profileTvKeys(prof)) map[k] = Number(ts) || Date.now();
    localStorage.setItem(TV_MODE_TS_KEY, JSON.stringify(map));
  }
  function getProfileKidsModeUpdatedAt(prof) {
    const map = loadJSON(KIDS_MODE_TS_KEY, {});
    let best = 0;
    for (const k of profileTvKeys(prof)) {
      const v = Number(map[k]) || 0;
      if (v > best) best = v;
    }
    return best;
  }
  function setProfileKidsModeUpdatedAt(prof, ts) {
    if (!prof) return;
    const map = loadJSON(KIDS_MODE_TS_KEY, {});
    for (const k of profileTvKeys(prof)) map[k] = Number(ts) || Date.now();
    localStorage.setItem(KIDS_MODE_TS_KEY, JSON.stringify(map));
  }

  function setProfileTvMode(prof, enabled, pushCloud = true) {
    if (!prof) return;
    const val = Boolean(enabled);
    prof.isTvMode = val;
    const map = loadJSON(STORAGE.tvModes, {});
    for (const k of profileTvKeys(prof)) map[k] = val;
    localStorage.setItem(STORAGE.tvModes, JSON.stringify(map));
    if (pushCloud) setProfileTvModeUpdatedAt(prof, Date.now());
    saveState(false);
    if (pushCloud) schedulePushWebProfileConfig(prof, true);
  }

  function isProfileKidsMode(prof = activeProfile()) {
    if (!prof) return false;
    const map = loadJSON(STORAGE.kidsModes, {});
    for (const k of profileTvKeys(prof)) {
      if (typeof map[k] === "boolean") return map[k];
    }
    return Boolean(prof.isKidsMode);
  }

  function setProfileKidsMode(prof, enabled, pushCloud = true) {
    if (!prof) return;
    const val = Boolean(enabled);
    prof.isKidsMode = val;
    const map = loadJSON(STORAGE.kidsModes, {});
    for (const k of profileTvKeys(prof)) map[k] = val;
    localStorage.setItem(STORAGE.kidsModes, JSON.stringify(map));
    if (pushCloud) setProfileKidsModeUpdatedAt(prof, Date.now());
    if (val) {
      prof.isTvMode = false;
      const tvM = loadJSON(STORAGE.tvModes, {});
      for (const k of profileTvKeys(prof)) tvM[k] = false;
      localStorage.setItem(STORAGE.tvModes, JSON.stringify(tvM));
      if (pushCloud) setProfileTvModeUpdatedAt(prof, Date.now());
    }
    webCalendarEntries = [];
    webCalendarLoadedAt = 0;
    saveState(false);
    if (pushCloud) schedulePushWebProfileConfig(prof, true);
  }

  const WEB_KIDS_BLOCKED_GENRES = [
    "horreur", "horror", "thriller", "crime", "policier", "guerre", "war",
    "erotic", "érotique", "adult", "adulte", "slasher", "gore", "18+"
  ];
  const WEB_KIDS_BLOCKED_TITLES = [
    "simpson", "rick and morty", "rick & morty", "rick et morty", "south park",
    "family guy", "les griffin", "american dad", "futurama", "bojack", "hazbin",
    "helluva", "invincible", "archer", "big mouth", "f is for family", "disenchantment",
    "désenchantée", "castlevania", "chainsaw man", "attack on titan", "l'attaque des titans",
    "berserk", "tokyo ghoul", "death note", "squid game", "euphoria", "the boys",
    "deadpool", "joker", "saw ", "terrifier", "conjuring", "scream", "hannibal",
    "dexter", "narcos", "breaking bad", "game of thrones", "house of the dragon",
    "the walking dead", "the last of us", "cyberpunk", "arcane", "blue eye samurai",
    "smiling friends", "solar opposites", "bob's burgers", "robot chicken", "sausage party"
  ];
  const WEB_ADULT_CARTOON_TITLES = [
    "simpson", "rick and morty", "rick & morty", "rick et morty", "south park",
    "family guy", "les griffin", "american dad", "futurama", "bojack", "hazbin",
    "helluva", "invincible", "archer", "big mouth", "f is for family", "disenchantment",
    "désenchantée", "castlevania", "arcane", "blue eye samurai", "smiling friends",
    "solar opposites", "bob's burgers", "robot chicken", "sausage party", "love, death",
    "vox machina", "creature commandos", "harley quinn", "beavis", "king of the hill",
    "les rois du texas", "final space", "inside job", "primal", "sausage", "velma"
  ];
  const WEB_JAPANESE_ANIME_HINTS = [
    "dragon ball", "one piece", "naruto", "bleach", "jujutsu", "demon slayer", "kimetsu",
    "attack on titan", "shingeki", "my hero academia", "solo leveling", "hunter x hunter",
    "fullmetal", "death note", "chainsaw man", "spy x family", "frieren", "dandadan",
    "blue lock", "kaiju", "oshi no ko", "tokyo ghoul", "steins;gate", "code geass",
    "haikyu", "ippo", "jojo", "gintama", "evangelion", "cowboy bebop", "ghibli",
    "chihiro", "totoro", "mononoke", "your name", "suzume", "akira", "pokemon", "pokémon",
    "doraemon", "detective conan", "détective conan", "sailor moon", "saint seiya",
    "chevaliers du zodiaque", "sword art", "tokyo revengers", "dr. stone", "black clover",
    "fairy tail", "boruto", "vinland saga", "mob psycho", "one punch man", "overlord",
    "re:zero", "mushoku", "apothecary", "kusuriya", "sakamoto", "mashle", "wind breaker"
  ];

  function webTmdbGenreNameFr(id) {
    const map = {
      28: "Action", 12: "Aventure", 16: "Animation", 35: "Comédie", 80: "Crime",
      99: "Documentaire", 18: "Drame", 10751: "Familial", 14: "Fantastique",
      36: "Histoire", 27: "Horreur", 10402: "Musique", 9648: "Mystère", 10749: "Romance",
      878: "Science-Fiction", 10770: "Téléfilm", 53: "Thriller", 10752: "Guerre",
      37: "Western", 10759: "Action & Aventure", 10762: "Enfants",
      10765: "Science-Fiction & Fantastique", 10768: "Guerre & Politique"
    };
    return map[id] || null;
  }

  function isAllowedInWebKidsMode(item) {
    if (!item) return false;
    const lowName = String(item.name || item.title || "").toLowerCase();
    if (WEB_KIDS_BLOCKED_TITLES.some(t => lowName.includes(t))) return false;
    const gs = (item.genres || []).map(g => String(g || "").toLowerCase());
    if (gs.some(g => WEB_KIDS_BLOCKED_GENRES.some(b => g.includes(b)))) return false;
    return true;
  }

  function isLikelyWebJapaneseAnime(item) {
    if (!item) return false;
    const lowId = String(item.id || "").toLowerCase();
    if (lowId.startsWith("kitsu:") || lowId.startsWith("mal:")) return true;
    const name = String(item.name || item.title || "");
    const low = name.toLowerCase();
    if (WEB_JAPANESE_ANIME_HINTS.some(h => low.includes(h))) return true;
    return /[\u3040-\u30ff\u4e00-\u9fff]/.test(name);
  }

  function isLikelyWebAdultCartoon(item) {
    if (!item) return false;
    const low = String(item.name || item.title || "").toLowerCase();
    return WEB_ADULT_CARTOON_TITLES.some(t => low.includes(t));
  }

  function loadTvFavsForProfile(prof = activeProfile()) {
    if (!prof) return [];
    const all = loadJSON(STORAGE.tvFavs, {});
    for (const k of profileTvKeys(prof)) {
      if (Array.isArray(all[k])) return all[k];
    }
    return [];
  }

  function saveTvFavsForProfile(list, prof = activeProfile()) {
    if (!prof) return;
    const all = loadJSON(STORAGE.tvFavs, {});
    for (const k of profileTvKeys(prof)) all[k] = list;
    localStorage.setItem(STORAGE.tvFavs, JSON.stringify(all));
  }

  function isTvChannelFav(ch, prof = activeProfile()) {
    const key = `${ch.type}:${ch.id}`;
    return loadTvFavsForProfile(prof).some(f => `${f.type}:${f.id}` === key);
  }

  function toggleTvFavorite(ch) {
    const p = activeProfile();
    if (!p || !ch) return false;
    const list = loadTvFavsForProfile(p);
    const key = `${ch.type}:${ch.id}`;
    const idx = list.findIndex(f => `${f.type}:${f.id}` === key);
    let added = false;
    if (idx >= 0) {
      list.splice(idx, 1);
    } else {
      list.unshift(ch);
      added = true;
    }
    saveTvFavsForProfile(list, p);
    schedulePushWebProfileConfig(p, false);
    if (isProfileTvMode(p)) {
      renderTvGrid();
      renderMyList();
    }
    return added;
  }

  function loadLastTvChannel(prof = activeProfile()) {
    if (!prof) return null;
    const all = loadJSON(STORAGE.tvLast, {});
    for (const k of profileTvKeys(prof)) {
      if (all[k]) return all[k];
    }
    return null;
  }

  function saveLastTvChannel(ch, prof = activeProfile()) {
    if (!prof || !ch) return;
    const all = loadJSON(STORAGE.tvLast, {});
    for (const k of profileTvKeys(prof)) all[k] = ch;
    localStorage.setItem(STORAGE.tvLast, JSON.stringify(all));
  }

  function isTvCatalogDescriptor(cat) {
    const t = String(cat?.type || "").toLowerCase();
    const n = String(cat?.name || cat?.id || "").toLowerCase();
    if (["tv", "channel", "channels", "live", "iptv", "radio", "events", "sports"].includes(t)) return true;
    if (t === "movie" || t === "series" || t === "anime") {
      return /\b(tv|tnt|cha[îi]ne|live|direct|iptv|canal\+|bein|rmc|tf1|france\s*tv)\b/i.test(n);
    }
    return true;
  }

  function getProfileAllManifestUrls(prof = activeProfile()) {
    if (!prof) return [];
    const out = [];
    const add = (u) => {
      const clean = String(u || "").trim();
      if (clean && !out.includes(clean)) out.push(clean);
    };
    add(prof.manifestUrl);
    if (Array.isArray(prof.extraManifestUrls)) {
      prof.extraManifestUrls.forEach(add);
    }
    return out;
  }

  function loadJSON(key, fallback) {
    try {
      const raw = localStorage.getItem(key);
      return raw ? JSON.parse(raw) : fallback;
    } catch { return fallback; }
  }

  function migrateWebSettingsPerProfileOnce() {
    if (localStorage.getItem(PROFILE_SETTINGS_MIG_KEY) === "1") return;
    const p = state.profiles.find(x => x.id === state.activeId) || state.profiles[0] || null;
    if (p) {
      const keys = profileTvKeys(p);
      const sMap = loadJSON(PROFILE_SETTINGS_MAP_KEY, {});
      const hasScoped = keys.some(k => sMap[k] && typeof sMap[k] === "object");
      if (!hasScoped) {
        const legacyS = loadJSON(STORAGE.settings, null);
        if (legacyS && typeof legacyS === "object") {
          const merged = Object.assign(makeDefaultProfileSettings(), legacyS);
          const rawV = localStorage.getItem(profileVoiceKey(p.id));
          if (rawV === "0" || rawV === "false") merged.autoRead = false;
          else if (rawV === "1" || rawV === "true") merged.autoRead = true;
          keys.forEach(k => { sMap[k] = merged; });
          localStorage.setItem(PROFILE_SETTINGS_MAP_KEY, JSON.stringify(sMap));
        }
        const legacyTL = loadJSON(STORAGE.titleLangs, null);
        if (legacyTL && typeof legacyTL === "object" && Object.keys(legacyTL).length) {
          const tlMap = loadJSON(PROFILE_TITLE_LANGS_MAP_KEY, {});
          keys.forEach(k => { tlMap[k] = legacyTL; });
          localStorage.setItem(PROFILE_TITLE_LANGS_MAP_KEY, JSON.stringify(tlMap));
        }
        const legacyAD = loadJSON(STORAGE.titleAds, null);
        if (legacyAD && typeof legacyAD === "object" && Object.keys(legacyAD).length) {
          const adMap = loadJSON(PROFILE_TITLE_ADS_MAP_KEY, {});
          keys.forEach(k => { adMap[k] = legacyAD; });
          localStorage.setItem(PROFILE_TITLE_ADS_MAP_KEY, JSON.stringify(adMap));
        }
      }
    }
    localStorage.setItem(PROFILE_SETTINGS_MIG_KEY, "1");
  }

  function loadScopedSettingsForProfile(prof) {
    const p = prof || (state.profiles.find(x => x.id === state.activeId) || state.profiles[0] || null);
    const keys = p ? profileTvKeys(p) : ["default"];
    const sMap = loadJSON(PROFILE_SETTINGS_MAP_KEY, {});
    let foundS = null;
    for (const k of keys) {
      if (sMap[k] && typeof sMap[k] === "object") { foundS = sMap[k]; break; }
    }
    if (foundS) {
      state.settings = Object.assign(makeDefaultProfileSettings(), foundS);
    } else {
      const fresh = makeDefaultProfileSettings();
      if (p) {
        const rawV = localStorage.getItem(profileVoiceKey(p.id));
        if (rawV === "1" || rawV === "true") fresh.autoRead = true;
        else if (rawV === "0" || rawV === "false") fresh.autoRead = false;
      }
      state.settings = fresh;
    }
    state.voiceStActive = Boolean(state.settings.autoRead);

    const tlMap = loadJSON(PROFILE_TITLE_LANGS_MAP_KEY, {});
    let foundTL = null;
    for (const k of keys) {
      if (tlMap[k] && typeof tlMap[k] === "object") { foundTL = tlMap[k]; break; }
    }
    state.titleLangPrefs = foundTL ? Object.assign({}, foundTL) : {};

    const adMap = loadJSON(PROFILE_TITLE_ADS_MAP_KEY, {});
    let foundAD = null;
    for (const k of keys) {
      if (adMap[k] && typeof adMap[k] === "object") { foundAD = adMap[k]; break; }
    }
    state.titleAdPrefs = foundAD ? Object.assign({}, foundAD) : {};
  }

  let suppressWebProfileCloudPush = false;
  let lastWebSavedSettingsSig = "";
  const PROFILE_HISTORY_MAP_KEY = "pinceflix_profile_history_map_v1";

  function loadScopedHistoryForProfile(prof) {
    if (!prof) return null;
    const map = loadJSON(PROFILE_HISTORY_MAP_KEY, {});
    for (const k of profileTvKeys(prof)) {
      if (Array.isArray(map[k])) return map[k];
    }
    return null;
  }

  function saveState(triggerCloudPush = true) {
    localStorage.setItem(STORAGE.profiles, JSON.stringify(state.profiles));
    if (state.activeId) localStorage.setItem(STORAGE.activeId, state.activeId);
    localStorage.setItem(STORAGE.favs, JSON.stringify(state.favs));
    localStorage.setItem(STORAGE.history, JSON.stringify(state.history));
    const p = state.profiles.find(x => x.id === state.activeId) || state.profiles[0] || null;
    const keys = p ? profileTvKeys(p) : ["default"];
    const hMap = loadJSON(PROFILE_HISTORY_MAP_KEY, {});
    keys.forEach(k => { hMap[k] = (state.history || []).slice(0, 25); });
    try { localStorage.setItem(PROFILE_HISTORY_MAP_KEY, JSON.stringify(hMap)); } catch {}
    const sMap = loadJSON(PROFILE_SETTINGS_MAP_KEY, {});
    keys.forEach(k => { sMap[k] = Object.assign({}, state.settings); });
    localStorage.setItem(PROFILE_SETTINGS_MAP_KEY, JSON.stringify(sMap));
    const tlMap = loadJSON(PROFILE_TITLE_LANGS_MAP_KEY, {});
    keys.forEach(k => { tlMap[k] = Object.assign({}, state.titleLangPrefs || {}); });
    localStorage.setItem(PROFILE_TITLE_LANGS_MAP_KEY, JSON.stringify(tlMap));
    const adMap = loadJSON(PROFILE_TITLE_ADS_MAP_KEY, {});
    keys.forEach(k => { adMap[k] = Object.assign({}, state.titleAdPrefs || {}); });
    localStorage.setItem(PROFILE_TITLE_ADS_MAP_KEY, JSON.stringify(adMap));
    if (triggerCloudPush && !suppressWebProfileCloudPush && p) {
      const sig = JSON.stringify([p.id, state.settings, state.titleLangPrefs, state.titleAdPrefs, p.tmdbKey || "", p.avatarImage || ""]);
      if (sig !== lastWebSavedSettingsSig) {
        lastWebSavedSettingsSig = sig;
        if (typeof schedulePushWebProfileConfig === "function") {
          schedulePushWebProfileConfig(p, false);
        }
      }
    }
  }

  migrateWebSettingsPerProfileOnce();
  loadScopedSettingsForProfile(state.profiles.find(x => x.id === state.activeId) || state.profiles[0] || null);

  function getTitlePrefKeys(item) {
    const keys = [];
    const add = (k) => { if (k && !keys.includes(k)) keys.push(k); };
    const altId = state.currentDetail?.streamLookupId || item?.streamLookupId || item?.imdb_id || "";
    const cAlt = canonicalBaseMediaId(altId);
    const cId = canonicalBaseMediaId(item?.id);
    const cDet = canonicalBaseMediaId(state.currentDetail?.id);
    if (cAlt && cAlt.startsWith("tt")) add(cAlt);
    if (cId) add(cId);
    if (cDet) add(cDet);
    if (cAlt) add(cAlt);
    const titleKey = cleanTitleForDedup(item?.name || state.currentDetail?.name);
    if (titleKey) add(`title:${mediaFamily(item?.type || state.currentDetail?.type)}:${titleKey}`);
    return keys;
  }

  function getSavedTitleLangPref(item) {
    const map = state.titleLangPrefs || {};
    for (const k of getTitlePrefKeys(item)) {
      if (map[k] === "vf" || map[k] === "vostfr") return map[k];
    }
    return null;
  }

  function saveTitleLangPref(item, mode) {
    if (mode !== "vf" && mode !== "vostfr") return;
    if (!state.titleLangPrefs) state.titleLangPrefs = {};
    for (const k of getTitlePrefKeys(item)) {
      state.titleLangPrefs[k] = mode;
    }
    saveState();
  }

  function getSavedTitleAdPref(item) {
    const map = state.titleAdPrefs || {};
    for (const k of getTitlePrefKeys(item)) {
      if (typeof map[k] === "boolean") return map[k];
    }
    return false;
  }

  function saveTitleAdPref(item, enabled) {
    if (!state.titleAdPrefs) state.titleAdPrefs = {};
    for (const k of getTitlePrefKeys(item)) {
      state.titleAdPrefs[k] = Boolean(enabled);
    }
    saveState();
  }

  // Migration v3.37.0 : bascule sur la Voix Française HD intégrée Web Audio API (ne coupe jamais le son,
  // ne s'estompe jamais après 2 minutes contrairement à aria-live Safari, et marche même VoiceOver désactivé sur iPad !)
  if (!state.settings.voMigratedV337) {
    state.settings.mode = "neural";
    if (!state.settings.ttsVoice) state.settings.ttsVoice = "fr-FR-HenriNeural";
    state.settings.voMigratedV337 = true;
    saveState();
  }

  function baseUrl(manifestUrl) {
    const t = (manifestUrl || "").trim();
    if (t.endsWith("/manifest.json")) return t.slice(0, -"/manifest.json".length);
    return t.replace(/\/+$/, "");
  }

  function activeProfile() {
    return state.profiles.find(p => p.id === state.activeId) || state.profiles[0] || null;
  }

  function translateGenres(genres) {
    return (genres || []).map(g => GENRE_FR[g] || g);
  }

  function normalizeTitleKey(raw) {
    return String(raw || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[^a-z0-9]/g, "");
  }
  function parseWebSE(epId) {
    const parts = String(epId || "").split(":");
    if (parts.length >= 3) {
      const s = parseInt(parts[parts.length - 2], 10);
      const e = parseInt(parts[parts.length - 1], 10);
      if (Number.isFinite(s) && Number.isFinite(e)) return `${s}:${e}`;
    }
    return null;
  }

  function looksLikeRawMediaId(raw) {
    const s = String(raw || "").trim().toLowerCase();
    if (!s) return true;
    if (/^tt\d+$/.test(s)) return true;
    if (/^(tmdb|kitsu|mal|anilist|imdb):/.test(s)) return true;
    if (/^\d+$/.test(s)) return true;
    return false;
  }

  function canonicalBaseMediaId(rawId) {
    const parts = String(rawId || "").trim().split(":");
    if (parts.length >= 3 && /^\d+$/.test(parts[parts.length - 1]) && /^\d+$/.test(parts[parts.length - 2])) {
      return parts.slice(0, -2).join(":").toLowerCase();
    }
    return String(rawId || "").trim().toLowerCase();
  }

  function mediaFamily(type) {
    return String(type || "").toLowerCase() === "movie" ? "movie" : "series";
  }

  function effectiveMediaFamily(entry) {
    if (entry?.episodeId || entry?.episodeTitle) return "series";
    return mediaFamily(entry?.item?.type);
  }

  function normalizePosterKey(raw) {
    return String(raw || "").split("?")[0].trim().toLowerCase();
  }

  function cleanTitleForDedup(raw) {
    if (looksLikeRawMediaId(raw)) return "";
    return normalizeTitleKey(String(raw || "").replace(/\s*[\(\[]\d{4}[\)\]]/g, ""));
  }

  function deduplicateWebHistory(list) {
    const sorted = [...(Array.isArray(list) ? list : [])].sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
    const result = [];
    for (const entry of sorted) {
      if (!entry || !entry.item) continue;
      const fam = effectiveMediaFamily(entry);
      const baseId = canonicalBaseMediaId(entry.item.id);
      const normTitle = cleanTitleForDedup(entry.item.name);
      const posterKey = normalizePosterKey(entry.item.poster);

      const idx = result.findIndex(ex => {
        if (baseId && canonicalBaseMediaId(ex.item.id) === baseId) return true;
        const exPoster = normalizePosterKey(ex.item.poster);
        if (posterKey && exPoster && posterKey === exPoster) return true;
        const exTitle = cleanTitleForDedup(ex.item.name);
        return Boolean(effectiveMediaFamily(ex) === fam && normTitle && exTitle && exTitle === normTitle);
      });

      if (idx >= 0) {
        const win = result[idx];
        const w = win.item;
        const o = entry.item;
        const bestId = String(w.id || "").startsWith("tt") ? w.id : (String(o.id || "").startsWith("tt") ? o.id : w.id);
        const bestName = (!looksLikeRawMediaId(w.name) && w.name) ? w.name : (!looksLikeRawMediaId(o.name) ? o.name : w.name);
        const metahubFallback = String(bestId || "").startsWith("tt") ? `https://images.metahub.space/poster/medium/${bestId}/img` : null;
        win.item = Object.assign({}, o, w, {
          id: bestId,
          name: bestName,
          poster: w.poster || o.poster || metahubFallback,
          background: w.background || o.background || null
        });
        win.key = `${win.item.type}:${win.item.id}`;
        if (!win.episodeId && entry.episodeId) win.episodeId = entry.episodeId;
        if (!win.episodeTitle && entry.episodeTitle) win.episodeTitle = entry.episodeTitle;
      } else {
        const cloned = Object.assign({}, entry, { item: Object.assign({}, entry.item) });
        if (!cloned.item.poster && String(cloned.item.id || "").startsWith("tt")) {
          cloned.item.poster = `https://images.metahub.space/poster/medium/${cloned.item.id}/img`;
        }
        result.push(cloned);
      }
    }
    return result;
  }

  function saveWatchProgress(position, duration, useKeepalive = false) {
    if (state.isLiveTvPlayback || !state.currentPreview || !Number.isFinite(position) || position < 1) return;
    let safeDur = Number.isFinite(duration) ? duration : 0;
    if (safeDur < 30 && state.hlsTotalDuration > 30) safeDur = state.hlsTotalDuration;
    if (safeDur < 30) {
      const prevHit = getLatestHistoryEntryForItem(state.currentPreview, state.currentEpisodeId);
      if (prevHit && Number.isFinite(prevHit.duration) && prevHit.duration >= 30) safeDur = prevHit.duration;
    }
    if (safeDur < 30) safeDur = Math.max(position + 120, 1200);
    const rawStreamId = state.currentDetail?.streamLookupId || state.currentPreview.streamLookupId || state.currentPreview.imdb_id || "";
    const canonId = String(rawStreamId).startsWith("tt") ? rawStreamId : state.currentPreview.id;
    let epId = state.currentEpisodeId || null;
    if (epId && canonId.startsWith("tt") && !String(epId).startsWith("tt")) {
      const se = parseWebSE(epId);
      if (se) epId = `${canonId}:${se}`;
    }
    const canonItem = (canonId !== state.currentPreview.id) ? Object.assign({}, state.currentPreview, { id: canonId }) : state.currentPreview;
    const itemKey = `${canonItem.type}:${canonItem.id}`;
    const entry = {
      key: itemKey,
      item: canonItem,
      episodeId: epId,
      episodeTitle: state.currentEpisodeTitle || null,
      position,
      duration: safeDur,
      updatedAt: Date.now()
    };
    // Persistance indéfinie du statut « Vu » dès qu'un film ou un épisode atteint >= 90 % :
    // même si le film est relancé depuis le début, la pastille « Vu » reste affichée !
    if (safeDur > 30 && (position / safeDur) >= 0.90) {
      const wsKey = `pf_watched_${state.activeId || "default"}`;
      let ws;
      try { ws = new Set(JSON.parse(localStorage.getItem(wsKey) || "[]")); } catch { ws = new Set(); }
      const se = parseWebSE(epId);
      const baseCid = canonicalBaseMediaId(canonItem.id);
      if (se) {
        if (baseCid) ws.add(`${baseCid}:${se}`);
      } else if (canonItem.type === "movie") {
        for (const k of webWatchedKeysForMedia(canonItem)) ws.add(k);
      }
      try { localStorage.setItem(wsKey, JSON.stringify([...ws])); } catch {}
      refreshAllPosterBadges();
    }
    state.history = deduplicateWebHistory([entry, ...state.history]).slice(0, 25);
    saveState();
    upsertContinueWatchingRow();
    nuvioPushProgress(entry, useKeepalive).catch(() => {});
  }

  function getLatestHistoryEntryForItem(item, episodeId = null) {
    if (!item) return null;
    const altId = state.currentDetail?.streamLookupId || item.streamLookupId || item.imdb_id || "";
    const keys = new Set([`${item.type}:${item.id}`]);
    if (altId) keys.add(`${item.type}:${altId}`);
    const baseIds = new Set([canonicalBaseMediaId(item.id), canonicalBaseMediaId(altId)].filter(Boolean));
    const normTitle = normalizeTitleKey(item.name);
    const targetSE = parseWebSE(episodeId);
    const matchesItem = (h) => keys.has(h.key)
      || baseIds.has(canonicalBaseMediaId(h.item?.id))
      || (normTitle && h.item?.type === item.type && normalizeTitleKey(h.item?.name) === normTitle);
    if (episodeId) {
      return state.history.find(h => h.episodeId === episodeId)
        || (targetSE ? state.history.find(h => matchesItem(h) && parseWebSE(h.episodeId) === targetSE) : null)
        || null;
    }
    return state.history.find(h => matchesItem(h)) || null;
  }

  function getSavedResume(item, episodeId) {
    const hit = episodeId
      ? getLatestHistoryEntryForItem(item, episodeId)
      : state.history.find(h => {
          const altId = state.currentDetail?.streamLookupId || item.streamLookupId || item.imdb_id || "";
          const baseIds = new Set([canonicalBaseMediaId(item.id), canonicalBaseMediaId(altId)].filter(Boolean));
          const normTitle = normalizeTitleKey(item.name);
          const m = baseIds.has(canonicalBaseMediaId(h.item?.id)) || (normTitle && h.item?.type === item.type && normalizeTitleKey(h.item?.name) === normTitle);
          return m && !h.episodeId;
        });
    if (!hit || !hit.duration || hit.isUpNext) return 0;
    const frac = hit.position / hit.duration;
    // Un film/épisode déjà terminé (>= 90 % ou dans les 20 dernières secondes) repart proprement du début (0:00) !
    if (hit.position < 5 || frac >= 0.90 || (hit.duration > 30 && hit.position >= hit.duration - 20)) return 0;
    return hit.position;
  }

  function formatShortTime(secs) {
    const t = Math.max(0, Math.floor(secs || 0));
    const m = Math.floor(t / 60);
    const s = t % 60;
    return `${m}:${String(s).padStart(2, "0")}`;
  }

  function smileySvg() {
    return `<svg class="avatar-face" viewBox="0 0 100 100" aria-hidden="true">
      <circle cx="32" cy="38" r="7" fill="rgba(255,255,255,0.92)"/>
      <circle cx="68" cy="38" r="7" fill="rgba(255,255,255,0.92)"/>
      <path d="M 28 62 Q 50 80 74 58" fill="none" stroke="rgba(255,255,255,0.92)" stroke-width="7" stroke-linecap="round"/>
    </svg>`;
  }

  // ==================== ENRICHISSEMENT TMDB FR (AVEC OU SANS CLÉ TMDB) ====================
  const PUBLIC_TMDB_FR_BASE = "https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D";

  function formatFrenchDateWeb(raw) {
    const clean = String(raw || "").trim();
    if (!clean) return "";
    const m = clean.match(/^(\d{4})-(\d{2})-(\d{2})/);
    if (m) {
      const mo = parseInt(m[2], 10);
      const d = parseInt(m[3], 10);
      const months = ["", "janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."];
      if (mo >= 1 && mo <= 12 && d >= 1 && d <= 31) return `${d} ${months[mo]} ${m[1]}`;
      return m[1];
    }
    return clean;
  }

  function mergeFrenchVideos(baseVideos, frVideos) {
    if (!Array.isArray(baseVideos) || !baseVideos.length) return frVideos || baseVideos;
    if (!Array.isArray(frVideos) || !frVideos.length) return baseVideos;
    const map = new Map();
    for (const v of frVideos) {
      if (v.season != null && v.episode != null) map.set(`${v.season}:${v.episode}`, v);
    }
    return baseVideos.map(ep => {
      const fr = (ep.season != null && ep.episode != null) ? map.get(`${ep.season}:${ep.episode}`) : null;
      if (!fr) return ep;
      const frTitle = fr.title || fr.name || "";
      const frOverview = (fr.overview || "").trim();
      return Object.assign({}, ep, {
        title: frTitle || ep.title,
        name: frTitle || ep.name,
        overview: frOverview || ep.overview,
        thumbnail: ep.thumbnail || fr.thumbnail,
        released: ep.released || fr.released || ""
      });
    });
  }

  // ==================== BOUCLIER ANTI-MÉTADONNÉES D'ERREUR ADDON (ex. "[❌] AIOStreams - Noplay - Error", "ratelimit überschritten") ====================
  function isPoisonedAddonTitle(raw) {
    const s = String(raw || "").trim();
    if (!s) return false;
    if (/[❌⛔🚫]/.test(s)) return true;
    const low = s.toLowerCase();
    if (/\b(aiostreams|noplay|stremthru|mediafusion|torrentio|elfhosted)\b/.test(low)) return true;
    if (/^\[\s*(?:error|err|erreur|warning|warn|⚠️)\s*\]/.test(low)) return true;
    if (/\b(ratelimit|rate[\s_-]*limit|überschritten|uberschritten|too many requests|quota exceeded|addon error|service unavailable|bad gateway|gateway timeout)\b/.test(low)) return true;
    if (/\s+[-–—]\s+(?:error|erreur|failed|timeout|unavailable)\s*$/i.test(s)) return true;
    return false;
  }
  function isPoisonedAddonDescription(raw) {
    const s = String(raw || "").trim();
    if (!s || s.length > 340) return false;
    if (/[❌⛔🚫]/.test(s)) return true;
    const low = s.toLowerCase();
    return /\b(ratelimit|rate[\s_-]*limit|überschritten|uberschritten|too many requests|quota exceeded|aiostreams|noplay|addon error|failed to fetch|service unavailable|bad gateway|gateway timeout|http\s*(?:429|500|502|503|504)|please try again later)\b/.test(low);
  }
  function isPoisonedAddonMeta(meta) {
    if (!meta || typeof meta !== "object") return true;
    if (isPoisonedAddonTitle(meta.name)) return true;
    if ((!Array.isArray(meta.videos) || !meta.videos.length) && isPoisonedAddonDescription(meta.description)) return true;
    return false;
  }
  function sanitizeCleanMetaTitle(primary, fallback = "") {
    const p = String(primary || "").trim();
    if (p && !isPoisonedAddonTitle(p) && !looksLikeRawId(p, "")) return p;
    const f = String(fallback || "").trim();
    if (f && !isPoisonedAddonTitle(f)) return f;
    return p && !isPoisonedAddonTitle(p) ? p : "";
  }
  function sanitizeCleanMetaDescription(raw) {
    const s = String(raw || "").trim();
    return (!s || isPoisonedAddonDescription(s)) ? "" : s;
  }

  async function enrichMetaFrench(meta) {
    const prof = activeProfile();
    const key = (prof?.tmdbKey || "").trim();
    if (!meta || !meta.id) return meta;
    // Purge immédiate de tout titre/synopsis d'erreur addon avant enrichissement
    const cleanInput = Object.assign({}, meta, {
      name: isPoisonedAddonTitle(meta.name) ? "" : meta.name,
      description: sanitizeCleanMetaDescription(meta.description)
    });
    meta = cleanInput;

    const cacheKey = `${meta.type}:${meta.id}`;
    if (tmdbCache.has(cacheKey)) {
      const cached = tmdbCache.get(cacheKey);
      return Object.assign({}, meta, cached, {
        name: sanitizeCleanMetaTitle(cached.name, meta.name),
        description: sanitizeCleanMetaDescription(cached.description) || sanitizeCleanMetaDescription(meta.description),
        videos: cached._frVideos ? mergeFrenchVideos(meta.videos, cached._frVideos) : meta.videos
      });
    }

    // 1) TMDB API directe fr-FR si une clé est présente
    if (key) {
      try {
        let tmdbId = null;
        const imdbId = meta.id.startsWith("tt") ? meta.id : (meta.imdb_id || null);
        const isMovie = meta.type === "movie";

        if (meta.id.startsWith("tmdb:")) {
          tmdbId = meta.id.split(":")[1];
        } else if (imdbId) {
          const find = await fetchJson(`https://api.themoviedb.org/3/find/${encodeURIComponent(imdbId)}?api_key=${encodeURIComponent(key)}&external_source=imdb_id&language=fr-FR`);
          const hit = isMovie ? (find.movie_results || [])[0] : (find.tv_results || [])[0];
          if (hit) tmdbId = hit.id;
        }

        if (tmdbId) {
          const endpoint = isMovie ? "movie" : "tv";
          const det = await fetchJson(`https://api.themoviedb.org/3/${endpoint}/${tmdbId}?api_key=${encodeURIComponent(key)}&language=fr-FR&append_to_response=external_ids`);
          const resolvedImdb = imdbId || det.external_ids?.imdb_id || det.imdb_id || null;
          const patch = {
            tmdbId: tmdbId,
            name: det.title || det.name || meta.name,
            description: det.overview || meta.description,
            genres: (det.genres || []).length ? det.genres.map(g => g.name) : translateGenres(meta.genres),
            poster: det.poster_path ? `https://image.tmdb.org/t/p/w500${det.poster_path}` : meta.poster,
            background: det.backdrop_path ? `https://image.tmdb.org/t/p/w1280${det.backdrop_path}` : meta.background,
            rawReleaseInfo: meta.releaseInfo || "",
            releaseInfo: formatFrenchDateWeb(det.release_date || det.first_air_date) || meta.releaseInfo,
            runtime: (isMovie && det.runtime > 0) ? det.runtime : (meta.runtime || null),
            status: det.status || meta.status || null,
            numberOfSeasons: Number(det.number_of_seasons || 0) || meta.numberOfSeasons || 0,
            numberOfEpisodes: Number(det.number_of_episodes || 0) || meta.numberOfEpisodes || 0,
            streamLookupId: resolvedImdb || meta.id,
            originalLanguage: inferWebOriginalLanguage(det.original_language || meta.originalLanguage, (det.origin_country || [])[0] || meta.country, meta.language, meta.id)
          };
          let mergedVids = meta.videos;
          if (!isMovie && resolvedImdb && String(resolvedImdb).startsWith("tt") && (!Array.isArray(mergedVids) || !mergedVids.length || mergedVids.some(v => !v.thumbnail || !v.released) || !patch.status)) {
            try {
              const cm = await fetchJson(`https://v3-cinemeta.strem.io/meta/series/${encodeURIComponent(resolvedImdb)}.json`);
              if (cm?.meta?.videos?.length) {
                mergedVids = mergeFrenchVideos(mergedVids, cm.meta.videos);
                patch._frVideos = cm.meta.videos;
              }
              if (!patch.status && cm?.meta?.status) patch.status = cm.meta.status;
              if (!patch.rawReleaseInfo && cm?.meta?.releaseInfo) patch.rawReleaseInfo = cm.meta.releaseInfo;
            } catch {}
          }
          tmdbCache.set(cacheKey, patch);
          return Object.assign({}, meta, patch, { videos: mergedVids });
        }
      } catch {}
    }

    // 2) Repli / mode sans clé : TMDB Public FR (`tmdb.elfhosted.com` fr-FR) pour titres, synopsis, durée, statut ET épisodes FR !
    const normType = meta.type === "movie" ? "movie" : "series";
    if (meta.id.startsWith("tt") || meta.id.startsWith("tmdb:")) {
      try {
        const res = await fetchJson(`${PUBLIC_TMDB_FR_BASE}/meta/${normType}/${encodeURIComponent(meta.id)}.json`);
        const pub = res?.meta;
        if (pub && !isPoisonedAddonMeta(pub)) {
          const patch = {
            name: (pub.name && !looksLikeRawId(pub.name, meta.id) && !isPoisonedAddonTitle(pub.name)) ? pub.name : meta.name,
            description: sanitizeCleanMetaDescription(pub.description) || sanitizeCleanMetaDescription(meta.description),
            genres: (pub.genres || []).length ? translateGenres(pub.genres) : translateGenres(meta.genres),
            poster: pub.poster || meta.poster,
            background: pub.background || meta.background,
            rawReleaseInfo: pub.releaseInfo || meta.releaseInfo || "",
            releaseInfo: formatFrenchDateWeb(pub.releaseInfo) || meta.releaseInfo,
            runtime: pub.runtime || meta.runtime || null,
            status: pub.status || meta.status || null,
            streamLookupId: pub.imdb_id || meta.imdb_id || meta.id,
            originalLanguage: inferWebOriginalLanguage(pub.original_language || meta.originalLanguage, pub.country || meta.country, pub.language || meta.language, meta.id),
            _frVideos: pub.videos || null
          };
          let mergedVids = mergeFrenchVideos(meta.videos, pub.videos);
          const cmId = patch.streamLookupId;
          if (normType !== "movie" && String(cmId).startsWith("tt") && (!Array.isArray(mergedVids) || !mergedVids.length || mergedVids.some(v => !v.thumbnail || !v.released) || !patch.status)) {
            try {
              const cm = await fetchJson(`https://v3-cinemeta.strem.io/meta/series/${encodeURIComponent(cmId)}.json`);
              if (cm?.meta?.videos?.length) {
                mergedVids = mergeFrenchVideos(mergedVids, cm.meta.videos);
                patch._frVideos = mergedVids;
              }
              if (!patch.status && cm?.meta?.status) patch.status = cm.meta.status;
              if (!patch.rawReleaseInfo && cm?.meta?.releaseInfo) patch.rawReleaseInfo = cm.meta.releaseInfo;
            } catch {}
          } else if (normType === "movie" && !formatMovieRuntimeFr(patch.runtime) && String(cmId).startsWith("tt")) {
            try {
              const cm = await fetchJson(`https://v3-cinemeta.strem.io/meta/movie/${encodeURIComponent(cmId)}.json`);
              if (cm?.meta?.runtime) patch.runtime = cm.meta.runtime;
            } catch {}
          }
          if (normType !== "movie" && !patch.status && String(cmId).startsWith("tt")) {
            try {
              const tvm = await fetchJson(`https://api.tvmaze.com/lookup/shows?imdb=${encodeURIComponent(String(cmId).split(":")[0])}`, 5000);
              if (tvm?.status) patch.status = tvm.status;
            } catch {}
          }
          if (patch.description && needsWebFrenchTranslation(patch.description)) {
            patch.description = await translateWebToFrench(patch.description);
          }
          tmdbCache.set(cacheKey, patch);
          return Object.assign({}, meta, patch, {
            videos: mergedVids
          });
        }
      } catch {}
    }

    const baseOut = Object.assign({}, meta, {
      name: sanitizeCleanMetaTitle(meta.name, ""),
      description: sanitizeCleanMetaDescription(meta.description),
      genres: translateGenres(meta.genres),
      rawReleaseInfo: meta.releaseInfo || ""
    });
    const fallbackImdb = String(baseOut.streamLookupId || baseOut.imdb_id || baseOut.id || "").split(":")[0];
    if (fallbackImdb.startsWith("tt") && (
      !baseOut.name || !baseOut.description ||
      (normType === "movie" && !formatMovieRuntimeFr(baseOut.runtime)) ||
      (normType !== "movie" && (!baseOut.status || !Array.isArray(baseOut.videos) || !baseOut.videos.length))
    )) {
      try {
        const cm = await fetchJson(`https://v3-cinemeta.strem.io/meta/${normType}/${encodeURIComponent(fallbackImdb)}.json`, 6000);
        const cmM = cm?.meta;
        if (cmM && !isPoisonedAddonMeta(cmM)) {
          if (!baseOut.name && cmM.name && !isPoisonedAddonTitle(cmM.name)) baseOut.name = cmM.name;
          if (!baseOut.description && sanitizeCleanMetaDescription(cmM.description)) baseOut.description = sanitizeCleanMetaDescription(cmM.description);
          if (cmM.runtime && !formatMovieRuntimeFr(baseOut.runtime)) baseOut.runtime = cmM.runtime;
          if (cmM.status && !baseOut.status) baseOut.status = cmM.status;
          if (cmM.releaseInfo && !baseOut.rawReleaseInfo) baseOut.rawReleaseInfo = cmM.releaseInfo;
          if ((!baseOut.genres || !baseOut.genres.length) && Array.isArray(cmM.genres) && cmM.genres.length) baseOut.genres = translateGenres(cmM.genres);
          if (normType !== "movie" && Array.isArray(cmM.videos) && cmM.videos.length && (!Array.isArray(baseOut.videos) || !baseOut.videos.length)) {
            baseOut.videos = cmM.videos;
          }
        }
      } catch {}
    }
    if (baseOut.description && needsWebFrenchTranslation(baseOut.description)) {
      baseOut.description = await translateWebToFrench(baseOut.description);
    }
    return baseOut;
  }

  // ==================== TRADUCTION FR AUTO, CASTING & PERSONNALITÉS (WEB APP) ====================
  const webFrTranslationCache = new Map();
  const WEB_NON_LATIN_RE = /[\u3040-\u30FF\u3400-\u4DBF\u4E00-\u9FFF\uAC00-\uD7AF\u0400-\u04FF\u0600-\u06FF\u0590-\u05FF\u0E00-\u0E7F\u0900-\u097F\u0370-\u03FF]/;
  function hasWebNonLatinScript(text) {
    return WEB_NON_LATIN_RE.test(String(text || "").trim());
  }
  function needsWebFrenchTranslation(text) {
    const t = String(text || "").trim();
    if (t.length < 2) return false;
    if (hasWebNonLatinScript(t)) return true;
    if (t.length < 3) return false;
    const low = ` ${t.toLowerCase()} `;
    const hasFrAccents = /[éèêëàâäîïôöùûüçœÉÈÊËÀÂÄÎÏÔÖÙÛÜÇŒ]/.test(t);
    const frWords = [" le ", " la ", " les ", " des ", " une ", " dans ", " pour ", " avec ", " qui ", " est ", " sont ", " son ", " ses ", " mais ", " sur ", " aux ", " par ", " l'", " d'", " qu'", " n'", " c'"];
    const enWords = [" the ", " of ", " and ", " in ", " to ", " with ", " from ", " is ", " are ", " his ", " her ", " their ", " when ", " after ", " before ", " into ", " about ", " who ", " that ", " this ", " they ", " he ", " she ", " was ", " were ", " has ", " have ", " will ", " finds ", " must ", " life ", " world ", " death ", " battle ", " secret ", " episode ", " part ", " return ", " final ", " fight ", " attack ", " power ", " heaven ", " heavens ", " dark ", " night ", " day ", " king ", " war ", " appear ", " appears ", " android ", " androids ", " tremble ", " trembles ", " begins ", " rises ", " strikes ", " revenge ", " arrival ", " destiny ", " legend ", " shadow ", " fire ", " blood ", " truth ", " lies ", " heart ", " soul ", " time ", " end ", " last ", " first ", " new ", " old ", " home ", " away ", " back ", " down ", " out ", " over ", " under ", " never ", " forever ", " without ", " against ", " between ", " through ", " mystery ", " danger ", " trap ", " escape ", " hero ", " monster ", " warrior ", " dragon ", " earth ", " planet ", " space ", " future ", " past ", " dream ", " nightmare ", " game ", " over ", " dead ", " alive ", " save ", " kill ", " run ", " fall ", " rise ", " win ", " lose ", "'s "];
    const frHits = frWords.filter(w => low.includes(w)).length;
    const enHits = enWords.filter(w => low.includes(w)).length;
    if (enHits >= 2 && frHits === 0 && !hasFrAccents) return true;
    if (enHits >= 1 && frHits === 0 && !hasFrAccents && t.length <= 140) return true;
    if (t.length <= 95 && !hasFrAccents && frHits === 0 && /[A-Za-z]/.test(t)) {
      if (!/^(Episode|Épisode|S\d+E\d+)\s*\d*$/i.test(t)) return true;
    }
    return false;
  }
  async function fetchWebGoogleGtxFrench(q, sourceLang) {
    try {
      const gtx = await fetchJson(`https://translate.googleapis.com/translate_a/single?client=gtx&sl=${sourceLang}&tl=fr&dt=t&q=${encodeURIComponent(q)}`, 7000);
      if (Array.isArray(gtx) && Array.isArray(gtx[0])) {
        const joined = gtx[0].map(p => (Array.isArray(p) && typeof p[0] === "string") ? p[0] : "").join("").trim();
        if (joined) return joined;
      }
    } catch {}
    return "";
  }
  async function translateWebToFrench(text) {
    const clean = String(text || "").trim();
    if (!clean) return clean;
    if (webFrTranslationCache.has(clean)) return webFrTranslationCache.get(clean);
    const clipped = clean.slice(0, 1400);
    const trAuto = await fetchWebGoogleGtxFrench(clipped, "auto");
    if (trAuto) {
      let best = trAuto;
      if (trAuto.toLowerCase() === clean.toLowerCase() && needsWebFrenchTranslation(clean)) {
        const trEn = await fetchWebGoogleGtxFrench(clipped, "en");
        if (trEn) best = trEn;
      }
      if (best.toLowerCase() !== clean.toLowerCase() || !needsWebFrenchTranslation(clean)) {
        webFrTranslationCache.set(clean, best);
        return best;
      }
    }
    try {
      const mm = await fetchJson(`https://api.mymemory.translated.net/get?q=${encodeURIComponent(clean.slice(0, 480))}&langpair=en|fr`, 8000);
      const tr = String(mm?.responseData?.translatedText || "").trim();
      if (tr && !/MYMEMORY WARNING/i.test(tr)) {
        webFrTranslationCache.set(clean, tr);
        return tr;
      }
    } catch {}
    return clean;
  }
  async function localizeWebCastMembers(members) {
    if (!Array.isArray(members) || !members.length) return members || [];
    const nameJobs = [];
    const charJobs = [];
    const enCharRe = /\b(voice|narrator|himself|herself|young|various|additional|uncredited|mother|father|king|queen|doctor|soldier|guard)\b/i;
    members.forEach((m, i) => {
      if (hasWebNonLatinScript(m.name)) nameJobs.push([i, m.name]);
      const ch = String(m.character || "").trim();
      if (ch && (hasWebNonLatinScript(ch) || enCharRe.test(ch))) charJobs.push([i, ch]);
    });
    const fixedNames = new Map();
    const fixedChars = new Map();
    for (let s = 0; s < nameJobs.length; s += 12) {
      const chunk = nameJobs.slice(s, s + 12);
      const tr = await translateWebToFrench(chunk.map(x => x[1]).join("\n"));
      const parts = tr.split("\n").map(x => x.trim());
      if (parts.length === chunk.length) {
        chunk.forEach(([idx, orig], j) => fixedNames.set(idx, parts[j] || orig));
      } else {
        for (const [idx, orig] of chunk) fixedNames.set(idx, await translateWebToFrench(orig));
      }
    }
    for (let s = 0; s < charJobs.length; s += 12) {
      const chunk = charJobs.slice(s, s + 12);
      const tr = await translateWebToFrench(chunk.map(x => x[1]).join("\n"));
      const parts = tr.split("\n").map(x => x.trim());
      if (parts.length === chunk.length) {
        chunk.forEach(([idx, orig], j) => fixedChars.set(idx, parts[j] || orig));
      } else {
        for (const [idx, orig] of chunk) fixedChars.set(idx, await translateWebToFrench(orig));
      }
    }
    return members.map((m, i) => Object.assign({}, m, {
      name: fixedNames.get(i) || m.name,
      character: fixedChars.has(i) ? fixedChars.get(i) : m.character,
      roleFr: translateWebJobToFr(m.roleFr)
    }));
  }
  function translateWebJobToFr(job) {
    const j = String(job || "").trim().toLowerCase();
    if (!j) return "Acteur";
    if ((j.includes("director") || j.includes("directing") || j.includes("réalisat") || j.includes("realisat")) && !j.includes("art")) return "Réalisateur";
    if (j.includes("creator") || j.includes("showrunner")) return "Créateur";
    if (j.includes("writer") || j.includes("writing") || j.includes("screenplay") || j.includes("story")) return "Scénariste";
    if (j.includes("voice") || j.includes("seiy") || j.includes("doubl")) return "Doubleur / Voix";
    if (j.includes("producer") || j.includes("production")) return "Producteur";
    if (j.includes("composer") || j.includes("music") || j.includes("sound")) return "Compositeur / Son";
    if (j.includes("editing") || j.includes("editor")) return "Monteur";
    if (j.includes("camera") || j.includes("cinematograph")) return "Directeur photo";
    if (j.includes("actress")) return "Actrice";
    if (j.includes("acting") || j.includes("actor") || j.includes("cast")) return "Acteur";
    return String(job).trim();
  }
  async function fetchWebCredits(meta, preview) {
    const isMovie = (meta?.type || preview?.type) === "movie";
    const targetId = String(meta?.streamLookupId || meta?.imdb_id || preview?.id || "");
    const key = (activeProfile()?.tmdbKey || "").trim();
    const out = [];
    const seen = new Set();
    const addM = (m) => {
      const k = String(m?.name || "").trim().toLowerCase();
      if (!k || seen.has(k)) return;
      seen.add(k);
      out.push(m);
    };
    const isAnim = (meta?.genres || preview?.genres || []).some(g => /anim/i.test(String(g)));

    if (key) {
      try {
        let tid = meta?.tmdbId || (targetId.toLowerCase().startsWith("tmdb:") ? Number(targetId.slice(5)) : null);
        if (!tid && targetId.startsWith("tt")) {
          const f = await fetchJson(`https://api.themoviedb.org/3/find/${encodeURIComponent(targetId)}?api_key=${encodeURIComponent(key)}&external_source=imdb_id&language=fr-FR`);
          tid = (isMovie ? f?.movie_results?.[0]?.id : f?.tv_results?.[0]?.id) || null;
        }
        if (tid) {
          const cUrl = isMovie
            ? `https://api.themoviedb.org/3/movie/${tid}/credits?api_key=${encodeURIComponent(key)}&language=fr-FR`
            : `https://api.themoviedb.org/3/tv/${tid}/aggregate_credits?api_key=${encodeURIComponent(key)}&language=fr-FR`;
          const c = await fetchJson(cUrl);
          for (const cr of (c?.crew || [])) {
            const rawJob = cr.job || cr.jobs?.[0]?.job || "";
            if (/^(director|creator|screenplay|writer)$/i.test(rawJob)) {
              addM({ id: `tmdb_${cr.id || cr.name}`, name: cr.name, roleFr: translateWebJobToFr(rawJob), character: "", photoUrl: cr.profile_path ? `https://image.tmdb.org/t/p/w300${cr.profile_path}` : "", tmdbPersonId: cr.id || null, wikidataId: null });
            }
            if (out.length >= 5) break;
          }
          for (const ca of (c?.cast || []).slice(0, 22)) {
            const rawCh = ca.character || ca.roles?.[0]?.character || "";
            const isVoice = isAnim || /voice/i.test(rawCh);
            addM({ id: `tmdb_${ca.id || ca.name}`, name: ca.name, roleFr: isVoice ? "Doubleur / Voix" : "Acteur", character: rawCh.replace(/\s*\(voice\)/gi, "").trim(), photoUrl: ca.profile_path ? `https://image.tmdb.org/t/p/w300${ca.profile_path}` : "", tmdbPersonId: ca.id || null, wikidataId: null });
          }
        }
      } catch {}
    }
    if (!out.length && (targetId.startsWith("tt") || targetId.startsWith("tmdb:"))) {
      try {
        const d = await fetchJson(`https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D/meta/${isMovie ? "movie" : "series"}/${encodeURIComponent(targetId)}.json`, 8000);
        const m = d?.meta;
        for (const nm of (m?.director || []).slice(0, 3)) addM({ id: `dir_${nm}`, name: nm, roleFr: "Réalisateur", character: "", photoUrl: "" });
        for (const nm of (m?.writer || []).slice(0, 2)) addM({ id: `wr_${nm}`, name: nm, roleFr: "Scénariste", character: "", photoUrl: "" });
        for (const ca of (m?.app_extras?.cast || []).slice(0, 20)) {
          const ch = String(ca.character || "").trim();
          const isVoice = isAnim || /voice/i.test(ch);
          addM({ id: `cast_${ca.name}`, name: ca.name, roleFr: isVoice ? "Doubleur / Voix" : "Acteur", character: ch.replace(/\s*\(voice\)/gi, "").trim(), photoUrl: ca.photo || "" });
        }
      } catch {}
    }
    if (!out.length && !isMovie && targetId.startsWith("tt")) {
      try {
        const sh = await fetchJson(`https://api.tvmaze.com/lookup/shows?imdb=${encodeURIComponent(targetId)}`, 6000);
        if (sh?.id) {
          const arr = await fetchJson(`https://api.tvmaze.com/shows/${sh.id}/cast`, 6000);
          for (const row of (arr || []).slice(0, 18)) {
            if (!row?.person?.name) continue;
            addM({ id: `tvm_${row.person.name}`, name: row.person.name, roleFr: isAnim ? "Doubleur / Voix" : "Acteur", character: row.character?.name || "", photoUrl: row.person?.image?.medium || "" });
          }
        }
      } catch {}
    }
    return await localizeWebCastMembers(out);
  }
  async function searchWebPeople(query) {
    const clean = String(query || "").trim();
    if (clean.length < 2) return [];
    const key = (activeProfile()?.tmdbKey || "").trim();
    const out = [];
    const seen = new Set();
    if (key) {
      try {
        const d = await fetchJson(`https://api.themoviedb.org/3/search/person?api_key=${encodeURIComponent(key)}&language=fr-FR&query=${encodeURIComponent(clean)}&include_adult=false`, 8000);
        for (const o of (d?.results || []).slice(0, 10)) {
          const nm = String(o.name || "").trim();
          if (!nm || seen.has(nm.toLowerCase())) continue;
          seen.add(nm.toLowerCase());
          out.push({ id: `tmdb_p_${o.id || nm}`, name: nm, roleFr: translateWebJobToFr(o.known_for_department), photoUrl: o.profile_path ? `https://image.tmdb.org/t/p/w300${o.profile_path}` : "", tmdbPersonId: o.id || null, wikidataId: null });
        }
      } catch {}
    }
    if (!out.length) {
      try {
        const w = await fetchJson(`https://fr.wikipedia.org/w/api.php?action=query&generator=search&gsrsearch=${encodeURIComponent(clean)}&gsrlimit=8&prop=pageimages|pageprops|description&ppprop=wikibase_item&piprop=thumbnail&pithumbsize=300&format=json&origin=*`, 8000);
        const pages = Object.values(w?.query?.pages || {}).sort((a, b) => (a.index ?? 99) - (b.index ?? 99));
        const kw = ["acteur", "actrice", "comédien", "comédienne", "réalisateur", "réalisatrice", "cinéaste", "doubleur", "doubleuse", "doublage", "seiyū", "seiyu", "scénariste", "producteur", "productrice", "animateur", "humoriste", "voix"];
        for (const p of pages) {
          const title = String(p.title || "").trim();
          const desc = String(p.description || "").trim();
          if (!title || !kw.some(k => desc.toLowerCase().includes(k)) || seen.has(title.toLowerCase())) continue;
          seen.add(title.toLowerCase());
          const qid = p.pageprops?.wikibase_item || null;
          out.push({ id: `wd_${qid || title}`, name: title, roleFr: desc ? desc[0].toUpperCase() + desc.slice(1) : "Personnalité", photoUrl: p.thumbnail?.source || "", tmdbPersonId: null, wikidataId: qid });
          if (out.length >= 8) break;
        }
      } catch {}
    }
    return await localizeWebCastMembers(out);
  }
  // ==================== FILMOGRAPHIE COMPLÈTE & MÉTICULEUSE DES RÉALISATEURS (LONGS, MOYENS, COURTS, SÉRIES, SAGAS) ====================
  const webDirectorMovieMetaCache = new Map();
  const webCollectionSagaCache = new Map();
  let lastAlphanemaTriggerEl = null;

  async function fetchWebDirectorMovieDetailsBatch(movieIds, tmdbKey) {
    if (!tmdbKey || !movieIds.length) return new Map();
    const out = new Map();
    const missing = [];
    for (const id of movieIds) {
      if (webDirectorMovieMetaCache.has(id)) out.set(id, webDirectorMovieMetaCache.get(id));
      else missing.push(id);
    }
    const BATCH = 10;
    for (let i = 0; i < missing.length; i += BATCH) {
      const slice = missing.slice(i, i + BATCH);
      await Promise.all(slice.map(async (mid) => {
        try {
          const md = await fetchJson(`https://api.themoviedb.org/3/movie/${mid}?api_key=${encodeURIComponent(tmdbKey)}&language=fr-FR`, 7500);
          const info = {
            runtime: Number(md?.runtime) || 0,
            collectionId: md?.belongs_to_collection?.id || null,
            collectionName: md?.belongs_to_collection?.name || "",
            title: md?.title || ""
          };
          webDirectorMovieMetaCache.set(mid, info);
          out.set(mid, info);
        } catch {}
      }));
    }
    return out;
  }

  async function fetchWebSagaCollectionItems(colId, colName, excludeTmdbIds, tmdbKey) {
    if (!colId || !tmdbKey) return null;
    let col = webCollectionSagaCache.get(colId);
    if (!col) {
      try {
        col = await fetchJson(`https://api.themoviedb.org/3/collection/${colId}?api_key=${encodeURIComponent(tmdbKey)}&language=fr-FR`, 8000);
        if (col) webCollectionSagaCache.set(colId, col);
      } catch { return null; }
    }
    const parts = Array.isArray(col?.parts) ? col.parts : [];
    const others = parts
      .filter(p => p && p.id && !excludeTmdbIds.has(Number(p.id)))
      .sort((a, b) => String(a.release_date || "").localeCompare(String(b.release_date || "")))
      .map(p => ({
        id: `tmdb:${p.id}`,
        type: "movie",
        name: p.title || p.original_title || "",
        poster: p.poster_path ? `https://image.tmdb.org/t/p/w500${p.poster_path}` : "",
        background: p.backdrop_path ? `https://image.tmdb.org/t/p/w1280${p.backdrop_path}` : "",
        releaseInfo: formatFrenchDateWeb(p.release_date) || String(p.release_date || "").slice(0, 4),
        imdbRating: p.vote_average ? Number(p.vote_average).toFixed(1) : ""
      }))
      .filter(x => x.name);
    if (!others.length) return null;
    return { name: col?.name || colName || "Saga associée", items: others };
  }

  function formatRuntimeBadge(mins) {
    const m = Number(mins) || 0;
    if (m <= 0) return "";
    if (m < 60) return `${m} min`;
    const h = Math.floor(m / 60);
    const r = m % 60;
    return r ? `${h}h ${String(r).padStart(2, "0")}` : `${h}h`;
  }

  async function fetchWebPersonDetail(person) {
    const key = (activeProfile()?.tmdbKey || "").trim();
    let name = person.name;
    let photoUrl = person.photoUrl || "";
    let professionFr = person.roleFr || "";
    let birthInfoFr = "";
    let biographyFr = "";
    const isDirectorMode = Boolean(person.isDirectorMode) || /réalisateur|realisateur|directing|director/i.test(String(person.roleFr || ""));
    let credits = [];
    let directorBuckets = null;
    const seen = new Set();

    const directorNamesMatch = (a, b) => {
      const fa = alphanemaSortKey(a);
      const fb = alphanemaSortKey(b);
      if (!fa || !fb) return true;
      if (fa === fb || fa.includes(fb) || fb.includes(fa)) return true;
      const ta = fa.split(/[\s\-'.]+/).filter(t => t.length >= 2);
      const tb = fb.split(/[\s\-'.]+/).filter(t => t.length >= 2);
      if (!ta.length || !tb.length) return true;
      return ta.some(t => tb.includes(t)) || fb.includes(ta[ta.length - 1]);
    };
    const isGenuineSagaLabel = (lbl) => {
      const s = alphanemaSortKey(lbl);
      if (!s || /^q\d+$/.test(s)) return false;
      if (/\b(meilleurs? films?|best films?|top \d+|100 |liste des|palmares|selection officielle|festival|cannes|oscar|cesar|bbc|sight & sound|national film registry)\b/.test(s)) return false;
      return true;
    };

    if (key) {
      try {
        let pid = person.tmdbPersonId || null;
        const resolveTmdbPidByName = async () => {
          const sr = await fetchJson(`https://api.themoviedb.org/3/search/person?api_key=${encodeURIComponent(key)}&language=fr-FR&query=${encodeURIComponent(person.name)}`, 8000);
          const list = sr?.results || [];
          const pick = isDirectorMode
            ? (list.find(x => x.known_for_department === "Directing" && directorNamesMatch(person.name, x.name)) || list.find(x => x.known_for_department === "Directing") || list[0])
            : list[0];
          return pick?.id || null;
        };
        if (!pid) pid = await resolveTmdbPidByName();
        if (pid) {
          let d = await fetchJson(`https://api.themoviedb.org/3/person/${pid}?api_key=${encodeURIComponent(key)}&language=fr-FR&append_to_response=combined_credits`, 10000);
          // Contrôle de cohérence strict : si l'ID TMDB ne correspond pas au nom du réalisateur, re-résolution par nom !
          if (d?.name && !directorNamesMatch(person.name, d.name)) {
            const fixedPid = await resolveTmdbPidByName();
            if (fixedPid && fixedPid !== pid) {
              pid = fixedPid;
              d = await fetchJson(`https://api.themoviedb.org/3/person/${pid}?api_key=${encodeURIComponent(key)}&language=fr-FR&append_to_response=combined_credits`, 10000);
            }
          }
          if (d?.name) name = d.name;
          if (d?.profile_path) photoUrl = `https://image.tmdb.org/t/p/w300${d.profile_path}`;
          if (d?.known_for_department) professionFr = translateWebJobToFr(d.known_for_department);
          const bday = formatFrenchDateWeb(d?.birthday);
          const dday = formatFrenchDateWeb(d?.deathday);
          birthInfoFr = [
            bday ? `Né(e) le ${bday}` : "",
            dday ? `Décédé(e) le ${dday}` : "",
            d?.place_of_birth || ""
          ].filter(Boolean).join(" • ");
          if (d?.biography) biographyFr = String(d.biography).trim();

          const crewAll = Array.isArray(d?.combined_credits?.crew) ? d.combined_credits.crew : [];
          const castAll = Array.isArray(d?.combined_credits?.cast) ? d.combined_credits.cast : [];
          const directedRaw = crewAll.filter(c => {
            if (c.media_type !== "movie" && c.media_type !== "tv") return false;
            const j = String(c.job || "").toLowerCase();
            return j === "director" || j === "co-director" || j === "series director";
          });
          const effectiveDirector = isDirectorMode || (d?.known_for_department === "Directing" && directedRaw.length >= 2);

          if (effectiveDirector && directedRaw.length) {
            const dirMap = new Map();
            for (const c of directedRaw) {
              const pType = c.media_type === "movie" ? "movie" : "series";
              const k = `${pType}:${c.id}`;
              if (!c.id || dirMap.has(k)) continue;
              const title = String(c.title || c.name || "").trim();
              if (!title) continue;
              const rel = String(c.release_date || c.first_air_date || "");
              const yr = rel.slice(0, 4);
              dirMap.set(k, {
                tmdbId: Number(c.id),
                pType,
                rel,
                year: yr,
                popularity: Number(c.popularity) || 0,
                preview: {
                  id: `tmdb:${c.id}`,
                  type: pType,
                  name: title,
                  poster: c.poster_path ? `https://image.tmdb.org/t/p/w500${c.poster_path}` : "",
                  background: c.backdrop_path ? `https://image.tmdb.org/t/p/w1280${c.backdrop_path}` : "",
                  releaseInfo: formatFrenchDateWeb(rel) || yr,
                  imdbRating: c.vote_average ? Number(c.vote_average).toFixed(1) : ""
                },
                roleFr: "Réalisateur",
                runtime: 0
              });
            }
            const dirList = Array.from(dirMap.values());
            const movieIds = dirList.filter(x => x.pType === "movie").map(x => x.tmdbId).slice(0, 80);
            const metaMap = await fetchWebDirectorMovieDetailsBatch(movieIds, key);

            const features = [], mediums = [], shorts = [], series = [];
            const sagaMap = new Map();
            const directedMovieIds = new Set(dirList.filter(x => x.pType === "movie").map(x => x.tmdbId));

            for (const item of dirList) {
              if (item.pType !== "movie") {
                series.push(item);
                continue;
              }
              const det = metaMap.get(item.tmdbId);
              const rt = det?.runtime || 0;
              item.runtime = rt;
              if (det?.collectionId && !sagaMap.has(det.collectionId)) {
                sagaMap.set(det.collectionId, { colId: det.collectionId, colName: det.collectionName, viaTitle: item.preview.name });
              }
              if (rt > 0 && rt < 30) shorts.push(item);
              else if (rt >= 30 && rt < 60) mediums.push(item);
              else features.push(item);
            }

            const sortChrono = (a, b) => ((Number(b.year) || 0) - (Number(a.year) || 0)) || ((b.popularity || 0) - (a.popularity || 0));
            features.sort(sortChrono);
            mediums.sort(sortChrono);
            shorts.sort(sortChrono);
            series.sort(sortChrono);

            const sagas = [];
            for (const sg of Array.from(sagaMap.values()).slice(0, 6)) {
              const colRes = await fetchWebSagaCollectionItems(sg.colId, sg.colName, directedMovieIds, key);
              if (colRes && colRes.items.length) {
                sagas.push({ name: colRes.name, viaTitle: sg.viaTitle, items: colRes.items });
              }
            }
            directorBuckets = { features, mediums, shorts, series, sagas };
            credits = [...features, ...mediums, ...shorts, ...series];
          } else {
            const scored = [];
            const collect = (arr, isCrew) => {
              for (const c of (arr || [])) {
                if (c.media_type !== "movie" && c.media_type !== "tv") continue;
                const pType = c.media_type === "movie" ? "movie" : "series";
                const k = `${pType}:tmdb:${c.id}`;
                if (!c.id || seen.has(k)) continue;
                const title = String(c.title || c.name || "").trim();
                if (!title) continue;
                seen.add(k);
                const poster = c.poster_path ? `https://image.tmdb.org/t/p/w500${c.poster_path}` : "";
                const rel = String(c.release_date || c.first_air_date || "");
                const yr = rel.slice(0, 4);
                const isDirJob = isCrew && /^director$/i.test(String(c.job || ""));
                const pop = (Number(c.popularity) || 0) + (poster ? 20 : 0) + (isDirJob ? 80 : 0);
                scored.push([pop, {
                  preview: { id: `tmdb:${c.id}`, type: pType, name: title, poster, background: c.backdrop_path ? `https://image.tmdb.org/t/p/w1280${c.backdrop_path}` : "", releaseInfo: formatFrenchDateWeb(rel) || yr, imdbRating: c.vote_average ? Number(c.vote_average).toFixed(1) : "" },
                  roleFr: isCrew ? translateWebJobToFr(c.job) : (String(c.character || "").trim() || "Acteur"),
                  year: yr,
                  runtime: 0
                }]);
              }
            };
            collect(crewAll.filter(c => /director/i.test(String(c.job || ""))), true);
            collect(castAll, false);
            collect(crewAll, true);
            credits = scored.sort((a, b) => b[0] - a[0]).slice(0, 180).map(x => x[1]);
          }
        }
      } catch {}
    }

    let qid = person.wikidataId || null;
    if (!biographyFr || needsWebFrenchTranslation(biographyFr) || !qid || !photoUrl) {
      try {
        const w = await fetchJson(`https://fr.wikipedia.org/w/api.php?action=query&generator=search&gsrsearch=${encodeURIComponent(person.name)}&gsrlimit=3&prop=pageimages|pageprops|description|extracts&ppprop=wikibase_item&exintro=1&explaintext=1&exsentences=6&piprop=thumbnail&pithumbsize=320&format=json&origin=*`, 8000);
        const best = Object.values(w?.query?.pages || {}).sort((a, b) => (a.index ?? 99) - (b.index ?? 99))[0];
        if (best) {
          if (!photoUrl && best.thumbnail?.source) photoUrl = best.thumbnail.source;
          if (best.description && (!professionFr || professionFr === "Acteur")) professionFr = best.description[0].toUpperCase() + best.description.slice(1);
          if (best.extract && (!biographyFr || needsWebFrenchTranslation(biographyFr))) biographyFr = best.extract.trim();
          if (!qid && best.pageprops?.wikibase_item) qid = best.pageprops.wikibase_item;
        }
      } catch {}
    }
    if (biographyFr && needsWebFrenchTranslation(biographyFr)) {
      biographyFr = await translateWebToFrench(biographyFr);
    }
    const queryWikidataByQid = async (targetQid) => {
      if (!targetQid || !/^Q\d+$/.test(targetQid)) return [];
      const sparql = isDirectorMode
        ? `SELECT DISTINCT ?imdb ?itemLabel ?year ?dur ?isShort ?isSeries ?saga ?sagaLabel WHERE {
            ?item wdt:P57 wd:${targetQid} .
            ?item wdt:P345 ?imdb .
            FILTER(STRSTARTS(?imdb, "tt"))
            OPTIONAL { ?item wdt:P577 ?d . BIND(YEAR(?d) AS ?year) }
            OPTIONAL { ?item wdt:P2047 ?dur . }
            OPTIONAL { ?item wdt:P31 ?ts . FILTER(?ts IN (wd:Q24862, wd:Q17517379, wd:Q202866)) . BIND("1" AS ?isShort) }
            OPTIONAL { ?item wdt:P31 ?t . FILTER(?t IN (wd:Q5398426, wd:Q581714, wd:Q63952888, wd:Q1107, wd:Q1259759)) . BIND("1" AS ?isSeries) }
            OPTIONAL { ?item wdt:P179 ?saga . ?saga wdt:P31 ?st . FILTER(?st IN (wd:Q24856, wd:Q196600, wd:Q21191270, wd:Q5398426, wd:Q7725310, wd:Q277759)) }
            SERVICE wikibase:label { bd:serviceParam wikibase:language "fr,en". }
          } ORDER BY DESC(?year) LIMIT 200`
        : `SELECT DISTINCT ?imdb ?itemLabel ?year ?isSeries ?role WHERE { { ?item wdt:P57 wd:${targetQid} . BIND("Réalisateur" AS ?role) } UNION { ?item wdt:P161 wd:${targetQid} . BIND("Acteur" AS ?role) } UNION { ?item wdt:P725 wd:${targetQid} . BIND("Doubleur / Voix" AS ?role) } UNION { ?item wdt:P58 wd:${targetQid} . BIND("Scénariste" AS ?role) } ?item wdt:P345 ?imdb . FILTER(STRSTARTS(?imdb, "tt")) OPTIONAL { ?item wdt:P577 ?d . BIND(YEAR(?d) AS ?year) } OPTIONAL { ?item wdt:P31 ?t . FILTER(?t IN (wd:Q5398426, wd:Q581714, wd:Q63952888, wd:Q1107)) . BIND("1" AS ?isSeries) } SERVICE wikibase:label { bd:serviceParam wikibase:language "fr,en". } } ORDER BY DESC(?year) LIMIT 160`;
      const r = await fetch(`https://query.wikidata.org/sparql?format=json&query=${encodeURIComponent(sparql)}`, { headers: { Accept: "application/sparql-results+json" } });
      if (!r.ok) return [];
      const sp = await r.json();
      return sp?.results?.bindings || [];
    };

    if (!credits.length) {
      try {
        let rows = await queryWikidataByQid(qid);
        // Contrôle de cohérence : si le QID stocké ne renvoie rien, re-résolution dynamique via Wikipedia FR par nom !
        if (!rows.length) {
          const wFix = await fetchJson(`https://fr.wikipedia.org/w/api.php?action=query&titles=${encodeURIComponent(person.name)}&redirects=1&prop=pageprops&ppprop=wikibase_item&format=json&origin=*`, 7000);
          const fixQid = Object.values(wFix?.query?.pages || {})[0]?.pageprops?.wikibase_item || null;
          if (fixQid && fixQid !== qid && /^Q\d+$/.test(fixQid)) {
            qid = fixQid;
            rows = await queryWikidataByQid(qid);
          }
        }
        if (rows.length) {
          if (isDirectorMode) {
            const features = [], mediums = [], shorts = [], series = [];
            const sagaQids = new Map();
            const dirImdbs = new Set();
            for (const b of rows) {
              const imdb = b.imdb?.value;
              const label = b.itemLabel?.value;
              if (!imdb || !label || /^Q\d+$/.test(label)) continue;
              const sagaUri = b.saga?.value || "";
              const sagaQid = sagaUri ? sagaUri.split("/").pop() : "";
              const sagaName = b.sagaLabel?.value || "";
              if (sagaQid && /^Q\d+$/.test(sagaQid) && isGenuineSagaLabel(sagaName) && !sagaQids.has(sagaQid)) {
                sagaQids.set(sagaQid, { qid: sagaQid, name: sagaName, viaTitle: label });
              }
              if (seen.has(imdb)) continue;
              seen.add(imdb);
              dirImdbs.add(imdb);
              const isSer = b.isSeries?.value === "1";
              const isSh = b.isShort?.value === "1";
              const dur = Math.round(Number(b.dur?.value || 0));
              const yr = String(b.year?.value || "").slice(0, 4);
              const entry = {
                preview: { id: imdb, type: isSer ? "series" : "movie", name: label, poster: `https://images.metahub.space/poster/medium/${imdb}/img`, background: `https://images.metahub.space/background/medium/${imdb}/img`, releaseInfo: yr },
                roleFr: "Réalisateur",
                year: yr,
                runtime: dur
              };
              if (isSer) series.push(entry);
              else if (isSh || (dur > 0 && dur < 30)) shorts.push(entry);
              else if (dur >= 30 && dur < 60) mediums.push(entry);
              else features.push(entry);
            }
            const sagas = [];
            for (const sg of Array.from(sagaQids.values()).slice(0, 4)) {
              try {
                const sq = `SELECT DISTINCT ?imdb ?itemLabel ?year WHERE { ?item wdt:P179 wd:${sg.qid} ; wdt:P345 ?imdb . FILTER(STRSTARTS(?imdb, "tt")) OPTIONAL { ?item wdt:P577 ?d . BIND(YEAR(?d) AS ?year) } SERVICE wikibase:label { bd:serviceParam wikibase:language "fr,en". } } ORDER BY ?year LIMIT 25`;
                const sr = await fetch(`https://query.wikidata.org/sparql?format=json&query=${encodeURIComponent(sq)}`, { headers: { Accept: "application/sparql-results+json" } });
                if (sr.ok) {
                  const sjson = await sr.json();
                  const sItems = [];
                  const sSeen = new Set();
                  for (const sb of (sjson?.results?.bindings || [])) {
                    const simdb = sb.imdb?.value;
                    const slbl = sb.itemLabel?.value;
                    if (!simdb || !slbl || /^Q\d+$/.test(slbl) || dirImdbs.has(simdb) || sSeen.has(simdb)) continue;
                    sSeen.add(simdb);
                    const syr = String(sb.year?.value || "").slice(0, 4);
                    sItems.push({ id: simdb, type: "movie", name: slbl, poster: `https://images.metahub.space/poster/medium/${simdb}/img`, background: `https://images.metahub.space/background/medium/${simdb}/img`, releaseInfo: syr });
                  }
                  if (sItems.length) sagas.push({ name: sg.name, viaTitle: sg.viaTitle, items: sItems });
                }
              } catch {}
            }
            directorBuckets = { features, mediums, shorts, series, sagas };
            credits = [...features, ...mediums, ...shorts, ...series];
          } else {
            for (const b of rows) {
              const imdb = b.imdb?.value;
              const label = b.itemLabel?.value;
              if (!imdb || !label || /^Q\d+$/.test(label) || seen.has(imdb)) continue;
              seen.add(imdb);
              const isSer = b.isSeries?.value === "1";
              const yr = String(b.year?.value || "").slice(0, 4);
              credits.push({
                preview: { id: imdb, type: isSer ? "series" : "movie", name: label, poster: `https://images.metahub.space/poster/medium/${imdb}/img`, background: `https://images.metahub.space/background/medium/${imdb}/img`, releaseInfo: yr },
                roleFr: b.role?.value || professionFr,
                year: yr,
                runtime: 0
              });
            }
          }
        }
      } catch {}
    }
    if (!isDirectorMode && credits.length < 6) {
      try {
        const s = await fetchJson(`https://api.tvmaze.com/search/people?q=${encodeURIComponent(person.name)}`, 6000);
        const tvPid = s?.[0]?.person?.id;
        if (tvPid) {
          const cc = await fetchJson(`https://api.tvmaze.com/people/${tvPid}/castcredits?embed=show`, 6000);
          for (const row of (cc || []).slice(0, 25)) {
            const sh = row?._embedded?.show;
            const imdb = sh?.externals?.imdb;
            if (!imdb || !imdb.startsWith("tt") || seen.has(imdb)) continue;
            seen.add(imdb);
            const yr = String(sh.premiered || "").slice(0, 4);
            credits.push({
              preview: { id: imdb, type: "series", name: sh.name || imdb, poster: sh.image?.medium || `https://images.metahub.space/poster/medium/${imdb}/img`, releaseInfo: yr },
              roleFr: "Série TV",
              year: yr,
              runtime: 0
            });
          }
        }
      } catch {}
    }
    return { name, photoUrl, professionFr, birthInfoFr, biographyFr, filmography: credits, directorBuckets };
  }
  function createCastChipEl(member) {
    const b = document.createElement("button");
    b.type = "button";
    b.className = "cast-chip";
    const sub = member.character || member.roleFr || "";
    b.innerHTML = `
      <div class="cast-photo">${member.photoUrl ? `<img src="${escapeHtml(member.photoUrl)}" alt="${escapeHtml(member.name)}" loading="lazy" />` : escapeHtml((member.name || "?").slice(0, 1).toUpperCase())}</div>
      <span class="cast-name">${escapeHtml(member.name)}</span>
      ${sub ? `<span class="cast-role">${escapeHtml(sub)}</span>` : ""}
    `;
    b.addEventListener("click", () => openPersonOverlay(member));
    return b;
  }
  const personOverlay = document.getElementById("person-overlay");
  const personContent = document.getElementById("person-content");
  function closePersonOverlay() {
    personOverlay?.classList.add("hidden");
    if (lastAlphanemaTriggerEl && document.contains(lastAlphanemaTriggerEl)) {
      const target = lastAlphanemaTriggerEl;
      lastAlphanemaTriggerEl = null;
      requestAnimationFrame(() => {
        try { target.scrollIntoView({ behavior: "instant", block: "center" }); } catch {}
        try { target.focus({ preventScroll: true }); } catch {}
      });
    }
  }
  document.getElementById("btn-close-person")?.addEventListener("click", closePersonOverlay);
  personOverlay?.addEventListener("click", (ev) => { if (ev.target === personOverlay) closePersonOverlay(); });

  async function openPersonOverlay(person, triggerEl = null) {
    if (!personOverlay || !personContent) return;
    lastAlphanemaTriggerEl = triggerEl || null;
    detailOverlay.classList.add("hidden");
    personOverlay.classList.remove("hidden");
    personOverlay.scrollTop = 0;

    const buildPersonHeroHtml = (data, worksCount = 0, loadingMsg = "", bioExpanded = false) => {
      const pName = data.name || "Personnalité";
      const pPhoto = data.photoUrl || "";
      const pRole = translateWebJobToFr(data.professionFr || data.roleFr || (data.isDirectorMode ? "Réalisateur" : ""));
      const pBirth = data.birthInfoFr || "";
      const pBio = (data.biographyFr || "").trim();
      const worksChip = worksCount > 0
        ? `<span class="person-stat-pill">🎬 ${worksCount} ${worksCount > 1 ? "œuvres" : "œuvre"}</span>`
        : "";
      return `
        <div class="person-hero">
          ${pPhoto ? `<div class="person-hero-backdrop" style="background-image:url('${escapeHtml(pPhoto)}')"></div>` : ""}
          <div class="person-hero-gradient"></div>
          <div class="person-hero-inner">
            <div class="person-photo-lg">${pPhoto ? `<img src="${escapeHtml(pPhoto)}" alt="${escapeHtml(pName)}" />` : escapeHtml(pName.slice(0, 1).toUpperCase())}</div>
            <h2 class="person-name">${escapeHtml(pName)}</h2>
            <div class="person-meta-chips">
              ${pRole ? `<span class="person-prof-pill">${escapeHtml(pRole)}</span>` : ""}
              ${worksChip}
            </div>
            ${pBirth ? `<div class="person-birth">${escapeHtml(pBirth)}</div>` : ""}
            ${loadingMsg ? `<div class="status-text" style="padding:4px 0">${escapeHtml(loadingMsg)}</div>` : ""}
            ${pBio ? `
              <div class="person-bio-wrap">
                <p id="person-bio-text" class="person-bio ${bioExpanded ? "" : "clamped"}">${escapeHtml(pBio)}</p>
                <button id="btn-more-person-bio" class="btn-more-desc" type="button">${bioExpanded ? "Voir moins" : "Voir plus"}</button>
              </div>` : ""}
          </div>
        </div>
      `;
    };

    const wirePersonBioToggle = (onToggle) => {
      const bioEl = personContent.querySelector("#person-bio-text");
      const btnMore = personContent.querySelector("#btn-more-person-bio");
      if (!bioEl || !btnMore) return;
      requestAnimationFrame(() => {
        const isClamped = bioEl.classList.contains("clamped");
        const needsToggle = !isClamped || (bioEl.scrollHeight > bioEl.clientHeight + 2) || (bioEl.textContent || "").length > 260;
        btnMore.classList.toggle("hidden", !needsToggle);
      });
      btnMore.addEventListener("click", () => {
        const nowClamped = bioEl.classList.toggle("clamped");
        btnMore.textContent = nowClamped ? "Voir plus" : "Voir moins";
        if (onToggle) onToggle(!nowClamped);
      });
    };

    personContent.innerHTML = buildPersonHeroHtml(person, 0, "Chargement de la filmographie complète et des sagas associées...", false);
    const prof = await fetchWebPersonDetail(person);
    let filter = "all";
    let bioExpanded = false;
    const renderPerson = () => {
      const db = prof.directorBuckets;
      const all = prof.filmography || [];
      if (db) {
        const sections = [
          { key: "features", title: "🎬 Longs-métrages", list: db.features },
          { key: "mediums", title: "🎞️ Moyens-métrages (30–59 min)", list: db.mediums },
          { key: "shorts", title: "📽️ Courts-métrages (< 30 min)", list: db.shorts },
          { key: "series", title: "📺 Séries & Mini-séries réalisés", list: db.series }
        ].filter(s => s.list.length > 0);
        const totalDir = db.features.length + db.mediums.length + db.shorts.length + db.series.length;
        const visSections = filter === "all" ? sections : sections.filter(s => s.key === filter);
        personContent.innerHTML = `
          ${buildPersonHeroHtml(prof, totalDir, "", bioExpanded)}
          <div style="padding:12px 18px 28px">
            <h3 class="section-heading" style="margin:6px 0 10px">Filmographie complète (${totalDir})</h3>
            ${sections.length > 1 ? `<div class="pill-row" id="person-filter-pills" style="margin-bottom:16px">
              <button type="button" class="pill-btn ${filter === "all" ? "active" : ""}" data-pf="all">Tout (${totalDir})</button>
              ${sections.map(s => `<button type="button" class="pill-btn ${filter === s.key ? "active" : ""}" data-pf="${s.key}">${escapeHtml(s.title.replace(/^[^\s]+\s/, ""))} (${s.list.length})</button>`).join("")}
            </div>` : ""}
            <div id="person-director-sections"></div>
            <div id="person-director-sagas"></div>
          </div>
        `;
        wirePersonBioToggle((exp) => { bioExpanded = exp; });
        personContent.querySelectorAll("[data-pf]").forEach(b => b.addEventListener("click", () => { filter = b.dataset.pf; renderPerson(); }));
        const secWrap = personContent.querySelector("#person-director-sections");
        if (secWrap) {
          if (!visSections.length) {
            secWrap.innerHTML = `<div class="status-text">Aucune œuvre répertoriée pour ce réalisateur.</div>`;
          } else {
            visSections.forEach(sec => {
              const blk = document.createElement("div");
              blk.className = "director-section-block";
              blk.innerHTML = `<h4 class="director-section-title">${escapeHtml(sec.title)} <span class="director-section-count">${sec.list.length}</span></h4><div class="poster-grid"></div>`;
              const grid = blk.querySelector(".poster-grid");
              sec.list.forEach(c => {
                const note = [c.year, formatRuntimeBadge(c.runtime)].filter(Boolean).join(" • ");
                grid.appendChild(createPosterCard(c.preview, { subnote: note }));
              });
              secWrap.appendChild(blk);
            });
          }
        }
        const sagasWrap = personContent.querySelector("#person-director-sagas");
        if (sagasWrap && db.sagas && db.sagas.length && filter === "all") {
          db.sagas.forEach(sg => {
            const blk = document.createElement("div");
            blk.className = "director-section-block";
            blk.innerHTML = `
              <h4 class="director-section-title">🔗 Saga associée : ${escapeHtml(sg.name)} <span class="director-section-count">${sg.items.length}</span></h4>
              <p class="director-saga-sub">Suggéré en lien avec « ${escapeHtml(sg.viaTitle)} » (autres films de la franchise)</p>
              <div class="poster-grid"></div>
            `;
            const grid = blk.querySelector(".poster-grid");
            sg.items.forEach(it => grid.appendChild(createPosterCard(it, { subnote: it.releaseInfo || "" })));
            sagasWrap.appendChild(blk);
          });
        }
        return;
      }

      const movC = all.filter(x => x.preview.type === "movie").length;
      const serC = all.filter(x => x.preview.type !== "movie").length;
      const vis = filter === "movie" ? all.filter(x => x.preview.type === "movie") : (filter === "series" ? all.filter(x => x.preview.type !== "movie") : all);
      personContent.innerHTML = `
        ${buildPersonHeroHtml(prof, all.length, "", bioExpanded)}
        <div style="padding:12px 18px 24px">
          <h3 class="section-heading" style="margin:6px 0 10px">Filmographie complète (${all.length})</h3>
          ${all.length ? `<div class="pill-row" id="person-filter-pills" style="margin-bottom:14px">
            <button type="button" class="pill-btn ${filter === "all" ? "active" : ""}" data-pf="all">Tout (${all.length})</button>
            <button type="button" class="pill-btn ${filter === "movie" ? "active" : ""}" data-pf="movie">Films (${movC})</button>
            <button type="button" class="pill-btn ${filter === "series" ? "active" : ""}" data-pf="series">Séries (${serC})</button>
          </div><div id="person-filmog-grid" class="poster-grid"></div>` : `<div class="status-text">Aucune œuvre répertoriée pour cette personnalité.</div>`}
        </div>
      `;
      wirePersonBioToggle((exp) => { bioExpanded = exp; });
      personContent.querySelectorAll("[data-pf]").forEach(b => b.addEventListener("click", () => { filter = b.dataset.pf; renderPerson(); }));
      const grid = personContent.querySelector("#person-filmog-grid");
      if (grid) {
        vis.forEach(c => {
          const note = [c.year, c.roleFr].filter(Boolean).join(" • ");
          grid.appendChild(createPosterCard(c.preview, { subnote: note }));
        });
      }
    };
    renderPerson();
  }

  // ==================== ALPHANÉMA (RÉPERTOIRE A-Z EXHAUSTIF DES RÉALISATEURS + RECHERCHE LIVE) ====================
  const ALPHANEMA_LETTERS = ["Tous", ..."ABCDEFGHIJKLMNOPQRSTUVWXYZ".split("")];
  let alphanemaDirectors = [];
  let alphanemaLoaded = false;
  let alphanemaActiveLetter = "A";
  let alphanemaQuery = "";
  let alphanemaRemoteHits = [];
  let alphanemaSearchTimer = null;

  function alphanemaSortKey(name) {
    return String(name || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().trim();
  }
  function alphanemaFirstLetter(name) {
    const sk = alphanemaSortKey(name);
    const m = sk.match(/[a-z]/);
    return m ? m[0].toUpperCase() : "#";
  }

  let alphanemaVisibleLimit = 300;
  function selectAlphanemaLetter(ltr, barEl, jumpIntoList = false) {
    alphanemaActiveLetter = ltr;
    alphanemaQuery = "";
    alphanemaRemoteHits = [];
    alphanemaVisibleLimit = 300;
    const inp = document.getElementById("alphanema-search-input");
    if (inp) inp.value = "";
    document.getElementById("btn-alphanema-clear")?.classList.add("hidden");
    barEl?.querySelectorAll(".alpha-btn").forEach(x => x.classList.toggle("active", x.dataset.letter === ltr));
    renderAlphanemaList();
    if (jumpIntoList) {
      const firstRow = document.querySelector("#alphanema-list .alpha-dir-row");
      if (firstRow) {
        try { firstRow.scrollIntoView({ behavior: "smooth", block: "center" }); } catch {}
        try { firstRow.focus({ preventScroll: true }); } catch {}
      }
    }
  }

  async function ensureAlphanemaLoaded() {
    const barEl = document.getElementById("alphanema-alpha-bar");
    const statusEl = document.getElementById("alphanema-status");
    const countEl = document.getElementById("alphanema-count");
    if (barEl && !barEl.childElementCount) {
      ALPHANEMA_LETTERS.forEach((ltr, idx) => {
        const b = document.createElement("button");
        b.type = "button";
        b.className = "alpha-btn" + (alphanemaActiveLetter === ltr ? " active" : "");
        b.dataset.letter = ltr;
        b.textContent = ltr;
        b.addEventListener("click", () => selectAlphanemaLetter(ltr, barEl, false));
        b.addEventListener("keydown", (ev) => {
          const allBtns = Array.from(barEl.querySelectorAll(".alpha-btn"));
          if (ev.key === "ArrowRight") {
            ev.preventDefault();
            const nxt = allBtns[Math.min(allBtns.length - 1, idx + 1)];
            if (nxt) { nxt.focus(); selectAlphanemaLetter(nxt.dataset.letter, barEl, false); }
          } else if (ev.key === "ArrowLeft") {
            ev.preventDefault();
            const prev = allBtns[Math.max(0, idx - 1)];
            if (prev) { prev.focus(); selectAlphanemaLetter(prev.dataset.letter, barEl, false); }
          } else if (ev.key === "ArrowDown") {
            ev.preventDefault();
            if (alphanemaActiveLetter !== ltr) selectAlphanemaLetter(ltr, barEl, true);
            else {
              const firstRow = document.querySelector("#alphanema-list .alpha-dir-row");
              if (firstRow) {
                try { firstRow.scrollIntoView({ behavior: "smooth", block: "center" }); } catch {}
                try { firstRow.focus({ preventScroll: true }); } catch {}
              }
            }
          }
        });
        barEl.appendChild(b);
      });
    }
    if (alphanemaLoaded) {
      renderAlphanemaList();
      return;
    }
    if (statusEl) statusEl.textContent = "Chargement du répertoire Alphanéma...";
    try {
      const data = await fetchJson(`./alphanema-directors.json?v=${APP_VERSION}`, 12000);
      const raw = Array.isArray(data?.directors) ? data.directors : [];
      alphanemaDirectors = raw.map(d => ({
        n: String(d.n || ""),
        t: Number(d.t) || 0,
        q: String(d.q || ""),
        s: Number(d.s) || 0,
        c: Number(d.c) || 0,
        _sk: alphanemaSortKey(d.n || ""),
        _ltr: alphanemaFirstLetter(d.n || "")
      })).filter(d => d.n);
      // Déjà trié par notoriété décroissante (du plus connu au plus méconnu), tie-break alphabétique
      alphanemaDirectors.sort((a, b) => (b.s - a.s) || a._sk.localeCompare(b._sk));
      alphanemaLoaded = true;
      if (countEl) countEl.textContent = `${alphanemaDirectors.length.toLocaleString("fr-FR")} réalisateurs vérifiés • Du plus connu au plus méconnu`;
    } catch {
      if (statusEl) statusEl.textContent = "Répertoire hors ligne — utilisez la recherche ci-dessus pour trouver n'importe quel réalisateur.";
    }
    renderAlphanemaList();
  }

  async function searchRemoteDirectorsForAlphanema(query) {
    const q = String(query || "").trim();
    if (q.length < 2) { alphanemaRemoteHits = []; return; }
    const out = [];
    const seenSk = new Set(alphanemaDirectors.map(d => d._sk));
    const key = (activeProfile()?.tmdbKey || "").trim();
    if (key) {
      try {
        const res = await fetchJson(`https://api.themoviedb.org/3/search/person?api_key=${encodeURIComponent(key)}&language=fr-FR&query=${encodeURIComponent(q)}`, 6500);
        for (const p of (res?.results || [])) {
          if (!p?.name || !p?.id) continue;
          const isDir = p.known_for_department === "Directing";
          if (!isDir) continue;
          const sk = alphanemaSortKey(p.name);
          if (seenSk.has(sk)) continue;
          seenSk.add(sk);
          out.push({ n: p.name, t: Number(p.id), q: "", s: Math.round((Number(p.popularity) || 1) * 10), _sk: sk, _ltr: alphanemaFirstLetter(p.name) });
        }
      } catch {}
    }
    try {
      const wb = await fetchJson(`https://www.wikidata.org/w/api.php?action=wbsearchentities&search=${encodeURIComponent(q)}&language=fr&uselang=fr&type=item&limit=8&format=json&origin=*`, 6000);
      for (const e of (wb?.search || [])) {
        const desc = String(e.description || "").toLowerCase();
        if (!/réalisat|cinéaste|director|filmmaker|metteur en scène/i.test(desc)) continue;
        const sk = alphanemaSortKey(e.label || "");
        if (!sk || seenSk.has(sk)) continue;
        seenSk.add(sk);
        out.push({ n: e.label, t: 0, q: e.id || "", s: 50, _sk: sk, _ltr: alphanemaFirstLetter(e.label) });
      }
    } catch {}
    if (alphanemaQuery.trim().toLowerCase() === q.toLowerCase()) {
      alphanemaRemoteHits = out;
      renderAlphanemaList();
    }
  }

  function renderAlphanemaList() {
    const listEl = document.getElementById("alphanema-list");
    const statusEl = document.getElementById("alphanema-status");
    if (!listEl) return;
    listEl.innerHTML = "";
    const qNorm = alphanemaSortKey(alphanemaQuery);
    let filtered;
    if (qNorm) {
      const localMatches = alphanemaDirectors.filter(d => d._sk.includes(qNorm));
      const merged = [...localMatches, ...alphanemaRemoteHits];
      merged.sort((a, b) => ((b.s || 0) - (a.s || 0)) || a._sk.localeCompare(b._sk));
      filtered = merged;
    } else if (alphanemaActiveLetter === "Tous") {
      filtered = alphanemaDirectors;
    } else {
      filtered = alphanemaDirectors.filter(d => d._ltr === alphanemaActiveLetter);
    }

    if (statusEl) {
      if (qNorm) statusEl.textContent = `${filtered.length} réalisateur(s) trouvé(s) pour « ${alphanemaQuery.trim()} » (du plus connu au plus méconnu)`;
      else if (alphanemaActiveLetter === "Tous") statusEl.textContent = `${filtered.length.toLocaleString("fr-FR")} réalisateurs • Classés du plus connu au plus méconnu`;
      else statusEl.textContent = `Lettre ${alphanemaActiveLetter} — ${filtered.length} réalisateur(s) • Du plus connu au plus méconnu`;
    }
    if (!filtered.length) {
      listEl.innerHTML = `<div class="status-text">Aucun réalisateur trouvé pour cette sélection.</div>`;
      return;
    }

    const visible = filtered.slice(0, alphanemaVisibleLimit);
    const sec = document.createElement("div");
    sec.className = "alpha-letter-group";
    const headLabel = qNorm ? `Résultats (${filtered.length})` : (alphanemaActiveLetter === "Tous" ? "Tous les réalisateurs (Notoriété ↓)" : `${alphanemaActiveLetter} — Du plus connu au plus méconnu`);
    sec.innerHTML = `<div class="alpha-letter-head">${escapeHtml(headLabel)}</div><div class="alpha-dir-grid"></div>`;
    const grid = sec.querySelector(".alpha-dir-grid");
    visible.forEach((d, idx) => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "alpha-dir-row";
      btn.setAttribute("role", "listitem");
      btn.textContent = d.n;
      btn.addEventListener("click", () => {
        openPersonOverlay({
          name: d.n,
          tmdbPersonId: d.t || null,
          wikidataId: d.q || null,
          roleFr: "Réalisateur",
          isDirectorMode: true
        }, btn);
      });
      btn.addEventListener("keydown", (ev) => {
        if (ev.key === "ArrowUp" && idx === 0) {
          ev.preventDefault();
          const activeAlpha = document.querySelector(`#alphanema-alpha-bar .alpha-btn[data-letter="${alphanemaActiveLetter}"]`) || document.querySelector("#alphanema-alpha-bar .alpha-btn");
          if (activeAlpha) {
            try { activeAlpha.scrollIntoView({ behavior: "smooth", block: "nearest", inline: "center" }); } catch {}
            activeAlpha.focus();
          }
        } else if (ev.key === "ArrowDown") {
          const allRows = Array.from(grid.querySelectorAll(".alpha-dir-row"));
          const next = allRows[idx + 1];
          if (next) {
            ev.preventDefault();
            try { next.scrollIntoView({ behavior: "smooth", block: "nearest" }); } catch {}
            next.focus();
          } else if (filtered.length > alphanemaVisibleLimit) {
            ev.preventDefault();
            alphanemaVisibleLimit += 300;
            renderAlphanemaList();
            const refreshed = document.querySelectorAll("#alphanema-list .alpha-dir-row")[idx + 1];
            if (refreshed) {
              try { refreshed.scrollIntoView({ behavior: "smooth", block: "nearest" }); } catch {}
              refreshed.focus();
            }
          }
        } else if (ev.key === "ArrowUp" && idx > 0) {
          const prev = grid.querySelectorAll(".alpha-dir-row")[idx - 1];
          if (prev) {
            ev.preventDefault();
            try { prev.scrollIntoView({ behavior: "smooth", block: "nearest" }); } catch {}
            prev.focus();
          }
        }
      });
      grid.appendChild(btn);
    });
    const frag = document.createDocumentFragment();
    frag.appendChild(sec);
    if (filtered.length > visible.length) {
      const moreBtn = document.createElement("button");
      moreBtn.type = "button";
      moreBtn.className = "btn-secondary";
      moreBtn.style.cssText = "margin:14px auto;display:block;padding:10px 22px;";
      moreBtn.textContent = `Afficher plus de réalisateurs (${visible.length} / ${filtered.length.toLocaleString("fr-FR")})`;
      moreBtn.addEventListener("click", () => {
        alphanemaVisibleLimit += 300;
        renderAlphanemaList();
      });
      frag.appendChild(moreBtn);
    }
    listEl.appendChild(frag);
  }

  const alphanemaSearchInput = document.getElementById("alphanema-search-input");
  const alphanemaClearBtn = document.getElementById("btn-alphanema-clear");
  if (alphanemaSearchInput) {
    alphanemaSearchInput.addEventListener("input", () => {
      alphanemaQuery = alphanemaSearchInput.value || "";
      alphanemaClearBtn?.classList.toggle("hidden", !alphanemaQuery.trim());
      alphanemaRemoteHits = [];
      renderAlphanemaList();
      clearTimeout(alphanemaSearchTimer);
      if (alphanemaQuery.trim().length >= 2) {
        alphanemaSearchTimer = setTimeout(() => searchRemoteDirectorsForAlphanema(alphanemaQuery), 320);
      }
    });
  }
  if (alphanemaClearBtn) {
    alphanemaClearBtn.addEventListener("click", () => {
      alphanemaQuery = "";
      alphanemaRemoteHits = [];
      if (alphanemaSearchInput) alphanemaSearchInput.value = "";
      alphanemaClearBtn.classList.add("hidden");
      renderAlphanemaList();
    });
  }

  const tvMazeEpisodesCache = new Map();
  async function fetchTvMazeSeasonMap(imdbId, seasonNum) {
    const cleanImdb = String(imdbId || "").split(":")[0].trim();
    if (!/^tt\d+$/i.test(cleanImdb)) return {};
    let allEps = tvMazeEpisodesCache.get(cleanImdb);
    if (!allEps) {
      try {
        const show = await fetchJson(`https://api.tvmaze.com/lookup/shows?imdb=${encodeURIComponent(cleanImdb)}`, 6500);
        if (show && show.id) {
          const eps = await fetchJson(`https://api.tvmaze.com/shows/${show.id}/episodes`, 7500);
          allEps = Array.isArray(eps) ? eps : [];
        } else {
          allEps = [];
        }
      } catch {
        allEps = [];
      }
      tvMazeEpisodesCache.set(cleanImdb, allEps);
    }
    const map = {};
    for (const ep of allEps) {
      if (Number(ep.season) !== Number(seasonNum)) continue;
      const num = Number(ep.number);
      if (!Number.isFinite(num) || num <= 0) continue;
      const rawOv = String(ep.summary || "").replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim();
      map[num] = {
        name: String(ep.name || "").trim(),
        overview: rawOv,
        still: ep.image?.original || ep.image?.medium || "",
        runtime: ep.runtime ? `${ep.runtime} min` : "",
        airDate: ep.airdate || ""
      };
    }
    return map;
  }

  async function fetchTmdbSeasonFrench(tmdbId, seasonNum, imdbId = "") {
    const prof = activeProfile();
    const key = (prof?.tmdbKey || "").trim();
    const cKey = `${tmdbId || imdbId || "x"}:${seasonNum}`;
    if (tmdbSeasonCache.has(cKey)) return tmdbSeasonCache.get(cKey);
    let map = {};
    if (key && tmdbId) {
      try {
        const data = await fetchJson(`https://api.themoviedb.org/3/tv/${tmdbId}/season/${seasonNum}?api_key=${encodeURIComponent(key)}&language=fr-FR`);
        for (const ep of (data.episodes || [])) {
          map[ep.episode_number] = {
            name: ep.name || "",
            overview: ep.overview || "",
            still: ep.still_path ? `https://image.tmdb.org/t/p/w500${ep.still_path}` : "",
            runtime: ep.runtime ? `${ep.runtime} min` : "",
            airDate: ep.air_date || ""
          };
        }
      } catch {}
    }
    // Secours gratuit sans clé API (TVMaze par IMDb, ex. Kaamelott tt0441059) pour garantir 100 % des titres d'épisodes !
    if (!Object.keys(map).length && imdbId) {
      map = await fetchTvMazeSeasonMap(imdbId, seasonNum);
    }
    if (Object.keys(map).length) tmdbSeasonCache.set(cKey, map);
    return map;
  }

  // ==================== ÉCRAN PROFILS ====================
  const profileScreen = document.getElementById("profile-screen");
  const appShell = document.getElementById("app-shell");
  const profileGrid = document.getElementById("profile-grid");
  const profileTitle = document.getElementById("profile-screen-title");
  const btnToggleManage = document.getElementById("btn-toggle-manage");
  const btnManageBottom = document.getElementById("btn-manage-bottom");

  // ==================== AVATARS PERSONNALISÉS (MÉDIATHÈQUE / URL) ====================
  const CUSTOM_AVATARS_KEY = "pinceflix_profile_avatars_v1";
  const CUSTOM_TMDB_KEY = "pinceflix_profile_tmdb_v1";
  function loadCustomTmdbMap() {
    try { return JSON.parse(localStorage.getItem(CUSTOM_TMDB_KEY) || "{}") || {}; } catch { return {}; }
  }
  function saveScopedTmdbForProfile(prof, tmdbKey) {
    if (!prof) return;
    const clean = String(tmdbKey || "").trim();
    prof.tmdbKey = clean;
    const map = loadCustomTmdbMap();
    if (clean) {
      map[prof.id] = clean;
      if (prof.nuvioProfileIndex != null) map[`nuvio_${prof.nuvioProfileIndex}`] = clean;
    } else {
      delete map[prof.id];
      if (prof.nuvioProfileIndex != null) delete map[`nuvio_${prof.nuvioProfileIndex}`];
    }
    try { localStorage.setItem(CUSTOM_TMDB_KEY, JSON.stringify(map)); } catch {}
  }
  function hydrateScopedTmdbKeys() {
    const map = loadCustomTmdbMap();
    state.profiles.forEach(p => {
      if (!p.tmdbKey) {
        const saved = map[p.id] || (p.nuvioProfileIndex != null ? map[`nuvio_${p.nuvioProfileIndex}`] : "");
        if (saved) p.tmdbKey = String(saved).trim();
      }
    });
  }
  hydrateScopedTmdbKeys();
  function loadCustomAvatarsMap() {
    try { return JSON.parse(localStorage.getItem(CUSTOM_AVATARS_KEY) || "{}") || {}; } catch { return {}; }
  }
  const WEB_AVATAR_META_KEY = "pinceflix_web_avatar_meta_v1";
  function getWebAvatarMeta(prof) {
    if (!prof) return { deleted: false, ts: 0 };
    const map = loadJSON(WEB_AVATAR_META_KEY, {});
    for (const k of profileTvKeys(prof)) {
      if (map[k] && typeof map[k] === "object") return { deleted: Boolean(map[k].deleted), ts: Number(map[k].ts) || 0 };
    }
    return { deleted: false, ts: 0 };
  }
  function setWebAvatarMeta(prof, deleted, ts = Date.now()) {
    if (!prof) return;
    const map = loadJSON(WEB_AVATAR_META_KEY, {});
    for (const k of profileTvKeys(prof)) map[k] = { deleted: Boolean(deleted), ts };
    try { localStorage.setItem(WEB_AVATAR_META_KEY, JSON.stringify(map)); } catch {}
  }

  function saveCustomAvatarForProfile(prof, imageSrc, markExplicit = false) {
    if (!prof) return;
    const clean = String(imageSrc || "").trim();
    prof.avatarImage = clean || "";
    const map = loadCustomAvatarsMap();
    if (clean) {
      map[prof.id] = clean;
      if (prof.nuvioProfileIndex != null) map[`nuvio_${prof.nuvioProfileIndex}`] = clean;
    } else {
      delete map[prof.id];
      if (prof.nuvioProfileIndex != null) delete map[`nuvio_${prof.nuvioProfileIndex}`];
    }
    try { localStorage.setItem(CUSTOM_AVATARS_KEY, JSON.stringify(map)); } catch {}
    if (markExplicit) setWebAvatarMeta(prof, !clean, Date.now());
  }
  function getProfileAvatarSrc(prof) {
    if (!prof) return "";
    if (prof.avatarImage && String(prof.avatarImage).trim()) return String(prof.avatarImage).trim();
    const map = loadCustomAvatarsMap();
    if (map[prof.id]) return map[prof.id];
    if (prof.nuvioProfileIndex != null && map[`nuvio_${prof.nuvioProfileIndex}`]) return map[`nuvio_${prof.nuvioProfileIndex}`];
    return "";
  }
  function renderAvatarInnerHtml(prof) {
    const src = getProfileAvatarSrc(prof);
    if (src) {
      return `<img class="avatar-photo-img" src="${escapeHtml(src)}" alt="" onerror="this.remove()" />`;
    }
    return smileySvg();
  }
  function compressImageFileToDataUrl(file, maxDim = 256) {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onerror = () => reject(new Error("Lecture image impossible"));
      reader.onload = () => {
        const img = new Image();
        img.onerror = () => reject(new Error("Format image non supporté"));
        img.onload = () => {
          const w = img.naturalWidth || img.width || 0;
          const h = img.naturalHeight || img.height || 0;
          if (!w || !h) return reject(new Error("Image vide"));
          const side = Math.min(w, h);
          const target = Math.min(side, maxDim);
          const sx = Math.floor((w - side) / 2);
          const sy = Math.floor((h - side) / 2);
          const canvas = document.createElement("canvas");
          canvas.width = target;
          canvas.height = target;
          const ctx = canvas.getContext("2d");
          ctx.drawImage(img, sx, sy, side, side, 0, 0, target, target);
          resolve(canvas.toDataURL("image/jpeg", 0.84));
        };
        img.src = String(reader.result || "");
      };
      reader.readAsDataURL(file);
    });
  }

  function isLikelyWebTvManifestUrl(u) {
    const low = String(u || "").toLowerCase();
    return /iptv|\btv\b|m3u|xtream|live|tnt|freebox/.test(low);
  }

  function getAvailableWebCatalogSources() {
    const out = [];
    const seen = new Set();
    const streamProf = state.profiles.find(p => !isProfileTvMode(p) && (p.manifestUrl || "").trim())
      || state.profiles.find(p => (p.manifestUrl || "").trim());
    if (streamProf) {
      const nonTvExtras = (streamProf.extraManifestUrls || []).filter(u => !isLikelyWebTvManifestUrl(u));
      out.push({
        id: "streaming_main",
        label: "Streaming complet (Films & Séries)",
        subtitle: `Catalogue principal (${streamProf.name})`,
        manifestUrl: streamProf.manifestUrl,
        extraUrls: nonTvExtras,
        isTvSource: false
      });
      seen.add(streamProf.manifestUrl.trim().toLowerCase());
    }
    const tvProf = state.profiles.find(p => isProfileTvMode(p) && (p.manifestUrl || "").trim());
    if (tvProf) {
      out.push({
        id: "tv_live_main",
        label: "Chaînes TV en direct (Mode TV Freebox)",
        subtitle: `Catalogue TV (${tvProf.name})`,
        manifestUrl: tvProf.manifestUrl,
        extraUrls: tvProf.extraManifestUrls || [],
        isTvSource: true
      });
      seen.add(tvProf.manifestUrl.trim().toLowerCase());
    } else {
      const tvExtra = state.profiles.flatMap(p => p.extraManifestUrls || []).find(isLikelyWebTvManifestUrl);
      if (tvExtra) {
        out.push({
          id: "tv_live_main",
          label: "Chaînes TV en direct (Mode TV Freebox)",
          subtitle: "Source TV détectée",
          manifestUrl: tvExtra,
          extraUrls: [tvExtra],
          isTvSource: true
        });
        seen.add(tvExtra.trim().toLowerCase());
      }
    }
    let idx = 1;
    for (const p of state.profiles) {
      for (const raw of [p.manifestUrl, ...(p.extraManifestUrls || [])]) {
        const clean = String(raw || "").trim();
        if (!clean || seen.has(clean.toLowerCase())) continue;
        seen.add(clean.toLowerCase());
        let host = `Source #${idx}`;
        try { host = new URL(clean).host || host; } catch {}
        const tvLike = isLikelyWebTvManifestUrl(clean);
        out.push({
          id: `extra_${idx++}`,
          label: tvLike ? `Source TV (${host})` : `Catalogue additionnel (${host})`,
          subtitle: `Issu du profil ${p.name}`,
          manifestUrl: clean,
          extraUrls: [clean],
          isTvSource: tvLike
        });
      }
    }
    return out;
  }

  const WEB_DELETED_EXTRA_PROFS_KEY = "pf_deleted_extra_profile_ids_v1";
  function getDeletedWebExtraProfileIds() {
    return new Set(loadJSON(WEB_DELETED_EXTRA_PROFS_KEY, []));
  }
  function saveDeletedWebExtraProfileIds(setObj) {
    try { localStorage.setItem(WEB_DELETED_EXTRA_PROFS_KEY, JSON.stringify(Array.from(setObj))); } catch {}
  }
  function pushWebPrimaryExtraProfilesSync() {
    const primary = state.profiles.find(p => p.nuvioProfileIndex === 1);
    if (primary) schedulePushWebProfileConfig(primary, true);
  }

  function focusActiveProfileTile() {
    requestAnimationFrame(() => {
      const target = profileGrid.querySelector(".profile-tile.is-active-profile")
        || profileGrid.querySelector(".profile-tile");
      if (target) {
        try { target.scrollIntoView({ inline: "center", block: "nearest" }); } catch {}
        try { target.focus({ preventScroll: true }); } catch { try { target.focus(); } catch {} }
      }
    });
  }

  function renderProfileScreen(force = false) {
    const hasProfiles = state.profiles.length > 0;
    profileTitle.textContent = !hasProfiles ? "Bienvenue sur Pinceflix" : (state.manageMode ? "Gérer les profils" : "Qui est-ce ?");
    btnToggleManage.textContent = state.manageMode ? "Terminé" : "Modifier";
    btnToggleManage.setAttribute("aria-pressed", String(state.manageMode));
    btnToggleManage.classList.toggle("hidden", !hasProfiles);
    btnManageBottom.textContent = state.manageMode ? "Terminé" : "Gérer les profils";
    btnManageBottom.classList.toggle("hidden", !hasProfiles);
    document.getElementById("btn-add-profile-bottom")?.classList.toggle("hidden", !hasProfiles);

    // Diff léger : évite de détruire et recréer le DOM pendant que l'utilisateur clique un profil (synchro Nuvio en arrière-plan)
    const renderSig = JSON.stringify([
      state.manageMode,
      state.activeId,
      state.profiles.map(p => [
        p.id,
        p.name,
        p.color || "#b91c1c",
        getProfileAvatarSrc(p),
        isProfileTvMode(p),
        isProfileKidsMode(p)
      ])
    ]);
    if (!force && profileGrid.dataset.renderSig === renderSig && profileGrid.children.length > 0) {
      return;
    }
    profileGrid.dataset.renderSig = renderSig;

    const frag = document.createDocumentFragment();
    state.profiles.forEach(prof => {
      const btn = document.createElement("button");
      btn.type = "button";
      const isLastActive = prof.id === state.activeId;
      btn.className = "profile-tile" + (isLastActive ? " is-active-profile" : "");
      btn.dataset.profileId = prof.id;
      btn.setAttribute("role", "listitem");
      const tvMode = isProfileTvMode(prof);
      const kidsMode = isProfileKidsMode(prof);
      btn.setAttribute("aria-label", state.manageMode ? `Modifier le profil ${prof.name}` : `Ouvrir le profil ${prof.name}${tvMode ? " (Mode TV en direct)" : ""}${kidsMode ? " (Mode Enfant)" : ""}`);
      btn.innerHTML = `
        <div class="avatar-box" style="background:${prof.color || "#b91c1c"}">
          ${renderAvatarInnerHtml(prof)}
          ${tvMode ? '<span class="profile-tv-badge" aria-hidden="true">TV</span>' : ""}
          ${kidsMode ? '<span class="profile-kids-badge" aria-hidden="true">ENFANT</span>' : ""}
          ${state.manageMode ? '<div class="avatar-edit-overlay" aria-hidden="true">✎</div>' : ""}
        </div>
        <span class="profile-name">${escapeHtml(prof.name)}</span>
      `;
      btn.addEventListener("click", () => {
        if (state.manageMode) openProfileModal(prof);
        else selectProfile(prof.id);
      });
      frag.appendChild(btn);
    });

    // Tuile « + Ajouter » accessible à droite des profils une fois le compte Nuvio connecté (création illimitée avec choix des catalogues)
    if (hasProfiles) {
      const addBtn = document.createElement("button");
      addBtn.type = "button";
      addBtn.className = "profile-tile";
      addBtn.setAttribute("aria-label", "Ajouter un nouveau profil");
      addBtn.innerHTML = `
        <div class="avatar-box avatar-add" aria-hidden="true">+</div>
        <span class="profile-name">Ajouter</span>
      `;
      addBtn.addEventListener("click", () => openProfileModal(null));
      frag.appendChild(addBtn);
    } else {
      const welcomeNote = document.createElement("div");
      welcomeNote.className = "status-text";
      welcomeNote.style.cssText = "max-width:460px;text-align:center;font-size:0.95rem;line-height:1.5;color:rgba(255,255,255,0.78);padding:8px 16px;";
      welcomeNote.textContent = "Connectez votre compte Nuvio par QR Code (recommandé) ou par e-mail et mot de passe pour retrouver instantanément tous vos profils, catalogues, réglages et votre historique.";
      frag.appendChild(welcomeNote);
    }

    profileGrid.innerHTML = "";
    profileGrid.appendChild(frag);
  }

  function showProfileScreen(manage = false) {
    state.manageMode = manage;
    appShell.classList.add("hidden");
    profileScreen.classList.remove("hidden");
    renderProfileScreen();
    focusActiveProfileTile();
  }

  btnToggleManage.addEventListener("click", () => { state.manageMode = !state.manageMode; renderProfileScreen(); focusActiveProfileTile(); });
  btnManageBottom.addEventListener("click", () => { state.manageMode = !state.manageMode; renderProfileScreen(); focusActiveProfileTile(); });
  document.getElementById("btn-add-profile-bottom")?.addEventListener("click", () => openProfileModal(null));

  // ==================== MODAL PROFIL ====================
  const profileModal = document.getElementById("profile-modal");
  const modalTitle = document.getElementById("modal-title");
  const inputProfName = document.getElementById("input-prof-name");
  const inputProfTmdb = document.getElementById("input-prof-tmdb");
  const colorPicker = document.getElementById("color-picker");
  const btnDeleteProfile = document.getElementById("btn-delete-profile");
  const modalAvatarPreview = document.getElementById("modal-avatar-preview");
  const inputProfPhoto = document.getElementById("input-prof-photo");
  const btnPickProfPhoto = document.getElementById("btn-pick-prof-photo");
  const btnClearProfPhoto = document.getElementById("btn-clear-prof-photo");
  const inputProfAvatarUrl = document.getElementById("input-prof-avatar-url");

  function refreshModalAvatarPreview() {
    if (!modalAvatarPreview) return;
    modalAvatarPreview.style.background = state.selectedColor || "#b91c1c";
    const img = String(state.selectedAvatarImage || "").trim();
    modalAvatarPreview.innerHTML = img
      ? `<img class="avatar-photo-img" src="${escapeHtml(img)}" alt="" onerror="this.remove()" />`
      : smileySvg();
    btnClearProfPhoto?.classList.toggle("hidden", !img);
  }

  function renderColorPicker() {
    colorPicker.innerHTML = "";
    AVATAR_COLORS.forEach(c => {
      const b = document.createElement("button");
      b.type = "button";
      b.className = "color-swatch" + (state.selectedColor === c.bg ? " selected" : "");
      b.style.background = c.bg;
      b.setAttribute("aria-label", c.label);
      b.addEventListener("click", () => { state.selectedColor = c.bg; renderColorPicker(); refreshModalAvatarPreview(); });
      colorPicker.appendChild(b);
    });
  }

  btnPickProfPhoto?.addEventListener("click", () => inputProfPhoto?.click());
  inputProfPhoto?.addEventListener("change", async (ev) => {
    const file = ev.target.files?.[0];
    ev.target.value = "";
    if (!file) return;
    try {
      const dataUrl = await compressImageFileToDataUrl(file, 256);
      state.selectedAvatarImage = dataUrl;
      if (inputProfAvatarUrl) inputProfAvatarUrl.value = "";
      refreshModalAvatarPreview();
    } catch (e) {
      alert("Impossible d'importer cette image : " + (e?.message || e));
    }
  });
  btnClearProfPhoto?.addEventListener("click", () => {
    state.selectedAvatarImage = "";
    if (inputProfAvatarUrl) inputProfAvatarUrl.value = "";
    refreshModalAvatarPreview();
  });
  inputProfAvatarUrl?.addEventListener("input", () => {
    const val = inputProfAvatarUrl.value.trim();
    if (val) {
      state.selectedAvatarImage = val;
      refreshModalAvatarPreview();
    } else if (!String(state.selectedAvatarImage || "").startsWith("data:")) {
      state.selectedAvatarImage = "";
      refreshModalAvatarPreview();
    }
  });

  const modalSourcesWrap = document.getElementById("modal-sources-wrap");
  const modalSourcesList = document.getElementById("modal-sources-list");
  const modalKidsWrap = document.getElementById("modal-kids-wrap");
  const inputProfKids = document.getElementById("input-prof-kids");
  const modalNuvioNeeded = document.getElementById("modal-nuvio-needed");
  let modalCurrentSources = [];

  function syncModalKidsVisibility() {
    if (!modalKidsWrap) return;
    const checkedIds = new Set(Array.from(modalSourcesList?.querySelectorAll("input[type='checkbox']:checked") || []).map(el => el.dataset.srcId));
    const chosen = modalCurrentSources.filter(s => checkedIds.has(s.id));
    const tvOnly = chosen.length > 0 && chosen.every(s => s.isTvSource);
    modalKidsWrap.classList.toggle("hidden", tvOnly || !modalCurrentSources.length);
  }

  function openProfileModal(prof) {
    state.editingProfileId = prof ? prof.id : null;
    modalTitle.textContent = prof ? "Modifier le profil" : "Ajouter un profil";
    inputProfName.value = prof ? prof.name : "";
    inputProfTmdb.value = prof ? (prof.tmdbKey || "") : "";
    state.selectedColor = prof ? (prof.color || AVATAR_COLORS[0].bg) : AVATAR_COLORS[state.profiles.length % AVATAR_COLORS.length].bg;
    const existingImg = prof ? getProfileAvatarSrc(prof) : "";
    state.selectedAvatarImage = existingImg;
    if (inputProfAvatarUrl) inputProfAvatarUrl.value = existingImg.startsWith("data:") ? "" : existingImg;
    if (inputProfKids) inputProfKids.checked = prof ? isProfileKidsMode(prof) : false;

    modalCurrentSources = getAvailableWebCatalogSources();
    if (modalSourcesWrap && modalSourcesList) {
      modalSourcesList.innerHTML = "";
      if (modalCurrentSources.length) {
        modalSourcesWrap.classList.remove("hidden");
        modalNuvioNeeded?.classList.add("hidden");
        const profIsTv = prof ? isProfileTvMode(prof) : false;
        const profUrls = new Set(prof ? [prof.manifestUrl, ...(prof.extraManifestUrls || [])].map(u => String(u || "").trim().toLowerCase()) : []);
        let prechecked = new Set();
        if (prof) {
          modalCurrentSources.forEach(s => {
            if (profIsTv ? s.isTvSource : (!s.isTvSource && profUrls.has(s.manifestUrl.trim().toLowerCase()))) {
              prechecked.add(s.id);
            }
          });
          if (!prechecked.size) {
            const fb = modalCurrentSources.find(s => s.isTvSource === profIsTv);
            if (fb) prechecked.add(fb.id);
          }
        } else {
          const defSrc = modalCurrentSources.find(s => !s.isTvSource) || modalCurrentSources[0];
          if (defSrc) prechecked.add(defSrc.id);
        }
        modalCurrentSources.forEach(src => {
          const lbl = document.createElement("label");
          lbl.className = "modal-source-row";
          lbl.innerHTML = `<span>${escapeHtml(src.label)}<small>${escapeHtml(src.subtitle)}</small></span><input type="checkbox" data-src-id="${escapeHtml(src.id)}" ${prechecked.has(src.id) ? "checked" : ""} />`;
          lbl.querySelector("input")?.addEventListener("change", syncModalKidsVisibility);
          modalSourcesList.appendChild(lbl);
        });
      } else {
        modalSourcesWrap.classList.add("hidden");
        modalNuvioNeeded?.classList.remove("hidden");
      }
    }
    syncModalKidsVisibility();
    btnDeleteProfile.classList.toggle("hidden", !prof);
    renderColorPicker();
    refreshModalAvatarPreview();
    profileModal.classList.remove("hidden");
    inputProfName.focus();
  }

  document.getElementById("btn-cancel-profile").addEventListener("click", () => {
    profileModal.classList.add("hidden");
    focusActiveProfileTile();
  });

  document.getElementById("btn-save-profile").addEventListener("click", () => {
    const checkedIds = new Set(Array.from(modalSourcesList?.querySelectorAll("input[type='checkbox']:checked") || []).map(el => el.dataset.srcId));
    const chosen = modalCurrentSources.filter(s => checkedIds.has(s.id));
    const primarySrc = chosen.find(s => !s.isTvSource) || chosen[0] || null;
    const editingExisting = state.editingProfileId ? state.profiles.find(x => x.id === state.editingProfileId) : null;
    const finalUrl = primarySrc?.manifestUrl || editingExisting?.manifestUrl || "";
    if (!finalUrl) {
      alert("Connectez d'abord votre compte Nuvio (QR Code ou e-mail) pour activer vos catalogues.");
      return;
    }
    const extraSet = new Set();
    chosen.forEach(s => {
      if (s.manifestUrl) extraSet.add(s.manifestUrl);
      (s.extraUrls || []).forEach(u => { if (u) extraSet.add(u); });
    });
    extraSet.delete(finalUrl);
    const extraManifestUrls = Array.from(extraSet);

    const tvOnly = chosen.length > 0 && chosen.every(s => s.isTvSource);
    const kidsFlag = tvOnly ? false : Boolean(inputProfKids?.checked);
    const fallbackName = tvOnly ? "TV" : (kidsFlag ? "Enfant" : `Profil ${state.profiles.length + 1}`);
    const name = inputProfName.value.trim() || fallbackName;
    const tmdbKey = inputProfTmdb.value.trim();
    const avatarImage = String(state.selectedAvatarImage || "").trim();

    if (editingExisting) {
      editingExisting.name = name;
      editingExisting.manifestUrl = finalUrl;
      editingExisting.extraManifestUrls = extraManifestUrls;
      editingExisting.color = state.selectedColor;
      setProfileTvMode(editingExisting, tvOnly, false);
      setProfileKidsMode(editingExisting, kidsFlag, false);
      saveScopedTmdbForProfile(editingExisting, tmdbKey);
      saveCustomAvatarForProfile(editingExisting, avatarImage, true);
      if (editingExisting.nuvioProfileIndex != null) schedulePushWebProfileConfig(editingExisting, true);
      else pushWebPrimaryExtraProfilesSync();
      saveState();
      profileModal.classList.add("hidden");
      renderProfileScreen();
      updateActiveAvatarBtn();
      if (state.activeId === editingExisting.id && !appShell.classList.contains("hidden")) loadHome();
    } else {
      const id = (typeof crypto !== "undefined" && crypto.randomUUID) ? crypto.randomUUID() : ("prof_" + Date.now());
      const newProf = {
        id, name, manifestUrl: finalUrl, extraManifestUrls, tmdbKey,
        color: state.selectedColor, avatarImage, isTvMode: tvOnly, isKidsMode: kidsFlag,
        nuvioProfileIndex: null
      };
      state.profiles.push(newProf);
      setProfileTvMode(newProf, tvOnly, false);
      setProfileKidsMode(newProf, kidsFlag, false);
      saveScopedTmdbForProfile(newProf, tmdbKey);
      saveCustomAvatarForProfile(newProf, avatarImage);
      state.activeId = id;
      saveState();
      pushWebPrimaryExtraProfilesSync();
      profileModal.classList.add("hidden");
      selectProfile(id);
    }
  });

  btnDeleteProfile.addEventListener("click", () => {
    if (!state.editingProfileId) return;
    const target = state.profiles.find(x => x.id === state.editingProfileId);
    state.profiles = state.profiles.filter(x => x.id !== state.editingProfileId);
    if (target && target.nuvioProfileIndex == null) {
      const del = getDeletedWebExtraProfileIds();
      del.add(target.id);
      saveDeletedWebExtraProfileIds(del);
      pushWebPrimaryExtraProfilesSync();
    }
    if (state.activeId === state.editingProfileId) {
      state.activeId = state.profiles[0] ? state.profiles[0].id : null;
    }
    saveState();
    profileModal.classList.add("hidden");
    renderProfileScreen();
    focusActiveProfileTile();
  });

  // ==================== NAVIGATION & CHARGEMENT PARALLÈLE ====================
  function profileVoiceKey(pid = state.activeId) {
    return `pinceflix_voice_st_${pid || "default"}`;
  }
  function loadProfileVoicePref(pid = state.activeId) {
    const raw = localStorage.getItem(profileVoiceKey(pid));
    if (raw === "0" || raw === "false") return false;
    if (raw === "1" || raw === "true") return true;
    return state.settings.autoRead !== false;
  }
  function saveProfileVoicePref(enabled, pid = state.activeId) {
    const val = Boolean(enabled);
    localStorage.setItem(profileVoiceKey(pid), val ? "1" : "0");
    state.settings.autoRead = val;
    saveState();
  }

  async function selectProfile(id, opts = {}) {
    const switched = state.activeId !== id;
    state.activeId = id;
    const targetProf = state.profiles.find(x => x.id === id) || state.profiles[0] || null;
    // Charge TOUS les réglages propres à ce profil (langue VF/VOSTFR, préférences par titre, voix HD, sous-titres, veille, affiches…)
    loadScopedSettingsForProfile(targetProf);
    if (typeof syncAllSettingsControlsFromState === "function") syncAllSettingsControlsFromState();
    if (switched) {
      const scopedHist = loadScopedHistoryForProfile(targetProf);
      if (Array.isArray(scopedHist)) {
        state.history = deduplicateWebHistory(scopedHist).slice(0, 25);
      } else if (loadNuvioSession()) {
        state.history = [];
      }
      if (loadNuvioSession()) state.favs = [];
    } else if (!state.history.length) {
      const scopedHist = loadScopedHistoryForProfile(targetProf);
      if (Array.isArray(scopedHist) && scopedHist.length) {
        state.history = deduplicateWebHistory(scopedHist).slice(0, 25);
      }
    }
    if (targetProf) {
      lastWebSavedSettingsSig = JSON.stringify([targetProf.id, state.settings, state.titleLangPrefs, state.titleAdPrefs, targetProf.tmdbKey || "", targetProf.avatarImage || ""]);
    }
    saveState(false);
    resetWebActivity();
    if (Number(state.settings.screensaverDelaySeconds ?? 300) <= 0) closeWebScreensaver();
    profileScreen.classList.add("hidden");
    appShell.classList.remove("hidden");
    updateActiveAvatarBtn();
    applyProfileUiMode();
    switchTab("home");
    wakeCloudGateway(false);
    if (state.settings.playIntro) runIntro();
    const homePromise = loadHome();
    if (!opts.skipAutoSync && loadNuvioSession()) {
      setTimeout(() => { nuvioSyncAll(false).catch(() => {}); }, 250);
    }
    await homePromise;
  }

  function applyProfileUiMode() {
    const p = activeProfile();
    const tv = isProfileTvMode(p);
    document.body.classList.toggle("is-tv-mode", tv);

    const setLabel = (tab, label) => {
      document.querySelectorAll(`.nav-btn[data-tab="${tab}"]`).forEach(btn => {
        const sp = btn.querySelector("span");
        if (sp) sp.textContent = label;
        else btn.textContent = label;
      });
    };
    setLabel("home", tv ? "TV en direct" : "Accueil");
    setLabel("mylist", tv ? "Favoris TV" : "Ma liste");
    setLabel("search", tv ? "Chaînes" : "Recherche");

    document.querySelectorAll('.nav-btn[data-tab="random"], .nav-btn[data-tab="cinechat"], .nav-btn[data-tab="calendar"], .nav-btn[data-tab="alphanema"]').forEach(btn => {
      btn.classList.toggle("hidden", tv);
    });

    const searchInput = document.getElementById("search-input");
    if (searchInput) {
      searchInput.placeholder = tv
        ? "Rechercher une chaîne TV (ex. TF1, Canal+, beIN, M6...)"
        : "Rechercher un film, une série ou un ID tt...";
    }
    const myListH = document.getElementById("mylist-tab-heading");
    if (myListH) myListH.textContent = tv ? "Favoris TV" : "Ma liste";
    const setMyListH = document.getElementById("settings-mylist-heading");
    if (setMyListH) setMyListH.textContent = tv ? "Chaînes favorites" : "Ma liste";

    const tvToggle = document.getElementById("set-profile-tv-mode");
    if (tvToggle) tvToggle.checked = tv;
    const kidsToggle = document.getElementById("set-profile-kids-mode");
    if (kidsToggle) kidsToggle.checked = isProfileKidsMode(p);
  }

  function updateActiveAvatarBtn() {
    const p = activeProfile();
    const btn = document.getElementById("btn-switch-profile");
    if (!p) return;
    btn.style.background = "";
    btn.innerHTML = `<span class="active-avatar-circle" style="background:${escapeHtml(p.color || "#b91c1c")}">${renderAvatarInnerHtml(p)}</span><span class="active-avatar-name">${escapeHtml(p.name || "Profil")}</span>`;
    const tv = isProfileTvMode(p);
    const kids = isProfileKidsMode(p);
    btn.setAttribute("aria-label", `Profil actif : ${p.name}${tv ? " (Mode TV en direct)" : ""}${kids ? " (Mode Enfant)" : ""}. Appuyer pour changer de profil`);
    const modeInfo = tv ? "📺 Mode TV Freebox" : (kids ? "🧸 Mode Enfant (Jeunesse)" : (p.tmdbKey ? "TMDB FR activé" : "Mode Streaming"));
    document.getElementById("settings-profile-info").textContent = `Profil actif : ${p.name} • ${modeInfo} • Réglages propres à ce profil`;

    const setPrev = document.getElementById("settings-avatar-preview");
    const setName = document.getElementById("settings-avatar-name");
    const setRem = document.getElementById("btn-settings-remove-photo");
    if (setPrev) {
      setPrev.style.background = p.color || "#b91c1c";
      setPrev.innerHTML = renderAvatarInnerHtml(p);
    }
    if (setName) setName.textContent = p.name;
    if (setRem) setRem.classList.toggle("hidden", !getProfileAvatarSrc(p));

    const tmdbIn = document.getElementById("set-profile-tmdb");
    const tmdbLbl = document.getElementById("set-profile-tmdb-label");
    const tmdbClear = document.getElementById("btn-clear-profile-tmdb");
    const tmdbStatus = document.getElementById("settings-tmdb-status");
    if (tmdbIn) tmdbIn.value = p.tmdbKey || "";
    if (tmdbLbl) tmdbLbl.textContent = `Clé API TMDB de « ${p.name} » (isolée à ce profil)`;
    if (tmdbClear) tmdbClear.classList.toggle("hidden", !(p.tmdbKey && p.tmdbKey.trim()));
    if (tmdbStatus) tmdbStatus.textContent = "";
  }

  document.getElementById("btn-save-profile-tmdb")?.addEventListener("click", () => {
    const p = activeProfile();
    if (!p) return;
    const val = (document.getElementById("set-profile-tmdb")?.value || "").trim();
    saveScopedTmdbForProfile(p, val);
    saveState();
    updateActiveAvatarBtn();
    const st = document.getElementById("settings-tmdb-status");
    if (st) st.textContent = val ? `✅ Clé TMDB enregistrée uniquement pour « ${p.name} ».` : `Clé TMDB effacée pour « ${p.name} ».`;
  });
  document.getElementById("btn-clear-profile-tmdb")?.addEventListener("click", () => {
    const p = activeProfile();
    if (!p) return;
    saveScopedTmdbForProfile(p, "");
    saveState();
    updateActiveAvatarBtn();
    const st = document.getElementById("settings-tmdb-status");
    if (st) st.textContent = `Clé TMDB supprimée de « ${p.name} ».`;
  });

  document.getElementById("btn-settings-pick-photo")?.addEventListener("click", () => {
    document.getElementById("input-settings-photo")?.click();
  });
  document.getElementById("input-settings-photo")?.addEventListener("change", async (ev) => {
    const file = ev.target.files?.[0];
    ev.target.value = "";
    const p = activeProfile();
    if (!file || !p) return;
    const statusEl = document.getElementById("settings-avatar-status");
    try {
      const dataUrl = await compressImageFileToDataUrl(file, 256);
      saveCustomAvatarForProfile(p, dataUrl, true);
      saveState(false);
      schedulePushWebProfileConfig(p, true);
      updateActiveAvatarBtn();
      renderProfileScreen();
      if (statusEl) statusEl.textContent = `✅ Photo de profil enregistrée et synchronisée pour ${p.name} !`;
    } catch (e) {
      if (statusEl) statusEl.textContent = "❌ Impossible de lire cette image.";
    }
  });
  document.getElementById("btn-settings-save-avatar-url")?.addEventListener("click", () => {
    const p = activeProfile();
    if (!p) return;
    const inp = document.getElementById("input-settings-avatar-url");
    const val = (inp?.value || "").trim();
    const statusEl = document.getElementById("settings-avatar-status");
    if (!val || !/^https?:\/\//i.test(val)) {
      if (statusEl) statusEl.textContent = "Entrez un lien URL d'image valide (https://...).";
      return;
    }
    saveCustomAvatarForProfile(p, val, true);
    saveState(false);
    schedulePushWebProfileConfig(p, true);
    updateActiveAvatarBtn();
    renderProfileScreen();
    if (inp) inp.value = "";
    if (statusEl) statusEl.textContent = `✅ Photo URL enregistrée et synchronisée pour ${p.name} !`;
  });
  document.getElementById("btn-settings-remove-photo")?.addEventListener("click", () => {
    const p = activeProfile();
    if (!p) return;
    saveCustomAvatarForProfile(p, "", true);
    saveState(false);
    schedulePushWebProfileConfig(p, true);
    updateActiveAvatarBtn();
    renderProfileScreen();
    const statusEl = document.getElementById("settings-avatar-status");
    if (statusEl) statusEl.textContent = "Photo supprimée et synchronisée (icône couleur rétablie).";
  });

  document.getElementById("btn-switch-profile").addEventListener("click", () => showProfileScreen(false));
  document.getElementById("btn-open-profiles").addEventListener("click", () => showProfileScreen(false));

  function switchTab(tab) {
    document.querySelectorAll(".tab-panel").forEach(el => el.classList.add("hidden"));
    const target = document.getElementById("tab-" + tab);
    if (target) target.classList.remove("hidden");
    document.querySelectorAll(".nav-btn").forEach(b => {
      const isCur = b.dataset.tab === tab;
      b.classList.toggle("active", isCur);
      if (isCur) b.setAttribute("aria-current", "page");
      else b.removeAttribute("aria-current");
    });
    if (tab === "settings" || tab === "mylist") renderMyList();
    if (tab === "calendar") loadWebCalendar(false);
    if (tab === "alphanema") ensureAlphanemaLoaded();
    if (tab !== "cinechat") stopCinephileSpeech();
    if (tab === "cinechat") syncCinechatAutoVoiceUi();
    if (tab === "random" && !document.querySelector("#random-stage .random-card")) {
      rollRandom();
    }
    if (tab === "home") startHeroAutoSlide();
    else stopHeroAutoSlide();
  }

  document.querySelectorAll(".nav-btn").forEach(btn => btn.addEventListener("click", () => switchTab(btn.dataset.tab)));

  // Cache mémoire + dé-duplication des requêtes en vol pour accélérer radicalement la Web App
  const webJsonCache = new Map();
  const webJsonInFlight = new Map();

  async function fetchJson(url, timeoutMs = 14000, cacheTtlMs = 180000) {
    const canCache = cacheTtlMs > 0 && !String(url).includes("/stream/");
    if (canCache) {
      const cached = webJsonCache.get(url);
      if (cached && cached.exp > Date.now()) return cached.data;
      if (webJsonInFlight.has(url)) return webJsonInFlight.get(url);
    }
    const run = (async () => {
      const ctrl = new AbortController();
      const t = setTimeout(() => { try { ctrl.abort(); } catch {} }, timeoutMs);
      try {
        const r = await fetch(url, { signal: ctrl.signal });
        if (!r.ok) throw new Error(`HTTP ${r.status}`);
        const data = await r.json();
        if (canCache) {
          if (webJsonCache.size > 260) {
            const firstKey = webJsonCache.keys().next().value;
            if (firstKey) webJsonCache.delete(firstKey);
          }
          webJsonCache.set(url, { data, exp: Date.now() + cacheTtlMs });
        }
        return data;
      } finally {
        clearTimeout(t);
        webJsonInFlight.delete(url);
      }
    })();
    if (canCache) webJsonInFlight.set(url, run);
    return run;
  }

  async function runWithConcurrency(items, limit, worker) {
    const results = new Array(items.length);
    let idx = 0;
    const workers = Array.from({ length: Math.min(limit, items.length) }, async () => {
      while (idx < items.length) {
        const cur = idx++;
        try {
          results[cur] = { status: "fulfilled", value: await worker(items[cur], cur) };
        } catch (err) {
          results[cur] = { status: "rejected", reason: err };
        }
      }
    });
    await Promise.all(workers);
    return results;
  }

  function optimizeWebPosterUrl(url) {
    const s = String(url || "").trim();
    if (!s) return "";
    // Réduit w500/original -> w342 pour les vignettes : 3x moins de RAM GPU sur iPhone/iPad, chargement instantané
    if (s.includes("image.tmdb.org/t/p/")) {
      return s.replace(/\/t\/p\/(original|w780|w500)\//i, "/t/p/w342/");
    }
    return s;
  }

  function renderContinueWatchingRow() {
    const active = deduplicateWebHistory(
      (state.history || []).filter(h => h.isUpNext || (h.duration > 30 && h.position >= 1 && (h.position / h.duration) < 0.94))
    ).filter(h => !(looksLikeRawMediaId(h.item?.name) && !h.item?.poster));
    if (!active.length) return null;
    const block = document.createElement("div");
    block.className = "row-block";
    block.id = "continue-watching-row";
    block.innerHTML = `<h3 class="row-title">Reprendre la lecture</h3><div class="row-scroll"></div>`;
    const scroller = block.querySelector(".row-scroll");
    active.forEach(entry => {
      const frac = entry.isUpNext ? 0.04 : Math.min(Math.max(entry.position / entry.duration, 0.05), 1);
      scroller.appendChild(createPosterCard(entry.item, {
        progress: frac,
        subnote: entry.episodeTitle || `Reprise à ${formatShortTime(entry.position)}`,
        resumeEpisodeId: entry.episodeId
      }));
    });
    enhanceHorizontalScroller(scroller, "Reprendre la lecture");
    return block;
  }

  function upsertContinueWatchingRow() {
    if (isProfileTvMode()) return;
    const oldCw = document.getElementById("continue-watching-row");
    const newCw = renderContinueWatchingRow();
    if (oldCw && newCw) {
      oldCw.replaceWith(newCw);
    } else if (!oldCw && newCw) {
      const homeRows = document.getElementById("home-rows");
      if (homeRows) homeRows.prepend(newCw);
    } else if (oldCw && !newCw) {
      oldCw.remove();
    }
  }

  function shouldExcludeHomeCatalogWeb(title, id = "") {
    const blob = `${title || ""} ${id || ""}`.toLowerCase();
    const banned = [
      "vf cor", "vostfr cor", "bollywood", "hindi", "indien", "indian", "turc", "turkish",
      "arabe", "arabic", "russe", "russian", "polonais", "polish", "latino", "dublado",
      "adult", "xxx", "18+", "erotic", "hentai",
      "calendar", "last videos", "watchlist", "cinemeta search", "tmdb.search", "tmdb.year", "tmdb.language"
    ];
    return banned.some(b => blob.includes(b));
  }

  const KITSU_ANIME_TRENDING = "https://anime-kitsu.strem.fun/catalog/anime/kitsu-anime-trending";
  const CINEMETA_BASE = "https://v3-cinemeta.strem.io";

  const WEB_HOME_THEMES = [
    { id: "all", label: "Tout" },
    { id: "horror", label: "👻 Horreur & Mystère" },
    { id: "action", label: "💥 Action & Aventure" },
    { id: "thriller", label: "🔪 Thriller & Policier" },
    { id: "scifi", label: "🚀 Sci-Fi & Fantastique" },
    { id: "comedy", label: "😂 Comédie" },
    { id: "drama", label: "🎭 Drame & Romance" },
    { id: "anime", label: "🎌 Animés & Cartoons" },
    { id: "kdrama", label: "🇰🇷 K-Drama" },
    { id: "french", label: "🇫🇷 Français" },
    { id: "history", label: "🏛️ Guerre, Histoire & Western" },
    { id: "docs", label: "🌍 Docs, Famille & Musique" },
    { id: "platforms", label: "📺 Plateformes" }
  ];
  let activeWebHomeTheme = "all";
  let webHomePriorityLoader = null;

  function classifyRowThemeId(rowId = "", title = "") {
    const id = String(rowId || "").toLowerCase();
    const t = String(title || "").toLowerCase();
    if (/horror|myst/.test(id) || /horreur|myst[eè]re/.test(t)) return "horror";
    if (/action|advent/.test(id) || /\baction\b|\baventure\b/.test(t)) return "action";
    if (/thriller|crime/.test(id) || /thriller|policier|\bcrime\b/.test(t)) return "thriller";
    if (/scifi|fantasy/.test(id) || /science-fiction|fantastique/.test(t)) return "scifi";
    if (/comedy/.test(id) || /com[eé]die/.test(t)) return "comedy";
    if (/drama|romance/.test(id) && !/kdrama/.test(id)) return "drama";
    if ((/drame|romance/.test(t)) && !/k-drama/.test(t)) return "drama";
    if (/kdrama/.test(id) || /k-drama/.test(t)) return "kdrama";
    if (/anime|cartoon/.test(id) || /anim[eé]|dessins anim/.test(t)) return "anime";
    if (/french/.test(id) || /fran[cç]ais/.test(t)) return "french";
    if (/war|history|western/.test(id) || /guerre|histoire|western|biopic/.test(t)) return "history";
    if (/doc|family|music|reality/.test(id) || /documentaire|famille|musique|t[eé]l[eé]r[eé]alit/.test(t)) return "docs";
    if (/^(nfx|amp|dnp|atp|hbm|cplus|pmp)_/.test(id) || /netflix|prime video|disney\+|apple tv\+|max \(hbo\)|canal\+|paramount\+/.test(t)) return "platforms";
    return "featured";
  }

  function applyWebHomeThemeFilter() {
    const rowsEl = document.getElementById("home-rows");
    if (!rowsEl) return;
    const sel = activeWebHomeTheme || "all";
    rowsEl.querySelectorAll(".row-block").forEach((block) => {
      if (sel === "all") {
        block.classList.remove("hidden");
        return;
      }
      const theme = block.dataset.themeGroup || classifyRowThemeId(block.dataset.rowId || block.id, block.querySelector(".row-title")?.textContent || "");
      block.classList.toggle("hidden", theme !== sel);
    });
  }

  function renderWebHomeThemeBar(visible) {
    const bar = document.getElementById("home-theme-bar");
    if (!bar) return;
    if (!visible) {
      bar.classList.add("hidden");
      activeWebHomeTheme = "all";
      return;
    }
    bar.classList.remove("hidden");
    if (!bar.children.length) {
      WEB_HOME_THEMES.forEach((th) => {
        const b = document.createElement("button");
        b.type = "button";
        b.className = "home-theme-pill" + (activeWebHomeTheme === th.id ? " active" : "");
        b.dataset.themeId = th.id;
        b.setAttribute("role", "tab");
        b.setAttribute("aria-selected", String(activeWebHomeTheme === th.id));
        b.textContent = th.label;
        b.addEventListener("click", () => {
          activeWebHomeTheme = th.id;
          bar.querySelectorAll(".home-theme-pill").forEach((p) => {
            const on = p.dataset.themeId === th.id;
            p.classList.toggle("active", on);
            p.setAttribute("aria-selected", String(on));
          });
          applyWebHomeThemeFilter();
          if (th.id !== "all" && typeof webHomePriorityLoader === "function") {
            webHomePriorityLoader(th.id);
          }
          const rowsEl = document.getElementById("home-rows");
          if (rowsEl && th.id !== "all") {
            bar.scrollIntoView({ behavior: "smooth", block: "start" });
          }
        });
        bar.appendChild(b);
      });
      enhanceHorizontalScroller(bar, "Thèmes et genres", { compact: true });
    } else {
      bar.querySelectorAll(".home-theme-pill").forEach((p) => {
        const on = p.dataset.themeId === activeWebHomeTheme;
        p.classList.toggle("active", on);
        p.setAttribute("aria-selected", String(on));
      });
    }
  }

  function getBuiltInWebHomeSpecs(tmdbKey, kidsMode = false) {
    const key = (tmdbKey || "").trim();
    if (key) {
      const k = encodeURIComponent(key);
      if (kidsMode) {
        return {
          isTmdb: true,
          specs: [
            { id: "kids_anim_s", title: "Dessins animés pour enfants — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=16,10762&without_original_language=ja&without_genres=80,9648,10768&sort_by=popularity.desc` },
            { id: "kids_anim_m", title: "Dessins animés pour enfants — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=16,10751&without_original_language=ja&certification_country=FR&certification.lte=U&sort_by=popularity.desc` },
            { id: "kids_disney_m", title: "Disney+ — Films Jeunesse & Famille", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=337&with_genres=10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc` },
            { id: "kids_series_all", title: "Séries Jeunesse & Aventures", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=10762&without_genres=80,9648&sort_by=popularity.desc` },
            { id: "kids_family_m", title: "Films Famille & Aventure", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=10751&without_genres=27,53,80,10752&certification_country=FR&certification.lte=U&sort_by=popularity.desc` },
            { id: "kids_anime_m", title: "Animés japonais Jeunesse — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=16,10751&with_original_language=ja&certification_country=FR&certification.lte=U&sort_by=popularity.desc` },
            { id: "kids_anime_s", title: "Animés japonais Jeunesse — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=16,10762&with_original_language=ja&sort_by=popularity.desc` },
            { id: "kids_comedy_m", title: "Comédies pour toute la famille", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=35,10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc` },
            { id: "kids_fantasy_m", title: "Fantastique & Magie — Enfants", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=14,10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc` }
          ]
        };
      }
      return {
        isTmdb: true,
        specs: [
          { id: "trend_m", title: "Tendances — Films", type: "movie", base: `https://api.themoviedb.org/3/trending/movie/week?api_key=${k}&language=fr-FR` },
          { id: "trend_s", title: "Tendances — Séries", type: "series", base: `https://api.themoviedb.org/3/trending/tv/week?api_key=${k}&language=fr-FR` },
          { id: "toprated_m", title: "Les mieux notés — Films", type: "movie", base: `https://api.themoviedb.org/3/movie/top_rated?api_key=${k}&language=fr-FR` },
          { id: "toprated_s", title: "Les mieux notées — Séries", type: "series", base: `https://api.themoviedb.org/3/tv/top_rated?api_key=${k}&language=fr-FR` },
          { id: "nfx_m", title: "Netflix — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=8&sort_by=popularity.desc` },
          { id: "nfx_s", title: "Netflix — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=8&sort_by=popularity.desc` },
          { id: "amp_m", title: "Prime Video — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=119&sort_by=popularity.desc` },
          { id: "amp_s", title: "Prime Video — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=119&sort_by=popularity.desc` },
          { id: "dnp_m", title: "Disney+ — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=337&sort_by=popularity.desc` },
          { id: "dnp_s", title: "Disney+ — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=337&sort_by=popularity.desc` },
          { id: "atp_m", title: "Apple TV+ — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=350&sort_by=popularity.desc` },
          { id: "atp_s", title: "Apple TV+ — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=350&sort_by=popularity.desc` },
          { id: "hbm_m", title: "Max (HBO) — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=1899&sort_by=popularity.desc` },
          { id: "hbm_s", title: "Max (HBO) — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=1899&sort_by=popularity.desc` },
          { id: "cplus_m", title: "Canal+ — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=381&sort_by=popularity.desc` },
          { id: "cplus_s", title: "Canal+ — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=381&sort_by=popularity.desc` },
          { id: "pmp_m", title: "Paramount+ — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=531&sort_by=popularity.desc` },
          { id: "pmp_s", title: "Paramount+ — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=531&sort_by=popularity.desc` },
          // GENRES COMPLETS FILMS & SÉRIES (Horreur en tête + tous les thèmes !)
          { id: "horror_m", title: "Horreur — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=27&sort_by=popularity.desc` },
          { id: "horror_s", title: "Horreur — Séries", type: "series", baseUrl: `${CINEMETA_BASE}/catalog/series/top/genre=Horror` },
          { id: "mystery_m", title: "Mystère & Suspense — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=9648&sort_by=popularity.desc` },
          { id: "mystery_s", title: "Mystère & Suspense — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=9648&sort_by=popularity.desc` },
          { id: "action_m", title: "Action — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=28&sort_by=popularity.desc` },
          { id: "adventure_m", title: "Aventure — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=12&sort_by=popularity.desc` },
          { id: "action_s", title: "Action & Aventure — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=10759&sort_by=popularity.desc` },
          { id: "thriller_m", title: "Thriller — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=53&sort_by=popularity.desc` },
          { id: "thriller_s", title: "Thriller — Séries", type: "series", baseUrl: `${CINEMETA_BASE}/catalog/series/top/genre=Thriller` },
          { id: "crime_m", title: "Policier & Crime — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=80&sort_by=popularity.desc` },
          { id: "crime_s", title: "Policier & Crime — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=80&sort_by=popularity.desc` },
          { id: "scifi_m", title: "Science-Fiction — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=878&sort_by=popularity.desc` },
          { id: "fantasy_m", title: "Fantastique — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=14&sort_by=popularity.desc` },
          { id: "scifi_s", title: "Science-Fiction & Fantastique — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=10765&sort_by=popularity.desc` },
          { id: "comedy_m", title: "Comédie — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=35&sort_by=popularity.desc` },
          { id: "comedy_s", title: "Comédie — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=35&sort_by=popularity.desc` },
          { id: "drama_m", title: "Drame — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=18&sort_by=popularity.desc` },
          { id: "drama_s", title: "Drame — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=18&sort_by=popularity.desc` },
          { id: "romance_m", title: "Romance — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=10749&sort_by=popularity.desc` },
          { id: "romance_s", title: "Romance — Séries", type: "series", baseUrl: `${CINEMETA_BASE}/catalog/series/top/genre=Romance` },
          { id: "kdrama_m", title: "K-Drama — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_original_language=ko&sort_by=popularity.desc` },
          { id: "kdrama_s", title: "K-Drama — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_original_language=ko&sort_by=popularity.desc` },
          { id: "jp_anime_m", title: "Animés japonais — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=16&with_original_language=ja&sort_by=popularity.desc` },
          { id: "jp_anime_s", title: "Animés japonais — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=16&with_original_language=ja&sort_by=popularity.desc` },
          { id: "cartoon_kids_s", title: "Dessins animés pour enfants — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=16,10762&without_original_language=ja&sort_by=popularity.desc` },
          { id: "cartoon_kids_m", title: "Dessins animés pour enfants — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=16,10751&without_original_language=ja&sort_by=popularity.desc` },
          { id: "cartoon_adult_s", title: "Dessins animés pour adultes — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=16&without_genres=10762&without_original_language=ja&sort_by=popularity.desc` },
          { id: "cartoon_adult_m", title: "Dessins animés pour adultes — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=16&without_genres=10751&without_original_language=ja&sort_by=popularity.desc` },
          { id: "cartoon_all_m", title: "Dessins animés — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=16&without_original_language=ja&sort_by=popularity.desc` },
          { id: "cartoon_all_s", title: "Dessins animés — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=16&without_original_language=ja&sort_by=popularity.desc` },
          { id: "french_m", title: "Cinéma Français — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_original_language=fr&sort_by=popularity.desc` },
          { id: "french_s", title: "Séries Françaises", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_original_language=fr&sort_by=popularity.desc` },
          { id: "family_m", title: "Famille — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=10751&sort_by=popularity.desc` },
          { id: "family_s", title: "Famille — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=10751&sort_by=popularity.desc` },
          { id: "history_m", title: "Histoire & Biopic — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=36&sort_by=popularity.desc` },
          { id: "war_m", title: "Guerre — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=10752&sort_by=popularity.desc` },
          { id: "war_s", title: "Guerre & Politique — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=10768&sort_by=popularity.desc` },
          { id: "western_m", title: "Western — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=37&sort_by=popularity.desc` },
          { id: "western_s", title: "Western — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=37&sort_by=popularity.desc` },
          { id: "music_m", title: "Musique — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=10402&sort_by=popularity.desc` },
          { id: "doc_m", title: "Documentaires — Films", type: "movie", base: `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&with_genres=99&sort_by=popularity.desc` },
          { id: "doc_s", title: "Documentaires — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=99&sort_by=popularity.desc` },
          { id: "reality_s", title: "Téléréalité — Séries", type: "series", base: `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=10764&sort_by=popularity.desc` }
        ]
      };
    }
    if (kidsMode) {
      return {
        isTmdb: false,
        specs: [
          { id: "kids_anim_s", title: "Dessins animés pour enfants — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Kids`, filterMode: "kids_only" },
          { id: "kids_anim_m", title: "Dessins animés pour enfants — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Animation`, filterMode: "kids_non_jp" },
          { id: "kids_family_m", title: "Films Famille & Aventure", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Familial`, filterMode: "kids_only" },
          { id: "kids_family_s", title: "Séries Famille & Jeunesse", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Familial`, filterMode: "kids_only" },
          { id: "kids_disney_m", title: "Disney+ — Films Jeunesse", type: "movie", baseUrl: `${STREAMING_CATALOGS_BASE}/catalog/movie/dnp`, filterMode: "kids_only" },
          { id: "kids_fantasy_m", title: "Fantastique & Magie — Enfants", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Fantastique`, filterMode: "kids_only" },
          { id: "kids_anime_s", title: "Animés japonais Jeunesse", type: "series", baseUrl: KITSU_ANIME_TRENDING, filterMode: "kids_only" }
        ]
      };
    }
    return {
      isTmdb: false,
      specs: [
        { id: "trend_m", title: "Tendances — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.trending` },
        { id: "trend_s", title: "Tendances — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.trending` },
        { id: "toprated_m", title: "Les mieux notés — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top` },
        { id: "toprated_s", title: "Les mieux notées — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top` },
        { id: "nfx_m", title: "Netflix — Films", type: "movie", baseUrl: `${STREAMING_CATALOGS_BASE}/catalog/movie/nfx` },
        { id: "nfx_s", title: "Netflix — Séries", type: "series", baseUrl: `${STREAMING_CATALOGS_BASE}/catalog/series/nfx` },
        { id: "amp_m", title: "Prime Video — Films", type: "movie", baseUrl: `${STREAMING_CATALOGS_BASE}/catalog/movie/amp` },
        { id: "amp_s", title: "Prime Video — Séries", type: "series", baseUrl: `${STREAMING_CATALOGS_BASE}/catalog/series/amp` },
        { id: "dnp_m", title: "Disney+ — Films", type: "movie", baseUrl: `${STREAMING_CATALOGS_BASE}/catalog/movie/dnp` },
        { id: "dnp_s", title: "Disney+ — Séries", type: "series", baseUrl: `${STREAMING_CATALOGS_BASE}/catalog/series/dnp` },
        { id: "atp_m", title: "Apple TV+ — Films", type: "movie", baseUrl: `${STREAMING_CATALOGS_BASE}/catalog/movie/atp` },
        { id: "atp_s", title: "Apple TV+ — Séries", type: "series", baseUrl: `${STREAMING_CATALOGS_BASE}/catalog/series/atp` },
        { id: "hbm_m", title: "Max (HBO) — Films", type: "movie", baseUrl: `${STREAMING_CATALOGS_BASE}/catalog/movie/hbm` },
        { id: "hbm_s", title: "Max (HBO) — Séries", type: "series", baseUrl: `${STREAMING_CATALOGS_BASE}/catalog/series/hbm` },
        // GENRES COMPLETS FILMS & SÉRIES (Horreur en tête + tous les thèmes !)
        { id: "horror_m", title: "Horreur — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Horreur` },
        { id: "horror_s", title: "Horreur — Séries", type: "series", baseUrl: `${CINEMETA_BASE}/catalog/series/top/genre=Horror` },
        { id: "mystery_m", title: "Mystère & Suspense — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Myst%C3%A8re` },
        { id: "mystery_s", title: "Mystère & Suspense — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Myst%C3%A8re` },
        { id: "action_m", title: "Action — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Action` },
        { id: "adventure_m", title: "Aventure — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Aventure` },
        { id: "action_s", title: "Action & Aventure — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Action%20%26%20Adventure` },
        { id: "thriller_m", title: "Thriller — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Thriller` },
        { id: "thriller_s", title: "Thriller — Séries", type: "series", baseUrl: `${CINEMETA_BASE}/catalog/series/top/genre=Thriller` },
        { id: "crime_m", title: "Policier & Crime — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Crime` },
        { id: "crime_s", title: "Policier & Crime — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Crime` },
        { id: "scifi_m", title: "Science-Fiction — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Science-Fiction` },
        { id: "fantasy_m", title: "Fantastique — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Fantastique` },
        { id: "scifi_s", title: "Science-Fiction & Fantastique — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Science-Fiction%20%26%20Fantastique` },
        { id: "comedy_m", title: "Comédie — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Com%C3%A9die` },
        { id: "comedy_s", title: "Comédie — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Com%C3%A9die` },
        { id: "drama_m", title: "Drame — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Drame` },
        { id: "drama_s", title: "Drame — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Drame` },
        { id: "romance_m", title: "Romance — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Romance` },
        { id: "romance_s", title: "Romance — Séries", type: "series", baseUrl: `${CINEMETA_BASE}/catalog/series/top/genre=Romance` },
        { id: "kdrama_m", title: "K-Drama — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.language/genre=Korean` },
        { id: "kdrama_s", title: "K-Drama — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.language/genre=Korean` },
        { id: "jp_anime_s", title: "Animés japonais — Séries", type: "series", baseUrl: KITSU_ANIME_TRENDING, filterMode: "jp_only" },
        { id: "jp_anime_m", title: "Animés japonais — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.language/genre=Japanese`, filterMode: "jp_anime_movie" },
        { id: "cartoon_kids_s", title: "Dessins animés pour enfants — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Kids`, filterMode: "kids_only" },
        { id: "cartoon_kids_m", title: "Dessins animés pour enfants — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Animation`, filterMode: "kids_non_jp" },
        { id: "cartoon_adult_s", title: "Dessins animés pour adultes — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Animation`, filterMode: "adult_cartoon" },
        { id: "cartoon_all_m", title: "Dessins animés — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Animation`, filterMode: "non_jp_cartoon" },
        { id: "cartoon_all_s", title: "Dessins animés — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Animation`, filterMode: "non_jp_cartoon" },
        { id: "french_m", title: "Cinéma Français — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.language/genre=French` },
        { id: "french_s", title: "Séries Françaises", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.language/genre=French` },
        { id: "family_m", title: "Famille — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Familial` },
        { id: "family_s", title: "Famille — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Familial` },
        { id: "history_m", title: "Histoire & Biopic — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Histoire` },
        { id: "war_m", title: "Guerre — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Guerre` },
        { id: "war_s", title: "Guerre & Politique — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=War%20%26%20Politics` },
        { id: "western_m", title: "Western — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Western` },
        { id: "western_s", title: "Western — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Western` },
        { id: "music_m", title: "Musique — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Musique` },
        { id: "doc_m", title: "Documentaires — Films", type: "movie", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Documentaire` },
        { id: "doc_s", title: "Documentaires — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Documentaire` },
        { id: "reality_s", title: "Téléréalité — Séries", type: "series", baseUrl: `${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Reality` }
      ]
    };
  }

  function buildPublicCatalogPageUrl(baseUrlStr, page) {
    const skip = Math.max(0, (page - 1) * 20);
    if (skip === 0) return `${baseUrlStr}.json`;
    if (baseUrlStr.includes("/genre=")) return `${baseUrlStr}&skip=${skip}.json`;
    return `${baseUrlStr}/skip=${skip}.json`;
  }

  function filterWebCatalogItems(arr, filterMode, kidsMode) {
    let out = Array.isArray(arr) ? arr : [];
    if (filterMode === "jp_anime_movie") {
      out = out.filter(m => isLikelyWebJapaneseAnime(m) || (m.genres || []).some(g => String(g).toLowerCase().includes("anim")));
    } else if (filterMode === "non_jp_cartoon") {
      out = out.filter(m => !isLikelyWebJapaneseAnime(m));
    } else if (filterMode === "kids_non_jp") {
      out = out.filter(m => !isLikelyWebJapaneseAnime(m) && isAllowedInWebKidsMode(m));
    } else if (filterMode === "adult_cartoon") {
      out = out.filter(m => !isLikelyWebJapaneseAnime(m) && (isLikelyWebAdultCartoon(m) || !isAllowedInWebKidsMode(m)));
    } else if (filterMode === "kids_only") {
      out = out.filter(m => isAllowedInWebKidsMode(m));
    }
    if (kidsMode) out = out.filter(m => isAllowedInWebKidsMode(m));
    return out;
  }

  async function fetchOneWebRowSpec(sp, isTmdb, maxItems = 36, singlePageFast = false, kidsMode = false) {
    const seen = new Set(), out = [];
    const pushList = (arr) => {
      for (const m of filterWebCatalogItems(arr, sp.filterMode, kidsMode)) {
        if (!m || !m.id || !(m.poster || m.background)) continue;
        const k = `${m.type}:${m.id}`;
        if (!seen.has(k)) { seen.add(k); out.push(m); if (out.length >= maxItems) break; }
      }
    };
    if (isTmdb && sp.base) {
      const p1 = await fetchJson(`${sp.base}&page=1`, 10000).then(d => (d.results || []).map(x => tmdbResultToMeta(x, sp.type, ""))).catch(() => []);
      pushList(p1);
      if (!singlePageFast && out.length < maxItems) {
        const p2 = await fetchJson(`${sp.base}&page=2`, 10000).then(d => (d.results || []).map(x => tmdbResultToMeta(x, sp.type, ""))).catch(() => []);
        pushList(p2);
      }
    } else if (sp.baseUrl) {
      const u1 = buildPublicCatalogPageUrl(sp.baseUrl, 1);
      const a = await fetchJson(u1, 10000).then(d => (d.metas || []).map(m => Object.assign({ type: sp.type }, m))).catch(() => []);
      pushList(a);
      if (!singlePageFast && out.length < maxItems) {
        const u2 = buildPublicCatalogPageUrl(sp.baseUrl, 2);
        const b = await fetchJson(u2, 10000).then(d => (d.metas || []).map(m => Object.assign({ type: sp.type }, m))).catch(() => []);
        pushList(b);
      }
    }
    return { id: sp.id, type: sp.type, title: sp.title, metas: out };
  }

  async function fetchWebCollectionPage(rowMeta, page, prof = activeProfile()) {
    const kidsMode = isProfileKidsMode(prof);
    const { isTmdb, specs } = getBuiltInWebHomeSpecs(prof?.tmdbKey, kidsMode);
    const sp = specs.find(s => s.id === rowMeta.id);
    if (sp) {
      if (isTmdb && sp.base) {
        const d = await fetchJson(`${sp.base}&page=${page}`, 10000).catch(() => null);
        const raw = (d?.results || []).map(x => tmdbResultToMeta(x, sp.type, ""));
        return filterWebCatalogItems(raw, sp.filterMode, kidsMode);
      }
      if (sp.baseUrl) {
        const url = buildPublicCatalogPageUrl(sp.baseUrl, page);
        const d = await fetchJson(url, 10000).catch(() => null);
        const raw = (d?.metas || []).map(m => Object.assign({ type: sp.type }, m));
        return filterWebCatalogItems(raw, sp.filterMode, kidsMode);
      }
    }
    if (prof?.manifestUrl && rowMeta.id && rowMeta.type) {
      const base = baseUrl(prof.manifestUrl);
      const skip = Math.max(0, (page - 1) * 20);
      const url = `${base}/catalog/${encodeURIComponent(rowMeta.type)}/${encodeURIComponent(rowMeta.id)}/skip=${skip}.json`;
      const d = await fetchJson(url, 10000).catch(() => null);
      const raw = (d?.metas || []).map(m => Object.assign({ type: rowMeta.type }, m));
      return kidsMode ? raw.filter(isAllowedInWebKidsMode) : raw;
    }
    return [];
  }

  let webHomeLoadSeq = 0;
  function homeSwrCacheKey(prof) {
    return `pf_home_swr_v3_${prof?.id || "default"}_${prof?.tmdbKey ? "tk" : "pub"}_${isProfileKidsMode(prof) ? "kids" : "std"}`;
  }
  function loadHomeSwrCache(prof) {
    try {
      const raw = sessionStorage.getItem(homeSwrCacheKey(prof));
      if (!raw) return null;
      const obj = JSON.parse(raw);
      if (!obj || !Array.isArray(obj.rows) || !obj.rows.length || (Date.now() - (obj.ts || 0)) > 600000) return null;
      return obj.rows;
    } catch { return null; }
  }
  function saveHomeSwrCache(prof, rows) {
    try {
      const compact = rows.slice(0, 80).map(r => ({
        id: r.id || "",
        type: r.type || "movie",
        title: r.title,
        metas: (r.metas || []).slice(0, 26).map(m => ({
          id: m.id, type: m.type, name: m.name, poster: m.poster || null,
          background: m.background || null, releaseInfo: m.releaseInfo || null,
          imdbRating: m.imdbRating || null, genres: m.genres || []
        }))
      }));
      sessionStorage.setItem(homeSwrCacheKey(prof), JSON.stringify({ ts: Date.now(), rows: compact }));
    } catch {}
  }

  async function loadHome() {
    const p = activeProfile();
    if (!p) return showProfileScreen(false);
    const mySeq = ++webHomeLoadSeq;
    applyProfileUiMode();
    const rowsEl = document.getElementById("home-rows");
    const heroCarouselEl = document.getElementById("home-hero-carousel");
    const tvHomeEl = document.getElementById("tv-home-container");

    if (isProfileTvMode(p)) {
      renderWebHomeThemeBar(false);
      rowsEl.innerHTML = "";
      rowsEl.classList.add("hidden");
      heroCarouselEl.classList.add("hidden");
      stopHeroAutoSlide();
      if (tvHomeEl) tvHomeEl.classList.remove("hidden");
      await loadTvHome(p);
      return;
    }

    if (tvHomeEl) {
      tvHomeEl.classList.add("hidden");
      tvHomeEl.innerHTML = "";
    }
    rowsEl.classList.remove("hidden");
    renderWebHomeThemeBar(!isProfileKidsMode(p));
    stopHeroAutoSlide();

    const seenTitles = new Set();
    const poolMap = new Map();
    const collectedRows = [];

    const appendRowSafe = (rowObj, targetFrag = null) => {
      if (!rowObj || !rowObj.metas?.length) return false;
      const normTitle = String(rowObj.title || "").toLowerCase().replace(/[^a-z0-9]+/g, "").trim();
      if (!normTitle || seenTitles.has(normTitle)) return false;
      const kidsMode = isProfileKidsMode(p);
      const visibleMetas = (rowObj.metas || []).filter(m => !isDislikedItem(m) && (!kidsMode || isAllowedInWebKidsMode(m)));
      if (!visibleMetas.length) return false;
      seenTitles.add(normTitle);
      const metaDesc = { id: rowObj.id || "", type: rowObj.type || visibleMetas[0]?.type || "movie", title: rowObj.title };
      collectedRows.push({ id: metaDesc.id, type: metaDesc.type, title: rowObj.title, metas: visibleMetas });
      for (const m of visibleMetas) {
        const k = `${m.type}:${m.id}`;
        if (!poolMap.has(k)) poolMap.set(k, m);
      }
      const el = createRowElement(rowObj.title, visibleMetas, metaDesc);
      const themeGroup = classifyRowThemeId(metaDesc.id, rowObj.title);
      el.dataset.rowId = metaDesc.id || "";
      el.dataset.themeGroup = themeGroup;
      if (activeWebHomeTheme !== "all" && themeGroup !== activeWebHomeTheme) {
        el.classList.add("hidden");
      }
      if (targetFrag) targetFrag.appendChild(el);
      else rowsEl.appendChild(el);
      return true;
    };

    // 0) Affichage INSTANTANÉ (< 50 ms) depuis le cache SWR si présent pour ce profil
    const cachedRows = loadHomeSwrCache(p);
    if (cachedRows && cachedRows.length) {
      webHomePriorityLoader = null;
      rowsEl.innerHTML = "";
      const frag = document.createDocumentFragment();
      const cwRow = renderContinueWatchingRow();
      if (cwRow) frag.appendChild(cwRow);
      for (const r of cachedRows) appendRowSafe(r, frag);
      rowsEl.appendChild(frag);
      applyWebHomeThemeFilter();
      state.allCatalogItems = Array.from(poolMap.values());
      refreshWebTop10FranceRows();
      refreshWebRecommendedRow();
      loadHeroReleases(state.allCatalogItems);
      // Rafraîchir le manifeste silencieusement pour la recherche/détails
      fetchJson(`${baseUrl(p.manifestUrl)}/manifest.json`, 10000, 300000).then(m => { if (mySeq === webHomeLoadSeq) state.manifest = m; }).catch(() => {});
      return;
    }

    rowsEl.innerHTML = "";
    const cwEarly = renderContinueWatchingRow();
    if (cwEarly) rowsEl.appendChild(cwEarly);
    const loaderEl = document.createElement("div");
    loaderEl.className = "status-text";
    loaderEl.textContent = "Chargement rapide des catalogues...";
    rowsEl.appendChild(loaderEl);
    heroCarouselEl.classList.add("hidden");

    try {
      const base = baseUrl(p.manifestUrl);
      const kidsMode = isProfileKidsMode(p);
      const { isTmdb, specs } = getBuiltInWebHomeSpecs(p.tmdbKey, kidsMode);
      const wave1Specs = specs.slice(0, 6);
      const wave2Specs = specs.slice(6);
      const loadedSpecIds = new Set();

      webHomePriorityLoader = (themeId) => {
        const targets = wave2Specs.filter(sp => !loadedSpecIds.has(sp.id) && classifyRowThemeId(sp.id, sp.title) === themeId);
        if (!targets.length) return;
        targets.forEach(sp => loadedSpecIds.add(sp.id));
        Promise.all(targets.map(sp => fetchOneWebRowSpec(sp, isTmdb, 32, false, kidsMode).then((rowObj) => {
          if (mySeq !== webHomeLoadSeq || !rowObj || !rowObj.metas?.length) return;
          appendRowSafe(rowObj);
        }).catch(() => {})));
      };

      // VAGUE 1 EXPRESS : manifeste + 6 lignes principales en parallèle (1 page rapide chacune -> affichage en < 1s !)
      const [manifestRes, wave1Res] = await Promise.all([
        fetchJson(`${base}/manifest.json`, 10000, 300000).catch(() => null),
        runWithConcurrency(wave1Specs, 4, (sp) => {
          loadedSpecIds.add(sp.id);
          return fetchOneWebRowSpec(sp, isTmdb, 26, true, kidsMode);
        })
      ]);
      if (mySeq !== webHomeLoadSeq) return;
      if (manifestRes) state.manifest = manifestRes;

      loaderEl.remove();
      const w1Frag = document.createDocumentFragment();
      for (const r of wave1Res) {
        if (r?.status === "fulfilled" && r.value?.metas?.length) appendRowSafe(r.value, w1Frag);
      }
      rowsEl.appendChild(w1Frag);
      applyWebHomeThemeFilter();
      state.allCatalogItems = Array.from(poolMap.values());
      refreshWebTop10FranceRows();
      refreshWebRecommendedRow();
      loadHeroReleases(state.allCatalogItems);

      // VAGUE 2 PROGRESSIVE EN ARRIÈRE-PLAN (concurrence limitée à 5 -> charge tous les genres sans freeze !)
      const cats = kidsMode ? [] : ((state.manifest?.catalogs) || [])
        .filter(c => (c.type === "movie" || c.type === "series" || c.type === "anime") &&
          !(c.extra || []).some(e => e.isRequired) &&
          !shouldExcludeHomeCatalogWeb(translateCatalogTitle(c.name || c.id, c.type), c.id))
        .slice(0, 8);

      const wave2Jobs = [
        ...wave2Specs.map(sp => () => {
          if (loadedSpecIds.has(sp.id)) return Promise.resolve(null);
          loadedSpecIds.add(sp.id);
          return fetchOneWebRowSpec(sp, isTmdb, 32, false, kidsMode);
        }),
        ...cats.map(cat => () => fetchJson(`${base}/catalog/${cat.type}/${encodeURIComponent(cat.id)}.json`, 10000).then(data => ({
          title: translateCatalogTitle(cat.name || cat.id, cat.type),
          id: cat.id,
          type: cat.type,
          metas: (data.metas || []).filter(m => m && !isPoisonedAddonTitle(m.name)).slice(0, 32)
        })).catch(() => null))
      ];

      await runWithConcurrency(wave2Jobs, 5, async (fn) => {
        if (mySeq !== webHomeLoadSeq) return null;
        const rowObj = await fn();
        if (mySeq !== webHomeLoadSeq || !rowObj || !rowObj.metas?.length) return null;
        if (rowObj.id && shouldExcludeHomeCatalogWeb(rowObj.title, rowObj.id)) return null;
        appendRowSafe(rowObj);
        return rowObj;
      });

      if (mySeq !== webHomeLoadSeq) return;
      state.allCatalogItems = Array.from(poolMap.values());
      refreshWebRecommendedRow();
      if (collectedRows.length) saveHomeSwrCache(p, collectedRows);

      if (!rowsEl.children.length) {
        rowsEl.innerHTML = '<div class="status-text">Aucun catalogue chargé. Vérifiez votre lien manifest.json.</div>';
      }
    } catch (err) {
      if (mySeq === webHomeLoadSeq && !collectedRows.length) {
        rowsEl.innerHTML = `<div class="status-text">Erreur de chargement du manifeste (${escapeHtml(err.message)}).</div>`;
      }
    }
  }

  // ==================== INTERFACE TV EN DIRECT TYPE FREEBOX (PROFIL TV ISOLÉ) ====================
  const TV_CAT_ESSENTIALS = "🇫🇷 Essentielles FR";
  const TV_CAT_TNT = "📺 TNT & Généralistes";
  const TV_CAT_CINEMA = "🎬 Cinéma & Séries";
  const TV_CAT_SPORT = "⚽ Sport";
  const TV_CAT_INFO = "📰 Info & Actualités";
  const TV_CAT_DOCS = "🌍 Documentaires";
  const TV_CAT_KIDS = "🧸 Jeunesse & Animés";
  const TV_CAT_MUSIC = "🎵 Musique & Divertissement";
  const TV_CAT_ARAB = "🌍 Chaînes Arabes";
  const TV_CAT_US_UK = "🇺🇸 Chaînes US / UK";
  const TV_CAT_OTHER_INTL = "🌐 Internationales";
  const TV_INTL_CATS = new Set([TV_CAT_ARAB, TV_CAT_US_UK, TV_CAT_OTHER_INTL]);
  function isWebFrenchHomeChannel(ch) {
    if (!ch) return false;
    if (TV_INTL_CATS.has(ch.category)) return false;
    if (Array.isArray(ch.genres) && ch.genres.some(g => TV_INTL_CATS.has(g))) return false;
    return true;
  }

  const TV_SPORT_ALL = "🏆 Tous les sports";
  const TV_SPORT_FOOT = "⚽ Football";
  const TV_SPORT_BASKET = "🏀 Basket & NBA";
  const TV_SPORT_TENNIS = "🎾 Tennis";
  const TV_SPORT_AUTO = "🏎️ Auto / F1 & Moto";
  const TV_SPORT_COMBAT = "🥊 Combat (MMA / UFC / Boxe)";
  const TV_SPORT_RUGBY = "🏉 Rugby";
  const TV_SPORT_OTHER = "🚴 Cyclisme, Golf & Autres";

  const TV_ALL_SPORT_DISCIPLINES = [
    TV_SPORT_ALL, TV_SPORT_FOOT, TV_SPORT_BASKET, TV_SPORT_TENNIS,
    TV_SPORT_AUTO, TV_SPORT_COMBAT, TV_SPORT_RUGBY, TV_SPORT_OTHER
  ];

  const TV_PRIORITY_RULES = [
    [/\btf1\b(?!.*(series|films|1\b))/i, 1],
    [/\bfrance\s*2\b|\bfr2\b/i, 2],
    [/\bfrance\s*3\b|\bfr3\b/i, 3],
    [/\bcanal\s*\+(?!.*(cinema|sport|foot|360|doc|kids|grand|series|box|decal|live))|\bcanal\s*plus\b(?!.*(cinema|sport|foot|360|doc|kids|grand|series))/i, 4],
    [/\bfrance\s*5\b|\bfr5\b/i, 5],
    [/\bm6\b(?!.*(music|boutique))/i, 6],
    [/\barte\b/i, 7], [/\bc8\b/i, 8], [/\bw9\b/i, 9], [/\btmc\b/i, 10],
    [/\btfx\b|\bnt1\b/i, 11], [/\bnrj\s*12\b/i, 12], [/\blcp\b|public\s*senat/i, 13],
    [/\bfrance\s*4\b|\bfr4\b/i, 14], [/\bbfm\s*tv\b|\bbfmtv\b/i, 15], [/\bcnews\b/i, 16],
    [/\bcstar\b/i, 17], [/\bgulli\b/i, 18], [/\bt18\b|\bnovo\s*19\b/i, 19],
    [/tf1\s*series/i, 20], [/l\s*'?\s*equipe|equipe\s*21/i, 21], [/\b6ter\b/i, 22],
    [/rmc\s*story/i, 23], [/rmc\s*decouverte/i, 24], [/cherie\s*25/i, 25],
    [/\blci\b/i, 26], [/france\s*info/i, 27],
    [/canal\s*\+?\s*grand\s*ecran/i, 30], [/canal\s*\+?\s*box\s*office/i, 31],
    [/canal\s*\+?\s*cinema/i, 32], [/canal\s*\+?\s*series/i, 33],
    [/canal\s*\+?\s*sport\s*360/i, 34], [/canal\s*\+?\s*foot/i, 35],
    [/canal\s*\+?\s*sport(?!.*360)/i, 36], [/canal\s*\+?\s*doc/i, 37],
    [/canal\s*\+?\s*kids/i, 38], [/canal\s*\+?\s*live/i, 39],
    [/bein\s*sports?\s*1\b/i, 40], [/bein\s*sports?\s*2\b/i, 41],
    [/bein\s*sports?\s*3\b/i, 42], [/bein\s*sports?\s*max/i, 43],
    [/rmc\s*sport\s*1\b/i, 45], [/rmc\s*sport\s*2\b/i, 46], [/rmc\s*sport/i, 47],
    [/dazn\s*1\b|dazn\s*ligue/i, 48], [/\bdazn\b/i, 49],
    [/eurosport\s*1\b/i, 50], [/eurosport\s*2\b/i, 51], [/infosport/i, 52],
    [/foot\s*\+|multisports/i, 53], [/rugby\s*\+/i, 54], [/golf\s*\+/i, 55],
    [/automoto|auto\s*moto/i, 56], [/sport\s*en\s*france/i, 57], [/equidia/i, 58],
    [/\bocs\b/i, 60], [/cine\s*\+/i, 62],
    [/paramount|tcm\s*cinema|action\b|warner\s*tv|syfy|13e?me?\s*rue|polar\s*\+|serie\s*club|teva|paris\s*premiere|rtl9|ab1|novelas/i, 65],
    [/national\s*geo|nat\s*geo|discovery|planete\s*\+|ushuaia|histoire|animaux|science\s*&?\s*vie|chasse\s*&?\s*peche|trek|crime\s*district|museum|voyage/i, 72],
    [/disney\s*channel|disney\s*junior|cartoon\s*network|boomerang|boing|canal\s*j|tiji|piwi|teletoon|nickelodeon|mangas|game\s*one|j-?one/i, 78],
    [/euronews|france\s*24|bfm\s*business|tv5\s*monde|mtv|nrj\s*hits|m6\s*music|trace|mezzo|rfm\s*tv|melody|mcm|comedy\s*central/i, 84]
  ];

  function tvStripAccents(raw) {
    return String(raw || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "");
  }

  function tvCleanName(raw) {
    return tvStripAccents(raw)
      .toLowerCase()
      .replace(/^\s*(\[?[a-z]{2}\]?\s*[:|\-/]+\s*)+/, "")
      .replace(/\b(fhd|uhd|4k|8k|hd|sd|hevc|h265|h264|vip|raw|backup|low|50fps|60fps|fr|france|french|multi|vf|vostfr|live|tv\s*live)\b/g, " ")
      .replace(/[|\[\](){}_•·]+/g, " ")
      .replace(/\s+/g, " ")
      .trim();
  }

  function tvPriorityScore(ch) {
    const clean = tvCleanName(ch.name);
    const raw = tvStripAccents(ch.name).toLowerCase();
    for (const [re, rank] of TV_PRIORITY_RULES) {
      if (re.test(clean) || re.test(raw)) {
        const q = /(4k|uhd)/.test(raw) ? 0 : /(fhd|1080)/.test(raw) ? 1 : /\bhd\b/.test(raw) ? 2 : /(sd|low)/.test(raw) ? 5 : 2;
        return rank * 10 + q;
      }
    }
    return /(^|\[|\b)(fr|france|french|tnt)(\b|\]|[:|\-/])/i.test(raw + " " + tvStripAccents(ch.category || "")) ? 1000 : 5000;
  }

  const TV_ARABIC_SCRIPT_RE = /[\u0600-\u06FF\u0750-\u077F]/;
  const TV_FR_PREFIX_RE = /^\s*(\[?(fr|fra|france|french|tnt|be\s*fr|ch\s*fr|qc)\]?\s*[:|\-/])/i;
  const TV_NON_FR_PREFIX_RE = /^\s*(\[?(uk|us|usa|gb|en|es|esp|it|ita|de|ger|pt|por|nl|ar|ara|arb|arab|tr|tur|pl|ru|ro|al|be\s*nl|ch\s*de|ca\s*en|br|mx|in|pk|gr|se|no|dk|fi|dz|ma|tn|eg|lb|sa|ae|qa|kw|iq|sy|jo|ps|ma\s*ar|maghreb)\]?\s*[:|\-/])/i;
  const TV_ARAB_TAG_RE = /(^|\[|\b)(ar|ara|arb|arab|arabic|arabe|arabes|maghreb|maroc|morocco|algerie|algeria|tunisie|tunisia|egypt|egypte|saudi|qatar|emirat|uae|dubai|liban|lebanon|syria|iraq|jordan|kuwait|oman|bahrain|palestine|yemen|sudan|mbc\s*[1-5]?|mbc\s*(action|max|drama|bollywood|masr|iraq|persia)|rotana|osn|shahid|al\s*jazeera|alarabiya|al\s*arabiya|nessma|el\s*hiwar|elhiwar|watania|echorouk|ennahar|el\s*bilad|dzair|2m\s*maroc|al\s*aoula|arriadia|medi1|tamazight|samira\s*tv|bahia|iqraa|nile|dmc|cbc|art\s*aflam|art\s*hekayat|bein\s*sports?\s*ar|bein\s*ar|ssc\s*sport|abu\s*dhabi\s*sport|alkass|al\s*kass|kass\s*sport|dubai\s*sport|sharjah|ksa\s*sport)(\b|\]|[:|\-/]|$)/i;
  const TV_US_UK_TAG_RE = /(^|\[|\b)(us|usa|uk|gb|gbr|en|eng|english|united\s*states|united\s*kingdom|ca\s*en|canada\s*en|au|aus|sky\s*sports?|sky\s*cinema|sky\s*atlantic|bt\s*sport|tnt\s*sports?\s*uk|bbc\s*(one|two|three|four|news)|itv\s*[1-4]?|channel\s*4|channel\s*5|espn|fox\s*sports?|nbc\s*sports?|cbs\s*sports?|abc\s*us|hbo\s*us|showtime\s*us|starz\s*us|nfl\s*network|nba\s*tv|nhl\s*network|mlb\s*network|ufc\s*(fight\s*pass|ppv)|ppv\s*live|dazn\s*(uk|us)|premier\s*sports?)(\b|\]|[:|\-/]|$)/i;
  const TV_OTHER_INTL_TAG_RE = /(^|\[|\b)(es|esp|spain|espagne|it|ita|italy|italie|de|ger|germany|allemagne|pt|por|portugal|nl|nld|holland|tr|tur|turkey|turquie|pl|pol|poland|ru|rus|russia|ro|rou|romania|al|alb|albania|be\s*nl|vlaam|ch\s*de|br|bra|brazil|mx|mex|mexico|in|ind|india|pk|pak|gr|gre|greece|se|swe|no|nor|dk|den|fi|fin|latino|latam|dazn\s*(de|it|es)|movistar|sky\s*(de|it)|rai\s*[1-5]|mediaset|canale\s*5|rtl\s*de|prosieben|sat\.?1|zdf|ard|sport\s*tv\s*pt|eleven\s*pt|ziggo|viaplay)(\b|\]|[:|\-/]|$)/i;
  const TV_FR_TAG_RE = /(^|\b|\[)(fr|fra|france|french|francais|tnt|be\s*fr|ch\s*fr|qc|canal\s*\+|canal\s*plus|tf1|m6|w9|tmc|tfx|c8|cstar|cnews|bfm|gulli|rmc|cherie\s*25|6ter|lci|ocs|cine\s*\+|planete|equidia|ushuaia|teletoon|infosport|automoto|l\s*'?\s*equipe|france\s*[2345]|france\s*info|france\s*24|arte|lcp|public\s*senat|nrj\s*12|nrj\s*hits|paris\s*premiere|teva|rtl9|ab1|serie\s*club|polar\s*\+|13e?me?\s*rue|comedie\s*\+|canal\s*j|tiji|piwi|mangas|game\s*one|j-?one|m6\s*music|trace\s*urban|mezzo|novelas|t18|novo\s*19|tv5\s*monde)(\b|\]|$)/i;

  function detectWebTvIntlCategory(ch, prio) {
    const rawName = String(ch.name || "");
    if (TV_ARABIC_SCRIPT_RE.test(rawName)) return TV_CAT_ARAB;
    const rawNoAcc = tvStripAccents(rawName).toLowerCase();
    const catNoAcc = tvStripAccents(ch.category || "").toLowerCase();
    const hay = `${rawNoAcc} ${catNoAcc} ${tvStripAccents((ch.genres || []).join(" ")).toLowerCase()}`;
    if (TV_FR_PREFIX_RE.test(rawNoAcc) || TV_FR_PREFIX_RE.test(catNoAcc)) {
      return TV_ARAB_TAG_RE.test(rawNoAcc) ? TV_CAT_ARAB : null;
    }
    if (TV_NON_FR_PREFIX_RE.test(rawNoAcc) || TV_NON_FR_PREFIX_RE.test(catNoAcc)) {
      if (TV_ARAB_TAG_RE.test(hay)) return TV_CAT_ARAB;
      if (TV_US_UK_TAG_RE.test(hay)) return TV_CAT_US_UK;
      return TV_CAT_OTHER_INTL;
    }
    if (TV_ARAB_TAG_RE.test(hay)) return TV_CAT_ARAB;
    if (TV_FR_TAG_RE.test(hay)) return null;
    if (TV_US_UK_TAG_RE.test(hay)) return TV_CAT_US_UK;
    if (TV_OTHER_INTL_TAG_RE.test(hay)) return TV_CAT_OTHER_INTL;
    return prio < 100 ? null : TV_CAT_OTHER_INTL;
  }

  function isWebFrenchChannel(ch) {
    return detectWebTvIntlCategory(ch, tvPriorityScore(ch)) === null;
  }

  function classifyWebTvChannel(ch) {
    const prio = tvPriorityScore(ch);
    const intlCat = detectWebTvIntlCategory(ch, prio);
    if (intlCat) {
      return Object.assign({}, ch, {
        category: intlCat,
        genres: [intlCat],
        _isFr: false,
        _prio: 9000 + prio
      });
    }
    const hay = tvStripAccents(`${ch.name || ""} ${ch.category || ""} ${(ch.genres || []).join(" ")}`).toLowerCase();
    const genres = [];
    const addG = (g) => { if (!genres.includes(g)) genres.push(g); };
    if (prio < 900) addG(TV_CAT_ESSENTIALS);
    if (/\b(tf1|france\s*[2345]|fr[2345]|canal\s*\+|canal\s*plus|m6|arte|c8|w9|tmc|tfx|nt1|nrj\s*12|lcp|public\s*senat|bfm\s*tv|bfmtv|cnews|cstar|gulli|t18|novo\s*19|tf1\s*series|l\s*'?\s*equipe|6ter|rmc\s*story|rmc\s*decouverte|cherie\s*25|lci|france\s*info|tv5|paris\s*premiere|teva|rtl9|ab1)\b/i.test(hay)) addG(TV_CAT_TNT);
    const isSport = /(sport|bein|rmc\s*sport|eurosport|dazn|l\s*'?\s*equipe|infosport|canal\s*\+?\s*(foot|sport|live)|foot\s*\+|rugby\s*\+|golf\s*\+|automoto|auto\s*moto|equidia|nba|nfl|nhl|mlb|ufc|mma|fight|boxe|boxing|tennis|f1|formula|motogp|motorsport|wwe|catch|cycling|cyclisme|espn|sky\s*sport|bt\s*sport|tnt\s*sport|eleven|multisport|ligue\s*1|champions)/i.test(hay);
    if (isSport) addG(TV_CAT_SPORT);
    if (/(cine\s*\+|\bocs\b|canal\s*\+?\s*(cinema|grand\s*ecran|box\s*office|series)|paramount|tcm|action\b|warner|syfy|13e?me?\s*rue|polar\s*\+|serie\s*club|tf1\s*series|novelas|film|cinema|movies?|series?|hollywood|hbo|showtime)/i.test(hay)) addG(TV_CAT_CINEMA);
    if (/(bfm|cnews|lci|france\s*info|france\s*24|euronews|lcp|public\s*senat|news|info|actu|cnn|bbc\s*world|al\s*jazeera|bloomberg|cnbc|i24)/i.test(hay)) addG(TV_CAT_INFO);
    if (/(doc|national\s*geo|nat\s*geo|discovery|planete|ushuaia|histoire|animaux|science\s*&?\s*vie|chasse|peche|trek|crime\s*district|museum|voyage|rmc\s*decouverte|rmc\s*story|arte|france\s*5|investigat|nature)/i.test(hay)) addG(TV_CAT_DOCS);
    if (/(gulli|disney|cartoon|boomerang|boing|canal\s*j|canal\s*\+?\s*kids|tiji|piwi|teletoon|nickelodeon|nick\s*jr|mangas|game\s*one|j-?one|kids|jeunesse|junior|baby|toon|anime|france\s*4)/i.test(hay)) addG(TV_CAT_KIDS);
    if (/(music|musique|mtv|nrj\s*hits|m6\s*music|trace|mezzo|rfm\s*tv|melody|mcm|cstar|hits|concert|comedy\s*central|bet\b|divertissement)/i.test(hay)) addG(TV_CAT_MUSIC);
    if (!genres.length) addG(TV_CAT_ESSENTIALS);

    const sports = [];
    const addS = (s) => { if (!sports.includes(s)) sports.push(s); };
    if (isSport) {
      if (/(foot|soccer|bein|dazn|ligue\s*1|canal\s*\+?\s*(foot|sport|live)|rmc\s*sport|l\s*'?\s*equipe|eurosport|infosport|multisport|champions|premier\s*league|la\s*liga|serie\s*a|bundesliga|om\s*tv|ol\s*tv|psg)/i.test(hay)) addS(TV_SPORT_FOOT);
      if (/(basket|nba|bein\s*sports?\s*[123]|bein\s*sports?\s*max|l\s*'?\s*equipe|sport\s*en\s*france|euroleague|skweek|dazn|canal\s*\+?\s*sport)/i.test(hay)) addS(TV_SPORT_BASKET);
      if (/(tennis|eurosport|bein\s*sports?|l\s*'?\s*equipe|canal\s*\+?\s*sport|wta|atp|roland|wimbledon)/i.test(hay)) addS(TV_SPORT_TENNIS);
      if (/(f1|formula|moto|motogp|automoto|auto\s*moto|canal\s*\+?\s*sport|canal\s*\+?\s*360|eurosport|motorsport|nascar|wrc|rally|racing|l\s*'?\s*equipe)/i.test(hay)) addS(TV_SPORT_AUTO);
      if (/(rmc\s*sport|ufc|mma|boxe|boxing|fight|kombat|combat|dazn|wwe|catch|ab1|canal\s*\+?\s*sport|l\s*'?\s*equipe)/i.test(hay)) addS(TV_SPORT_COMBAT);
      if (/(rugby|canal\s*\+(?!.*(cinema|kids|doc))|canal\s*\+?\s*sport|bein\s*sports?|eurosport|france\s*[23]|tf1|l\s*'?\s*equipe|top\s*14)/i.test(hay)) addS(TV_SPORT_RUGBY);
      if (/(cycl|golf|equidia|hipp|cheval|turf|eurosport|l\s*'?\s*equipe|sport\s*en\s*france|extreme|nautical|voile|ski|hiver|hand|volley|athle|chasse|peche|olymp|esport)/i.test(hay)) addS(TV_SPORT_OTHER);
      if (!sports.length) addS(TV_SPORT_OTHER);
    }

    const merged = Array.from(new Set([...genres, ...sports].filter(Boolean)));
    const primaryCat = genres.find(g => g !== TV_CAT_ESSENTIALS) || genres[0] || TV_CAT_ESSENTIALS;
    return Object.assign({}, ch, {
      category: primaryCat,
      genres: merged,
      _isFr: true,
      _prio: prio
    });
  }

  function organizeWebTvChannels(rawList) {
    const sorted = (rawList || [])
      .map(classifyWebTvChannel)
      .sort((a, b) => {
        if (a._isFr !== b._isFr) return a._isFr ? -1 : 1;
        if (a._prio !== b._prio) return a._prio - b._prio;
        return tvStripAccents(a.name).localeCompare(tvStripAccents(b.name), "fr");
      })
      .map((ch, idx) => Object.assign({}, ch, { channelNumber: idx + 1 }));

    const mainOrder = [TV_CAT_ESSENTIALS, TV_CAT_TNT, TV_CAT_SPORT, TV_CAT_CINEMA, TV_CAT_INFO, TV_CAT_DOCS, TV_CAT_KIDS, TV_CAT_MUSIC];
    const cats = mainOrder.filter(cat => sorted.some(c => c.category === cat || (c.genres || []).includes(cat)));
    const intlCats = [TV_CAT_ARAB, TV_CAT_US_UK, TV_CAT_OTHER_INTL].filter(cat => sorted.some(c => c.category === cat || (c.genres || []).includes(cat)));
    const sportDisciplines = TV_ALL_SPORT_DISCIPLINES.filter(d => d === TV_SPORT_ALL || sorted.some(c => (c.genres || []).includes(d)));
    return { channels: sorted, categories: [...cats, ...intlCats], sportDisciplines };
  }

  function matchesWebTvSearch(ch, rawQuery) {
    const q = tvStripAccents(rawQuery).toLowerCase().trim();
    if (!q) return true;
    const hay = tvStripAccents(`${ch.channelNumber || ""} ${ch.name || ""} ${tvCleanName(ch.name)} ${ch.category || ""} ${(ch.genres || []).join(" ")}`).toLowerCase();
    const tokens = q.split(/\s+/).filter(Boolean);
    if (tokens.every(t => hay.includes(t))) return true;
    const aliasMap = {
      foot: TV_SPORT_FOOT, football: TV_SPORT_FOOT, "ligue 1": TV_SPORT_FOOT, ligue1: TV_SPORT_FOOT, champions: TV_SPORT_FOOT,
      basket: TV_SPORT_BASKET, nba: TV_SPORT_BASKET,
      tennis: TV_SPORT_TENNIS, roland: TV_SPORT_TENNIS,
      f1: TV_SPORT_AUTO, "formule 1": TV_SPORT_AUTO, moto: TV_SPORT_AUTO, motogp: TV_SPORT_AUTO, auto: TV_SPORT_AUTO,
      ufc: TV_SPORT_COMBAT, mma: TV_SPORT_COMBAT, boxe: TV_SPORT_COMBAT, combat: TV_SPORT_COMBAT, catch: TV_SPORT_COMBAT,
      rugby: TV_SPORT_RUGBY, "top 14": TV_SPORT_RUGBY, top14: TV_SPORT_RUGBY,
      golf: TV_SPORT_OTHER, cyclisme: TV_SPORT_OTHER, velo: TV_SPORT_OTHER, cheval: TV_SPORT_OTHER,
      sport: TV_CAT_SPORT, sports: TV_CAT_SPORT, tnt: TV_CAT_TNT,
      film: TV_CAT_CINEMA, films: TV_CAT_CINEMA, cine: TV_CAT_CINEMA, cinema: TV_CAT_CINEMA,
      info: TV_CAT_INFO, news: TV_CAT_INFO, actu: TV_CAT_INFO,
      doc: TV_CAT_DOCS, docu: TV_CAT_DOCS, documentaire: TV_CAT_DOCS,
      enfant: TV_CAT_KIDS, jeunesse: TV_CAT_KIDS, kids: TV_CAT_KIDS, anime: TV_CAT_KIDS,
      musique: TV_CAT_MUSIC, music: TV_CAT_MUSIC
    };
    const cat = aliasMap[q];
    return Boolean(cat && (ch.category === cat || (ch.genres || []).includes(cat)));
  }

  // ==================== MOTEUR EPG XMLTV FR (AVANT / EN COURS / APRÈS + LOGOS 480x480) ====================
  function normalizeTvEpgKey(raw) {
    let s = tvCleanName(raw).replace(/\+/g, "plus").replace(/&/g, "et").replace(/[^a-z0-9]/g, "");
    const aliases = {
      fr2: "france2", france2tv: "france2", fr3: "france3", france3tv: "france3",
      fr4: "france4", france4tv: "france4", fr5: "france5", france5tv: "france5",
      cplus: "canalplus", canal: "canalplus", bfm: "bfmtv", nt1: "tfx",
      lachainelequipe: "lequipe", lequipe21: "lequipe", equipe: "lequipe", equipe21: "lequipe",
      tf1seriesetfilms: "tf1seriesfilms", lachaineparlementaire: "lcp", lcppublicsenat: "lcp"
    };
    if (aliases[s]) return aliases[s];
    if (s.startsWith("beinsport") && !s.startsWith("beinsports")) return "beinsports" + s.slice("beinsport".length);
    return s;
  }

  function parseXmltvTimeMs(raw) {
    const m = String(raw || "").trim().match(/^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})(?:\s*([+-]\d{2})(\d{2}))?/);
    if (!m) return 0;
    const [, y, mo, d, h, mi, s, tzH, tzM] = m;
    if (tzH) {
      const iso = `${y}-${mo}-${d}T${h}:${mi}:${s}${tzH}:${tzM || "00"}`;
      const t = Date.parse(iso);
      return Number.isFinite(t) ? t : 0;
    }
    return new Date(Number(y), Number(mo) - 1, Number(d), Number(h), Number(mi), Number(s)).getTime();
  }

  function decodeXmlEntities(str) {
    return String(str || "")
      .replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">")
      .replace(/&quot;/g, '"').replace(/&apos;/g, "'")
      .replace(/&#(\d+);/g, (_, n) => String.fromCharCode(Number(n)));
  }

  function parseXmltvText(xmlText, nowMs) {
    const winStart = nowMs - 4 * 3600 * 1000;
    const winEnd = nowMs + 14 * 3600 * 1000;
    const idToNames = new Map();
    const idToIcon = new Map();
    const idToProgs = new Map();

    const chRe = /<channel\s+id="([^"]+)"[^>]*>([\s\S]*?)<\/channel>/gi;
    let m;
    while ((m = chRe.exec(xmlText)) !== null) {
      const cid = m[1];
      const body = m[2];
      const names = [];
      const dnRe = /<display-name[^>]*>([\s\S]*?)<\/display-name>/gi;
      let dn;
      while ((dn = dnRe.exec(body)) !== null) {
        const txt = decodeXmlEntities(dn[1]).trim();
        if (txt) names.push(txt);
      }
      idToNames.set(cid, names);
      const ic = body.match(/<icon\s+src="([^"]+)"/i);
      if (ic && ic[1]) idToIcon.set(cid, ic[1]);
    }

    const pRe = /<programme\s+start="([^"]+)"\s+stop="([^"]+)"\s+channel="([^"]+)"[^>]*>([\s\S]*?)<\/programme>/gi;
    while ((m = pRe.exec(xmlText)) !== null) {
      const sMs = parseXmltvTimeMs(m[1]);
      const eMs = parseXmltvTimeMs(m[2]);
      if (!sMs || eMs <= sMs || eMs < winStart || sMs > winEnd) continue;
      const cid = m[3];
      const body = m[4];
      const tm = body.match(/<title[^>]*>([\s\S]*?)<\/title>/i);
      if (!tm) continue;
      const title = decodeXmlEntities(tm[1]).trim();
      if (!title) continue;
      const stm = body.match(/<sub-title[^>]*>([\s\S]*?)<\/sub-title>/i);
      const subTitle = stm ? decodeXmlEntities(stm[1]).trim().slice(0, 120) : "";
      const dm = body.match(/<desc[^>]*>([\s\S]*?)<\/desc>/i);
      const desc = dm ? decodeXmlEntities(dm[1]).trim().slice(0, 260) : "";
      const pim = body.match(/<icon\s+src="([^"]+)"/i);
      const iconUrl = pim && pim[1] ? pim[1].trim() : "";
      if (!idToProgs.has(cid)) idToProgs.set(cid, []);
      idToProgs.get(cid).push({ title, subTitle, desc, iconUrl, startMs: sMs, stopMs: eMs });
    }

    const epgMap = {};
    const logoMap = {};
    for (const [cid, names] of idToNames.entries()) {
      const progs = (idToProgs.get(cid) || []).sort((a, b) => a.startMs - b.startMs);
      const icon = idToIcon.get(cid) || "";
      const keys = new Set([...names, cid.split(".")[0]].map(normalizeTvEpgKey).filter(Boolean));
      for (const k of keys) {
        if (icon && !logoMap[k]) logoMap[k] = icon;
        if (progs.length && !epgMap[k]) epgMap[k] = { channelName: names[0] || cid, icon, schedule: progs };
      }
    }
    return { epgMap, logoMap };
  }

  let webTvEpgLoading = false;
  async function loadWebTvEpg(includeFull = true) {
    const now = Date.now();
    if (state.tvEpgFetchedAt && (now - state.tvEpgFetchedAt) < 25 * 60 * 1000 && (!includeFull || state.tvEpgLoadedFull)) {
      return;
    }
    if (webTvEpgLoading) return;
    webTvEpgLoading = true;
    try {
      const fetchXml = async (url) => {
        const res = await fetch(url, { mode: "cors" });
        if (!res.ok) return "";
        return await res.text();
      };
      if (!Object.keys(state.tvEpgMap).length) {
        const tntXml = await fetchXml("https://xmltvfr.fr/xmltv/xmltv_tnt.xml");
        if (tntXml) {
          const { epgMap, logoMap } = parseXmltvText(tntXml, Date.now());
          Object.assign(state.tvEpgMap, epgMap);
          Object.assign(state.tvEpgLogos, logoMap);
          state.tvEpgFetchedAt = Date.now();
          if (isProfileTvMode() && !document.getElementById("tab-home")?.classList.contains("hidden")) renderTvGrid();
          if (state.isLiveTvPlayback) updateTvBoxHudEpgNow();
        }
      }
      if (includeFull) {
        const fullXml = await fetchXml("https://xmltvfr.fr/xmltv/xmltv_fr.xml");
        if (fullXml) {
          const { epgMap, logoMap } = parseXmltvText(fullXml, Date.now());
          Object.assign(state.tvEpgMap, epgMap);
          Object.assign(state.tvEpgLogos, logoMap);
          state.tvEpgLoadedFull = true;
          state.tvEpgFetchedAt = Date.now();
          if (isProfileTvMode() && !document.getElementById("tab-home")?.classList.contains("hidden")) renderTvGrid();
          if (state.isLiveTvPlayback) updateTvBoxHudEpgNow();
        }
      }
    } catch {} finally {
      webTvEpgLoading = false;
    }
  }

  function getWebTvEpg(ch) {
    if (!ch || !state.tvEpgMap) return null;
    const key = normalizeTvEpgKey(ch.name || "");
    if (!key) return null;
    let entry = state.tvEpgMap[key];
    if (!entry) {
      const keys = Object.keys(state.tvEpgMap);
      const match = keys.find(k => k.length >= 3 && ((key.startsWith(k) && key.length - k.length <= 4) || (k.startsWith(key) && k.length - key.length <= 4)))
        || keys.find(k => k.length >= 5 && (key.includes(k) || k.includes(key)));
      if (match) entry = state.tvEpgMap[match];
    }
    if (!entry || !entry.schedule?.length) return null;
    const now = Date.now();
    const list = entry.schedule;
    const idx = list.findIndex(p => now >= p.startMs && now < p.stopMs);
    const current = idx >= 0 ? list[idx] : null;
    const previous = idx > 0 ? list[idx - 1] : [...list].reverse().find(p => p.stopMs <= now) || null;
    const next = (idx >= 0 && idx + 1 < list.length) ? list[idx + 1] : list.find(p => p.startMs >= now) || null;
    const upcoming = list.filter(p => p.stopMs > now).slice(0, 12);
    return { channelName: entry.channelName, icon: entry.icon, previous, current, next, upcoming, schedule: list };
  }

  function formatEpgHmFr(ms) {
    if (!ms) return "";
    const d = new Date(ms);
    return `${String(d.getHours()).padStart(2, "0")}h${String(d.getMinutes()).padStart(2, "0")}`;
  }

  // Registre intégré officiel des logos couleur HD sur fond blanc (identique Freebox Pop / OQEE)
  const PTV_LOGO_BASE = "https://www.programme-tv.net/imgre/fit/~2~channel~";
  const OFFICIAL_FR_TV_BADGES = {
    tf1: { logo: `${PTV_LOGO_BASE}f2b6de26acc4dc3e.png/480x480/quality/100/tf1.png`, ring: "#1D4ED8" },
    france2: { logo: `${PTV_LOGO_BASE}606394a5b095653a.png/480x480/quality/100/france-2.png`, ring: "#E11D48" },
    france3: { logo: `${PTV_LOGO_BASE}61eebbb6e38360ae.png/480x480/quality/100/france-3.png`, ring: "#0284C7" },
    canalplus: { logo: `${PTV_LOGO_BASE}897223a57e2e8ae5.png/480x480/quality/100/canal.png`, ring: "#111827" },
    france5: { logo: `${PTV_LOGO_BASE}5f611b705ca3f017.png/480x480/quality/100/france-5.png`, ring: "#16A34A" },
    m6: { logo: `${PTV_LOGO_BASE}46c2dbade9ac9fed.png/480x480/quality/100/m6.png`, ring: "#1E3A8A" },
    arte: { logo: `${PTV_LOGO_BASE}d6bb7624abff43ac.png/480x480/quality/100/arte.png`, ring: "#EA580C" },
    w9: { logo: `${PTV_LOGO_BASE}15acfc705e2d4dd8.png/480x480/quality/100/w9.png`, ring: "#7C3AED" },
    tmc: { logo: `${PTV_LOGO_BASE}b2c9618d914140d0.png/480x480/quality/100/tmc.png`, ring: "#2563EB" },
    tfx: { logo: `${PTV_LOGO_BASE}71e551462d6114e5.png/480x480/quality/100/tfx.png`, ring: "#E11D48" },
    lcp: { logo: `${PTV_LOGO_BASE}080eb27517dd16c6.png/480x480/quality/100/la-chaine-parlementaire.png`, ring: "#1D4ED8" },
    france4: { logo: `${PTV_LOGO_BASE}e02946cfb82e5310.png/480x480/quality/100/france-4.png`, ring: "#7C3AED" },
    bfmtv: { logo: `${PTV_LOGO_BASE}9048e02338fb1134.png/480x480/quality/100/bfmtv.png`, ring: "#1D4ED8" },
    cnews: { logo: `${PTV_LOGO_BASE}952ec4ae63b20c1b.png/480x480/quality/100/cnews.png`, ring: "#DC2626" },
    cstar: { logo: `${PTV_LOGO_BASE}9583d8a6fa9d6ade.png/480x480/quality/100/cstar.png`, ring: "#111827" },
    gulli: { logo: `${PTV_LOGO_BASE}059a8175b83117fd.png/480x480/quality/100/gulli.png`, ring: "#16A34A" },
    t18: { logo: `${PTV_LOGO_BASE}3deccc95e7e75463.png/480x480/quality/100/t18.png`, ring: "#2563EB" },
    novo19: { logo: `${PTV_LOGO_BASE}113b817bb2e5c3a6.png/480x480/quality/100/novo19.png`, ring: "#0284C7" },
    tf1seriesfilms: { logo: `${PTV_LOGO_BASE}3104ccb3015a8669.png/480x480/quality/100/tf1-series-films.png`, ring: "#1D4ED8" },
    lequipe: { logo: `${PTV_LOGO_BASE}060edf53b072af43.png/480x480/quality/100/l-equipe.png`, ring: "#DC2626" },
    "6ter": { logo: `${PTV_LOGO_BASE}ceee54072118570a.png/480x480/quality/100/6ter.png`, ring: "#16A34A" },
    rmcstory: { logo: `${PTV_LOGO_BASE}56b83775344955b8.png/480x480/quality/100/rmc-story.png`, ring: "#DC2626" },
    rmcdecouverte: { logo: `${PTV_LOGO_BASE}a95c9fa646201300.png/480x480/quality/100/rmc-decouverte.png`, ring: "#0EA5E9" },
    rmclife: { logo: `${PTV_LOGO_BASE}91bf2b7762746d0c.png/480x480/quality/100/rmc-life.png`, ring: "#E11D48" },
    cherie25: { logo: `${PTV_LOGO_BASE}91bf2b7762746d0c.png/480x480/quality/100/rmc-life.png`, ring: "#E11D48" },
    lci: { logo: `${PTV_LOGO_BASE}1314d39cfeea2a5c.png/480x480/quality/100/lci-la-chaine-info.png`, ring: "#1D4ED8" },
    franceinfo: { logo: `${PTV_LOGO_BASE}367eff2d23ab1357.png/480x480/quality/100/franceinfo.png`, ring: "#EAB308" },
    canalplusgrandecran: { logo: `${PTV_LOGO_BASE}6826f74c606125a6.png/480x480/quality/100/canal-grand-ecran.png`, ring: "#111827" },
    canalplusboxoffice: { logo: `${PTV_LOGO_BASE}69a3e9057bb45421.png/480x480/quality/100/canal-box-office.png`, ring: "#111827" },
    canalpluscinema: { logo: `${PTV_LOGO_BASE}0b078790aeb2d121.png/480x480/quality/100/canal-cinema.png`, ring: "#DC2626" },
    canalpluscinemas: { logo: `${PTV_LOGO_BASE}0b078790aeb2d121.png/480x480/quality/100/canal-cinema.png`, ring: "#DC2626" },
    canalplusdocs: { logo: `${PTV_LOGO_BASE}b0dab3f2632272a9.png/480x480/quality/100/canal-docs.png`, ring: "#0284C7" },
    canalpluskids: { logo: `${PTV_LOGO_BASE}a0c591e8c97c5f9d.png/480x480/quality/100/canal-kids.png`, ring: "#F59E0B" },
    canalplusfoot: { logo: `${PTV_LOGO_BASE}335ee2c06aacae64.png/480x480/quality/100/canal-foot.png`, ring: "#16A34A" },
    canalplussport: { logo: `${PTV_LOGO_BASE}2b97b0fb1264c28d.png/480x480/quality/100/canal-sport.png`, ring: "#EAB308" },
    canalplussport360: { logo: `${PTV_LOGO_BASE}c883cdc8949cc276.png/480x480/quality/100/canal-sport-360.png`, ring: "#EAB308" },
    canalpluspremierleague: { logo: `${PTV_LOGO_BASE}6f1b7ba211ef9b56.png/480x480/quality/100/canal-premier-league.png`, ring: "#7C3AED" },
    beinsports1: { logo: `${PTV_LOGO_BASE}8884f09c3361af44.png/480x480/quality/100/bein-sports-1.png`, ring: "#6D28D9" },
    beinsports2: { logo: `${PTV_LOGO_BASE}2fa633f39d6c3033.png/480x480/quality/100/bein-sports-2.png`, ring: "#6D28D9" },
    beinsports3: { logo: `${PTV_LOGO_BASE}d5aee128665b32a9.png/480x480/quality/100/bein-sports-3.png`, ring: "#6D28D9" },
    beinsportsmax4: { logo: `${PTV_LOGO_BASE}f477968320ad7f2d.png/480x480/quality/100/bein-sports-max-4.png`, ring: "#6D28D9" },
    beinsportsmax5: { logo: `${PTV_LOGO_BASE}c4ea43a2003fd8f8.png/480x480/quality/100/bein-sports-max-5.png`, ring: "#6D28D9" },
    beinsportsmax6: { logo: `${PTV_LOGO_BASE}1c56a2b0848f53c9.png/480x480/quality/100/bein-sports-max-6.png`, ring: "#6D28D9" },
    beinsportsmax7: { logo: `${PTV_LOGO_BASE}3f6b355dbbc53d15.png/480x480/quality/100/bein-sports-max-7.png`, ring: "#6D28D9" },
    beinsportsmax8: { logo: `${PTV_LOGO_BASE}d158ab4de3140d50.png/480x480/quality/100/bein-sports-max-8.png`, ring: "#6D28D9" },
    beinsportsmax9: { logo: `${PTV_LOGO_BASE}3149edbf3b3b1738.png/480x480/quality/100/bein-sports-max-9.png`, ring: "#6D28D9" },
    beinsportsmax10: { logo: `${PTV_LOGO_BASE}57cc7cfcf4f15450.png/480x480/quality/100/bein-sports-max-10.png`, ring: "#6D28D9" },
    eurosport1: { logo: `${PTV_LOGO_BASE}277882f801bd3f7b.png/480x480/quality/100/eurosport-1.png`, ring: "#1D4ED8" },
    eurosport2: { logo: `${PTV_LOGO_BASE}196acf0142c66a68.png/480x480/quality/100/eurosport-2.png`, ring: "#1D4ED8" },
    rmcsport1: { logo: `${PTV_LOGO_BASE}e08d0f4124b46a3e.png/480x480/quality/100/rmc-sport-1.png`, ring: "#DC2626" },
    rmcsport2: { logo: `${PTV_LOGO_BASE}7123b0e700cbccac.png/480x480/quality/100/rmc-sport-2.png`, ring: "#DC2626" },
    infosportplus: { logo: `${PTV_LOGO_BASE}fa910210e6776e9a.png/480x480/quality/100/infosport.png`, ring: "#DC2626" },
    golfplus: { logo: `${PTV_LOGO_BASE}222f4c51ddee1398.png/480x480/quality/100/golf.png`, ring: "#16A34A" },
    automoto: { logo: `${PTV_LOGO_BASE}af9996c05345acc0.png/480x480/quality/100/automoto.png`, ring: "#DC2626" },
    equidia: { logo: `${PTV_LOGO_BASE}cef3a55acddd13b3.png/480x480/quality/100/equidia.png`, ring: "#16A34A" },
    ocs: { logo: `${PTV_LOGO_BASE}7246bab97d61b8e2.png/480x480/quality/100/cine-premier.png`, ring: "#EA580C" },
    cinepluspremier: { logo: `${PTV_LOGO_BASE}7246bab97d61b8e2.png/480x480/quality/100/cine-premier.png`, ring: "#EA580C" },
    cineplusfrisson: { logo: `${PTV_LOGO_BASE}75b212bb20dd0d9f.png/480x480/quality/100/cine-frisson.png`, ring: "#DC2626" },
    cineplusemotion: { logo: `${PTV_LOGO_BASE}a4315e8ee099e046.png/480x480/quality/100/cine-emotion.png`, ring: "#EC4899" },
    cineplusfamily: { logo: `${PTV_LOGO_BASE}aa3a208e4af5aa5c.png/480x480/quality/100/cine-famiz.png`, ring: "#F59E0B" },
    cineplusfamiz: { logo: `${PTV_LOGO_BASE}aa3a208e4af5aa5c.png/480x480/quality/100/cine-famiz.png`, ring: "#F59E0B" },
    cineplusclassic: { logo: `${PTV_LOGO_BASE}2d69cbbd735c68d3.png/480x480/quality/100/cine-classic.png`, ring: "#6B7280" },
    cineplusfestival: { logo: `${PTV_LOGO_BASE}1bda9959c4080bd1.png/480x480/quality/100/cine-club.png`, ring: "#7C3AED" },
    parispremiere: { logo: `${PTV_LOGO_BASE}ecf598fd002ccb9a.png/480x480/quality/100/paris-premiere.png`, ring: "#EAB308" },
    teva: { logo: `${PTV_LOGO_BASE}4421904d874fa072.png/480x480/quality/100/teva.png`, ring: "#EC4899" },
    rtl9: { logo: `${PTV_LOGO_BASE}39e76725dfcc33a3.png/480x480/quality/100/rtl-9.png`, ring: "#DC2626" },
    ab1: { logo: `${PTV_LOGO_BASE}a15b4a2cb74dfd54.png/480x480/quality/100/ab-1.png`, ring: "#EA580C" },
    serieclub: { logo: `${PTV_LOGO_BASE}a341f0fb3b68e0be.png/480x480/quality/100/serieclub.png`, ring: "#7C3AED" },
    polarplus: { logo: `${PTV_LOGO_BASE}138de7b2386a5c10.png/480x480/quality/100/polar.png`, ring: "#111827" },
    tvbreizh: { logo: `${PTV_LOGO_BASE}eda4c23255b4fed2.png/480x480/quality/100/tvbreizh.png`, ring: "#111827" },
    tcmcinema: { logo: `${PTV_LOGO_BASE}1380c434ba314175.png/480x480/quality/100/tcm-cinema.png`, ring: "#DC2626" },
    warnertv: { logo: `${PTV_LOGO_BASE}6d75450123e766d6.png/480x480/quality/100/warner-tv.png`, ring: "#1D4ED8" },
    "13emerue": { logo: `${PTV_LOGO_BASE}c7a8275787244ffe.png/480x480/quality/100/13eme-rue.png`, ring: "#DC2626" },
    comedieplus: { logo: `${PTV_LOGO_BASE}b419616020702bc2.png/480x480/quality/100/comedie.png`, ring: "#F59E0B" },
    comedycentral: { logo: `${PTV_LOGO_BASE}9c61401af35f66ed.png/480x480/quality/100/comedy-central.png`, ring: "#111827" },
    novelas: { logo: `${PTV_LOGO_BASE}f3163a740d07c24f.png/480x480/quality/100/novelas-tv.png`, ring: "#EC4899" },
    discoverychannel: { logo: `${PTV_LOGO_BASE}14a98ca33c9c2ff1.png/480x480/quality/100/discovery-channel.png`, ring: "#0284C7" },
    nationalgeographic: { logo: `${PTV_LOGO_BASE}c00912008deb7144.png/480x480/quality/100/national-geographic.png`, ring: "#EAB308" },
    natgeowild: { logo: `${PTV_LOGO_BASE}14a37deb1ba9efc4.png/480x480/quality/100/nat-geo-wild.png`, ring: "#EAB308" },
    planeteplus: { logo: `${PTV_LOGO_BASE}475677d45988adc5.png/480x480/quality/100/planete.png`, ring: "#0284C7" },
    ushuaiatv: { logo: `${PTV_LOGO_BASE}778073cbbd827d7a.png/480x480/quality/100/ushuaia-tv.png`, ring: "#16A34A" },
    histoire: { logo: `${PTV_LOGO_BASE}354060da3ea6eca2.png/480x480/quality/100/histoire-tv.png`, ring: "#B45309" },
    toutelhistoire: { logo: `${PTV_LOGO_BASE}37b4a846e6d5f66d.png/480x480/quality/100/toute-l-histoire.png`, ring: "#B45309" },
    animaux: { logo: `${PTV_LOGO_BASE}d5bfad7c376468c6.png/480x480/quality/100/animaux.png`, ring: "#16A34A" },
    scienceetvietv: { logo: `${PTV_LOGO_BASE}b6e7fa007605d89d.png/480x480/quality/100/science-vie-tv.png`, ring: "#DC2626" },
    chasseetpeche: { logo: `${PTV_LOGO_BASE}1da0d9af361d68eb.png/480x480/quality/100/chasse-et-peche.png`, ring: "#15803D" },
    trek: { logo: `${PTV_LOGO_BASE}12312ff19aafd42a.png/480x480/quality/100/trek.png`, ring: "#16A34A" },
    crimedistrict: { logo: `${PTV_LOGO_BASE}1bcbad6f4e80e540.png/480x480/quality/100/crime-district.png`, ring: "#DC2626" },
    disneychannel: { logo: `${PTV_LOGO_BASE}ab11120cc94674c8.png/480x480/quality/100/disney-channel.png`, ring: "#2563EB" },
    disneyjunior: { logo: `${PTV_LOGO_BASE}a8f41a637b5bb2b8.png/480x480/quality/100/disney-junior.png`, ring: "#EC4899" },
    cartoonnetwork: { logo: `${PTV_LOGO_BASE}98316e754a46584c.png/480x480/quality/100/cartoon-network.png`, ring: "#111827" },
    boomerang: { logo: `${PTV_LOGO_BASE}2d1423f31cdcab25.png/480x480/quality/100/boomerang.png`, ring: "#0284C7" },
    canalj: { logo: `${PTV_LOGO_BASE}af78921dcd4437f4.png/480x480/quality/100/canal-j.png`, ring: "#F59E0B" },
    tiji: { logo: `${PTV_LOGO_BASE}bca7f0d3d25813cd.png/480x480/quality/100/tiji.png`, ring: "#EC4899" },
    piwiplus: { logo: `${PTV_LOGO_BASE}c35f8535cf204eb6.png/480x480/quality/100/piwi.png`, ring: "#F59E0B" },
    teletoonplus: { logo: `${PTV_LOGO_BASE}4812394f3595c85a.png/480x480/quality/100/teletoon.png`, ring: "#0284C7" },
    nickelodeon: { logo: `${PTV_LOGO_BASE}96073033160e9e0f.png/480x480/quality/100/nickelodeon.png`, ring: "#EA580C" },
    nickelodeonjunior: { logo: `${PTV_LOGO_BASE}4978e09688e54ba3.png/480x480/quality/100/nickelodeon-junior.png`, ring: "#0284C7" },
    mangas: { logo: `${PTV_LOGO_BASE}a624ee4f7be827c4.png/480x480/quality/100/mangas.png`, ring: "#EA580C" },
    euronews: { logo: `${PTV_LOGO_BASE}648eb1fd8a151da0.png/480x480/quality/100/euronews.png`, ring: "#1D4ED8" },
    france24: { logo: `${PTV_LOGO_BASE}afbbeba076c073d9.png/480x480/quality/100/france-24.png`, ring: "#0284C7" },
    bfmbusiness: { logo: `${PTV_LOGO_BASE}7eb91da112d351e5.png/480x480/quality/100/bfm-business.png`, ring: "#1D4ED8" },
    tv5monde: { logo: `${PTV_LOGO_BASE}0231873fab336015.png/480x480/quality/100/tv5monde.png`, ring: "#0284C7" },
    nrjhits: { logo: `${PTV_LOGO_BASE}5fcf445d3654fc44.png/480x480/quality/100/nrj-hits.png`, ring: "#DC2626" },
    m6music: { logo: `${PTV_LOGO_BASE}b4eb6aa19b3ef5f1.png/480x480/quality/100/m6-music.png`, ring: "#7C3AED" },
    mezzo: { logo: `${PTV_LOGO_BASE}f9c76c49decc08ac.png/480x480/quality/100/mezzo.png`, ring: "#DC2626" },
    rfmtv: { logo: `${PTV_LOGO_BASE}c4e3c171a764c4e1.png/480x480/quality/100/rfm-tv.png`, ring: "#1D4ED8" },
    melodytv: { logo: `${PTV_LOGO_BASE}627c155dadd4f6ca.png/480x480/quality/100/melody.png`, ring: "#EA580C" },
    mcm: { logo: `${PTV_LOGO_BASE}9f3991bdc4b3b017.png/480x480/quality/100/mcm.png`, ring: "#DC2626" }
  };

  function getOfficialFrTvBadge(channelName) {
    const key = normalizeTvEpgKey(channelName || "");
    if (!key) return null;
    if (OFFICIAL_FR_TV_BADGES[key]) return OFFICIAL_FR_TV_BADGES[key];
    if (key.startsWith("france3")) return OFFICIAL_FR_TV_BADGES.france3;
    if (key.startsWith("bfm")) return OFFICIAL_FR_TV_BADGES.bfmtv;
    if (key.startsWith("beinsportsmax")) return OFFICIAL_FR_TV_BADGES.beinsportsmax4;
    if (key.startsWith("beinsports")) return OFFICIAL_FR_TV_BADGES.beinsports1;
    if (key.startsWith("rmcsport")) return OFFICIAL_FR_TV_BADGES.rmcsport1;
    if (key.startsWith("canalpluslive") || key.startsWith("canalplus")) return OFFICIAL_FR_TV_BADGES.canalplus;
    if (key.startsWith("tf1") && !key.includes("series")) return OFFICIAL_FR_TV_BADGES.tf1;
    const pref = Object.keys(OFFICIAL_FR_TV_BADGES).find(k => k.length >= 4 && key.startsWith(k));
    return pref ? OFFICIAL_FR_TV_BADGES[pref] : null;
  }

  function getWebOqeeBadgeInfo(ch) {
    if (!ch) return { logoUrl: "", isLightBg: true, ringColor: "#D1D5DB" };
    const official = getOfficialFrTvBadge(ch.name);
    if (official) return { logoUrl: official.logo, isLightBg: true, ringColor: official.ring };
    const key = normalizeTvEpgKey(ch.name || "");
    if (key && state.tvEpgLogos) {
      const xmlLogo = state.tvEpgLogos[key]
        || state.tvEpgLogos[Object.keys(state.tvEpgLogos).find(k => k.length >= 3 && ((key.startsWith(k) && key.length - k.length <= 3) || (k.startsWith(key) && k.length - key.length <= 3))) || ""];
      if (xmlLogo) return { logoUrl: xmlLogo, isLightBg: true, ringColor: "#D1D5DB" };
    }
    const own = String(ch.poster || ch.background || "").trim();
    if (own) return { logoUrl: own, isLightBg: false, ringColor: "rgba(255,255,255,0.65)" };
    return { logoUrl: "", isLightBg: true, ringColor: "#D1D5DB" };
  }

  function getWebBestTvLogo(ch) {
    const official = getOfficialFrTvBadge(ch?.name);
    if (official) return official.logo;
    const key = normalizeTvEpgKey(ch?.name || "");
    if (key && state.tvEpgLogos) {
      if (state.tvEpgLogos[key]) return state.tvEpgLogos[key];
      const k2 = Object.keys(state.tvEpgLogos).find(k => k.length >= 3 && ((key.startsWith(k) && key.length - k.length <= 3) || (k.startsWith(key) && k.length - key.length <= 3)));
      if (k2) return state.tvEpgLogos[k2];
    }
    return String(ch?.poster || ch?.background || "").trim();
  }

  function formatEpgRange(prog) {
    if (!prog) return "—";
    const f = (ms) => {
      const d = new Date(ms);
      return `${String(d.getHours()).padStart(2, "0")}:${String(d.getMinutes()).padStart(2, "0")}`;
    };
    return `${f(prog.startMs)} – ${f(prog.stopMs)}`;
  }

  function formatTvClock() {
    const d = new Date();
    return `${String(d.getHours()).padStart(2, "0")}:${String(d.getMinutes()).padStart(2, "0")}`;
  }

  function openWebTvActionMenu(ch) {
    const fav = isTvChannelFav(ch);
    openGlobalWebActionSheet(`${ch.channelNumber ? ch.channelNumber + " • " : ""}${ch.name}`, [
      { label: "▶ Regarder en direct", onClick: () => openTvChannel(ch) },
      {
        label: fav ? "★ Retirer des Favoris TV" : "☆ Ajouter aux Favoris TV",
        onClick: () => {
          toggleTvFavorite(ch);
          showToast(isTvChannelFav(ch) ? "⭐ Ajouté aux Favoris TV" : "Retiré des Favoris TV");
        }
      }
    ]);
  }

  function createTvChannelCard(ch, indexNum) {
    const card = document.createElement("div");
    card.className = "tv-channel-card";
    card.setAttribute("role", "button");
    card.tabIndex = 0;
    card.setAttribute("aria-label", `Chaîne ${indexNum} : ${ch.name}, ${ch.category || "TV en direct"}`);

    const logo = getWebBestTvLogo(ch);
    const epg = getWebTvEpg(ch);
    const curProg = epg?.current || null;
    const pct = curProg ? Math.max(0, Math.min(100, ((Date.now() - curProg.startMs) / Math.max(1, curProg.stopMs - curProg.startMs)) * 100)) : 0;
    const initials = String(ch.name || "TV").replace(/[^A-Za-z0-9+]/g, " ").trim().split(/\s+/).slice(0, 2).map(w => w.slice(0, 3)).join(" ").toUpperCase() || "TV";
    const fav = isTvChannelFav(ch);

    card.innerHTML = `
      <div class="tv-ch-logo-box">
        ${logo ? `<img src="${escapeHtml(logo)}" alt="" loading="lazy" />` : `<span class="tv-ch-monogram">${escapeHtml(initials)}</span>`}
        <div class="tv-ch-overlay-top">
          <span class="tv-ch-num">${indexNum}</span>
          <div class="tv-ch-badges">
            <span class="tv-ch-live-tag">DIRECT</span>
            <button class="tv-ch-fav-btn ${fav ? "is-fav" : ""}" type="button" aria-label="${fav ? "Retirer des favoris TV" : "Ajouter aux favoris TV"}">${fav ? "★" : "☆"}</button>
          </div>
        </div>
        ${curProg ? `<div class="tv-ch-epg-bar"><div class="tv-ch-epg-bar-fill" style="width:${pct.toFixed(1)}%"></div></div>` : ""}
      </div>
      <div class="tv-ch-foot">
        <span class="tv-ch-name">${escapeHtml(ch.name)}</span>
        <span class="tv-ch-cat">${escapeHtml(curProg ? curProg.title : (ch.category || "TV en direct"))}</span>
      </div>
    `;

    const favBtn = card.querySelector(".tv-ch-fav-btn");
    favBtn?.addEventListener("click", (ev) => {
      ev.stopPropagation();
      toggleTvFavorite(ch);
      favBtn.classList.toggle("is-fav", isTvChannelFav(ch));
      favBtn.textContent = isTvChannelFav(ch) ? "★" : "☆";
    });
    bindLongPressGesture(card, () => openWebTvActionMenu(ch));
    card.addEventListener("click", () => openTvChannel(ch));
    card.addEventListener("keydown", (ev) => {
      if (ev.key === "Enter" || ev.key === " ") {
        ev.preventDefault();
        openTvChannel(ch);
      }
    });
    return card;
  }

  let tvBoxClockTimer = null;
  let webTvDrawerTab = "all"; // "all" | "favs"
  let webTvDrawerIdx = 0;
  let webTvStripOpen = false;
  let webTvStripIdx = 0;
  let webTvInfoOpen = false;

  function getWebTvDrawerChannels() {
    const p = activeProfile();
    const favs = loadTvFavsForProfile(p);
    if (webTvDrawerTab === "favs" && favs.length) return favs;
    const all = state.tvChannels || [];
    const frOnly = all.filter(isWebFrenchHomeChannel);
    const base = frOnly.length ? frOnly : all;
    const cur = state.activeTvChannel;
    if (cur && !base.some(c => `${c.type}:${c.id}` === `${cur.type}:${cur.id}`)) {
      return [cur, ...base];
    }
    return base;
  }

  function openWebTvOqeeDrawer() {
    if (!state.isLiveTvPlayback) return;
    loadWebTvEpg(true);
    webTvStripOpen = false;
    webTvStripIdx = 0;
    webTvInfoOpen = false;
    document.getElementById("tv-box-info-card")?.classList.add("hidden");
    const list = getWebTvDrawerChannels();
    const cur = state.activeTvChannel;
    const idx = cur ? list.findIndex(c => `${c.type}:${c.id}` === `${cur.type}:${cur.id}`) : 0;
    webTvDrawerIdx = idx >= 0 ? idx : 0;
    hideHud(true);
    clearTimeout(hudHideTimer);
    renderWebTvEpgDrawer();
    document.getElementById("tv-epg-drawer")?.classList.remove("hidden");
  }

  function closeWebTvOqeeDrawer() {
    webTvStripOpen = false;
    webTvStripIdx = 0;
    document.getElementById("tv-epg-drawer")?.classList.add("hidden");
  }

  function confirmWebTvDrawerZap() {
    const list = getWebTvDrawerChannels();
    const ch = list[webTvDrawerIdx];
    const cur = state.activeTvChannel;
    closeWebTvOqeeDrawer();
    if (ch && (!cur || `${cur.type}:${cur.id}` !== `${ch.type}:${ch.id}`)) {
      openTvChannel(ch);
    }
  }

  function updateTvBoxHudEpgNow() {
    const ch = state.activeTvChannel;
    if (!ch) return;
    const logo = getWebBestTvLogo(ch);
    const epg = getWebTvEpg(ch);
    const curP = epg?.current || null;
    const fav = isTvChannelFav(ch);

    const clockEl = document.getElementById("tv-box-clock");
    if (clockEl) clockEl.textContent = formatTvClock();

    const badgeInfo = getWebOqeeBadgeInfo(ch);
    const logoEl = document.getElementById("tv-box-logo");
    if (logoEl) {
      const mono = escapeHtml(String(ch.name || "TV").slice(0, 3).toUpperCase());
      logoEl.classList.toggle("is-dark-badge", !badgeInfo.isLightBg);
      logoEl.style.borderColor = badgeInfo.ringColor || "rgba(255,255,255,0.88)";
      if (badgeInfo.logoUrl) {
        logoEl.innerHTML = `<img src="${escapeHtml(badgeInfo.logoUrl)}" alt="${escapeHtml(ch.name || "TV")}" onerror="this.remove();this.parentElement.textContent='${mono}'" />`;
      } else {
        logoEl.textContent = String(ch.name || "TV").slice(0, 3).toUpperCase();
      }
    }
    const titleEl = document.getElementById("tv-box-prog-title");
    if (titleEl) titleEl.textContent = curP ? curP.title : (ch.name || "TV en direct");
    const subEl = document.getElementById("tv-box-prog-sub");
    if (subEl) {
      subEl.textContent = (curP && curP.subTitle) ? curP.subTitle : (curP ? (ch.name || "") : (ch.category || "TV en direct"));
    }

    // Encart Infos programme optionnel
    const infoCard = document.getElementById("tv-box-info-card");
    if (infoCard) {
      infoCard.classList.toggle("hidden", !webTvInfoOpen);
      if (webTvInfoOpen) {
        const hEl = document.getElementById("tv-box-info-head");
        const dEl = document.getElementById("tv-box-info-desc");
        const nEl = document.getElementById("tv-box-info-next");
        if (hEl) hEl.textContent = curP ? `${curP.title} • ${formatEpgHmFr(curP.startMs)} - ${formatEpgHmFr(curP.stopMs)}` : (ch.name || "TV en direct");
        if (dEl) dEl.textContent = curP?.desc || `Chaîne : ${ch.name} • Diffusion en direct`;
        if (nEl) nEl.textContent = epg?.next ? `À suivre (${formatEpgHmFr(epg.next.startMs)}) : ${epg.next.title}` : "";
      }
    }
    document.getElementById("btn-tv-info")?.classList.toggle("is-active", webTvInfoOpen);

    // Badge EN DIRECT vs Différé -MM:SS + curseur blanc sur la timeline (Photo 3)
    let behindSec = 0;
    try {
      if (videoEl.seekable && videoEl.seekable.length > 0) {
        const liveEnd = videoEl.seekable.end(videoEl.seekable.length - 1);
        if (Number.isFinite(liveEnd) && liveEnd > 5) {
          behindSec = Math.max(0, Math.floor(liveEnd - videoEl.currentTime));
        }
      }
    } catch {}
    const isShift = behindSec >= 8;
    let pct = curP
      ? Math.max(6, Math.min(96, ((Date.now() - curP.startMs) / Math.max(1, curP.stopMs - curP.startMs)) * 100))
      : 88;
    if (isShift) pct = Math.max(8, pct - Math.min(35, (behindSec / 3600) * 100));

    const barEl = document.getElementById("tv-box-epg-bar");
    const dotEl = document.getElementById("tv-box-timeline-dot");
    const badge = document.getElementById("tv-box-live-badge");
    const badgeTxt = document.getElementById("tv-box-live-txt");
    if (barEl) barEl.style.width = `${pct.toFixed(1)}%`;
    if (dotEl) dotEl.style.left = `${pct.toFixed(1)}%`;
    if (badge) {
      badge.style.left = `${Math.max(10, Math.min(90, pct)).toFixed(1)}%`;
      badge.classList.toggle("is-timeshift", isShift);
    }
    if (badgeTxt) {
      badgeTxt.textContent = isShift
        ? `Différé -${String(Math.floor(behindSec / 60)).padStart(2, "0")}:${String(behindSec % 60).padStart(2, "0")}`
        : "En direct";
    }

    const startEl = document.getElementById("tv-box-time-start");
    const endEl = document.getElementById("tv-box-time-end");
    if (startEl) startEl.textContent = curP ? formatEpgHmFr(curP.startMs) : "Direct";
    if (endEl) endEl.textContent = curP ? formatEpgHmFr(curP.stopMs) : formatTvClock();

    const favBtn = document.getElementById("btn-tv-player-fav");
    if (favBtn) {
      favBtn.innerHTML = `${fav ? "★" : "☆"} <span>Favori</span>`;
      favBtn.classList.toggle("is-fav", fav);
    }
    const playBtn = document.getElementById("btn-tv-play-pause");
    if (playBtn) playBtn.textContent = videoEl.paused ? "▶" : "⏸";

    // Bouton Flux TOUJOURS visible pour changer de source si besoin
    const srcBtn = document.getElementById("btn-tv-open-sources");
    if (srcBtn) {
      const cnt = (state.activeStreams || []).length;
      srcBtn.classList.remove("hidden");
      srcBtn.innerHTML = cnt > 1 ? `📡 <span>Flux (${cnt})</span>` : `📡 <span>Flux</span>`;
    }
  }

  function restartWebLiveFromStart() {
    if (!state.isLiveTvPlayback) return;
    showHud(true);
    try {
      const minT = (videoEl.seekable && videoEl.seekable.length > 0) ? videoEl.seekable.start(0) : 0;
      videoEl.currentTime = Math.max(0, minT);
      videoEl.play().catch(() => {});
      showToast("↺ Reprise au début du tampon");
      updateTvBoxHudEpgNow();
    } catch {
      if (state.activeTvChannel) openTvChannel(state.activeTvChannel);
    }
  }

  function seekWebLiveTimeshift(deltaSec) {
    if (!state.isLiveTvPlayback) return;
    showHud(true);
    try {
      let minT = 0;
      let maxT = Number.isFinite(videoEl.duration) && videoEl.duration > 0 ? videoEl.duration : (videoEl.currentTime + 60);
      if (videoEl.seekable && videoEl.seekable.length > 0) {
        minT = videoEl.seekable.start(0);
        maxT = videoEl.seekable.end(videoEl.seekable.length - 1);
      }
      const target = Math.max(minT, Math.min(maxT, videoEl.currentTime + deltaSec));
      videoEl.currentTime = target;
      const lbl = deltaSec <= -60 ? `${Math.round(deltaSec / 60)} min` : deltaSec >= 60 ? `+${Math.round(deltaSec / 60)} min` : (deltaSec > 0 ? `+${deltaSec}s` : `${deltaSec}s`);
      showToast(`⏪ Contrôle du direct : ${lbl}`);
      updateTvBoxHudEpgNow();
    } catch {
      showToast("Retour arrière indisponible sur ce flux");
    }
  }

  function returnWebLiveToDirect() {
    if (!state.isLiveTvPlayback) return;
    showHud(true);
    try {
      if (hlsInstance && Number.isFinite(hlsInstance.liveSyncPosition) && hlsInstance.liveSyncPosition > 0) {
        videoEl.currentTime = hlsInstance.liveSyncPosition;
      } else if (videoEl.seekable && videoEl.seekable.length > 0) {
        videoEl.currentTime = Math.max(0, videoEl.seekable.end(videoEl.seekable.length - 1) - 1);
      } else if (state.activeTvChannel) {
        openTvChannel(state.activeTvChannel);
        return;
      }
      videoEl.play().catch(() => {});
      showToast("🔴 Retour au direct");
      updateTvBoxHudEpgNow();
    } catch {
      if (state.activeTvChannel) openTvChannel(state.activeTvChannel);
    }
  }

  function zapWebTvChannel(delta) {
    const list = getWebTvDrawerChannels();
    if (!list.length) return;
    const cur = state.activeTvChannel;
    const idx = cur ? list.findIndex(c => `${c.type}:${c.id}` === `${cur.type}:${cur.id}`) : -1;
    const nextIdx = idx < 0 ? 0 : ((idx + delta) % list.length + list.length) % list.length;
    openTvChannel(list[nextIdx]);
  }

  function buildOqeeProgCardHtml(prog, ch, logoUrl, isCurrent, isFocused) {
    const pct = (isCurrent && prog)
      ? Math.max(0, Math.min(100, ((Date.now() - prog.startMs) / Math.max(1, prog.stopMs - prog.startMs)) * 100))
      : 0;
    const artHtml = prog?.iconUrl
      ? `<img class="tv-oqee-prog-card-art" src="${escapeHtml(prog.iconUrl)}" alt="" loading="lazy" />`
      : (logoUrl ? `<img class="tv-oqee-prog-card-logo" src="${escapeHtml(logoUrl)}" alt="" loading="lazy" />` : "");
    const badgeText = isCurrent ? "EN DIRECT" : (prog ? formatEpgHmFr(prog.startMs) : "À suivre");
    const timeText = prog ? `${formatEpgHmFr(prog.startMs)} - ${formatEpgHmFr(prog.stopMs)}` : "";
    return `
      <div class="tv-oqee-prog-card ${isFocused ? "is-focused" : ""}">
        ${artHtml}
        <div class="tv-oqee-prog-card-grad"></div>
        <span class="tv-oqee-prog-card-badge ${isCurrent ? "is-now" : ""}">${escapeHtml(badgeText)}</span>
        <div class="tv-oqee-prog-card-body">
          <span class="tv-oqee-prog-card-title">${escapeHtml(prog ? prog.title : (ch.name || ""))}</span>
          ${timeText ? `<span class="tv-oqee-prog-card-time">${escapeHtml(timeText)}</span>` : ""}
          ${isCurrent && prog ? `<div class="tv-oqee-prog-card-bar"><span style="width:${pct.toFixed(1)}%"></span></div>` : ""}
        </div>
      </div>`;
  }

  function renderWebTvEpgDrawer() {
    const drawer = document.getElementById("tv-epg-drawer");
    if (!drawer) return;
    drawer.classList.toggle("strip-open", webTvStripOpen);

    const list = getWebTvDrawerChannels();
    if (list.length) {
      webTvDrawerIdx = Math.max(0, Math.min(list.length - 1, webTvDrawerIdx));
    } else {
      webTvDrawerIdx = 0;
    }

    const tabFavs = document.getElementById("btn-tv-tab-favs");
    const tabAll = document.getElementById("btn-tv-tab-all");
    const tabArrow = document.getElementById("tv-oqee-tab-arrow");
    tabFavs?.classList.toggle("active", webTvDrawerTab === "favs");
    tabAll?.classList.toggle("active", webTvDrawerTab === "all");
    if (tabArrow) tabArrow.textContent = webTvDrawerTab === "all" ? "←" : "→";

    const listEl = document.getElementById("tv-epg-list");
    if (listEl) {
      listEl.innerHTML = "";
      // Ordre ascendant vers le haut (001 - TF1 en bas, 002 - France 2 au-dessus, 003, 004... EXACT Photo 1 & 2 !)
      for (let i = list.length - 1; i >= 0; i--) {
        const ch = list[i];
        const isSel = i === webTvDrawerIdx;
        const chNum = ch.channelNumber || (i + 1);
        const numLabel = `${String(chNum).padStart(3, "0")} - ${ch.name}`;
        const itemEpg = getWebTvEpg(ch);
        const curP = itemEpg?.current || null;
        const itemBadge = getWebOqeeBadgeInfo(ch);
        const itemLogo = itemBadge.logoUrl;
        const itemMono = escapeHtml(String(ch.name || "TV").slice(0, 3).toUpperCase());

        const item = document.createElement("div");
        item.className = "tv-oqee-ch-item" + (isSel ? " is-highlighted" : "");
        item.dataset.idx = String(i);
        item.innerHTML = `
          <div class="tv-oqee-ch-main">
            <div class="tv-oqee-ch-badge ${itemBadge.isLightBg ? "" : "is-dark-badge"}" style="border-color:${escapeHtml(itemBadge.ringColor)}">${itemLogo ? `<img src="${escapeHtml(itemLogo)}" alt="${escapeHtml(ch.name || "TV")}" loading="lazy" onerror="this.remove();this.parentElement.textContent='${itemMono}'" />` : itemMono}</div>
            <div class="tv-oqee-ch-text">
              <span class="tv-oqee-ch-prog">${escapeHtml(curP ? curP.title : ch.name)}</span>
              <span class="tv-oqee-ch-numline">${escapeHtml(numLabel)}</span>
            </div>
            ${isSel ? `<button class="tv-oqee-watch-btn" type="button">Voir</button>` : ""}
          </div>
          ${(isSel && !webTvStripOpen) ? `
            <div class="tv-oqee-preview-row">
              <div class="tv-oqee-preview-card-wrap">${buildOqeeProgCardHtml(curP, ch, itemLogo, true, true)}</div>
              <button class="tv-oqee-expand-btn" type="button" aria-label="Programmes à venir">→</button>
            </div>` : ""}
        `;

        item.addEventListener("click", (ev) => {
          if (ev.target.closest(".tv-oqee-expand-btn") || ev.target.closest(".tv-oqee-preview-card-wrap")) {
            ev.stopPropagation();
            webTvStripOpen = true;
            webTvStripIdx = 0;
            renderWebTvEpgDrawer();
            return;
          }
          if (ev.target.closest(".tv-oqee-watch-btn") || isSel) {
            webTvDrawerIdx = i;
            confirmWebTvDrawerZap();
            return;
          }
          webTvDrawerIdx = i;
          webTvStripIdx = 0;
          renderWebTvEpgDrawer();
        });
        listEl.appendChild(item);
      }
      const activeRow = listEl.querySelector(".tv-oqee-ch-item.is-highlighted");
      if (activeRow) activeRow.scrollIntoView({ block: "nearest" });
    }

    // PHOTO 2 : Bandeau horizontal pleine largeur en bas
    const strip = document.getElementById("tv-oqee-strip");
    const highlightedCh = list[webTvDrawerIdx];
    if (strip) {
      if (webTvStripOpen && highlightedCh) {
        strip.classList.remove("hidden");
        const hEpg = getWebTvEpg(highlightedCh);
        const hLogo = getWebBestTvLogo(highlightedCh);
        const upcoming = hEpg?.upcoming?.length ? hEpg.upcoming : [hEpg?.current, hEpg?.next].filter(Boolean);
        if (upcoming.length) webTvStripIdx = Math.max(0, Math.min(upcoming.length - 1, webTvStripIdx));
        else webTvStripIdx = 0;

        const focusedProg = upcoming[webTvStripIdx] || hEpg?.current || null;
        const stTitle = document.getElementById("tv-oqee-strip-title");
        if (stTitle) {
          stTitle.textContent = focusedProg
            ? `${webTvStripIdx === 0 ? "EN COURS" : "À SUIVRE"} • ${formatEpgHmFr(focusedProg.startMs)} - ${formatEpgHmFr(focusedProg.stopMs)} • ${focusedProg.title}${focusedProg.subTitle ? ` — ${focusedProg.subTitle}` : ""}`
            : `${highlightedCh.name} • Programmes à venir`;
        }

        const cardsEl = document.getElementById("tv-oqee-strip-cards");
        if (cardsEl) {
          cardsEl.innerHTML = "";
          const cardsToRender = upcoming.length ? upcoming : [null];
          cardsToRender.forEach((prog, pIdx) => {
            const wrap = document.createElement("div");
            wrap.innerHTML = buildOqeeProgCardHtml(prog, highlightedCh, hLogo, pIdx === 0, pIdx === webTvStripIdx);
            const cardEl = wrap.firstElementChild;
            cardEl.addEventListener("click", () => {
              if (pIdx === webTvStripIdx || pIdx === 0) {
                confirmWebTvDrawerZap();
              } else {
                webTvStripIdx = pIdx;
                renderWebTvEpgDrawer();
              }
            });
            cardsEl.appendChild(cardEl);
          });
          const fCard = cardsEl.querySelector(".tv-oqee-prog-card.is-focused");
          if (fCard) fCard.scrollIntoView({ behavior: "smooth", inline: "center", block: "nearest" });
        }
      } else {
        strip.classList.add("hidden");
      }
    }
  }

  async function openTvChannel(ch) {
    const p = activeProfile();
    if (!p || !ch) return;
    saveLastTvChannel(ch, p);
    state.isLiveTvPlayback = true;
    state.activeTvChannel = ch;
    loadWebTvEpg(true);
    showPlayerLoadingImmediate(ch.name);

    const bases = [];
    if (ch.sourceBaseUrl) bases.push(ch.sourceBaseUrl);
    getProfileAllManifestUrls(p).forEach(u => {
      const b = baseUrl(u);
      if (b && !bases.includes(b)) bases.push(b);
    });

    let streams = [];
    for (const b of bases) {
      try {
        const res = await fetchJson(`${b}/stream/${encodeURIComponent(ch.type)}/${encodeURIComponent(ch.id)}.json`, 12000);
        const list = (res?.streams || []).filter(s => isSafeDirectStream(s, true));
        if (list.length) {
          streams = await filterHealthyStreamsRealtimeWeb(list, true, 8);
          if (streams.length) break;
        }
      } catch {}
    }

    if (!streams.length) {
      closePlayer();
      alert(`Aucun flux direct disponible pour « ${ch.name} ».`);
      return;
    }

    state.currentDetail = { id: ch.id, type: ch.type, name: ch.name, poster: ch.poster || "", background: ch.background || "" };
    state.currentPreview = ch;
    state.currentEpisodes = [];
    state.currentEpisodeId = null;
    state.currentEpisodeTitle = null;
    await openPlayerWithList(streams, 0, ch.name, 0, { isLiveTv: true, tvChannel: ch });
  }

  function renderTvGrid() {
    const container = document.getElementById("tv-home-container");
    if (!container || !isProfileTvMode()) return;

    const p = activeProfile();
    const favs = loadTvFavsForProfile(p);
    const lastCh = loadLastTvChannel(p);
    const selCat = state.tvSelectedCategory || "__all__";
    const selSport = state.tvSelectedSportDiscipline || TV_SPORT_ALL;
    const isSportSel = selCat === TV_CAT_SPORT;
    const allChannels = state.tvChannels || [];
    const frList = allChannels.filter(isWebFrenchHomeChannel);
    const frenchChannels = frList.length ? frList : allChannels;

    let visible = frenchChannels;
    if (selCat === "__favs__") {
      visible = favs;
    } else if (isSportSel) {
      const allSport = frenchChannels.filter(c => c.category === TV_CAT_SPORT || (Array.isArray(c.genres) && c.genres.includes(TV_CAT_SPORT)));
      visible = selSport === TV_SPORT_ALL ? allSport : allSport.filter(c => Array.isArray(c.genres) && c.genres.includes(selSport));
    } else if (selCat !== "__all__") {
      visible = allChannels.filter(c => c.category === selCat || (Array.isArray(c.genres) && c.genres.includes(selCat)));
    }

    const hasEpg = Object.keys(state.tvEpgMap || {}).length > 0;
    container.innerHTML = `
      <div class="tv-freebox-header">
        <div class="tv-header-left">
          <div class="tv-live-row">
            <span class="tv-live-pill"><span class="tv-live-dot"></span>BOX TV EN DIRECT</span>
            <span id="tv-live-clock" class="tv-clock">${formatTvClock()}</span>
            <span class="tv-clock">${frenchChannels.length} chaîne${frenchChannels.length > 1 ? "s" : ""} FR</span>
            ${hasEpg ? `<span class="tv-clock" style="color:#4ade80;font-weight:800">• Guide EPG actif</span>` : ""}
          </div>
          <h1 class="tv-header-title">Pinceflix TV — ${escapeHtml(p?.name || "Chaînes TV")}</h1>
          <div class="tv-header-sub">Chaînes françaises prioritaires, sports par discipline, guide TV EPG et retour en arrière • Maintenez sur une chaîne pour l'ajouter aux Favoris TV.</div>
        </div>
        <div class="tv-header-actions">
          ${lastCh ? `<button id="btn-tv-resume-last" class="btn-primary" type="button">▶ Reprendre : ${escapeHtml(lastCh.name)}</button>` : ""}
          <button id="btn-tv-refresh" class="btn-secondary" type="button">Actualiser</button>
        </div>
      </div>
      <div id="tv-cat-bar" class="tv-cat-bar" role="tablist" aria-label="Catégories de chaînes TV"></div>
      <div id="tv-sport-bar-wrap" class="tv-sport-bar-wrap hidden"></div>
      <div id="tv-channel-grid" class="tv-channel-grid"></div>
    `;

    container.querySelector("#btn-tv-resume-last")?.addEventListener("click", () => {
      if (lastCh) openTvChannel(lastCh);
    });
    container.querySelector("#btn-tv-refresh")?.addEventListener("click", () => {
      state.tvEpgFetchedAt = 0;
      loadHome();
    });

    const catBar = container.querySelector("#tv-cat-bar");
    const addPill = (id, label) => {
      const b = document.createElement("button");
      b.type = "button";
      b.className = "tv-cat-pill" + (selCat === id ? " active" : "");
      b.textContent = label;
      b.addEventListener("click", () => {
        state.tvSelectedCategory = id;
        if (id === TV_CAT_SPORT) state.tvSelectedSportDiscipline = TV_SPORT_ALL;
        renderTvGrid();
      });
      catBar.appendChild(b);
    };
    addPill("__all__", `📺 Toutes FR (${frenchChannels.length})`);
    if (favs.length) addPill("__favs__", `⭐ Favoris (${favs.length})`);
    (state.tvCategories || []).forEach(cat => addPill(cat, cat));

    // Sous-barre des disciplines sportives (affichée sur Sport ou en accès rapide sur Toutes)
    const sportWrap = container.querySelector("#tv-sport-bar-wrap");
    if (sportWrap && (state.tvSportDisciplines || []).length > 1 && (isSportSel || selCat === "__all__")) {
      sportWrap.classList.remove("hidden");
      sportWrap.innerHTML = `<div class="tv-sport-bar-label">${isSportSel ? "Disciplines sportives :" : "Accès direct par discipline sportive :"}</div><div class="tv-cat-bar" id="tv-sport-bar"></div>`;
      const sBar = sportWrap.querySelector("#tv-sport-bar");
      state.tvSportDisciplines.forEach(disc => {
        const b = document.createElement("button");
        b.type = "button";
        b.className = "tv-cat-pill tv-sport-pill" + (isSportSel && selSport === disc ? " active" : "");
        b.textContent = disc;
        b.addEventListener("click", () => {
          state.tvSelectedCategory = TV_CAT_SPORT;
          state.tvSelectedSportDiscipline = disc;
          renderTvGrid();
        });
        sBar.appendChild(b);
      });
    }

    const grid = container.querySelector("#tv-channel-grid");
    if (!visible.length) {
      grid.innerHTML = `<div class="status-text" style="grid-column:1/-1;padding:18px 4px">${selCat === "__favs__" ? "Aucune chaîne favorite. Maintenez sur une chaîne (ou cliquez ☆) pour l'épingler ici." : "Aucune chaîne trouvée dans cette catégorie."}</div>`;
      return;
    }
    visible.forEach((ch, i) => {
      grid.appendChild(createTvChannelCard(ch, ch.channelNumber || (i + 1)));
    });
  }

  async function loadTvHome(p) {
    const container = document.getElementById("tv-home-container");
    if (!container) return;
    const tvCacheKey = `pf_tv_cache_v2_${p?.id || "default"}`;
    let showedCached = false;
    try {
      const rawC = sessionStorage.getItem(tvCacheKey);
      if (rawC) {
        const parsed = JSON.parse(rawC);
        if (parsed && Array.isArray(parsed.channels) && parsed.channels.length) {
          state.tvChannels = parsed.channels;
          state.tvCategories = parsed.categories || [];
          state.tvSportDisciplines = parsed.sportDisciplines || [];
          state.tvSelectedCategory = "__all__";
          state.tvSelectedSportDiscipline = TV_SPORT_ALL;
          state.allCatalogItems = [];
          renderTvGrid();
          loadWebTvEpg(true);
          showedCached = true;
        }
      }
    } catch {}
    if (!showedCached) {
      container.innerHTML = '<div class="status-text">Chargement de vos chaînes TV en direct...</div>';
    }

    const manifestUrls = getProfileAllManifestUrls(p);
    const channelMap = new Map();
    const categorySet = new Set();
    let channelCounter = 1;

    try {
      const manifestsLoaded = await Promise.allSettled(
        manifestUrls.map(async (mUrl) => {
          const b = baseUrl(mUrl);
          const mf = await fetchJson(`${b}/manifest.json`);
          return { base: b, manifest: mf };
        })
      );

      const validManifests = manifestsLoaded
        .filter(r => r.status === "fulfilled" && r.value?.manifest)
        .map(r => r.value);

      if (validManifests.length) {
        state.manifest = validManifests[0].manifest;
      }

      const fetchJobs = [];
      for (const { base, manifest } of validManifests) {
        const homeVisible = (manifest.catalogs || []).filter(c => !(c.extra || []).some(e => e.isRequired));
        // Privilégier strictement les catalogues TV/Live ; si l'addon TV déclare un type personnalisé, le charger aussi (sans jamais charger TMDB/Cinemeta !)
        let tvCats = homeVisible.filter(isTvCatalogDescriptor);
        if (!tvCats.length) {
          tvCats = homeVisible.filter(c => {
            const idLow = String(c.id || "").toLowerCase();
            return !idLow.includes("tmdb") && !idLow.includes("cinemeta") && !idLow.includes("trakt");
          });
        }
        tvCats.slice(0, 24).forEach(cat => {
          fetchJobs.push(
            fetchJson(`${base}/catalog/${encodeURIComponent(cat.type)}/${encodeURIComponent(cat.id)}.json`, 14000)
              .then(data => ({ base, cat, metas: data?.metas || [] }))
          );
        });
      }

      const settled = await Promise.allSettled(fetchJobs);
      for (const res of settled) {
        if (res.status !== "fulfilled" || !res.value.metas.length) continue;
        const { base, cat, metas } = res.value;
        const catLabel = String(cat.name || cat.id || "TV en direct").trim();
        if (catLabel) categorySet.add(catLabel);
        for (const m of metas) {
          if (!m || !m.id || !m.name) continue;
          // Exclure strictement les films/séries IMDb/TMDB pour ne jamais polluer le profil TV
          if (/^(tt\d+|tmdb:\d+)$/i.test(String(m.id)) && (m.type === "movie" || m.type === "series")) continue;
          const key = `${m.type}:${m.id}`;
          if (!channelMap.has(key)) {
            const ch = Object.assign({}, m, {
              category: catLabel,
              sourceBaseUrl: base,
              channelNumber: channelCounter++
            });
            channelMap.set(key, ch);
            if (Array.isArray(m.genres)) {
              m.genres.slice(0, 2).forEach(g => { if (g && String(g).trim()) categorySet.add(String(g).trim()); });
            }
          }
        }
      }

      const organized = organizeWebTvChannels(Array.from(channelMap.values()));
      state.tvChannels = organized.channels;
      state.tvCategories = organized.categories;
      state.tvSportDisciplines = organized.sportDisciplines;
      state.tvSelectedCategory = "__all__";
      state.tvSelectedSportDiscipline = TV_SPORT_ALL;
      state.allCatalogItems = [];
      try {
        sessionStorage.setItem(tvCacheKey, JSON.stringify({
          channels: organized.channels.slice(0, 500),
          categories: organized.categories,
          sportDisciplines: organized.sportDisciplines
        }));
      } catch {}
      renderTvGrid();
      loadWebTvEpg(true);
    } catch (err) {
      if (!showedCached) {
        container.innerHTML = `<div class="status-text">Erreur lors du chargement des chaînes TV (${escapeHtml(err.message)}).</div>`;
      }
    }
  }

  function extractReleaseYear(item) {
    const m = String(item?.releaseInfo || "").match(/(19|20)\d{2}/);
    return m ? Number(m[0]) : 0;
  }

  function tmdbResultToMeta(raw, type, badge) {
    const isMovie = type === "movie";
    return {
      id: `tmdb:${raw.id}`,
      tmdbId: raw.id,
      type,
      name: raw.title || raw.name || "Sans titre",
      description: raw.overview || "",
      poster: raw.poster_path ? `https://image.tmdb.org/t/p/w500${raw.poster_path}` : "",
      background: raw.backdrop_path ? `https://image.tmdb.org/t/p/w1280${raw.backdrop_path}` : "",
      releaseInfo: (raw.release_date || raw.first_air_date || "").slice(0, 4),
      imdbRating: raw.vote_average ? Number(raw.vote_average).toFixed(1) : "",
      genres: [],
      heroBadge: badge
    };
  }

  async function loadHeroReleases(fallbackPool) {
    const prof = activeProfile();
    const key = (prof?.tmdbKey || "").trim();
    const kidsMode = isProfileKidsMode(prof);
    const slides = [];
    const seen = new Set();

    const addUnique = (item) => {
      if (!item || (!item.poster && !item.background)) return;
      if (kidsMode && !isAllowedInWebKidsMode(item)) return;
      const k = `${item.type}:${item.id}`;
      if (seen.has(k)) return;
      seen.add(k);
      slides.push(item);
    };

    if (key) {
      try {
        const calls = kidsMode ? [
          fetchJson(`https://api.themoviedb.org/3/discover/movie?api_key=${encodeURIComponent(key)}&language=fr-FR&with_genres=16,10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc`),
          fetchJson(`https://api.themoviedb.org/3/discover/tv?api_key=${encodeURIComponent(key)}&language=fr-FR&with_genres=16,10762&sort_by=popularity.desc`),
          fetchJson(`https://api.themoviedb.org/3/discover/movie?api_key=${encodeURIComponent(key)}&language=fr-FR&with_genres=10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc`),
          fetchJson(`https://api.themoviedb.org/3/discover/tv?api_key=${encodeURIComponent(key)}&language=fr-FR&with_genres=10762&sort_by=popularity.desc`)
        ] : [
          fetchJson(`https://api.themoviedb.org/3/trending/movie/week?api_key=${encodeURIComponent(key)}&language=fr-FR`),
          fetchJson(`https://api.themoviedb.org/3/movie/now_playing?api_key=${encodeURIComponent(key)}&language=fr-FR&region=FR`),
          fetchJson(`https://api.themoviedb.org/3/trending/tv/week?api_key=${encodeURIComponent(key)}&language=fr-FR`),
          fetchJson(`https://api.themoviedb.org/3/tv/on_the_air?api_key=${encodeURIComponent(key)}&language=fr-FR`)
        ];
        const [trMov, nowMov, trTv, airTv] = await Promise.allSettled(calls);
        const listA = trMov.status === "fulfilled" ? (trMov.value.results || []).map(x => tmdbResultToMeta(x, "movie", kidsMode ? "Jeunesse • Film" : "Tendance • Streaming & Ciné")) : [];
        const listB = trTv.status === "fulfilled" ? (trTv.value.results || []).map(x => tmdbResultToMeta(x, "series", kidsMode ? "Jeunesse • Dessin animé" : "Série tendance • Streaming")) : [];
        const listC = nowMov.status === "fulfilled" ? (nowMov.value.results || []).map(x => tmdbResultToMeta(x, "movie", kidsMode ? "Famille • Cinéma" : "Sortie cinéma")) : [];
        const listD = airTv.status === "fulfilled" ? (airTv.value.results || []).map(x => tmdbResultToMeta(x, "series", kidsMode ? "Jeunesse • Série" : "Nouveauté • Plateformes")) : [];

        for (let i = 0; i < 4; i++) {
          if (listA[i]) addUnique(listA[i]);
          if (listB[i]) addUnique(listB[i]);
          if (listC[i]) addUnique(listC[i]);
          if (listD[i]) addUnique(listD[i]);
          if (slides.length >= 8) break;
        }
      } catch {}
    }

    // Mode sans clé TMDB : tendances publiques TMDB FR (`tmdb.elfhosted.com` fr-FR)
    if (slides.length < 6) {
      try {
        const [pMov, pTv] = await Promise.allSettled(kidsMode ? [
          fetchJson(`${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.top/genre=Familial.json`),
          fetchJson(`${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.top/genre=Kids.json`)
        ] : [
          fetchJson(`${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.trending.json`),
          fetchJson(`${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.trending.json`)
        ]);
        const listM = pMov.status === "fulfilled" ? (pMov.value.metas || []).map(m => Object.assign({}, m, { heroBadge: kidsMode ? "Jeunesse • Film" : "Tendance • Streaming & Ciné" })) : [];
        const listT = pTv.status === "fulfilled" ? (pTv.value.metas || []).map(m => Object.assign({}, m, { heroBadge: kidsMode ? "Jeunesse • Série" : "Série tendance • Streaming" })) : [];
        for (let i = 0; i < 5; i++) {
          if (listM[i]) addUnique(listM[i]);
          if (listT[i]) addUnique(listT[i]);
          if (slides.length >= 8) break;
        }
      } catch {}
    }

    // Fallback sur les sorties les plus récentes des catalogues AIOStreams
    if (slides.length < 4 && Array.isArray(fallbackPool) && fallbackPool.length) {
      const sorted = [...fallbackPool].sort((a, b) => extractReleaseYear(b) - extractReleaseYear(a));
      for (const item of sorted) {
        if (slides.length >= 8) break;
        const enriched = await enrichMetaFrench(item);
        const yr = extractReleaseYear(enriched);
        enriched.heroBadge = enriched.type === "series"
          ? (yr >= 2025 ? "Série récente • Streaming" : "Série à la une")
          : (yr >= 2025 ? "Sortie récente" : "Film à la une");
        addUnique(enriched);
      }
    }

    if (slides.length) {
      const topSlides = slides.slice(0, 8);
      await Promise.allSettled(topSlides.map(it => fetchWebOfficialLogo(it)));
      renderHeroCarousel(topSlides);
    }
  }

  function stopHeroAutoSlide() {
    clearInterval(heroAutoTimer);
    heroAutoTimer = null;
  }

  function startHeroAutoSlide() {
    stopHeroAutoSlide();
    if (state.heroSlides.length <= 1) return;
    heroAutoTimer = setInterval(() => {
      const homeVisible = !document.getElementById("tab-home").classList.contains("hidden");
      const modalOpen = !detailOverlay.classList.contains("hidden") || !playerOverlay.classList.contains("hidden");
      const scrolledBelowHero = (window.scrollY || document.documentElement.scrollTop || 0) > 240;
      if (!homeVisible || modalOpen || document.hidden || scrolledBelowHero) return;
      goToHeroSlide((state.heroIndex + 1) % state.heroSlides.length);
    }, 6500);
  }

  function goToHeroSlide(idx) {
    if (!state.heroSlides.length) return;
    const total = state.heroSlides.length;
    state.heroIndex = ((idx % total) + total) % total;
    const track = document.getElementById("hero-track");
    if (track) track.style.transform = `translateX(-${state.heroIndex * 100}%)`;
    document.querySelectorAll("#hero-dots .hero-dot").forEach((dot, i) => {
      dot.classList.toggle("active", i === state.heroIndex);
      dot.setAttribute("aria-selected", String(i === state.heroIndex));
    });
  }

  function renderHeroCarousel(items) {
    const carousel = document.getElementById("home-hero-carousel");
    const track = document.getElementById("hero-track");
    const dots = document.getElementById("hero-dots");
    if (!carousel || !track || !dots) return;

    state.heroSlides = items;
    state.heroIndex = 0;
    track.innerHTML = "";
    dots.innerHTML = "";
    const isWide = window.innerWidth >= 720;

    items.forEach((item, idx) => {
      const slide = document.createElement("div");
      slide.className = "hero-slide";
      const bgImg = isWide ? (item.background || item.poster || "") : (item.poster || item.background || "");
      slide.style.backgroundImage = `url('${bgImg}')`;
      const metaParts = [
        item.releaseInfo,
        item.type === "series" ? "Série" : "Film",
        ...translateGenres(item.genres).slice(0, 2)
      ].filter(Boolean);
      const favLabel = isFav(item) ? "✓ Ma liste" : "+ Ma liste";
      const playLabel = item.type === "movie" ? "▶ Lecture" : "▶ Épisodes";
      slide.innerHTML = `
        <div class="hero-inner">
          ${item.heroBadge ? `<span class="hero-badge">${escapeHtml(item.heroBadge)}</span>` : ""}
          ${buildOfficialTitleHtml(item, "h2", "hero-title", "official-title-logo-hero")}
          ${metaParts.length ? `<p class="hero-genres">${escapeHtml(metaParts.join(" • "))}</p>` : ""}
          ${item.description ? `<p class="hero-desc-wide">${escapeHtml(item.description.slice(0, 170))}${item.description.length > 170 ? "…" : ""}</p>` : ""}
          <div class="hero-actions">
            <button class="btn-nf-white hero-play-btn" type="button">${playLabel}</button>
            <button class="btn-nf-dark hero-fav-btn" type="button">${favLabel}</button>
          </div>
        </div>
      `;
      bindOfficialLogoFallbacks(slide);
      const playBtn = slide.querySelector(".hero-play-btn");
      slide.addEventListener("click", (e) => {
        if (e.target.closest("button")) return;
        captureHomeReturnOrigin(playBtn || slide);
        openDetail(item, false);
      });
      playBtn.addEventListener("click", () => {
        captureHomeReturnOrigin(playBtn);
        openDetail(item, item.type === "movie");
      });
      const favBtn = slide.querySelector(".hero-fav-btn");
      favBtn.addEventListener("click", () => {
        toggleFav(item);
        favBtn.textContent = isFav(item) ? "✓ Ma liste" : "+ Ma liste";
      });
      track.appendChild(slide);

      const dot = document.createElement("button");
      dot.type = "button";
      dot.className = "hero-dot" + (idx === 0 ? " active" : "");
      dot.setAttribute("role", "tab");
      dot.setAttribute("aria-label", `Afficher ${item.name}`);
      dot.setAttribute("aria-selected", String(idx === 0));
      dot.addEventListener("click", () => {
        goToHeroSlide(idx);
        startHeroAutoSlide();
      });
      dots.appendChild(dot);
    });

    carousel.classList.remove("hidden");
    goToHeroSlide(0);
    startHeroAutoSlide();
  }

    function pinWebHeroFullFrame(beh = "smooth") {
      const updBanner = document.getElementById("home-update-banner");
      const heroEl = document.getElementById("home-hero-carousel");
      if (updBanner && !updBanner.classList.contains("hidden") && heroEl) {
        heroEl.scrollIntoView({ behavior: beh, block: "start" });
      } else {
        window.scrollTo({ top: 0, behavior: beh });
      }
    }

    document.getElementById("home-hero-carousel")?.addEventListener("focusin", () => {
      pinWebHeroFullFrame("smooth");
    });
    document.querySelectorAll('.nav-btn[data-tab="home"]').forEach(btn => {
      btn.addEventListener("click", () => {
        if (!document.getElementById("tab-home")?.classList.contains("hidden")) {
          window.scrollTo({ top: 0, behavior: "smooth" });
        }
      });
    });

    document.getElementById("hero-prev")?.addEventListener("click", () => {
    goToHeroSlide(state.heroIndex - 1);
    startHeroAutoSlide();
  });
  document.getElementById("hero-next")?.addEventListener("click", () => {
    goToHeroSlide(state.heroIndex + 1);
    startHeroAutoSlide();
  });

  // Swipe tactile gauche / droite sur le carrousel Hero
  (() => {
    const vp = document.getElementById("hero-viewport");
    if (!vp) return;
    let startX = 0;
    let startY = 0;
    vp.addEventListener("touchstart", (e) => {
      if (!e.touches.length) return;
      startX = e.touches[0].clientX;
      startY = e.touches[0].clientY;
    }, { passive: true });
    vp.addEventListener("touchend", (e) => {
      if (!e.changedTouches.length || state.heroSlides.length <= 1) return;
      const dx = e.changedTouches[0].clientX - startX;
      const dy = e.changedTouches[0].clientY - startY;
      if (Math.abs(dx) > 42 && Math.abs(dx) > Math.abs(dy)) {
        goToHeroSlide(state.heroIndex + (dx < 0 ? 1 : -1));
        startHeroAutoSlide();
      }
    }, { passive: true });
  })();

  // ==================== DÉFILEMENT HORIZONTAL PC (BOUTONS ‹/› + GLISSER SOURIS + SHIFT+MOLETTE) ====================
  function enhanceHorizontalScroller(scroller, rowLabel = "", opts = {}) {
    if (!scroller || scroller.dataset.pcScrollEnhanced === "1") return;
    scroller.dataset.pcScrollEnhanced = "1";
    const parent = scroller.parentNode;
    if (!parent) return;

    const wrap = document.createElement("div");
    wrap.className = "row-scroll-wrap";
    parent.insertBefore(wrap, scroller);
    wrap.appendChild(scroller);

    const btnLeft = document.createElement("button");
    btnLeft.type = "button";
    btnLeft.className = "row-nav-btn row-nav-btn-left is-edge-hidden";
    btnLeft.setAttribute("aria-label", `Défiler à gauche${rowLabel ? ` : ${rowLabel}` : ""}`);
    btnLeft.setAttribute("tabindex", "-1");
    btnLeft.innerHTML = "&#8249;";

    const btnRight = document.createElement("button");
    btnRight.type = "button";
    btnRight.className = "row-nav-btn row-nav-btn-right is-edge-hidden";
    btnRight.setAttribute("aria-label", `Défiler à droite${rowLabel ? ` : ${rowLabel}` : ""}`);
    btnRight.setAttribute("tabindex", "-1");
    btnRight.innerHTML = "&#8250;";

    if (opts.compact) {
      btnLeft.style.height = "38px";
      btnLeft.style.width = "32px";
      btnLeft.style.fontSize = "1.25rem";
      btnRight.style.height = "38px";
      btnRight.style.width = "32px";
      btnRight.style.fontSize = "1.25rem";
    }

    wrap.appendChild(btnLeft);
    wrap.appendChild(btnRight);

    const updateEdges = () => {
      const maxScroll = Math.max(0, scroller.scrollWidth - scroller.clientWidth);
      const sl = scroller.scrollLeft;
      btnLeft.classList.toggle("is-edge-hidden", maxScroll < 8 || sl <= 4);
      btnRight.classList.toggle("is-edge-hidden", maxScroll < 8 || sl >= maxScroll - 4);
    };

    const scrollByStep = (dir) => {
      const step = Math.max(280, Math.round(scroller.clientWidth * 0.78));
      scroller.scrollBy({ left: dir * step, behavior: "smooth" });
    };

    btnLeft.addEventListener("click", (e) => { e.stopPropagation(); scrollByStep(-1); });
    btnRight.addEventListener("click", (e) => { e.stopPropagation(); scrollByStep(1); });
    scroller.addEventListener("scroll", updateEdges, { passive: true });

    if (typeof ResizeObserver !== "undefined") {
      const ro = new ResizeObserver(updateEdges);
      ro.observe(scroller);
    }
    requestAnimationFrame(updateEdges);
    setTimeout(updateEdges, 350);

    // Shift + Molette (ou molette horizontale) -> défilement fluide sur PC !
    scroller.addEventListener("wheel", (e) => {
      if (e.shiftKey && Math.abs(e.deltaY) > 0) {
        e.preventDefault();
        scroller.scrollLeft += e.deltaY;
      } else if (Math.abs(e.deltaX) > Math.abs(e.deltaY) && Math.abs(e.deltaX) > 0) {
        scroller.scrollLeft += e.deltaX;
      }
    }, { passive: false });

    // Cliquer-glisser à la souris (avec seuil 6px pour ne jamais casser le clic sur une affiche)
    let dragActive = false;
    let dragMoved = false;
    let dragStartX = 0;
    let dragStartScroll = 0;
    scroller.addEventListener("mousedown", (e) => {
      if (e.button !== 0) return;
      if (e.target.closest("input, textarea, select")) return;
      dragActive = true;
      dragMoved = false;
      dragStartX = e.clientX;
      dragStartScroll = scroller.scrollLeft;
    });
    window.addEventListener("mousemove", (e) => {
      if (!dragActive) return;
      const dx = e.clientX - dragStartX;
      if (!dragMoved && Math.abs(dx) > 6) {
        dragMoved = true;
        scroller.classList.add("is-dragging");
      }
      if (dragMoved) {
        scroller.scrollLeft = dragStartScroll - dx;
      }
    });
    const endDrag = () => {
      if (!dragActive) return;
      dragActive = false;
      if (dragMoved) {
        scroller.classList.remove("is-dragging");
        scroller.dataset.justDraggedUntil = String(Date.now() + 180);
      }
      dragMoved = false;
    };
    window.addEventListener("mouseup", endDrag);
    scroller.addEventListener("click", (e) => {
      const until = Number(scroller.dataset.justDraggedUntil || 0);
      if (until && Date.now() < until) {
        e.preventDefault();
        e.stopPropagation();
      }
    }, true);
  }

  function createRowElement(title, items, collectionMeta = null) {
    const block = document.createElement("div");
    block.className = "row-block";
    block.innerHTML = `<h3 class="row-title">${escapeHtml(title)}</h3><div class="row-scroll"></div>`;
    const scroller = block.querySelector(".row-scroll");
    const frag = document.createDocumentFragment();
    items.forEach(item => frag.appendChild(createPosterCard(item)));
    if (collectionMeta && collectionMeta.id) {
      const seeAll = document.createElement("button");
      seeAll.type = "button";
      seeAll.className = "see-all-card";
      seeAll.setAttribute("aria-label", `Voir toute la collection ${title}`);
      seeAll.innerHTML = `
        <div class="see-all-poster">
          <span class="see-all-icon" aria-hidden="true">⊞</span>
          <span class="see-all-label">Voir toute la<br>collection</span>
          <span class="see-all-arrow" aria-hidden="true">→</span>
        </div>
        <span class="see-all-caption">Collection complète</span>
      `;
      seeAll.addEventListener("click", () => openWebCollectionModal(collectionMeta, items, seeAll));
      frag.appendChild(seeAll);
    }
    scroller.appendChild(frag);
    enhanceHorizontalScroller(scroller, title);
    return block;
  }

  // ==================== COLLECTION COMPLÈTE À DÉFILEMENT INFINI ====================
  const collectionOverlay = document.getElementById("collection-overlay");
  const collectionTitleEl = document.getElementById("collection-title");
  const collectionSubEl = document.getElementById("collection-subtitle");
  const collectionGridEl = document.getElementById("collection-grid");
  const btnColTop = document.getElementById("btn-collection-top");
  const btnColLoadMore = document.getElementById("btn-collection-load-more");
  const colSentinelEl = document.getElementById("collection-sentinel");
  let webColState = null;
  let webColObserver = null;
  let lastCollectionTriggerOrigin = null;

  function closeWebCollectionModal() {
    collectionOverlay?.classList.add("hidden");
    if (webColObserver) { webColObserver.disconnect(); webColObserver = null; }
    webColState = null;
    if (detailOverlay?.classList.contains("hidden") && playerOverlay?.classList.contains("hidden")) {
      const colOrig = lastCollectionTriggerOrigin;
      lastCollectionTriggerOrigin = null;
      if (colOrig && colOrig.el && document.contains(colOrig.el)) {
        lastReturnOrigin = colOrig;
      }
      restoreHomeReturnOrigin();
    }
  }
  document.getElementById("btn-close-collection")?.addEventListener("click", closeWebCollectionModal);
  btnColTop?.addEventListener("click", () => {
    if (!collectionOverlay || !collectionGridEl) return;
    collectionOverlay.scrollTo({ top: 0, behavior: "smooth" });
    const first = collectionGridEl.querySelector(".poster-card");
    if (first && typeof first.focus === "function") first.focus({ preventScroll: true });
  });
  collectionOverlay?.addEventListener("click", (e) => { if (e.target === collectionOverlay) closeWebCollectionModal(); });

  function updateWebCollectionHeader() {
    if (!webColState || !collectionSubEl) return;
    const hasSuite = webColState.initialCount > 0 && webColState.count > webColState.initialCount;
    const suiteNote = hasSuite ? ` • Positionné sur la suite (dès le n° ${webColState.initialCount + 1})` : "";
    collectionSubEl.textContent = `${webColState.count} titres chargés${suiteNote}${webColState.reachedEnd ? " • Collection complète" : " • Défilement infini"}`;
    btnColTop?.classList.toggle("hidden", !hasSuite);
    if (btnColLoadMore) {
      btnColLoadMore.classList.toggle("hidden", webColState.reachedEnd);
      btnColLoadMore.disabled = webColState.loading;
      btnColLoadMore.textContent = webColState.loading ? "Chargement..." : "Charger plus de titres";
    }
  }

  async function loadMoreWebCollection() {
    if (!webColState || webColState.loading || webColState.reachedEnd || webColState.nextPage > 30) {
      if (webColState && webColState.nextPage > 30) { webColState.reachedEnd = true; updateWebCollectionHeader(); }
      return;
    }
    webColState.loading = true;
    updateWebCollectionHeader();
    const myToken = webColState.token;
    const p1 = webColState.nextPage;
    webColState.nextPage += 2;
    try {
      const [a, b] = await Promise.all([
        fetchWebCollectionPage(webColState.meta, p1),
        fetchWebCollectionPage(webColState.meta, p1 + 1)
      ]);
      if (!webColState || webColState.token !== myToken) return;
      const frag = document.createDocumentFragment();
      let added = 0;
      for (const m of [...(a || []), ...(b || [])]) {
        if (!m || !m.id || !(m.poster || m.background) || isDislikedItem(m)) continue;
        const k = `${m.type}:${m.id}`;
        if (!webColState.seen.has(k)) {
          webColState.seen.add(k);
          frag.appendChild(createPosterCard(m));
          webColState.count++;
          added++;
        }
      }
      if (added > 0 && collectionGridEl) collectionGridEl.appendChild(frag);
      else webColState.reachedEnd = true;
    } finally {
      if (webColState && webColState.token === myToken) {
        webColState.loading = false;
        updateWebCollectionHeader();
      }
    }
  }

  btnColLoadMore?.addEventListener("click", () => loadMoreWebCollection());

  function openWebCollectionModal(meta, initialItems, triggerEl = null) {
    if (!collectionOverlay || !collectionGridEl) return;
    const srcEl = triggerEl || document.activeElement?.closest?.(".see-all-card") || null;
    if (srcEl) {
      const scroller = srcEl.closest?.(".row-scroll, .row-scroller, .cards-row, .row-track") || null;
      lastCollectionTriggerOrigin = {
        el: srcEl,
        rowScroller: scroller,
        rowScrollLeft: scroller ? scroller.scrollLeft : 0,
        scrollY: window.scrollY || document.documentElement.scrollTop || 0
      };
      lastReturnOrigin = lastCollectionTriggerOrigin;
    }
    if (webColObserver) { webColObserver.disconnect(); webColObserver = null; }
    const kids = isProfileKidsMode();
    const seen = new Set();
    collectionGridEl.innerHTML = "";
    const frag = document.createDocumentFragment();
    let count = 0;
    for (const m of (initialItems || [])) {
      if (!m || !m.id || isDislikedItem(m) || (kids && !isAllowedInWebKidsMode(m))) continue;
      const k = `${m.type}:${m.id}`;
      if (!seen.has(k)) {
        seen.add(k);
        frag.appendChild(createPosterCard(m));
        count++;
      }
    }
    collectionGridEl.appendChild(frag);
    const myToken = Date.now();
    webColState = { token: myToken, meta, seen, count, initialCount: count, nextPage: 3, loading: false, reachedEnd: false };
    if (collectionTitleEl) collectionTitleEl.textContent = meta.title || "Collection";
    updateWebCollectionHeader();
    collectionOverlay.classList.remove("hidden");
    collectionOverlay.scrollTop = 0;

    if (typeof IntersectionObserver !== "undefined" && colSentinelEl) {
      webColObserver = new IntersectionObserver((entries) => {
        if (entries.some(e => e.isIntersecting)) loadMoreWebCollection();
      }, { root: collectionOverlay, rootMargin: "320px" });
      webColObserver.observe(colSentinelEl);
    }
    // Charge immédiatement la suite et positionne directement après la dernière affiche de l'accueil
    loadMoreWebCollection().then(() => {
      if (!webColState || webColState.token !== myToken || !collectionGridEl) return;
      const cards = collectionGridEl.querySelectorAll(".poster-card");
      const targetIdx = (cards.length > webColState.initialCount) ? webColState.initialCount : Math.max(0, cards.length - 1);
      const targetCard = cards[targetIdx];
      if (targetCard) {
        targetCard.focus({ preventScroll: true });
        targetCard.scrollIntoView({ behavior: "auto", block: "center" });
      }
    }).catch(() => {});
  }

  function webWatchedKeysForMedia(item) {
    if (!item) return [];
    const out = [];
    const base = canonicalBaseMediaId(item.id);
    if (base) out.push(`${base}:0:0`);
    const rawId = String(item.id || "").trim();
    if (rawId && rawId !== base) out.push(`${rawId}:0:0`);
    const norm = normalizeTitleKey(item.name || "");
    if (norm && !looksLikeRawMediaId(item.name)) out.push(`title:${norm}:0:0`);
    return out;
  }
  function isWebMediaWatched(item) {
    if (!item) return false;
    const wsKey = `pf_watched_${state.activeId || "default"}`;
    let ws;
    try { ws = new Set(JSON.parse(localStorage.getItem(wsKey) || "[]")); } catch { return false; }
    return webWatchedKeysForMedia(item).some(k => ws.has(k));
  }
  function buildPosterStatusBadgesHtml(item) {
    const watched = isWebMediaWatched(item);
    const rate = getItemRating(item);
    if (!watched && !rate) return "";
    const parts = [];
    if (rate === "liked") {
      parts.push(`<span class="poster-status-dot poster-status-liked" title="Aimé" aria-hidden="true"><svg viewBox="0 0 24 24" fill="currentColor"><path d="M2 21h4V9H2v12zm20-11c0-1.1-.9-2-2-2h-6.31l.95-4.57.03-.32c0-.41-.17-.79-.44-1.06L13.17 1 7.59 6.59C7.22 6.95 7 7.45 7 8v10c0 1.1.9 2 2 2h9c.83 0 1.54-.5 1.84-1.22l3.02-7.05c.09-.23.14-.47.14-.73v-1z"/></svg></span>`);
    } else if (rate === "disliked") {
      parts.push(`<span class="poster-status-dot poster-status-disliked" title="Pas aimé" aria-hidden="true"><svg viewBox="0 0 24 24" fill="currentColor"><path d="M15 3H6c-.83 0-1.54.5-1.84 1.22l-3.02 7.05c-.09.23-.14.47-.14.73v1c0 1.1.9 2 2 2h6.31l-.95 4.57-.03.32c0 .41.17.79.44 1.06L10.83 23l5.59-5.59c.36-.36.58-.86.58-1.41V5c0-1.1-.9-2-2-2zm4 0v12h4V3h-4z"/></svg></span>`);
    }
    if (watched) {
      parts.push(`<span class="poster-status-dot poster-status-watched" title="Déjà vu" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3.4" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg></span>`);
    }
    return parts.join("");
  }
  function refreshAllPosterBadges() {
    document.querySelectorAll(".poster-card[data-media-id]").forEach(btn => {
      const wrap = btn.querySelector(".poster-status-badges");
      if (!wrap) return;
      const item = {
        id: btn.dataset.mediaId || "",
        type: btn.dataset.mediaType || "movie",
        name: btn.dataset.mediaName || ""
      };
      wrap.innerHTML = buildPosterStatusBadgesHtml(item);
    });
  }

  function isInWebWatchHistory(item) {
    const base = canonicalBaseMediaId(item?.id);
    return (state.history || []).some(h => canonicalBaseMediaId(h.item?.id) === base);
  }
  function removeFromWebWatchHistory(item) {
    const base = canonicalBaseMediaId(item?.id);
    const removed = (state.history || []).filter(h => canonicalBaseMediaId(h.item?.id) === base);
    state.history = (state.history || []).filter(h => canonicalBaseMediaId(h.item?.id) !== base);
    saveState();
    if (removed.length) {
      // duration: 500 (< 1000) efface uniquement la reprise en cours sans jamais effacer le badge permanent « Déjà vu » !
      const resets = removed.map(h => ({ item: h.item, episodeId: h.episodeId || null, position: 0, duration: 500, updatedAt: Date.now() }));
      nuvioPushProgressBatch(resets).catch(() => {});
    }
    upsertContinueWatchingRow();
  }
  function openGlobalWebActionSheet(title, actions, opts = {}) {
    document.getElementById("pf-watched-modal")?.remove();
    const triggerEl = opts.triggerEl || (document.activeElement?.closest?.(".poster-card") || null);
    const parentRow = triggerEl?.closest?.(".row-block") || null;
    const parentRowId = parentRow?.id || "";
    const rowCardsBefore = parentRow ? Array.from(parentRow.querySelectorAll(".poster-card")) : [];
    const cardIndexBefore = triggerEl ? rowCardsBefore.indexOf(triggerEl) : -1;
    const savedScrollY = window.scrollY;

    const closeModal = () => {
      ov.remove();
      document.removeEventListener("keydown", onModalKey, true);
      requestAnimationFrame(() => {
        if (typeof opts.onAfterClose === "function") {
          opts.onAfterClose();
        }
        // Restaure le focus exactement sur la même affiche ou sa remplaçante sur la même ligne (zéro saut vers l'Accueil !)
        if (triggerEl && triggerEl.isConnected) {
          triggerEl.focus({ preventScroll: true });
          return;
        }
        if (parentRowId === "continue-watching-row") {
          const newCw = document.getElementById("continue-watching-row");
          if (newCw) {
            const newCards = Array.from(newCw.querySelectorAll(".poster-card"));
            if (newCards.length) {
              const keepIdx = Math.max(0, Math.min(cardIndexBefore >= 0 ? cardIndexBefore : 0, newCards.length - 1));
              newCards[keepIdx].focus({ preventScroll: true });
              newCards[keepIdx].scrollIntoView({ behavior: "auto", block: "nearest", inline: "center" });
              return;
            }
          }
          // La ligne Reprendre la lecture est vide : poser le focus sur la 1re affiche de la ligne suivante
          const nextCard = document.querySelector("#home-rows .row-block .poster-card");
          if (nextCard) {
            nextCard.focus({ preventScroll: true });
            nextCard.scrollIntoView({ behavior: "auto", block: "center", inline: "nearest" });
            return;
          }
        }
        window.scrollTo({ top: savedScrollY, behavior: "auto" });
      });
    };

    const ov = document.createElement("div");
    ov.id = "pf-watched-modal";
    ov.style.cssText = "position:fixed;inset:0;z-index:9998;background:rgba(0,0,0,.78);display:flex;align-items:center;justify-content:center;padding:20px;";
    const box = document.createElement("div");
    box.style.cssText = "background:#14141d;border:1px solid rgba(255,255,255,.16);border-radius:16px;padding:20px;max-width:420px;width:100%;display:flex;flex-direction:column;gap:10px;color:#fff;";
    box.innerHTML = `<h3 style="margin:0 0 6px;font-size:17px;">${escapeHtml(title)}</h3>`;
    const modalBtns = [];
    actions.forEach(act => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = act.primary ? "btn-primary" : "btn-secondary";
      btn.style.cssText = "width:100%;text-align:left;padding:12px 14px;border-radius:10px;font-weight:700;";
      btn.textContent = act.label;
      btn.addEventListener("click", () => { act.onClick(); closeModal(); });
      box.appendChild(btn);
      modalBtns.push(btn);
    });
    const closeBtn = document.createElement("button");
    closeBtn.type = "button";
    closeBtn.className = "btn-secondary";
    closeBtn.style.cssText = "margin-top:4px;";
    closeBtn.textContent = "Fermer";
    closeBtn.addEventListener("click", closeModal);
    box.appendChild(closeBtn);
    modalBtns.push(closeBtn);
    ov.appendChild(box);
    ov.addEventListener("click", (ev) => { if (ev.target === ov) closeModal(); });
    const onModalKey = (ev) => {
      if (!ov.isConnected) { document.removeEventListener("keydown", onModalKey, true); return; }
      if (ev.key === "Escape" || ev.key === "Backspace" || ev.key === "BrowserBack") {
        ev.preventDefault(); ev.stopPropagation(); closeModal(); return;
      }
      if (ev.key === "ArrowDown" || ev.key === "ArrowUp") {
        ev.preventDefault(); ev.stopPropagation();
        const i = modalBtns.indexOf(document.activeElement);
        const next = ev.key === "ArrowDown"
          ? (i >= 0 ? (i + 1) % modalBtns.length : 0)
          : (i > 0 ? i - 1 : modalBtns.length - 1);
        modalBtns[next]?.focus({ preventScroll: true });
      }
    };
    document.addEventListener("keydown", onModalKey, true);
    document.body.appendChild(ov);
    requestAnimationFrame(() => modalBtns[0]?.focus({ preventScroll: true }));
  }
  function openPosterCardMenu(item, triggerEl = null) {
    const fav = isFav(item);
    const wsKey = `pf_watched_${state.activeId || "default"}`;
    let ws;
    try { ws = new Set(JSON.parse(localStorage.getItem(wsKey) || "[]")); } catch { ws = new Set(); }
    const keys = webWatchedKeysForMedia(item);
    const seen = keys.some(k => ws.has(k));
    const actions = [
      {
        label: fav ? "Retirer de Ma liste" : "+ Ajouter à Ma liste",
        primary: !fav,
        onClick: () => { toggleFav(item); renderMyList(); }
      },
      {
        label: seen ? "Retirer de « Déjà vu »" : "✓ Marquer comme déjà vu",
        primary: false,
        onClick: () => {
          if (seen) {
            keys.forEach(k => ws.delete(k));
            nuvioPushProgressBatch([{ item, episodeId: null, position: 0, duration: 6600, updatedAt: Date.now() }]).catch(() => {});
          } else {
            keys.forEach(k => ws.add(k));
            removeFromWebWatchHistory(item);
            nuvioPushProgressBatch([{ item, episodeId: null, position: 6500, duration: 6600, updatedAt: Date.now() }]).catch(() => {});
          }
          try { localStorage.setItem(wsKey, JSON.stringify([...ws])); } catch {}
          refreshAllPosterBadges();
        }
      }
    ];
    if (isInWebWatchHistory(item)) {
      actions.push({
        label: "🗑 Supprimer de « Reprendre la lecture »",
        primary: false,
        onClick: () => removeFromWebWatchHistory(item)
      });
    }
    openGlobalWebActionSheet(item.name || "Options", actions, { triggerEl });
  }
  function bindLongPressGesture(el, onLongPress) {
    let timer = null;
    let fired = false;
    let sx = 0, sy = 0;
    const cancel = () => { if (timer) { clearTimeout(timer); timer = null; } };
    el.addEventListener("touchstart", (ev) => {
      if (ev.touches.length !== 1) return;
      fired = false;
      sx = ev.touches[0].clientX;
      sy = ev.touches[0].clientY;
      cancel();
      timer = setTimeout(() => {
        fired = true;
        onLongPress();
      }, 520);
    }, { passive: true });
    el.addEventListener("touchmove", (ev) => {
      if (!timer || !ev.touches.length) return;
      if (Math.hypot(ev.touches[0].clientX - sx, ev.touches[0].clientY - sy) > 12) cancel();
    }, { passive: true });
    el.addEventListener("touchend", cancel, { passive: true });
    el.addEventListener("touchcancel", cancel, { passive: true });
    el.addEventListener("contextmenu", (ev) => { ev.preventDefault(); onLongPress(); });
    el.addEventListener("click", (ev) => {
      if (fired) { ev.preventDefault(); ev.stopImmediatePropagation(); fired = false; }
    }, true);
  }
  // Un unique IntersectionObserver pour mesurer et animer le marquee UNIQUEMENT sur les affiches visibles à l'écran !
  // Évite 1 400 layout thrashing synchrones + centaines de calques GPU actifs hors écran sur Safari iPhone/iPad.
  const posterMarqueeObserver = (typeof IntersectionObserver !== "undefined")
    ? new IntersectionObserver((entries) => {
        for (const entry of entries) {
          const btn = entry.target;
          const inner = btn.querySelector(".poster-title-inner");
          if (!inner) continue;
          if (entry.isIntersecting) {
            if (!btn.dataset.marqueeMeasured) {
              btn.dataset.marqueeMeasured = "1";
              const box = btn.querySelector(".poster-title");
              if (box) {
                const diff = inner.scrollWidth - box.clientWidth;
                if (diff > 3) {
                  const dur = Math.max(4.5, (diff / 26) * 2 + 2.2);
                  inner.style.setProperty("--marquee-dist", `-${diff + 6}px`);
                  inner.style.setProperty("--marquee-dur", `${dur.toFixed(1)}s`);
                  inner.classList.add("is-marquee");
                }
              }
            }
            if (inner.classList.contains("is-marquee")) inner.classList.add("is-marquee-active");
          } else {
            inner.classList.remove("is-marquee-active");
          }
        }
      }, { rootMargin: "120px 0px" })
    : null;

  function schedulePosterMarquee(btn) {
    if (posterMarqueeObserver) {
      posterMarqueeObserver.observe(btn);
      return;
    }
    requestAnimationFrame(() => {
      const box = btn.querySelector(".poster-title");
      const inner = btn.querySelector(".poster-title-inner");
      if (!box || !inner) return;
      const diff = inner.scrollWidth - box.clientWidth;
      if (diff > 3) {
        const dur = Math.max(4.5, (diff / 26) * 2 + 2.2);
        inner.style.setProperty("--marquee-dist", `-${diff + 6}px`);
        inner.style.setProperty("--marquee-dur", `${dur.toFixed(1)}s`);
        inner.classList.add("is-marquee", "is-marquee-active");
      }
    });
  }

  function createPosterCard(item, opts = {}) {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "poster-card";
    btn.dataset.mediaId = String(item.id || "");
    btn.dataset.mediaType = String(item.type || "movie");
    btn.dataset.mediaName = String(item.name || "");
    const watched = isWebMediaWatched(item);
    const rate = getItemRating(item);
    const metaLabel = [
      item.name,
      watched ? "Déjà vu" : "",
      rate === "liked" ? "Aimé" : (rate === "disliked" ? "Pas aimé" : ""),
      opts.subnote,
      item.releaseInfo,
      item.imdbRating ? `IMDb ${item.imdbRating}` : ""
    ].filter(Boolean).join(", ");
    btn.setAttribute("aria-label", metaLabel);
    const progHtml = opts.progress
      ? `<div class="poster-progress-bar"><div class="poster-progress-fill" style="width:${Math.round(opts.progress * 100)}%"></div></div>`
      : "";
    const posterSrc = optimizeWebPosterUrl(item.poster);
    btn.innerHTML = `
      <div class="poster-img-wrap">
        ${posterSrc ? `<img src="${escapeHtml(posterSrc)}" alt="" loading="lazy" decoding="async" />` : ""}
        ${item.imdbRating ? `<span class="poster-badge">IMDb ${escapeHtml(item.imdbRating)}</span>` : ""}
        <span class="poster-status-badges">${buildPosterStatusBadgesHtml(item)}</span>
        ${progHtml}
      </div>
      <span class="poster-title"><span class="poster-title-inner">${escapeHtml(item.name)}</span></span>
      ${(opts.subnote || formatFrenchDateWeb(item.releaseInfo)) ? `<span class="poster-subnote">${escapeHtml(opts.subnote || formatFrenchDateWeb(item.releaseInfo))}</span>` : ""}
    `;
    bindLongPressGesture(btn, () => openPosterCardMenu(item, btn));
    // Ne jamais lancer automatiquement un épisode au clic sur une affiche : on ouvre d'abord la fiche !
    btn.addEventListener("click", () => openDetail(item, false, opts.resumeEpisodeId || null));
    schedulePosterMarquee(btn);
    return btn;
  }

  // ==================== RECHERCHE PARALLÈLE PERSISTANTE (HISTORIQUE + FILTRES + PERSONNALITÉS) ====================
  const SEARCH_HISTORY_KEY = "pinceflix_web_search_history_v1";
  let webSearchAllResults = [];
  let webSearchPeopleResults = [];
  let webSearchFilter = "all";

  function searchHistoryStorageKey(prof = activeProfile()) {
    const k = prof?.nuvioProfileIndex != null ? `nuvio_${prof.nuvioProfileIndex}` : (prof?.id || "default");
    return `${SEARCH_HISTORY_KEY}_${k}`;
  }
  function loadWebSearchHistory(prof = activeProfile()) {
    try {
      const scoped = localStorage.getItem(searchHistoryStorageKey(prof));
      if (scoped) return JSON.parse(scoped) || [];
      return JSON.parse(localStorage.getItem(SEARCH_HISTORY_KEY) || "[]") || [];
    } catch { return []; }
  }
  function saveWebSearchHistory(list, prof = activeProfile(), pushCloud = true) {
    try { localStorage.setItem(searchHistoryStorageKey(prof), JSON.stringify((list || []).slice(0, 10))); } catch {}
    if (pushCloud && prof) schedulePushWebProfileConfig(prof, false);
  }
  function addWebSearchHistory(term) {
    const clean = String(term || "").trim();
    if (clean.length < 2) return;
    const p = activeProfile();
    const list = [clean, ...loadWebSearchHistory(p).filter(x => x.toLowerCase() !== clean.toLowerCase())].slice(0, 10);
    saveWebSearchHistory(list, p, true);
    renderWebSearchHistory();
  }
  function renderWebSearchHistory() {
    const row = document.getElementById("search-history-row");
    if (!row) return;
    const list = loadWebSearchHistory();
    if (!list.length) { row.classList.add("hidden"); row.innerHTML = ""; return; }
    row.classList.remove("hidden");
    row.innerHTML = `<span style="font-size:0.78rem;color:var(--muted);font-weight:700;flex-shrink:0">Historique :</span>`;
    list.forEach(term => {
      const b = document.createElement("button");
      b.type = "button";
      b.className = "pill-btn";
      b.textContent = term;
      b.addEventListener("click", () => {
        const inp = document.getElementById("search-input");
        if (inp) inp.value = term;
        runWebSearch(term);
      });
      row.appendChild(b);
    });
    const clr = document.createElement("button");
    clr.type = "button";
    clr.className = "pill-btn";
    clr.textContent = "Effacer";
    clr.addEventListener("click", () => { saveWebSearchHistory([]); renderWebSearchHistory(); });
    row.appendChild(clr);
  }
  function isWebMovieItem(x) {
    const t = String(x?.type || "").trim().toLowerCase();
    return t === "movie" || t === "movies" || t === "film";
  }

  function renderWebSearchResultsView() {
    const grid = document.getElementById("search-results");
    const filterRow = document.getElementById("search-filter-row");
    const peopleSec = document.getElementById("search-people-section");
    const peopleRow = document.getElementById("search-people-row");
    const status = document.getElementById("search-status");
    if (!grid) return;

    const all = webSearchAllResults || [];
    const people = webSearchPeopleResults || [];
    const movC = all.filter(isWebMovieItem).length;
    const serC = all.filter(x => !isWebMovieItem(x)).length;
    const pplC = people.length;
    const vis = webSearchFilter === "movie"
      ? all.filter(isWebMovieItem)
      : (webSearchFilter === "series" ? all.filter(x => !isWebMovieItem(x)) : (webSearchFilter === "people" ? [] : all));
    const visPeople = (webSearchFilter === "movie" || webSearchFilter === "series") ? [] : people;

    if (filterRow) {
      if (all.length || pplC) {
        filterRow.classList.remove("hidden");
        filterRow.innerHTML = `
          <button type="button" class="pill-btn ${webSearchFilter === "all" ? "active" : ""}" data-sf="all">Tout (${all.length + pplC})</button>
          <button type="button" class="pill-btn ${webSearchFilter === "movie" ? "active" : ""}" data-sf="movie">Films (${movC})</button>
          <button type="button" class="pill-btn ${webSearchFilter === "series" ? "active" : ""}" data-sf="series">Séries (${serC})</button>
          <button type="button" class="pill-btn ${webSearchFilter === "people" ? "active" : ""}" data-sf="people">Personnalités (${pplC})</button>
        `;
        filterRow.querySelectorAll("[data-sf]").forEach(b => b.addEventListener("click", () => { webSearchFilter = b.dataset.sf; renderWebSearchResultsView(); }));
      } else {
        filterRow.classList.add("hidden");
        filterRow.innerHTML = "";
      }
    }
    grid.className = "poster-grid";
    grid.style.padding = "";
    grid.innerHTML = "";
    vis.forEach(item => grid.appendChild(createPosterCard(item)));
    if (peopleSec && peopleRow) {
      if (visPeople.length) {
        peopleSec.classList.remove("hidden");
        peopleRow.innerHTML = "";
        visPeople.forEach(p => peopleRow.appendChild(createCastChipEl(p)));
      } else {
        peopleSec.classList.add("hidden");
        peopleRow.innerHTML = "";
      }
    }
    if (status) {
      status.textContent = (vis.length || visPeople.length)
        ? `${vis.length ? `${vis.length} film(s)/série(s)` : ""}${vis.length && visPeople.length ? " • " : ""}${visPeople.length ? `${visPeople.length} personnalité(s)` : ""}`
        : "Aucun résultat trouvé pour ce filtre.";
    }
  }

  document.getElementById("btn-clear-search")?.addEventListener("click", () => {
    const inp = document.getElementById("search-input");
    if (inp) inp.value = "";
    document.getElementById("btn-clear-search")?.classList.add("hidden");
    webSearchAllResults = [];
    webSearchPeopleResults = [];
    webSearchFilter = "all";
    document.getElementById("search-filter-row")?.classList.add("hidden");
    document.getElementById("search-people-section")?.classList.add("hidden");
    const grid = document.getElementById("search-results");
    if (grid) grid.innerHTML = "";
    const status = document.getElementById("search-status");
    if (status) status.textContent = "";
  });
  document.getElementById("search-input")?.addEventListener("input", (ev) => {
    document.getElementById("btn-clear-search")?.classList.toggle("hidden", !ev.target.value.trim());
  });
  renderWebSearchHistory();

  async function runWebSearch(explicitQ) {
    const inp = document.getElementById("search-input");
    const q = String(explicitQ ?? inp?.value ?? "").trim();
    const p = activeProfile();
    if (!q || !p) return;
    inp?.blur();
    document.getElementById("btn-clear-search")?.classList.remove("hidden");

    const status = document.getElementById("search-status");
    const grid = document.getElementById("search-results");
    status.textContent = "Recherche en cours...";
    grid.innerHTML = "";

    // MODE TV ISOLÉ : recherche instantanée 0 ms + historique + recherche distante non-bloquante (0 film/série !)
    if (isProfileTvMode(p)) {
      document.getElementById("search-filter-row")?.classList.add("hidden");
      document.getElementById("search-people-section")?.classList.add("hidden");
      addWebSearchHistory(q);
      const seen = new Set();
      const matched = [];
      (state.tvChannels || []).forEach(ch => {
        if (matchesWebTvSearch(ch, q)) {
          const k = `${ch.type}:${ch.id}`;
          if (!seen.has(k)) { seen.add(k); matched.push(ch); }
        }
      });

      // Affichage INSTANTANÉ (0 ms) des résultats locaux !
      grid.className = "tv-channel-grid";
      grid.style.padding = "12px 16px";
      const renderTvSearchHits = () => {
        grid.innerHTML = "";
        status.textContent = matched.length ? `${matched.length} chaîne${matched.length > 1 ? "s" : ""} trouvée${matched.length > 1 ? "s" : ""} pour « ${q} »` : `Aucune chaîne TV trouvée pour « ${q} ».`;
        matched.forEach((ch, i) => grid.appendChild(createTvChannelCard(ch, ch.channelNumber || (i + 1))));
      };
      renderTvSearchHits();

      // Complément distant en arrière-plan (ne bloque jamais l'affichage instantané !)
      const manifestUrls = getProfileAllManifestUrls(p);
      const tvSearchJobs = [];
      for (const mUrl of manifestUrls) {
        const b = baseUrl(mUrl);
        try {
          const mf = (mUrl === p.manifestUrl && state.manifest) ? state.manifest : await fetchJson(`${b}/manifest.json`, 6000);
          const cats = (mf?.catalogs || []).filter(c => {
            const ex = c.extra || [];
            const hasSearch = ex.some(x => x.name.toLowerCase() === "search");
            const otherReq = ex.some(x => x.isRequired && x.name.toLowerCase() !== "search");
            return hasSearch && !otherReq && isTvCatalogDescriptor(c);
          });
          cats.slice(0, 6).forEach(cat => {
            tvSearchJobs.push(
              fetchJson(`${b}/catalog/${encodeURIComponent(cat.type)}/${encodeURIComponent(cat.id)}/search=${encodeURIComponent(q)}.json`, 7000)
                .then(d => ({ base: b, cat, metas: d?.metas || [] }))
            );
          });
        } catch {}
      }
      if (tvSearchJobs.length) {
        const resHits = await Promise.allSettled(tvSearchJobs);
        let addedAny = false;
        for (const r of resHits) {
          if (r.status !== "fulfilled") continue;
          for (const item of r.value.metas) {
            if (/^(tt\d+|tmdb:\d+)$/i.test(String(item.id)) && (item.type === "movie" || item.type === "series")) continue;
            const k = `${item.type}:${item.id}`;
            if (!seen.has(k)) {
              seen.add(k);
              addedAny = true;
              matched.push(classifyWebTvChannel(Object.assign({}, item, {
                category: r.value.cat.name || "TV en direct",
                sourceBaseUrl: r.value.base,
                channelNumber: matched.length + 1
              })));
            }
          }
        }
        if (addedAny && (document.getElementById("search-input")?.value || "").trim() === q) {
          renderTvSearchHits();
        }
      }
      return;
    }

    addWebSearchHistory(q);
    const peoplePromise = searchWebPeople(q);
    const base = baseUrl(p.manifestUrl);
    const seen = new Set();
    const found = [];

    if (/^tt\d+$/i.test(q)) {
      const imdb = q.toLowerCase();
      const hits = await Promise.allSettled(["movie", "series"].map(type => fetchJson(`${base}/meta/${type}/${imdb}.json`)));
      for (const h of hits) {
        if (h.status === "fulfilled" && h.value?.meta) {
          const m = h.value.meta;
          if (!seen.has(`${m.type}:${m.id}`)) {
            seen.add(`${m.type}:${m.id}`);
            found.push(await enrichMetaFrench(m));
          }
        }
      }
    }

    const searchable = (state.manifest?.catalogs || []).filter(c => {
      const ex = c.extra || [];
      const hasSearch = ex.some(x => x.name.toLowerCase() === "search");
      const otherReq = ex.some(x => x.isRequired && x.name.toLowerCase() !== "search");
      return hasSearch && !otherReq && (c.type === "movie" || c.type === "series" || c.type === "anime");
    });

    const catHits = await Promise.allSettled(
      searchable.map(cat => fetchJson(`${base}/catalog/${cat.type}/${encodeURIComponent(cat.id)}/search=${encodeURIComponent(q)}.json`))
    );
    for (const r of catHits) {
      if (r.status !== "fulfilled") continue;
      for (const item of (r.value.metas || [])) {
        if (!item || isPoisonedAddonTitle(item.name)) continue;
        const k = `${item.type}:${item.id}`;
        if (!seen.has(k)) { seen.add(k); found.push(item); }
      }
    }

    const kidsSearch = isProfileKidsMode(p);
    webSearchAllResults = kidsSearch ? found.filter(isAllowedInWebKidsMode) : found;
    webSearchPeopleResults = await peoplePromise;
    webSearchFilter = "all";
    renderWebSearchResultsView();
  }

  document.getElementById("search-form").addEventListener("submit", (e) => {
    e.preventDefault();
    runWebSearch();
  });

  // ==================== AU HASARD (VRAIE DÉCOUVERTE HORS BULLE : FILMS & SÉRIES DU MONDE ENTIER) ====================
  const DISCOVERY_GENRES = [
    "Action", "Adventure", "Animation", "Biography", "Comedy", "Crime",
    "Documentary", "Drama", "Family", "Fantasy", "History", "Horror",
    "Mystery", "Romance", "Sci-Fi", "Thriller", "War", "Western"
  ];
  const TMDB_MOVIE_GENRE_IDS = [28, 12, 16, 35, 80, 99, 18, 10751, 14, 36, 27, 10402, 9648, 10749, 878, 53, 10752, 37];
  const TMDB_TV_GENRE_IDS = [10759, 16, 35, 80, 99, 18, 10751, 9648, 10765, 10768, 37];

  // ==================== STYLES / GENRES UNIVERSELS (AU HASARD + ASSISTANT CINÉPHILE) ====================
  const RANDOM_STYLE_DEFS = {
    all:         { label: "Tous",             cm: null,          tmdbMovie: null,  tmdbTv: null,         lang: null, kw: [] },
    horror:      { label: "Horreur",          cm: "Horror",      tmdbMovie: 27,    tmdbTv: "9648,10765", lang: null, kw: ["horreur","epouvante","peur","flippant","terrifiant","slasher","gore","fantome","demon","zombie","giallo","vampire","surnaturel"] },
    action:      { label: "Action",           cm: "Action",      tmdbMovie: 28,    tmdbTv: "10759",      lang: null, kw: ["action","baston","combat","explosif","arts martiaux","espionnage","super-heros","espion"] },
    thriller:    { label: "Thriller",         cm: "Thriller",    tmdbMovie: 53,    tmdbTv: "9648",       lang: null, kw: ["thriller","suspense","angoisse","tension","psychologique","parano","haletant","twist"] },
    scifi:       { label: "Science-Fiction",  cm: "Sci-Fi",      tmdbMovie: 878,   tmdbTv: "10765",      lang: null, kw: ["science-fiction","science fiction","sf","espace","spatial","futur","cyberpunk","dystopie","alien","extraterrestre","voyage dans le temps","robot"] },
    comedy:      { label: "Comédie",          cm: "Comedy",      tmdbMovie: 35,    tmdbTv: "35",         lang: null, kw: ["comedie","drole","marrant","humour","rire","rigolo","satire","parodie","feel good"] },
    drama:       { label: "Drame",            cm: "Drama",       tmdbMovie: 18,    tmdbTv: "18",         lang: null, kw: ["drame","dramatique","emouvant","poignant","triste","social","intime","auteur"] },
    crime:       { label: "Policier",         cm: "Crime",       tmdbMovie: 80,    tmdbTv: "80",         lang: null, kw: ["policier","polar","crime","enquete","mafia","gangster","braquage","detective","noir","meurtre","tueur"] },
    western:     { label: "Western",          cm: "Western",     tmdbMovie: 37,    tmdbTv: "37",         lang: null, kw: ["western","cowboy","cow-boy","far west","spaghetti","shérif","sherif"] },
    adventure:   { label: "Aventure",         cm: "Adventure",   tmdbMovie: 12,    tmdbTv: "10759",      lang: null, kw: ["aventure","expedition","quete","tresor","voyage","pirate","exploration"] },
    fantasy:     { label: "Fantastique",      cm: "Fantasy",     tmdbMovie: 14,    tmdbTv: "10765",      lang: null, kw: ["fantastique","fantasy","magie","sorcier","dragon","medieval","feerie","conte"] },
    animation:   { label: "Animation",        cm: "Animation",   tmdbMovie: 16,    tmdbTv: "16",         lang: null, kw: ["animation","dessin anime","pixar","stop motion"] },
    anime:       { label: "Anime japonais",   cm: "Animation",   tmdbMovie: 16,    tmdbTv: "16",         lang: "ja", kw: ["anime","japonais anime","manga","ghibli","shonen","seinen","otaku"] },
    kdrama:      { label: "K-Drama",          cm: "Drama",       tmdbMovie: 18,    tmdbTv: "18",         lang: "ko", kw: ["kdrama","k-drama","k drama","coreen","coreenne","coree","drama coreen","serie coreenne","film coreen","seoul","dorama coreen"] },
    romance:     { label: "Romance",          cm: "Romance",     tmdbMovie: 10749, tmdbTv: "10749",      lang: null, kw: ["romance","amour","romantique","couple","passion","sentimental"] },
    war:         { label: "Guerre",           cm: "War",         tmdbMovie: 10752, tmdbTv: "10768",      lang: null, kw: ["guerre","militaire","soldat","bataille","seconde guerre","vietnam"] },
    history:     { label: "Histoire",         cm: "History",     tmdbMovie: 36,    tmdbTv: "36",         lang: null, kw: ["histoire","historique","epoque","biopic","antiquite","moyen age"] },
    documentary: { label: "Documentaire",     cm: "Documentary", tmdbMovie: 99,    tmdbTv: "99",         lang: null, kw: ["documentaire","docu","reportage","vrai","reel"] },
    mystery:     { label: "Mystère",          cm: "Mystery",     tmdbMovie: 9648,  tmdbTv: "9648",       lang: null, kw: ["mystere","enigme","secret","disparition","labyrinthe","etrange"] },
    family:      { label: "Famille",          cm: "Family",      tmdbMovie: 10751, tmdbTv: "10751",      lang: null, kw: ["famille","familial","enfant","enfants","jeunesse","tout public"] },
    music:       { label: "Musique",          cm: "Music",       tmdbMovie: 10402, tmdbTv: "10402",      lang: null, kw: ["musique","musical","concert","chanson","rock","jazz","opera"] }
  };

  // Coffre cinéphile vérifié (classiques, pépites de niche, films courts & séries cultes) :
  // garantit des conseils irréprochables et sans spoiler même sans clé TMDB !
  const CINEPHILE_CURATED_VAULT = [
    { id: "tt0053459", type: "movie", name: "Les Yeux sans visage", year: 1960, runtime: 88, genres: ["horror","drama","mystery"], rating: "7.6", classic: true, niche: true, lang: "fr", director: "Georges Franju", pitch: "Chef-d'œuvre poétique et glaçant du fantastique français : un chirurgien obsédé tente l'impossible pour rendre son visage à sa fille. En moins d'1h30, Franju marie grâce onirique et effroi chirurgical." },
    { id: "tt0082933", type: "movie", name: "Possession", year: 1981, runtime: 124, genres: ["horror","drama","thriller"], rating: "7.3", classic: true, niche: true, lang: "fr", director: "Andrzej Żuławski", pitch: "Un vertige viscéral et culte dans un Berlin divisé, porté par une Isabelle Adjani habitée. Une rupture amoureuse bascule peu à peu dans l'étrange le plus magnétique." },
    { id: "tt0055018", type: "movie", name: "Les Innocents", year: 1961, runtime: 100, genres: ["horror","mystery","thriller"], rating: "7.8", classic: true, niche: true, lang: "en", director: "Jack Clayton", pitch: "L'un des plus beaux films de maison hantée jamais tournés : un noir et blanc somptueux, une gouvernante gagnée par le doute et une tension psychologique d'une élégance rare, en 1h40." },
    { id: "tt0055830", type: "movie", name: "Le Carnaval des âmes", year: 1962, runtime: 78, genres: ["horror","mystery"], rating: "7.1", classic: true, niche: true, lang: "en", director: "Herk Harvey", pitch: "Véritable pépite indépendante tournée en 1h18 : après un accident, une jeune organiste est attirée par un pavillon abandonné. Une atmosphère spectrale qui a inspiré David Lynch et George Romero." },
    { id: "tt0076786", type: "movie", name: "Suspiria", year: 1977, runtime: 98, genres: ["horror","fantasy","mystery"], rating: "7.3", classic: true, niche: true, lang: "it", director: "Dario Argento", pitch: "Un cauchemar baroque en Technicolor rouge sang dans une académie de danse allemande, porté par la bande-son hypnotique des Goblin. En 1h38, un classique absolu du cinéma de genre." },
    { id: "tt0069995", type: "movie", name: "Ne vous retournez pas", year: 1973, runtime: 110, genres: ["horror","thriller","mystery"], rating: "7.1", classic: true, niche: true, lang: "en", director: "Nicolas Roeg", pitch: "Une Venise hivernale et labyrinthique, un montage brillant et une mélancolie qui serre la gorge. Un thriller surnaturel d'une finesse rare qui dure 1h50." },
    { id: "tt0076162", type: "movie", name: "Hausu", year: 1977, runtime: 88, genres: ["horror","comedy","fantasy"], rating: "7.2", classic: true, niche: true, lang: "ja", director: "Nobuhiko Ōbayashi", pitch: "OVNI psychédélique japonais de 1h28 totalement inclassable : sept lycéennes rendent visite à une tante dans une demeure où chaque pièce obéit à une logique de rêve fou." },
    { id: "tt0096163", type: "movie", name: "L'Homme qui voulait savoir", year: 1988, runtime: 107, genres: ["thriller","horror","mystery"], rating: "7.7", classic: true, niche: true, lang: "fr", director: "George Sluizer", pitch: "Disparition éclair sur une aire d'autoroute et obsession méthodique : Kubrick lui-même disait n'avoir jamais vu de film aussi terrifiant. Froid, précis et inoubliable en 1h47." },
    { id: "tt0099871", type: "movie", name: "L'Échelle de Jacob", year: 1990, runtime: 113, genres: ["horror","thriller","mystery","drama"], rating: "7.4", classic: true, niche: true, lang: "en", director: "Adrian Lyne", pitch: "Hallucinations urbaines, paranoïa et émotion brute dans le New York des années 70 : un classique de l'horreur psychologique qui a directement inspiré Silent Hill, en 1h53." },
    { id: "tt0123948", type: "movie", name: "Cure", year: 1997, runtime: 111, genres: ["horror","thriller","crime","mystery"], rating: "7.5", classic: true, niche: true, lang: "ja", director: "Kiyoshi Kurosawa", pitch: "Un polar hypnotique japonais où des citoyens ordinaires commettent l'impensable sans savoir pourquoi. Minimaliste, obsédant et d'une maîtrise glaciale en 1h51." },
    { id: "tt0235198", type: "movie", name: "Audition", year: 1999, runtime: 115, genres: ["horror","drama","mystery","thriller"], rating: "7.1", classic: true, niche: true, lang: "ja", director: "Takashi Miike", pitch: "Un mélodrame délicat qui glisse insensiblement vers le malaise pur. Une montée en puissance redoutable de précision, en 1h55." },
    { id: "tt0261983", type: "movie", name: "Session 9", year: 2001, runtime: 97, genres: ["horror","mystery","thriller"], rating: "6.4", classic: false, niche: true, lang: "en", director: "Brad Anderson", pitch: "Une équipe de désamiantage dans un ancien hôpital psychiatrique abandonné et des bandes audio troublantes : un huis clos nerveux et oppressant de 1h37 sans effets gratuits." },
    { id: "tt0046911", type: "movie", name: "Les Diaboliques", year: 1955, runtime: 117, genres: ["thriller","crime","horror","mystery"], rating: "8.1", classic: true, niche: false, lang: "fr", director: "Henri-Georges Clouzot", pitch: "Deux femmes unies contre un directeur tyrannique dans un pensionnat austère : une mécanique de suspense implacable signée Clouzot, en 1h57." },
    { id: "tt0048424", type: "movie", name: "La Nuit du chasseur", year: 1955, runtime: 92, genres: ["thriller","crime","drama"], rating: "8.0", classic: true, niche: true, lang: "en", director: "Charles Laughton", pitch: "L'unique film réalisé par Charles Laughton : un conte expressionniste fascinant avec Robert Mitchum en faux prédicateur, d'une beauté visuelle sidérante en 1h32." },
    { id: "tt0063032", type: "movie", name: "Le Grand Silence", year: 1968, runtime: 105, genres: ["western","drama","action"], rating: "7.6", classic: true, niche: true, lang: "it", director: "Sergio Corbucci", pitch: "Un western spaghetti enneigé, crépusculaire et radical avec Jean-Louis Trintignant et Klaus Kinski, sublimé par Ennio Morricone, en 1h45." },
    { id: "tt0067411", type: "movie", name: "John McCabe", year: 1971, runtime: 120, genres: ["western","drama"], rating: "7.6", classic: true, niche: true, lang: "en", director: "Robert Altman", pitch: "Anti-western mélancolique et hivernal baigné par les chansons de Leonard Cohen : un regard profondément humain sur la naissance d'une ville frontière, en 2h pile." },
    { id: "tt0062229", type: "movie", name: "Le Samouraï", year: 1967, runtime: 105, genres: ["crime","thriller","drama"], rating: "8.0", classic: true, niche: false, lang: "fr", director: "Jean-Pierre Melville", pitch: "Alain Delon en tueur méthodique dans un Paris bleu acier : un polar minimaliste d'une élégance légendaire qui a redéfini tout le cinéma criminel moderne, en 1h45." },
    { id: "tt0118929", type: "movie", name: "Dark City", year: 1998, runtime: 100, genres: ["scifi","mystery","thriller"], rating: "7.6", classic: true, niche: true, lang: "en", director: "Alex Proyas", pitch: "Un homme se réveille amnésique dans une métropole sans soleil dont l'architecture se transforme à minuit. Un bijou néo-noir de science-fiction de 1h40, sorti juste avant Matrix." },
    { id: "tt2866360", type: "movie", name: "Coherence", year: 2013, runtime: 89, genres: ["scifi","thriller","mystery"], rating: "7.2", classic: false, niche: true, lang: "en", director: "James Ward Byrkit", pitch: "Un dîner entre amis le soir du passage d'une comète qui vire au casse-tête vertigineux. Tourné presque sans budget mais brillamment écrit, en 1h29." },
    { id: "tt1182345", type: "movie", name: "Moon", year: 2009, runtime: 97, genres: ["scifi","drama","mystery"], rating: "7.8", classic: false, niche: true, lang: "en", director: "Duncan Jones", pitch: "Sam Rockwell seul sur une base lunaire à la fin d'un contrat de trois ans : une science-fiction intime, intelligente et émouvante de 1h37." },
    { id: "tt0156887", type: "movie", name: "Perfect Blue", year: 1997, runtime: 81, genres: ["anime","animation","thriller","horror","mystery"], rating: "8.0", classic: true, niche: true, lang: "ja", director: "Satoshi Kon", pitch: "Une idole japonaise qui se tourne vers le cinéma voit la frontière entre réalité et fantasme se fissurer. Un thriller animé virtuose de 1h21 qui a marqué Darren Aronofsky." },
    { id: "tt0851578", type: "movie", name: "Paprika", year: 2006, runtime: 90, genres: ["anime","animation","scifi","fantasy","mystery"], rating: "7.7", classic: false, niche: true, lang: "ja", director: "Satoshi Kon", pitch: "Une machine permettant d'entrer dans les rêves est dérobée et fait déborder l'inconscient dans la ville. Un feu d'artifice visuel de 1h30 qui a inspiré Inception." },
    { id: "tt0110413", type: "movie", name: "Léon", year: 1994, runtime: 110, genres: ["action","crime","drama","thriller"], rating: "8.5", classic: true, niche: false, lang: "fr", director: "Luc Besson", pitch: "Un tueur solitaire et une jeune voisine en quête de protection dans un New York fiévreux : rythme nerveux, émotion et mise en scène redoutable en 1h50." },
    { id: "tt0353969", type: "movie", name: "Memories of Murder", year: 2003, runtime: 131, genres: ["kdrama","crime","thriller","drama","mystery"], rating: "8.1", classic: false, niche: false, lang: "ko", director: "Bong Joon-ho", pitch: "L'enquête obstinée de deux détectives dans la Corée rurale des années 80 : à la fois tendu, ironique et profondément humain." },
    { id: "tt6751668", type: "movie", name: "Parasite", year: 2019, runtime: 132, genres: ["kdrama","thriller","drama","comedy"], rating: "8.5", classic: false, niche: false, lang: "ko", director: "Bong Joon-ho", pitch: "Deux familles que tout oppose s'imbriquent dans un engrenage d'une précision diabolique : Palme d'or coréenne jubilatoire, drôle et tranchante." },
    { id: "tt0364569", type: "movie", name: "Oldboy", year: 2003, runtime: 120, genres: ["kdrama","thriller","action","mystery","drama"], rating: "8.3", classic: true, niche: false, lang: "ko", director: "Park Chan-wook", pitch: "Enfermé quinze ans sans explication puis relâché soudainement, un homme n'a que cinq jours pour découvrir la vérité : un sommet virtuose du cinéma coréen." },
    { id: "tt4016934", type: "movie", name: "Mademoiselle", year: 2016, runtime: 145, genres: ["kdrama","thriller","romance","drama"], rating: "8.1", classic: false, niche: true, lang: "ko", director: "Park Chan-wook", pitch: "Dans la Corée des années 30, une jeune pickpocket engagée comme servante orchestre un jeu de dupes raffiné où chaque regard dissimule un retournement." },
    { id: "tt10850932", type: "series", name: "Crash Landing on You", year: 2019, runtime: 75, genres: ["kdrama","romance","comedy","drama"], rating: "8.7", classic: false, niche: false, lang: "ko", director: "Lee Jeong-hyo", pitch: "Une héritière sud-coréenne atterrit en parapente au nord de la frontière et croise un officier intègre : le K-Drama culte qui mêle émotion, humour et grand romanesque." },
    { id: "tt5994364", type: "series", name: "Goblin", year: 2016, runtime: 75, genres: ["kdrama","fantasy","romance","drama"], rating: "8.6", classic: false, niche: false, lang: "ko", director: "Lee Eung-bok", pitch: "Un immortel en quête de délivrance, une lycéenne solaire et une faucheuse amnésique : un K-Drama fantastique somptueux à la bande-son inoubliable." },
    { id: "tt10919420", type: "series", name: "Squid Game", year: 2021, runtime: 55, genres: ["kdrama","thriller","drama","action","mystery"], rating: "8.0", classic: false, niche: false, lang: "ko", director: "Hwang Dong-hyuk", pitch: "Des joueurs endettés s'affrontent dans des jeux d'enfants géants à l'enjeu implacable : un phénomène mondial coréen d'une tension redoutable." },
    { id: "tt12392504", type: "series", name: "Vincenzo", year: 2021, runtime: 80, genres: ["kdrama","crime","comedy","action","drama"], rating: "8.4", classic: false, niche: false, lang: "ko", director: "Kim Hee-won", pitch: "Un avocat élevé par la mafia italienne rentre à Séoul et mène une croisade flamboyante et délicieusement ironique contre un conglomérat corrompu." },
    { id: "tt21344706", type: "series", name: "The Glory", year: 2022, runtime: 52, genres: ["kdrama","thriller","drama"], rating: "8.1", classic: false, niche: false, lang: "ko", director: "Ahn Gil-ho", pitch: "Une revanche méticuleusement préparée pendant des années contre d'anciens harceleurs : un thriller coréen implacable, tendu et magistralement interprété." },
    { id: "tt20869502", type: "series", name: "Extraordinary Attorney Woo", year: 2022, runtime: 70, genres: ["kdrama","drama","comedy"], rating: "8.7", classic: false, niche: false, lang: "ko", director: "Yoo In-sik", pitch: "Une jeune avocate brillante sur le spectre autistique bouscule un grand cabinet de Séoul par sa mémoire prodigieuse et son regard lumineux sur la justice." },
    { id: "tt6611916", type: "series", name: "Kingdom", year: 2019, runtime: 50, genres: ["kdrama","horror","action","history","thriller"], rating: "8.3", classic: false, niche: false, lang: "ko", director: "Kim Seong-hun", pitch: "Intrigues de palais dans la Corée médiévale Joseon et épidémie foudroyante : un K-Drama d'horreur historique visuellement époustouflant." },
    { id: "tt0118694", type: "movie", name: "In the Mood for Love", year: 2000, runtime: 98, genres: ["romance","drama"], rating: "8.1", classic: true, niche: true, lang: "zh", director: "Wong Kar-wai", pitch: "Dans le Hong Kong de 1962, deux voisins découvrent la trahison de leurs conjoints et tissent une retenue bouleversante. Un poème visuel et musical de 1h38." },
    { id: "tt0053198", type: "movie", name: "Les Quatre Cents Coups", year: 1959, runtime: 99, genres: ["drama"], rating: "8.1", classic: true, niche: false, lang: "fr", director: "François Truffaut", pitch: "L'échappée libre et tendre d'Antoine Doinel dans le Paris des années 50 : l'acte de naissance de la Nouvelle Vague, vif et intemporel en 1h39." },
    { id: "tt0062136", type: "movie", name: "PlayTime", year: 1967, runtime: 115, genres: ["comedy"], rating: "7.8", classic: true, niche: true, lang: "fr", director: "Jacques Tati", pitch: "Monsieur Hulot égaré dans un Paris ultramoderne en verre et acier : une chorégraphie comique géniale où chaque coin de l'écran cache un gag." },
    { id: "tt0057012", type: "movie", name: "Docteur Folamour", year: 1964, runtime: 95, genres: ["comedy","war"], rating: "8.3", classic: true, niche: false, lang: "en", director: "Stanley Kubrick", pitch: "Une satire au vitriol de la guerre froide où l'absurdité militaire frôle l'apocalypse, avec un Peter Sellers génial dans trois rôles, en 1h35." },
    { id: "tt0098936", type: "series", name: "Twin Peaks", year: 1990, runtime: 47, genres: ["mystery","drama","thriller","horror"], rating: "8.7", classic: true, niche: false, lang: "en", director: "David Lynch", pitch: "L'agent Dale Cooper enquête dans une petite ville forestière où café noir, secrets feutrés et étrangeté onirique ont révolutionné la télévision moderne." },
    { id: "tt0108906", type: "series", name: "L'Hôpital et ses fantômes", year: 1994, runtime: 60, genres: ["horror","comedy","mystery","drama"], rating: "8.2", classic: true, niche: true, lang: "da", director: "Lars von Trier", pitch: "Dans le plus grand hôpital de Copenhague, la science se heurte à des phénomènes étranges sur un ton à la fois glaçant et délicieusement absurde." },
    { id: "tt7366338", type: "series", name: "Chernobyl", year: 2019, runtime: 60, genres: ["drama","history","thriller"], rating: "9.3", classic: false, niche: false, lang: "en", director: "Johan Renck", pitch: "Cinq épisodes d'une intensité stupéfiante qui retracent la catastrophe de 1986 au plus près de ceux qui ont tout risqué pour limiter l'irréparable." },
    { id: "tt5753856", type: "series", name: "Dark", year: 2017, runtime: 55, genres: ["scifi","mystery","thriller","drama"], rating: "8.7", classic: false, niche: false, lang: "de", director: "Baran bo Odar", pitch: "Dans une petite ville allemande bordée par une centrale, la disparition d'un enfant révèle un labyrinthe familial sur plusieurs générations d'une rigueur fascinante." },
    { id: "tt0213338", type: "series", name: "Cowboy Bebop", year: 1998, runtime: 25, genres: ["anime","animation","scifi","action","western"], rating: "8.9", classic: true, niche: false, lang: "ja", director: "Shin'ichirō Watanabe", pitch: "Chasseurs de primes désabusés, jazz incandescent et mélancolie spatiale : un classique indémodable de l'animation japonaise en 26 épisodes nerveux." },
    { id: "tt0436992", type: "series", name: "Les Contes de la crypte", year: 1989, runtime: 28, genres: ["horror","comedy","mystery"], rating: "8.0", classic: true, niche: true, lang: "en", director: "Walter Hill", pitch: "Des histoires d'épouvante courtes, malicieuses et délicieusement rétro de moins de 30 minutes, réalisées par de grands noms du cinéma de genre." },
    { id: "tt0052520", type: "series", name: "La Quatrième Dimension", year: 1959, runtime: 25, genres: ["scifi","horror","mystery","fantasy"], rating: "9.1", classic: true, niche: false, lang: "en", director: "Rod Serling", pitch: "Des récits courts de 25 minutes à la chute inoubliable, entre fantastique, science-fiction et satire humaine : la matrice de toute la fiction étrange moderne." }
  ];

  // Mémoire session anti-répétition infinie (ID brut + ID enrichi + titre normalisé -> 0 boucle garantie !)
  const sessionSeenRandomIds = new Set();
  const sessionSeenRandomTitles = new Set();
  function normRandomTitleKey(name) {
    return String(name || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[^a-z0-9]/g, "");
  }
  function isRandomItemAlreadySeen(item, hardExcluded) {
    if (!item) return true;
    const k = `${item.type}:${item.id}`;
    const nt = normRandomTitleKey(item.name);
    if (hardExcluded.has(k) || sessionSeenRandomIds.has(k) || sessionSeenRandomIds.has(String(item.id))) return true;
    if (nt && sessionSeenRandomTitles.has(nt)) return true;
    return false;
  }
  function markRandomItemSeen(rawItem, enrichedItem) {
    [rawItem, enrichedItem].forEach(it => {
      if (!it) return;
      if (it.id) {
        sessionSeenRandomIds.add(`${it.type}:${it.id}`);
        sessionSeenRandomIds.add(String(it.id));
      }
      const nt = normRandomTitleKey(it.name);
      if (nt) sessionSeenRandomTitles.add(nt);
    });
    if (rawItem?.id) {
      const k = `${rawItem.type}:${rawItem.id}`;
      state.recentRandomKeys = [k, ...state.recentRandomKeys.filter(x => x !== k)].slice(0, 120);
    }
    if (enrichedItem?.id) {
      const k2 = `${enrichedItem.type}:${enrichedItem.id}`;
      state.recentRandomKeys = [k2, ...state.recentRandomKeys.filter(x => x !== k2)].slice(0, 120);
    }
  }
  // Pools coréens vérifiés (24 séries K-Drama + 16 films coréens) : garantit 100 % de vrais K-Dramas même sans clé TMDB !
  const KDRAMA_POOL_SERIES = [
    { id: "tt10850932", type: "series", name: "Crash Landing on You", year: "2019", originalLanguage: "ko", genres: ["K-Drama", "Romance", "Drame"] },
    { id: "tt5994364",  type: "series", name: "Goblin", year: "2016", originalLanguage: "ko", genres: ["K-Drama", "Fantastique", "Romance"] },
    { id: "tt10919420", type: "series", name: "Squid Game", year: "2021", originalLanguage: "ko", genres: ["K-Drama", "Thriller", "Drame"] },
    { id: "tt12392504", type: "series", name: "Vincenzo", year: "2021", originalLanguage: "ko", genres: ["K-Drama", "Policier", "Comédie"] },
    { id: "tt21344706", type: "series", name: "The Glory", year: "2022", originalLanguage: "ko", genres: ["K-Drama", "Thriller", "Drame"] },
    { id: "tt20869502", type: "series", name: "Extraordinary Attorney Woo", year: "2022", originalLanguage: "ko", genres: ["K-Drama", "Drame", "Comédie"] },
    { id: "tt6611916",  type: "series", name: "Kingdom", year: "2019", originalLanguage: "ko", genres: ["K-Drama", "Horreur", "Histoire"] },
    { id: "tt14169960", type: "series", name: "All of Us Are Dead", year: "2022", originalLanguage: "ko", genres: ["K-Drama", "Horreur", "Action"] },
    { id: "tt11612120", type: "series", name: "Sweet Home", year: "2020", originalLanguage: "ko", genres: ["K-Drama", "Horreur", "Science-Fiction"] },
    { id: "tt11239552", type: "series", name: "Itaewon Class", year: "2020", originalLanguage: "ko", genres: ["K-Drama", "Drame"] },
    { id: "tt12451520", type: "series", name: "It's Okay to Not Be Okay", year: "2020", originalLanguage: "ko", genres: ["K-Drama", "Romance", "Drame"] },
    { id: "tt14518756", type: "series", name: "Hometown Cha-Cha-Cha", year: "2021", originalLanguage: "ko", genres: ["K-Drama", "Romance", "Comédie"] },
    { id: "tt14819828", type: "series", name: "Business Proposal", year: "2022", originalLanguage: "ko", genres: ["K-Drama", "Romance", "Comédie"] },
    { id: "tt20859920", type: "series", name: "Alchemy of Souls", year: "2022", originalLanguage: "ko", genres: ["K-Drama", "Fantastique", "Action"] },
    { id: "tt10220588", type: "series", name: "Hotel del Luna", year: "2019", originalLanguage: "ko", genres: ["K-Drama", "Fantastique", "Romance"] },
    { id: "tt5332206",  type: "series", name: "Signal", year: "2016", originalLanguage: "ko", genres: ["K-Drama", "Policier", "Science-Fiction"] },
    { id: "tt7923710",  type: "series", name: "My Mister", year: "2018", originalLanguage: "ko", genres: ["K-Drama", "Drame"] },
    { id: "tt5182866",  type: "series", name: "Reply 1988", year: "2015", originalLanguage: "ko", genres: ["K-Drama", "Comédie", "Drame"] },
    { id: "tt15477488", type: "series", name: "Twenty-Five Twenty-One", year: "2022", originalLanguage: "ko", genres: ["K-Drama", "Romance", "Drame"] },
    { id: "tt27668559", type: "series", name: "Queen of Tears", year: "2024", originalLanguage: "ko", genres: ["K-Drama", "Romance", "Comédie"] },
    { id: "tt12940504", type: "series", name: "My Name", year: "2021", originalLanguage: "ko", genres: ["K-Drama", "Action", "Thriller"] },
    { id: "tt24640580", type: "series", name: "Moving", year: "2023", originalLanguage: "ko", genres: ["K-Drama", "Action", "Fantastique"] },
    { id: "tt11769304", type: "series", name: "Hospital Playlist", year: "2020", originalLanguage: "ko", genres: ["K-Drama", "Drame", "Comédie"] },
    { id: "tt6958022",  type: "series", name: "Stranger", year: "2017", originalLanguage: "ko", genres: ["K-Drama", "Thriller", "Policier"] }
  ];
  const KDRAMA_POOL_MOVIES = [
    { id: "tt6751668",  type: "movie", name: "Parasite", year: "2019", originalLanguage: "ko", genres: ["K-Drama", "Thriller", "Drame"] },
    { id: "tt0364569",  type: "movie", name: "Oldboy", year: "2003", originalLanguage: "ko", genres: ["K-Drama", "Thriller", "Action"] },
    { id: "tt0353969",  type: "movie", name: "Memories of Murder", year: "2003", originalLanguage: "ko", genres: ["K-Drama", "Policier", "Thriller"] },
    { id: "tt5700672",  type: "movie", name: "Dernier train pour Busan", year: "2016", originalLanguage: "ko", genres: ["K-Drama", "Horreur", "Action"] },
    { id: "tt4016934",  type: "movie", name: "Mademoiselle", year: "2016", originalLanguage: "ko", genres: ["K-Drama", "Thriller", "Romance"] },
    { id: "tt5215952",  type: "movie", name: "The Strangers (The Wailing)", year: "2016", originalLanguage: "ko", genres: ["K-Drama", "Horreur", "Mystère"] },
    { id: "tt1588170",  type: "movie", name: "J'ai rencontré le Diable", year: "2010", originalLanguage: "ko", genres: ["K-Drama", "Thriller", "Horreur"] },
    { id: "tt7282468",  type: "movie", name: "Burning", year: "2018", originalLanguage: "ko", genres: ["K-Drama", "Mystère", "Drame"] },
    { id: "tt12477480", type: "movie", name: "Decision to Leave", year: "2022", originalLanguage: "ko", genres: ["K-Drama", "Romance", "Mystère"] },
    { id: "tt1190539",  type: "movie", name: "The Chaser", year: "2008", originalLanguage: "ko", genres: ["K-Drama", "Thriller", "Policier"] },
    { id: "tt1216496",  type: "movie", name: "Mother", year: "2009", originalLanguage: "ko", genres: ["K-Drama", "Thriller", "Drame"] },
    { id: "tt0468492",  type: "movie", name: "The Host", year: "2006", originalLanguage: "ko", genres: ["K-Drama", "Science-Fiction", "Horreur"] },
    { id: "tt1527788",  type: "movie", name: "The Man from Nowhere", year: "2010", originalLanguage: "ko", genres: ["K-Drama", "Action", "Thriller"] },
    { id: "tt0456912",  type: "movie", name: "A Bittersweet Life", year: "2005", originalLanguage: "ko", genres: ["K-Drama", "Action", "Policier"] },
    { id: "tt13238346", type: "movie", name: "Past Lives", year: "2023", originalLanguage: "ko", genres: ["K-Drama", "Romance", "Drame"] },
    { id: "tt2625030",  type: "movie", name: "New World", year: "2013", originalLanguage: "ko", genres: ["K-Drama", "Policier", "Thriller"] }
  ];

  function matchesSelectedStyle(item, styleKey) {
    if (!styleKey || styleKey === "all") return true;
    const def = RANDOM_STYLE_DEFS[styleKey];
    if (!def) return true;
    const gBlob = (item.genres || []).map(g => alphanemaSortKey(g)).join(" ");
    if (styleKey === "kdrama") {
      if (item.originalLanguage === "ko" || item.lang === "ko") return true;
      if (gBlob.includes("kdrama") || gBlob.includes("coree")) return true;
      const country = alphanemaSortKey(item.country || "");
      return country.includes("korea") || country.includes("coree");
    }
    if (!gBlob) return true;
    if (styleKey === "anime") {
      return gBlob.includes("anim") || gBlob.includes("anime") || (item.originalLanguage === "ja");
    }
    const targetFr = alphanemaSortKey(def.label);
    const targetEn = alphanemaSortKey(def.cm || "");
    return gBlob.includes(targetFr) || (targetEn && gBlob.includes(targetEn)) || def.kw.slice(0, 3).some(k => gBlob.includes(k));
  }
  function shuffleArrayInPlace(arr) {
    for (let i = arr.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      [arr[i], arr[j]] = [arr[j], arr[i]];
    }
    return arr;
  }

  let randomSelectedStyle = "all";
  let cinephileAiMode = false;
  let cinephileSpeechRec = null;
  let cinephileIsListening = false;
  let cinephileAudioEl = null;
  let cinephileLastSpokenText = "";
  let cinephileContext = {
    type: null,
    style: null,
    maxRuntime: null,
    minRuntime: null,
    classic: false,
    recent: false,
    niche: false,
    decadeStart: null,
    decadeEnd: null,
    lang: null,
    lastQuery: "",
    excludedIds: new Set(),
    excludedTitles: new Set()
  };

  let cinephileSpeechGen = 0;
  let cinephileActiveSource = null;

  function syncCinechatAutoVoiceUi() {
    const enabled = state.settings.cinechatAutoVoice !== false;
    const quickBtn = document.getElementById("btn-ai-autovoice-quick");
    if (quickBtn) {
      quickBtn.classList.toggle("active", enabled);
      quickBtn.setAttribute("aria-pressed", enabled ? "true" : "false");
      quickBtn.textContent = enabled ? "🔊 Voix auto" : "🔇 Voix off";
    }
    const setChk = document.getElementById("set-cinechat-autovoice");
    if (setChk) setChk.checked = enabled;
  }

  function stopCinephileSpeech() {
    cinephileSpeechGen++;
    try { window.speechSynthesis?.cancel(); } catch {}
    if (cinephileActiveSource) {
      try { cinephileActiveSource.stop(); } catch {}
      try { cinephileActiveSource.disconnect(); } catch {}
      cinephileActiveSource = null;
    }
    if (cinephileAudioEl) {
      try { cinephileAudioEl.pause(); cinephileAudioEl.currentTime = 0; } catch {}
      cinephileAudioEl = null;
    }
    const stopBtn = document.getElementById("btn-ai-stop-voice");
    if (stopBtn) {
      stopBtn.textContent = "🔊";
      stopBtn.setAttribute("aria-label", "Réécouter la voix de CinéChat");
      stopBtn.dataset.speaking = "0";
    }
  }

  function splitCinephileSpeechChunks(text) {
    const sentences = String(text || "").replace(/\s+/g, " ").trim().split(/(?<=[.!?…])\s+/);
    const chunks = [];
    let cur = "";
    for (const s of sentences) {
      if (!s) continue;
      if ((cur + " " + s).trim().length <= 290) {
        cur = (cur ? cur + " " : "") + s;
      } else {
        if (cur) chunks.push(cur);
        cur = s.slice(0, 290);
      }
    }
    if (cur) chunks.push(cur);
    return chunks.slice(0, 4);
  }

  async function speakCinephilePitch(text, { force = false } = {}) {
    const clean = String(text || "").replace(/\s+/g, " ").trim();
    if (!clean) return;
    stopCinephileSpeech();
    cinephileLastSpokenText = clean;
    const stopBtn = document.getElementById("btn-ai-stop-voice");
    if (stopBtn) {
      stopBtn.classList.remove("hidden");
    }
    if (!force && state.settings?.cinechatAutoVoice === false) {
      if (stopBtn) {
        stopBtn.textContent = "🔊";
        stopBtn.dataset.speaking = "0";
        stopBtn.setAttribute("aria-label", "Écouter la réponse de CinéChat");
      }
      return;
    }
    const myGen = ++cinephileSpeechGen;
    if (stopBtn) {
      stopBtn.textContent = "⏹️";
      stopBtn.dataset.speaking = "1";
      stopBtn.setAttribute("aria-label", "Couper la voix de CinéChat");
    }
    const finishUi = () => {
      if (myGen !== cinephileSpeechGen) return;
      if (stopBtn) {
        stopBtn.textContent = "🔊";
        stopBtn.dataset.speaking = "0";
        stopBtn.setAttribute("aria-label", "Réécouter la voix de CinéChat");
      }
    };

    // 1) Voix neurale HD Edge-TTS 24h/24 jouée via WebAudio déverrouillé (0 blocage Safari iOS + ultra-naturelle !)
    const chunks = splitCinephileSpeechChunks(clean);
    const voice = (state.settings?.ttsVoice && state.settings.ttsVoice !== "fr-FR-HenriNeural")
      ? state.settings.ttsVoice
      : "fr-FR-VivienneMultilingualNeural";
    const rate = 1.02;
    try {
      unlockTtsAudioContext(false);
      if (ttsAudioCtx && ttsGainNode) {
        if (ttsAudioCtx.state !== "running") await ttsAudioCtx.resume().catch(() => {});
        const firstBuf = await fetchAndDecodeTts(chunks[0], voice, rate);
        if (myGen !== cinephileSpeechGen) return;
        if (firstBuf) {
          // Précharge les phrases suivantes en parallèle pour une lecture fluide sans blanc
          const nextProms = chunks.slice(1).map(c => fetchAndDecodeTts(c, voice, rate));
          const playBuf = (buf) => new Promise((resolve) => {
            if (!buf || myGen !== cinephileSpeechGen || !ttsAudioCtx) { resolve(); return; }
            try {
              const src = ttsAudioCtx.createBufferSource();
              src.buffer = buf;
              const g = ttsAudioCtx.createGain();
              g.gain.value = 1.0;
              src.connect(g);
              g.connect(ttsAudioCtx.destination);
              cinephileActiveSource = src;
              src.onended = () => { if (cinephileActiveSource === src) cinephileActiveSource = null; resolve(); };
              src.start(0);
            } catch { resolve(); }
          });
          await playBuf(firstBuf);
          for (const p of nextProms) {
            if (myGen !== cinephileSpeechGen) return;
            const b = await p;
            await playBuf(b);
          }
          finishUi();
          return;
        }
      }
    } catch {}

    // 2) Repli MP3 direct (Chrome / Desktop si WebAudio indisponible)
    try {
      const base = (typeof getEdgeGateway === "function" ? getEdgeGateway() : "") || "";
      if (base && myGen === cinephileSpeechGen) {
        const u = `${base.replace(/\/$/, "")}/tts?voice=${encodeURIComponent(voice)}&rate=1.02&text=${encodeURIComponent(chunks[0])}`;
        const resp = await fetch(u, { signal: AbortSignal.timeout ? AbortSignal.timeout(4500) : undefined });
        if (resp.ok && myGen === cinephileSpeechGen) {
          const blob = await resp.blob();
          if (blob.size > 500) {
            const audio = new Audio(URL.createObjectURL(blob));
            cinephileAudioEl = audio;
            audio.onended = finishUi;
            audio.onerror = finishUi;
            await audio.play();
            return;
          }
        }
      }
    } catch {}

    // 3) Secours natif navigateur / OS (meilleure voix française naturelle disponible)
    try {
      if ("speechSynthesis" in window && myGen === cinephileSpeechGen) {
        const utt = new SpeechSynthesisUtterance(clean);
        utt.lang = "fr-FR";
        utt.rate = 1.0;
        const voices = window.speechSynthesis.getVoices() || [];
        const frVoice = voices.find(v => /^fr/i.test(v.lang) && /premium|enhanced|natural|neural|vivienne|denise|henri|google|thomas|amelie|audrey/i.test(v.name))
          || voices.find(v => /^fr/i.test(v.lang));
        if (frVoice) utt.voice = frVoice;
        utt.onend = finishUi;
        utt.onerror = finishUi;
        window.speechSynthesis.speak(utt);
      } else {
        finishUi();
      }
    } catch {
      finishUi();
    }
  }

  function parseCinephileVoiceQuery(rawText, prevCtx) {
    const q = alphanemaSortKey(rawText);
    const isFollowUpOnly = /\b(un autre|une autre|autre chose|pas celui|pas celle|deja vu|suivant|prochain|encore un|autre proposition|change|non autre)\b/.test(q) && q.length < 48;
    const isRefinement = /\b(plutot|plus court|plus long|plus recent|plus vieux|plus ancien|moins connu|plus niche|moins long|en serie|en film|a la place|sinon|un peu plus)\b/.test(q);
    const ctx = (isFollowUpOnly || isRefinement)
      ? Object.assign({}, prevCtx, { excludedIds: prevCtx.excludedIds, excludedTitles: prevCtx.excludedTitles })
      : {
          type: null, style: null, maxRuntime: null, minRuntime: null,
          classic: false, recent: false, niche: false,
          decadeStart: null, decadeEnd: null, lang: null,
          lastQuery: rawText, excludedIds: prevCtx.excludedIds, excludedTitles: prevCtx.excludedTitles
        };

    ctx.lastQuery = rawText;
    // Type média
    if (/\b(serie|series|mini-serie|mini serie|episodes?|saisons?)\b/.test(q)) ctx.type = "series";
    else if (/\b(film|films|long metrage|long-metrage|cinema)\b/.test(q)) ctx.type = "movie";
    if (!ctx.type) ctx.type = state.randomFilter === "series" ? "series" : "movie";

    // Style / Genre
    for (const [k, def] of Object.entries(RANDOM_STYLE_DEFS)) {
      if (k === "all") continue;
      if (def.kw.some(w => q.includes(w))) {
        ctx.style = k;
        break;
      }
    }

    // Durée (ex: "moins de 2h", "moins de 1h40", "moins de 90 minutes", "court")
    const mHM = q.match(/(?:moins de|max|maximum|pas plus de|sous)\s*(\d)\s*h(?:eures?)?\s*(\d{1,2})?/);
    if (mHM) {
      const h = parseInt(mHM[1], 10) || 0;
      const mn = mHM[2] ? parseInt(mHM[2], 10) : 0;
      ctx.maxRuntime = h * 60 + mn;
    } else {
      const mMin = q.match(/(?:moins de|max|maximum|sous)\s*(\d{2,3})\s*(?:min|minutes)/);
      if (mMin) ctx.maxRuntime = parseInt(mMin[1], 10);
      else if (/\b(plus court|tres court|court|rapide|pas trop long|petit film)\b/.test(q)) ctx.maxRuntime = 100;
    }
    if (/\b(plus long|longue duree|fresque|epique|epopee)\b/.test(q)) {
      ctx.minRuntime = 135;
      ctx.maxRuntime = null;
    }

    // Époque / Classique / Récent
    if (/\b(classique|classiques|ancien|anciens|vieux|vieil|retro|patrimoine|culte|cultes)\b/.test(q)) {
      ctx.classic = true; ctx.recent = false;
    }
    if (/\b(recent|recents|nouveau|nouveaux|moderne|actuel|dernier|sorti recemment)\b/.test(q)) {
      ctx.recent = true; ctx.classic = false;
    }
    const decM = q.match(/annees?\s*(50|60|70|80|90|2000|2010|2020)/);
    if (decM) {
      const d = parseInt(decM[1], 10);
      const baseY = d < 100 ? (1900 + d) : d;
      ctx.decadeStart = baseY;
      ctx.decadeEnd = baseY + 9;
      ctx.classic = baseY < 2000;
      ctx.recent = baseY >= 2010;
    }

    // Niche / Pépite / Indé
    if (/\b(niche|pepite|pepites|meconnu|meconnus|peu connu|underground|inde|independant|cache|confidentiel|bizarre|ovni|original|auteur)\b/.test(q)) {
      ctx.niche = true;
    }

    // Origine / Langue
    if (/\b(francais|francaise|france)\b/.test(q)) ctx.lang = "fr";
    else if (/\b(coreen|coreenne|coree)\b/.test(q)) ctx.lang = "ko";
    else if (/\b(japonais|japonaise|japon)\b/.test(q)) ctx.lang = "ja";
    else if (/\b(italien|italienne|italie|giallo)\b/.test(q)) ctx.lang = "it";
    else if (/\b(espagnol|espagnole|espagne)\b/.test(q)) ctx.lang = "es";
    else if (/\b(britannique|anglais|anglaise)\b/.test(q)) ctx.lang = "en";

    return ctx;
  }

  function formatDurationFr(mins) {
    const m = Math.round(Number(mins) || 0);
    if (!m || m <= 0) return "";
    if (m < 60) return `${m} min`;
    const h = Math.floor(m / 60);
    const r = m % 60;
    return r ? `${h}h ${String(r).padStart(2, "0")}` : `${h}h`;
  }

  function buildCinephilePitch(pick, ctx, customNote = "") {
    const isSer = pick.type !== "movie";
    const yr = String(pick.releaseInfo || "").match(/\d{4}/)?.[0] || "";
    const rtText = formatDurationFr(pick._runtimeMinutes || 0);
    const genresFr = translateGenres(pick.genres || []).slice(0, 2);
    const introPool = [
      `Je vous conseille chaudement « ${pick.name} »`,
      `Pour votre envie du moment, laissez-vous tenter par « ${pick.name} »`,
      `Voici une superbe trouvaille : « ${pick.name} »`,
      `Mon conseil cinéphile pour vous : « ${pick.name} »`
    ];
    let head = introPool[Math.floor(Math.random() * introPool.length)];
    const tags = [];
    if (yr) tags.push(`sorti en ${yr}`);
    if (rtText) tags.push(isSer ? `avec des épisodes d'environ ${rtText}` : `qui dure ${rtText}`);
    if (genresFr.length) tags.push(`dans le registre ${genresFr.join(" et ")}`);
    if (pick.imdbRating) tags.push(`noté ${pick.imdbRating} sur 10`);
    if (tags.length) head += `, ${tags.join(", ")}.`;
    else head += ".";

    const whyParts = [];
    if (ctx.niche && ctx.classic) whyParts.push("C'est un vrai classique de niche apprécié des passionnés.");
    else if (ctx.niche) whyParts.push("C'est une pépite confidentielle qui sort des sentiers battus.");
    else if (ctx.classic) whyParts.push("C'est un classique incontournable qui a brillamment traversé le temps.");
    if (pick._director) whyParts.push(`Réalisé par ${pick._director}.`);

    const synopsis = customNote || String(pick.description || "").replace(/\s+/g, " ").trim().slice(0, 230);
    return [head, ...whyParts, synopsis, "Souhaitez-vous le lancer, l'ajouter à votre liste, ou préférez-vous une autre proposition ?"].filter(Boolean).join(" ");
  }

  async function findCinephileRecommendation(ctx) {
    const prof = activeProfile();
    const key = (prof?.tmdbKey || "").trim();
    const kidsRand = isProfileKidsMode(prof);
    const ratingsMap = loadRatingsMap();
    const dislikedKeys = new Set(Object.values(ratingsMap).filter(r => r.rating === "disliked").map(r => r.key));
    const isExcluded = (id, type, name) => {
      const k = `${type}:${id}`;
      const nt = normRandomTitleKey(name);
      return dislikedKeys.has(k) || ctx.excludedIds.has(k) || ctx.excludedIds.has(String(id)) || (nt && ctx.excludedTitles.has(nt));
    };

    // 1) Vérifie d'abord notre coffre cinéphile vérifié quand la demande cible classique / niche / durée précise (précision chirurgicale !)
    const scoredVault = [];
    for (const v of CINEPHILE_CURATED_VAULT) {
      if (v.type !== ctx.type) continue;
      if (isExcluded(v.id, v.type, v.name)) continue;
      if (ctx.style && !v.genres.includes(ctx.style)) continue;
      if (ctx.maxRuntime && v.runtime > ctx.maxRuntime) continue;
      if (ctx.minRuntime && v.runtime < ctx.minRuntime) continue;
      if (ctx.decadeStart && (v.year < ctx.decadeStart || v.year > ctx.decadeEnd)) continue;
      if (ctx.classic && v.year > 2002) continue;
      if (ctx.recent && v.year < 2015) continue;
      if (ctx.lang && v.lang !== ctx.lang) continue;
      let sc = 10;
      if (ctx.niche && v.niche) sc += 25;
      if (ctx.classic && v.classic) sc += 20;
      if (ctx.maxRuntime && v.runtime <= ctx.maxRuntime) sc += 15;
      sc += Math.random() * 8;
      scoredVault.push([sc, v]);
    }
    if (scoredVault.length && (ctx.niche || ctx.classic || !key)) {
      scoredVault.sort((a, b) => b[0] - a[0]);
      const chosen = scoredVault[0][1];
      const raw = {
        id: chosen.id,
        type: chosen.type,
        name: chosen.name,
        poster: `https://images.metahub.space/poster/medium/${chosen.id}/img`,
        background: `https://images.metahub.space/background/medium/${chosen.id}/img`,
        releaseInfo: String(chosen.year),
        imdbRating: chosen.rating,
        genres: chosen.genres.map(g => RANDOM_STYLE_DEFS[g]?.label || g),
        description: chosen.pitch,
        _runtimeMinutes: chosen.runtime,
        _director: chosen.director
      };
      const enriched = await enrichMetaFrench(raw).catch(() => raw);
      enriched._runtimeMinutes = enriched._runtimeMinutes || chosen.runtime;
      enriched._director = chosen.director;
      if (!enriched.description) enriched.description = chosen.pitch;
      return { pick: enriched, pitch: buildCinephilePitch(enriched, ctx, chosen.pitch) };
    }

    // 2) Recherche intelligente en direct sur TMDB Discover (avec filtres exacts de genre, durée, époque, niche !)
    const candidates = [];
    const styleDef = ctx.style ? RANDOM_STYLE_DEFS[ctx.style] : null;
    if (key) {
      try {
        const ep = ctx.type === "movie" ? "movie" : "tv";
        const params = new URLSearchParams({
          api_key: key,
          language: "fr-FR",
          include_adult: "false",
          sort_by: ctx.niche ? "vote_average.desc" : "popularity.desc"
        });
        if (styleDef) {
          const gVal = ctx.type === "movie" ? styleDef.tmdbMovie : styleDef.tmdbTv;
          if (gVal) params.set("with_genres", String(gVal));
          if (styleDef.lang) params.set("with_original_language", styleDef.lang);
        }
        if (ctx.lang) params.set("with_original_language", ctx.lang);
        if (ctx.maxRuntime) params.set("with_runtime.lte", String(ctx.maxRuntime));
        if (ctx.minRuntime) params.set("with_runtime.gte", String(ctx.minRuntime));
        const dKey = ctx.type === "movie" ? "primary_release_date" : "first_air_date";
        if (ctx.decadeStart) {
          params.set(`${dKey}.gte`, `${ctx.decadeStart}-01-01`);
          params.set(`${dKey}.lte`, `${ctx.decadeEnd}-12-31`);
        } else if (ctx.classic) {
          params.set(`${dKey}.lte`, "1999-12-31");
        } else if (ctx.recent) {
          params.set(`${dKey}.gte`, "2018-01-01");
        }
        if (ctx.niche) {
          params.set("vote_average.gte", "6.8");
          params.set("vote_count.gte", "60");
          params.set("vote_count.lte", "2200");
        } else {
          params.set("vote_average.gte", "6.4");
          params.set("vote_count.gte", "120");
        }
        const page = 1 + Math.floor(Math.random() * 6);
        params.set("page", String(page));
        let res = await fetchJson(`https://api.themoviedb.org/3/discover/${ep}?${params.toString()}`, 8000);
        if (!res?.results?.length && page > 1) {
          params.set("page", "1");
          res = await fetchJson(`https://api.themoviedb.org/3/discover/${ep}?${params.toString()}`, 8000);
        }
        for (const r of (res?.results || [])) {
          const m = tmdbResultToMeta(r, ctx.type, "");
          if (m && (m.poster || m.background) && !isExcluded(m.id, m.type, m.name) && (!kidsRand || isAllowedInWebKidsMode(m))) {
            candidates.push(m);
          }
        }
      } catch {}
    }

    // 3) Secours en direct Cinemeta (sans clé TMDB) filtré par genre + époque
    if (!candidates.length) {
      const cmGenre = styleDef?.cm || DISCOVERY_GENRES[Math.floor(Math.random() * DISCOVERY_GENRES.length)];
      const skip = Math.floor(Math.random() * 10) * 20;
      const cm = await fetchJson(`https://v3-cinemeta.strem.io/catalog/${ctx.type}/top/genre=${encodeURIComponent(cmGenre)}&skip=${skip}.json`, 8000).catch(() => null);
      for (const m of (cm?.metas || [])) {
        const item = Object.assign({}, m, { type: ctx.type });
        if (!item.id || isExcluded(item.id, item.type, item.name)) continue;
        const yr = parseInt(String(item.releaseInfo || "").slice(0, 4), 10) || 0;
        if (ctx.classic && yr > 2002) continue;
        if (ctx.recent && yr && yr < 2016) continue;
        if (ctx.decadeStart && yr && (yr < ctx.decadeStart || yr > ctx.decadeEnd)) continue;
        if (kidsRand && !isAllowedInWebKidsMode(item)) continue;
        candidates.push(item);
      }
    }

    if (!candidates.length && scoredVault.length) {
      const chosen = scoredVault[0][1];
      const raw = {
        id: chosen.id, type: chosen.type, name: chosen.name,
        poster: `https://images.metahub.space/poster/medium/${chosen.id}/img`,
        background: `https://images.metahub.space/background/medium/${chosen.id}/img`,
        releaseInfo: String(chosen.year), imdbRating: chosen.rating,
        genres: chosen.genres.map(g => RANDOM_STYLE_DEFS[g]?.label || g),
        description: chosen.pitch, _runtimeMinutes: chosen.runtime, _director: chosen.director
      };
      return { pick: raw, pitch: buildCinephilePitch(raw, ctx, chosen.pitch) };
    }
    if (!candidates.length) return null;

    shuffleArrayInPlace(candidates);
    const chosenRaw = candidates[0];
    const enriched = await enrichMetaFrench(chosenRaw).catch(() => chosenRaw);
    // Récupère la durée exacte via TMDB si disponible
    if (key && String(enriched.id || "").startsWith("tmdb:")) {
      try {
        const tid = String(enriched.id).slice(5);
        const ep = enriched.type === "movie" ? "movie" : "tv";
        const det = await fetchJson(`https://api.themoviedb.org/3/${ep}/${tid}?api_key=${encodeURIComponent(key)}&language=fr-FR`, 5000);
        if (det?.runtime) enriched._runtimeMinutes = Number(det.runtime);
        else if (Array.isArray(det?.episode_run_time) && det.episode_run_time[0]) enriched._runtimeMinutes = Number(det.episode_run_time[0]);
      } catch {}
    }
    return { pick: enriched, pitch: buildCinephilePitch(enriched, ctx) };
  }

  async function renderRandomOrAiCard(pick, { fromTaste = false, aiPitch = "", styleBadge = "", stageId = "" } = {}) {
    const targetId = stageId || (aiPitch ? "cinechat-stage" : "random-stage");
    const stage = document.getElementById(targetId);
    if (!stage || !pick) return;
    await fetchWebOfficialLogo(pick).catch(() => {});
    const bg = pick.background || pick.poster || "";
    const genresFr = translateGenres(pick.genres || []).slice(0, 3);
    const rtBadge = formatDurationFr(pick._runtimeMinutes || 0);
    const typeLabel = aiPitch
      ? `🍿 CinéChat • ${pick.type === "movie" ? "Film" : "Série"}`
      : ((styleBadge ? `${styleBadge} • ` : (fromTaste ? "✨ Pour vous • " : "Découverte • ")) + (pick.type === "movie" ? "Film" : "Série"));
    const metaParts = [pick.releaseInfo, rtBadge, pick.imdbRating ? `★ ${pick.imdbRating}` : "", ...genresFr].filter(Boolean);
    const curRate = getItemRating(pick);
    const pfx = aiPitch ? "cc" : "rand";

    stage.innerHTML = `
      <article class="random-card">
        <div class="random-visual" style="background-image:url('${escapeHtml(bg)}')">
          <span class="random-type-pill">${escapeHtml(typeLabel)}</span>
        </div>
        <div class="random-body">
          ${buildOfficialTitleHtml(pick, "h3", "random-title", "official-title-logo-random")}
          ${metaParts.length ? `<div class="random-meta">${metaParts.map(x => `<span>${escapeHtml(x)}</span>`).join(" • ")}</div>` : ""}
          ${aiPitch
            ? `<div class="ai-pitch-box" role="region" aria-label="Conseil CinéChat"><span class="ai-pitch-label">🍿 Avis CinéChat (sans spoiler)</span><div>${escapeHtml(aiPitch)}</div></div>`
            : (pick.description ? `<p class="random-desc">${escapeHtml(pick.description.slice(0, 240))}${pick.description.length > 240 ? "…" : ""}</p>` : "")}
          <div class="random-actions ${aiPitch ? "has-ai-actions" : ""}">
            <button id="${pfx}-open-btn" class="btn-nf-white" type="button">▶ Regarder</button>
            <button id="${pfx}-fav-btn" class="btn-nf-dark" type="button">${isFav(pick) ? "✓ Ma liste" : "+ Ma liste"}</button>
            ${aiPitch ? `<button id="random-ai-reply-btn" class="btn-nf-dark" type="button">🎙️ Répondre</button>` : ""}
            <button id="${pfx}-like-btn" class="btn-nf-dark ${curRate === "liked" ? "btn-rate-like" : ""}" type="button" aria-label="J'aime">👍</button>
            <button id="${pfx}-dislike-btn" class="btn-nf-dark ${curRate === "disliked" ? "btn-rate-dislike" : ""}" type="button" aria-label="Je n'aime pas, autre proposition">👎</button>
          </div>
        </div>
      </article>
    `;
    bindOfficialLogoFallbacks(stage);
    document.getElementById(`${pfx}-open-btn`)?.addEventListener("click", () => { stopCinephileSpeech(); openDetail(pick, false); });
    document.getElementById(`${pfx}-fav-btn`)?.addEventListener("click", () => {
      toggleFav(pick);
      const fb = document.getElementById(`${pfx}-fav-btn`);
      if (fb) fb.textContent = isFav(pick) ? "✓ Ma liste" : "+ Ma liste";
    });
    document.getElementById("random-ai-reply-btn")?.addEventListener("click", () => {
      unlockTtsAudioContext(true);
      unlockSafariSpeech();
      startCinephileListening();
    });
    document.getElementById(`${pfx}-like-btn`)?.addEventListener("click", () => {
      const r = setItemRating(pick, "liked");
      document.getElementById(`${pfx}-like-btn`)?.classList.toggle("btn-rate-like", r === "liked");
      document.getElementById(`${pfx}-dislike-btn`)?.classList.toggle("btn-rate-dislike", r === "disliked");
    });
    document.getElementById(`${pfx}-dislike-btn`)?.addEventListener("click", () => {
      const r = setItemRating(pick, "disliked");
      if (r === "disliked") {
        if (aiPitch) { unlockTtsAudioContext(true); runCinephileQuery("Un autre", { speakPrompt: false }); }
        else rollRandom(false);
      }
    });
  }

  async function runCinephileQuery(rawText, { speakPrompt = true } = {}) {
    const query = String(rawText || "").trim();
    if (!query) return;
    unlockTtsAudioContext(false);
    stopCinephileSpeech();
    const statusEl = document.getElementById("ai-status-line");
    const bubbleEl = document.getElementById("ai-transcript-bubble");
    const resetBtn = document.getElementById("btn-ai-reset");
    const stage = document.getElementById("cinechat-stage");
    if (bubbleEl) {
      bubbleEl.textContent = `« ${query} »`;
      bubbleEl.classList.remove("hidden");
    }
    resetBtn?.classList.remove("hidden");
    if (statusEl) statusEl.textContent = "CinéChat fouille sa vidéothèque…";
    if (stage) {
      const cur = stage.querySelector(".random-card");
      if (cur) cur.style.opacity = "0.52";
      else stage.innerHTML = '<div class="status-text" style="min-height:240px;display:flex;align-items:center;justify-content:center">CinéChat cherche la pépite idéale…</div>';
    }

    cinephileContext = parseCinephileVoiceQuery(query, cinephileContext);
    const res = await findCinephileRecommendation(cinephileContext);
    if (!res || !res.pick) {
      const msg = "Je n'ai pas trouvé de nouveau titre exact pour ces critères très précis. Essayez d'élargir un peu le style ou la durée.";
      if (statusEl) statusEl.textContent = msg;
      speakCinephilePitch(msg);
      return;
    }
    cinephileContext.excludedIds.add(`${res.pick.type}:${res.pick.id}`);
    cinephileContext.excludedIds.add(String(res.pick.id));
    const nt = normRandomTitleKey(res.pick.name);
    if (nt) cinephileContext.excludedTitles.add(nt);

    if (statusEl) {
      const criteria = [
        cinephileContext.type === "series" ? "Série" : "Film",
        cinephileContext.style ? RANDOM_STYLE_DEFS[cinephileContext.style]?.label : null,
        cinephileContext.maxRuntime ? `≤ ${formatDurationFr(cinephileContext.maxRuntime)}` : null,
        cinephileContext.classic ? "Classique" : (cinephileContext.recent ? "Récent" : null),
        cinephileContext.niche ? "De niche" : null
      ].filter(Boolean).join(" • ");
      statusEl.textContent = criteria ? `Critères compris : ${criteria}` : "Voici ma recommandation CinéChat :";
    }
    await renderRandomOrAiCard(res.pick, { aiPitch: res.pitch, stageId: "cinechat-stage" });
    speakCinephilePitch(res.pitch);
  }

  function startCinephileListening() {
    unlockTtsAudioContext(true);
    unlockSafariSpeech();
    stopCinephileSpeech();
    const SpeechRec = window.SpeechRecognition || window.webkitSpeechRecognition;
    const micBtn = document.getElementById("btn-ai-mic");
    const micLbl = document.getElementById("ai-mic-label");
    const statusEl = document.getElementById("ai-status-line");
    const txtInp = document.getElementById("ai-text-input");
    if (!SpeechRec) {
      if (statusEl) statusEl.textContent = "Micro direct indisponible dans ce navigateur : utilisez la dictée clavier ou tapez votre envie ci-dessous.";
      txtInp?.focus();
      return;
    }
    if (cinephileIsListening && cinephileSpeechRec) {
      try { cinephileSpeechRec.stop(); } catch {}
      return;
    }
    try {
      const rec = new SpeechRec();
      cinephileSpeechRec = rec;
      rec.lang = "fr-FR";
      rec.interimResults = true;
      rec.continuous = false;
      rec.maxAlternatives = 1;
      let finalTranscript = "";
      let lastLiveTranscript = "";
      let submitted = false;
      const submitIfAny = () => {
        if (submitted) return;
        const spoken = (finalTranscript.trim() || lastLiveTranscript.trim());
        if (spoken) {
          submitted = true;
          runCinephileQuery(spoken);
        } else if (statusEl) {
          statusEl.textContent = "Aucune voix détectée. Réessayez avec le micro ou écrivez votre envie.";
        }
      };
      rec.onstart = () => {
        cinephileIsListening = true;
        micBtn?.classList.add("listening");
        if (micLbl) micLbl.textContent = "Écoute…";
        if (statusEl) statusEl.textContent = "Écoute en cours… Décrivez votre envie à voix haute.";
      };
      rec.onresult = (ev) => {
        let interim = "";
        let fullAll = "";
        for (let i = 0; i < ev.results.length; i++) {
          const t = ev.results[i][0]?.transcript || "";
          fullAll += t + " ";
          if (i >= ev.resultIndex) {
            if (ev.results[i].isFinal) finalTranscript += t + " ";
            else interim += t;
          }
        }
        const live = (finalTranscript + interim).trim() || fullAll.trim();
        if (live) lastLiveTranscript = live;
        const bubbleEl = document.getElementById("ai-transcript-bubble");
        if (bubbleEl && live) {
          bubbleEl.textContent = `« ${live} »`;
          bubbleEl.classList.remove("hidden");
        }
      };
      rec.onerror = (ev) => {
        cinephileIsListening = false;
        micBtn?.classList.remove("listening");
        if (micLbl) micLbl.textContent = "Parler";
        if (lastLiveTranscript.trim()) {
          submitIfAny();
          return;
        }
        if (statusEl) statusEl.textContent = ev.error === "not-allowed"
          ? "Autorisez le microphone pour parler à CinéChat (ou tapez ci-dessous)."
          : "Je n'ai pas bien entendu. Appuyez sur Parler pour réessayer.";
      };
      rec.onend = () => {
        cinephileIsListening = false;
        micBtn?.classList.remove("listening");
        if (micLbl) micLbl.textContent = "Parler";
        submitIfAny();
      };
      rec.start();
    } catch {
      txtInp?.focus();
    }
  }

  async function rollRandom(keepRollFocus = false) {
    if (cinephileAiMode) {
      if (cinephileContext.lastQuery) {
        await runCinephileQuery("Un autre", { speakPrompt: false });
        return;
      }
    }
    if (isRollingRandom) return;
    isRollingRandom = true;
    const stage = document.getElementById("random-stage");
    const rollBtn = document.getElementById("btn-roll-random");
    const rollSpan = rollBtn ? rollBtn.querySelector("span") : null;
    const prevRollLabel = rollSpan ? rollSpan.textContent : (rollBtn ? rollBtn.textContent : "");
    if (rollSpan) rollSpan.textContent = "Tirage...";
    else if (rollBtn) rollBtn.textContent = "Tirage...";
    try {
      if (!stage) return;
      const existingCard = stage.querySelector(".random-card");
      if (existingCard) {
        existingCard.style.opacity = "0.52";
        existingCard.style.pointerEvents = "none";
      } else {
        stage.innerHTML = '<div class="status-text" style="min-height:360px;display:flex;align-items:center;justify-content:center">Exploration d\'une découverte en français...</div>';
      }

      const targetType = state.randomFilter === "series" ? "series" : "movie";
      const styleKey = randomSelectedStyle || "all";
      const styleDef = RANDOM_STYLE_DEFS[styleKey] || RANDOM_STYLE_DEFS.all;
      const prof = activeProfile();
      const key = (prof?.tmdbKey || "").trim();

      const ratingsMap = loadRatingsMap();
      const dislikedKeys = Object.values(ratingsMap).filter(r => r.rating === "disliked").map(r => r.key);
      const hardExcluded = new Set([
        ...state.favs.map(f => `${f.type}:${f.id}`),
        ...state.history.map(h => h.key),
        ...state.recentRandomKeys,
        ...dislikedKeys
      ]);
      const kidsRand = isProfileKidsMode(prof);

      // VRAI ALÉATOIRE PROFOND (zéro boucle, zéro plafond aux 10 mêmes films !)
      const cmGenre = styleDef.cm || DISCOVERY_GENRES[Math.floor(Math.random() * DISCOVERY_GENRES.length)];
      const skipGenre1 = Math.floor(Math.random() * 18) * 20;
      const skipGenre2 = Math.floor(Math.random() * 12) * 20;
      const skipRated = Math.floor(Math.random() * 30) * 20;

      const discoveryCalls = [];
      if (styleKey === "kdrama") {
        const kdPool = targetType === "series" ? KDRAMA_POOL_SERIES : KDRAMA_POOL_MOVIES;
        discoveryCalls.push(Promise.resolve(kdPool.map(k => Object.assign({}, k, {
          poster: `https://images.metahub.space/poster/medium/${k.id}/img`,
          background: `https://images.metahub.space/background/medium/${k.id}/img`
        }))));
      } else {
        discoveryCalls.push(
          fetchJson(`https://v3-cinemeta.strem.io/catalog/${targetType}/top/genre=${encodeURIComponent(cmGenre)}&skip=${skipGenre1}.json`)
            .then(d => (d.metas || []).map(m => Object.assign({}, m, { type: targetType }))),
          fetchJson(`https://v3-cinemeta.strem.io/catalog/${targetType}/top/genre=${encodeURIComponent(cmGenre)}&skip=${skipGenre2}.json`)
            .then(d => (d.metas || []).map(m => Object.assign({}, m, { type: targetType })))
        );
      }
      if (styleKey === "all") {
        discoveryCalls.push(
          fetchJson(`https://v3-cinemeta.strem.io/catalog/${targetType}/imdbRating/skip=${skipRated}.json`)
            .then(d => (d.metas || []).map(m => Object.assign({}, m, { type: targetType })))
        );
      }
      if (key) {
        const ep = targetType === "movie" ? "movie" : "tv";
        const gParam = styleKey === "kdrama"
          ? ""
          : (styleKey !== "all"
            ? (targetType === "movie" ? styleDef.tmdbMovie : styleDef.tmdbTv)
            : (targetType === "movie"
                ? TMDB_MOVIE_GENRE_IDS[Math.floor(Math.random() * TMDB_MOVIE_GENRE_IDS.length)]
                : TMDB_TV_GENRE_IDS[Math.floor(Math.random() * TMDB_TV_GENRE_IDS.length)]));
        const sorts = ["vote_average.desc", "vote_count.desc", "popularity.desc", "primary_release_date.desc"];
        const sortBy = sorts[Math.floor(Math.random() * sorts.length)];
        const page = 1 + Math.floor(Math.random() * (styleKey === "kdrama" ? 18 : 35));
        const minYear = styleKey === "kdrama" ? 2000 : (1965 + Math.floor(Math.random() * 56));
        const dateParam = targetType === "movie"
          ? `primary_release_date.gte=${minYear}-01-01`
          : `first_air_date.gte=${minYear}-01-01`;
        const genreQuery = gParam ? `&with_genres=${gParam}` : "";
        const langParam = styleDef.lang ? `&with_original_language=${styleDef.lang}` : "";
        discoveryCalls.push(
          fetchJson(`https://api.themoviedb.org/3/discover/${ep}?api_key=${encodeURIComponent(key)}&language=fr-FR${genreQuery}&sort_by=${sortBy}&vote_count.gte=25&${dateParam}${langParam}&page=${page}`)
            .then(d => (d.results || []).map(r => Object.assign(tmdbResultToMeta(r, targetType, ""), styleDef.lang ? { originalLanguage: styleDef.lang } : {})))
        );
      }

      const candidates = [];
      const res = await Promise.allSettled(discoveryCalls);
      for (const r of res) {
        if (r.status === "fulfilled" && Array.isArray(r.value)) {
          for (const item of r.value) {
            if (item && item.id && (item.poster || item.background)) candidates.push(item);
          }
        }
      }

      let pool = candidates.filter(c =>
        !isRandomItemAlreadySeen(c, hardExcluded) &&
        matchesSelectedStyle(c, styleKey) &&
        (!kidsRand || isAllowedInWebKidsMode(c))
      );
      if (!pool.length) {
        pool = state.allCatalogItems.filter(c => {
          const isSeries = c.type === "series" || c.type === "anime";
          if (targetType === "movie" && isSeries) return false;
          if (targetType === "series" && !isSeries) return false;
          return !isRandomItemAlreadySeen(c, hardExcluded) && matchesSelectedStyle(c, styleKey) && (!kidsRand || isAllowedInWebKidsMode(c));
        });
      }
      if (!pool.length) {
        // Si toute la session sur ce style a été parcourue, réinitialise uniquement le cache mémoire
        sessionSeenRandomIds.clear();
        sessionSeenRandomTitles.clear();
        pool = candidates.filter(c => matchesSelectedStyle(c, styleKey) && !dislikedKeys.includes(`${c.type}:${c.id}`) && (!kidsRand || isAllowedInWebKidsMode(c)));
      }
      if (!pool.length) {
        stage.innerHTML = '<div class="status-text">Aucune découverte disponible pour ce style. Essayez un autre style.</div>';
        return;
      }

      shuffleArrayInPlace(pool);
      const rawPick = pool[0];
      const pick = await enrichMetaFrench(rawPick);
      markRandomItemSeen(rawPick, pick);
      await renderRandomOrAiCard(pick, {
        fromTaste: false,
        styleBadge: styleKey !== "all" ? styleDef.label : ""
      });
    } finally {
      isRollingRandom = false;
      if (rollBtn) {
        if (rollSpan) rollSpan.textContent = prevRollLabel || "Nouveau tirage";
        else rollBtn.textContent = prevRollLabel || "Nouveau tirage";
        if (keepRollFocus) {
          try { rollBtn.focus({ preventScroll: true }); } catch {}
        }
      }
    }
  }

  document.querySelectorAll(".random-filter-btn").forEach(btn => {
    btn.addEventListener("click", () => {
      state.randomFilter = btn.dataset.filter || "movie";
      document.querySelectorAll(".random-filter-btn").forEach(b => b.classList.toggle("active", b === btn));
      rollRandom(false);
    });
  });
  document.getElementById("random-genre-select")?.addEventListener("change", (ev) => {
    randomSelectedStyle = ev.target.value || "all";
    rollRandom(false);
  });
  document.getElementById("btn-ai-autovoice-quick")?.addEventListener("click", () => {
    const next = !(state.settings.cinechatAutoVoice !== false);
    state.settings.cinechatAutoVoice = next;
    saveState();
    syncCinechatAutoVoiceUi();
    if (!next) stopCinephileSpeech();
    else if (cinephileLastSpokenText) { unlockTtsAudioContext(true); speakCinephilePitch(cinephileLastSpokenText, { force: true }); }
  });
  document.getElementById("btn-ai-another")?.addEventListener("click", () => {
    unlockTtsAudioContext(true);
    unlockSafariSpeech();
    runCinephileQuery(cinephileContext.lastQuery ? "Un autre" : "Un très bon film culte surprenant", { speakPrompt: false });
  });
  document.querySelectorAll(".cinechat-sample-chip").forEach(chip => {
    chip.addEventListener("click", () => {
      unlockTtsAudioContext(true);
      unlockSafariSpeech();
      const q = chip.dataset.q || chip.textContent;
      if (q) runCinephileQuery(q);
    });
  });
  document.getElementById("btn-ai-mic")?.addEventListener("click", () => startCinephileListening());
  document.getElementById("btn-ai-send")?.addEventListener("click", () => {
    unlockTtsAudioContext(true);
    unlockSafariSpeech();
    const inp = document.getElementById("ai-text-input");
    const q = inp?.value?.trim();
    if (q) { inp.value = ""; runCinephileQuery(q); }
  });
  document.getElementById("ai-text-input")?.addEventListener("keydown", (ev) => {
    if (ev.key === "Enter") {
      ev.preventDefault();
      unlockTtsAudioContext(true);
      unlockSafariSpeech();
      const q = ev.target.value.trim();
      if (q) { ev.target.value = ""; runCinephileQuery(q); }
    }
  });
  document.getElementById("btn-ai-stop-voice")?.addEventListener("click", () => {
    const btn = document.getElementById("btn-ai-stop-voice");
    if (btn && btn.dataset.speaking === "1") stopCinephileSpeech();
    else if (cinephileLastSpokenText) { unlockTtsAudioContext(true); speakCinephilePitch(cinephileLastSpokenText, { force: true }); }
  });
  document.getElementById("btn-ai-reset")?.addEventListener("click", () => {
    stopCinephileSpeech();
    cinephileContext = {
      type: null, style: null,
      maxRuntime: null, minRuntime: null, classic: false, recent: false, niche: false,
      decadeStart: null, decadeEnd: null, lang: null, lastQuery: "",
      excludedIds: new Set(), excludedTitles: new Set()
    };
    document.getElementById("ai-transcript-bubble")?.classList.add("hidden");
    document.getElementById("btn-ai-reset")?.classList.add("hidden");
    const statusEl = document.getElementById("ai-status-line");
    if (statusEl) statusEl.textContent = "Nouvelle discussion prête ! Appuyez sur Parler ou tapez votre envie.";
  });
  document.getElementById("btn-roll-random")?.addEventListener("click", () => rollRandom(true));

  // ==================== MA LISTE ====================
  function isFav(item) { return state.favs.some(f => f.id === item.id && f.type === item.type); }
  function toggleFav(item) {
    const removed = isFav(item);
    if (removed) state.favs = state.favs.filter(f => !(f.id === item.id && f.type === item.type));
    else state.favs.unshift(item);
    saveState();
    renderMyList();
    trackerPushWatchlist(item, removed).catch(() => {});
  }
  let webMyListFilter = "all";
  function renderMyList() {
    const tv = isProfileTvMode();
    const listData = tv ? loadTvFavsForProfile() : state.favs;
    const grid = document.getElementById("mylist-grid");
    const empty = document.getElementById("mylist-empty");
    if (grid) {
      grid.innerHTML = "";
      listData.forEach((item, idx) => grid.appendChild(tv ? createTvChannelCard(item, item.channelNumber || (idx + 1)) : createPosterCard(item)));
    }
    if (empty) {
      empty.textContent = tv ? "Aucune chaîne favorite. Cliquez sur ☆ sur une chaîne TV pour l'ajouter ici." : "Votre liste est vide.";
      empty.classList.toggle("hidden", listData.length > 0);
    }

    const filterRow = document.getElementById("mylist-filter-row");
    let visibleTabList = listData;
    if (filterRow) {
      if (!tv && listData.length) {
        const movC = listData.filter(isWebMovieItem).length;
        const serC = listData.filter(x => !isWebMovieItem(x)).length;
        filterRow.classList.remove("hidden");
        filterRow.innerHTML = `
          <button type="button" class="pill-btn ${webMyListFilter === "all" ? "active" : ""}" data-mlf="all">Tout (${listData.length})</button>
          <button type="button" class="pill-btn ${webMyListFilter === "movie" ? "active" : ""}" data-mlf="movie">Films (${movC})</button>
          <button type="button" class="pill-btn ${webMyListFilter === "series" ? "active" : ""}" data-mlf="series">Séries (${serC})</button>
        `;
        filterRow.querySelectorAll("[data-mlf]").forEach(b => b.addEventListener("click", () => { webMyListFilter = b.dataset.mlf; renderMyList(); }));
        visibleTabList = webMyListFilter === "movie"
          ? listData.filter(isWebMovieItem)
          : (webMyListFilter === "series" ? listData.filter(x => !isWebMovieItem(x)) : listData);
      } else {
        filterRow.classList.add("hidden");
        filterRow.innerHTML = "";
      }
    }

    const tabGrid = document.getElementById("mylist-tab-grid");
    const tabEmpty = document.getElementById("mylist-tab-empty");
    const tabCount = document.getElementById("mylist-tab-count");
    if (tabGrid) {
      tabGrid.className = tv ? "tv-channel-grid" : "poster-grid";
      tabGrid.style.padding = tv ? "12px 16px" : "";
      tabGrid.innerHTML = "";
      visibleTabList.forEach((item, idx) => tabGrid.appendChild(tv ? createTvChannelCard(item, item.channelNumber || (idx + 1)) : createPosterCard(item)));
    }
    if (tabEmpty) {
      tabEmpty.textContent = tv
        ? "Aucune chaîne favorite. Cliquez sur ☆ sur une chaîne TV pour l'épingler ici."
        : (listData.length ? "Aucun titre dans cette catégorie de Ma liste." : "Votre liste est vide. Ajoutez des films ou séries avec « + Ma liste » pour les retrouver ici.");
      tabEmpty.classList.toggle("hidden", visibleTabList.length > 0);
    }
    if (tabCount) {
      const n = visibleTabList.length;
      tabCount.textContent = n > 0 ? (tv ? `${n} chaîne${n > 1 ? "s" : ""}` : `${n} titre${n > 1 ? "s" : ""}`) : "";
    }
  }

  // ==================== CALENDRIER DES SORTIES (ÉPISODES SÉRIES + FILMS CINÉMA) ====================
  let webCalendarEntries = [];
  let webCalendarFilter = "all"; // all | followed | episode | movie
  let webCalendarLoadedAt = 0;
  let webCalendarLoadedProfileId = null;
  let webCalendarLoading = false;

  function webParseIsoDateMs(iso) {
    const clean = String(iso || "").trim().slice(0, 10);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(clean)) return 0;
    const [y, m, d] = clean.split("-").map(Number);
    return new Date(y, m - 1, d).getTime();
  }

  function webTodayMidnightMs() {
    const n = new Date();
    return new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime();
  }

  function formatWebCalendarDateHeader(iso) {
    const ms = webParseIsoDateMs(iso);
    if (!ms) return iso;
    const diff = Math.round((ms - webTodayMidnightMs()) / 86400000);
    const fullRaw = new Date(ms).toLocaleDateString("fr-FR", { weekday: "long", day: "numeric", month: "long", year: "numeric" });
    const full = fullRaw.charAt(0).toUpperCase() + fullRaw.slice(1);
    if (diff === 0) return `Aujourd'hui • ${full}`;
    if (diff === 1) return `Demain • ${full}`;
    if (diff === -1) return `Hier • ${full}`;
    return full;
  }

  function formatWebCalendarCountdown(iso) {
    const ms = webParseIsoDateMs(iso);
    if (!ms) return "";
    const diff = Math.round((ms - webTodayMidnightMs()) / 86400000);
    if (diff === 0) return "Aujourd'hui";
    if (diff === 1) return "Demain";
    if (diff >= 2 && diff <= 13) return `Dans ${diff} jours`;
    if (diff >= 14 && diff <= 55) return `Dans ${Math.floor(diff / 7)} semaines`;
    if (diff > 55) return `Dans ${Math.max(2, Math.floor(diff / 30))} mois`;
    if (diff === -1) return "Hier";
    return `Il y a ${-diff} j`;
  }

  function formatWebShortFrenchDate(iso) {
    const ms = webParseIsoDateMs(iso);
    if (!Number.isFinite(ms)) return iso || "";
    try {
      return new Intl.DateTimeFormat("fr-FR", { day: "numeric", month: "short" }).format(new Date(ms));
    } catch { return iso; }
  }

  function webFormatParisDateParts(dateObj) {
    try {
      const parts = new Intl.DateTimeFormat("en-GB", {
        timeZone: "Europe/Paris",
        year: "numeric", month: "2-digit", day: "2-digit",
        hour: "2-digit", minute: "2-digit", hour12: false
      }).formatToParts(dateObj);
      const get = (t) => parts.find(p => p.type === t)?.value || "";
      const hh = get("hour") === "24" ? "00" : get("hour");
      return { dateIso: `${get("year")}-${get("month")}-${get("day")}`, airTime: `${hh}h${get("minute")}` };
    } catch {
      return null;
    }
  }

  /** Convertit un timestamp ISO-8601 (ex. TVMaze `2026-12-28T01:00:00+00:00`) en { dateIso, airTime } STRICTEMENT en heure de Paris (été/hiver auto). */
  function webParisDateTimeFromIso(raw) {
    const s = String(raw || "").trim();
    if (!s.includes("T") || s.length < 16) return null;
    const low = s.toLowerCase();
    // Ignore uniquement les placeholders date-seule minuit UTC (TMDB/Cinemeta)
    if (low.endsWith("t00:00:00z") || low.endsWith("t00:00:00.000z")) return null;
    const d = new Date(s);
    if (Number.isNaN(d.getTime())) return null;
    return webFormatParisDateParts(d);
  }

  /** Convertit une date + heure locale d'origine (ex. 2026-12-27 20:00 America/New_York) en { dateIso, airTime } exacte en France (ex. 2026-12-28, 02h00). */
  function webConvertOriginToParis(airDateIso, originTimeHm, originTzId) {
    const cleanDate = String(airDateIso || "").trim().slice(0, 10);
    const cleanTime = String(originTimeHm || "").trim().replace("h", ":").slice(0, 5);
    const dm = cleanDate.match(/^(\d{4})-(\d{2})-(\d{2})$/);
    const tm = cleanTime.match(/^(\d{2}):(\d{2})$/);
    if (!dm || !tm) return { dateIso: cleanDate, airTime: cleanTime.replace(":", "h") };
    const y = Number(dm[1]), mo = Number(dm[2]), da = Number(dm[3]), hh = Number(tm[1]), mi = Number(tm[2]);
    const tz = originTzId || "America/New_York";
    try {
      const targetWallUtc = Date.UTC(y, mo - 1, da, hh, mi, 0);
      const probe = new Date(targetWallUtc);
      const pParts = new Intl.DateTimeFormat("en-GB", {
        timeZone: tz,
        year: "numeric", month: "2-digit", day: "2-digit",
        hour: "2-digit", minute: "2-digit", hour12: false
      }).formatToParts(probe);
      const pg = (t) => Number(pParts.find(p => p.type === t)?.value || 0);
      const pHour = pg("hour") === 24 ? 0 : pg("hour");
      const probeAsWallUtc = Date.UTC(pg("year"), pg("month") - 1, pg("day"), pHour, pg("minute"), 0);
      const exactUtcMs = targetWallUtc + (targetWallUtc - probeAsWallUtc);
      return webFormatParisDateParts(new Date(exactUtcMs)) || { dateIso: cleanDate, airTime: cleanTime.replace(":", "h") };
    } catch {
      return { dateIso: cleanDate, airTime: cleanTime.replace(":", "h") };
    }
  }

  function webInferOriginSchedule(networkNames = [], originCountries = [], originalLanguage = "") {
    const joined = (networkNames || []).join(" ").toLowerCase();
    const countries = new Set((originCountries || []).map(c => String(c || "").toUpperCase()));
    const lang = String(originalLanguage || "").toLowerCase();
    if (/netflix|disney|apple|paramount|hulu|peacock/.test(joined)) return { time: "00:00", tz: "America/Los_Angeles" };
    if (/prime|amazon/.test(joined)) return { time: "00:00", tz: "UTC" };
    if (/\bfox\b|\babc\b|\bcbs\b|\bnbc\b|\bcw\b|comedy central/.test(joined)) return { time: "20:00", tz: "America/New_York" };
    if (/hbo|\bmax\b|showtime|starz|\bamc\b|\bfx\b|syfy/.test(joined)) return { time: "21:00", tz: "America/New_York" };
    if (/tf1|france |m6|arte|canal|ocs/.test(joined) || countries.has("FR") || lang === "fr") return { time: "21:10", tz: "Europe/Paris" };
    if (/bbc|itv|channel 4|sky/.test(joined) || countries.has("GB")) return { time: "21:00", tz: "Europe/London" };
    if (/crunchyroll|tokyo|mbs|fuji|nhk/.test(joined) || countries.has("JP") || lang === "ja") return { time: "23:30", tz: "Asia/Tokyo" };
    if (countries.has("KR") || lang === "ko") return { time: "22:00", tz: "Asia/Seoul" };
    if (countries.has("US")) return { time: "20:00", tz: "America/New_York" };
    return { time: "00:00", tz: "America/Los_Angeles" };
  }

  async function fetchWebTvMazeSchedule(imdbId, showName, recentCutoffMs) {
    try {
      let show = null;
      if (imdbId && String(imdbId).startsWith("tt")) {
        show = await fetchJson(`https://api.tvmaze.com/lookup/shows?imdb=${encodeURIComponent(imdbId)}`, 6000).catch(() => null);
      }
      if (!show && showName) {
        show = await fetchJson(`https://api.tvmaze.com/singlesearch/shows?q=${encodeURIComponent(showName)}`, 6000).catch(() => null);
      }
      if (!show?.id) return null;
      const netNames = [show?.network?.name, show?.webChannel?.name].filter(Boolean);
      const tzId = show?.network?.country?.timezone || show?.webChannel?.country?.timezone || "";
      const schedTime = /^\d{2}:\d{2}$/.test(String(show?.schedule?.time || "").trim()) ? String(show.schedule.time).trim() : "";
      const eps = await fetchJson(`https://api.tvmaze.com/shows/${show.id}/episodes`, 7000).catch(() => null);
      if (!Array.isArray(eps)) return null;
      const def = webInferOriginSchedule(netNames);
      const byCode = new Map();
      const allFuture = [];
      for (const ep of eps) {
        const sNum = Number(ep.season || 0);
        const eNum = Number(ep.number || 0);
        if (sNum <= 0 || eNum <= 0) continue;
        const airdate = String(ep.airdate || "").slice(0, 10);
        const airtime = String(ep.airtime || "").trim().slice(0, 5);
        const paris = webParisDateTimeFromIso(ep.airstamp)
          || (airdate.length === 10
            ? webConvertOriginToParis(airdate, /^\d{2}:\d{2}$/.test(airtime) ? airtime : (schedTime || def.time), tzId || def.tz)
            : null);
        if (!paris || webParseIsoDateMs(paris.dateIso) < recentCutoffMs) continue;
        const code = `S${String(sNum).padStart(2, "0")}E${String(eNum).padStart(2, "0")}`;
        const summary = String(ep.summary || "").replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim();
        const info = { season: sNum, episode: eNum, code, name: String(ep.name || "").trim(), parisDateIso: paris.dateIso, parisTime: paris.airTime, summary };
        byCode.set(code, info);
        allFuture.push(info);
      }
      return { showName: show.name || showName, scheduleTime: schedTime, originTimezone: tzId, networkNames: netNames, episodesByCode: byCode, allFutureEpisodes: allFuture };
    } catch {
      return null;
    }
  }

  function matchesWebCalendarTaste(genres, weights) {
    if (!weights || !Object.keys(weights).length) return false;
    let score = 0;
    for (const raw of (genres || [])) {
      const g = String(raw || "").trim().toLowerCase();
      if (g && weights[g]) score += weights[g];
    }
    return score >= 1.0;
  }

  function renderWebCalendar() {
    const filterRow = document.getElementById("calendar-filter-row");
    const statusEl = document.getElementById("calendar-status");
    const listEl = document.getElementById("calendar-list");
    if (!listEl) return;

    const all = webCalendarEntries || [];
    const folC = all.filter(x => x.isFollowed).length;
    const forYouC = all.filter(x => x.isRecommended).length;
    const epC = all.filter(x => x.kind === "episode").length;
    const movC = all.filter(x => x.kind === "movie").length;

    if (filterRow) {
      filterRow.innerHTML = `
        <button type="button" class="pill-btn ${webCalendarFilter === "all" ? "active" : ""}" data-cf="all">📅 Tout (${all.length})</button>
        <button type="button" class="pill-btn ${webCalendarFilter === "followed" ? "active" : ""}" data-cf="followed">⭐ Mes suivis (${folC})</button>
        <button type="button" class="pill-btn ${webCalendarFilter === "foryou" ? "active" : ""}" data-cf="foryou">✨ Pour vous (${forYouC})</button>
        <button type="button" class="pill-btn ${webCalendarFilter === "episode" ? "active" : ""}" data-cf="episode">📺 Séries (${epC})</button>
        <button type="button" class="pill-btn ${webCalendarFilter === "movie" ? "active" : ""}" data-cf="movie">🎬 Films cinéma (${movC})</button>
      `;
      filterRow.querySelectorAll("[data-cf]").forEach(b => b.addEventListener("click", () => {
        webCalendarFilter = b.dataset.cf;
        renderWebCalendar();
        const refocused = filterRow.querySelector(`[data-cf="${webCalendarFilter}"]`);
        if (refocused && typeof refocused.focus === "function") refocused.focus({ preventScroll: true });
      }));
    }

    const vis = webCalendarFilter === "followed"
      ? all.filter(x => x.isFollowed)
      : (webCalendarFilter === "foryou"
        ? all.filter(x => x.isRecommended)
        : (webCalendarFilter === "episode" ? all.filter(x => x.kind === "episode") : (webCalendarFilter === "movie" ? all.filter(x => x.kind === "movie") : all)));

    listEl.innerHTML = "";
    if (webCalendarLoading && !all.length) {
      if (statusEl) statusEl.textContent = "Chargement du calendrier des séries et sorties cinéma...";
      return;
    }
    if (!vis.length) {
      if (statusEl) {
        statusEl.textContent = webCalendarFilter === "followed"
          ? "Aucun prochain épisode ou sortie cinéma détecté pour vos séries/films suivis (historique & Ma liste)."
          : (webCalendarFilter === "foryou"
            ? "Aucune sortie personnalisée pour l'instant. Regardez, ajoutez à Ma liste ou aimez des titres pour affiner vos goûts."
            : "Aucune sortie trouvée pour ce filtre.");
      }
      return;
    }
    if (statusEl) statusEl.textContent = `${vis.length} sortie${vis.length > 1 ? "s" : ""} programmée${vis.length > 1 ? "s" : ""}`;

    const byDate = new Map();
    vis.forEach(e => {
      if (!byDate.has(e.dateIso)) byDate.set(e.dateIso, []);
      byDate.get(e.dateIso).push(e);
    });

    for (const [dateIso, items] of byDate.entries()) {
      const hdr = document.createElement("div");
      hdr.className = "calendar-date-row";
      const cd = formatWebCalendarCountdown(dateIso);
      hdr.innerHTML = `<span class="calendar-date-title">${escapeHtml(formatWebCalendarDateHeader(dateIso))}</span>${cd ? `<span class="calendar-countdown">${escapeHtml(cd)}</span>` : ""}`;
      listEl.appendChild(hdr);

      items.forEach(entry => {
        const card = document.createElement("button");
        card.type = "button";
        card.className = "calendar-card";
        card.setAttribute("role", "button");
        card.tabIndex = 0;
        const calAria = [entry.title, entry.epLabel || "", entry.dateLabel || "", entry.timeLabel || ""].filter(Boolean).join(", ");
        if (calAria) card.setAttribute("aria-label", calAria);
        const bCls = entry.isFollowed ? "is-followed" : (entry.kind === "movie" ? "is-movie" : "is-series");
        const bLbl = entry.isFollowed
          ? (entry.kind === "episode" ? "★ MA SÉRIE" : "★ MON FILM")
          : (entry.kind === "movie" ? "🎬 CINÉMA" : "📺 SÉRIE");
        const shortDate = formatWebShortFrenchDate(entry.dateIso);
        const timeHtml = (entry.kind === "episode" && entry.airTime) ? `<span class="calendar-time-pill">🕒 ${escapeHtml(entry.airTime)}</span>` : "";
        const cdInline = cd ? `<span class="calendar-cd-inline">• ${escapeHtml(cd)}</span>` : "";
        card.innerHTML = `
          <div class="calendar-poster">${entry.poster ? `<img src="${escapeHtml(entry.poster)}" alt="" loading="lazy" decoding="async" />` : (entry.kind === "movie" ? "🎬" : "📺")}</div>
          <div class="calendar-info">
            <div class="calendar-title-line">
              <span class="calendar-badge ${bCls}">${bLbl}</span>
              <span class="calendar-title">${escapeHtml(entry.title)}</span>
            </div>
            ${entry.subtitle ? `<div class="calendar-sub">${escapeHtml(entry.subtitle)}</div>` : ""}
            <div class="calendar-meta-line"><span>${escapeHtml(shortDate)}</span>${timeHtml}${cdInline}</div>
            ${entry.overview ? `<div class="calendar-ov">${escapeHtml(entry.overview)}</div>` : ""}
          </div>
        `;
        card.addEventListener("click", () => openDetail(entry.preview));
        bindLongPressGesture(card, () => openPosterCardMenu(entry.preview));
        listEl.appendChild(card);
      });
    }
  }

  async function loadWebCalendar(force = false) {
    const p = activeProfile();
    const pid = p?.id || "default";
    if (!force && webCalendarEntries.length && webCalendarLoadedProfileId === pid && (Date.now() - webCalendarLoadedAt) < 15 * 60 * 1000) {
      renderWebCalendar();
      return;
    }
    if (webCalendarLoading) return;
    webCalendarLoading = true;
    renderWebCalendar();

    const todayMs = webTodayMidnightMs();
    const recentCutoffMs = todayMs - 7 * 86400000;
    const maxFutureMs = todayMs + 730 * 86400000;
    const todayIso = (webFormatParisDateParts(new Date())?.dateIso) || new Date().toISOString().slice(0, 10);
    const key = (p?.tmdbKey || "").trim();
    const kidsMode = isProfileKidsMode(p);
    const tasteWeights = computeGenreWeights();

    const histItems = (state.history || []).map(h => h.item || h).filter(Boolean);
    const combinedMap = new Map();
    [...(state.favs || []), ...histItems].forEach(it => {
      if (!it?.id) return;
      const k = `${it.type}:${it.id}`;
      if (!combinedMap.has(k)) combinedMap.set(k, it);
    });
    const combined = Array.from(combinedMap.values());
    const followedSeries = combined.filter(x => !isWebMovieItem(x));
    const followedIds = new Set(combined.map(x => String(x.id).split(":")[0].toLowerCase()));
    const followedNames = new Set(combined.map(x => String(x.name || "").trim().toLowerCase()));

    const entries = [];
    const seen = new Set();
    const addEntry = (e) => {
      const ms = webParseIsoDateMs(e.dateIso);
      if (ms < recentCutoffMs || ms > maxFutureMs) return;
      if (kidsMode && !isAllowedInWebKidsMode(e.preview)) return;
      const normTitle = String(e.title || "").trim().toLowerCase();
      const k = (e.kind === "episode" && e.episodeCode)
        ? `episode:${normTitle}:${e.episodeCode}`
        : `${e.kind}:${normTitle}:${e.dateIso}`;
      if (!seen.has(k)) { seen.add(k); entries.push(e); }
    };

    try {
      const jobs = [];

      // 1) TOUS les épisodes planifiés jusqu'à la fin de saison & saisons suivantes pour chaque série suivie (fuseau exact Europe/Paris !)
      followedSeries.slice(0, 24).forEach(ser => {
        jobs.push((async () => {
          const baseId = String(ser.id).split(":")[0];
          const tvmPromise = fetchWebTvMazeSchedule(baseId.startsWith("tt") ? baseId : "", ser.name, recentCutoffMs);
          let displayTitle = ser.name;
          let displayPoster = ser.poster || "";
          let showPreview = ser;
          let addedFromTmdbOrMeta = 0;
          const tvm = await tvmPromise;

          if (key) {
            try {
              let tid = baseId.toLowerCase().startsWith("tmdb:") ? Number(baseId.slice(5)) : null;
              if (!tid && baseId.startsWith("tt")) {
                const f = await fetchJson(`https://api.themoviedb.org/3/find/${encodeURIComponent(baseId)}?api_key=${encodeURIComponent(key)}&external_source=imdb_id&language=fr-FR`, 7000);
                tid = f?.tv_results?.[0]?.id || null;
              }
              if (tid) {
                const tv = await fetchJson(`https://api.themoviedb.org/3/tv/${tid}?api_key=${encodeURIComponent(key)}&language=fr-FR`, 7000);
                if (tv) {
                  displayTitle = tv.name || ser.name;
                  displayPoster = tv.poster_path ? `https://image.tmdb.org/t/p/w500${tv.poster_path}` : (ser.poster || "");
                  const netNames = (tv.networks || []).map(n => n?.name).filter(Boolean);
                  const def = webInferOriginSchedule([...netNames, ...(tvm?.networkNames || [])], tv.origin_country || [], tv.original_language || "");
                  const useTime = tvm?.scheduleTime || def.time;
                  const useTz = tvm?.originTimezone || def.tz;
                  const genres = (tv.genres || []).map(g => g?.name).filter(Boolean);
                  showPreview = Object.assign({}, ser, { name: displayTitle, poster: displayPoster || ser.poster, genres: genres.length ? genres : ser.genres });

                  const seasonSet = new Set();
                  const nxtS = Number(tv?.next_episode_to_air?.season_number || 0);
                  const lastS = Number(tv?.last_episode_to_air?.season_number || 0);
                  const maxS = Number(tv?.number_of_seasons || 0);
                  if (nxtS > 0) seasonSet.add(nxtS);
                  if (lastS > 0) seasonSet.add(lastS);
                  if (maxS > 0) seasonSet.add(maxS);
                  (tv.seasons || []).forEach(so => {
                    const sn = Number(so?.season_number || 0);
                    const sAir = String(so?.air_date || "").slice(0, 10);
                    if (sn > 0 && (sn >= Math.max(nxtS, lastS, 1) || webParseIsoDateMs(sAir) >= recentCutoffMs)) {
                      seasonSet.add(sn);
                    }
                  });
                  const targets = Array.from(seasonSet).sort((a, b) => a - b).slice(-3);
                  const seasonRes = await Promise.allSettled(targets.map(sn => fetchJson(`https://api.themoviedb.org/3/tv/${tid}/season/${sn}?api_key=${encodeURIComponent(key)}&language=fr-FR`, 7000)));
                  for (const sr of seasonRes) {
                    if (sr.status !== "fulfilled" || !Array.isArray(sr.value?.episodes)) continue;
                    for (const ep of sr.value.episodes) {
                      const air = String(ep?.air_date || "").slice(0, 10);
                      const sNum = Number(ep?.season_number || 0);
                      const eNum = Number(ep?.episode_number || 0);
                      if (air.length < 10 || sNum <= 0 || eNum <= 0) continue;
                      const code = `S${String(sNum).padStart(2, "0")}E${String(eNum).padStart(2, "0")}`;
                      const tvmEp = tvm?.episodesByCode?.get(code);
                      const paris = tvmEp
                        ? { dateIso: tvmEp.parisDateIso, airTime: tvmEp.parisTime }
                        : webConvertOriginToParis(air, useTime, useTz);
                      if (webParseIsoDateMs(paris.dateIso) < recentCutoffMs) continue;
                      let epT = String(ep.name || tvmEp?.name || "").trim();
                      if (epT && needsWebFrenchTranslation(epT)) epT = await translateWebToFrench(epT);
                      let ov = String(ep.overview || tvmEp?.summary || tv.overview || "").trim();
                      if (ov && needsWebFrenchTranslation(ov)) ov = await translateWebToFrench(ov);
                      addEntry({
                        id: `fep_${baseId}_${code}`,
                        kind: "episode",
                        dateIso: paris.dateIso,
                        airTime: paris.airTime,
                        title: displayTitle,
                        subtitle: epT ? `${code} • ${epT}` : code,
                        episodeCode: code,
                        overview: ov,
                        poster: displayPoster,
                        isFollowed: true,
                        isRecommended: true,
                        preview: showPreview
                      });
                      addedFromTmdbOrMeta++;
                    }
                  }
                }
              }
            } catch {}
          }
          if (addedFromTmdbOrMeta === 0 && (baseId.startsWith("tt") || baseId.startsWith("tmdb:"))) {
            try {
              const d = await fetchJson(`${PUBLIC_TMDB_FR_BASE}/meta/series/${encodeURIComponent(baseId)}.json`, 8000);
              const meta = d?.meta;
              const vids = meta?.videos || [];
              if (meta) {
                displayTitle = meta.name || ser.name;
                displayPoster = meta.poster || ser.poster || "";
                showPreview = Object.assign({}, ser, { name: displayTitle, poster: displayPoster || ser.poster, genres: meta.genres || ser.genres });
                const def = webInferOriginSchedule(tvm?.networkNames?.length ? tvm.networkNames : [meta.country || ""]);
                const useTime = tvm?.scheduleTime || def.time;
                const useTz = tvm?.originTimezone || def.tz;
                for (const v of vids) {
                  const relRaw = String(v.released || "");
                  const rel = relRaw.slice(0, 10);
                  const sNum = Number(v.season || 1);
                  const eNum = Number(v.episode || 1);
                  if (rel.length < 10 || sNum <= 0 || eNum <= 0) continue;
                  const code = `S${String(sNum).padStart(2, "0")}E${String(eNum).padStart(2, "0")}`;
                  const tvmEp = tvm?.episodesByCode?.get(code);
                  const paris = tvmEp
                    ? { dateIso: tvmEp.parisDateIso, airTime: tvmEp.parisTime }
                    : (webParisDateTimeFromIso(relRaw) || webConvertOriginToParis(rel, useTime, useTz));
                  if (webParseIsoDateMs(paris.dateIso) < recentCutoffMs) continue;
                  let epT = String(v.title || v.name || tvmEp?.name || "").trim();
                  if (epT && needsWebFrenchTranslation(epT)) epT = await translateWebToFrench(epT);
                  let ov = String(v.overview || tvmEp?.summary || "").trim();
                  if (ov && needsWebFrenchTranslation(ov)) ov = await translateWebToFrench(ov);
                  addEntry({
                    id: `efep_${baseId}_${code}`,
                    kind: "episode",
                    dateIso: paris.dateIso,
                    airTime: paris.airTime,
                    title: displayTitle,
                    subtitle: epT ? `${code} • ${epT}` : code,
                    episodeCode: code,
                    overview: ov,
                    poster: displayPoster,
                    isFollowed: true,
                    isRecommended: true,
                    preview: showPreview
                  });
                  addedFromTmdbOrMeta++;
                }
              }
            } catch {}
          }
          // Complément TVMaze complet : ajoute TOUS les épisodes planifiés restants (jusqu'à la fin de la saison & saisons suivantes !)
          if (tvm?.allFutureEpisodes?.length) {
            for (const ep of tvm.allFutureEpisodes) {
              let epT = String(ep.name || "").trim();
              if (epT && needsWebFrenchTranslation(epT)) epT = await translateWebToFrench(epT);
              let ov = String(ep.summary || "").trim();
              if (ov && needsWebFrenchTranslation(ov)) ov = await translateWebToFrench(ov);
              addEntry({
                id: `tvm_${baseId}_${ep.code}`,
                kind: "episode",
                dateIso: ep.parisDateIso,
                airTime: ep.parisTime,
                title: displayTitle,
                subtitle: epT ? `${ep.code} • ${epT}` : ep.code,
                episodeCode: ep.code,
                overview: ov,
                poster: displayPoster,
                isFollowed: true,
                isRecommended: true,
                preview: showPreview
              });
            }
          }
        })());
      });

      // 2) Films annoncés / sorties cinéma en France
      jobs.push((async () => {
        if (key) {
          const urls = [
            `https://api.themoviedb.org/3/movie/upcoming?api_key=${encodeURIComponent(key)}&language=fr-FR&region=FR&page=1`,
            `https://api.themoviedb.org/3/movie/upcoming?api_key=${encodeURIComponent(key)}&language=fr-FR&region=FR&page=2`,
            `https://api.themoviedb.org/3/discover/movie?api_key=${encodeURIComponent(key)}&language=fr-FR&region=FR&primary_release_date.gte=${todayIso}&sort_by=popularity.desc&page=1`
          ];
          const res = await Promise.allSettled(urls.map(u => fetchJson(u, 8000)));
          for (const r of res) {
            if (r.status !== "fulfilled") continue;
            for (const o of (r.value?.results || [])) {
              const rel = String(o.release_date || "").slice(0, 10);
              if (!o.id || webParseIsoDateMs(rel) < recentCutoffMs) continue;
              const title = String(o.title || o.original_title || "").trim();
              if (!title) continue;
              const poster = o.poster_path ? `https://image.tmdb.org/t/p/w500${o.poster_path}` : "";
              const bg = o.backdrop_path ? `https://image.tmdb.org/t/p/w1280${o.backdrop_path}` : "";
              const idStr = `tmdb:${o.id}`;
              const isFol = followedIds.has(idStr.toLowerCase()) || followedNames.has(title.toLowerCase());
              const genres = (o.genre_ids || []).map(webTmdbGenreNameFr).filter(Boolean);
              const isRec = isFol || matchesWebCalendarTaste(genres, tasteWeights);
              addEntry({
                id: `mov_${o.id}`,
                kind: "movie",
                dateIso: rel,
                airTime: null,
                title,
                subtitle: "Sortie cinéma en France",
                episodeCode: null,
                overview: String(o.overview || "").trim(),
                poster,
                isFollowed: isFol,
                isRecommended: isRec,
                preview: { id: idStr, tmdbId: o.id, type: "movie", name: title, poster, background: bg, description: o.overview || "", releaseInfo: rel.slice(0, 4), genres }
              });
            }
          }
        }
        if (entries.filter(x => x.kind === "movie").length < 8) {
          const yNow = new Date().getFullYear();
          const catRes = await Promise.allSettled([
            fetchJson(`${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.latest.json`, 8000),
            fetchJson(`${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.year/genre=${yNow}.json`, 8000),
            fetchJson(`${PUBLIC_TMDB_FR_BASE}/catalog/movie/tmdb.year/genre=${yNow + 1}.json`, 8000)
          ]);
          const cands = [];
          const seenC = new Set();
          for (const r of catRes) {
            if (r.status !== "fulfilled") continue;
            for (const m of (r.value?.metas || [])) {
              if (!m?.id || m.id === "tmdb:no-content" || seenC.has(m.id)) continue;
              seenC.add(m.id);
              cands.push(m);
            }
          }
          await Promise.allSettled(cands.slice(0, 20).map(async cand => {
            const d = await fetchJson(`${PUBLIC_TMDB_FR_BASE}/meta/movie/${encodeURIComponent(cand.id)}.json`, 8000);
            const meta = d?.meta;
            const rel = String(meta?.released || "").slice(0, 10);
            if (!meta?.name || webParseIsoDateMs(rel) < recentCutoffMs) return;
            const poster = meta.poster || cand.poster || "";
            const finalId = (meta.imdb_id && meta.imdb_id.startsWith("tt")) ? meta.imdb_id : cand.id;
            const isFol = followedIds.has(String(finalId).toLowerCase()) || followedIds.has(String(cand.id).toLowerCase()) || followedNames.has(String(meta.name).trim().toLowerCase());
            const genres = meta.genres || [];
            const isRec = isFol || matchesWebCalendarTaste(genres, tasteWeights);
            addEntry({
              id: `emov_${cand.id}`,
              kind: "movie",
              dateIso: rel,
              airTime: null,
              title: meta.name,
              subtitle: "Sortie cinéma",
              episodeCode: null,
              overview: String(meta.description || "").trim(),
              poster,
              isFollowed: isFol,
              isRecommended: isRec,
              preview: { id: finalId, type: "movie", name: meta.name, poster, background: meta.background || "", description: meta.description || "", releaseInfo: rel.slice(0, 4), genres }
            });
          }));
        }
      })());

      // 3) Nouveautés séries avec épisodes à venir
      jobs.push((async () => {
        try {
          const d = await fetchJson(`${PUBLIC_TMDB_FR_BASE}/catalog/series/tmdb.latest.json`, 8000);
          const list = (d?.metas || []).filter(m => m?.id && m.id !== "tmdb:no-content").slice(0, 10);
          await Promise.allSettled(list.map(async cand => {
            const md = await fetchJson(`${PUBLIC_TMDB_FR_BASE}/meta/series/${encodeURIComponent(cand.id)}.json`, 8000);
            const meta = md?.meta;
            if (!meta?.name || !Array.isArray(meta.videos)) return;
            const poster = meta.poster || cand.poster || "";
            const finalId = (meta.imdb_id && meta.imdb_id.startsWith("tt")) ? meta.imdb_id : cand.id;
            const isFol = followedIds.has(String(finalId).toLowerCase()) || followedIds.has(String(cand.id).toLowerCase()) || followedNames.has(String(meta.name).trim().toLowerCase());
            const genres = meta.genres || [];
            const isRec = isFol || matchesWebCalendarTaste(genres, tasteWeights);
            const tvmTrend = await fetchWebTvMazeSchedule(meta.imdb_id || "", meta.name, todayMs);
            const def = webInferOriginSchedule(tvmTrend?.networkNames?.length ? tvmTrend.networkNames : [meta.country || ""]);
            const useTime = tvmTrend?.scheduleTime || def.time;
            const useTz = tvmTrend?.originTimezone || def.tz;
            let added = 0;
            for (const v of meta.videos) {
              const relRaw = String(v.released || "");
              const rel = relRaw.slice(0, 10);
              const sNum = Number(v.season || 1);
              const eNum = Number(v.episode || 1);
              if (rel.length < 10 || sNum <= 0 || eNum <= 0) continue;
              const code = `S${String(sNum).padStart(2, "0")}E${String(eNum).padStart(2, "0")}`;
              const tvmEp = tvmTrend?.episodesByCode?.get(code);
              const paris = tvmEp
                ? { dateIso: tvmEp.parisDateIso, airTime: tvmEp.parisTime }
                : (webParisDateTimeFromIso(relRaw) || webConvertOriginToParis(rel, useTime, useTz));
              if (webParseIsoDateMs(paris.dateIso) < todayMs) continue;
              let epT = String(v.title || v.name || "").trim();
              if (epT && needsWebFrenchTranslation(epT)) epT = await translateWebToFrench(epT);
              addEntry({
                id: `tep_${cand.id}_${code}`,
                kind: "episode",
                dateIso: paris.dateIso,
                airTime: paris.airTime,
                title: meta.name,
                subtitle: epT ? `${code} • ${epT}` : code,
                episodeCode: code,
                overview: String(v.overview || "").trim(),
                poster,
                isFollowed: isFol,
                isRecommended: isRec,
                preview: { id: finalId, type: "series", name: meta.name, poster, background: meta.background || "", description: meta.description || "", genres }
              });
              added++;
              if (!isFol && added >= 4) break;
            }
          }));
        } catch {}
      })());

      await Promise.allSettled(jobs);

      entries.sort((a, b) => {
        const da = webParseIsoDateMs(a.dateIso);
        const db = webParseIsoDateMs(b.dateIso);
        const pastA = da < todayMs;
        const pastB = db < todayMs;
        if (pastA !== pastB) return pastA ? 1 : -1;
        if (da !== db) return da - db;
        const ta = String(a.airTime || "99:99").replace("h", ":");
        const tb = String(b.airTime || "99:99").replace("h", ":");
        if (ta !== tb) return ta.localeCompare(tb);
        if (a.isFollowed !== b.isFollowed) return a.isFollowed ? -1 : 1;
        return String(a.title || "").localeCompare(String(b.title || ""), "fr");
      });

      webCalendarEntries = entries;
      webCalendarLoadedAt = Date.now();
      webCalendarLoadedProfileId = pid;
    } finally {
      webCalendarLoading = false;
      renderWebCalendar();
    }
  }

  document.getElementById("btn-calendar-refresh")?.addEventListener("click", () => loadWebCalendar(true));

  // ==================== DÉTAIL, AUTO-PLAY & CHOIX DE FLUX ====================
  const detailOverlay = document.getElementById("detail-overlay");
  const detailContent = document.getElementById("detail-content");

  // Mémorisation de la ligne et de l'affiche exacte (TV, PC, mobile, tablette) avant d'ouvrir une fiche ou un film
  let lastReturnOrigin = null;
  let webLastWatchedPreview = null;
  let webPendingReturnToCw = false;

  function focusWatchedItemInContinueWatching(preview) {
    const cwRow = document.getElementById("continue-watching-row");
    if (!cwRow) return false;
    const cards = [...cwRow.querySelectorAll(".poster-card")];
    if (!cards.length) return false;
    const norm = (s) => String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().trim();
    const targetName = norm(preview?.name);
    const targetCard = cards.find((c) => {
      const lbl = norm(c.getAttribute("aria-label") || c.querySelector(".poster-title")?.textContent || "");
      return targetName && lbl && (lbl === targetName || lbl.includes(targetName));
    }) || cards[0];
    if (!targetCard) return false;
    const scroller = cwRow.querySelector(".row-scroll");
    if (scroller) scroller.scrollLeft = Math.max(0, targetCard.offsetLeft - 16);
    try { targetCard.scrollIntoView({ behavior: "instant", block: "center", inline: "nearest" }); }
    catch { targetCard.scrollIntoView({ block: "center", inline: "nearest" }); }
    if (typeof targetCard.focus === "function") {
      try { targetCard.focus({ preventScroll: true }); } catch {}
    }
    return true;
  }

  function closeDetailOverlay() {
    detailOverlay.classList.add("hidden");
    if (playerOverlay?.classList.contains("hidden")) {
      if (webPendingReturnToCw && webLastWatchedPreview) {
        const target = webLastWatchedPreview;
        webPendingReturnToCw = false;
        if (document.getElementById("view-home")?.classList.contains("hidden")) {
          switchTab("home");
        }
        requestAnimationFrame(() => {
          if (!focusWatchedItemInContinueWatching(target)) {
            restoreHomeReturnOrigin();
          }
        });
      } else {
        restoreHomeReturnOrigin();
      }
    }
  }
  function captureHomeReturnOrigin(candidateEl) {
    const anyOverlayOpen =
      (detailOverlay && !detailOverlay.classList.contains("hidden")) ||
      (playerOverlay && !playerOverlay.classList.contains("hidden")) ||
      (collectionOverlay && !collectionOverlay.classList.contains("hidden")) ||
      (personOverlay && !personOverlay.classList.contains("hidden"));
    if (anyOverlayOpen) return;
    const mainEl = document.getElementById("main-content");
    let el = candidateEl || document.activeElement;
    if (el && mainEl && !mainEl.contains(el)) el = null;
    if (el && el.closest) {
      el = el.closest(".poster-card, .tv-channel-card, .calendar-card, .see-all-card, button, a") || el;
    }
    const rowScroller = el?.closest?.(".row-scroll, .row-scroller, .cards-row, .row-track") || null;
    lastReturnOrigin = {
      el: el || null,
      rowScroller,
      rowScrollLeft: rowScroller ? rowScroller.scrollLeft : 0,
      scrollY: window.scrollY || document.documentElement.scrollTop || 0
    };
  }
  function restoreHomeReturnOrigin() {
    const orig = lastReturnOrigin;
    if (!orig) return;
    requestAnimationFrame(() => {
      if (orig.rowScroller && document.contains(orig.rowScroller)) {
        orig.rowScroller.scrollLeft = orig.rowScrollLeft;
      }
      if (orig.el && document.contains(orig.el)) {
        const rect = orig.el.getBoundingClientRect();
        const vh = window.innerHeight || document.documentElement.clientHeight || 800;
        const outsideView = rect.top < 72 || rect.bottom > (vh - 24);
        if (outsideView) {
          try { orig.el.scrollIntoView({ behavior: "instant", block: "center", inline: "nearest" }); }
          catch { orig.el.scrollIntoView({ block: "center", inline: "nearest" }); }
        } else {
          window.scrollTo(0, orig.scrollY);
        }
        if (typeof orig.el.focus === "function") {
          try { orig.el.focus({ preventScroll: true }); } catch {}
        }
      } else {
        window.scrollTo(0, orig.scrollY);
      }
    });
  }
  document.addEventListener("pointerdown", (ev) => {
    const card = ev.target?.closest?.(".poster-card, .tv-channel-card, .calendar-card, .see-all-card");
    if (card) captureHomeReturnOrigin(card);
  }, true);

  // (closeDetailOverlay défini ci-dessus avec retour exact vers « Reprendre la lecture »)
  function closePersonOverlay() {
    personOverlay?.classList.add("hidden");
    if (detailOverlay?.classList.contains("hidden") && playerOverlay?.classList.contains("hidden")) {
      restoreHomeReturnOrigin();
    }
  }
  document.getElementById("btn-close-detail").addEventListener("click", closeDetailOverlay);
  // Clic / toucher sur les extrémités gauche, droite ou l'arrière-plan sombre d'une fiche -> sortie immédiate (accessibilité déficience visuelle)
  detailOverlay?.addEventListener("click", (e) => { if (e.target === detailOverlay) closeDetailOverlay(); });
  personOverlay?.addEventListener("click", (e) => { if (e.target === personOverlay) closePersonOverlay(); });
  document.querySelectorAll(".overlay-edge-exit").forEach((edgeBtn) => {
    edgeBtn.addEventListener("click", (e) => {
      e.stopPropagation();
      const target = edgeBtn.dataset.closeOverlay;
      if (target === "detail") closeDetailOverlay();
      else if (target === "person") closePersonOverlay();
      else if (target === "collection") closeWebCollectionModal();
    });
  });

  let lastGatewayWarmUpAt = 0;
  function warmUpWebNeuralGateway() {
    const now = Date.now();
    if (now - lastGatewayWarmUpAt < 180000) return;
    const gw = getActiveGateway();
    if (!gw) return;
    lastGatewayWarmUpAt = now;
    fetch(`${gw}/health`, { cache: "no-store" }).catch(() => {});
  }

  async function openDetail(preview, forceAutoPlay = false, resumeEpisodeId = null) {
    captureHomeReturnOrigin();
    warmUpWebNeuralGateway();
    const p = activeProfile();
    if (!p) return;
    const base = baseUrl(p.manifestUrl);
    detailOverlay.classList.remove("hidden");
    detailContent.innerHTML = '<div class="status-text" style="padding:32px">Chargement de la fiche en français...</div>';

    const cleanPreviewName = sanitizeCleanMetaTitle(preview.name, "");
    let meta = Object.assign({}, preview, {
      name: cleanPreviewName,
      description: sanitizeCleanMetaDescription(preview.description)
    });
    let gotValidPrimaryMeta = false;
    try {
      const m = await fetchJson(`${base}/meta/${preview.type}/${encodeURIComponent(preview.id)}.json`);
      if (m && m.meta && !isPoisonedAddonMeta(m.meta)) {
        meta = Object.assign({}, m.meta, {
          name: sanitizeCleanMetaTitle(m.meta.name, cleanPreviewName),
          description: sanitizeCleanMetaDescription(m.meta.description) || meta.description
        });
        gotValidPrimaryMeta = true;
      }
    } catch {}
    // Si AIOStreams renvoie une fiche d'erreur (ex. "[❌] AIOStreams - Noplay - Error" / "ratelimit überschritten"),
    // basculer immédiatement sur Cinemeta pour récupérer titre, synopsis et liste complète d'épisodes !
    if (!gotValidPrimaryMeta && String(preview.id || "").startsWith("tt")) {
      try {
        const cm = await fetchJson(`https://v3-cinemeta.strem.io/meta/${preview.type}/${encodeURIComponent(preview.id)}.json`, 7000);
        if (cm && cm.meta && !isPoisonedAddonMeta(cm.meta)) {
          meta = Object.assign({}, meta, cm.meta, {
            name: sanitizeCleanMetaTitle(cm.meta.name, cleanPreviewName),
            description: sanitizeCleanMetaDescription(cm.meta.description) || meta.description
          });
        }
      } catch {}
    }
    meta = await enrichMetaFrench(meta);

    // Si fiche issue de TMDB (Hero / Au hasard) sans liste d'épisodes AIOStreams, résoudre via son IMDb tt...
    if (meta.streamLookupId && meta.streamLookupId !== meta.id && (!meta.videos || !meta.videos.length)) {
      try {
        const m2 = await fetchJson(`${base}/meta/${preview.type}/${encodeURIComponent(meta.streamLookupId)}.json`);
        if (m2 && m2.meta && !isPoisonedAddonMeta(m2.meta)) {
          meta = await enrichMetaFrench(m2.meta);
        } else if (String(meta.streamLookupId).startsWith("tt")) {
          const cm2 = await fetchJson(`https://v3-cinemeta.strem.io/meta/${preview.type}/${encodeURIComponent(meta.streamLookupId)}.json`, 7000);
          if (cm2 && cm2.meta && !isPoisonedAddonMeta(cm2.meta)) {
            meta = await enrichMetaFrench(Object.assign({}, meta, cm2.meta, {
              name: sanitizeCleanMetaTitle(meta.name, cm2.meta.name)
            }));
          }
        }
      } catch {}
    }
    // Dernier verrou absolu : ne JAMAIS laisser passer un titre/synopsis d'erreur addon dans la fiche ou « Parce que vous avez regardé » !
    meta.name = sanitizeCleanMetaTitle(meta.name, cleanPreviewName) || preview.id;
    meta.description = sanitizeCleanMetaDescription(meta.description);

    state.currentDetail = meta;
    state.currentPreview = preview;

    const videos = [...(meta.videos || [])].sort((a, b) => {
      const s1 = a.season ?? 1;
      const s2 = b.season ?? 1;
      const k1 = s1 === 0 ? 9998 : s1;
      const k2 = s2 === 0 ? 9998 : s2;
      if (k1 !== k2) return k1 - k2;
      return (a.episode || 0) - (b.episode || 0);
    });
    state.currentEpisodes = videos;

    const rawSeasons = [...new Set(videos.map(v => v.season ?? 1))].sort((a, b) => a - b);
    const seasons = [...rawSeasons.filter(s => s > 0), ...rawSeasons.filter(s => s === 0)];
    let selectedSeason = seasons.length ? seasons[0] : 1;

    const parseSeasonEp = (rawId) => {
      if (!rawId || !String(rawId).includes(":")) return null;
      const parts = String(rawId).split(":");
      if (parts.length < 3) return null;
      const s = Number(parts[parts.length - 2]);
      const e = Number(parts[parts.length - 1]);
      return (Number.isFinite(s) && Number.isFinite(e)) ? { s, e } : null;
    };
    // Si on rouvre une série sans resumeEpisodeId explicite, reprendre automatiquement le dernier épisode vu dans l'historique !
    const effectiveResumeEpId = resumeEpisodeId || (videos.length ? (getLatestHistoryEntryForItem(preview)?.episodeId || null) : null);
    const resumeSE = parseSeasonEp(effectiveResumeEpId);

    let selectedEp = null;
    if (videos.length) {
      if (effectiveResumeEpId) {
        selectedEp = videos.find(v => v.id === effectiveResumeEpId)
          || (resumeSE ? videos.find(v => (v.season ?? 1) === resumeSE.s && (v.episode ?? 0) === resumeSE.e) : null);
        if (selectedEp) selectedSeason = selectedEp.season ?? selectedSeason;
      }
      if (!selectedEp) {
        selectedEp = videos.find(v => (v.season ?? 1) === selectedSeason) || videos[0];
      }
    }

    let targetId = selectedEp
      ? selectedEp.id
      : (resumeSE && meta.streamLookupId ? `${meta.streamLookupId}:${resumeSE.s}:${resumeSE.e}` : (effectiveResumeEpId || meta.streamLookupId || meta.id));
    state.currentEpisodeId = selectedEp ? selectedEp.id : (effectiveResumeEpId || null);
    state.currentEpisodeTitle = selectedEp
      ? formatEpLabel(selectedEp)
      : (resumeSE ? `S${String(resumeSE.s).padStart(2, "0")}E${String(resumeSE.e).padStart(2, "0")}` : null);

    async function renderDetailBody() {
      const favLabel = isFav(preview) ? "✓ Ma liste" : "+ Ma liste";
      const genresFr = translateGenres(meta.genres);
      if (!meta.logo && preview.logo) meta.logo = preview.logo;
      const isMovieDetail = meta.type === "movie";
      const movieDurFr = isMovieDetail ? formatMovieRuntimeFr(meta.runtime) : "";
      const seriesSummary = !isMovieDetail ? computeSeriesMetaSummaryWeb(meta, videos) : null;

      detailContent.innerHTML = `
        <div class="detail-backdrop" style="background-image:url('${meta.background || meta.poster || ""}')"></div>
        <div class="detail-body">
          <div id="detail-title-container">${buildOfficialTitleHtml(meta, "h2", "detail-title", "official-title-logo-detail")}</div>
          <div class="detail-meta">
            ${meta.imdbRating ? `<span class="detail-rating-pill">★ ${escapeHtml(meta.imdbRating)}</span>` : ""}
            ${meta.releaseInfo ? `<span>${escapeHtml(formatFrenchDateWeb(meta.releaseInfo))}</span>` : ""}
            ${movieDurFr ? `<span class="detail-info-chip">⏱ ${escapeHtml(movieDurFr)}</span>` : ""}
            ${seriesSummary?.countsText ? `<span class="detail-info-chip">${escapeHtml(seriesSummary.countsText)}</span>` : ""}
            ${seriesSummary?.statusObj ? `<span class="detail-status-pill ${seriesSummary.statusObj.cls}">${escapeHtml(seriesSummary.statusObj.label)}</span>` : ""}
            ${genresFr.length ? `<span>${escapeHtml(genresFr.slice(0, 3).join(" • "))}</span>` : ""}
          </div>
          <button id="btn-quick-play" class="detail-play-full hidden" type="button">▶ Lecture</button>
          <div id="detail-lang-error" class="hidden" style="background:rgba(127,29,29,0.52);border:1px solid rgba(248,113,113,0.45);border-radius:12px;padding:12px 14px;color:#fecaca;font-size:0.9rem;font-weight:600;line-height:1.45;"></div>
          <div class="detail-action-bar">
            <button id="btn-detail-trailer" class="detail-action-item" type="button" aria-label="Voir la bande-annonce en VF ou VO"><span>🎬</span><span id="detail-trailer-label">Bande-annonce</span></button>
            <button id="btn-detail-fav" class="detail-action-item" type="button">${isFav(preview) ? ICON_CHECK_SVG : ICON_PLUS_SVG}<span>${favLabel}</span></button>
            <button id="btn-detail-like" class="detail-action-item ${getItemRating(preview) === "liked" ? "btn-rate-like" : ""}" type="button" aria-label="J'aime ce titre"><span>👍</span><span>J'aime</span></button>
            <button id="btn-detail-dislike" class="detail-action-item ${getItemRating(preview) === "disliked" ? "btn-rate-dislike" : ""}" type="button" aria-label="Je n'aime pas ce titre"><span>👎</span><span>Pas aimé</span></button>
            <button id="btn-detail-toggle-sources" class="detail-action-item" type="button">${ICON_SOURCES_SVG}<span id="detail-sources-count">Sources</span></button>
            <button id="btn-detail-toggle-subs" class="detail-action-item" type="button">${ICON_SUBS_SVG}<span id="detail-subs-count">Sous-titres</span></button>
            <button id="btn-detail-more-watched" class="detail-action-item" type="button" aria-label="Options Déjà vu"><span style="font-size:1.25rem;line-height:1;font-weight:900;">⋯</span><span>Déjà vu</span></button>
          </div>
          ${meta.description ? `
            <div class="detail-desc-wrap">
              <p id="detail-desc-text" class="detail-desc clamped">${escapeHtml(meta.description)}</p>
              <button id="btn-more-desc" class="btn-more-desc" type="button">Voir plus</button>
            </div>` : ""}
          <div id="detail-cast-section" class="hidden" style="margin:6px 0 10px">
            <h3 class="section-heading" style="margin:0 0 8px;font-size:1rem">Distribution &amp; Équipe</h3>
            <div id="detail-cast-row" class="cast-row" style="padding:4px 0"></div>
          </div>
          <div id="sub-section" class="hidden"></div>
          <div id="sources-section" class="hidden">
            <div id="streams-list"><div class="status-text">Recherche des flux...</div></div>
          </div>
          ${seasons.length ? `<div class="pill-row" id="season-pills"></div><div id="episode-list" class="nf-ep-carousel"></div>` : ""}
          <div id="detail-similar-section" class="hidden" style="margin:20px 0 8px">
            <h3 id="detail-similar-title" class="row-title" style="padding:0 0 10px"></h3>
            <div id="detail-similar-row" class="row-scroll" style="padding:4px 0"></div>
          </div>
        </div>
      `;
      bindOfficialLogoFallbacks(detailContent);
      if (!meta.logo) {
        fetchWebOfficialLogo(meta).then((resolvedLogo) => {
          if (!resolvedLogo || state.currentDetail !== meta) return;
          const slot = document.getElementById("detail-title-container");
          if (slot) {
            slot.innerHTML = buildOfficialTitleHtml(meta, "h2", "detail-title", "official-title-logo-detail");
            bindOfficialLogoFallbacks(slot);
          }
        }).catch(() => {});
      }

      // Charge la distribution (acteurs, doubleurs, réalisateurs) en arrière-plan
      fetchWebCredits(meta, preview).then((castList) => {
        if (!castList.length || state.currentDetail !== meta) return;
        const sec = document.getElementById("detail-cast-section");
        const row = document.getElementById("detail-cast-row");
        if (sec && row) {
          row.innerHTML = "";
          castList.forEach(m => row.appendChild(createCastChipEl(m)));
          sec.classList.remove("hidden");
          enhanceHorizontalScroller(row, "Distribution", { compact: true });
        }
      }).catch(() => {});

      // Charge la section « Parce que vous avez regardé [Nom] » en dessous du casting et des épisodes
      const cleanSimilarLabel = sanitizeCleanMetaTitle(meta.name, preview.name) || "ce titre";
      const simSeed = Object.assign({}, preview, {
        id: meta.streamLookupId || meta.id || preview.id,
        name: cleanSimilarLabel,
        genres: meta.genres || preview.genres
      });
      fetchWebRecommendations(simSeed).then((recs) => {
        if (!recs.length || state.currentDetail !== meta) return;
        const kidsOnly = isProfileKidsMode();
        const filtered = recs.filter(m => !isPoisonedAddonTitle(m.name) && (!kidsOnly || isAllowedInWebKidsMode(m))).slice(0, 18);
        if (!filtered.length) return;
        const sec = document.getElementById("detail-similar-section");
        const titleEl = document.getElementById("detail-similar-title");
        const row = document.getElementById("detail-similar-row");
        if (sec && titleEl && row) {
          titleEl.textContent = `✨ Parce que vous avez regardé « ${cleanSimilarLabel} »`;
          row.innerHTML = "";
          filtered.forEach(m => row.appendChild(createPosterCard(m)));
          sec.classList.remove("hidden");
          enhanceHorizontalScroller(row, cleanSimilarLabel);
        }
      }).catch(() => {});

      document.getElementById("btn-detail-trailer")?.addEventListener("click", () => {
        unlockTtsAudioContext(true);
        unlockSafariSpeech();
        playWebTrailerForMeta(meta, preview);
      });
      // Préchargement silencieux de la bande-annonce (VF priorité -> VO secours)
      discoverWebTrailerForMeta(meta, preview).then((tb) => {
        if (!tb || !tb.ok || state.currentDetail !== meta) return;
        const lbl = document.getElementById("detail-trailer-label");
        if (lbl) lbl.textContent = tb.vf ? "Bande-annonce VF" : "Bande-annonce VO";
      }).catch(() => {});

      document.getElementById("btn-detail-fav").addEventListener("click", () => {
        toggleFav(preview);
        const on = isFav(preview);
        document.getElementById("btn-detail-fav").innerHTML = `${on ? ICON_CHECK_SVG : ICON_PLUS_SVG}<span>${on ? "✓ Ma liste" : "+ Ma liste"}</span>`;
      });
      document.getElementById("btn-detail-like").addEventListener("click", () => {
        const r = setItemRating(Object.assign({}, preview, { genres: meta.genres || preview.genres }), "liked");
        document.getElementById("btn-detail-like").classList.toggle("btn-rate-like", r === "liked");
        document.getElementById("btn-detail-dislike").classList.toggle("btn-rate-dislike", r === "disliked");
      });
      document.getElementById("btn-detail-dislike").addEventListener("click", () => {
        const r = setItemRating(Object.assign({}, preview, { genres: meta.genres || preview.genres }), "disliked");
        document.getElementById("btn-detail-like").classList.toggle("btn-rate-like", r === "liked");
        document.getElementById("btn-detail-dislike").classList.toggle("btn-rate-dislike", r === "disliked");
      });
      function openDetailSourcesPanel(forceOpen = false) {
        const sec = document.getElementById("sources-section");
        if (!sec) return;
        const shouldOpen = forceOpen ? true : sec.classList.contains("hidden");
        sec.classList.toggle("hidden", !shouldOpen);
        if (shouldOpen) {
          sec.scrollIntoView({ behavior: "smooth", block: "nearest" });
          setTimeout(() => {
            const firstStreamBtn = sec.querySelector(".stream-card, button");
            if (firstStreamBtn) firstStreamBtn.focus({ preventScroll: false });
          }, 80);
        }
      }
      document.getElementById("btn-detail-toggle-sources").addEventListener("click", () => {
        openDetailSourcesPanel(false);
      });
      // Appui long (télécommande OK / tactile) ou clic droit sur Lecture/Reprendre -> accès direct à la liste des flux sans changer le clic normal !
      const quickPlayEl = document.getElementById("btn-quick-play");
      if (quickPlayEl) {
        let qpLongTimer = null;
        let qpLongFired = false;
        const triggerQuickPlaySourcesMenu = (ev) => {
          ev?.preventDefault?.();
          ev?.stopPropagation?.();
          const cid = webCanonId();
          const ws = getWebWatchedSet();
          const isMovie = meta.type === "movie";
          const canonItem = Object.assign({}, preview, { id: cid });
          const allMediaKeys = [...new Set([...webWatchedKeysForMedia(preview), ...webWatchedKeysForMedia(canonItem), `${cid}:0:0`])];
          const seen = allMediaKeys.some(k => ws.has(k));
          const srcLabel = document.getElementById("detail-sources-count")?.textContent || "Sources";
          const actions = [
            { label: `🎬 Choisir un flux (${srcLabel})`, primary: true, onClick: () => openDetailSourcesPanel(true) }
          ];
          if (isMovie) {
            actions.push({
              label: seen ? "Retirer ce film de « Déjà vu »" : "✓ Marquer ce film comme déjà vu",
              primary: false,
              onClick: () => {
                if (seen) {
                  allMediaKeys.forEach(k => ws.delete(k));
                  nuvioPushProgressBatch([{ item: canonItem, episodeId: null, position: 0, duration: 6600, updatedAt: Date.now() }]).catch(() => {});
                } else {
                  allMediaKeys.forEach(k => ws.add(k));
                  state.history = state.history.filter(h => canonicalBaseMediaId(h.item?.id) !== canonicalBaseMediaId(cid));
                  saveState();
                  upsertContinueWatchingRow();
                  nuvioPushProgressBatch([{ item: canonItem, episodeId: null, position: 6500, duration: 6600, updatedAt: Date.now() }]).catch(() => {});
                }
                saveWebWatchedSet(ws);
                refreshAllPosterBadges();
              }
            });
          } else {
            actions.push({
              label: "✓ Marquer toute la série comme vue",
              primary: false,
              onClick: () => {
                allMediaKeys.forEach(k => ws.add(k));
                const baseTs = Date.now() - (videos.length + 4) * 1000;
                const batch = videos.map((v, idx) => {
                  const vs = v.season ?? 1, ve = v.episode ?? 1;
                  ws.add(`${cid}:${vs}:${ve}`);
                  return { item: canonItem, episodeId: `${cid}:${vs}:${ve}`, position: 1790, duration: 1800, updatedAt: baseTs + idx * 1000 };
                });
                batch.push({ item: canonItem, episodeId: null, position: 6500, duration: 6600, updatedAt: Date.now() });
                state.history = state.history.filter(h => canonicalBaseMediaId(h.item?.id) !== canonicalBaseMediaId(cid));
                saveState();
                upsertContinueWatchingRow();
                saveWebWatchedSet(ws);
                refreshAllPosterBadges();
                nuvioPushProgressBatch(batch).catch(() => {});
                renderEpisodes();
              }
            });
          }
          openWebWatchedMenu(meta.name || preview.name, actions);
        };
        quickPlayEl.addEventListener("contextmenu", triggerQuickPlaySourcesMenu);
        quickPlayEl.addEventListener("pointerdown", () => {
          qpLongFired = false;
          clearTimeout(qpLongTimer);
          qpLongTimer = setTimeout(() => { qpLongFired = true; triggerQuickPlaySourcesMenu(); }, 550);
        });
        quickPlayEl.addEventListener("pointerup", () => clearTimeout(qpLongTimer));
        quickPlayEl.addEventListener("pointerleave", () => clearTimeout(qpLongTimer));
        quickPlayEl.addEventListener("pointercancel", () => clearTimeout(qpLongTimer));
        quickPlayEl.addEventListener("keydown", (ev) => {
          if ((ev.key === "Enter" || ev.key === " ") && ev.repeat && !qpLongFired) {
            qpLongFired = true;
            triggerQuickPlaySourcesMenu(ev);
          }
        });
        quickPlayEl.addEventListener("keyup", () => { setTimeout(() => { qpLongFired = false; }, 60); });
        quickPlayEl.addEventListener("click", (ev) => {
          if (qpLongFired) { ev.preventDefault(); ev.stopImmediatePropagation(); qpLongFired = false; }
        }, true);
      }
      document.getElementById("btn-detail-toggle-subs").addEventListener("click", () => {
        document.getElementById("sub-section").classList.toggle("hidden");
      });
      document.getElementById("btn-detail-more-watched").addEventListener("click", () => {
        const cid = webCanonId();
        const ws = getWebWatchedSet();
        const isMovie = meta.type === "movie";
        const canonItem = Object.assign({}, preview, { id: cid });
        const allMediaKeys = [...new Set([...webWatchedKeysForMedia(preview), ...webWatchedKeysForMedia(canonItem), `${cid}:0:0`])];
        const seen = allMediaKeys.some(k => ws.has(k));
        const actions = [];
        if (isMovie) {
          actions.push({
            label: seen ? "Retirer ce film de « Déjà vu »" : "✓ Marquer ce film comme déjà vu",
            primary: !seen,
            onClick: () => {
              if (seen) {
                allMediaKeys.forEach(k => ws.delete(k));
                nuvioPushProgressBatch([{ item: canonItem, episodeId: null, position: 0, duration: 6600, updatedAt: Date.now() }]).catch(() => {});
              } else {
                allMediaKeys.forEach(k => ws.add(k));
                state.history = state.history.filter(h => canonicalBaseMediaId(h.item?.id) !== canonicalBaseMediaId(cid));
                saveState();
                upsertContinueWatchingRow();
                nuvioPushProgressBatch([{ item: canonItem, episodeId: null, position: 6500, duration: 6600, updatedAt: Date.now() }]).catch(() => {});
              }
              saveWebWatchedSet(ws);
              refreshAllPosterBadges();
            }
          });
        } else {
          if (selectedSeason != null) {
            const sEps = videos.filter(v => (v.season ?? 1) === selectedSeason);
            const allSeasonSeen = sEps.length > 0 && sEps.every(v => ws.has(`${cid}:${selectedSeason}:${v.episode ?? 1}`));
            actions.push({
              label: allSeasonSeen ? `Retirer la saison ${selectedSeason} de « Déjà vu »` : `✓ Marquer toute la saison ${selectedSeason} comme vue`,
              primary: !allSeasonSeen,
              onClick: () => {
                const baseTs = Date.now() - (sEps.length + 2) * 1000;
                const batch = [];
                sEps.forEach((v, idx) => {
                  const epN = v.episode ?? 1;
                  const k = `${cid}:${selectedSeason}:${epN}`;
                  if (allSeasonSeen) ws.delete(k); else ws.add(k);
                  batch.push({ item: canonItem, episodeId: `${cid}:${selectedSeason}:${epN}`, position: allSeasonSeen ? 0 : 1790, duration: 1800, updatedAt: baseTs + idx * 1000 });
                });
                const isLastSeason = !videos.some(v => (v.season ?? 0) > selectedSeason);
                if (!allSeasonSeen && isLastSeason) {
                  allMediaKeys.forEach(k => ws.add(k));
                }
                saveWebWatchedSet(ws);
                refreshAllPosterBadges();
                nuvioPushProgressBatch(batch).catch(() => {});
                if (!allSeasonSeen && sEps.length) {
                  state.currentEpisodeId = sEps[sEps.length - 1].id;
                  queueNextEpisodeWebIfAvailable();
                }
                renderEpisodes();
              }
            });
          }
          actions.push({
            label: "✓ Marquer toute la série comme vue",
            primary: false,
            onClick: () => {
              allMediaKeys.forEach(k => ws.add(k));
              const baseTs = Date.now() - (videos.length + 4) * 1000;
              const batch = videos.map((v, idx) => {
                const vs = v.season ?? 1, ve = v.episode ?? 1;
                ws.add(`${cid}:${vs}:${ve}`);
                return { item: canonItem, episodeId: `${cid}:${vs}:${ve}`, position: 1790, duration: 1800, updatedAt: baseTs + idx * 1000 };
              });
              batch.push({ item: canonItem, episodeId: null, position: 6500, duration: 6600, updatedAt: Date.now() });
              state.history = state.history.filter(h => canonicalBaseMediaId(h.item?.id) !== canonicalBaseMediaId(cid));
              saveState();
              upsertContinueWatchingRow();
              saveWebWatchedSet(ws);
              refreshAllPosterBadges();
              nuvioPushProgressBatch(batch).catch(() => {});
              renderEpisodes();
            }
          });
        }
        openWebWatchedMenu(meta.name, actions);
      });
      const moreBtn = document.getElementById("btn-more-desc");
      if (moreBtn) {
        moreBtn.addEventListener("click", () => {
          const pEl = document.getElementById("detail-desc-text");
          const clamped = pEl.classList.toggle("clamped");
          moreBtn.textContent = clamped ? "Voir plus" : "Voir moins";
        });
      }

      if (seasons.length) {
        const pills = document.getElementById("season-pills");
        seasons.forEach(s => {
          const b = document.createElement("button");
          b.type = "button";
          b.dataset.season = String(s);
          b.className = "pill-btn" + (s === selectedSeason ? " active" : "");
          b.textContent = s === 0 ? "Spéciaux" : `Saison ${s}`;
          b.addEventListener("click", () => {
            selectedSeason = s;
            syncSeasonPillsUi(s);
            scrollEpisodesToSeason(s, true);
            ensureSeasonFrenchLoadedAndNext(s);
          });
          bindLongPressGesture(b, () => {
            const cid = webCanonId();
            const ws = getWebWatchedSet();
            const canonItem = Object.assign({}, preview, { id: cid });
            const sEps = videos.filter(v => (v.season ?? 1) === s);
            const allSeasonSeen = sEps.length > 0 && sEps.every(v => ws.has(`${cid}:${s}:${v.episode ?? 1}`));
            const sActions = [
              {
                label: allSeasonSeen ? `Retirer la saison ${s} de « Déjà vu »` : `✓ Marquer toute la saison ${s} comme vue`,
                primary: !allSeasonSeen,
                onClick: () => {
                  const baseTs = Date.now() - (sEps.length + 2) * 1000;
                  const batch = sEps.map((v, idx) => {
                    const ve = v.episode ?? 1;
                    if (allSeasonSeen) ws.delete(`${cid}:${s}:${ve}`); else ws.add(`${cid}:${s}:${ve}`);
                    return { item: canonItem, episodeId: `${cid}:${s}:${ve}`, position: allSeasonSeen ? 0 : 1790, duration: 1800, updatedAt: baseTs + idx * 1000 };
                  });
                  saveWebWatchedSet(ws);
                  nuvioPushProgressBatch(batch).catch(() => {});
                  if (!allSeasonSeen && sEps.length) { state.currentEpisodeId = sEps[sEps.length - 1].id; queueNextEpisodeWebIfAvailable(); }
                  refreshEpisodeCardsWatchedUi();
                }
              }
            ];
            if (s > 1) {
              sActions.push({
                label: "Marquer cette saison et les précédentes comme vues",
                onClick: () => {
                  const toMark = videos.filter(v => { const vs = v.season ?? 1; return !(vs === 0 && s > 0) && vs <= s; });
                  const baseTs = Date.now() - (toMark.length + 2) * 1000;
                  const batch = toMark.map((v, idx) => {
                    const vs = v.season ?? 1, ve = v.episode ?? 1;
                    ws.add(`${cid}:${vs}:${ve}`);
                    return { item: canonItem, episodeId: `${cid}:${vs}:${ve}`, position: 1790, duration: 1800, updatedAt: baseTs + idx * 1000 };
                  });
                  saveWebWatchedSet(ws);
                  nuvioPushProgressBatch(batch).catch(() => {});
                  if (toMark.length) { state.currentEpisodeId = toMark[toMark.length - 1].id; queueNextEpisodeWebIfAvailable(); }
                  refreshEpisodeCardsWatchedUi();
                }
              });
            }
            openWebWatchedMenu(s === 0 ? "Spéciaux" : `Saison ${s}`, sActions);
          });
          pills.appendChild(b);
        });
        await renderEpisodes();
      }

      // Ne jamais lancer automatiquement une série à l'ouverture de sa fiche (l'utilisateur choisit son épisode)
      await loadStreamsAndSubs(targetId, forceAutoPlay && preview.type === "movie");
    }

    // Gestionnaire unifié « Déjà vu » (appui long 500 ms ou clic droit sur épisode / saison / film / série)
    const getWebWatchedSet = () => {
      try { return new Set(JSON.parse(localStorage.getItem(`pf_watched_${state.activeId || "default"}`) || "[]")); } catch { return new Set(); }
    };
    const saveWebWatchedSet = (set) => {
      try { localStorage.setItem(`pf_watched_${state.activeId || "default"}`, JSON.stringify([...set])); } catch {}
    };
    const webCanonId = () => {
      const raw = meta.streamLookupId || meta.imdb_id || preview.id || "";
      return String(raw).startsWith("tt") ? raw : String(preview.id || "");
    };
    const isWebEpWatched = (s, e) => getWebWatchedSet().has(`${webCanonId()}:${s}:${e}`);
    const openWebWatchedMenu = (title, actions) => {
      document.getElementById("pf-watched-modal")?.remove();
      const ov = document.createElement("div");
      ov.id = "pf-watched-modal";
      ov.style.cssText = "position:fixed;inset:0;z-index:9998;background:rgba(0,0,0,.78);display:flex;align-items:center;justify-content:center;padding:20px;";
      const box = document.createElement("div");
      box.style.cssText = "background:#14141d;border:1px solid rgba(255,255,255,.16);border-radius:16px;padding:20px;max-width:420px;width:100%;display:flex;flex-direction:column;gap:10px;color:#fff;";
      box.innerHTML = `<h3 style="margin:0 0 6px;font-size:17px;">${escapeHtml(title)}</h3>`;
      actions.forEach(act => {
        const btn = document.createElement("button");
        btn.type = "button";
        btn.className = act.primary ? "btn-primary" : "btn-secondary";
        btn.style.cssText = "width:100%;text-align:left;padding:12px 14px;border-radius:10px;font-weight:700;";
        btn.textContent = act.label;
        btn.addEventListener("click", () => { act.onClick(); ov.remove(); });
        box.appendChild(btn);
      });
      const closeBtn = document.createElement("button");
      closeBtn.type = "button";
      closeBtn.className = "btn-secondary";
      closeBtn.style.cssText = "margin-top:4px;";
      closeBtn.textContent = "Fermer";
      closeBtn.addEventListener("click", () => ov.remove());
      box.appendChild(closeBtn);
      ov.appendChild(box);
      ov.addEventListener("click", (ev) => { if (ev.target === ov) ov.remove(); });
      document.body.appendChild(ov);
    };
    const bindContextOnly = (el, handler) => {
      // Sur PC : clic droit conservé ; sur tactile (iPhone/iPad/Android) : bouton ⋯ dédié sans surbrillance de texte !
      el.addEventListener("contextmenu", (ev) => { ev.preventDefault(); handler(); });
    };

    const loadedFrenchSeasonsWeb = new Set();
    const frMapsBySeasonWeb = new Map();
    const cardElsByEpId = new Map();
    const firstCardBySeason = new Map();
    let epCarouselRendered = false;
    let suppressEpScrollSyncUntil = 0;

    function syncSeasonPillsUi(s) {
      const pills = document.getElementById("season-pills");
      if (!pills) return;
      pills.querySelectorAll(".pill-btn").forEach((btn) => {
        const active = Number(btn.dataset.season) === Number(s);
        btn.classList.toggle("active", active);
        if (active) {
          try { btn.scrollIntoView({ behavior: "smooth", block: "nearest", inline: "center" }); } catch {}
        }
      });
    }

    function cardScrollLeftInCarousel(el, card) {
      if (!el || !card) return 0;
      return Math.max(0, Math.round(card.getBoundingClientRect().left - el.getBoundingClientRect().left + el.scrollLeft));
    }

    function scrollEpisodesToSeason(s, smooth = true) {
      const el = document.getElementById("episode-list");
      const firstCard = firstCardBySeason.get(s);
      if (!el || !firstCard) return;
      const targetLeft = Math.max(0, cardScrollLeftInCarousel(el, firstCard) - 4);
      const bigJump = Math.abs(targetLeft - el.scrollLeft) > 1800;
      suppressEpScrollSyncUntil = Date.now() + (bigJump ? 180 : 480);
      el.scrollTo({ left: targetLeft, behavior: (smooth && !bigJump) ? "smooth" : "auto" });
    }

    function refreshEpisodeCardsWatchedUi() {
      const ws = getWebWatchedSet();
      const cid = webCanonId();
      cardElsByEpId.forEach((card, epId) => {
        const sNum = Number(card.dataset.season || 1);
        const epNum = Number(card.dataset.ep || 0);
        const watched = ws.has(`${cid}:${sNum}:${epNum}`);
        card.classList.toggle("active-ep", state.currentEpisodeId === epId);
        const thumbEl = card.querySelector(".nf-ep-thumb");
        if (!thumbEl) return;
        let badge = thumbEl.querySelector(".nf-ep-watched-badge");
        if (watched && !badge) {
          badge = document.createElement("span");
          badge.className = "nf-ep-watched-badge";
          badge.textContent = "✓ Vu";
          thumbEl.appendChild(badge);
        } else if (!watched && badge) {
          badge.remove();
        }
      });
    }

    async function loadFrenchForSingleSeason(sNum) {
      if (loadedFrenchSeasonsWeb.has(sNum)) return;
      loadedFrenchSeasonsWeb.add(sNum);
      const frMap = await fetchTmdbSeasonFrench(meta.tmdbId, sNum, meta.streamLookupId || meta.imdb_id || preview.id);
      const seasonList = videos.filter(v => (v.season ?? 1) === sNum);
      const titleJobs = [];
      const ovJobs = [];
      seasonList.forEach(ep => {
        const epNum = ep.episode || 0;
        const cur = frMap[epNum] || {};
        const rawT = String(cur.name || ep.title || ep.name || "").trim();
        const rawO = String(cur.overview || ep.overview || "").trim();
        if (rawT && needsWebFrenchTranslation(rawT)) titleJobs.push([epNum, rawT]);
        if (rawO && needsWebFrenchTranslation(rawO)) ovJobs.push([epNum, rawO]);
      });
      for (let i = 0; i < titleJobs.length; i += 10) {
        const chunk = titleJobs.slice(i, i + 10);
        const joined = chunk.map(x => x[1].replace(/\n+/g, " ")).join("\n");
        const trJoined = await translateWebToFrench(joined);
        const parts = trJoined.split("\n").map(s => s.trim());
        if (parts.length === chunk.length) {
          chunk.forEach(([epNum, orig], j) => {
            frMap[epNum] = Object.assign({}, frMap[epNum] || {}, { name: parts[j] || orig });
          });
        } else {
          await Promise.allSettled(chunk.map(async ([epNum, orig]) => {
            const trT = await translateWebToFrench(orig);
            frMap[epNum] = Object.assign({}, frMap[epNum] || {}, { name: trT });
          }));
        }
      }
      await Promise.allSettled(ovJobs.slice(0, 24).map(async ([epNum, rawO]) => {
        const trO = await translateWebToFrench(rawO);
        frMap[epNum] = Object.assign({}, frMap[epNum] || {}, { overview: trO });
      }));
      frMapsBySeasonWeb.set(sNum, frMap);
      if (state.currentDetail !== meta) return;
      // Injecte les titres/résumés/miniatures FR dans state.currentEpisodes ET met à jour les cartes en place (zéro saut de scroll !)
      seasonList.forEach(ep => {
        const fr = frMap[ep.episode] || {};
        if (fr.name) { ep.title = fr.name; ep.name = fr.name; }
        if (fr.overview) ep.overview = fr.overview;
        if (fr.still && !ep.thumbnail) ep.thumbnail = fr.still;
        const card = cardElsByEpId.get(ep.id);
        if (!card) return;
        const epNum = ep.episode || 0;
        const titleEl = card.querySelector(".nf-ep-title");
        if (titleEl && fr.name) titleEl.textContent = `${epNum}. ${fr.name}`;
        const rtEl = card.querySelector(".nf-ep-runtime");
        const parts = [formatFrenchDateWeb(fr.airDate || ep.released), fr.runtime].filter(Boolean);
        if (rtEl && parts.length) rtEl.textContent = parts.join(" • ");
        const ovEl = card.querySelector(".nf-ep-overview");
        const frOverview = fr.overview || ep.overview || "";
        if (ovEl && frOverview) ovEl.textContent = `${frOverview.slice(0, 145)}${frOverview.length > 145 ? "…" : ""}`;
        const thumbEl = card.querySelector(".nf-ep-thumb");
        if (thumbEl && fr.still) thumbEl.style.backgroundImage = `url('${fr.still}')`;
      });
    }

    function ensureSeasonFrenchLoadedAndNext(sNum) {
      loadFrenchForSingleSeason(sNum).catch(() => {});
      const sIdx = seasons.indexOf(sNum);
      if (sIdx >= 0 && sIdx + 1 < seasons.length) {
        loadFrenchForSingleSeason(seasons[sIdx + 1]).catch(() => {});
      }
    }

    async function renderEpisodes() {
      const el = document.getElementById("episode-list");
      if (!el) return;
      if (epCarouselRendered) {
        refreshEpisodeCardsWatchedUi();
        return;
      }
      epCarouselRendered = true;
      el.innerHTML = "";
      cardElsByEpId.clear();
      firstCardBySeason.clear();

      // Carrousel horizontal linéaire unique de la 1re à la dernière saison (S1 → S2 → ... → SN → Spéciaux)
      videos.forEach((ep) => {
        const epNum = ep.episode || 0;
        const sNum = ep.season ?? 1;
        const fr = (frMapsBySeasonWeb.get(sNum) || {})[epNum] || {};
        const frTitle = fr.name || ep.title || ep.name || `Épisode ${epNum}`;
        const frOverview = fr.overview || ep.overview || "";
        const thumb = fr.still || ep.thumbnail || meta.background || meta.poster || "";
        const watched = isWebEpWatched(sNum, epNum);
        const isSeasonStart = !firstCardBySeason.has(sNum) && seasons.length > 1;
        const badgeText = isSeasonStart
          ? (sNum === 0 ? "▶ SPÉCIAUX" : `▶ SAISON ${sNum}`)
          : `S${String(sNum).padStart(2, "0")}E${String(epNum).padStart(2, "0")}`;

        const card = document.createElement("div");
        card.setAttribute("role", "button");
        card.tabIndex = 0;
        card.dataset.season = String(sNum);
        card.dataset.ep = String(epNum);
        card.dataset.epId = ep.id;
        card.className = "nf-ep-card" + (state.currentEpisodeId === ep.id ? " active-ep" : "");
        const rtParts = [formatFrenchDateWeb(fr.airDate || ep.released), fr.runtime].filter(Boolean);
        card.innerHTML = `
          <div class="nf-ep-top">
            <div class="nf-ep-thumb" style="background-image:url('${escapeHtml(thumb)}')">
              <span class="nf-ep-season-badge ${isSeasonStart ? "is-season-start" : ""}">${escapeHtml(badgeText)}</span>
              <span class="nf-ep-play-dot" aria-hidden="true">▶</span>
              ${watched ? `<span class="nf-ep-watched-badge">✓ Vu</span>` : ""}
            </div>
            <div class="nf-ep-header-row">
              <div class="nf-ep-meta">
                <span class="nf-ep-title">${epNum}. ${escapeHtml(frTitle)}</span>
                <span class="nf-ep-runtime">${escapeHtml(rtParts.join(" • "))}</span>
              </div>
              <button type="button" class="nf-ep-more-btn" aria-label="Options Déjà vu pour l'épisode ${epNum}" title="Marquer comme déjà vu">⋯</button>
            </div>
          </div>
          <p class="nf-ep-overview">${escapeHtml(frOverview ? `${frOverview.slice(0, 145)}${frOverview.length > 145 ? "…" : ""}` : "")}</p>
        `;

        const openEpWatched = () => {
          const cid = webCanonId();
          const canonItem = Object.assign({}, preview, { id: cid });
          const curWatched = isWebEpWatched(sNum, epNum);
          const curTitle = ep.title || ep.name || frTitle;
          openWebWatchedMenu(`S${String(sNum).padStart(2, "0")}E${String(epNum).padStart(2, "0")} • ${curTitle}`, [
            {
              label: curWatched ? "Retirer de « Déjà vu »" : "✓ Marquer comme déjà vu",
              primary: !curWatched,
              onClick: () => {
                const ws = getWebWatchedSet();
                if (curWatched) ws.delete(`${cid}:${sNum}:${epNum}`);
                else ws.add(`${cid}:${sNum}:${epNum}`);
                saveWebWatchedSet(ws);
                nuvioPushProgressBatch([{ item: canonItem, episodeId: `${cid}:${sNum}:${epNum}`, position: curWatched ? 0 : 1790, duration: 1800, updatedAt: Date.now() - 1000 }]).catch(() => {});
                if (!curWatched) {
                  state.currentEpisodeId = ep.id;
                  queueNextEpisodeWebIfAvailable();
                }
                refreshEpisodeCardsWatchedUi();
              }
            },
            {
              label: "Marquer tous les épisodes précédents comme vus",
              onClick: () => {
                const ws = getWebWatchedSet();
                const toMark = videos.filter(v => {
                  const vs = v.season ?? 1, ve = v.episode ?? 0;
                  return !(vs === 0 && sNum > 0) && (vs < sNum || (vs === sNum && ve <= epNum));
                });
                const baseTs = Date.now() - (toMark.length + 2) * 1000;
                const batch = toMark.map((v, idx) => {
                  const vs = v.season ?? 1, ve = v.episode ?? 1;
                  ws.add(`${cid}:${vs}:${ve}`);
                  return { item: canonItem, episodeId: `${cid}:${vs}:${ve}`, position: 1790, duration: 1800, updatedAt: baseTs + idx * 1000 };
                });
                saveWebWatchedSet(ws);
                nuvioPushProgressBatch(batch).catch(() => {});
                state.currentEpisodeId = ep.id;
                queueNextEpisodeWebIfAvailable();
                refreshEpisodeCardsWatchedUi();
              }
            },
            {
              label: `Marquer toute la saison ${sNum} comme vue`,
              onClick: () => {
                const ws = getWebWatchedSet();
                const sEps = videos.filter(v => (v.season ?? 1) === sNum);
                const baseTs = Date.now() - (sEps.length + 2) * 1000;
                const batch = sEps.map((v, idx) => {
                  const ve = v.episode ?? 1;
                  ws.add(`${cid}:${sNum}:${ve}`);
                  return { item: canonItem, episodeId: `${cid}:${sNum}:${ve}`, position: 1790, duration: 1800, updatedAt: baseTs + idx * 1000 };
                });
                saveWebWatchedSet(ws);
                nuvioPushProgressBatch(batch).catch(() => {});
                if (sEps.length) {
                  state.currentEpisodeId = sEps[sEps.length - 1].id;
                  queueNextEpisodeWebIfAvailable();
                }
                refreshEpisodeCardsWatchedUi();
              }
            },
            {
              label: "Marquer toute la série comme vue",
              onClick: () => {
                const ws = getWebWatchedSet();
                const baseTs = Date.now() - (videos.length + 4) * 1000;
                const batch = videos.map((v, idx) => {
                  const vs = v.season ?? 1, ve = v.episode ?? 1;
                  ws.add(`${cid}:${vs}:${ve}`);
                  return { item: canonItem, episodeId: `${cid}:${vs}:${ve}`, position: 1790, duration: 1800, updatedAt: baseTs + idx * 1000 };
                });
                ws.add(`${cid}:0:0`);
                batch.push({ item: canonItem, episodeId: null, position: 6500, duration: 6600, updatedAt: Date.now() });
                state.history = state.history.filter(h => canonicalBaseMediaId(h.item?.id) !== canonicalBaseMediaId(cid));
                saveState();
                saveWebWatchedSet(ws);
                nuvioPushProgressBatch(batch).catch(() => {});
                refreshEpisodeCardsWatchedUi();
              }
            }
          ]);
        };
        const moreBtn = card.querySelector(".nf-ep-more-btn");
        if (moreBtn) {
          moreBtn.addEventListener("click", (ev) => {
            ev.preventDefault();
            ev.stopPropagation();
            openEpWatched();
          });
        }
        bindContextOnly(card, openEpWatched);
        const launchEp = () => {
          primeVideoForIOS();
          unlockSafariSpeech();
          selectedSeason = sNum;
          syncSeasonPillsUi(sNum);
          targetId = ep.id;
          state.currentEpisodeId = ep.id;
          const liveTitle = ep.title || ep.name || frTitle;
          state.currentEpisodeTitle = `S${String(sNum).padStart(2, "0")}E${String(epNum).padStart(2, "0")} • ${liveTitle}`;
          refreshEpisodeCardsWatchedUi();
          if (state.settings.autoPlayFirst && !["vlc", "outplayer", "infuse"].includes(state.settings.defaultPlayer)) {
            showPlayerLoadingImmediate(`${meta.name} — ${state.currentEpisodeTitle}`);
          }
          loadStreamsAndSubs(targetId, state.settings.autoPlayFirst);
        };
        card.addEventListener("click", launchEp);
        card.addEventListener("keydown", (ev) => {
          if (ev.key === "Enter" || ev.key === " ") { ev.preventDefault(); launchEp(); }
          else if (ev.key === "ArrowDown") {
            const firstSim = document.querySelector("#detail-similar-row .poster-card, #detail-similar-row button");
            if (firstSim) { ev.preventDefault(); firstSim.focus(); firstSim.scrollIntoView({ behavior: "smooth", block: "center" }); }
          } else if (ev.key === "ArrowUp") {
            const activePill = document.querySelector("#season-pills .pill-btn.active") || document.querySelector("#season-pills .pill-btn");
            if (activePill) { ev.preventDefault(); activePill.focus(); }
          }
        });
        card.addEventListener("focus", () => {
          if (selectedSeason !== sNum) {
            selectedSeason = sNum;
            syncSeasonPillsUi(sNum);
            ensureSeasonFrenchLoadedAndNext(sNum);
          }
        });

        if (!firstCardBySeason.has(sNum)) firstCardBySeason.set(sNum, card);
        cardElsByEpId.set(ep.id, card);
        el.appendChild(card);
      });

      // Synchronisation automatique de la pilule de saison active pendant le défilement horizontal (souris, tactile, molette, flèches)
      let scrollRaf = 0;
      el.addEventListener("scroll", () => {
        if (Date.now() < suppressEpScrollSyncUntil) return;
        if (scrollRaf) return;
        scrollRaf = requestAnimationFrame(() => {
          scrollRaf = 0;
          const leftEdge = el.scrollLeft + 64;
          let matchedSeason = seasons[0] ?? selectedSeason;
          for (const s of seasons) {
            const fc = firstCardBySeason.get(s);
            if (fc && cardScrollLeftInCarousel(el, fc) <= leftEdge) {
              matchedSeason = s;
            }
          }
          if (matchedSeason !== selectedSeason) {
            selectedSeason = matchedSeason;
            syncSeasonPillsUi(matchedSeason);
            ensureSeasonFrenchLoadedAndNext(matchedSeason);
          }
        });
      }, { passive: true });

      // Ajoute les flèches PC ‹ / › + défilement à la molette horizontale sur le carrousel d'épisodes !
      enhanceHorizontalScroller(el, "Épisodes");

      // Positionne directement sur l'épisode actif/repris à l'ouverture
      const activeCard = state.currentEpisodeId ? cardElsByEpId.get(state.currentEpisodeId) : firstCardBySeason.get(selectedSeason);
      if (activeCard) {
        suppressEpScrollSyncUntil = Date.now() + 250;
        el.scrollLeft = Math.max(0, cardScrollLeftInCarousel(el, activeCard) - 4);
      }

      // Charge immédiatement les titres & miniatures FR de la saison active + la saison suivante
      await loadFrenchForSingleSeason(selectedSeason);
      const sIdx = seasons.indexOf(selectedSeason);
      if (sIdx >= 0 && sIdx + 1 < seasons.length) {
        loadFrenchForSingleSeason(seasons[sIdx + 1]).catch(() => {});
      }
    }

    async function loadStreamsAndSubs(id, shouldAutoPlay = false) {
      const listEl = document.getElementById("streams-list");
      const subEl = document.getElementById("sub-section");
      const quickBtn = document.getElementById("btn-quick-play");
      listEl.innerHTML = '<div class="status-text">Recherche des flux AIOStreams...</div>';

      const se = parseSeasonEp(id);
      const candidates = [];
      const addCand = (v) => { if (v && !candidates.includes(v)) candidates.push(v); };
      if (se) {
        if (String(id).startsWith("tt")) addCand(id);
        if (meta.streamLookupId && String(meta.streamLookupId).startsWith("tt")) addCand(`${meta.streamLookupId}:${se.s}:${se.e}`);
        if (meta.imdb_id && String(meta.imdb_id).startsWith("tt")) addCand(`${meta.imdb_id}:${se.s}:${se.e}`);
        const firstVidPrefix = videos[0]?.id?.split(":")[0];
        if (firstVidPrefix && firstVidPrefix.startsWith("tt")) addCand(`${firstVidPrefix}:${se.s}:${se.e}`);
        addCand(id);
        if (meta.streamLookupId) addCand(`${meta.streamLookupId}:${se.s}:${se.e}`);
        addCand(`${preview.id}:${se.s}:${se.e}`);
        if (resumeEpisodeId) addCand(resumeEpisodeId);
      } else {
        if (meta.streamLookupId && String(meta.streamLookupId).startsWith("tt")) addCand(meta.streamLookupId);
        if (meta.imdb_id && String(meta.imdb_id).startsWith("tt")) addCand(meta.imdb_id);
        addCand(id);
        addCand(meta.streamLookupId);
        addCand(preview.id);
      }

      const streamType = meta.type === "movie" ? "movie" : "series";
      const firstSubCand = candidates.find(c => String(c).startsWith("tt")) || candidates[0] || id;
      const nowCacheTs = Date.now();

      // Lancer la recherche sous-titres EN PARALLÈLE dès le début (gain 1 à 2s sur chaque lancement !)
      const subPromise = (async () => {
        const ck = `${streamType}:${firstSubCand}`;
        const hit = webSubsCache.get(ck);
        if (hit && (nowCacheTs - hit.ts) < 300000) return hit.data;
        try {
          const d = await fetchJson(`${base}/subtitles/${streamType}/${encodeURIComponent(firstSubCand)}.json`);
          webSubsCache.set(ck, { ts: Date.now(), data: d });
          return d;
        } catch { return { subtitles: [] }; }
      })();

      let rawStreams = [];
      let winningId = candidates[0] || id;
      let blockedP2pCount = 0;
      for (const cand of candidates) {
        const ck = `${streamType}:${cand}`;
        const hit = webStreamsCache.get(ck);
        if (hit && (nowCacheTs - hit.ts) < 300000 && hit.streams.length) {
          rawStreams = hit.streams;
          winningId = cand;
          break;
        }
        try {
          const stData = await fetchJson(`${base}/stream/${streamType}/${encodeURIComponent(cand)}.json`);
          const allReturned = Array.isArray(stData?.streams) ? stData.streams : [];
          const valid = allReturned.filter(s => isSafeDirectStream(s, streamType === "tv"));
          blockedP2pCount += Math.max(0, allReturned.length - valid.length);
          if (valid.length) {
            rawStreams = valid;
            winningId = cand;
            webStreamsCache.set(ck, { ts: Date.now(), streams: valid });
            break;
          }
        } catch {}
      }

      const subData = await subPromise;
      const subs = (subData?.subtitles || [])
        .sort((a, b) => (isFrenchLang(b.lang) ? 1 : 0) - (isFrenchLang(a.lang) ? 1 : 0));
      state.currentSubtitles = subs;
      state.selectedSubUrl = (subs.find(s => isFrenchLang(s.lang)) || subs[0])?.url || null;
      state.selectedSubLabel = "";
      state.userSubPref = "auto";
      state.multiAudioMuxed = false;
      state.muxedAudioIndices = [];

      subEl.innerHTML = "";
      if (subs.length) {
        const frCount = subs.filter(s => isFrenchLang(s.lang)).length;
        subEl.innerHTML = `<div class="field-label">Sous-titres adaptés & vocaux (${frCount} FR trouvés)</div><div class="pill-row" id="sub-pills"></div>`;
        const sp = document.getElementById("sub-pills");
        const off = document.createElement("button");
        off.type = "button"; off.className = "pill-btn" + (!state.selectedSubUrl ? " active" : "");
        off.textContent = "Désactivés";
        off.addEventListener("click", () => { state.selectedSubUrl = null; highlightSubPill(sp, off); });
        sp.appendChild(off);

        subs.slice(0, 8).forEach((s, i) => {
          const b = document.createElement("button");
          b.type = "button";
          b.className = "pill-btn" + (state.selectedSubUrl === s.url ? " active" : "");
          b.textContent = `${isFrenchLang(s.lang) ? "Français" : (s.lang || "ST")} #${i + 1}`;
          b.addEventListener("click", () => { state.selectedSubUrl = s.url; highlightSubPill(sp, b); });
          sp.appendChild(b);
        });
      }

      const subCountEl = document.getElementById("detail-subs-count");
      if (subCountEl) subCountEl.textContent = subs.length ? `ST (${subs.filter(s => isFrenchLang(s.lang)).length} FR)` : "ST (MKV auto)";

      const origLangIso = inferWebOriginalLanguage(meta.originalLanguage || preview.originalLanguage, meta.country || preview.country, meta.language || preview.language, meta.id || preview.id);
      const isFrOrigDetail = isFrenchOriginalWeb(origLangIso);
      const titlePrefAd = getSavedTitleAdPref(preview);
      const titlePrefLang = titlePrefAd ? "ad" : (isFrOrigDetail ? "vf" : (getSavedTitleLangPref(preview) || state.settings.langMode || "vf"));
      const isWebFriendly = (s) => /\.(mp4|m4v|m3u8|webm)(\?|$)/i.test(s.url || "") || /\bmp4\b/i.test(s.description || s.title || "");
      const targetEpObj = se ? videos.find(v => (v.season ?? 1) === se.s && (v.episode ?? 0) === se.e) : null;
      const targetEpTitle = targetEpObj ? (targetEpObj.title || targetEpObj.name || "") : "";
      const seasonPeers = se ? videos.filter(v => (v.season ?? 1) === se.s) : [];
      const hasRemux = Boolean(getActiveGateway());
      // 1) Vérification stricte de correspondance Épisode <-> Source (élimine mauvais Livre/Saison, mauvais numéro, Bonus, Tomes compilés sur Kaamelott et toutes les séries !)
      // 2) Tri réactivité Web + vérification stricte titre/année/épisode + sonde temps réel des flux fiables
      const matchedStreams = prepareWebStreamsForEpisode(rawStreams, se?.s ?? null, se?.e ?? null, targetEpTitle, seasonPeers, titlePrefLang, {
        title: meta?.name || preview?.name || "",
        originalTitle: (preview?.name && preview.name !== meta?.name) ? preview.name : "",
        type: preview?.type || meta?.type || "",
        year: extractWebYearInt(meta?.releaseInfo || preview?.releaseInfo || "")
      });
      const streams = await filterHealthyStreamsRealtimeWeb(matchedStreams, false, 8);
      const srcCountEl = document.getElementById("detail-sources-count");
      if (srcCountEl) srcCountEl.textContent = `Sources (${streams.length})`;

      const langErrEl = document.getElementById("detail-lang-error");
      const langSel = selectWebStreamForLanguage(streams, subs, titlePrefLang === "ad" ? "vf" : titlePrefLang, origLangIso);

      listEl.innerHTML = "";
      if (!streams.length || langSel.unavailableMessage) {
        if (shouldAutoPlay && !playerOverlay.classList.contains("hidden")) {
          closePlayer();
        }
        const errMsg = (!streams.length && blockedP2pCount > 0)
          ? `🛡️ Bouclier Anti-P2P & HTTPS : ${blockedP2pCount} flux P2P ou non chiffré(s) bloqué(s). Seuls les flux HTTPS débridés sont autorisés.`
          : (langSel.unavailableMessage || `Aucun flux VF ni VOSTFR n'a pu être trouvé pour ce contenu.`);
        if (langErrEl) {
          langErrEl.innerHTML = `<div>⚠️ ${escapeHtml(errMsg)}</div>${streams.length ? `<button id="btn-show-raw-sources" type="button" class="btn-nf-dark" style="margin-top:8px;padding:6px 12px;min-height:34px;font-size:0.8rem;">Voir les sources brutes (${streams.length})</button>` : ""}`;
          langErrEl.classList.remove("hidden");
          document.getElementById("btn-show-raw-sources")?.addEventListener("click", () => {
            document.getElementById("sources-section")?.classList.remove("hidden");
          });
        }
        if (!streams.length) {
          quickBtn.classList.add("hidden");
          listEl.innerHTML = `<div class="status-text">${escapeHtml(errMsg)}</div>`;
          return;
        }
      } else if (langErrEl) {
        langErrEl.classList.add("hidden");
        langErrEl.innerHTML = "";
      }

      // Pré-chauffe légère (preconnect TLS CDN + pré-résolution AllDebrid Windows natif + probe 0.2s, sans jamais tuer de session !)
      const getLiveResumeSec = () => getSavedResume(preview, state.currentEpisodeId);
      const resumeSec = getLiveResumeSec();
      const bestLangIdx = langSel.unavailableMessage ? 0 : langSel.streamIndex;
      if (!shouldAutoPlay && streams[bestLangIdx]?.url) {
        const topUrl = streams[bestLangIdx].url;
        try {
          const origin = new URL(topUrl).origin;
          if (origin && !document.querySelector(`link[rel="preconnect"][href="${origin}"]`)) {
            const lnk = document.createElement("link");
            lnk.rel = "preconnect";
            lnk.href = origin;
            document.head.appendChild(lnk);
          }
        } catch {}
        if (window.PINCEFLIX_DESKTOP && window.chrome?.webview) {
          window.chrome.webview.postMessage({ type: "prewarmDirectUrl", url: topUrl });
        }
        if (hasRemux) {
          prewarmTopStreams([streams[bestLangIdx]]);
        }
      }
      if (streams.length >= 2) {
        const adPrewarmUrls = streams
          .map(st => ({ url: st.url, sc: scoreAdCandidateStream(st) }))
          .filter(x => x.url && /^https?:\/\//i.test(x.url) && x.sc >= 40)
          .sort((a, b) => b.sc - a.sc)
          .slice(0, 8)
          .map(x => x.url);
        if (adPrewarmUrls.length) {
          setTimeout(() => {
            if (localTurboGatewayUrl) {
              fetch(`${localTurboGatewayUrl}/hls/prewarm-ad`, {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({ urls: adPrewarmUrls, lang: "fr" })
              }).catch(() => {});
            } else {
              // Pré-scan direct 100 % côté navigateur (Range: 0-262143 — 0 octet sur serveur cloud !)
              prewarmDirectAdScan(adPrewarmUrls);
            }
          }, shouldAutoPlay ? 2500 : 900);
        }
      }

      const displayTitle = state.currentEpisodeTitle ? `${meta.name} — ${state.currentEpisodeTitle}` : meta.name;

      quickBtn.classList.remove("hidden");
      quickBtn.textContent = langSel.unavailableMessage
        ? "⚠️ VF / VOSTFR indisponible"
        : formatWebResumeBtnLabel(resumeSec, state.currentEpisodeId);
      quickBtn.onclick = () => {
        if (langSel.unavailableMessage) {
          if (langErrEl) {
            langErrEl.classList.remove("hidden");
            langErrEl.scrollIntoView({ behavior: "smooth", block: "center" });
          }
          document.getElementById("sources-section")?.classList.remove("hidden");
          return;
        }
        primeVideoForIOS();
        unlockSafariSpeech();
        openPlayerWithList(streams, bestLangIdx, displayTitle, getLiveResumeSec());
      };
      if (!quickBtn.dataset.watchedBound) {
        quickBtn.dataset.watchedBound = "1";
        bindContextOnly(quickBtn, () => {
          document.getElementById("btn-detail-more-watched")?.click();
        });
      }

      let detailSourceLangFilter = "auto";
      let detailSourceQualFilter = "auto";
      function renderDetailSourcesList() {
        listEl.innerHTML = "";
        const caps = detectWebScreenCapabilities();
        const filterBar = document.createElement("div");
        filterBar.className = "sources-filter-row";
        const addFilterPill = (lbl, active, onClick) => {
          const p = document.createElement("button");
          p.type = "button";
          p.className = "pill-btn" + (active ? " active" : "");
          p.style.cssText = "padding:4px 10px;font-size:0.76rem;min-height:30px";
          p.textContent = lbl;
          p.addEventListener("click", onClick);
          filterBar.appendChild(p);
        };
        [["auto", `Langue : ${titlePrefLang === "vostfr" ? "VOSTFR" : "VF"}`], ["vf", "VF"], ["vostfr", "VO / VOSTFR"], ["all", "Toutes langues"]].forEach(([val, lbl]) => {
          addFilterPill(lbl, detailSourceLangFilter === val, () => { detailSourceLangFilter = val; renderDetailSourcesList(); });
        });
        [["auto", state.settings.adaptToScreen !== false ? `Écran (${caps.maxHeight}p)` : "Toutes qualités"], ["all", "Tout afficher"], ["2160", "4K"], ["1080", "1080p"], ["720", "720p"]].forEach(([val, lbl]) => {
          addFilterPill(lbl, detailSourceQualFilter === val, () => { detailSourceQualFilter = val; renderDetailSourcesList(); });
        });
        listEl.appendChild(filterBar);

        const filteredEntries = streams.map((st, idx) => ({ st, idx, q: analyzeStreamQualityWeb(st) })).filter(({ st, q }) => {
          const b = `${st.name || ""} ${st.title || ""} ${st.description || ""}`.toLowerCase();
          if (detailSourceLangFilter === "vf") {
            const hasFr = b.includes("multi") || b.includes("french") || b.includes("français") || b.includes("🇫🇷") || /\b(vff|vfq|vfi|truefrench|vf|fre|fra|fr)\b/.test(b);
            if (!hasFr) return false;
          } else if (detailSourceLangFilter === "vostfr") {
            const hasVo = b.includes("multi") || b.includes("vostfr") || b.includes("subfr") || !/\b(vff|vfq|truefrench)\b/.test(b);
            if (!hasVo) return false;
          }
          if (detailSourceQualFilter === "2160" && q.height < 2160) return false;
          if (detailSourceQualFilter === "1080" && q.height !== 1080) return false;
          if (detailSourceQualFilter === "720" && q.height !== 720) return false;
          if (detailSourceQualFilter === "auto" && state.settings.adaptToScreen !== false && state.settings.hideIncompatibleQuality !== false && q.incompatibleReason) return false;
          return true;
        });
        const visibleList = filteredEntries.length ? filteredEntries : streams.map((st, idx) => ({ st, idx, q: analyzeStreamQualityWeb(st) }));

        visibleList.forEach(({ st, idx, q }) => {
          const b = document.createElement("button");
          b.type = "button";
          b.className = "stream-card";
          const nm = (st.name || "Flux").replace(/\n/g, " ");
          const desc = (st.description || st.title || "").trim();
          const lastUsed = isStreamLastUsedWeb(preview, st);
          let badgeHtml = `<span class="badge-pill badge-mkv">MKV</span>`;
          if (isWebFriendly(st)) badgeHtml = `<span class="badge-pill badge-ok">Direct OK</span>`;
          else if (hasRemux) badgeHtml = `<span class="badge-pill badge-remux">Direct / Turbo</span>`;
          if (lastUsed) badgeHtml += ` <span class="badge-pill badge-last-used">✓ Dernière utilisée</span>`;
          if (q.incompatibleReason) badgeHtml += ` <span class="badge-pill badge-incompat">⚠️ ${escapeHtml(q.incompatibleReason)}</span>`;
          if (lastUsed) b.style.borderColor = "rgba(74, 222, 128, 0.65)";

          b.innerHTML = `<strong>#${idx + 1} • ${escapeHtml(nm)}${badgeHtml}</strong>${desc ? `<small>${escapeHtml(desc)}</small>` : ""}`;
          b.addEventListener("click", () => {
            primeVideoForIOS();
            openPlayerWithList(streams, idx, displayTitle, getLiveResumeSec());
          });
          listEl.appendChild(b);
        });
      }
      renderDetailSourcesList();

      if (shouldAutoPlay && streams[bestLangIdx] && !langSel.unavailableMessage) {
        openPlayerWithList(streams, bestLangIdx, displayTitle, getLiveResumeSec());
      }
    }

    await renderDetailBody();
  }

  function formatEpLabel(ep) {
    return `S${String(ep.season ?? 1).padStart(2, "0")}E${String(ep.episode || 0).padStart(2, "0")} • ${ep.title || ep.name || "Épisode"}`;
  }

  function highlightSubPill(container, activeBtn) {
    container.querySelectorAll(".pill-btn").forEach(x => x.classList.remove("active"));
    activeBtn.classList.add("active");
  }

  function isFrenchLang(lang) {
    const l = (lang || "").toLowerCase();
    return l === "fre" || l === "fra" || l === "fr" || l.startsWith("fr-") || l.includes("french") || l.includes("fran");
  }

  // ==================== LECTEUR STYLE NETFLIX + PLEIN ÉCRAN APPLE + AUDIO/ST/VOICEOVER ====================
  const playerOverlay = document.getElementById("player-overlay");
  const playerStage = document.getElementById("player-stage");
  const videoEl = document.getElementById("video-el");
  const nfHud = document.getElementById("nf-hud");
  const nfSpinner = document.getElementById("nf-spinner");
  const nfSubline = document.getElementById("nf-subtitle-line");
  const btnPlayPause = document.getElementById("btn-play-pause");
  const btnSeekBack = document.getElementById("btn-seek-back");
  const btnSeekFwd = document.getElementById("btn-seek-fwd");
  const nfSeek = document.getElementById("nf-seek");
  const nfTimeCur = document.getElementById("nf-time-cur");
  const nfTimeDur = document.getElementById("nf-time-dur");
  const mkvNotice = document.getElementById("mkv-notice");
  const subBanner = document.getElementById("subtitle-banner");
  const voFocusPark = document.getElementById("vo-focus-park");
  const voLive = document.getElementById("vo-live");
  const voLiveB = document.getElementById("vo-live-b");
  const voLiveC = document.getElementById("vo-live-c");
  const voLivePool = [voLive, voLiveB, voLiveC].filter(Boolean);
  const avVoiceToggle = document.getElementById("av-voice-toggle");
  const btnNextEpisode = document.getElementById("btn-next-episode");
  const sourceStatusEl = document.getElementById("player-source-status");
  const sourcesDrawer = document.getElementById("player-sources-drawer");
  const sourcesDrawerList = document.getElementById("player-sources-list");
  const avDrawer = document.getElementById("player-av-drawer");
  const avLiveStatus = document.getElementById("av-live-status");
  const nfToast = document.getElementById("nf-toast");
  const btnDesktopFs = document.getElementById("btn-desktop-fullscreen");
  const audioListEl = document.getElementById("player-audio-list");
  const subsDrawerList = document.getElementById("player-subs-list");
  const subOffsetLabel = document.getElementById("sub-offset-label");
  let playbackCheckTimer = null;
  let hudHideTimer = null;
  let triedCount = 0;
  let isSeekingSlider = false;
  let voiceOverDetected = false;
  let lastRealTouchTs = 0;

  function updateVoiceOverSeekButtons() {
    // Affiche toujours les boutons dédiés -10s / +10s quand VoiceOver ou la lecture vocale est active
    // (évite tout besoin du double-tap gauche/droite qui gênait la pause)
    const showSeekBtns = Boolean(voiceOverDetected || state.voiceStActive);
    btnSeekBack.classList.toggle("hidden", !showSeekBtns);
    btnSeekFwd.classList.toggle("hidden", !showSeekBtns);
  }

  function syncPlayPauseButtonUi(isPaused) {
    btnPlayPause.innerHTML = isPaused ? ICON_PLAY_SVG : ICON_PAUSE_SVG;
    btnPlayPause.setAttribute("aria-label", isPaused ? "Reprendre la lecture" : "Mettre en pause");
  }

  function togglePlayPauseClean() {
    unlockSafariSpeech();
    if (videoEl.paused) {
      syncPlayPauseButtonUi(false);
      resumeSpeakGateUntil = Date.now() + 380;
      videoEl.play().catch(() => {});
      if (playbackEngineMode === "dual-av" && sidecarAudio.getAttribute("src")) {
        sidecarAudio.play().catch(() => {});
      }
      startSubtitleTicker();
      clearTimeout(hudHideTimer);
      hudHideTimer = setTimeout(() => {
        if (!videoEl.paused && avDrawer.classList.contains("hidden") && sourcesDrawer.classList.contains("hidden")) {
          hideHud(true);
        }
      }, 140);
    } else {
      syncPlayPauseButtonUi(true);
      stopSubtitleTicker();
      stopSpeech();
      videoEl.pause();
      if (playbackEngineMode === "dual-av") {
        try { sidecarAudio.pause(); } catch {}
      }
      showHud(false);
    }
  }

  function updateMediaSessionHandlers() {
    try {
      if (!("mediaSession" in navigator)) return;
      navigator.mediaSession.metadata = new MediaMetadata({
        title: state.activeMediaTitle || "Pinceflix",
        artist: "Pinceflix"
      });
      navigator.mediaSession.setActionHandler("play", () => {
        if (videoEl.paused && !playerOverlay.classList.contains("hidden")) togglePlayPauseClean();
      });
      navigator.mediaSession.setActionHandler("pause", () => {
        if (!videoEl.paused && !playerOverlay.classList.contains("hidden")) togglePlayPauseClean();
      });
      navigator.mediaSession.setActionHandler("seekbackward", () => {
        if (!playerOverlay.classList.contains("hidden")) seekToRealSeconds(realCurrentTime() - 10);
      });
      navigator.mediaSession.setActionHandler("seekforward", () => {
        if (!playerOverlay.classList.contains("hidden")) seekToRealSeconds(realCurrentTime() + 10);
      });
    } catch {}
  }

  // Détection dynamique de VoiceOver & TalkBack (fonctionne même si activé PENDANT l'utilisation !)
  document.addEventListener("touchstart", () => { lastRealTouchTs = Date.now(); if (ttsAudioCtx && ttsAudioCtx.state === "suspended") ttsAudioCtx.resume().catch(() => {}); }, { passive: true, capture: true });
  document.addEventListener("pointerdown", (e) => {
    if (e.pointerType === "touch" && (e.clientX > 0 || e.clientY > 0)) {
      lastRealTouchTs = Date.now();
    }
  }, { passive: true, capture: true });
  document.addEventListener("click", (e) => {
    const isSyntheticVO = e.detail === 0 || (e.clientX === 0 && e.clientY === 0 && Date.now() - lastRealTouchTs > 350);
    if (isSyntheticVO && !voiceOverDetected) {
      voiceOverDetected = true;
      updateVoiceOverSeekButtons();
    }
  }, true);
  document.addEventListener("focusin", (e) => {
    if ("ontouchstart" in window && e.target && e.target.closest("#player-overlay") && Date.now() - lastRealTouchTs > 650) {
      if (!voiceOverDetected) {
        voiceOverDetected = true;
        updateVoiceOverSeekButtons();
      }
    }
  }, true);

  // Gestionnaire centralisé d'accessibilité (VoiceOver iOS/iPadOS/macOS + TalkBack Android) :
  // Garantit que SEULE la couche active au premier plan est lue par le lecteur d'écran, même s'il est activé en cours de route !
  const A11Y_LAYER_IDS = [
    "pirate-intro-overlay",
    "intro-overlay",
    "screensaver-overlay",
    "player-overlay",
    "profile-modal",
    "nuvio-modal",
    "collection-overlay",
    "person-overlay",
    "detail-overlay",
    "profile-screen",
    "app-shell"
  ];
  function syncModalAccessibilityLayers() {
    let topVisibleId = null;
    for (const id of A11Y_LAYER_IDS) {
      const el = document.getElementById(id);
      if (el && !el.classList.contains("hidden")) {
        topVisibleId = id;
        break;
      }
    }
    for (const id of A11Y_LAYER_IDS) {
      const el = document.getElementById(id);
      if (!el) continue;
      if (id === topVisibleId) {
        el.removeAttribute("aria-hidden");
        el.inert = false;
      } else {
        el.setAttribute("aria-hidden", "true");
        el.inert = true;
      }
    }
    if (detailOverlay) {
      if (topVisibleId === "detail-overlay") detailOverlay.setAttribute("aria-modal", "true");
      else detailOverlay.removeAttribute("aria-modal");
    }
  }
  const a11yLayerObserver = new MutationObserver(() => syncModalAccessibilityLayers());
  A11Y_LAYER_IDS.forEach((id) => {
    const el = document.getElementById(id);
    if (el) a11yLayerObserver.observe(el, { attributes: true, attributeFilter: ["class"] });
  });
  syncModalAccessibilityLayers();

  const nfVoRevealHudBtn = document.getElementById("nf-vo-reveal-hud");
  if (nfVoRevealHudBtn) {
    nfVoRevealHudBtn.addEventListener("click", (e) => {
      e.stopPropagation();
      showHud(true);
      try { document.getElementById("btn-play-pause")?.focus({ preventScroll: true }); } catch {}
    });
  }

  function applySubtitleBannerSize() {
    subBanner.classList.remove("size-small", "size-normal", "size-large", "size-xlarge", "size-giant");
    subBanner.classList.add(`size-${state.settings.subSize || "normal"}`);
    const bgOp = Number.isFinite(Number(state.settings.subBgOpacity)) ? Math.min(Math.max(Number(state.settings.subBgOpacity), 0), 1) : 0;
    const txtOp = Number.isFinite(Number(state.settings.subTextOpacity)) ? Math.min(Math.max(Number(state.settings.subTextOpacity), 0.3), 1) : 1.0;
    subBanner.style.background = bgOp > 0.01 ? `rgba(0, 0, 0, ${bgOp})` : "transparent";
    subBanner.style.color = `rgba(255, 255, 255, ${txtOp})`;
    subBanner.style.boxShadow = bgOp > 0.01 ? "0 4px 20px rgba(0,0,0,0.75)" : "none";
  }

  function setBackgroundInertForPlayer() {
    syncModalAccessibilityLayers();
  }

  function syncHudTimelineNow() {
    if (isSeekingSlider || isRemoteSeeking) return;
    const cur = realCurrentTime();
    const dur = realDuration();
    if (dur > 1) {
      nfSeek.max = String(dur);
      nfSeek.value = String(Math.min(cur, dur));
      nfTimeCur.textContent = formatShortTime(cur);
      nfTimeDur.textContent = formatShortTime(dur);
    }
  }

  function startSubtitleTicker() {
    if (subTickerTimer) return;
    // Horloge 80ms haute précision (0 mutation DOM si réplique inchangée) -> réactivité instantanée identique Apple TV
    subTickerTimer = setInterval(() => {
      if (playerOverlay.classList.contains("hidden") || videoEl.paused) return;
      evaluateSubtitlesNow(true);
    }, 80);
  }

  function stopSubtitleTicker() {
    if (subTickerTimer) {
      clearInterval(subTickerTimer);
      subTickerTimer = null;
    }
  }

  function isActivePlayerHudHidden() {
    if (state.isLiveTvPlayback) {
      const tvHud = document.getElementById("tv-box-hud");
      return !tvHud || tvHud.classList.contains("hud-hidden");
    }
    return nfHud.classList.contains("hud-hidden");
  }

  function showHud(autoHide = true) {
    clearTimeout(hudHideTimer);
    if (state.isLiveTvPlayback) {
      const tvHud = document.getElementById("tv-box-hud");
      nfHud.classList.add("hidden");
      if (tvHud) {
        tvHud.classList.remove("hidden");
        tvHud.classList.remove("hud-hidden");
        updateTvBoxHudEpgNow();
      }
      playerOverlay.classList.add("hud-visible");
      if (autoHide) scheduleHudHide();
      return;
    }
    const tvHud = document.getElementById("tv-box-hud");
    if (tvHud) tvHud.classList.add("hidden");
    nfHud.classList.remove("hidden");
    syncHudTimelineNow();
    nfHud.classList.remove("hud-hidden");
    nfHud.removeAttribute("aria-hidden");
    nfHud.inert = false;
    nfVoRevealHudBtn?.classList.add("hidden");
    playerOverlay.classList.add("hud-visible");
    if (autoHide) scheduleHudHide();
  }

  function parkVoiceOverFocusOffscreen() {
    // Ne plus piéger VoiceOver/TalkBack sur une ancre hors-écran : on relâche simplement le focus du HUD masqué !
    if (document.activeElement && (nfHud.contains(document.activeElement) || document.activeElement === videoEl)) {
      try { document.activeElement.blur(); } catch {}
    }
  }

  function hideHud(force = false) {
    clearTimeout(hudHideTimer);
    const tvEpgDr = document.getElementById("tv-epg-drawer");
    if (!avDrawer.classList.contains("hidden") || !sourcesDrawer.classList.contains("hidden") || (tvEpgDr && !tvEpgDr.classList.contains("hidden"))) return;
    if (!force && videoEl.paused) return;
    if (state.isLiveTvPlayback) {
      document.getElementById("tv-box-hud")?.classList.add("hud-hidden");
      playerOverlay.classList.remove("hud-visible");
      return;
    }
    const alreadyHidden = nfHud.classList.contains("hud-hidden");
    nfHud.classList.add("hud-hidden");
    nfHud.setAttribute("aria-hidden", "true");
    nfHud.inert = true;
    // Laisse un bouton transparent accessible pour réafficher les contrôles dès que VoiceOver / TalkBack est activé en cours de lecture !
    nfVoRevealHudBtn?.classList.remove("hidden");
    if (!alreadyHidden || (document.activeElement && nfHud.contains(document.activeElement))) {
      parkVoiceOverFocusOffscreen();
    }
    playerOverlay.classList.remove("hud-visible");
  }

  function scheduleHudHide() {
    clearTimeout(hudHideTimer);
    const delayMs = (voiceOverDetected || state.voiceStActive) ? 5000 : 3000;
    hudHideTimer = setTimeout(() => {
      if (!videoEl.paused && avDrawer.classList.contains("hidden") && sourcesDrawer.classList.contains("hidden")) {
        hideHud(true);
      }
    }, delayMs);
  }

  function clearEmbeddedSubTimers() {
    embeddedSubRefreshTimers.forEach(t => clearTimeout(t));
    embeddedSubRefreshTimers = [];
  }

  let spinnerWatchdogTimer = null;

  function setSpinner(visible, msg = "") {
    clearTimeout(spinnerWatchdogTimer);
    sourceStatusEl.textContent = msg;
    nfSpinner.classList.toggle("hidden", !visible);
    if (visible) {
      // Garde-fou absolu anti-chargement infini : au bout de 28s sans démarrage vidéo, on arrête le spinner proprement
      // (NE JAMAIS afficher mkvNotice si la vidéo est déjà en train de jouer !)
      spinnerWatchdogTimer = setTimeout(() => {
        if (!playerOverlay.classList.contains("hidden") && !nfSpinner.classList.contains("hidden") && videoEl.readyState < 2 && (videoEl.currentTime || 0) < 0.5) {
          setSpinner(false, "");
          if (state.activeStreams.length) {
            mkvNotice.classList.remove("hidden");
            showHud(false);
          } else {
            closePlayer();
          }
        }
      }, 28000);
    }
  }

  function realCurrentTime() {
    return (state.hlsStartOffset || 0) + (Number.isFinite(videoEl.currentTime) ? videoEl.currentTime : 0);
  }

  function realDuration() {
    if (state.hlsTotalDuration > 1) return state.hlsTotalDuration;
    return Number.isFinite(videoEl.duration) ? videoEl.duration : 0;
  }

  function externalUrls(streamUrl) {
    const enc = encodeURIComponent(streamUrl);
    return {
      vlc: `vlc-x-callback://x-callback-url/stream?url=${enc}`,
      outplayer: `outplayer://${streamUrl.replace(/^https?:\/\//, "")}`,
      infuse: `infuse://x-callback-url/play?url=${enc}`
    };
  }

  // ==================== MOTEUR VOIX FRANÇAISE HD WEB AUDIO API (ZÉRO COUPURE AUDIO, ZÉRO EXTINCTION iPadOS) ====================
  let ttsAudioCtx = null;
  let ttsGainNode = null;
  let ttsUnlocked = false;
  let activeTtsSource = null;
  let ttsPlayGen = 0;
  const ttsBufferCache = new Map();
  const ttsInFlight = new Map();
  const TTS_CLIENT_CACHE_MAX = 80;

  function getEffectiveTtsVolume() {
    const v = Number(state.settings.ttsVolume);
    return Number.isFinite(v) ? Math.max(0.1, Math.min(1.5, v)) : 0.65;
  }

  function getEffectiveTtsRate() {
    const r = Number(state.settings.rate);
    if (!Number.isFinite(r)) return 1.0;
    return Number((Math.round(Math.max(0.75, Math.min(1.5, r)) * 20) / 20).toFixed(2));
  }

  function formatTtsRateLabel(rate) {
    return `${Number(rate || 1).toFixed(2).replace(".", ",")}x`;
  }

  function unlockTtsAudioContext(forceWake = false) {
    try {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return;
      if (!ttsAudioCtx || ttsAudioCtx.state === "closed") {
        ttsAudioCtx = new AC();
        ttsGainNode = ttsAudioCtx.createGain();
        ttsGainNode.gain.value = getEffectiveTtsVolume();
        ttsGainNode.connect(ttsAudioCtx.destination);
        ttsUnlocked = false;
      } else if (ttsGainNode) {
        ttsGainNode.gain.value = getEffectiveTtsVolume();
      }
      // CRITIQUE iPadOS Safari : gère BOTH "suspended" ET "interrupted" !
      if (ttsAudioCtx.state !== "running") {
        ttsAudioCtx.resume().catch(() => {});
      }
      if (!ttsUnlocked || forceWake) {
        const silentBuf = ttsAudioCtx.createBuffer(1, 1, 22050);
        const src = ttsAudioCtx.createBufferSource();
        src.buffer = silentBuf;
        src.connect(ttsGainNode);
        src.start(0);
        ttsUnlocked = true;
      }
    } catch {}
  }

  function applyTtsVolumePct(pct, save = true) {
    const clampedPct = Math.max(10, Math.min(150, Math.round(Number(pct) || 65)));
    const gainVal = Number((clampedPct / 100).toFixed(2));
    state.settings.ttsVolume = gainVal;
    if (ttsGainNode) {
      try { ttsGainNode.gain.value = gainVal; } catch {}
    }
    const setSl = document.getElementById("set-tts-volume");
    const avSl = document.getElementById("av-tts-volume");
    const setLb = document.getElementById("set-tts-volume-label");
    const avLb = document.getElementById("av-tts-volume-label");
    if (setSl && String(setSl.value) !== String(clampedPct)) setSl.value = String(clampedPct);
    if (avSl && String(avSl.value) !== String(clampedPct)) avSl.value = String(clampedPct);
    if (setLb) setLb.textContent = `${clampedPct} %`;
    if (avLb) avLb.textContent = `${clampedPct} %`;
    document.querySelectorAll(".tts-vol-preset").forEach(b => {
      b.classList.toggle("active", Number(b.dataset.vol) === clampedPct);
    });
    if (save) saveState();
  }

  function applyTtsVoiceSelection(voiceId, showFeedback = false) {
    const cleanVoice = String(voiceId || "fr-FR-HenriNeural").trim();
    state.settings.ttsVoice = cleanVoice;
    ttsBufferCache.clear();
    saveState();
    const setSel = document.getElementById("set-tts-voice");
    const avSel = document.getElementById("av-tts-voice");
    if (setSel && setSel.value !== cleanVoice) setSel.value = cleanVoice;
    if (avSel && avSel.value !== cleanVoice) avSel.value = cleanVoice;
    if (!playerOverlay.classList.contains("hidden") && state.cues.length) {
      const curT = (state.selectedSubIsEmbedded && !state.embeddedSubsAbsolute)
        ? (Number.isFinite(videoEl.currentTime) ? videoEl.currentTime : 0)
        : realCurrentTime();
      prefetchUpcomingTtsAtTime(curT + (state.subOffset || 0));
    }
    if (showFeedback) {
      const opt = (avSel || setSel)?.selectedOptions?.[0];
      showToast(`Voix : ${(opt?.textContent || cleanVoice).split("—")[0].trim()}`);
    }
  }

  function applyTtsRate(rateVal, save = true, commitRefresh = false, showFeedback = false) {
    const raw = Number(rateVal);
    const cleanRate = Number((Math.round(Math.max(0.75, Math.min(1.5, Number.isFinite(raw) ? raw : 1.0)) * 20) / 20).toFixed(2));
    state.settings.rate = cleanRate;
    const strVal = cleanRate.toFixed(2);
    const labelTxt = formatTtsRateLabel(cleanRate);
    const setSl = document.getElementById("set-rate");
    const avSl = document.getElementById("av-tts-rate");
    const setLb = document.getElementById("set-rate-label");
    const avLb = document.getElementById("av-tts-rate-label");
    if (setSl && Number(setSl.value) !== cleanRate) setSl.value = strVal;
    if (avSl && Number(avSl.value) !== cleanRate) avSl.value = strVal;
    if (setLb) setLb.textContent = labelTxt;
    if (avLb) avLb.textContent = labelTxt;
    document.querySelectorAll(".tts-rate-preset").forEach(b => {
      b.classList.toggle("active", Math.abs(Number(b.dataset.rate) - cleanRate) < 0.01);
    });
    if (commitRefresh) {
      ttsBufferCache.clear();
      if (!playerOverlay.classList.contains("hidden") && state.cues.length) {
        const curT = (state.selectedSubIsEmbedded && !state.embeddedSubsAbsolute)
          ? (Number.isFinite(videoEl.currentTime) ? videoEl.currentTime : 0)
          : realCurrentTime();
        prefetchUpcomingTtsAtTime(curT + (state.subOffset || 0));
      }
    }
    if (save) saveState();
    if (showFeedback) showToast(`Vitesse voix : ${labelTxt}`);
  }

  function stopTtsAudio() {
    ttsPlayGen++;
    if (activeTtsSource) {
      try { activeTtsSource.stop(); } catch {}
      try { activeTtsSource.disconnect(); } catch {}
      activeTtsSource = null;
    }
  }

  function ttsCacheKey(cleanTxt, voice, rate) {
    return `${voice}|${Number(rate || 1).toFixed(2)}|${cleanTxt}`;
  }

  async function fetchAndDecodeTts(cleanTxt, voice, rate) {
    const key = ttsCacheKey(cleanTxt, voice, rate);
    if (ttsBufferCache.has(key)) return ttsBufferCache.get(key);
    if (ttsInFlight.has(key)) return ttsInFlight.get(key);
    const gw = getEdgeGateway();
    if (!gw) return null;
    unlockTtsAudioContext();
    if (!ttsAudioCtx) return null;

    const prom = (async () => {
      try {
        const qs = `text=${encodeURIComponent(cleanTxt)}&voice=${encodeURIComponent(voice)}&rate=${encodeURIComponent(Number(rate || 1).toFixed(2))}`;
        const resp = await fetch(`${gw}/tts?${qs}`, { cache: "force-cache" });
        if (!resp.ok) {
          if (resp.status === 503 && gw !== LOCAL_TURBO_URL) cloudGatewayHealthy = false;
          return null;
        }
        const arr = await resp.arrayBuffer();
        if (!arr || arr.byteLength < 128) return null;
        const decoded = await new Promise((resolve, reject) => {
          try {
            const p = ttsAudioCtx.decodeAudioData(arr.slice(0), resolve, reject);
            if (p && typeof p.then === "function") p.then(resolve, reject);
          } catch (e) { reject(e); }
        });
        if (decoded) {
          ttsBufferCache.set(key, decoded);
          while (ttsBufferCache.size > TTS_CLIENT_CACHE_MAX) {
            const oldest = ttsBufferCache.keys().next().value;
            ttsBufferCache.delete(oldest);
          }
        }
        return decoded;
      } catch {
        return null;
      } finally {
        ttsInFlight.delete(key);
      }
    })();

    ttsInFlight.set(key, prom);
    return prom;
  }

  function startTtsBufferNow(buf) {
    if (!buf || !ttsAudioCtx || !ttsGainNode) return;
    try {
      if (ttsAudioCtx.state === "suspended") ttsAudioCtx.resume().catch(() => {});
      if (activeTtsSource) {
        try { activeTtsSource.stop(); } catch {}
        try { activeTtsSource.disconnect(); } catch {}
        activeTtsSource = null;
      }
      const src = ttsAudioCtx.createBufferSource();
      src.buffer = buf;
      src.connect(ttsGainNode);
      src.onended = () => {
        if (activeTtsSource === src) activeTtsSource = null;
      };
      activeTtsSource = src;
      src.start(0);
    } catch {}
  }

  function prefetchUpcomingTtsFromIndex(startIdx) {
    if ((state.settings.mode || "neural") !== "neural" || !state.voiceStActive || !state.cues.length) return;
    const voice = state.settings.ttsVoice || "fr-FR-HenriNeural";
    const rate = getEffectiveTtsRate();
    const from = Math.max(0, startIdx);
    const to = Math.min(state.cues.length - 1, from + 4);
    for (let i = from; i <= to; i++) {
      if (ttsInFlight.size >= 4) break;
      const txt = String(state.cues[i]?.text || "").replace(/\s+/g, " ").trim();
      if (!txt || !/[\p{L}\p{N}]/u.test(txt)) continue;
      const key = ttsCacheKey(txt, voice, rate);
      if (!ttsBufferCache.has(key) && !ttsInFlight.has(key)) {
        fetchAndDecodeTts(txt, voice, rate).catch(() => {});
      }
    }
  }

  function prefetchUpcomingTtsAtTime(tSec) {
    if (!state.cues.length) return;
    let lo = 0, hi = state.cues.length - 1, ans = state.cues.length;
    while (lo <= hi) {
      const mid = (lo + hi) >> 1;
      if (state.cues[mid].end >= tSec) { ans = mid; hi = mid - 1; }
      else lo = mid + 1;
    }
    if (ans < state.cues.length) prefetchUpcomingTtsFromIndex(ans);
  }

  function speakBrowserFallbackForNeural(cleanTxt) {
    try {
      if (!("speechSynthesis" in window)) return;
      const synth = window.speechSynthesis;
      if (synth.speaking || synth.pending) synth.cancel();
      const u = new SpeechSynthesisUtterance(cleanTxt);
      u.lang = "fr-FR";
      const frVoices = (synth.getVoices() || []).filter(v => /^fr/i.test(v.lang || ""));
      const best = frVoices.find(v => /natural|neural|google|thomas|amelie|audrey|denise|henri|enhanced|premium/i.test(v.name || "")) || frVoices[0];
      if (best) u.voice = best;
      u.rate = Math.max(0.7, Math.min(1.6, getEffectiveTtsRate()));
      u.volume = Math.max(0.1, Math.min(1.0, Number(state.settings.ttsVolume ?? 0.72)));
      synth.speak(u);
    } catch {}
  }

  function playNeuralTts(cleanTxt, force = false) {
    const myGen = ++ttsPlayGen;
    const voice = state.settings.ttsVoice || "fr-FR-HenriNeural";
    const rate = getEffectiveTtsRate();
    unlockTtsAudioContext();
    const key = ttsCacheKey(cleanTxt, voice, rate);
    const cached = ttsBufferCache.get(key);
    if (cached) {
      startTtsBufferNow(cached);
      return;
    }
    fetchAndDecodeTts(cleanTxt, voice, rate).then((buf) => {
      if (myGen !== ttsPlayGen) return;
      if (!force && (videoEl.paused || playerOverlay.classList.contains("hidden") || inNativeAppleFullscreen || !state.voiceStActive)) return;
      if (buf) {
        startTtsBufferNow(buf);
      } else {
        // Repli transparent vers la voix française locale du navigateur si aucune passerelle TTS n'est joignable
        speakBrowserFallbackForNeural(cleanTxt);
      }
    }).catch(() => {
      if (myGen === ttsPlayGen && (force || (!videoEl.paused && !playerOverlay.classList.contains("hidden") && state.voiceStActive))) {
        speakBrowserFallbackForNeural(cleanTxt);
      }
    });
  }

  function unlockSafariSpeech() {
    unlockTtsAudioContext();
    // Ne JAMAIS toucher à speechSynthesis en mode neural / voiceover (sinon iPadOS/iOS coupe le son de la vidéo !)
    if (state.settings.mode !== "speech") return;
    try {
      if ("speechSynthesis" in window) {
        if (window.speechSynthesis.paused) window.speechSynthesis.resume();
        const silent = new SpeechSynthesisUtterance(" ");
        silent.volume = 0;
        silent.lang = "fr-FR";
        window.speechSynthesis.speak(silent);
      }
    } catch {}
  }

  const webPrestartedHlsCache = new Map();
  const webPrestartInFlight = new Map();

  function buildPrestartKey(url, langMode, origIso, isAnim, startSec, allowHevc = true) {
    return `${url}|${langMode || "vf"}|${origIso || ""}|${isAnim ? "1" : "0"}|${Math.max(0, Math.floor(startSec || 0))}|h${allowHevc ? "1" : "0"}`;
  }

  function prestartWebHlsSession(st, opts = {}) {
    const gw = getActiveGateway();
    if (!gw || !st || !st.url) return null;
    const allowHevc = canBrowserPlayHevc();
    const metaDesc = `${st.name || ""} ${st.description || ""} ${st.title || ""} ${st.behaviorHints?.filename || ""}`;
    const isHevcMeta = /\b(dv|dolby\s*vision|dovi|hdr10\+|10bit|10-bit|hevc|x265|h\.?265)\b/i.test(metaDesc);
    const isDirectMp4 = /\.(mp4|m4v|m3u8)(\?|$)/i.test(st.url) && (allowHevc || !isHevcMeta);
    const langMode = opts.langMode || "vf";
    if (isDirectMp4 && langMode === "vf") return null;
    const startSec = opts.startSec && opts.startSec >= 2 ? Math.floor(opts.startSec) : 0;
    const origIso = opts.origIso || "";
    const isAnim = Boolean(opts.isAnim);
    const key = buildPrestartKey(st.url, langMode, origIso, isAnim, startSec, allowHevc);
    const hit = webPrestartedHlsCache.get(key);
    if (hit && (Date.now() - hit.ts) < 150000) return Promise.resolve(hit.data);
    if (webPrestartInFlight.has(key)) return webPrestartInFlight.get(key);

    let qs = `url=${encodeURIComponent(st.url)}`;
    if (startSec >= 2) qs += `&t=${startSec}`;
    qs += `&lang=${encodeURIComponent(langMode)}`;
    if (origIso) qs += `&orig=${encodeURIComponent(origIso)}`;
    if (isAnim) qs += `&anim=1`;
    qs += `&hevc=${allowHevc ? "1" : "0"}`;
    qs += `&single=1`;

    const ctrl = new AbortController();
    const timer = setTimeout(() => { try { ctrl.abort(); } catch {} }, 20000);
    const p = fetch(`${gw}/hls/start?${qs}`, { signal: ctrl.signal, cache: "no-store" })
      .then(async (resp) => {
        clearTimeout(timer);
        const data = await resp.json().catch(() => ({}));
        if (resp.ok && data && data.ok && data.playlistUrl) {
          cloudGatewayAwakeConfirmed = true;
          webPrestartedHlsCache.set(key, { ts: Date.now(), data });
          return data;
        }
        return null;
      })
      .catch(() => {
        clearTimeout(timer);
        return null;
      })
      .finally(() => {
        webPrestartInFlight.delete(key);
      });
    webPrestartInFlight.set(key, p);
    return p;
  }

  function prewarmTopStreams(list) {
    // Pré-chauffe UNIQUEMENT sur le moteur local PC Turbo (0 octet de bande passante cloud consommé !)
    if (!localTurboGatewayUrl || !Array.isArray(list)) return;
    list.forEach(st => {
      if (!st || !st.url || /\.(mp4|m4v|m3u8)(\?|$)/i.test(st.url)) return;
      fetch(`${localTurboGatewayUrl}/hls/prewarm?url=${encodeURIComponent(st.url)}`, { cache: "no-store" }).catch(() => {});
    });
  }

  function showPlayerLoadingImmediate(title) {
  applySubtitleBannerSize();
    document.getElementById("player-title").textContent = title || "";
    nfSubline.textContent = "Préparation du flux…";
    sourcesDrawer.classList.add("hidden");
    avDrawer.classList.add("hidden");
    mkvNotice.classList.add("hidden");
    subBanner.classList.add("hidden");
    subBanner.textContent = "";
    setBackgroundInertForPlayer(true);
    playerOverlay.classList.remove("hidden");
    setSpinner(true, "");
    showHud(true);
  }

  function getNextEpisodeObj() {
    if (!state.currentEpisodeId || !state.currentEpisodes.length) return null;
    const idx = state.currentEpisodes.findIndex(e => e.id === state.currentEpisodeId);
    return (idx >= 0 && idx + 1 < state.currentEpisodes.length) ? state.currentEpisodes[idx + 1] : null;
  }

  function formatVttTimestamp(sec) {
    const s = Math.max(0, sec);
    const h = Math.floor(s / 3600);
    const m = Math.floor((s % 3600) / 60);
    const r = (s % 60).toFixed(3).padStart(6, "0");
    return `${String(h).padStart(2, "0")}:${String(m).padStart(2, "0")}:${r}`;
  }

  function syncNativeVttTrack(forceAttach = false) {
    // N'injecte la piste WebVTT native sur <video> QUE pour le plein écran natif Apple :
    // hors plein écran natif, injecter/remplacer <track default> toutes les 5s perturbait l'arbre AX Safari et coupait VoiceOver !
    videoEl.querySelectorAll("track").forEach(tr => tr.remove());
    if (activeVttBlobUrl) {
      URL.revokeObjectURL(activeVttBlobUrl);
      activeVttBlobUrl = null;
    }
    if ((!inNativeAppleFullscreen && !forceAttach) || !state.cues.length) return;

    const shift = (state.selectedSubIsEmbedded && !state.embeddedSubsAbsolute)
      ? -(state.subOffset || 0)
      : ((state.hlsStartOffset || 0) - (state.subOffset || 0));
    const lines = ["WEBVTT", ""];
    for (const c of state.cues) {
      const st = c.start - shift;
      const en = c.end - shift;
      if (en <= 0) continue;
      lines.push(`${formatVttTimestamp(Math.max(0, st))} --> ${formatVttTimestamp(en)}`);
      lines.push(c.text);
      lines.push("");
    }
    const blob = new Blob([lines.join("\n")], { type: "text/vtt" });
    activeVttBlobUrl = URL.createObjectURL(blob);
    const track = document.createElement("track");
    track.kind = "captions";
    track.label = "Français";
    track.srclang = "fr";
    track.src = activeVttBlobUrl;
    track.default = true;
    videoEl.appendChild(track);
    setTimeout(() => {
      if (videoEl.textTracks && videoEl.textTracks[0]) {
        videoEl.textTracks[0].mode = "showing";
      }
    }, 40);
  }

  function renderPlayerSourcesDrawer() {
    sourcesDrawerList.innerHTML = "";
    state.activeStreams.forEach((st, idx) => {
      const b = document.createElement("button");
      b.type = "button";
      b.className = "stream-card";
      if (idx === state.activeStreamIdx) b.style.border = "2px solid #e50914";
      const nm = (st.name || `Source ${idx + 1}`).replace(/\n/g, " ");
      const desc = (st.description || st.title || "").trim();
      const q = analyzeStreamQualityWeb(st);
      const lastUsed = isStreamLastUsedWeb(state.currentPreview, st);
      let tags = "";
      if (lastUsed) tags += ` <span class="badge-pill badge-last-used">✓ Dernière utilisée</span>`;
      if (q.incompatibleReason) tags += ` <span class="badge-pill badge-incompat">⚠️ ${escapeHtml(q.incompatibleReason)}</span>`;
      b.innerHTML = `<strong>${idx + 1}. ${escapeHtml(nm)}${tags}</strong>${desc ? `<small>${escapeHtml(desc.slice(0, 120))}</small>` : ""}`;
      b.addEventListener("click", () => {
        sourcesDrawer.classList.add("hidden");
        triedCount = 0;
        const pos = state.isLiveTvPlayback ? 0 : realCurrentTime();
        state.pendingResumeSeconds = pos;
        playStreamAtIndex(idx, { startSec: pos });
      });
      sourcesDrawerList.appendChild(b);
    });
  }

  function showToast(msg, durationMs = 2200) {
    if (!nfToast || !msg) return;
    clearTimeout(toastHideTimer);
    nfToast.textContent = msg;
    nfToast.classList.remove("hidden");
    toastHideTimer = setTimeout(() => nfToast.classList.add("hidden"), durationMs);
  }

  function updatePlayerStatusLine() {
    const activeTrackObj = state.activeAudioTracks.find(t => t.index === state.selectedAudioIdx);
    const audioLbl = activeTrackObj ? activeTrackObj.label : "";
    let subLbl = "";
    if (!state.selectedSubUrl) subLbl = "ST Désactivés";
    else if (state.selectedSubLabel) subLbl = `ST ${state.selectedSubLabel.replace(/\s*\(MKV\)\s*$/i, "")}`;
    else subLbl = "ST Actifs";

    const engineBadge = playbackEngineMode === "direct"
      ? "⚡ Direct natif"
      : playbackEngineMode === "dual-av"
        ? "⚡ Vidéo directe + Audio HD"
        : playbackEngineMode === "fmp4"
          ? "⚡ Flux continu"
          : "HLS";
    const parts = [engineBadge, audioLbl, subLbl].filter(Boolean);
    nfSubline.textContent = parts.join(" • ");

    if (avLiveStatus) {
      const linesTxt = state.cues.length ? ` (${state.cues.length} lignes)` : (state.selectedSubUrl ? " (chargement…)" : "");
      const voiceTxt = state.voiceStActive ? "Voix ON" : "Voix OFF";
      avLiveStatus.textContent = [
        audioLbl ? `Audio : ${audioLbl}` : "Audio : piste par défaut",
        `Sous-titres : ${state.selectedSubUrl ? (state.selectedSubLabel || "Actifs") + linesTxt : "Désactivés"}`,
        voiceTxt
      ].join(" • ");
    }
  }

  function evaluateSubtitlesNow(allowSpeak = false) {
    if (!state.cues.length || !state.selectedSubUrl) {
      if (!subBanner.classList.contains("hidden")) subBanner.classList.add("hidden");
      return;
    }
    const baseTime = (state.selectedSubIsEmbedded && !state.embeddedSubsAbsolute)
      ? (Number.isFinite(videoEl.currentTime) ? videoEl.currentTime : 0)
      : realCurrentTime();
    const tVis = baseTime + (state.subOffset || 0);
    const idx = findCueIndex(tVis);
    if (idx === -1) {
      if (!subBanner.classList.contains("hidden")) subBanner.classList.add("hidden");
    } else {
      const cue = state.cues[idx];
      if (!inNativeAppleFullscreen) {
        if (subBanner.textContent !== cue.text) subBanner.textContent = cue.text;
        if (subBanner.classList.contains("hidden")) subBanner.classList.remove("hidden");
      }
    }
    if (allowSpeak && state.voiceStActive && !videoEl.paused && !inNativeAppleFullscreen) {
      if (Date.now() < resumeSpeakGateUntil) return;
      const isNeural = (state.settings.mode || "neural") === "neural";
      // Pré-bufférisation continue des 4 prochaines répliques en Web Audio -> 0 ms de latence !
      if (isNeural) prefetchUpcomingTtsAtTime(tVis);
      // En mode neural Web Audio, source.start(0) est instantané (30ms) ; en aria-live VoiceOver, pré-amorce 150ms
      const voIdx = findCueIndex(tVis + (isNeural ? 0.03 : 0.15));
      if (voIdx === -1) return;
      const voCue = state.cues[voIdx];
      const cueKey = `${Math.round(voCue.start * 5)}|${voCue.text}`;
      if (lastSpokenCueKey !== cueKey) {
        if (speakLine(voCue.text)) {
          lastSpokenCueKey = cueKey;
          state.lastSpokenIdx = voIdx;
          if (isNeural) prefetchUpcomingTtsFromIndex(voIdx + 1);
        }
      }
    }
  }

  function resolvePreferredSubTrack() {
    // Respecte strictement le choix utilisateur lors d'un seek ou changement de session
    const pref = state.userSubPref;
    if (pref === "off") return null;

    if (pref && typeof pref === "object") {
      if (pref.kind === "embedded") {
        const hit = state.embeddedSubs.find(s => s.index === pref.index);
        if (hit) return { url: hit.fullUrl, isEmbedded: true, label: hit.label };
      }
      if (pref.kind === "external") {
        const hit = state.currentSubtitles.find(s => s.url === pref.url);
        if (hit) return { url: hit.url, isEmbedded: false, label: isFrenchLang(hit.lang) ? "Français (Externe)" : (hit.lang || "Externe") };
      }
    }

    // Mode auto : priorité absolue au Français COMPLET (jamais Forcé/Panneaux s'il existe une piste complète !)
    const bestMkv = state.embeddedSubs.find(s => s.isFrench && !s.isForced)
      || state.embeddedSubs.find(s => s.isFrench)
      || state.embeddedSubs[0];
    if (bestMkv) return { url: bestMkv.fullUrl, isEmbedded: true, label: bestMkv.label };

    const bestExt = state.currentSubtitles.find(s => isFrenchLang(s.lang)) || state.currentSubtitles[0];
    if (bestExt) return { url: bestExt.url, isEmbedded: false, label: isFrenchLang(bestExt.lang) ? "Français (Externe)" : (bestExt.lang || "Externe") };

    return null;
  }

  function isFrenchAudioTrack(tr) {
    if (!tr) return false;
    return isFrenchAudioLabel(`${tr.lang || ""} ${tr.label || ""}`);
  }

  function switchAudioTrackLive(targetAudioIdx, label) {
    const prevIdx = state.selectedAudioIdx;
    state.selectedAudioIdx = targetAudioIdx;
    state.lastSpokenIdx = -1;
    stopSpeech();

    const targetMeta = state.activeAudioTracks.find(t => t.index === targetAudioIdx);
    // Si passage en VO (Japonais/Anglais...) et sous-titres en mode auto, activer les sous-titres FR complets
    if (!isFrenchAudioTrack(targetMeta) && state.userSubPref !== "off" && !state.selectedSubUrl) {
      const picked = resolvePreferredSubTrack();
      if (picked) {
        state.selectedSubUrl = picked.url;
        state.selectedSubIsEmbedded = picked.isEmbedded;
        state.selectedSubLabel = picked.label;
        loadSubtitleCues(picked.url, picked.isEmbedded);
      }
    }

    renderPlayerAvDrawer();
    updatePlayerStatusLine();
    showToast(`Audio : ${label}`);

    if (prevIdx === targetAudioIdx && currentStreamUsedRemux) return;

    const muxPos = state.muxedAudioIndices.indexOf(targetAudioIdx);

    // En mode Direct / Vidéo directe + Audio HD sur PC/Chromium : bascule audio INSTANTANÉE sans recharger la vidéo (0 écran noir !)
    if ((playbackEngineMode === "direct" || playbackEngineMode === "dual-av") && canBrowserPlayMkvDirectly() && cloudGatewayFeatures.audioStream && state.currentStreamUrl) {
      const curPos = Math.max(0, realCurrentTime());
      startDualAvEngine(state.currentStreamUrl, curPos, {
        audioIdx: targetAudioIdx,
        desiredLangMode: state.activeLangMode,
        wantAudioDesc: state.activeAdMode,
        keepDirectVideo: true
      }, activePlayGeneration);
      return;
    }

    // Sur hls.js (PC Chrome/Edge) avec multi-audio muxé, basculement instantané possible
    if (state.multiAudioMuxed && muxPos >= 0 && activeHlsInstance && activeHlsInstance.audioTracks && activeHlsInstance.audioTracks.length > 1) {
      activeHlsInstance.audioTrack = muxPos;
      return;
    }

    // Voie garantie 100 % fiable sur Safari iPadOS / iOS / macOS :
    // relance propre en single=1 avec la piste audio exacte muxée en dur (1,3s en copy-h264 sur Render v3.5.0)
    const pos = realCurrentTime();
    triedCount = 0;
    state.pendingResumeSeconds = 0;
    mkvNotice.classList.add("hidden");
    setSpinner(true, `Changement audio (${label})…`);
    playStreamAtIndex(state.activeStreamIdx, {
      audioIdx: targetAudioIdx,
      startSec: Math.max(0, Math.floor(pos)),
      forceSingleAudio: true,
      forceRemux: true,
      isExplicitSeek: true
    });
  }

  function inferWebOriginalLanguage(raw, country, language, id) {
    const r = String(raw || "").trim().toLowerCase();
    if (r && r.length >= 2 && r.length <= 3 && r !== "und") return r;
    const lid = String(id || "").toLowerCase();
    if (lid.startsWith("kitsu:") || lid.startsWith("mal:")) return "ja";
    const c = String(country || "").toLowerCase();
    const l = String(language || "").toLowerCase();
    const comb = `${l} ${c}`;
    if (comb.includes("japan") || comb.includes("japon") || c === "jp") return "ja";
    if (comb.includes("korea") || comb.includes("corée") || comb.includes("coree") || c === "kr") return "ko";
    if (comb.includes("china") || comb.includes("chine") || comb.includes("mandarin") || comb.includes("cantonese") || comb.includes("taiwan") || comb.includes("hong kong") || ["cn", "tw", "hk"].includes(c)) return "zh";
    if (comb.includes("spain") || comb.includes("espagne") || comb.includes("spanish") || comb.includes("mexico") || ["es", "mx", "ar", "co"].includes(c)) return "es";
    if (comb.includes("german") || comb.includes("allemagne") || ["de", "at"].includes(c)) return "de";
    if (comb.includes("ital") || c === "it") return "it";
    if (comb.includes("turkey") || comb.includes("turquie") || comb.includes("turkish") || c === "tr") return "tr";
    if (comb.includes("india") || comb.includes("inde") || comb.includes("hindi") || c === "in") return "hi";
    if (comb.includes("brazil") || comb.includes("brésil") || comb.includes("portug") || ["br", "pt"].includes(c)) return "pt";
    if (comb.includes("russia") || comb.includes("russie") || c === "ru") return "ru";
    if (comb.includes("thailand") || comb.includes("thaïland") || c === "th") return "th";
    if (comb.includes("france") || comb.includes("french") || comb.includes("français") || c === "fr") return "fr";
    if (comb.includes("united states") || comb.includes("usa") || comb.includes("united kingdom") || comb.includes("english") || ["us", "gb", "au", "nz", "ie"].includes(c)) return "en";
    return "";
  }
  function originalLanguageLabelWeb(iso) {
    const c = String(iso || "").trim().toLowerCase();
    const map = {
      ja: "japonaise", jpn: "japonaise",
      ko: "coréenne", kor: "coréenne",
      en: "anglaise", eng: "anglaise",
      es: "espagnole", spa: "espagnole",
      de: "allemande", deu: "allemande", ger: "allemande",
      it: "italienne", ita: "italienne",
      zh: "chinoise", zho: "chinoise", chi: "chinoise",
      fr: "française", fre: "française", fra: "française",
      pt: "portugaise", por: "portugaise",
      tr: "turque", tur: "turque",
      hi: "hindi", hin: "hindi",
      ru: "russe", rus: "russe",
      th: "thaïlandaise", tha: "thaïlandaise",
      sv: "suédoise", swe: "suédoise",
      da: "danoise", dan: "danoise",
      no: "norvégienne", nor: "norvégienne",
      pl: "polonaise", pol: "polonaise",
      nl: "néerlandaise", nld: "néerlandaise", dut: "néerlandaise",
      ar: "arabe", ara: "arabe"
    };
    return map[c] || "originale";
  }

  function streamMatchesCountryTagWeb(b, iso) {
    const c = String(iso || "").trim().toLowerCase();
    if (!c) return false;
    const patterns = {
      ja: /\b(jap|jpn|japanese|japonais|japon)\b|🇯🇵/i,
      ko: /\b(kor|korean|coréen|coreen|kr)\b|🇰🇷/i,
      en: /\b(eng|english|anglais|us|uk)\b|🇺🇸|🇬🇧/i,
      es: /\b(spa|esp|spanish|espagnol|castellano|latino)\b|🇪🇸|🇲🇽/i,
      de: /\b(ger|deu|german|allemand)\b|🇩🇪/i,
      it: /\b(ita|italian|italien)\b|🇮🇹/i,
      zh: /\b(chi|zho|chinese|chinois|mandarin|cantonese)\b|🇨🇳|🇹🇼/i,
      pt: /\b(por|pt-br|portuguese|portugais|dublado)\b|🇧🇷|🇵🇹/i,
      tr: /\b(tur|turkish|turc)\b|🇹🇷/i,
      hi: /\b(hin|hindi)\b|🇮🇳/i,
      ru: /\b(rus|russian|russe)\b|🇷🇺/i,
      th: /\b(tha|thai|thaï)\b|🇹🇭/i,
      sv: /\b(swe|swedish|suédois)\b|🇸🇪/i,
      da: /\b(dan|danish|danois)\b|🇩🇰/i,
      no: /\b(nor|norwegian|norvégien)\b|🇳🇴/i,
      pl: /\b(pol|polish|polonais)\b|🇵🇱/i,
      nl: /\b(dut|nld|dutch|néerlandais)\b|🇳🇱/i,
      ar: /\b(ara|arabic|arabe)\b/i,
      fr: /\b(vff|vfq|vfi|vf2|vf|truefrench|french|fre|fra|français|francais)\b|🇫🇷/i
    };
    const rx = patterns[c.slice(0, 2)];
    return rx ? rx.test(b) : new RegExp(`\\b${c}\\b`, "i").test(b);
  }

  function streamHasOtherForeignDubOnlyWeb(b, origIso) {
    if (b.includes("multi") || b.includes("dual") || b.includes("vostfr") || b.includes("subfr") || b.includes("subfrench")) return false;
    const orig = String(origIso || "").trim().toLowerCase();
    if (orig && streamMatchesCountryTagWeb(b, orig)) return false;
    const others = ["de", "es", "it", "ru", "pt", "pl", "tr", "hi", "zh", "ja", "ko", "en"].filter(x => x !== orig);
    return others.some(iso => {
      if (iso === "en") return Boolean(orig && orig !== "en") && /\b(eng|english|dub|dubbed)\b/i.test(b);
      return streamMatchesCountryTagWeb(b, iso);
    });
  }

  // ==================== VÉRIFICATION STRICTE ÉPISODE <-> SOURCE (KAAMELOTT & TOUTES SÉRIES) + TRI RÉACTIVITÉ WEB ====================
  function formatWebResumeBtnLabel(resumeSec, epId) {
    const se = parseEpSE(epId);
    const epTag = se ? ` • Ép. ${se.episode} • S${se.season}` : "";
    if (resumeSec >= 5) return `▶ Reprendre (${formatShortTime(resumeSec)})${epTag}`;
    return `▶ Lecture${epTag}`;
  }

  function normalizeTitleForEpMatch(str) {
    return String(str || "")
      .normalize("NFD")
      .replace(/[\u0300-\u036f]/g, "")
      .toLowerCase()
      .replace(/['’`._\-:/\\|()\[\]]+/g, " ")
      .replace(/\s+/g, " ")
      .trim();
  }

  function isFrenchOriginalWeb(iso) {
    const c = String(iso || "").trim().toLowerCase();
    return c === "fr" || c === "fre" || c === "fra" || c.startsWith("fr-");
  }

  function isCurrentContentFrenchOriginal() {
    const iso = inferWebOriginalLanguage(
      state.currentDetail?.originalLanguage || state.currentPreview?.originalLanguage,
      state.currentDetail?.country || state.currentPreview?.country,
      state.currentDetail?.language || state.currentPreview?.language,
      state.currentDetail?.id || state.currentPreview?.id
    );
    return isFrenchOriginalWeb(iso);
  }

  function extractStreamFileLine(s) {
    const bh = String(s?.behaviorHints?.filename || "").trim();
    if (bh) return bh;
    const raw = String(s?.description || s?.title || "").trim();
    if (raw) {
      const lines = raw.split(/\r?\n/).map(l => l.trim()).filter(Boolean);
      const mediaLine = lines.find(l => /\.(mkv|mp4|avi|m4v|mov|ts|webm)\b/i.test(l) || l.includes("📁") || /livre\s+[ivx1-9]|s\d{1,2}e\d{1,3}/i.test(l));
      if (mediaLine) return mediaLine;
      const fb = lines.length >= 2 ? lines[1] : lines[0];
      if (fb) return fb;
    }
    try {
      const u = String(s?.url || "").split("?")[0];
      const tail = u.split("/").pop() || "";
      if (tail) return decodeURIComponent(tail);
    } catch {}
    return String(s?.name || "");
  }

  function parseRomanOrArabicLivre(text) {
    // Cherche "Livre I..VI" ou "Livre 1..6" ou "Saison 1..6" dans le chemin fichier (en excluant les plages "Livres I a VI")
    const cleaned = String(text || "")
      .replace(/livres?\s+[ivx1-9]+\s*(?:[àa]|-|–)\s*[ivx1-9]+/gi, " ")
      .replace(/saisons?\s+\d+\s*(?:[àa]|-|–)\s*\d+/gi, " ")
      .replace(/seasons?\s+\d+\s*(?:to|-|–)\s*\d+/gi, " ");
    const mRom = cleaned.match(/\b(?:livre|book|saison|season)[\s._-]*(vi|iv|iii|ii|v|i|10|\d)\b/i);
    if (!mRom) return null;
    const tok = mRom[1].toUpperCase();
    const romanMap = { I: 1, II: 2, III: 3, IV: 4, V: 5, VI: 6, VII: 7, VIII: 8, IX: 9, X: 10 };
    if (romanMap[tok]) return romanMap[tok];
    const num = parseInt(tok, 10);
    return Number.isFinite(num) ? num : null;
  }

  function scoreStreamEpisodeMatchWeb(s, targetSeason, targetEpisode, targetTitle = "", seasonPeers = []) {
    if (targetSeason == null || targetEpisode == null) return 0;
    const fileLine = extractStreamFileLine(s);
    const leafParts = fileLine.split(/[\\/,]/).map(p => p.trim()).filter(Boolean);
    const leafName = leafParts.length ? leafParts[leafParts.length - 1] : fileLine;
    const lowFile = leafName.toLowerCase();
    let score = 0;

    // 1) Bonus / Making-of / Extras : vérifiés sur le fichier final (jamais sur le dossier intégrale "(Livres I a VI + Bonus)")
    if (/\b(bonus|aux\s+sources|making[\s._-]*of|b[eê]tisier|featurette|interview|trailer|teaser|bande[\s._-]*annonce|extras?|addendum)\b/i.test(leafName)) {
      score -= 1400;
    }
    // Compilations « Tome » (y compris collé : "S01tome2", "Tome 1", "tome_3") et multi-épisodes
    if (/(?:^|[^a-z])tome[\s._-]*\d+\b/i.test(fileLine)) {
      score -= 1600;
    }
    if (/s0*\d{1,2}e0*\d{1,3}\s*[-–]\s*e?0*\d{1,3}\b/i.test(leafName)) {
      score -= 1400;
    }

    // 2) Vérification explicite Livre / Saison (ex. Kaamelott Livre III / Livre 5 / Livre 6 -> rejet STRICT pour Saison 1 !)
    const livreNum = parseRomanOrArabicLivre(leafName) ?? parseRomanOrArabicLivre(fileLine);
    if (livreNum != null && livreNum !== targetSeason) {
      score -= 2000;
    }

    // 3) Vérification explicite SxxEyyy / 1x01 sur le fichier final puis sur la ligne complète
    const seMatch = leafName.match(/(?:^|[^a-z0-9])s0*(\d{1,2})[\s._-]*e0*(\d{1,3})(?:[^0-9]|$)/i)
      || leafName.match(/(?:^|[^a-z0-9])(\d{1,2})x0*(\d{1,3})(?:[^0-9]|$)/i)
      || fileLine.match(/(?:^|[^a-z0-9])s0*(\d{1,2})[\s._-]*e0*(\d{1,3})(?:[^0-9]|$)/i)
      || fileLine.match(/(?:^|[^a-z0-9])(\d{1,2})x0*(\d{1,3})(?:[^0-9]|$)/i);
    if (seMatch) {
      const fS = parseInt(seMatch[1], 10);
      const fE = parseInt(seMatch[2], 10);
      if (fS === targetSeason && fE === targetEpisode) {
        score += 520;
      } else {
        score -= 2000;
      }
    } else {
      if (livreNum != null && livreNum === targetSeason) {
        score += 260;
      } else if (livreNum == null) {
        const strippedRanges = fileLine.replace(/s0*\d{1,2}\s*[-–àa]\s*s?0*\d{1,2}/gi, " ");
        const soloSeason = strippedRanges.match(/(?:^|[^a-z0-9])s0*(\d{1,2})(?:[^a-z0-9]|$)/i);
        if (soloSeason && parseInt(soloSeason[1], 10) !== targetSeason) {
          score -= 2000;
        }
      }
      // 4) Numéro d'épisode seul dans le nom de fichier (ex. "001 Heat.mkv", "Ep 3", "LIVRE 6 E01")
      const baseNoExt = leafName.replace(/\.[a-z0-9]{2,4}$/i, "");
      const epOnly = baseNoExt.match(/^(?:ep(?:isode)?[\s._-]*)?0*(\d{1,3})(?:[\s._-]+|$)/i)
        || baseNoExt.match(/(?:^|[\s._-])(?:ep(?:isode)?|e)[\s._-]*0*(\d{1,3})(?:[^0-9]|$)/i);
      if (epOnly) {
        const fE = parseInt(epOnly[1], 10);
        if (fE === targetEpisode) score += 240;
        else score -= 1800;
      }
    }

    // 5) Vérification par titre exact de l'épisode vs titres des autres épisodes de la même saison
    const normFile = normalizeTitleForEpMatch(leafName);
    const normTarget = normalizeTitleForEpMatch(targetTitle);
    if (normTarget && normTarget.length >= 3 && !/^episode \d+$/.test(normTarget)) {
      if (normFile.includes(normTarget)) {
        score += 360;
      } else if (Array.isArray(seasonPeers) && seasonPeers.length > 1) {
        for (const peer of seasonPeers) {
          if (Number(peer?.episode) === Number(targetEpisode)) continue;
          const pNorm = normalizeTitleForEpMatch(peer?.title || peer?.name || "");
          if (pNorm && pNorm.length >= 6 && pNorm !== normTarget && normFile.includes(pNorm)) {
            score -= 2000;
            break;
          }
        }
      }
    }

    if (lowFile.includes("director") && lowFile.includes("cut") && /tome/i.test(lowFile)) score -= 300;
    return score;
  }

  function scoreWebStreamSpeed(s, titlePrefLang) {
    const isWebFriendly = /\.(mp4|m4v|m3u8|webm)(\?|$)/i.test(s.url || "") || /\bmp4\b/i.test(s.description || s.title || "");
    const metaTxt = `${s.name || ""} ${s.description || ""} ${s.title || ""} ${s.url || ""}`;
    const allowHevc = canBrowserPlayHevc();
    const canMkv = canBrowserPlayMkvDirectly();
    const canDolby = canBrowserPlayDolbyAudio();
    const isHevcMeta = /\b(dv|dolby\s*vision|dovi|hdr10\+|10bit|10-bit|hevc|x265|h\.?265)\b/i.test(metaTxt);
    const isDolbyAudio = /\b(ac3|ac-3|eac3|e-ac-3|dd\+|ddp|dts|dts-hd|truehd|atmos)\b/i.test(metaTxt);
    const isDirectAudio = /\b(aac|opus|mp3|flac)\b/i.test(metaTxt) && !isDolbyAudio;
    let score = 0;
    // Priorité absolue #1 aux flux 100 % lisibles en Direct natif (0 % serveur, lancement < 0.6s, 0 coupure !)
    if (isWebFriendly && (allowHevc || !isHevcMeta) && (canDolby || !isDolbyAudio)) score += 260;
    else if (canMkv && isDirectAudio && (allowHevc || !isHevcMeta)) score += 210;
    else if (isWebFriendly && (allowHevc || !isHevcMeta)) score += 110;
    // Priorité massive au H.264 + AAC/Opus
    if (/\b(x264|h\.?264|avc)\b/i.test(metaTxt)) score += allowHevc ? 140 : 240;
    if (isDirectAudio) score += 85;
    if (/\b(1080p|720p)\b/i.test(metaTxt)) score += 45;
    if (titlePrefLang === "vostfr") {
      if (/\b(multi|dual|vostfr|subfrench|subfr|jap|jpn)\b/i.test(metaTxt)) score += 70;
      else if (/\b(vff|vfq|truefrench|french|vf)\b/i.test(metaTxt)) score -= 25;
    } else if (titlePrefLang === "ad") {
      score += scoreAdCandidateStream(s);
    } else {
      if (/\b(multi|vff|vfq|truefrench|french|vf|🇫🇷)\b/i.test(metaTxt)) score += 35;
    }
    if (/\b(2160p|4k|uhd)\b/i.test(metaTxt)) score -= allowHevc ? 80 : 220;
    if (/\b(remux|bdremux|bluray\s*remux)\b/i.test(metaTxt)) score -= 120;
    if (isHevcMeta) {
      score -= allowHevc ? 55 : 440;
    }
    if (isDolbyAudio && !canDolby) score -= 75;
    const sizeMatch = metaTxt.match(/(\d+(?:[.,]\d+)?)\s*(GB|Go|MB|Mo)\b/i);
    if (sizeMatch) {
      const val = parseFloat(sizeMatch[1].replace(",", "."));
      const gb = /gb|go/i.test(sizeMatch[2]) ? val : (val / 1024);
      if (gb > 0 && gb <= 4.5) score += 35;
      else if (gb > 12) score -= 75;
      else if (gb > 7) score -= 30;
    }
    return score;
  }

  function prepareWebStreamsForEpisode(rawStreams, targetSeason, targetEpisode, targetTitle, seasonPeers, titlePrefLang, mediaCtx = null) {
    if (!Array.isArray(rawStreams) || !rawStreams.length) return [];
    const safeStreams = rawStreams.filter(s => isSafeDirectStream(s, false));
    if (!safeStreams.length) return [];
    const nonQuarantined = safeStreams.filter(s => !isWebStreamQuarantined(s.url));
    const workingInput = nonQuarantined.length ? nonQuarantined : safeStreams;
    const wantMode = titlePrefLang === "vostfr" ? "vostfr" : "vf";
    const adaptOn = state.settings.adaptToScreen !== false;
    const hideIncompat = adaptOn && state.settings.hideIncompatibleQuality !== false;
    const annotated = workingInput.map((st, origIdx) => {
      const contentScore = scoreStreamContentMatchWeb(st, mediaCtx);
      const rawEpScore = scoreStreamEpisodeMatchWeb(st, targetSeason, targetEpisode, targetTitle, seasonPeers);
      const epScore = (contentScore <= -1500 || rawEpScore <= -1500) ? Math.min(contentScore, rawEpScore) : (contentScore + rawEpScore);
      const speedScore = scoreWebStreamSpeed(st, titlePrefLang);
      const q = analyzeStreamQualityWeb(st);
      const b = `${st?.name || ""} ${st?.title || ""} ${st?.description || ""} ${st?.behaviorHints?.filename || ""}`.toLowerCase();
      const isMulti = b.includes("multi") || b.includes("dual");
      const isFrTag = b.includes("truefrench") || b.includes("french") || b.includes("français") || b.includes("🇫🇷") || /\b(vff|vfq|vfi|vf|fre|fra|fr)\b/.test(b);
      const isVostfrTag = b.includes("vostfr") || b.includes("subfr") || b.includes("subfrench") || /\bstfr\b/.test(b);
      const matchesPrefLang = wantMode === "vostfr"
        ? (isMulti || isVostfrTag || !isFrTag)
        : (isMulti || isFrTag);
      const isCompatible = !q.incompatibleReason;
      return { st, origIdx, epScore, speedScore, matchesPrefLang, isCompatible };
    });
    const hasVerifiedMatch = annotated.some(x => x.epScore >= 100);
    const hasCleanMatch = annotated.some(x => x.epScore >= 0);
    const nonMismatch = annotated.filter(x => x.epScore > -500);
    let pool = annotated;
    if (hasVerifiedMatch) {
      pool = annotated.filter(x => x.epScore > -300);
    } else if (hasCleanMatch) {
      pool = nonMismatch;
    } else if (nonMismatch.length > 0) {
      pool = nonMismatch;
    }
    if (!pool.length) pool = annotated;
    // Si l'écran est bridé (ex. 1080p SDR) et l'option de masquage est active : écarter 4K/HDR/DV s'il existe au moins 1 source compatible !
    if (hideIncompat) {
      const compatPool = pool.filter(x => x.isCompatible);
      if (compatPool.length > 0) pool = compatPool;
    }
    pool.sort((a, b) => {
      // 1) Correspondance stricte épisode
      const epBucketA = a.epScore >= 100 ? 2 : (a.epScore >= 0 ? 1 : 0);
      const epBucketB = b.epScore >= 100 ? 2 : (b.epScore >= 0 ? 1 : 0);
      if (epBucketB !== epBucketA) return epBucketB - epBucketA;
      // 2) Adaptation écran : sources compatibles avant les sources 4K / HDR / Dolby Vision incompatibles (qui passent en fin de liste !)
      if (adaptOn && a.isCompatible !== b.isCompatible) return a.isCompatible ? -1 : 1;
      // 3) Langue audio préférée en premier (VF ou VOSTFR) !
      if (a.matchesPrefLang !== b.matchesPrefLang) return a.matchesPrefLang ? -1 : 1;
      // 4) Réactivité Direct Play CDN / qualité adaptée
      const totA = a.speedScore + Math.min(a.epScore, 200) * 0.25;
      const totB = b.speedScore + Math.min(b.epScore, 200) * 0.25;
      if (totB !== totA) return totB - totA;
      return a.origIdx - b.origIdx;
    });
    return pool.map(x => x.st);
  }

  function selectWebStreamForLanguage(streams, subs, mode, origIso) {
    const orig = String(origIso || "").trim().toLowerCase();
    const voName = originalLanguageLabelWeb(orig);
    if (!streams || !streams.length) {
      return {
        streamIndex: 0,
        hasVf: false,
        hasVostfr: false,
        matchedRequested: false,
        unavailableMessage: orig === "fr"
          ? "Aucun flux VF n'a pu être trouvé pour ce contenu."
          : `Aucun flux VF ni VOSTFR (VO ${voName} sous-titrée français) n'a pu être trouvé pour ce contenu.`
      };
    }
    const hasExtFrSubs = (subs || []).some(s => isFrenchLang(s.lang));
    const blob = s => `${s?.name || ""} ${s?.title || ""} ${s?.description || ""} ${s?.behaviorHints?.filename || ""}`.toLowerCase();
    const isMulti = b => b.includes("multi") || b.includes("dual");
    const isExplicitVostfr = b => b.includes("vostfr") || b.includes("subfr") || b.includes("subfrench") || /\bstfr\b/.test(b);
    const hasFrenchTag = b => b.includes("truefrench") || b.includes("french") || b.includes("français") || b.includes("francais") || b.includes("🇫🇷") || /\b(vff|vfq|vfi|vf2|vfb|vf|fre|fra|fr)\b/.test(b);
    const isVfAudio = b => {
      if (isExplicitVostfr(b) && !isMulti(b) && !/\b(vff|vfq|vfi|truefrench|vf)\b/.test(b)) return false;
      if (isMulti(b) || hasFrenchTag(b)) return true;
      return orig === "fr" && !streamHasOtherForeignDubOnlyWeb(b, "fr");
    };
    const isVfOnly = b => isVfAudio(b) && !isMulti(b) && !isExplicitVostfr(b) && orig !== "fr" && !streamMatchesCountryTagWeb(b, orig);
    const isValidVostfr = b => {
      if (orig === "fr") return isVfAudio(b);
      if (streamHasOtherForeignDubOnlyWeb(b, orig)) return false;
      if (isExplicitVostfr(b) || isMulti(b)) return true;
      if (hasExtFrSubs && !isVfOnly(b)) return true;
      return false;
    };

    const allowHevc = canBrowserPlayHevc();
    const canMkv = canBrowserPlayMkvDirectly();
    const canDolby = canBrowserPlayDolbyAudio();
    const scoredVf = [];
    const scoredVostfr = [];
    streams.forEach((st, idx) => {
      const b = blob(st);
      const u = String(st?.url || "");
      const isDirectCont = /\.(mp4|m4v|m3u8|webm)(\?|$)/i.test(u) || /\bmp4\b/i.test(b);
      const isDirectMkv = canMkv && !/\b\.?avi\b/i.test(b) && !/\.avi(\?|$)/i.test(u);
      const isHevc = /\b(dv|dolby\s*vision|dovi|hdr10\+|10bit|10-bit|hevc|x265|h\.?265)\b/i.test(b);
      const isBrowserUnsupportedAudio = /\b(dts|dts[\s._-]?hd|dts[\s._-]?x|truehd|true[\s._-]?hd|mlp|lpcm)\b/i.test(b);
      const isDolbyAc3 = /\b(ac3|ac-3|eac3|e-ac-3|dd\+|ddp|dd5|atmos)\b/i.test(b);
      const isDirectAudio = /\b(aac|opus|mp3|flac)\b/i.test(b) && !isBrowserUnsupportedAudio && !isDolbyAc3;
      const isHeavy4k = /\b(2160p|4k|uhd|remux|bdremux)\b/i.test(b);
      const audioDirectOk = !isBrowserUnsupportedAudio && ((canDolby && isDirectCont) || !isDolbyAc3);
      // Priorité majeure aux sources 100 % Direct-Play CDN (0 % serveur, lancement < 0,6s, 100 % son garanti !)
      let webDirectBonus = Math.max(0, 24 - idx * 2);
      if (isAppleSafariBrowser() && isDirectCont) {
        // Sur Safari iPhone/iPad/Mac sans passerelle MKV, prioriser MASSIVEMENT les flux MP4/M4V/M3U8 lisibles nativement !
        webDirectBonus += 420;
      }
      if ((isDirectCont || isDirectMkv) && (allowHevc || !isHevc) && audioDirectOk && !isHeavy4k) {
        webDirectBonus += 150;
      }
      if (isDirectAudio) webDirectBonus += 65;
      if (/\b(x264|h\.?264|avc)\b/i.test(b)) webDirectBonus += 45;
      if (isBrowserUnsupportedAudio) webDirectBonus -= 180;
      else if (isDolbyAc3 && !(canDolby && isDirectCont)) webDirectBonus -= 105;
      if (isHevc && !allowHevc) webDirectBonus -= 220;
      if (isHeavy4k) webDirectBonus -= 65;

      if (isVfAudio(b)) {
        let sc = webDirectBonus;
        if (b.includes("vff") || b.includes("truefrench")) sc += 45;
        if (isMulti(b)) sc += 30;
        if (hasFrenchTag(b)) sc += 25;
        if (b.includes("vfq")) sc -= 5;
        scoredVf.push({ idx, sc });
      }
      if (isValidVostfr(b)) {
        let sc = webDirectBonus;
        if (orig && streamMatchesCountryTagWeb(b, orig)) sc += 55;
        if (isMulti(b)) sc += 35;
        if (isExplicitVostfr(b)) sc += 45;
        if (hasExtFrSubs && !isVfOnly(b)) sc += 20;
        if (orig && orig !== "en" && /\b(eng|english)\b/.test(b) && !isMulti(b) && !streamMatchesCountryTagWeb(b, orig)) sc -= 35;
        scoredVostfr.push({ idx, sc });
      }
    });
    scoredVf.sort((a, b) => b.sc - a.sc);
    scoredVostfr.sort((a, b) => b.sc - a.sc);

    const hasVf = scoredVf.length > 0;
    const hasVostfr = scoredVostfr.length > 0;
    if (!hasVf && !hasVostfr) {
      return {
        streamIndex: 0,
        hasVf: false,
        hasVostfr: false,
        matchedRequested: false,
        unavailableMessage: orig === "fr"
          ? "Aucun flux en version française (VF) n'a pu être trouvé parmi les sources disponibles."
          : `Aucun flux VF ni VOSTFR (VO ${voName} sous-titrée français) n'a pu être trouvé parmi les sources disponibles.`
      };
    }
    if (mode === "vostfr") {
      if (hasVostfr) return { streamIndex: scoredVostfr[0].idx, hasVf, hasVostfr: true, matchedRequested: true, unavailableMessage: null };
      return { streamIndex: scoredVf[0].idx, hasVf: true, hasVostfr: false, matchedRequested: false, unavailableMessage: null };
    }
    if (hasVf) return { streamIndex: scoredVf[0].idx, hasVf: true, hasVostfr, matchedRequested: true, unavailableMessage: null };
    return { streamIndex: scoredVostfr[0].idx, hasVf: false, hasVostfr: true, matchedRequested: false, unavailableMessage: null };
  }

  function pickNextCompatibleWebStreamIndex(failedSet, desiredMode, wantAd) {
    const list = state.activeStreams || [];
    if (list.length <= 1) return -1;
    const remainingIndices = [];
    for (let i = 0; i < list.length; i++) {
      if (!failedSet.has(i)) remainingIndices.push(i);
    }
    if (!remainingIndices.length) return -1;
    if (wantAd) {
      const adRanked = remainingIndices
        .map(i => ({ i, sc: scoreAdCandidateStream(list[i]) }))
        .filter(x => x.sc > 0)
        .sort((a, b) => b.sc - a.sc);
      if (adRanked.length) return adRanked[0].i;
    }
    const orig = inferWebOriginalLanguage(
      state.currentDetail?.originalLanguage || state.currentPreview?.originalLanguage,
      state.currentDetail?.country || state.currentPreview?.country,
      state.currentDetail?.language || state.currentPreview?.language,
      state.currentPreview?.id
    );
    // Sur Safari sans passerelle active, privilégier d'abord les flux MP4/M4V/M3U8 natifs avant de tenter d'autres MKV !
    const preferDirectSafari = isAppleSafariBrowser() && !getHealthyGateway();
    const candidateIndices = preferDirectSafari
      ? (() => {
          const direct = remainingIndices.filter(i => /\.(mp4|m4v|m3u8)(\?|$)/i.test(list[i]?.url || "") || /\bmp4\b/i.test(`${list[i]?.name || ""} ${list[i]?.title || ""} ${list[i]?.description || ""}`));
          return direct.length ? direct : remainingIndices;
        })()
      : remainingIndices;
    const mapped = candidateIndices.map(i => list[i]);
    const sel = selectWebStreamForLanguage(mapped, state.currentSubtitles || [], desiredMode === "ad" ? "vf" : (desiredMode || "vf"), orig);
    if (sel.matchedRequested && candidateIndices[sel.streamIndex] != null) {
      return candidateIndices[sel.streamIndex];
    }
    if (!sel.unavailableMessage && candidateIndices[sel.streamIndex] != null) {
      return candidateIndices[sel.streamIndex];
    }
    return -1;
  }

  function findAlternativeWebStreamForMode(mode) {
    const list = state.activeStreams || [];
    if (list.length <= 1) return -1;
    const orig = inferWebOriginalLanguage(
      state.currentDetail?.originalLanguage || state.currentPreview?.originalLanguage,
      state.currentDetail?.country || state.currentPreview?.country,
      state.currentDetail?.language || state.currentPreview?.language,
      state.currentPreview?.id
    );
    const others = list.map((_, i) => i).filter(i => i !== state.activeStreamIdx);
    const mapped = others.map(i => list[i]);
    const sel = selectWebStreamForLanguage(mapped, state.currentSubtitles || [], mode, orig);
    if (!sel.matchedRequested) return -1;
    return others[sel.streamIndex] ?? -1;
  }
  function isFrenchAudioLabel(label) {
    const l = String(label || "").toLowerCase();
    return /\b(fr|fre|fra|vf|vff|vfq|vfi|truefrench|french|français|francais)\b/.test(l) || l.includes("français") || l.includes("french");
  }
  function isCommentaryAudioLabel(label) {
    const l = String(label || "").toLowerCase();
    return l.includes("comment") || l.includes("director") || l.includes("réalisateur");
  }
  function isEnglishAudioLabel(label) {
    const l = String(label || "").toLowerCase();
    return /\b(en|eng|english|anglais)\b/.test(l) || l.includes("english") || l.includes("anglais");
  }
  function isAsianOriginalAudioLabel(label) {
    const l = String(label || "").toLowerCase();
    return /\b(ja|jp|jpn|jap|ko|kor|zh|zho|chi)\b/.test(l) || l.includes("japan") || l.includes("japon") || l.includes("korean") || l.includes("coréen") || l.includes("chinois");
  }
  function matchesIsoAudioLabel(iso, label) {
    const c = String(iso || "").toLowerCase();
    const l = String(label || "").toLowerCase();
    if (!c) return false;
    if (c === "ja" || c === "jpn") return /\b(ja|jp|jpn|jap)\b/.test(l) || l.includes("japan") || l.includes("japon");
    if (c === "ko" || c === "kor") return /\b(ko|kor)\b/.test(l) || l.includes("korean") || l.includes("coréen");
    if (c === "zh" || c === "zho") return /\b(zh|zho|chi)\b/.test(l) || l.includes("chinois") || l.includes("chinese");
    if (c === "es" || c === "spa") return /\b(es|spa)\b/.test(l) || l.includes("spanish") || l.includes("espagnol");
    if (c === "de" || c === "deu") return /\b(de|deu|ger)\b/.test(l) || l.includes("german") || l.includes("allemand");
    if (c === "it" || c === "ita") return /\b(it|ita)\b/.test(l) || l.includes("italian") || l.includes("italien");
    if (c === "pt" || c === "por") return /\b(pt|por)\b/.test(l) || l.includes("portug");
    if (c === "ru" || c === "rus") return /\b(ru|rus)\b/.test(l) || l.includes("russian") || l.includes("russe");
    if (c === "tr" || c === "tur") return /\b(tr|tur)\b/.test(l) || l.includes("turk") || l.includes("turc");
    if (c === "hi" || c === "hin") return /\b(hi|hin)\b/.test(l) || l.includes("hindi");
    if (c === "fr" || c === "fre" || c === "fra") return isFrenchAudioLabel(l);
    if (c === "en" || c === "eng") return isEnglishAudioLabel(l);
    return l.includes(c);
  }
  function isAudioDescTrack(tr) {
    if (!tr) return false;
    if (tr.isAudioDesc) return true;
    const txt = `${tr.label || ""} ${tr.title || ""}`.toLowerCase();
    return /(?:\b(?:ad|audiodescription|audio[\s._-]*description|audio[\s._-]*desc|descriptive|dvs|malvoyant|visual(?:ly)?[\s._-]*impaired|avec[\s._-]*description)\b|\[\s*ad\s*\]|\(\s*ad\s*\))/i.test(txt);
  }
  function pickBestFrenchWebAudio(tracks, wantAd = false) {
    const frList = (tracks || []).filter(t => (t.isFrench || isFrenchAudioLabel(t.label)) && !isCommentaryAudioLabel(t.label));
    if (wantAd) {
      return frList.find(t => isAudioDescTrack(t)) || null;
    }
    const nonAd = frList.filter(t => !isAudioDescTrack(t));
    const pool = nonAd.length ? nonAd : frList;
    return pool.find(t => /vff|truefrench/i.test(t.label || ""))
      || pool.find(t => !/vfq/i.test(t.label || ""))
      || pool[0]
      || (tracks || []).find(t => isFrenchAudioLabel(t.label) && !isAudioDescTrack(t))
      || (tracks || []).find(t => isFrenchAudioLabel(t.label))
      || null;
  }
  function pickTrueVoAudioTrack(tracks) {
    const clean = (tracks || []).filter(t => !isCommentaryAudioLabel(t.label) && !isAudioDescTrack(t));
    const pool = clean.length ? clean : (tracks || []).filter(t => !isCommentaryAudioLabel(t.label));
    const finalPool = pool.length ? pool : (tracks || []);
    const origLang = inferWebOriginalLanguage(state.currentPreview?.originalLanguage, state.currentPreview?.country, state.currentPreview?.language, state.currentPreview?.id);
    const isAnim = state.currentPreview?.type === "anime"
      || String(state.currentPreview?.id || "").toLowerCase().startsWith("kitsu:")
      || (state.currentPreview?.genres || []).some(g => String(g).toLowerCase().includes("anim"));
    if (origLang === "fr") return pickBestFrenchWebAudio(tracks, false) || finalPool[0] || null;
    if (origLang) {
      const exact = finalPool.find(t => matchesIsoAudioLabel(origLang, t.label));
      if (exact) return exact;
    }
    const asian = finalPool.find(t => isAsianOriginalAudioLabel(t.label));
    if (asian && (isAnim || !origLang)) return asian;
    if (origLang !== "en") {
      const nonEn = finalPool.find(t => !isFrenchAudioLabel(t.label) && !isEnglishAudioLabel(t.label));
      if (nonEn) return nonEn;
    }
    return finalPool.find(t => !isFrenchAudioLabel(t.label)) || null;
  }
  function updateLangToggleButton() {
    const btn = document.getElementById("btn-player-lang-toggle");
    const lbl = document.getElementById("btn-player-lang-label");
    const isVostfr = (state.activeLangMode || "vf") === "vostfr";
    if (lbl) lbl.textContent = isVostfr ? "VOSTFR" : "VF";
    if (btn) btn.classList.toggle("is-active", isVostfr);
  }
  function updateAdToggleButton() {
    const btn = document.getElementById("btn-player-ad-toggle");
    const lbl = document.getElementById("btn-player-ad-label");
    const avAd = document.getElementById("av-ad-toggle");
    const on = Boolean(state.activeAdMode);
    if (lbl) lbl.textContent = state.isSearchingAd ? "AD : …" : (on ? "AD : ON" : "AD : OFF");
    if (btn) {
      btn.style.background = on ? "rgba(37, 99, 235, 0.9)" : (state.isSearchingAd ? "rgba(217, 119, 6, 0.85)" : "");
      btn.setAttribute("aria-pressed", on ? "true" : "false");
    }
    if (avAd) avAd.checked = on;
  }
  function scoreAdCandidateStream(st) {
    const txt = `${st?.name || ""} ${st?.description || ""} ${st?.title || ""} ${st?.behaviorHints?.filename || ""}`;
    let s = 0;
    if (/(?:\b(?:ad|audiodescription|audio[\s._-]*description)\b|\[\s*ad\s*\])/i.test(txt)) s += 200;
    if (/\b(nf|netflix|dsnp|disney|amzn|amazon|atvp|appletv|web-dl|webdl)\b/i.test(txt)) s += 70;
    if (/\b(multi|vff|truefrench|french|vf)\b/i.test(txt)) s += 45;
    if (/\b(1080p|720p)\b/i.test(txt)) s += 20;
    if (/\b(2160p|4k|remux)\b/i.test(txt)) s -= 15;
    if (/\b(vostfr|subfrench)\b/i.test(txt) && !/\bmulti\b/i.test(txt)) s -= 40;
    return s;
  }
  async function activateAudioDescription(allowAutoScan = true) {
    if (state.isSearchingAd) return;
    state.activeAdMode = true;
    state.activeLangMode = "vf";
    saveTitleAdPref(state.currentPreview, true);
    saveTitleLangPref(state.currentPreview, "vf");
    updateLangToggleButton();
    updateAdToggleButton();

    // Couper les sous-titres + Voix ST (l'audiodescription est déjà en français parlé !)
    clearEmbeddedSubTimers();
    state.userSubPref = "off";
    state.selectedSubUrl = null;
    state.selectedSubIsEmbedded = false;
    state.selectedSubLabel = "";
    state.cues = [];
    subBanner.classList.add("hidden");
    syncNativeVttTrack();
    stopSpeech();

    // 1) Vérifier si la source actuelle possède déjà une piste Audiodescription FR
    const adTrack = pickBestFrenchWebAudio(state.activeAudioTracks || [], true);
    if (adTrack) {
      if (adTrack.index !== state.selectedAudioIdx) {
        switchAudioTrackLive(adTrack.index, adTrack.label);
      }
      renderPlayerAvDrawer();
      showToast(`Audiodescription FR activée — ${adTrack.label}`);
      return;
    }

  // ==================== SCANNER AUDIODESCRIPTION DIRECT CÔTÉ NAVIGATEUR (0 SERVEUR CLOUD, ILLIMITÉ) ====================
  const directAdScanCache = new Map();
  const DIRECT_AD_RE = /(?:\baudiodesc\w*|\baudio[\s._-]*desc\w*|\bdescription[\s._-]*audio|\bvisual[\s._-]*impair\w*|\bmalvoyant\w*|\bnon[\s._-]*voyant\w*|\bdvs\b|\bvf[\s._-]*ad\b|\bfrench[\s._-]*ad\b|\bfr[\s._-]*ad\b|\bad[\s._-]*(?:fr|vf|vff|fre|fra)\b|\(ad\)|\[ad\]|\b-\s*ad\b|\bad\s*-)/i;
  const DIRECT_FR_RE = /(?:\bfr\b|\bfre\b|\bfra\b|\bfrench\b|\bfran[cç]ais\b|\bvf\b|\bvff\b|\bvfi\b|\bvfb\b|\btruefrench\b|\bquebec\b|\bvq\b)/i;

  function _readEbmlIdJs(u8, st, end) {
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

  function _readEbmlSizeJs(u8, st, end) {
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

  function _scanEbmlFrenchAdJs(u8) {
    let tracksPos = -1;
    for (let i = 0; i + 4 < u8.length; i++) {
      if (u8[i] === 0x16 && u8[i + 1] === 0x54 && u8[i + 2] === 0xAE && u8[i + 3] === 0x6B) {
        tracksPos = i + 4;
        break;
      }
    }
    if (tracksPos < 0) return null;
    const st = { p: tracksPos };
    const tracksSize = _readEbmlSizeJs(u8, st, u8.length);
    if (tracksSize < 0) return null;
    const tracksEnd = Math.min(u8.length, st.p + tracksSize);
    const dec = new TextDecoder("utf-8", { fatal: false });
    let audioIdx = 0;
    while (st.p < tracksEnd) {
      const id = _readEbmlIdJs(u8, st, tracksEnd);
      if (id < 0) break;
      const sz = _readEbmlSizeJs(u8, st, tracksEnd);
      if (sz < 0) break;
      const childEnd = Math.min(tracksEnd, st.p + sz);
      if (id === 0xAE) {
        let trackType = 0, lang = "", name = "", visualImpaired = false;
        const tc = { p: st.p };
        while (tc.p < childEnd) {
          const cid = _readEbmlIdJs(u8, tc, childEnd);
          if (cid < 0) break;
          const csz = _readEbmlSizeJs(u8, tc, childEnd);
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
          const meta = `${lang} ${name}`;
          if (DIRECT_FR_RE.test(meta) && (visualImpaired || DIRECT_AD_RE.test(name))) {
            return { audioIndex: audioIdx, label: name || "Français (AD)" };
          }
          audioIdx++;
        }
      }
      st.p = childEnd;
    }
    return null;
  }

  function _scanMp4FrenchAdJs(u8) {
    let ascii = "";
    const step = 16384;
    for (let i = 0; i < u8.length; i += step) {
      ascii += String.fromCharCode.apply(null, u8.subarray(i, Math.min(u8.length, i + step)));
    }
    let idx = ascii.indexOf("trak");
    let audioIdx = 0;
    while (idx >= 0) {
      const next = ascii.indexOf("trak", idx + 4);
      const end = next > 0 ? Math.min(next, idx + 8192) : Math.min(ascii.length, idx + 8192);
      const chunk = ascii.slice(idx, end);
      if (chunk.includes("soun")) {
        if ((DIRECT_AD_RE.test(chunk) || /describes-video/i.test(chunk)) && DIRECT_FR_RE.test(chunk)) {
          return { audioIndex: audioIdx, label: "Français (AD)" };
        }
        audioIdx++;
      }
      idx = ascii.indexOf("trak", idx + 4);
    }
    return null;
  }

  async function probeSingleUrlForFrenchAdDirect(url) {
    if (!url) return null;
    if (directAdScanCache.has(url)) return directAdScanCache.get(url);
    const ctrl = new AbortController();
    const t = setTimeout(() => { try { ctrl.abort(); } catch {} }, 5000);
    try {
      const resp = await fetch(url, {
        headers: { Range: "bytes=0-262143" },
        signal: ctrl.signal,
        cache: "no-store"
      });
      clearTimeout(t);
      if (!resp.ok) return null;
      const buf = await resp.arrayBuffer();
      const u8 = new Uint8Array(buf);
      if (u8.length < 64) return null;
      const hit = (u8[0] === 0x1A && u8[1] === 0x45 && u8[2] === 0xDF && u8[3] === 0xA3)
        ? _scanEbmlFrenchAdJs(u8)
        : _scanMp4FrenchAdJs(u8);
      directAdScanCache.set(url, hit || null);
      return hit || null;
    } catch {
      clearTimeout(t);
      return null;
    }
  }

  function prewarmDirectAdScan(urls) {
    (urls || []).slice(0, 6).forEach((u) => {
      if (!directAdScanCache.has(u)) probeSingleUrlForFrenchAdDirect(u).catch(() => {});
    });
  }

  async function scanStreamsForFrenchAdDirect(urls) {
    const list = (urls || []).slice(0, 14);
    if (!list.length) return null;
    for (let i = 0; i < list.length; i++) {
      const cached = directAdScanCache.get(list[i]);
      if (cached) return { ok: true, found: true, streamIndex: i, audioIndex: cached.audioIndex, label: cached.label };
    }
    const results = await Promise.all(list.map(async (u, idx) => {
      const hit = await probeSingleUrlForFrenchAdDirect(u);
      return hit ? { streamIndex: idx, audioIndex: hit.audioIndex, label: hit.label } : null;
    }));
    const first = results.find(Boolean);
    return first ? Object.assign({ ok: true, found: true }, first) : null;
  }

    if (!allowAutoScan) return;
    const gw = getHealthyGateway();
    const list = state.activeStreams || [];
    if (!list.length) {
      state.activeAdMode = false;
      saveTitleAdPref(state.currentPreview, false);
      updateAdToggleButton();
      showToast("Aucune source disponible pour l'audiodescription");
      return;
    }

    // 2) Sondage automatique en parallèle (100 % DIRECT côté navigateur d'abord = 0 octet cloud, puis repli passerelle si besoin)
    const indexed = list
      .map((st, idx) => ({ idx, url: st.url, score: scoreAdCandidateStream(st) }))
      .filter(x => x.url && /^https?:\/\//i.test(x.url))
      .sort((a, b) => b.score - a.score)
      .slice(0, 14);

    if (!indexed.length) {
      state.activeAdMode = false;
      saveTitleAdPref(state.currentPreview, false);
      updateAdToggleButton();
      showToast("Aucune source compatible pour l'audiodescription");
      return;
    }

    state.isSearchingAd = true;
    updateAdToggleButton();
    showToast(`Recherche directe Audiodescription FR (${indexed.length} sources)…`, 6000);
    const myPlayGen = activePlayGeneration;
    try {
      let res = await scanStreamsForFrenchAdDirect(indexed.map(x => x.url));
      const adGw = getEdgeGateway() || gw;
      if ((!res || !res.found) && adGw) {
        try {
          const resp = await fetch(`${adGw}/hls/find-ad`, {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ urls: indexed.map(x => x.url), lang: "fr" })
          });
          if (resp.ok) res = await resp.json().catch(() => ({}));
        } catch {}
      }
      state.isSearchingAd = false;
      if (playerOverlay.classList.contains("hidden") || myPlayGen !== activePlayGeneration) {
        updateAdToggleButton();
        return;
      }
      if (res && res.ok && res.found && typeof res.streamIndex === "number" && indexed[res.streamIndex]) {
        const winningStreamIdx = indexed[res.streamIndex].idx;
        const pos = Math.max(0, Math.floor(realCurrentTime()));
        updateAdToggleButton();
        showToast(`Audiodescription FR trouvée (source #${winningStreamIdx + 1}) — bascule…`, 3500);
        triedCount = 0;
        playStreamAtIndex(winningStreamIdx, {
          audioIdx: res.audioIndex,
          startSec: pos,
          forceRemux: Boolean(getHealthyGateway()),
          forceSingleAudio: true,
          isExplicitSeek: true,
          desiredLangMode: "vf",
          wantAudioDesc: true,
          _langAligned: true
        });
        return;
      }
      state.activeAdMode = false;
      saveTitleAdPref(state.currentPreview, false);
      updateAdToggleButton();
      showToast(`Aucune audiodescription FR trouvée parmi ${indexed.length} sources`, 3800);
    } catch {
      state.isSearchingAd = false;
      state.activeAdMode = false;
      saveTitleAdPref(state.currentPreview, false);
      updateAdToggleButton();
      showToast("Recherche Audiodescription indisponible", 3000);
    }
  }
  async function toggleAudioDescriptionMode(forceVal = null) {
    unlockSafariSpeech();
    const targetOn = (forceVal !== null) ? Boolean(forceVal) : !state.activeAdMode;
    if (targetOn) {
      await activateAudioDescription(true);
    } else {
      state.activeAdMode = false;
      saveTitleAdPref(state.currentPreview, false);
      updateAdToggleButton();
      // Repasser sur la VF normale (non-AD) ou le mode mémorisé
      const prefMode = getSavedTitleLangPref(state.currentPreview) || "vf";
      await applyWebLanguageMode(prefMode, true);
      showToast("Audiodescription désactivée");
    }
    scheduleHudHide();
  }
  document.getElementById("btn-player-ad-toggle")?.addEventListener("click", () => {
    toggleAudioDescriptionMode();
  });
  document.getElementById("av-ad-toggle")?.addEventListener("change", (e) => {
    toggleAudioDescriptionMode(Boolean(e.target.checked));
  });
  document.getElementById("btn-player-lang-toggle")?.addEventListener("click", () => {
    unlockSafariSpeech();
    if (state.isTrailerPlayback && state.trailerBundle) {
      const targetLang = state.trailerBundle.activeLang === "vf" ? "vo" : "vf";
      switchWebTrailerLanguage(targetLang);
      scheduleHudHide();
      return;
    }
    const nextMode = (state.activeLangMode || "vf") === "vf" ? "vostfr" : "vf";
    if (state.activeAdMode) {
      state.activeAdMode = false;
      saveTitleAdPref(state.currentPreview, false);
      updateAdToggleButton();
    }
    saveTitleLangPref(state.currentPreview, nextMode);
    applyWebLanguageMode(nextMode, true);
    scheduleHudHide();
  });

  // ==================== MOTEUR BANDE-ANNONCE INTÉGRÉ (VF PRIORITÉ -> VO SECOURS, LECTEUR NATIF + ST + VOIX ST + AD) ====================
  const webTrailerCache = new Map();

  async function discoverWebTrailerForMeta(meta, preview) {
    const id = meta?.streamLookupId || meta?.id || preview?.id || "";
    const type = (meta?.type || preview?.type || "movie") === "movie" ? "movie" : "series";
    if (!id) return null;
    const key = `${type}:${id}`;
    if (webTrailerCache.has(key)) return webTrailerCache.get(key);
    const tmdbKey = (activeProfile()?.tmdbKey || "").trim();

    // 1) Passerelle active (découverte VF + VO + proxy HLS CORS-free + captions VTT en 1 appel)
    const gw = getActiveGateway();
    if (gw) {
      try {
        const u = `${gw}/trailer/discover?id=${encodeURIComponent(id)}&type=${encodeURIComponent(type)}${tmdbKey ? `&tmdbKey=${encodeURIComponent(tmdbKey)}` : ""}`;
        const d = await fetchJson(u, 11000, 300000);
        if (d && d.ok) {
          d._gateway = gw;
          webTrailerCache.set(key, d);
          return d;
        }
      } catch {}
    }

    // 2) Repli direct client : TMDB Public FR (VF) + Cinemeta (VO) + Edge Worker /trailer/resolve
    try {
      const [frMeta, voMeta] = await Promise.all([
        fetchJson(`https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D/meta/${type}/${encodeURIComponent(id)}.json`, 5500, 300000).catch(() => null),
        fetchJson(`https://v3-cinemeta.strem.io/meta/${type}/${encodeURIComponent(id)}.json`, 5500, 300000).catch(() => null)
      ]);
      const vfCands = ((frMeta?.meta?.trailers) || []).map(t => t?.source).filter(Boolean);
      const voCands = ((voMeta?.meta?.trailers) || []).map(t => t?.source).filter(Boolean);
      const edge = getEdgeGateway() || gw || "";
      const resolveCand = async (cands) => {
        for (const c of cands.slice(0, 2)) {
          if (edge) {
            try {
              const r = await fetchJson(`${edge}/trailer/resolve?yt=${encodeURIComponent(c)}`, 6000, 300000);
              if (r && r.ok) return Object.assign({}, r, { _gateway: edge });
            } catch {}
          }
        }
        return cands[0] ? { ok: false, videoId: cands[0] } : null;
      };
      const [vfRes, voRes] = await Promise.all([resolveCand(vfCands), resolveCand(voCands)]);
      const same = vfRes?.videoId && voRes?.videoId && vfRes.videoId === voRes.videoId;
      const bundle = {
        ok: Boolean(vfRes || voRes),
        vf: same ? null : vfRes,
        vo: voRes || vfRes,
        _gateway: edge
      };
      if (bundle.ok) webTrailerCache.set(key, bundle);
      return bundle;
    } catch {
      return null;
    }
  }

  function removeWebTrailerFallbackIframe() {
    const old = document.getElementById("trailer-yt-fallback");
    if (old) old.remove();
  }

  async function startWebTrailerTrack(track, langKey, titleText, gwBase) {
    removeWebTrailerFallbackIframe();
    destroyHls();
    clearVideoFreezeFrame(true);
    stopSpeech();
    state.cues = [];
    state.hlsStartOffset = 0;
    state.hlsTotalDuration = Number(track?.duration || 0);
    state.activeLangMode = langKey === "vf" ? "vf" : "vostfr";
    updateLangToggleButton();
    const langBtnLbl = document.getElementById("btn-player-lang-label");
    if (langBtnLbl) langBtnLbl.textContent = langKey === "vf" ? "BA VF" : "BA VO";

    const cleanTitle = sanitizeCleanMetaTitle(titleText) || "Bande-annonce";
    document.getElementById("player-title").textContent = `${cleanTitle} — Bande-annonce (${langKey.toUpperCase()})`;
    document.getElementById("nf-subtitle-line").textContent = langKey === "vf" ? "Version Française (VF)" : "Version Originale (VO)";

    const base = track?._gateway || gwBase || getActiveGateway() || getEdgeGateway() || "";
    const hlsPlayUrl = (track?.proxyHlsUrl && base)
      ? `${base.replace(/\/+$/, "")}${track.proxyHlsUrl}`
      : (track?.hlsUrl || "");

    // Charge les sous-titres de la bande-annonce dans notre moteur natif (ST + Voix ST HD !)
    const caps = Array.isArray(track?.captions) ? track.captions : [];
    const bestCap = caps.find(c => c.isFrench) || caps[0];
    if (bestCap && bestCap.url && base) {
      const capFullUrl = bestCap.url.startsWith("http") ? bestCap.url : `${base.replace(/\/+$/, "")}${bestCap.url}`;
      fetch(capFullUrl).then(r => r.ok ? r.text() : "").then(vtt => {
        if (!vtt || !state.isTrailerPlayback) return;
        const parsed = parseSrtOrVtt(vtt);
        if (parsed.length) {
          state.cues = parsed;
          state.subEnabled = (langKey !== "vf") || Boolean(state.voiceStActive);
          state.selectedSubIsEmbedded = false;
          startSubtitleTicker();
        }
      }).catch(() => {});
    }

    if (hlsPlayUrl) {
      setSpinner(true, `Chargement bande-annonce ${langKey.toUpperCase()}…`);
      const isNativeHls = isAppleSafariBrowser() && Boolean(videoEl.canPlayType("application/vnd.apple.mpegurl"));
      try {
        if (isNativeHls) {
          videoEl.src = hlsPlayUrl;
          videoEl.load();
          await videoEl.play().catch(() => {});
          setSpinner(false, "");
          showHud(true);
          return true;
        }
        await ensureHlsJsLoaded();
        if (window.Hls && window.Hls.isSupported()) {
          const hls = new window.Hls({ enableWorker: true, lowLatencyMode: false, maxBufferLength: 30 });
          activeHlsInstance = hls;
          hls.loadSource(hlsPlayUrl);
          hls.attachMedia(videoEl);
          hls.on(window.Hls.Events.MANIFEST_PARSED, () => {
            setSpinner(false, "");
            videoEl.play().catch(() => {});
            showHud(true);
          });
          hls.on(window.Hls.Events.ERROR, (_, data) => {
            if (data?.fatal && state.isTrailerPlayback) {
              setSpinner(false, "");
              if (track?.videoId) mountWebTrailerFallbackIframe(track.videoId);
            }
          });
          return true;
        }
      } catch {}
    }

    // Secours ultime uniquement si aucun flux HLS direct disponible
    setSpinner(false, "");
    if (track?.videoId) {
      mountWebTrailerFallbackIframe(track.videoId);
      return true;
    }
    return false;
  }

  function mountWebTrailerFallbackIframe(videoId) {
    removeWebTrailerFallbackIframe();
    const stage = document.getElementById("player-stage");
    if (!stage || !videoId) return;
    const ifr = document.createElement("iframe");
    ifr.id = "trailer-yt-fallback";
    ifr.src = `https://www.youtube-nocookie.com/embed/${encodeURIComponent(videoId)}?autoplay=1&rel=0&hl=fr&cc_lang_pref=fr`;
    ifr.allow = "autoplay; fullscreen; encrypted-media; picture-in-picture";
    ifr.allowFullscreen = true;
    ifr.style.cssText = "position:absolute;inset:0;width:100%;height:100%;border:0;z-index:12;background:#000;";
    stage.appendChild(ifr);
    showHud(false);
  }

  async function switchWebTrailerLanguage(targetLang) {
    const tb = state.trailerBundle;
    if (!tb) return;
    const track = targetLang === "vf" ? tb.vf : tb.vo;
    if (!track) {
      showToast(targetLang === "vf" ? "Aucune bande-annonce VF disponible (VO en cours)" : "Aucune bande-annonce VO séparée disponible");
      return;
    }
    tb.activeLang = targetLang;
    showToast(targetLang === "vf" ? "Bande-annonce VF…" : "Bande-annonce VO…");
    await startWebTrailerTrack(track, targetLang, tb.title, tb._gateway);
  }

  async function playWebTrailerForMeta(meta, preview) {
    const btnLbl = document.getElementById("detail-trailer-label");
    if (btnLbl) btnLbl.textContent = "Recherche…";
    const tb = await discoverWebTrailerForMeta(meta, preview);
    if (btnLbl) btnLbl.textContent = tb?.vf ? "Bande-annonce VF" : "Bande-annonce";
    if (!tb || !tb.ok || (!tb.vf && !tb.vo)) {
      showToast("Aucune bande-annonce trouvée pour ce titre");
      return;
    }
    const wantVo = (getSavedTitleLangPref(preview) || state.settings.langMode || "vf") === "vostfr";
    let chosenLang = wantVo ? (tb.vo ? "vo" : "vf") : (tb.vf ? "vf" : "vo");
    let chosenTrack = chosenLang === "vf" ? tb.vf : tb.vo;
    if (!chosenTrack) {
      chosenLang = tb.vf ? "vf" : "vo";
      chosenTrack = tb.vf || tb.vo;
    }
    state.isTrailerPlayback = true;
    state.isLiveTvPlayback = false;
    state.trailerBundle = Object.assign({}, tb, {
      activeLang: chosenLang,
      title: sanitizeCleanMetaTitle(meta?.name, preview?.name) || "Bande-annonce"
    });
    playerOverlay.classList.remove("hidden");
    mkvNotice.classList.add("hidden");
    sourcesDrawer.classList.add("hidden");
    avDrawer.classList.add("hidden");
    setBackgroundInertForPlayer(true);
    document.getElementById("btn-next-episode")?.classList.add("hidden");
    if (!wantVo && chosenLang === "vo") {
      showToast("Bande-annonce en VO (VF non publiée)", 2800);
    }
    await startWebTrailerTrack(chosenTrack, chosenLang, state.trailerBundle.title, tb._gateway);
  }

  async function applyWebLanguageMode(mode, allowStreamSwitch = true) {
    state.activeLangMode = mode;
    saveTitleLangPref(state.currentPreview, mode);
    if (mode === "vostfr" && state.activeAdMode) {
      state.activeAdMode = false;
      saveTitleAdPref(state.currentPreview, false);
      updateAdToggleButton();
    }
    updateLangToggleButton();
    const tracks = state.activeAudioTracks || [];

    // Si on était en lecture directe MP4 (tracks vide) et qu'on demande VF/VOSTFR :
    // passer par la passerelle Cloud v3.5.0 pour lire les vraies pistes audio du fichier (ou basculer de source)
    if (tracks.length === 0 && getActiveGateway() && state.activeStreams.length) {
      const pos = Math.max(0, Math.floor(realCurrentTime()));
      const altIdx = findAlternativeWebStreamForMode(mode);
      const targetIdx = (altIdx >= 0) ? altIdx : state.activeStreamIdx;
      showToast(mode === "vostfr" ? "Passage en VOSTFR…" : "Passage en VF…");
      triedCount = 0;
      playStreamAtIndex(targetIdx, {
        startSec: pos,
        forceRemux: true,
        forceSingleAudio: true,
        isExplicitSeek: true,
        desiredLangMode: mode
      });
      return;
    }

    const frTrack = pickBestFrenchWebAudio(tracks);
    const voTrack = pickTrueVoAudioTrack(tracks);
    const origLang = inferWebOriginalLanguage(state.currentPreview?.originalLanguage, state.currentPreview?.country, state.currentPreview?.language, state.currentPreview?.id);

    const missingRequested = tracks.length > 0 && (
      mode === "vf"
        ? !frTrack
        : (!voTrack || (Boolean(origLang) && origLang !== "fr" && origLang !== "fre" && origLang !== "fra" && !matchesIsoAudioLabel(origLang, voTrack.label)))
    );

    if (missingRequested && allowStreamSwitch) {
      const altIdx = findAlternativeWebStreamForMode(mode);
      if (altIdx >= 0) {
        const pos = Math.max(0, (state.hlsStartOffset || 0) + (videoEl.currentTime || 0));
        showToast(mode === "vostfr" ? "Piste VO absente → bascule auto sur flux MULTI/VOSTFR..." : "Piste VF absente → bascule auto sur flux MULTI/VF...");
        playStreamAtIndex(altIdx, { startSec: pos });
        return;
      }
      state.avFallbackNotice = mode === "vf"
        ? "Aucune piste VF détectée automatiquement sur cette source. Sélectionnez votre audio et vos sous-titres manuellement :"
        : `La piste VO exacte (${(origLang || "VO").toUpperCase()}) n'a pas été trouvée automatiquement. Choisissez manuellement Audio & Sous-titres ci-dessous :`;
      renderPlayerAvDrawer();
      avDrawer.classList.remove("hidden");
      return;
    }
    state.avFallbackNotice = "";

    if (mode === "vf") {
      clearEmbeddedSubTimers();
      state.userSubPref = "off";
      state.selectedSubUrl = null;
      state.selectedSubIsEmbedded = false;
      state.selectedSubLabel = "";
      state.cues = [];
      subBanner.classList.add("hidden");
      syncNativeVttTrack();
      stopSpeech();
      if (frTrack && frTrack.index !== state.selectedAudioIdx) {
        switchAudioTrackLive(frTrack.index, frTrack.label);
      }
      renderPlayerAvDrawer();
      showToast("VF — Français (sous-titres coupés)");
      return;
    }

    const chosenVo = voTrack || tracks[0];
    const willRestartHls = Boolean(chosenVo && chosenVo.index !== state.selectedAudioIdx && !(state.multiAudioMuxed && activeHlsInstance && activeHlsInstance.audioTracks && activeHlsInstance.audioTracks.length > 1));
    if (willRestartHls) {
      // Laisse playStreamAtIndex() charger proprement la piste sub_0.vtt de la NOUVELLE session HLS (évite toute course avec l'ancienne session)
      state.userSubPref = "auto";
      switchAudioTrackLive(chosenVo.index, chosenVo.label);
      showToast(`VOSTFR — ${chosenVo?.label || "VO"} + sous-titres FR`);
      return;
    }
    if (chosenVo && chosenVo.index !== state.selectedAudioIdx) {
      switchAudioTrackLive(chosenVo.index, chosenVo.label);
    }
    const frEmb = (state.embeddedSubs || []).find(s => isFrenchLang(s.lang || s.label) && !/forc|sign|song|panneau/i.test(s.label || ""))
      || (state.embeddedSubs || []).find(s => isFrenchLang(s.lang || s.label));
    if (frEmb) {
      state.userSubPref = { kind: "embedded", index: frEmb.index };
      state.selectedSubUrl = frEmb.fullUrl;
      state.selectedSubIsEmbedded = true;
      state.selectedSubLabel = frEmb.label;
      renderPlayerAvDrawer();
      await loadSubtitleCues(frEmb.fullUrl, true);
      renderPlayerAvDrawer();
      showToast(`VOSTFR — ${chosenVo?.label || "VO"} + sous-titres FR`);
      return;
    }
    const frExt = (state.currentSubtitles || []).find(s => isFrenchLang(s.lang)) || (state.currentSubtitles || [])[0];
    if (frExt) {
      clearEmbeddedSubTimers();
      state.userSubPref = { kind: "external", url: frExt.url };
      state.selectedSubUrl = frExt.url;
      state.selectedSubIsEmbedded = false;
      state.selectedSubLabel = "Français";
      renderPlayerAvDrawer();
      await loadSubtitleCues(frExt.url, false);
      renderPlayerAvDrawer();
      showToast(`VOSTFR — ${chosenVo?.label || "VO"} + sous-titres FR`);
      return;
    }
    renderPlayerAvDrawer();
    showToast("VOSTFR activé");
  }

  function renderPlayerAvDrawer() {
    subOffsetLabel.textContent = `${state.subOffset >= 0 ? "+" : ""}${state.subOffset.toFixed(1)}s`;
    if (avVoiceToggle) avVoiceToggle.checked = state.voiceStActive;
    const avSel = document.getElementById("av-tts-voice");
    if (avSel) avSel.value = state.settings.ttsVoice || "fr-FR-HenriNeural";
    updateAdToggleButton();
    applyTtsVolumePct(Math.round(getEffectiveTtsVolume() * 100), false);
    applyTtsRate(getEffectiveTtsRate(), false, false, false);
    updatePlayerStatusLine();

    const curMode = state.activeLangMode || state.settings.langMode || "vf";
    audioListEl.innerHTML = "";

    if (state.avFallbackNotice) {
      const warn = document.createElement("div");
      warn.style.cssText = "background:#2b2110;color:#fbbf24;padding:10px 12px;border-radius:10px;font-size:12px;margin-bottom:8px;";
      warn.textContent = state.avFallbackNotice;
      audioListEl.appendChild(warn);
    }

    // 1) Raccourcis rapides Auto VF / Auto VOSTFR
    [
      { id: "vostfr", title: "Auto VOSTFR — VO + Sous-titres FR", sub: "Vraie VO (japonais, coréen, anglais...) + ST FR" },
      { id: "vf", title: "Auto VF — Français", sub: "Audio français • Sous-titres coupés automatiquement" }
    ].forEach(opt => {
      const b = document.createElement("button");
      b.type = "button";
      b.className = "stream-card";
      const isSel = curMode === opt.id;
      if (isSel) b.style.border = "2px solid #e50914";
      b.innerHTML = `<strong>${isSel ? "✓ " : ""}${opt.title}</strong><div style="font-size:12px;opacity:.72;margin-top:3px">${opt.sub}</div>`;
      b.addEventListener("click", () => { state.avFallbackNotice = ""; applyWebLanguageMode(opt.id, true); });
      audioListEl.appendChild(b);
    });

    // 2) Choix manuel style Netflix de toutes les pistes Audio du flux
    const tracks = state.activeAudioTracks || [];
    if (tracks.length > 0) {
      const hdr = document.createElement("div");
      hdr.style.cssText = "font-size:11px;font-weight:800;letter-spacing:.8px;color:#e50914;margin:12px 0 6px;";
      hdr.textContent = `PISTES AUDIO DU FLUX (${tracks.length})`;
      audioListEl.appendChild(hdr);
      tracks.forEach(tr => {
        const b = document.createElement("button");
        b.type = "button";
        b.className = "stream-card";
        const isSel = tr.index === state.selectedAudioIdx;
        if (isSel) b.style.border = "2px solid #e50914";
        b.innerHTML = `<strong>${isSel ? "✓ " : ""}${escapeHtml(tr.label || `Piste ${tr.index + 1}`)}</strong>`;
        b.addEventListener("click", () => {
          state.avFallbackNotice = "";
          const isAd = isAudioDescTrack(tr);
          state.activeAdMode = isAd;
          saveTitleAdPref(state.currentPreview, isAd);
          updateAdToggleButton();
          if (isFrenchAudioLabel(tr.label) || tr.isFrench) {
            state.activeLangMode = "vf";
            saveTitleLangPref(state.currentPreview, "vf");
            updateLangToggleButton();
          } else {
            state.activeLangMode = "vostfr";
            saveTitleLangPref(state.currentPreview, "vostfr");
            updateLangToggleButton();
          }
          switchAudioTrackLive(tr.index, tr.label);
          renderPlayerAvDrawer();
          avDrawer.classList.add("hidden");
        });
        audioListEl.appendChild(b);
      });
    }

    // 3) Choix manuel style Netflix de tous les Sous-titres (Désactivés + MKV intégrés + OpenSubtitles)
    subsDrawerList.innerHTML = "";
    const addSubBtn = (label, isSel, onClick) => {
      const b = document.createElement("button");
      b.type = "button";
      b.className = "stream-card";
      if (isSel) b.style.border = "2px solid #e50914";
      b.innerHTML = `<strong>${isSel ? "✓ " : ""}${escapeHtml(label)}</strong>`;
      b.addEventListener("click", onClick);
      subsDrawerList.appendChild(b);
    };

    addSubBtn("Désactivés", state.userSubPref === "off" || !state.selectedSubUrl, () => {
      clearEmbeddedSubTimers();
      state.userSubPref = "off";
      state.selectedSubUrl = null;
      state.selectedSubIsEmbedded = false;
      state.selectedSubLabel = "";
      state.cues = [];
      subBanner.classList.add("hidden");
      syncNativeVttTrack();
      stopSpeech();
      renderPlayerAvDrawer();
      avDrawer.classList.add("hidden");
      showToast("Sous-titres désactivés");
    });

    (state.embeddedSubs || []).forEach(s => {
      const isSel = state.selectedSubIsEmbedded && state.selectedSubUrl === s.fullUrl;
      addSubBtn(`${s.label || s.lang || "Sous-titre"} (intégré)`, isSel, async () => {
        unlockTtsAudioContext(true);
        state.userSubPref = { kind: "embedded", index: s.index };
        state.selectedSubUrl = s.fullUrl;
        state.selectedSubIsEmbedded = true;
        state.selectedSubLabel = s.label;
        state.lastSpokenIdx = -1;
        lastSpokenCueKey = "";
        lastSpokenVoText = "";
        lastSpokenVoAt = 0;
        resumeSpeakGateUntil = 0;
        await loadSubtitleCues(s.fullUrl, true);
        startSubtitleTicker();
        evaluateSubtitlesNow(!videoEl.paused);
        renderPlayerAvDrawer();
        avDrawer.classList.add("hidden");
        showToast(`Sous-titres : ${s.label || "intégré"}`);
      });
    });

    (state.currentSubtitles || []).filter(s => isFrenchLang(s.lang)).slice(0, 6).forEach((s, idx) => {
      const isSel = !state.selectedSubIsEmbedded && state.selectedSubUrl === s.url;
      addSubBtn(`Français #${idx + 1} (OpenSubtitles)`, isSel, async () => {
        unlockTtsAudioContext(true);
        clearEmbeddedSubTimers();
        state.userSubPref = { kind: "external", url: s.url };
        state.selectedSubUrl = s.url;
        state.selectedSubIsEmbedded = false;
        state.selectedSubLabel = `Français #${idx + 1}`;
        state.lastSpokenIdx = -1;
        lastSpokenCueKey = "";
        lastSpokenVoText = "";
        lastSpokenVoAt = 0;
        resumeSpeakGateUntil = 0;
        await loadSubtitleCues(s.url, false);
        startSubtitleTicker();
        evaluateSubtitlesNow(!videoEl.paused);
        renderPlayerAvDrawer();
        avDrawer.classList.add("hidden");
        showToast(`Sous-titres : Français #${idx + 1}`);
      });
    });
  }

  async function fetchSubtitleWithMeta(url, isEmbedded) {
    // 1) Téléchargement DIRECT côté navigateur en priorité (0 octet cloud, fonctionne même sans passerelle !)
    try {
      const res = await fetch(url, { cache: "no-store" });
      if (res.ok) {
        const txt = await res.text();
        if (txt && txt.trim().length > 10) {
          return { text: txt, complete: res.headers.get("X-Subs-Complete") === "1" || !isEmbedded };
        }
      }
    } catch {}
    // 2) Repli proxy CORS via Cloudflare Edge illimité (ou passerelle locale)
    const gw = getEdgeGateway();
    const alreadyOnGateway = Boolean(gw && url.startsWith(gw));
    if (!isEmbedded && !alreadyOnGateway && gw && /^https?:\/\//i.test(url)) {
      try {
        const pr = await fetch(`${gw}/proxy/sub?url=${encodeURIComponent(url)}`, { cache: "no-store" });
        if (pr.ok) return { text: await pr.text(), complete: true };
      } catch {}
    }
    return { text: "", complete: false };
  }

  async function loadSubtitleCues(url, isEmbedded = false) {
    clearEmbeddedSubTimers();
    const mySubGen = ++subLoadGen;
    state.cues = [];
    state.lastSpokenIdx = -1;
    lastSpokenCueKey = "";
    state.selectedSubIsEmbedded = isEmbedded;
    if (!url) { syncNativeVttTrack(); updatePlayerStatusLine(); return; }

    let activeUrl = url;
    let isDone = false;
    let checkedAltTracks = false;
    const tryFallbackExternal = () => {
      if (state.cues.length > 0 || state.userSubPref !== "auto") return false;
      const frExt = (state.currentSubtitles || []).find(s => isFrenchLang(s.lang) && s.url && s.url !== activeUrl)
        || (state.currentSubtitles || []).find(s => s.url && s.url !== activeUrl);
      if (frExt && frExt.url) {
        state.selectedSubUrl = frExt.url;
        state.selectedSubIsEmbedded = false;
        state.selectedSubLabel = isFrenchLang(frExt.lang) ? "Français (Externe)" : (frExt.lang || "Externe");
        loadSubtitleCues(frExt.url, false);
        return true;
      }
      return false;
    };

    const loadOnce = async () => {
      if (mySubGen !== subLoadGen) return true;
      try {
        const { text, complete } = await fetchSubtitleWithMeta(activeUrl, isEmbedded);
        if (mySubGen !== subLoadGen) return true;
        if (complete) isDone = true;
        if (text) {
          const parsed = parseSubtitles(text);
          if (parsed.length > state.cues.length) {
            state.cues = parsed;
            if (inNativeAppleFullscreen) syncNativeVttTrack();
            const curT = (state.selectedSubIsEmbedded && !state.embeddedSubsAbsolute)
              ? (Number.isFinite(videoEl.currentTime) ? videoEl.currentTime : 0)
              : realCurrentTime();
            prefetchUpcomingTtsAtTime(curT + (state.subOffset || 0));
            evaluateSubtitlesNow(!videoEl.paused);
            if (!avDrawer.classList.contains("hidden")) updatePlayerStatusLine();
          }
        } else if (isEmbedded && state.cues.length === 0 && isDone) {
          tryFallbackExternal();
          return true;
        }
      } catch {
        if (isEmbedded && state.cues.length === 0 && mySubGen === subLoadGen) {
          if (tryFallbackExternal()) return true;
        }
      }
      return isDone;
    };

    const probeBetterFrenchTrackIfForced = async () => {
      if (checkedAltTracks || mySubGen !== subLoadGen || state.userSubPref !== "auto" || !isEmbedded) return;
      if (state.cues.length >= 18) return;
      const alts = (state.embeddedSubs || []).filter(s => s.isFrench && !s.isForced && s.fullUrl && s.fullUrl !== activeUrl);
      if (!alts.length) return;
      checkedAltTracks = true;
      for (const alt of alts) {
        try {
          const { text, complete } = await fetchSubtitleWithMeta(alt.fullUrl, true);
          if (mySubGen !== subLoadGen || state.userSubPref !== "auto") return;
          if (!text) continue;
          const parsed = parseSubtitles(text);
          if (parsed.length >= Math.max(state.cues.length * 3, state.cues.length + 15)) {
            activeUrl = alt.fullUrl;
            state.selectedSubUrl = alt.fullUrl;
            state.selectedSubLabel = alt.label;
            state.cues = parsed;
            state.lastSpokenIdx = -1;
            lastSpokenCueKey = "";
            isDone = Boolean(complete);
            if (inNativeAppleFullscreen) syncNativeVttTrack();
            evaluateSubtitlesNow(!videoEl.paused);
            updatePlayerStatusLine();
            if (!avDrawer.classList.contains("hidden")) renderPlayerAvDrawer();
            return;
          }
        } catch {}
      }
      checkedAltTracks = false;
    };

    await loadOnce();
    if (mySubGen !== subLoadGen) return;
    if (state.cues.length && state.voiceStActive) {
      prefetchUpcomingTtsAtTime(Math.max(realCurrentTime(), Number(state.pendingResumeSeconds) || 0));
    }
    if (isEmbedded && !isDone) {
      const schedulePoll = (delay) => {
        embeddedSubRefreshTimers.push(setTimeout(async () => {
          if (mySubGen !== subLoadGen || state.selectedSubUrl !== activeUrl || playerOverlay.classList.contains("hidden")) return;
          const finished = await loadOnce();
          if (!finished && mySubGen === subLoadGen) schedulePoll(3500);
        }, delay));
      };
      [600, 1800, 4000].forEach(d => {
        embeddedSubRefreshTimers.push(setTimeout(() => {
          if (mySubGen === subLoadGen && state.selectedSubUrl === activeUrl && !playerOverlay.classList.contains("hidden") && !isDone) {
            loadOnce();
          }
        }, d));
      });
      [4000, 10000].forEach(d => {
        embeddedSubRefreshTimers.push(setTimeout(() => {
          if (mySubGen === subLoadGen && state.selectedSubUrl === activeUrl && !playerOverlay.classList.contains("hidden")) {
            probeBetterFrenchTrackIfForced();
          }
        }, d));
      });
      schedulePoll(3500);
    } else if (isEmbedded && isDone && state.cues.length < 18) {
      probeBetterFrenchTrackIfForced();
    }
  }

  async function openPlayerWithList(streams, startIdx, title, resumeSeconds = 0, opts = {}) {
    webHasQueuedNextEpisode = false;
    state.isLiveTvPlayback = Boolean(opts && opts.isLiveTv);
    state.activeTvChannel = state.isLiveTvPlayback ? (opts.tvChannel || state.activeTvChannel || null) : null;
    if (tvBoxClockTimer) { clearInterval(tvBoxClockTimer); tvBoxClockTimer = null; }
    document.getElementById("tv-epg-drawer")?.classList.add("hidden");
    if (state.isLiveTvPlayback) {
      tvBoxClockTimer = setInterval(() => {
        if (state.isLiveTvPlayback && !playerOverlay.classList.contains("hidden")) updateTvBoxHudEpgNow();
      }, 2000);
    }
    releaseIntroAudio();
    unlockSafariSpeech();
    state.activeStreams = streams;
    state.activeStreamIdx = startIdx;
    failedWebStreamIndices = new Set();
    state.activeMediaTitle = title;
    state.activeAudioTracks = [];
    state.embeddedSubs = [];
    state.selectedSubIsEmbedded = false;
    state.selectedSubLabel = "";
    const isFrOrigNow = !state.isLiveTvPlayback && isCurrentContentFrenchOriginal();
    const savedTitleLang = getSavedTitleLangPref(state.currentPreview);
    const savedTitleAd = getSavedTitleAdPref(state.currentPreview);
    state.activeAdMode = Boolean(savedTitleAd);
    state.isSearchingAd = false;
    state.activeLangMode = (state.activeAdMode || isFrOrigNow) ? "vf" : (savedTitleLang || state.settings.langMode || "vf");
    state.userSubPref = (state.activeLangMode === "vf") ? "off" : "auto";
    state.multiAudioMuxed = false;
    state.muxedAudioIndices = [];
    state.selectedAudioIdx = null;
    state.hlsStartOffset = 0;
    state.hlsTotalDuration = 0;
    state.pendingResumeSeconds = resumeSeconds;
    state.subOffset = 0;
    triedCount = 0;

    const firstUrl = streams[startIdx]?.url || "";
    const links = externalUrls(firstUrl);
    if (state.settings.defaultPlayer === "vlc") { window.location.href = links.vlc; return; }
    if (state.settings.defaultPlayer === "outplayer") { window.location.href = links.outplayer; return; }
    if (state.settings.defaultPlayer === "infuse") { window.location.href = links.infuse; return; }

    // Application Windows PC native : lecture directe via LibVLC matériel (4K/MKV/HEVC/AC3/DTS/TV en direct)
    if (window.PINCEFLIX_DESKTOP?.hasNativeVlc && window.chrome?.webview && state.settings.defaultPlayer === "auto") {
      const safeNativeStreams = (streams || []).filter(s => isSafeDirectStream(s, state.isLiveTvPlayback));
      if (safeNativeStreams.length) {
        const mappedStreams = safeNativeStreams.map(s => ({
          url: String(s.url || ""),
          name: String(s.name || "Source"),
          description: String(s.title || s.description || "")
        }));
        const chosenUrl = streams[startIdx]?.url || "";
        let mappedIdx = chosenUrl ? mappedStreams.findIndex(s => s.url === chosenUrl) : 0;
        if (mappedIdx < 0) mappedIdx = 0;
        const mappedSubs = (state.currentSubtitles || [])
          .filter(sub => sub && sub.url)
          .map(sub => ({
            url: String(sub.url),
            lang: String(sub.lang || ""),
            label: String(sub.label || sub.lang || "Sous-titres"),
            isFrench: Boolean(isFrenchLang(sub.lang))
          }));
        const origIso = inferWebOriginalLanguage(
          state.currentDetail?.originalLanguage || state.currentPreview?.originalLanguage,
          state.currentDetail?.country || state.currentPreview?.country,
          state.currentDetail?.language || state.currentPreview?.language,
          state.currentPreview?.id
        ) || "";
        const nextEpObj = state.isLiveTvPlayback ? null : getNextEpisodeObj();
        const lastSavedForWin = getLastUsedStreamForItem(state.currentPreview);
        const curEpStill = (state.currentEpisodes || []).find(e => e.id === state.currentEpisodeId)?.thumbnail || "";
        const winBackdrop = curEpStill || state.currentDetail?.background || state.currentPreview?.background || state.currentDetail?.poster || state.currentPreview?.poster || "";
        if (streams[startIdx]) saveLastUsedStreamForItem(state.currentPreview, streams[startIdx]);
        isWindowsNativePlayerOpen = true;
        closeWebScreensaver();
        window.chrome.webview.postMessage({
          type: "nativePlay",
          payload: {
            title: String(title || "Pinceflix"),
            startIndex: mappedIdx,
            startSeconds: resumeSeconds >= 5 ? Number(resumeSeconds) : 0,
            langMode: state.activeLangMode || "vf",
            wantAudioDesc: Boolean(state.activeAdMode),
            origLang: origIso,
            isLiveTv: Boolean(state.isLiveTvPlayback),
            nextEpisodeTitle: nextEpObj ? formatEpLabel(nextEpObj) : null,
            voiceStActive: isFrOrigNow ? false : Boolean(loadProfileVoicePref()),
            ttsVoice: String(state.settings.ttsVoice || "fr-FR-HenriNeural"),
            ttsVolume: Number(getEffectiveTtsVolume()),
            ttsRate: Number(getEffectiveTtsRate()),
            gatewayUrl: String(getActiveGateway() || CLOUD_REMUX_URL),
            subFontScale: webSubSizeToFontScale(state.settings.subSize),
            subBgOpacity: Number.isFinite(Number(state.settings.subBgOpacity)) ? Number(state.settings.subBgOpacity) : 0,
            subTextOpacity: Number.isFinite(Number(state.settings.subTextOpacity)) ? Number(state.settings.subTextOpacity) : 1.0,
            holdSpeedRate: Number.isFinite(Number(state.settings.holdSpeedRate)) ? Number(state.settings.holdSpeedRate) : 2.0,
            seekPreviewEnabled: state.settings.seekPreviewEnabled !== false,
            backdropUrl: winBackdrop,
            lastUsedStreamUrl: lastSavedForWin?.url || "",
            streams: mappedStreams,
            subtitles: mappedSubs
          }
        });
        return;
      }
    }

    state.voiceStActive = loadProfileVoicePref();
    state.cues = [];
    state.lastSpokenIdx = -1;
    lastSpokenCueKey = "";

  applySubtitleBannerSize();
    document.getElementById("player-title").textContent = title;
    nfSubline.textContent = "";
    updateVoiceButton();
    updateLangToggleButton();
    updateAdToggleButton();
    btnNextEpisode.classList.toggle("hidden", !getNextEpisodeObj());
    sourcesDrawer.classList.add("hidden");
    avDrawer.classList.add("hidden");
    subBanner.classList.add("hidden");
    subBanner.textContent = "";
    setBackgroundInertForPlayer(true);
    playerOverlay.classList.remove("hidden");
    showHud(true);

    playStreamAtIndex(startIdx, {
      startSec: resumeSeconds >= 5 ? resumeSeconds : 0,
      desiredLangMode: state.activeLangMode,
      wantAudioDesc: state.activeAdMode
    });
    resetPlayerNetflixOverlays();
    if (!state.isLiveTvPlayback) {
      loadWebSkipSegments();
      preloadWebEndSuggestions();
    } else {
      updateTvBoxHudEpgNow();
    }
  }

  const CLOUD_EDGE_URL = "https://pinceflix-edge-gateway.pinceflix-ezio.workers.dev";
  const CLOUD_REMUX_URL = "https://pinceflix-hls-v3.onrender.com";
  const DYNAMIC_GATEWAY_GIST_API_URL = "https://api.github.com/gists/e7a0f88b59d4d410e66be60768bfa6ba";
  const DYNAMIC_GATEWAY_REGISTRY_URL = "https://gist.githubusercontent.com/b8df8ty7fw-art/e7a0f88b59d4d410e66be60768bfa6ba/raw/pinceflix-gateway.json";
  const LOCAL_TURBO_URL = "http://127.0.0.1:8787";
  let localTurboGatewayUrl = "";
  let resolvedDynamicCloudUrl = "";
  let resolvedDynamicEdgeUrl = CLOUD_EDGE_URL;
  let cloudGatewayVersion = "";
  let cloudGatewayLastWake = 0;
  let cloudGatewayAwakeConfirmed = false;
  let cloudGatewayHealthy = false;
  let cloudGatewayWakePromise = null;
  let cloudGatewaySupportsHevcTranscode = false;
  let cloudGatewayFeatures = { audioStream: false, fmp4Stream: false, probeEndpoint: false };

  // Détection silencieuse ultra-rapide (350 ms) d'un moteur local PC Turbo v5.0 (http://127.0.0.1:8787)
  // -> 0 ms de latence, 0 coupure, 100 % AC-3/EAC-3/DTS/HEVC/MULTI directement sur le CPU local du PC Windows !
  async function probeLocalTurboGateway() {
    if (isAppleSafariBrowser() || /Android|iPhone|iPad|iPod/i.test(navigator.userAgent || "")) return false;
    try {
      const ctrl = new AbortController();
      const t = setTimeout(() => { try { ctrl.abort(); } catch {} }, 450);
      const r = await fetch(`${LOCAL_TURBO_URL}/health`, { signal: ctrl.signal, cache: "no-store" });
      clearTimeout(t);
      if (!r.ok) return false;
      const d = await r.json().catch(() => null);
      if (d && d.ok && (d.audioStream || d.fmp4Stream)) {
        localTurboGatewayUrl = LOCAL_TURBO_URL;
        cloudGatewayVersion = String(d.version || "5.0.0");
        cloudGatewayAwakeConfirmed = true;
        cloudGatewayHealthy = true;
        cloudGatewaySupportsHevcTranscode = Boolean(d.hevcTranscodeFallback);
        cloudGatewayFeatures = {
          audioStream: Boolean(d.audioStream),
          fmp4Stream: Boolean(d.fmp4Stream),
          probeEndpoint: Boolean(d.probeEndpoint)
        };
        return true;
      }
    } catch {}
    localTurboGatewayUrl = "";
    return false;
  }

  async function probeSingleCloudCandidate(baseUrl, timeoutMs = 4500) {
    const clean = String(baseUrl || "").trim().replace(/\/+$/, "");
    if (!clean || !clean.startsWith("https://")) return null;
    const ctrl = new AbortController();
    const timer = setTimeout(() => { try { ctrl.abort(); } catch {} }, timeoutMs);
    try {
      const r = await fetch(`${clean}/health`, { signal: ctrl.signal, cache: "no-store" });
      clearTimeout(timer);
      if (!r.ok) return null;
      const d = await r.json().catch(() => null);
      if (d && d.ok) return { url: clean, data: d };
    } catch {
      clearTimeout(timer);
    }
    return null;
  }

  // Découverte automatique multi-passerelles : Local PC Turbo -> Réglage utilisateur -> Gist API temps réel (0 cache CDN) -> Registre brut -> version.json -> Render
  async function wakeCloudGateway(force = false) {
    const now = Date.now();
    if (!force && cloudGatewayHealthy && now - cloudGatewayLastWake < 120000) return true;
    if (cloudGatewayWakePromise) return cloudGatewayWakePromise;
    cloudGatewayWakePromise = (async () => {
      cloudGatewayLastWake = Date.now();
      if (await probeLocalTurboGateway()) return true;

      const candidates = [];
      const addCand = (u) => {
        const c = String(u || "").trim().replace(/\/+$/, "");
        if (c.startsWith("https://") && !candidates.includes(c)) candidates.push(c);
      };
      const saved = (state.settings.remuxUrl || "").trim().replace(/\/+$/, "");
      if (saved && saved.startsWith("https://") && !isLocalOrTempGateway(saved)) {
        addCand(saved);
      }

      const ingestRegistryObj = async (reg) => {
        if (!reg || typeof reg !== "object") return;
        addCand(reg.cloudUrl);
        if (Array.isArray(reg.fallbackUrls)) reg.fallbackUrls.forEach(addCand);
        if (reg.edgeUrl && String(reg.edgeUrl).startsWith("https://")) {
          const edgeHit = await probeSingleCloudCandidate(reg.edgeUrl, 3500);
          if (edgeHit) resolvedDynamicEdgeUrl = edgeHit.url;
        }
      };

      // 1) API GitHub Gist temps réel (zéro délai cache CDN Fastly 5 min !)
      try {
        const apiCtrl = new AbortController();
        const at = setTimeout(() => { try { apiCtrl.abort(); } catch {} }, 4000);
        const ar = await fetch(`${DYNAMIC_GATEWAY_GIST_API_URL}?t=${Date.now()}`, {
          signal: apiCtrl.signal,
          cache: "no-store",
          headers: { Accept: "application/vnd.github+json" }
        });
        clearTimeout(at);
        if (ar.ok) {
          const gist = await ar.json().catch(() => null);
          const rawTxt = gist?.files?.["pinceflix-gateway.json"]?.content;
          if (rawTxt) {
            const parsed = JSON.parse(rawTxt);
            await ingestRegistryObj(parsed);
          }
        }
      } catch {}

      // 2) Repli registre Gist brut (si quota anonyme API GitHub atteint)
      if (!candidates.length) {
        try {
          const regCtrl = new AbortController();
          const rt = setTimeout(() => { try { regCtrl.abort(); } catch {} }, 4000);
          const rr = await fetch(`${DYNAMIC_GATEWAY_REGISTRY_URL}?t=${Date.now()}`, { signal: regCtrl.signal, cache: "no-store" });
          clearTimeout(rt);
          if (rr.ok) {
            const reg = await rr.json().catch(() => null);
            await ingestRegistryObj(reg);
          }
        } catch {}
      }

      // 3) Repli version.json hébergé sur GitHub Pages
      try {
        const vCtrl = new AbortController();
        const vt = setTimeout(() => { try { vCtrl.abort(); } catch {} }, 3000);
        const vr = await fetch(`version.json?t=${Date.now()}`, { signal: vCtrl.signal, cache: "no-store" });
        clearTimeout(vt);
        if (vr.ok) {
          const vj = await vr.json().catch(() => null);
          if (vj?.cloudUrl) addCand(vj.cloudUrl);
        }
      } catch {}

      addCand(CLOUD_REMUX_URL);

      for (const cand of candidates) {
        const hit = await probeSingleCloudCandidate(cand, 4500);
        if (hit) {
          const d = hit.data;
          // CRITIQUE : ne JAMAIS enregistrer le Worker Cloudflare Edge (`pinceflix-cf-edge`, TTS/AD uniquement sans FFmpeg /hls/start)
          // comme passerelle vidéo ! Sinon /hls/start renvoie 404 instantanément et marque tous les flux HS sur Safari/Web !
          if (d.service === "pinceflix-cf-edge" || (!d.fmp4Stream && !d.audioStream && !d.hevcTranscodeFallback && d.hls !== true && d.hlsRemux !== true)) {
            if (!resolvedDynamicEdgeUrl && d.neuralTts) resolvedDynamicEdgeUrl = hit.url;
            continue;
          }
          resolvedDynamicCloudUrl = hit.url;
          if (!resolvedDynamicEdgeUrl && d.neuralTts) resolvedDynamicEdgeUrl = hit.url;
          if (d.version) cloudGatewayVersion = String(d.version);
          cloudGatewayAwakeConfirmed = true;
          cloudGatewayHealthy = true;
          if (d.hevcTranscodeFallback) cloudGatewaySupportsHevcTranscode = true;
          cloudGatewayFeatures = {
            audioStream: Boolean(d.audioStream),
            fmp4Stream: Boolean(d.fmp4Stream),
            probeEndpoint: Boolean(d.probeEndpoint)
          };
          return true;
        }
      }
      resolvedDynamicCloudUrl = "";
      cloudGatewayHealthy = false;
      return false;
    })().finally(() => {
      cloudGatewayWakePromise = null;
    });
    return cloudGatewayWakePromise;
  }
  // Réveil immédiat au chargement de la page + ping périodique tant que l'onglet est ouvert
  wakeCloudGateway(true);
  setInterval(() => { if (!document.hidden) wakeCloudGateway(true); }, 240000);

  function isLocalOrTempGateway(u) {
    const s = String(u || "").trim().toLowerCase();
    return !s || s.startsWith("http://") || s.includes("127.0.0.1") || s.includes("localhost") || s.includes("192.168.") || s.includes("10.") || s.includes("trycloudflare.com") || s.includes("pinceflix-hls.onrender.com");
  }

  function getActiveGateway() {
    if (localTurboGatewayUrl) return localTurboGatewayUrl;
    if (resolvedDynamicCloudUrl) return resolvedDynamicCloudUrl;
    const saved = (state.settings.remuxUrl || "").trim().replace(/\/+$/, "");
    if (saved && saved.startsWith("https://") && !isLocalOrTempGateway(saved)) {
      return saved;
    }
    return CLOUD_REMUX_URL;
  }

  /** Retourne une passerelle vidéo réellement joignable (local PC 8787 ou passerelle dynamique/cloud validée saine) — jamais une 503 ! */
  function getHealthyGateway() {
    if (localTurboGatewayUrl) return localTurboGatewayUrl;
    if (cloudGatewayHealthy && resolvedDynamicCloudUrl) return resolvedDynamicCloudUrl;
    if (cloudGatewayHealthy) return getActiveGateway();
    return "";
  }

  /** Passerelle prioritaire 24h/24 pour Voix HD /tts, AD et sous-titres (Cloudflare Worker illimité ou local 8787). */
  function getEdgeGateway() {
    if (localTurboGatewayUrl) return localTurboGatewayUrl;
    if (resolvedDynamicEdgeUrl) return resolvedDynamicEdgeUrl;
    return CLOUD_EDGE_URL;
  }

  let iosVideoPrimed = false;
  let awaitingUserTap = false;
  let currentStreamUsedRemux = false;
  let activePlayGeneration = 0;

  // Déverrouillage SYNCHRONE du <video> pour Safari iPhone/iPad dans le geste tactile d'origine
  // Empêche Safari iOS de bloquer videoEl.play() avec NotAllowedError après les requêtes async (AIOStreams + /hls/start)
  function primeVideoForIOS() {
    unlockTtsAudioContext();
    try {
      videoEl.playsInline = true;
      videoEl.setAttribute("playsinline", "");
      videoEl.setAttribute("webkit-playsinline", "");
      if (!iosVideoPrimed && !videoEl.currentSrc) {
        isSwitchingStream = true;
        // Mini-appel synchrone dans le geste utilisateur pour débloquer l'autoplay Safari iOS
        videoEl.muted = true;
        const p = videoEl.play();
        if (p && typeof p.then === "function") {
          p.then(() => {
            try { videoEl.pause(); } catch {}
            videoEl.muted = false;
            iosVideoPrimed = true;
          }).catch(() => {
            videoEl.muted = false;
          });
        } else {
          videoEl.muted = false;
        }
        setTimeout(() => { isSwitchingStream = false; }, 120);
      } else {
        videoEl.muted = false;
      }
    } catch {}
  }

  // ==================== PINCEFLIX WEB TURBO ENGINE v5.0 (Direct MKV + Dual-A/V + fMP4 Zéro-Disque + HLS) ====================
  let playbackEngineMode = "direct"; // "direct" | "dual-av" | "fmp4" | "hls"
  const sidecarAudio = document.createElement("audio");
  sidecarAudio.id = "pinceflix-sidecar-audio";
  sidecarAudio.preload = "auto";
  sidecarAudio.crossOrigin = "anonymous";
  let sidecarAudioStartSec = 0;
  let sidecarSyncTimer = null;
  let sidecarStartTimer = null;
  let sidecarGen = 0;
  let sidecarStreamUrl = "";
  let sidecarOpts = {};
  let directAvHealthTimer = null;

  videoEl.addEventListener("volumechange", () => {
    if (playbackEngineMode === "dual-av") {
      try { sidecarAudio.volume = Math.max(0, Math.min(1, videoEl.volume)); } catch {}
    }
  });

  function stopSidecarAudio() {
    sidecarGen += 1;
    clearInterval(sidecarSyncTimer);
    sidecarSyncTimer = null;
    clearTimeout(sidecarStartTimer);
    sidecarStartTimer = null;
    clearTimeout(directAvHealthTimer);
    directAvHealthTimer = null;
    try {
      sidecarAudio.oncanplay = null;
      sidecarAudio.onplaying = null;
      sidecarAudio.onwaiting = null;
      sidecarAudio.onerror = null;
      sidecarAudio.pause();
      if (sidecarAudio.getAttribute("src") || sidecarAudio.currentSrc) {
        sidecarAudio.removeAttribute("src");
        sidecarAudio.load();
      }
    } catch {}
    try {
      videoEl.playbackRate = 1.0;
      videoEl.muted = false;
    } catch {}
  }

  function buildGatewayStreamQs(streamUrl, opts = {}) {
    const origIso = inferWebOriginalLanguage(
      state.currentDetail?.originalLanguage || state.currentPreview?.originalLanguage,
      state.currentDetail?.country || state.currentPreview?.country,
      state.currentDetail?.language || state.currentPreview?.language,
      state.currentPreview?.id
    ) || "";
    const isAnimNow = state.currentPreview?.type === "anime"
      || String(state.currentPreview?.id || "").toLowerCase().startsWith("kitsu:")
      || (state.currentDetail?.genres || state.currentPreview?.genres || []).some(g => String(g).toLowerCase().includes("anim"));
    const wantAd = Boolean(opts.wantAudioDesc || state.activeAdMode);
    const wantedMode = wantAd ? "ad" : (opts.desiredLangMode || state.activeLangMode || "vf");
    const allowHevc = opts.forceH264 ? false : canBrowserPlayHevc();
    let qs = `url=${encodeURIComponent(streamUrl)}`;
    if (opts.audioIdx != null) qs += `&audio=${encodeURIComponent(opts.audioIdx)}`;
    if (opts.startSec && opts.startSec >= 0.5) qs += `&t=${Number(opts.startSec).toFixed(2)}`;
    qs += `&lang=${encodeURIComponent(wantedMode)}`;
    if (origIso) qs += `&orig=${encodeURIComponent(origIso)}`;
    if (isAnimNow) qs += `&anim=1`;
    qs += `&hevc=${allowHevc ? "1" : "0"}`;
    if (opts.allowTranscode) qs += `&transcode=1`;
    return { qs, wantedMode, origIso, isAnimNow, allowHevc };
  }

  async function probeAndHydrateTracks(streamUrl, opts, myGen) {
    const gw = getHealthyGateway();
    if (!gw || !cloudGatewayFeatures.probeEndpoint || !streamUrl) return null;
    try {
      const { qs } = buildGatewayStreamQs(streamUrl, opts);
      const r = await fetch(`${gw}/media/probe?${qs}`, { cache: "no-store" });
      if (!r.ok || myGen !== activePlayGeneration || playerOverlay.classList.contains("hidden")) return null;
      const d = await r.json().catch(() => null);
      if (!d || !d.ok || myGen !== activePlayGeneration) return null;
      if (Array.isArray(d.audioTracks) && d.audioTracks.length) {
        state.activeAudioTracks = d.audioTracks;
        if (state.selectedAudioIdx == null) {
          state.selectedAudioIdx = opts.audioIdx != null ? opts.audioIdx : (d.recommendedAudio ?? d.defaultAudio ?? 0);
        }
      }
      if (Number(d.duration) > 1 && (!Number.isFinite(videoEl.duration) || videoEl.duration <= 0)) {
        state.hlsTotalDuration = Number(d.duration);
        nfSeek.max = String(state.hlsTotalDuration);
        nfTimeDur.textContent = formatShortTime(state.hlsTotalDuration);
      }
      if (Array.isArray(d.subtitleTracks) && d.subtitleTracks.length && (state.activeLangMode === "vostfr" || state.voiceStActive) && !state.selectedSubUrl && !state.embeddedSubs.length) {
        fetch(`${gw}/sub/extract?url=${encodeURIComponent(streamUrl)}`, { cache: "no-store" })
          .then(sr => sr.ok ? sr.json() : null)
          .then(sd => {
            if (!sd || !sd.ok || myGen !== activePlayGeneration) return;
            state.embeddedSubs = (sd.subtitleTracks || []).map(st => Object.assign({}, st, { fullUrl: `${gw}${st.url}` }));
            const picked = resolvePreferredSubTrack();
            if (picked && !state.selectedSubUrl) {
              state.selectedSubUrl = picked.url;
              state.selectedSubIsEmbedded = picked.isEmbedded;
              state.selectedSubLabel = picked.label;
              loadSubtitleCues(picked.url, picked.isEmbedded);
            }
            if (!avDrawer.classList.contains("hidden")) renderPlayerAvDrawer();
          })
          .catch(() => {});
      }
      updatePlayerStatusLine();
      if (!avDrawer.classList.contains("hidden")) renderPlayerAvDrawer();
      return d;
    } catch {
      return null;
    }
  }

  function startDualAvEngine(streamUrl, startSec, opts = {}, myGen = activePlayGeneration) {
    const gw = getHealthyGateway();
    if (!gw || !cloudGatewayFeatures.audioStream) {
      startProgressiveFmp4Engine(streamUrl, startSec, opts, myGen);
      return;
    }
    stopSidecarAudio();
    const mySideGen = sidecarGen;
    playbackEngineMode = "dual-av";
    currentStreamUsedRemux = false;
    state.hlsStartOffset = 0;
    sidecarStreamUrl = streamUrl;
    sidecarOpts = Object.assign({}, opts);
    sidecarAudioStartSec = Math.max(0, Number(startSec || 0));

    const keepDirectVideo = Boolean(opts.keepDirectVideo && videoEl.readyState >= 2 && videoEl.videoWidth > 0 && videoEl.src === streamUrl);
    if (!keepDirectVideo) {
      isSwitchingStream = true;
      videoEl.removeAttribute("crossorigin");
      videoEl.muted = true;
      videoEl.src = streamUrl;
      videoEl.load();
      setTimeout(() => { isSwitchingStream = false; }, 120);
    } else {
      videoEl.muted = true;
      try { videoEl.pause(); } catch {}
    }

    const { qs } = buildGatewayStreamQs(streamUrl, Object.assign({}, opts, { startSec: sidecarAudioStartSec }));
    const audioUrl = `${gw}/audio/stream?${qs}&sw=${Date.now()}`;
    sidecarAudio.volume = Math.max(0, Math.min(1, videoEl.volume || 1));
    sidecarAudio.muted = false;
    sidecarAudio.src = audioUrl;
    sidecarAudio.load();

    setSpinner(true, keepDirectVideo ? "" : "Synchronisation Vidéo directe + Audio HD…");
    updatePlayerStatusLine();
    probeAndHydrateTracks(streamUrl, opts, myGen);

    let locked = false;
    const seekVideoOnce = () => {
      if (myGen !== activePlayGeneration || mySideGen !== sidecarGen) return;
      if (!keepDirectVideo && sidecarAudioStartSec >= 1) {
        try { videoEl.currentTime = sidecarAudioStartSec; } catch {}
      }
    };
    if (!keepDirectVideo) {
      videoEl.addEventListener("loadedmetadata", seekVideoOnce, { once: true });
    }

    const tryLockStart = () => {
      if (locked || myGen !== activePlayGeneration || mySideGen !== sidecarGen || playerOverlay.classList.contains("hidden")) return;
      if (videoEl.readyState >= 2 && sidecarAudio.readyState >= 2) {
        locked = true;
        clearTimeout(sidecarStartTimer);
        clearTimeout(playbackCheckTimer);
        setSpinner(false, "");
        clearVideoFreezeFrame(false);
        const targetT = sidecarAudioStartSec + (sidecarAudio.currentTime || 0);
        if (Math.abs((videoEl.currentTime || 0) - targetT) > 0.25) {
          try { videoEl.currentTime = targetT; } catch {}
        }
        videoEl.muted = true;
        videoEl.playbackRate = 1.0;
        videoEl.play().catch(() => {});
        sidecarAudio.play().catch(() => {});
        syncPlayPauseButtonUi(false);
        updatePlayerStatusLine();
      }
    };

    videoEl.addEventListener("canplay", tryLockStart, { once: true });
    sidecarAudio.oncanplay = tryLockStart;
    sidecarAudio.onplaying = () => {
      if (myGen !== activePlayGeneration || mySideGen !== sidecarGen) return;
      if (locked && videoEl.paused && !playerOverlay.classList.contains("hidden")) {
        videoEl.play().catch(() => {});
      }
      setSpinner(false, "");
    };
    sidecarAudio.onwaiting = () => {
      if (myGen !== activePlayGeneration || mySideGen !== sidecarGen || !locked) return;
      if (!videoEl.paused) {
        try { videoEl.pause(); } catch {}
      }
    };
    sidecarAudio.onerror = () => {
      if (myGen !== activePlayGeneration || mySideGen !== sidecarGen || playerOverlay.classList.contains("hidden")) return;
      stopSidecarAudio();
      startProgressiveFmp4Engine(streamUrl, realCurrentTime() || sidecarAudioStartSec, opts, myGen);
    };

    // Gouverneur de synchronisation A/V ±40 ms (zéro coupure audio, micro-rattrapage imperceptible)
    sidecarSyncTimer = setInterval(() => {
      if (myGen !== activePlayGeneration || mySideGen !== sidecarGen || playbackEngineMode !== "dual-av") return;
      if (playerOverlay.classList.contains("hidden")) return;
      if (!locked) { tryLockStart(); return; }
      if (videoEl.paused) {
        if (!sidecarAudio.paused) { try { sidecarAudio.pause(); } catch {} }
        return;
      }
      if (sidecarAudio.paused && sidecarAudio.readyState >= 2) {
        sidecarAudio.play().catch(() => {});
        return;
      }
      if (sidecarAudio.readyState < 2) return;
      const expectedVidT = sidecarAudioStartSec + (sidecarAudio.currentTime || 0);
      const drift = expectedVidT - (videoEl.currentTime || 0);
      if (Math.abs(drift) >= 0.35) {
        try { videoEl.currentTime = expectedVidT; videoEl.playbackRate = 1.0; } catch {}
      } else if (Math.abs(drift) >= 0.04) {
        videoEl.playbackRate = drift > 0 ? 1.03 : 0.97;
      } else if (videoEl.playbackRate !== 1.0) {
        videoEl.playbackRate = 1.0;
      }
    }, 250);

    sidecarStartTimer = setTimeout(() => {
      if (!locked && myGen === activePlayGeneration && mySideGen === sidecarGen && !playerOverlay.classList.contains("hidden")) {
        stopSidecarAudio();
        startProgressiveFmp4Engine(streamUrl, sidecarAudioStartSec, opts, myGen);
      }
    }, 9000);
  }

  async function startProgressiveFmp4Engine(streamUrl, startSec, opts = {}, myGen = activePlayGeneration) {
    const gw = getHealthyGateway();
    if (!gw || !cloudGatewayFeatures.fmp4Stream || isAppleSafariBrowser()) {
      playStreamViaHlsGateway(state.activeStreamIdx, opts, myGen);
      return;
    }
    stopSidecarAudio();
    destroyHls();
    playbackEngineMode = "fmp4";
    currentStreamUsedRemux = true;
    const effStartSec = Math.max(0, Math.floor(startSec || 0));
    state.hlsStartOffset = effStartSec;
    state.embeddedSubsAbsolute = true;

    captureVideoFreezeFrame();
    setSpinner(true, opts.isExplicitSeek ? "" : "Lancement du flux continu…");

    // Sondage rapide (< 0.25s) : durée, pistes audio + détection HEVC incompatible avant d'ouvrir le flux
    const probe = await probeAndHydrateTracks(streamUrl, opts, myGen);
    if (myGen !== activePlayGeneration || playerOverlay.classList.contains("hidden")) return;

    const allowHevc = opts.forceH264 ? false : canBrowserPlayHevc();
    if (probe && !allowHevc && (probe.vCodec === "hevc" || probe.vCodec === "h265")) {
      const altH264Idx = state.activeStreams.findIndex((cand, ci) => {
        if (ci === state.activeStreamIdx || failedWebStreamIndices.has(ci) || !cand?.url) return false;
        const b = `${cand.name || ""} ${cand.title || ""} ${cand.description || ""} ${cand.behaviorHints?.filename || ""}`;
        return !/\b(hevc|x265|h\.?265|10bit|10-bit|dv|dolby\s*vision)\b/i.test(b);
      });
      if (altH264Idx >= 0) {
        failedWebStreamIndices.add(state.activeStreamIdx);
        playStreamAtIndex(altH264Idx, Object.assign({}, opts, { audioIdx: null }));
        return;
      }
      opts = Object.assign({}, opts, { allowTranscode: true });
    }

    const { qs } = buildGatewayStreamQs(streamUrl, Object.assign({}, opts, { startSec: effStartSec }));
    const fmp4Url = `${gw}/stream/fmp4?${qs}&sw=${Date.now()}`;
    updatePlayerStatusLine();
    attachHlsOrDirect(fmp4Url, false, myGen);

    playbackCheckTimer = setTimeout(() => {
      if (myGen !== activePlayGeneration || awaitingUserTap || playerOverlay.classList.contains("hidden")) return;
      const noVideo = videoEl.videoWidth === 0;
      if ((videoEl.readyState < 2 && videoEl.currentTime < 0.25) || videoEl.error || (videoEl.currentTime >= 0.4 && noVideo)) {
        playStreamViaHlsGateway(state.activeStreamIdx, opts, myGen);
      }
    }, 10000);
  }

  function scheduleDirectAvHealthCheck(myGen, streamUrl, opts) {
    clearTimeout(directAvHealthTimer);
    directAvHealthTimer = setTimeout(() => {
      if (myGen !== activePlayGeneration || playbackEngineMode !== "direct" || playerOverlay.classList.contains("hidden") || awaitingUserTap) return;
      if (videoEl.paused) return;
      const vW = videoEl.videoWidth || 0;
      const aBytes = videoEl.webkitAudioDecodedByteCount;
      const healthyGw = getHealthyGateway();
      // 1) Écran noir / codec vidéo non décodé -> bascule immédiate sur Flux continu fMP4 / source H.264 !
      if (vW === 0 && videoEl.readyState >= 2) {
        if (healthyGw) {
          startProgressiveFmp4Engine(streamUrl, realCurrentTime(), Object.assign({}, opts, { forceH264: true }), myGen);
        } else {
          tryNextSourceOrFallback("vidéo non décodée");
        }
        return;
      }
      // 2) Vidéo OK mais audio muet (TrueHD / DTS / AC-3 / E-AC-3) -> promotion INSTANTANÉE en Audio HD ou bascule sur source sonore !
      if (vW > 0 && typeof aBytes === "number" && aBytes === 0 && videoEl.currentTime > 0.65) {
        if (healthyGw && cloudGatewayFeatures.audioStream) {
          startDualAvEngine(streamUrl, videoEl.currentTime, Object.assign({}, opts, { keepDirectVideo: true }), myGen);
        } else if (healthyGw) {
          startProgressiveFmp4Engine(streamUrl, videoEl.currentTime, opts, myGen);
        } else {
          tryNextSourceOrFallback("piste audio incompatible (DTS/TrueHD)");
        }
        return;
      }
      // 3) Vidéo + Audio 100 % OK en Direct natif ! Hydrate les pistes en arrière-plan (0.2s) et aligne si MULTI piste #0 != langue demandée
      if (vW > 0 && healthyGw && cloudGatewayFeatures.probeEndpoint) {
        probeAndHydrateTracks(streamUrl, opts, myGen).then((d) => {
          if (!d || myGen !== activePlayGeneration || playbackEngineMode !== "direct" || playerOverlay.classList.contains("hidden")) return;
          if (Array.isArray(d.audioTracks) && d.audioTracks.length > 1 && typeof d.recommendedAudio === "number" && d.recommendedAudio > 0 && cloudGatewayFeatures.audioStream) {
            state.selectedAudioIdx = d.recommendedAudio;
            startDualAvEngine(streamUrl, videoEl.currentTime || 0, Object.assign({}, opts, {
              audioIdx: d.recommendedAudio,
              keepDirectVideo: true
            }), myGen);
          }
        });
      }
    }, 1250);
  }

  function destroyHls() {
    stopSidecarAudio();
    if (activeHlsAbort) {
      try { activeHlsAbort.abort(); } catch {}
      activeHlsAbort = null;
    }
    if (activeHlsInstance) {
      try { activeHlsInstance.destroy(); } catch {}
      activeHlsInstance = null;
    }
  }

  function attemptVideoPlay() {
    awaitingUserTap = false;
    videoEl.muted = false;
    const p = videoEl.play();
    if (p && typeof p.catch === "function") {
      p.catch((err) => {
        if (err && err.name === "NotAllowedError") {
          // Safari iOS demande un tap (ex: Mode économie d'énergie) : NE PAS sauter la source !
          awaitingUserTap = true;
          clearTimeout(playbackCheckTimer);
          setSpinner(false, "");
          btnPlayPause.innerHTML = ICON_PLAY_SVG;
          showHud(false);
          showToast("Appuyez sur ▶ pour démarrer la lecture");
        }
      });
    }
  }

  const videoFreezeCanvas = document.getElementById("video-freeze-canvas");
  const videoFreezeBackdrop = document.getElementById("video-freeze-backdrop");
  let freezeClearTimer = null;

  function captureVideoFreezeFrame() {
    clearTimeout(freezeClearTimer);
    let capturedCanvas = false;
    try {
      if (videoFreezeCanvas && videoEl && videoEl.readyState >= 2 && videoEl.videoWidth > 0 && videoEl.videoHeight > 0) {
        const vw = videoEl.videoWidth;
        const vh = videoEl.videoHeight;
        if (videoFreezeCanvas.width !== vw || videoFreezeCanvas.height !== vh) {
          videoFreezeCanvas.width = vw;
          videoFreezeCanvas.height = vh;
        }
        const ctx = videoFreezeCanvas.getContext("2d");
        if (ctx) {
          ctx.drawImage(videoEl, 0, 0, vw, vh);
          // Vérifier que le plan matériel Safari n'a pas renvoyé un canvas totalement noir/vide
          let hasNonBlackPixel = false;
          try {
            const pts = [
              [Math.floor(vw * 0.5), Math.floor(vh * 0.5)],
              [Math.floor(vw * 0.25), Math.floor(vh * 0.35)],
              [Math.floor(vw * 0.75), Math.floor(vh * 0.35)],
              [Math.floor(vw * 0.35), Math.floor(vh * 0.7)],
              [Math.floor(vw * 0.65), Math.floor(vh * 0.7)]
            ];
            for (const [px, py] of pts) {
              const d = ctx.getImageData(px, py, 1, 1).data;
              if (d[3] > 10 && (d[0] > 8 || d[1] > 8 || d[2] > 8)) {
                hasNonBlackPixel = true;
                break;
              }
            }
          } catch {
            // Canvas tainté mais dessiné visuellement à l'écran -> ok !
            hasNonBlackPixel = true;
          }
          if (hasNonBlackPixel) {
            videoFreezeCanvas.classList.remove("hidden", "fading");
            if (videoFreezeBackdrop) videoFreezeBackdrop.classList.add("hidden");
            capturedCanvas = true;
          }
        }
      }
    } catch {
      capturedCanvas = false;
    }
    if (!capturedCanvas && videoFreezeBackdrop) {
      const bg = state.currentDetail?.background || state.currentPreview?.background || state.currentDetail?.poster || state.currentPreview?.poster || "";
      if (bg) {
        videoFreezeBackdrop.src = bg;
        videoFreezeBackdrop.classList.remove("hidden", "fading");
      }
    }
  }

  function clearVideoFreezeFrame(immediate = false) {
    clearTimeout(freezeClearTimer);
    if (immediate) {
      videoFreezeCanvas?.classList.add("hidden");
      videoFreezeCanvas?.classList.remove("fading");
      videoFreezeBackdrop?.classList.add("hidden");
      videoFreezeBackdrop?.classList.remove("fading");
      return;
    }
    videoFreezeCanvas?.classList.add("fading");
    videoFreezeBackdrop?.classList.add("fading");
    freezeClearTimer = setTimeout(() => {
      videoFreezeCanvas?.classList.add("hidden");
      videoFreezeCanvas?.classList.remove("fading");
      videoFreezeBackdrop?.classList.add("hidden");
      videoFreezeBackdrop?.classList.remove("fading");
    }, 150);
  }

  let videoBlackCheckTimer = null;

  function scheduleVideoTrackCheck(myGen) {
    clearTimeout(videoBlackCheckTimer);
    videoBlackCheckTimer = setTimeout(() => {
      if (myGen !== activePlayGeneration || playerOverlay.classList.contains("hidden") || isSwitchingStream || awaitingUserTap) return;
      if (!videoEl.paused && videoEl.readyState >= 2 && videoEl.videoWidth === 0) {
        // Audio seul / écran noir (codec vidéo non décodé par le navigateur, ex. HEVC sur Chrome/Firefox) -> récupération auto !
        if (!currentStreamUsedRemux && getActiveGateway() && state.activeStreams.length) {
          triedCount = Math.max(0, triedCount - 1);
          playStreamAtIndex(state.activeStreamIdx, {
            forceRemux: true,
            forceH264: true,
            desiredLangMode: state.activeLangMode,
            wantAudioDesc: state.activeAdMode,
            startSec: state.pendingResumeSeconds > 2 ? state.pendingResumeSeconds : undefined
          });
        } else {
          tryNextSourceOrFallback("vidéo non décodée");
        }
      }
    }, 2200);
  }

  async function attachHlsOrDirect(playUrl, isHls, myGen = activePlayGeneration) {
    // Capture l'image actuelle avant de changer la source : ZÉRO écran noir !
    isSwitchingStream = true;
    awaitingUserTap = false;
    clearTimeout(videoBlackCheckTimer);
    const canNativeHls = isHls && videoEl.canPlayType("application/vnd.apple.mpegurl") !== "";
    const gwBase = getActiveGateway();
    const isOwnGateway = Boolean(gwBase && playUrl && playUrl.startsWith(gwBase));
    try {
      // Sur Safari HLS natif, ne pas imposer crossOrigin="anonymous" (évite tout blocage CORS WebKit sur segments .ts/.m3u8 !)
      if (isHls && isOwnGateway && !canNativeHls) {
        videoEl.crossOrigin = "anonymous";
      } else {
        videoEl.removeAttribute("crossorigin");
      }
      if (!canNativeHls && (videoEl.getAttribute("src") || videoEl.currentSrc)) {
        videoEl.pause();
        videoEl.removeAttribute("src");
        videoEl.load();
      }
    } catch {}

    const finalUrl = isHls
      ? `${playUrl}${playUrl.includes("?") ? "&" : "?"}sw=${Date.now()}`
      : playUrl;

    const releaseGuard = () => {
      setTimeout(() => { isSwitchingStream = false; }, 120);
    };

    if (isHls) {
      if (canNativeHls) {
        videoEl.src = finalUrl;
        try { videoEl.load(); } catch {}
        releaseGuard();
        attemptVideoPlay();
        const retryPlay = () => {
          if (videoEl.paused && !awaitingUserTap && !playerOverlay.classList.contains("hidden")) {
            attemptVideoPlay();
          }
        };
        videoEl.addEventListener("loadeddata", retryPlay, { once: true });
        videoEl.addEventListener("canplay", retryPlay, { once: true });
      } else {
        if (!window.Hls) {
          await ensureHlsJsLoaded();
          if (myGen !== activePlayGeneration || playerOverlay.classList.contains("hidden")) return;
        }
        if (window.Hls && window.Hls.isSupported()) {
          let netRetries = 0;
          let mediaRetries = 0;
          activeHlsInstance = new window.Hls({
            enableWorker: true,
            lowLatencyMode: false,
            startFragPrefetch: true,
            backBufferLength: 90,
            maxBufferLength: 45,
            maxMaxBufferLength: 120,
            maxBufferHole: 1.5,
            highBufferWatchdogPeriod: 3,
            nudgeMaxRetry: 12,
            fragLoadingMaxRetry: 8,
            fragLoadingRetryDelay: 700,
            fragLoadingTimeOut: 25000,
            manifestLoadingMaxRetry: 6,
            manifestLoadingTimeOut: 18000,
            levelLoadingMaxRetry: 6,
            levelLoadingTimeOut: 18000
          });
          activeHlsInstance.loadSource(finalUrl);
          activeHlsInstance.attachMedia(videoEl);
          releaseGuard();
          activeHlsInstance.on(window.Hls.Events.MANIFEST_PARSED, () => {
            if (myGen !== activePlayGeneration) return;
            const muxPos = state.muxedAudioIndices.indexOf(state.selectedAudioIdx);
            if (state.multiAudioMuxed && muxPos >= 0 && activeHlsInstance.audioTracks?.length > muxPos) {
              activeHlsInstance.audioTrack = muxPos;
            }
            attemptVideoPlay();
          });
          activeHlsInstance.on(window.Hls.Events.FRAG_BUFFERED, () => {
            if (myGen !== activePlayGeneration) return;
            // Un fragment vidéo vient d'être chargé : prolonge la fenêtre de démarrage si le lecteur décode encore
            if (videoEl.readyState >= 2 && videoEl.videoWidth > 0) {
              clearVideoFreezeFrame(false);
            }
          });
          activeHlsInstance.on(window.Hls.Events.ERROR, (_, data) => {
            if (!data || !activeHlsInstance || myGen !== activePlayGeneration) return;
            // Codec vidéo incompatible MSE (ex. HEVC sur Chrome sans décodeur) -> bascule immédiate sans attendre !
            if (data.details === "bufferAddCodecError" || data.details === "manifestIncompatibleCodecsError") {
              tryNextSourceOrFallback("codec vidéo non supporté");
              return;
            }
            if (!data.fatal) return;
            if (data.type === window.Hls.ErrorTypes.NETWORK_ERROR && netRetries < 3) {
              netRetries += 1;
              setTimeout(() => { try { activeHlsInstance?.startLoad(); } catch {} }, 600 * netRetries);
              return;
            }
            if (data.type === window.Hls.ErrorTypes.MEDIA_ERROR && mediaRetries < 2) {
              mediaRetries += 1;
              try {
                if (mediaRetries === 2) activeHlsInstance.swapAudioCodec();
                activeHlsInstance.recoverMediaError();
              } catch {}
              return;
            }
            tryNextSourceOrFallback("erreur HLS");
          });
        } else {
          videoEl.src = finalUrl;
          videoEl.load();
          releaseGuard();
          attemptVideoPlay();
        }
      }
    } else {
      videoEl.src = finalUrl;
      videoEl.load();
      releaseGuard();
      attemptVideoPlay();
    }
  }

  async function playStreamAtIndex(idx, opts = {}) {
    warmUpWebNeuralGateway();
    if (!state.activeStreams.length || playerOverlay.classList.contains("hidden")) return;
    const myGen = ++activePlayGeneration;
    destroyHls();
    clearTimeout(playbackCheckTimer);
    clearTimeout(videoBlackCheckTimer);

    const safeIdx = idx % state.activeStreams.length;
    state.activeStreamIdx = safeIdx;
    const st = state.activeStreams[safeIdx];
    const streamUrl = st.url;
    if (!isSafeDirectStream(st, Boolean(state.isLiveTvPlayback))) {
      failedWebStreamIndices.add(safeIdx);
      tryNextSourceOrFallback("Flux bloqué par le Bouclier Anti-P2P & HTTPS");
      return;
    }
    // Masquer immédiatement tout encart fin d'épisode dès le lancement d'une nouvelle source + garde anti-réapparition 6,5 s !
    webNextEpTransitionGuardUntil = Date.now() + 6500;
    cancelWebNextEpCountdown();
    endBackdropEl?.classList.add("hidden");
    nextEpCard?.classList.remove("is-ended");
    nextEpCard?.classList.add("hidden");
    endSugOverlay?.classList.add("hidden");
    btnSkipSeg?.classList.add("hidden");
    if (state.currentEpisodeId && streamUrl) {
      webPlayedEpisodeUrls.set(streamUrl, state.currentEpisodeId);
    }
    state.currentStreamUrl = streamUrl;
    if (!state.isLiveTvPlayback && state.currentPreview) {
      saveLastUsedStreamForItem(state.currentPreview, st);
    }
    triedCount += 1;

    const links = externalUrls(streamUrl);
    document.getElementById("center-vlc").href = links.vlc;
    document.getElementById("center-outplayer").href = links.outplayer;
    document.getElementById("center-infuse").href = links.infuse;

    nfSubline.textContent = "";
    renderPlayerSourcesDrawer();
    mkvNotice.classList.add("hidden");

    let remuxBase = getHealthyGateway();
    const stDesc = `${st.name || ""} ${st.description || ""} ${st.title || ""} ${st.behaviorHints?.filename || ""}`;
    const allowHevc = opts.forceH264 ? false : canBrowserPlayHevc();
    const canMkv = canBrowserPlayMkvDirectly();
    const canDolby = canBrowserPlayDolbyAudio();
    const looksHevc = /\b(dv|dolby\s*vision|dovi|hdr10\+|10bit|10-bit|hevc|x265|h\.?265)\b/i.test(stDesc);
    const looksBrowserUnsupportedAudio = /\b(dts|dts[\s._-]?hd|dts[\s._-]?x|truehd|true[\s._-]?hd|mlp|lpcm)\b/i.test(stDesc);
    const looksDolbyAc3 = /\b(ac3|ac-3|eac3|e-ac-3|dd\+|ddp|dd5|atmos)\b/i.test(stDesc);
    const isMultiStream = /\b(multi|dual)\b/i.test(stDesc);
    const isOldBrokenRender = Boolean(cloudGatewayVersion && cloudGatewayVersion.startsWith("3.2"));
    const wantAdEarly = Boolean(opts.wantAudioDesc || state.activeAdMode);
    const wantedModeEarly = wantAdEarly ? "ad" : (opts.desiredLangMode || state.activeLangMode || "vf");
    const isDirectContainer = /\.(mp4|m4v|m3u8|webm)(\?|$)/i.test(streamUrl)
      || ((/\.(mp4|m4v|webm)\b/i.test(stDesc) || /\bmp4\b/i.test(stDesc)) && !/\b(avi)\b/i.test(stDesc));
    const isDirectMkvEligible = canMkv && !/\b\.?avi\b/i.test(stDesc) && !/\.avi(\?|$)/i.test(streamUrl);
    const videoDirectlyDecodable = (allowHevc || !looksHevc) && (isDirectContainer || isDirectMkvEligible);
    const audioDirectlyDecodable = !looksBrowserUnsupportedAudio && ((canDolby && isDirectContainer) || !looksDolbyAc3);
    const needsAlternateAudioTrack = opts.audioIdx != null
      || wantAdEarly
      || (wantedModeEarly === "vostfr" && isMultiStream && !/\bvostfr\b/i.test(stDesc));

    // TIER 1 : LECTURE DIRECTE NATIVE (0 ms serveur, 100 % débit CDN, 100 % son garanti — jamais DTS/TrueHD/AC3 MKV muet !)
    const canPlayDirectInBrowser = (!opts.forceRemux
      && !needsAlternateAudioTrack
      && videoDirectlyDecodable
      && audioDirectlyDecodable)
      || isOldBrokenRender;

    // CRITIQUE SAFARI / MKV : si le flux nécessite la passerelle (MKV sur iPhone/iPad Safari, audio AC3/DTS, HEVC)
    // et qu'elle n'est pas encore résolue au démarrage, attendre sa découverte en direct AVANT de conclure "sans passerelle" !
    if (!canPlayDirectInBrowser && !remuxBase) {
      setSpinner(true, "Connexion à la passerelle vidéo…");
      nfSubline.textContent = "Connexion à la passerelle vidéo…";
      await wakeCloudGateway(true);
      if (myGen !== activePlayGeneration || playerOverlay.classList.contains("hidden")) return;
      remuxBase = getHealthyGateway();
    }

    // TIER 2 : VIDÉO DIRECTE NATIVE + AUDIO HD SYNCHRONISÉ (pour MKV Dolby AC3/EAC3/DTS ou MULTI VF/VOSTFR/AD sur Chrome/Edge/Brave)
    const canPlayDualAv = !opts.forceRemux
      && !canPlayDirectInBrowser
      && !state.isLiveTvPlayback
      && canMkv
      && videoDirectlyDecodable
      && Boolean(remuxBase && cloudGatewayFeatures.audioStream);

    if (canPlayDirectInBrowser) {
      playbackEngineMode = "direct";
      currentStreamUsedRemux = false;
      state.activeAudioTracks = [];
      state.embeddedSubs = [];
      state.selectedAudioIdx = null;
      state.hlsStartOffset = 0;
      state.embeddedSubsAbsolute = false;
      state.hlsTotalDuration = 0;
      if (state.userSubPref !== "off" && state.selectedSubUrl) {
        loadSubtitleCues(state.selectedSubUrl, false);
      }
      setSpinner(true, "");
      updatePlayerStatusLine();
      attachHlsOrDirect(streamUrl, /\.m3u8(\?|$)/i.test(streamUrl), myGen);
      videoEl.addEventListener("playing", () => {
        if (myGen === activePlayGeneration && playbackEngineMode === "direct") {
          scheduleDirectAvHealthCheck(myGen, streamUrl, opts);
        }
      }, { once: true });
      playbackCheckTimer = setTimeout(() => {
        if (myGen !== activePlayGeneration || awaitingUserTap || playerOverlay.classList.contains("hidden")) return;
        const noVideo = videoEl.videoWidth === 0;
        if ((videoEl.readyState < 2 && videoEl.currentTime < 0.25) || videoEl.error || (videoEl.currentTime >= 0.4 && noVideo)) {
          if (remuxBase && !opts.forceRemux) {
            startProgressiveFmp4Engine(streamUrl, opts.startSec || 0, Object.assign({}, opts, { forceRemux: true, forceH264: noVideo }), myGen);
          } else {
            tryNextSourceOrFallback(noVideo ? "vidéo non décodée" : "délai dépassé");
          }
        }
      }, 6500);
      return;
    }

    if (canPlayDualAv) {
      const startPos = opts.startSec && opts.startSec >= 2 ? Number(opts.startSec) : 0;
      if (state.userSubPref !== "off" && state.selectedSubUrl) {
        loadSubtitleCues(state.selectedSubUrl, false);
      }
      startDualAvEngine(streamUrl, startPos, opts, myGen);
      return;
    }

    // TIER 3 : FLUX CONTINU PROGRESSIF fMP4 ZÉRO-DISQUE (Chrome/Edge/Firefox : 0 Mo /tmp, 0 SIGSTOP, 0 micro-coupure HLS !)
    if (remuxBase && cloudGatewayFeatures.fmp4Stream && !isAppleSafariBrowser() && !opts.forceHls) {
      const startPos = opts.startSec && opts.startSec >= 2 ? Number(opts.startSec) : 0;
      if (state.userSubPref !== "off" && state.selectedSubUrl) {
        loadSubtitleCues(state.selectedSubUrl, false);
      }
      startProgressiveFmp4Engine(streamUrl, startPos, opts, myGen);
      return;
    }

    if (remuxBase) {
      playStreamViaHlsGateway(safeIdx, opts, myGen);
      return;
    }

    playbackEngineMode = "direct";
    currentStreamUsedRemux = false;
    setSpinner(true, "Chargement du flux...");
    updatePlayerStatusLine();
    attachHlsOrDirect(streamUrl, /\.m3u8(\?|$)/i.test(streamUrl), myGen);
    playbackCheckTimer = setTimeout(() => {
      if (myGen !== activePlayGeneration || awaitingUserTap || playerOverlay.classList.contains("hidden")) return;
      const noVideo = videoEl.videoWidth === 0;
      if ((videoEl.readyState < 2 && videoEl.currentTime < 0.25) || videoEl.error || (videoEl.currentTime >= 0.4 && noVideo)) {
        tryNextSourceOrFallback(noVideo ? "vidéo non décodée" : "délai dépassé", true);
      }
    }, 9000);
  }

  async function playStreamViaHlsGateway(safeIdx, opts = {}, myGen = activePlayGeneration) {
    const remuxBase = getHealthyGateway();
    const st = state.activeStreams[safeIdx];
    if (!remuxBase || !st || !st.url) {
      tryNextSourceOrFallback("passerelle cloud indisponible");
      return;
    }
    const streamUrl = st.url;
    const allowHevc = opts.forceH264 ? false : canBrowserPlayHevc();
    const wantAdEarly = Boolean(opts.wantAudioDesc || state.activeAdMode);
    const wantedModeEarly = wantAdEarly ? "ad" : (opts.desiredLangMode || state.activeLangMode || "vf");
    playbackEngineMode = "hls";
    {
      currentStreamUsedRemux = true;
      // Geler la dernière frame lors d'un seek (et afficher l'affiche uniquement au tout début, jamais par-dessus la vidéo !)
      captureVideoFreezeFrame();
      // Couper proprement l'ancienne session <video> derrière le gel d'image AVANT /hls/start (évite 404 Render -> faux mkvNotice)
      isSwitchingStream = true;
      clearTimeout(stallRecoveryTimer);
      try {
        videoEl.pause();
        if (videoEl.getAttribute("src") || videoEl.currentSrc) {
          videoEl.removeAttribute("src");
          videoEl.load();
        }
      } catch {}

      setSpinner(true, opts.isExplicitSeek ? "" : "Lancement du flux...");
      const ctrl = new AbortController();
      activeHlsAbort = ctrl;
      const startFetchTimeout = setTimeout(() => {
        try { ctrl.abort(); } catch {}
      }, 22000);
      let httpStatus = 0;
      let errMsg = "";
      try {
        const effStartSec = (opts.isExplicitSeek && opts.startSec != null)
          ? Math.max(0, Math.floor(opts.startSec))
          : (opts.startSec && opts.startSec >= 2 ? Math.floor(opts.startSec) : 0);
        const origIso = inferWebOriginalLanguage(state.currentPreview?.originalLanguage, state.currentPreview?.country, state.currentPreview?.language, state.currentPreview?.id) || "";
        const isAnimNow = state.currentPreview?.type === "anime"
          || String(state.currentPreview?.id || "").toLowerCase().startsWith("kitsu:")
          || (state.currentPreview?.genres || []).some(g => String(g).toLowerCase().includes("anim"));

        // Utilise instantanément la session HLS déjà pré-démarrée sur la fiche (0 ms d'attente /hls/start !)
        let data = null;
        if (opts.audioIdx == null && !opts.isExplicitSeek) {
          const preKey = buildPrestartKey(streamUrl, wantedModeEarly, origIso, isAnimNow, effStartSec, allowHevc);
          const cachedPre = webPrestartedHlsCache.get(preKey);
          if (cachedPre && (Date.now() - cachedPre.ts) < 150000) {
            data = cachedPre.data;
            httpStatus = 200;
            clearTimeout(startFetchTimeout);
          } else if (webPrestartInFlight.has(preKey)) {
            const awaited = await webPrestartInFlight.get(preKey);
            if (myGen !== activePlayGeneration || ctrl.signal.aborted || playerOverlay.classList.contains("hidden")) return;
            if (awaited && awaited.ok && awaited.playlistUrl) {
              data = awaited;
              httpStatus = 200;
              clearTimeout(startFetchTimeout);
            }
          }
        }

        if (!data) {
          let qs = `url=${encodeURIComponent(streamUrl)}`;
          if (opts.audioIdx != null) qs += `&audio=${encodeURIComponent(opts.audioIdx)}`;
          if (effStartSec >= 2 || (opts.isExplicitSeek && opts.startSec != null)) qs += `&t=${effStartSec}`;
          if (opts.isExplicitSeek && state.cues && state.cues.length > 0) qs += `&skip_subs=1`;
          qs += `&lang=${encodeURIComponent(wantedModeEarly)}`;
          if (origIso) qs += `&orig=${encodeURIComponent(origIso)}`;
          if (isAnimNow) qs += `&anim=1`;
          qs += `&hevc=${allowHevc ? "1" : "0"}`;
          qs += `&single=1`;
          const resp = await fetch(`${remuxBase}/hls/start?${qs}`, { signal: ctrl.signal });
          clearTimeout(startFetchTimeout);
          httpStatus = resp.status;
          data = await resp.json().catch(() => ({}));
          if (myGen !== activePlayGeneration || ctrl.signal.aborted || playerOverlay.classList.contains("hidden")) return;
          if (!resp.ok || !data.ok || !data.playlistUrl) {
            errMsg = data.error || `HTTP ${resp.status}`;
            throw new Error(errMsg);
          }
          cloudGatewayAwakeConfirmed = true;
        }

        // Protection anti-écran noir : si le navigateur ne décode pas HEVC mais que le serveur a renvoyé copy-hevc,
        // basculer immédiatement vers une source H.264 compatible !
        if (!allowHevc && /hevc/i.test(String(data.mode || ""))) {
          const altH264Idx = state.activeStreams.findIndex((cand, ci) => {
            if (ci === safeIdx || failedWebStreamIndices.has(ci) || !cand?.url) return false;
            const b = `${cand.name || ""} ${cand.title || ""} ${cand.description || ""} ${cand.behaviorHints?.filename || ""}`;
            return !/\b(hevc|x265|h\.?265|10bit|10-bit|dv|dolby\s*vision)\b/i.test(b);
          });
          if (altH264Idx >= 0) {
            failedWebStreamIndices.add(safeIdx);
            playStreamAtIndex(altH264Idx, Object.assign({}, opts, { audioIdx: null }));
            return;
          }
        }

        state.activeAudioTracks = data.audioTracks || [];
        state.selectedAudioIdx = data.selectedAudio ?? 0;
        state.multiAudioMuxed = Boolean(data.multiAudioMuxed);
        state.muxedAudioIndices = data.muxedAudioIndices || [];
        state.hlsStartOffset = Number(data.startOffset || 0);
        state.embeddedSubsAbsolute = Boolean(data.subsAbsolute);
        state.hlsTotalDuration = Number(data.duration || 0);
        if (state.hlsTotalDuration > 1) {
          nfSeek.max = String(state.hlsTotalDuration);
          nfTimeDur.textContent = formatShortTime(state.hlsTotalDuration);
          if (!isSeekingSlider) {
            const initCur = Math.min(state.hlsStartOffset, state.hlsTotalDuration);
            nfSeek.value = String(initCur);
            nfTimeCur.textContent = formatShortTime(initCur);
          }
        }
        if (Array.isArray(data.subtitleTracks) && data.subtitleTracks.length > 0) {
          state.embeddedSubs = data.subtitleTracks.map(st => Object.assign({}, st, { fullUrl: `${remuxBase}${st.url}` }));
        } else if (!opts.isExplicitSeek) {
          state.embeddedSubs = [];
        }

        // Si aucune piste précise n'était imposée (1er lancement ou bascule VF/VOSTFR/AD), vérifier que la piste audio
        // sélectionnée par le serveur correspond BIEN au mode voulu (AD, VF ou VOSTFR/VO) !
        const wantAd = Boolean(opts.wantAudioDesc || state.activeAdMode);
        const wantedMode = wantAd ? "vf" : (opts.desiredLangMode || state.activeLangMode || "vf");
        if (opts.audioIdx == null && !opts._langAligned && state.activeAudioTracks.length > 0) {
          if (wantAd) {
            const adTr = pickBestFrenchWebAudio(state.activeAudioTracks, true);
            if (adTr && adTr.index !== state.selectedAudioIdx) {
              triedCount = Math.max(0, triedCount - 1);
              playStreamAtIndex(safeIdx, Object.assign({}, opts, {
                audioIdx: adTr.index,
                forceSingleAudio: true,
                _langAligned: true
              }));
              return;
            }
          } else if (state.activeAudioTracks.length > 0) {
            const wantedTrack = (wantedMode === "vf")
              ? pickBestFrenchWebAudio(state.activeAudioTracks, false)
              : pickTrueVoAudioTrack(state.activeAudioTracks);
            if (wantedTrack && wantedTrack.index !== state.selectedAudioIdx) {
              triedCount = Math.max(0, triedCount - 1);
              playStreamAtIndex(safeIdx, Object.assign({}, opts, {
                audioIdx: wantedTrack.index,
                forceSingleAudio: true,
                _langAligned: true
              }));
              return;
            }
            // Si la 1re source ne possède AUCUNE piste correspondant au mode voulu (ex. flux VF-only alors que le titre est mémorisé en VOSTFR),
            // basculer automatiquement sur un flux MULTI/VOSTFR au lieu de lancer la VF !
            if (!wantedTrack && !opts._langStreamSwitched) {
              const altIdx = findAlternativeWebStreamForMode(wantedMode);
              if (altIdx >= 0 && altIdx !== safeIdx) {
                triedCount = Math.max(0, triedCount - 1);
                playStreamAtIndex(altIdx, Object.assign({}, opts, {
                  audioIdx: null,
                  _langStreamSwitched: true
                }));
                return;
              }
            }
          }
        }
        if (wantAd && !pickBestFrenchWebAudio(state.activeAudioTracks, true) && !opts._adAutoScanned) {
          // Si le titre est mémorisé en AD mais la 1re source n'a pas de piste AD, lancer la recherche auto en arrière-plan
          setTimeout(() => {
            if (state.activeAdMode && !playerOverlay.classList.contains("hidden") && myGen === activePlayGeneration) {
              activateAudioDescription(true);
            }
          }, 250);
        }
        if (wantedMode === "vf") {
          state.userSubPref = "off";
        } else if (state.userSubPref === "off") {
          state.userSubPref = "auto";
        }

        const chosenSub = resolvePreferredSubTrack();
        if (chosenSub) {
          const sameExternalLoaded = !chosenSub.isEmbedded && state.selectedSubUrl === chosenSub.url && state.cues.length > 0;
          state.selectedSubUrl = chosenSub.url;
          state.selectedSubIsEmbedded = chosenSub.isEmbedded;
          state.selectedSubLabel = chosenSub.label;
          if (!sameExternalLoaded) loadSubtitleCues(chosenSub.url, chosenSub.isEmbedded);
        } else {
          state.selectedSubUrl = null;
          state.selectedSubIsEmbedded = false;
          state.selectedSubLabel = "";
          state.cues = [];
          subBanner.classList.add("hidden");
        }
        updatePlayerStatusLine();
        updateLangToggleButton();
        if (!avDrawer.classList.contains("hidden")) renderPlayerAvDrawer();

        const hlsUrl = `${remuxBase}${data.playlistUrl}`;
        attachHlsOrDirect(hlsUrl, true, myGen);
        playbackCheckTimer = setTimeout(() => {
          if (myGen !== activePlayGeneration || awaitingUserTap) return;
          if (playerOverlay.classList.contains("hidden")) return;
          const noVideo = videoEl.videoWidth === 0;
          if ((videoEl.readyState < 2 && videoEl.currentTime < 0.25) || videoEl.error || (videoEl.currentTime >= 0.4 && noVideo)) {
            tryNextSourceOrFallback(noVideo ? "vidéo non décodée" : "délai dépassé");
          }
        }, 14000);
      } catch (err) {
        clearTimeout(startFetchTimeout);
        // Si /hls/start a dépassé le délai sans être annulé par une nouvelle action (myGen inchangé) -> réveil Render si à froid, sinon bascule auto !
        if (myGen !== activePlayGeneration || playerOverlay.classList.contains("hidden")) return;
        const timedOutStart = Boolean(ctrl.signal.aborted && (!err || err.name === "AbortError"));
        if (!timedOutStart && err && err.name === "AbortError") return;
        const isOldRender502 = httpStatus === 502 && /transcode-h264\(unknown/i.test(errMsg);
        // Retry cold-start si erreur réseau/503/504 OU si Render n'était pas encore confirmé réveillé au moment du timeout !
        if (!opts._retriedColdStart && (httpStatus === 0 || httpStatus === 503 || httpStatus === 504 || (timedOutStart && !cloudGatewayAwakeConfirmed))) {
          setSpinner(true, "Réveil du serveur Cloud…");
          nfSubline.textContent = "Réveil du serveur Cloud…";
          const awake = await wakeCloudGateway(true);
          if (myGen !== activePlayGeneration) return;
          if (awake && !playerOverlay.classList.contains("hidden")) {
            triedCount = Math.max(0, triedCount - 1);
            playStreamAtIndex(safeIdx, Object.assign({}, opts, { _retriedColdStart: true, forceSingleAudio: true }));
            return;
          }
        }
        if (isOldRender502) {
          const mp4Idx = state.activeStreams.findIndex((s, i) => i !== safeIdx && (/\.(mp4|m4v|m3u8)(\?|$)/i.test(s.url || "") || /\bmp4\b/i.test(`${s.description || ""} ${s.title || ""}`)));
          if (mp4Idx >= 0 && triedCount < 3) {
            playStreamAtIndex(mp4Idx, { desiredLangMode: state.activeLangMode, wantAudioDesc: state.activeAdMode, startSec: state.pendingResumeSeconds > 2 ? state.pendingResumeSeconds : undefined });
            return;
          }
          if (triedCount >= 2) {
            clearVideoFreezeFrame(true);
            setSpinner(false, "");
            nfSubline.textContent = "Serveur Cloud v3.2 à redéployer (ou lecture directe VLC / Outplayer)";
            mkvNotice.classList.remove("hidden");
            showHud(false);
            return;
          }
        }
        tryNextSourceOrFallback(timedOutStart ? "délai dépassé" : "indisponible");
      }
      return;
    }
  }

  let failedWebStreamIndices = new Set();

  function tryNextSourceOrFallback(reason, skipQuarantine = false) {
    clearTimeout(playbackCheckTimer);
    if (playerOverlay.classList.contains("hidden") || !state.activeStreams.length) return;
    const curSt = state.activeStreams[state.activeStreamIdx];
    const isSafariMkvLimit = isAppleSafariBrowser() && !getHealthyGateway() && (
      reason === "format non supporté" || reason === "vidéo non décodée" || videoEl.error?.code === 4
    );
    // Ne JAMAIS mettre en quarantaine un flux parfaitement fonctionnel juste parce que Safari ne décode pas le conteneur MKV sans passerelle !
    if (!skipQuarantine && !isSafariMkvLimit && curSt?.url) {
      reportWebStreamFailure(curSt.url, reason || "playback_error");
    }
    failedWebStreamIndices.add(state.activeStreamIdx);
    const maxTries = Math.min(state.activeStreams.length, 10);
    const wantedMode = state.activeAdMode ? "ad" : (state.activeLangMode || "vf");
    const modeTag = state.activeAdMode ? "AD" : (state.activeLangMode === "vostfr" ? "VOSTFR" : "VF");
    const nextIdx = (triedCount < maxTries)
      ? pickNextCompatibleWebStreamIndex(failedWebStreamIndices, wantedMode, state.activeAdMode)
      : -1;
    if (nextIdx >= 0) {
      const resumeAt = state.pendingResumeSeconds > 2 ? state.pendingResumeSeconds : (realCurrentTime() > 5 ? realCurrentTime() : 0);
      setSpinner(true, `Flux #${state.activeStreamIdx + 1} ${reason || "indisponible"} → essai #${nextIdx + 1} (${modeTag})…`);
      nfSubline.textContent = `Bascule automatique vers flux #${nextIdx + 1} (${modeTag})`;
      playStreamAtIndex(nextIdx, {
        desiredLangMode: state.activeLangMode,
        wantAudioDesc: state.activeAdMode,
        startSec: resumeAt > 2 ? Math.floor(resumeAt) : undefined
      });
    } else {
      clearVideoFreezeFrame(true);
      setSpinner(false, "");
      nfSubline.textContent = isSafariMkvLimit
        ? `Format MKV non supporté nativement par Safari (${state.activeStreams.length} source(s))`
        : `Aucun autre flux ${modeTag} disponible`;
      const noticeTxt = document.getElementById("mkv-notice-text");
      if (noticeTxt) {
        noticeTxt.textContent = isSafariMkvLimit
          ? "Ce flux est au format MKV (non décodé nativement par Safari sans passerelle). Essayez la source suivante ou ouvrez-le dans VLC / Outplayer / Infuse :"
          : "Impossible de démarrer ce flux dans ce navigateur. Essayez la source suivante ou un lecteur externe :";
      }
      mkvNotice.classList.remove("hidden");
      showHud(false);
    }
  }

  // Double-tap gauche/droite (-10s / +10s) style Netflix/YouTube quand VoiceOver est désactivé ;
  // Tap simple partout en dehors des boutons -> masque/affiche le HUD !
  const seekFlashLeft = document.getElementById("seek-flash-left");
  const seekFlashRight = document.getElementById("seek-flash-right");
  const seekFlashLeftTxt = document.getElementById("seek-flash-left-txt");
  const seekFlashRightTxt = document.getElementById("seek-flash-right-txt");
  let lastStageTapTs = 0;
  let lastStageTapSide = null;
  let singleTapHudTimer = null;
  let seekAccumDelta = 0;
  let seekFlashTimer = null;
  let remoteSeekDebounceTimer = null;
  let pendingRemoteSeekTarget = null;
  let isRemoteSeeking = false;

  function getLocalSeekableBounds() {
    let start = 0;
    let end = 0;
    try {
      const sk = videoEl.seekable;
      if (sk && sk.length > 0) {
        start = sk.start(0);
        end = sk.end(sk.length - 1);
      }
    } catch {}
    if ((!Number.isFinite(end) || end <= 0) && Number.isFinite(videoEl.duration) && videoEl.duration > 0) {
      end = videoEl.duration;
    }
    if (!Number.isFinite(start) || start < 0) start = 0;
    if (!Number.isFinite(end) || end < 0) end = 0;
    return { start, end };
  }

  function canSeekLocally(localTarget) {
    if (localTarget < 0 || videoEl.readyState < 1) return false;
    const { start, end } = getLocalSeekableBounds();
    if (currentStreamUsedRemux) {
      // Sur HLS Cloud EVENT (duration=Infinity), autoriser le seek local instantané dans toute la fenêtre remuxée (y compris retour à 0:00 !)
      if (end <= start + 0.5) return false;
      return localTarget >= Math.max(0, start - 0.15) && localTarget <= end - 0.35;
    }
    return end <= 0 || localTarget <= end - 0.4;
  }

  function seekToRealSeconds(targetReal) {
    stopSpeech();
    state.lastSpokenIdx = -1;
    lastSpokenCueKey = "";
    lastSpokenVoText = "";
    const totalDur = realDuration();
    const clamped = Math.max(0, totalDur > 1 ? Math.min(totalDur - 1, targetReal) : targetReal);
    const offset = state.hlsStartOffset || 0;
    const localTarget = clamped - offset;

    // En mode Vidéo directe + Audio HD : seek vidéo INSTANTANÉ + resynchronisation audio sur la seconde exacte !
    if (playbackEngineMode === "dual-av" && sidecarStreamUrl) {
      isRemoteSeeking = false;
      try { videoEl.currentTime = clamped; } catch {}
      nfTimeCur.textContent = formatShortTime(clamped);
      nfSeek.value = String(clamped);
      startDualAvEngine(sidecarStreamUrl, clamped, Object.assign({}, sidecarOpts, {
        audioIdx: state.selectedAudioIdx,
        keepDirectVideo: true,
        isExplicitSeek: true
      }), activePlayGeneration);
      return;
    }

    if (canSeekLocally(localTarget)) {
      isRemoteSeeking = false;
      try { videoEl.currentTime = localTarget; } catch {}
      nfTimeCur.textContent = formatShortTime(clamped);
      nfSeek.value = String(clamped);
      return;
    }

    // Si l'utilisateur recule AVANT la fenêtre en mémoire OU avance AU-DELÀ des segments déjà remuxés :
    // verrouiller la barre sur la destination et relancer immédiatement le flux serveur à la seconde exacte !
    if (getActiveGateway() && state.activeStreams.length) {
      isRemoteSeeking = true;
      state.pendingResumeSeconds = 0;
      triedCount = 0;
      mkvNotice.classList.add("hidden");
      nfTimeCur.textContent = formatShortTime(clamped);
      nfSeek.value = String(clamped);
      if (playbackEngineMode === "fmp4" && state.currentStreamUrl) {
        startProgressiveFmp4Engine(state.currentStreamUrl, Math.floor(clamped), {
          audioIdx: state.selectedAudioIdx,
          isExplicitSeek: true,
          desiredLangMode: state.activeLangMode,
          wantAudioDesc: state.activeAdMode
        }, activePlayGeneration);
        return;
      }
      playStreamAtIndex(state.activeStreamIdx, {
        audioIdx: state.selectedAudioIdx,
        startSec: Math.floor(clamped),
        forceRemux: true,
        forceSingleAudio: true,
        isExplicitSeek: true,
        desiredLangMode: state.activeLangMode,
        wantAudioDesc: state.activeAdMode,
        _langAligned: true
      });
    } else {
      isRemoteSeeking = false;
      try { videoEl.currentTime = Math.max(0, localTarget); } catch {}
    }
  }

  function triggerDoubleTapSeek(delta) {
    if ((delta < 0 && seekAccumDelta < 0) || (delta > 0 && seekAccumDelta > 0)) {
      seekAccumDelta += delta;
    } else {
      seekAccumDelta = delta;
    }
    const baseReal = pendingRemoteSeekTarget != null ? pendingRemoteSeekTarget : realCurrentTime();
    const totalDur = realDuration();
    const targetReal = Math.max(0, totalDur > 1 ? Math.min(totalDur - 1, baseReal + delta) : baseReal + delta);
    const offset = state.hlsStartOffset || 0;
    const localTarget = targetReal - offset;

    if (playbackEngineMode !== "dual-av" && canSeekLocally(localTarget)) {
      pendingRemoteSeekTarget = null;
      clearTimeout(remoteSeekDebounceTimer);
      stopSpeech();
      state.lastSpokenIdx = -1;
      lastSpokenCueKey = "";
      lastSpokenVoText = "";
      try { videoEl.currentTime = localTarget; } catch {}
      nfTimeCur.textContent = formatShortTime(targetReal);
      nfSeek.value = String(targetReal);
    } else {
      // Hors tampon -> debounce court 220ms pour cumuler -20s/-30s/+20s/+30s sans ralentir
      pendingRemoteSeekTarget = targetReal;
      nfTimeCur.textContent = formatShortTime(targetReal);
      nfSeek.value = String(targetReal);
      clearTimeout(remoteSeekDebounceTimer);
      remoteSeekDebounceTimer = setTimeout(() => {
        const dest = pendingRemoteSeekTarget;
        pendingRemoteSeekTarget = null;
        if (dest != null) seekToRealSeconds(dest);
      }, 220);
    }

    clearTimeout(seekFlashTimer);
    const el = delta < 0 ? seekFlashLeft : seekFlashRight;
    const other = delta < 0 ? seekFlashRight : seekFlashLeft;
    const txtEl = delta < 0 ? seekFlashLeftTxt : seekFlashRightTxt;
    other.classList.add("hidden");
    txtEl.textContent = `${seekAccumDelta > 0 ? "+" : ""}${seekAccumDelta}s`;
    el.classList.remove("hidden");
    el.style.animation = "none";
    void el.offsetWidth;
    el.style.animation = "";
    seekFlashTimer = setTimeout(() => {
      el.classList.add("hidden");
      seekAccumDelta = 0;
    }, 650);
  }

  playerStage.addEventListener("click", (e) => {
    if (webPointerHoldBoosted) { webPointerHoldBoosted = false; return; }
    if (e.target.closest("button, input, a, label, .nf-sheet, .mkv-notice, .nf-skip-btn, .nf-next-ep-card, .nf-end-suggestions, .tv-epg-drawer, .tv-box-bottom")) return;

    // Fermer d'abord un tiroir ouvert (Audio & ST, Sources ou Guide EPG) au clic à l'extérieur
    const tvEpgDr = document.getElementById("tv-epg-drawer");
    if (!avDrawer.classList.contains("hidden") || !sourcesDrawer.classList.contains("hidden") || (tvEpgDr && !tvEpgDr.classList.contains("hidden"))) {
      avDrawer.classList.add("hidden");
      sourcesDrawer.classList.add("hidden");
      tvEpgDr?.classList.add("hidden");
      scheduleHudHide();
      return;
    }

    if (state.isLiveTvPlayback) {
      if (isActivePlayerHudHidden()) showHud(true);
      else hideHud(true);
      return;
    }

    // Si VoiceOver Apple système est actif en mode "voiceover", éviter tout double-tap accidentel
    if (voiceOverDetected && state.settings.mode === "voiceover") {
      clearTimeout(singleTapHudTimer);
      if (isActivePlayerHudHidden()) showHud(true);
      else hideHud(true);
      return;
    }

    // Double-tap gauche (< 35 %) = -10s, double-tap droite (> 65 %) = +10s (cumulables) ; tap simple = afficher/masquer HUD !
    const rect = playerStage.getBoundingClientRect();
    const xRatio = rect.width > 0 ? (e.clientX - rect.left) / rect.width : 0.5;
    const side = xRatio < 0.35 ? "left" : (xRatio > 0.65 ? "right" : "center");
    const now = Date.now();

    if (side !== "center" && lastStageTapSide === side && (now - lastStageTapTs) < 330) {
      clearTimeout(singleTapHudTimer);
      lastStageTapTs = now;
      triggerDoubleTapSeek(side === "left" ? -10 : 10);
      return;
    }

    lastStageTapTs = now;
    lastStageTapSide = side;
    clearTimeout(singleTapHudTimer);

    if (side === "center") {
      if (nfHud.classList.contains("hud-hidden")) showHud(true);
      else hideHud(true);
      return;
    }

    // Attendre 230ms sur les bords gauche/droite pour distinguer tap simple vs début d'un double-tap
    singleTapHudTimer = setTimeout(() => {
      if (nfHud.classList.contains("hud-hidden")) showHud(true);
      else hideHud(true);
    }, 230);
  });

  // Contrôles centraux style Netflix : mise à jour visuelle instantanée + reprise fluide sans conflit VoiceOver
  btnPlayPause.addEventListener("click", (e) => {
    e.stopPropagation();
    togglePlayPauseClean();
  });
  btnSeekBack.addEventListener("click", (e) => {
    e.stopPropagation();
    seekToRealSeconds(realCurrentTime() - 10);
    scheduleHudHide();
  });
  btnSeekFwd.addEventListener("click", (e) => {
    e.stopPropagation();
    seekToRealSeconds(realCurrentTime() + 10);
    scheduleHudHide();
  });

  // ==================== ACCÉLÉRATION AU MAINTIEN (1,25× à 3×) + APERÇU SCÈNE BARRE DE LECTURE ====================
  const nfSpeedPill = document.getElementById("nf-speed-pill");
  const nfSeekPreview = document.getElementById("nf-seek-preview");
  const nfSeekPreviewImg = document.getElementById("nf-seek-preview-img");
  const nfSeekPreviewCanvas = document.getElementById("nf-seek-preview-canvas");
  const nfSeekPreviewTime = document.getElementById("nf-seek-preview-time");
  let webHoldBoostTimer = null;
  let webSpeedBoosting = false;
  let webPointerHoldBoosted = false;
  let webPreviewScrubVideo = null;
  let webPreviewLastDrawTs = 0;

  function startWebSpeedBoost() {
    const rate = Number(state.settings.holdSpeedRate ?? 2.0);
    if (state.isLiveTvPlayback || !Number.isFinite(rate) || rate <= 1.05 || webSpeedBoosting || videoEl.paused) return;
    webSpeedBoosting = true;
    try { videoEl.playbackRate = rate; } catch {}
    if (playbackEngineMode === "dual-av") {
      try { sidecarAudio.playbackRate = rate; } catch {}
    }
    if (nfSpeedPill) {
      const lbl = (rate % 1 === 0) ? `${rate}×` : `${String(rate).replace(".", ",")}×`;
      nfSpeedPill.textContent = `⏩ ${lbl}`;
      nfSpeedPill.classList.remove("hidden");
    }
  }

  function stopWebSpeedBoost() {
    clearTimeout(webHoldBoostTimer);
    webHoldBoostTimer = null;
    if (!webSpeedBoosting) return;
    webSpeedBoosting = false;
    try { videoEl.playbackRate = 1.0; } catch {}
    if (playbackEngineMode === "dual-av") {
      try { sidecarAudio.playbackRate = 1.0; } catch {}
    }
    nfSpeedPill?.classList.add("hidden");
  }

  playerStage.addEventListener("pointerdown", (e) => {
    if (e.button && e.button !== 0) return;
    if (e.target.closest("button, input, a, label, .nf-sheet, .mkv-notice, .nf-skip-btn, .nf-next-ep-card, .nf-end-suggestions, .tv-epg-drawer, .tv-box-bottom")) return;
    if (!avDrawer.classList.contains("hidden") || !sourcesDrawer.classList.contains("hidden")) return;
    webPointerHoldBoosted = false;
    const rate = Number(state.settings.holdSpeedRate ?? 2.0);
    if (!state.isLiveTvPlayback && rate > 1.05 && !videoEl.paused) {
      clearTimeout(webHoldBoostTimer);
      webHoldBoostTimer = setTimeout(() => {
        webPointerHoldBoosted = true;
        startWebSpeedBoost();
      }, 360);
    }
  });
  const endPointerHold = () => {
    clearTimeout(webHoldBoostTimer);
    if (webSpeedBoosting) stopWebSpeedBoost();
  };
  playerStage.addEventListener("pointerup", endPointerHold);
  playerStage.addEventListener("pointercancel", endPointerHold);
  playerStage.addEventListener("pointerleave", endPointerHold);

  document.addEventListener("keydown", (e) => {
    if (playerOverlay.classList.contains("hidden") || state.isLiveTvPlayback) return;
    const tag = (e.target && e.target.tagName || "").toLowerCase();
    if (tag === "input" || tag === "textarea" || tag === "select") return;
    if ((e.key === "Enter" || e.key === " ") && e.repeat) {
      const rate = Number(state.settings.holdSpeedRate ?? 2.0);
      if (rate > 1.05 && !videoEl.paused && avDrawer.classList.contains("hidden") && sourcesDrawer.classList.contains("hidden")) {
        e.preventDefault();
        startWebSpeedBoost();
      }
    }
  });
  document.addEventListener("keyup", (e) => {
    if ((e.key === "Enter" || e.key === " ") && webSpeedBoosting) {
      e.preventDefault();
      stopWebSpeedBoost();
    }
  });

  function hideSeekPreview() {
    nfSeekPreview?.classList.add("hidden");
  }

  function updateSeekPreviewAtClientX(clientX, targetSec) {
    if (!nfSeekPreview || state.settings.seekPreviewEnabled === false || state.isLiveTvPlayback) {
      hideSeekPreview();
      return;
    }
    const rect = nfSeek.getBoundingClientRect();
    const maxVal = Number(nfSeek.max) || realDuration() || 0;
    if (!rect.width || maxVal <= 1) return;
    const clampedSec = Math.max(0, Math.min(maxVal, targetSec));
    const ratio = clampedSec / maxVal;
    const px = Math.max(96, Math.min(rect.width - 96, ratio * rect.width));
    nfSeekPreview.style.left = `${rect.left - nfSeek.parentElement.getBoundingClientRect().left + px}px`;
    if (nfSeekPreviewTime) nfSeekPreviewTime.textContent = formatShortTime(clampedSec);

    const curEpStill = (state.currentEpisodes || []).find(ep => ep.id === state.currentEpisodeId)?.thumbnail || "";
    const fallbackImg = curEpStill || state.currentDetail?.background || state.currentPreview?.background || state.currentDetail?.poster || state.currentPreview?.poster || "";
    if (nfSeekPreviewImg && fallbackImg && nfSeekPreviewImg.src !== fallbackImg) {
      nfSeekPreviewImg.src = fallbackImg;
    }
    nfSeekPreview.classList.remove("hidden");

    // Capture réelle d'image sur flux direct (throttlée 280 ms, sans jamais perturber le lecteur principal !)
    const now = Date.now();
    if (playbackEngineMode === "direct" && state.currentStreamUrl && nfSeekPreviewCanvas && now - webPreviewLastDrawTs > 280) {
      webPreviewLastDrawTs = now;
      try {
        if (!webPreviewScrubVideo) {
          webPreviewScrubVideo = document.createElement("video");
          webPreviewScrubVideo.muted = true;
          webPreviewScrubVideo.preload = "metadata";
          webPreviewScrubVideo.playsInline = true;
        }
        if (webPreviewScrubVideo.src !== state.currentStreamUrl) {
          webPreviewScrubVideo.src = state.currentStreamUrl;
          webPreviewScrubVideo.load();
        }
        if (webPreviewScrubVideo.readyState >= 1) {
          webPreviewScrubVideo.onseeked = () => {
            try {
              const ctx = nfSeekPreviewCanvas.getContext("2d");
              if (ctx && webPreviewScrubVideo.videoWidth > 0) {
                ctx.drawImage(webPreviewScrubVideo, 0, 0, nfSeekPreviewCanvas.width, nfSeekPreviewCanvas.height);
                nfSeekPreviewCanvas.classList.remove("hidden");
              }
            } catch {
              nfSeekPreviewCanvas.classList.add("hidden");
            }
          };
          webPreviewScrubVideo.currentTime = clampedSec;
        }
      } catch {
        nfSeekPreviewCanvas?.classList.add("hidden");
      }
    } else if (playbackEngineMode !== "direct") {
      nfSeekPreviewCanvas?.classList.add("hidden");
    }
  }

  nfSeek.addEventListener("mousemove", (e) => {
    if (state.settings.seekPreviewEnabled === false) return;
    updateSeekPreviewAtClientX(e.clientX, seekValFromClientX(e.clientX));
  });
  nfSeek.addEventListener("mouseleave", () => {
    if (!isSeekingSlider) hideSeekPreview();
  });

  let lastCommittedSliderSeekTs = 0;
  function seekValFromClientX(clientX) {
    const rect = nfSeek.getBoundingClientRect();
    const maxVal = Number(nfSeek.max) || realDuration() || 0;
    if (!rect.width || maxVal <= 0) return Number(nfSeek.value) || 0;
    const ratio = Math.max(0, Math.min(1, (clientX - rect.left) / rect.width));
    return ratio * maxVal;
  }
  function commitSliderSeek(val) {
    const now = Date.now();
    if (now - lastCommittedSliderSeekTs < 120) return;
    lastCommittedSliderSeekTs = now;
    isSeekingSlider = false;
    hideSeekPreview();
    seekToRealSeconds(val);
    scheduleHudHide();
  }
  nfSeek.addEventListener("touchstart", (e) => {
    clearTimeout(hudHideTimer);
    isSeekingSlider = true;
    const t = e.touches && e.touches[0];
    if (t) {
      const v = seekValFromClientX(t.clientX);
      nfSeek.value = String(v);
      nfTimeCur.textContent = formatShortTime(v);
      updateSeekPreviewAtClientX(t.clientX, v);
    }
  }, { passive: true });
  nfSeek.addEventListener("touchmove", (e) => {
    clearTimeout(hudHideTimer);
    isSeekingSlider = true;
    const t = e.touches && e.touches[0];
    if (t) {
      const v = seekValFromClientX(t.clientX);
      nfSeek.value = String(v);
      nfTimeCur.textContent = formatShortTime(v);
      updateSeekPreviewAtClientX(t.clientX, v);
    }
  }, { passive: true });
  nfSeek.addEventListener("touchend", () => {
    commitSliderSeek(Number(nfSeek.value));
  }, { passive: true });
  nfSeek.addEventListener("input", () => {
    clearTimeout(hudHideTimer);
    isSeekingSlider = true;
    const v = Number(nfSeek.value);
    nfTimeCur.textContent = formatShortTime(v);
    const rect = nfSeek.getBoundingClientRect();
    const maxVal = Number(nfSeek.max) || realDuration() || 1;
    updateSeekPreviewAtClientX(rect.left + (v / maxVal) * rect.width, v);
  });
  nfSeek.addEventListener("change", () => {
    commitSliderSeek(Number(nfSeek.value));
  });

  function applyPendingDirectResumeIfNeeded() {
    if (state.hlsStartOffset === 0 && state.pendingResumeSeconds >= 5 && Number.isFinite(videoEl.duration) && videoEl.duration > 20) {
      const target = state.pendingResumeSeconds;
      state.pendingResumeSeconds = 0;
      if (target < videoEl.duration - 15) {
        try { videoEl.currentTime = target; } catch {}
      }
    }
  }

  videoEl.addEventListener("loadeddata", () => {
    clearTimeout(waitingSpinnerTimer);
    if (videoEl.videoWidth > 0) {
      clearVideoFreezeFrame(false);
    }
  });

  videoEl.addEventListener("resize", () => {
    if (videoEl.videoWidth > 0) {
      clearVideoFreezeFrame(false);
    }
  });

  videoEl.addEventListener("canplay", () => {
    clearTimeout(waitingSpinnerTimer);
    isRemoteSeeking = false;
    applyPendingDirectResumeIfNeeded();
    mkvNotice.classList.add("hidden");
    setSpinner(false, "");
    if (videoEl.readyState >= 2 && videoEl.videoWidth > 0) {
      clearVideoFreezeFrame(false);
    }
  });

  videoEl.addEventListener("loadedmetadata", () => {
    applyPendingDirectResumeIfNeeded();
  });

  let stallRecoveryTimer = null;
  let stallRecoveries = 0;

  videoEl.addEventListener("playing", () => {
    clearTimeout(playbackCheckTimer);
    clearTimeout(stallRecoveryTimer);
    if (state.activeStreams[state.activeStreamIdx]?.url) {
      reportWebStreamSuccess(state.activeStreams[state.activeStreamIdx].url);
    }
    clearTimeout(waitingSpinnerTimer);
    stallRecoveries = 0;
    setSpinner(false, "");
    if (videoEl.videoWidth > 0) {
      clearVideoFreezeFrame(false);
    } else {
      scheduleVideoTrackCheck(activePlayGeneration);
    }
    mkvNotice.classList.add("hidden");
    syncPlayPauseButtonUi(false);
    unlockTtsAudioContext();
    updateMediaSessionHandlers();
    startSubtitleTicker();
    evaluateSubtitlesNow(true);
    if (!state.isLiveTvPlayback && state.currentPreview) {
      saveWatchProgress(Math.max(realCurrentTime(), 2), realDuration(), false);
    }
    if (!nfHud.classList.contains("hud-hidden")) {
      scheduleHudHide();
    }
  });
  function scheduleStallRecovery() {
    clearTimeout(stallRecoveryTimer);
    if (playerOverlay.classList.contains("hidden") || videoEl.paused || isSwitchingStream) return;
    stallRecoveryTimer = setTimeout(() => {
      if (playerOverlay.classList.contains("hidden") || videoEl.paused || isSwitchingStream) return;
      if (videoEl.readyState >= 3) return;
      if (stallRecoveries === 0) {
        stallRecoveries = 1;
        try {
          if (activeHlsInstance) activeHlsInstance.startLoad();
          else if (playbackEngineMode === "direct" && videoEl.currentTime > 0.5) videoEl.currentTime = videoEl.currentTime + 0.05;
          videoEl.play().catch(() => {});
        } catch {}
        scheduleStallRecovery();
      } else if (stallRecoveries === 1 && playbackEngineMode === "hls" && getActiveGateway() && state.activeStreams.length) {
        stallRecoveries = 2;
        const curPos = (state.hlsStartOffset || 0) + (videoEl.currentTime || 0);
        playStreamViaHlsGateway(state.activeStreamIdx, { audioIdx: state.selectedAudioIdx, startSec: curPos, forceSingleAudio: true }, activePlayGeneration);
      }
    }, 9000);
  }
  videoEl.addEventListener("waiting", () => {
    if (!playerOverlay.classList.contains("hidden")) {
      clearTimeout(waitingSpinnerTimer);
      // Débounce 650ms : les micro-transitions entre segments HLS (50-200ms) ne mutent plus le DOM du tout !
      waitingSpinnerTimer = setTimeout(() => {
        if (!playerOverlay.classList.contains("hidden") && !videoEl.paused && videoEl.readyState < 3) {
          setSpinner(true, "");
        }
      }, 650);
      scheduleStallRecovery();
    }
  });
  videoEl.addEventListener("stalled", () => {
    if (!playerOverlay.classList.contains("hidden") && !videoEl.paused) {
      scheduleStallRecovery();
    }
  });
  videoEl.addEventListener("error", () => {
    if (isSwitchingStream || !videoEl.getAttribute("src") || playerOverlay.classList.contains("hidden")) return;
    clearTimeout(stallRecoveryTimer);
    if (playbackEngineMode === "direct" && getActiveGateway() && state.activeStreams.length) {
      startProgressiveFmp4Engine(state.currentStreamUrl, realCurrentTime(), {
        desiredLangMode: state.activeLangMode,
        wantAudioDesc: state.activeAdMode
      }, activePlayGeneration);
      return;
    }
    if (playbackEngineMode === "fmp4" && getActiveGateway() && state.activeStreams.length) {
      playStreamViaHlsGateway(state.activeStreamIdx, {
        audioIdx: state.selectedAudioIdx,
        startSec: realCurrentTime(),
        desiredLangMode: state.activeLangMode,
        wantAudioDesc: state.activeAdMode
      }, activePlayGeneration);
      return;
    }
    if (!currentStreamUsedRemux && getActiveGateway() && state.activeStreams.length) {
      playStreamAtIndex(state.activeStreamIdx, { forceRemux: true });
      return;
    }
    tryNextSourceOrFallback("format non supporté");
  });

  document.getElementById("btn-next-source").addEventListener("click", () => {
    if (!state.activeStreams.length) return;
    sourcesDrawer.classList.add("hidden");
    failedWebStreamIndices.clear();
    triedCount = 0;
    playStreamAtIndex((state.activeStreamIdx + 1) % state.activeStreams.length);
  });
  document.getElementById("center-retry-next").addEventListener("click", () => {
    if (!state.activeStreams.length) return;
    failedWebStreamIndices.clear();
    triedCount = 0;
    playStreamAtIndex((state.activeStreamIdx + 1) % state.activeStreams.length);
  });
  document.getElementById("btn-toggle-sources").addEventListener("click", () => {
    avDrawer.classList.add("hidden");
    renderPlayerSourcesDrawer();
    sourcesDrawer.classList.toggle("hidden");
    showHud(false);
  });
  document.getElementById("btn-close-drawer").addEventListener("click", () => {
    sourcesDrawer.classList.add("hidden");
    scheduleHudHide();
  });

  document.getElementById("btn-open-av-menu").addEventListener("click", () => {
    sourcesDrawer.classList.add("hidden");
    renderPlayerAvDrawer();
    avDrawer.classList.toggle("hidden");
    showHud(false);
  });
  document.getElementById("btn-close-av-drawer").addEventListener("click", () => {
    avDrawer.classList.add("hidden");
    scheduleHudHide();
  });

  const btnPlayerVoiceToggle = document.getElementById("btn-player-voice-toggle");
  const btnPlayerVoiceLabel = document.getElementById("btn-player-voice-label");

  function setVoiceReadingForProfile(nextOn) {
    state.voiceStActive = Boolean(nextOn);
    saveProfileVoicePref(state.voiceStActive);
    if (state.voiceStActive) {
      ttsInFlight.clear();
      unlockTtsAudioContext(true);
      unlockSafariSpeech();
      state.lastSpokenIdx = -1;
      lastSpokenCueKey = "";
      lastSpokenVoText = "";
      lastSpokenVoAt = 0;
      resumeSpeakGateUntil = 0;
      // Si les sous-titres avaient été coupés alors qu'on est en VOSTFR, les recharger automatiquement !
      if (!state.selectedSubUrl && state.activeLangMode === "vostfr") {
        state.userSubPref = "auto";
        const sub = resolvePreferredSubTrack();
        if (sub) {
          state.selectedSubUrl = sub.url;
          state.selectedSubIsEmbedded = sub.isEmbedded;
          state.selectedSubLabel = sub.label;
          loadSubtitleCues(sub.url, sub.isEmbedded);
        }
      }
      startSubtitleTicker();
      if (state.cues.length) {
        const curT = (state.selectedSubIsEmbedded && !state.embeddedSubsAbsolute)
          ? (Number.isFinite(videoEl.currentTime) ? videoEl.currentTime : 0)
          : realCurrentTime();
        prefetchUpcomingTtsAtTime(curT + (state.subOffset || 0));
      }
      evaluateSubtitlesNow(!videoEl.paused);
    } else {
      stopSpeech();
    }
    updateVoiceButton();
    showToast(state.voiceStActive ? "Lecture vocale activée (mémorisée sur ce profil)" : "Lecture vocale coupée (ST écrits conservés)");
  }

  btnPlayerVoiceToggle?.addEventListener("click", () => {
    setVoiceReadingForProfile(!state.voiceStActive);
    scheduleHudHide();
  });

  avVoiceToggle?.addEventListener("change", () => {
    setVoiceReadingForProfile(avVoiceToggle.checked);
  });

  document.querySelectorAll(".sub-offset-btn").forEach(btn => {
    btn.addEventListener("click", () => {
      const d = Number(btn.dataset.delta);
      state.subOffset = d === 0 ? 0 : Number((state.subOffset + d).toFixed(1));
      subOffsetLabel.textContent = `${state.subOffset >= 0 ? "+" : ""}${state.subOffset.toFixed(1)}s`;
      syncNativeVttTrack();
      evaluateSubtitlesNow();
      showToast(`Décalage ST : ${subOffsetLabel.textContent}`);
    });
  });

  // Plein écran Bureau PC/Mac + Plein écran natif Apple iPad/iPhone (appel SYNCHRONE obligatoire dans le geste tactile Safari !)
  function triggerAdaptiveFullscreen(e) {
    if (e) e.stopPropagation();
    try {
      if (typeof videoEl.webkitEnterFullscreen === "function") {
        syncNativeVttTrack(true);
        videoEl.webkitEnterFullscreen();
        return;
      }
      if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
      else if (playerOverlay.requestFullscreen) playerOverlay.requestFullscreen().catch(() => {});
    } catch {}
  }
  btnDesktopFs?.addEventListener("click", triggerAdaptiveFullscreen);
  document.getElementById("btn-native-fullscreen")?.addEventListener("click", triggerAdaptiveFullscreen);

  videoEl.addEventListener("webkitbeginfullscreen", () => {
    inNativeAppleFullscreen = true;
    stopSpeech();
    subBanner.classList.add("hidden");
    syncNativeVttTrack();
  });
  videoEl.addEventListener("webkitendfullscreen", () => {
    inNativeAppleFullscreen = false;
    videoEl.querySelectorAll("track").forEach(tr => tr.remove());
    lastSpokenCueKey = "";
    lastSpokenVoText = "";
    if (!state.isLiveTvPlayback && state.currentPreview) {
      saveWatchProgress(realCurrentTime(), realDuration(), true);
    }
    if (!videoEl.paused) {
      startSubtitleTicker();
      evaluateSubtitlesNow(true);
    }
  });

  // Raccourcis clavier PC/Mac & Télécommande dans le lecteur
  document.addEventListener("keydown", (e) => {
    if (playerOverlay.classList.contains("hidden")) return;
    const tag = (e.target && e.target.tagName || "").toLowerCase();
    if (tag === "input" || tag === "textarea" || tag === "select") return;

    // Navigation OQEE Live TV quand le tiroir Chaînes/Programmes est ouvert (Photo 1 & Photo 2)
    const tvEpgDr = document.getElementById("tv-epg-drawer");
    if (state.isLiveTvPlayback && tvEpgDr && !tvEpgDr.classList.contains("hidden")) {
      const list = getWebTvDrawerChannels();
      const highlightedCh = list[webTvDrawerIdx];
      const hEpg = getWebTvEpg(highlightedCh);
      const upcoming = hEpg?.upcoming?.length ? hEpg.upcoming : [hEpg?.current, hEpg?.next].filter(Boolean);
      if (e.key === "ArrowUp") {
        e.preventDefault();
        if (webTvStripOpen) { webTvStripOpen = false; webTvStripIdx = 0; }
        else if (list.length) { webTvDrawerIdx = (webTvDrawerIdx + 1) % list.length; }
        renderWebTvEpgDrawer();
        return;
      }
      if (e.key === "ArrowDown") {
        e.preventDefault();
        if (webTvStripOpen) { webTvStripOpen = false; webTvStripIdx = 0; }
        else if (list.length) { webTvDrawerIdx = webTvDrawerIdx > 0 ? webTvDrawerIdx - 1 : list.length - 1; }
        renderWebTvEpgDrawer();
        return;
      }
      if (e.key === "ArrowRight") {
        e.preventDefault();
        if (!webTvStripOpen) { webTvStripOpen = true; webTvStripIdx = 0; }
        else if (upcoming.length) { webTvStripIdx = Math.min(upcoming.length - 1, webTvStripIdx + 1); }
        renderWebTvEpgDrawer();
        return;
      }
      if (e.key === "ArrowLeft") {
        e.preventDefault();
        if (webTvStripOpen) {
          if (webTvStripIdx > 0) webTvStripIdx--;
          else webTvStripOpen = false;
        } else {
          const favs = loadTvFavsForProfile(activeProfile());
          if (webTvDrawerTab === "all") {
            if (favs.length) { webTvDrawerTab = "favs"; webTvDrawerIdx = 0; }
            else showToast("Aucun favori TV — ajoutez des chaînes avec ★");
          } else {
            webTvDrawerTab = "all";
            webTvDrawerIdx = 0;
          }
        }
        renderWebTvEpgDrawer();
        return;
      }
      if (e.key === "Enter") {
        e.preventDefault();
        confirmWebTvDrawerZap();
        return;
      }
      if (e.key === "Escape" || e.key === "BrowserBack" || e.key === "GoBack") {
        e.preventDefault();
        if (webTvStripOpen) { webTvStripOpen = false; webTvStripIdx = 0; renderWebTvEpgDrawer(); }
        else closeWebTvOqeeDrawer();
        return;
      }
      return;
    }

    // Live TV quand HUD masqué : ↑/↓ ouvre Photo 1, OK/Entrée ouvre Photo 3, ←/→ timeshift ±10s
    if (state.isLiveTvPlayback && isActivePlayerHudHidden() && avDrawer.classList.contains("hidden") && sourcesDrawer.classList.contains("hidden")) {
      if (e.key === "ArrowUp" || e.key === "ArrowDown") {
        e.preventDefault();
        openWebTvOqeeDrawer();
        return;
      }
      if (e.key === "PageUp") { e.preventDefault(); zapWebTvChannel(+1); return; }
      if (e.key === "PageDown") { e.preventDefault(); zapWebTvChannel(-1); return; }
      if (e.key === "Enter") {
        e.preventDefault();
        showHud(true);
        setTimeout(() => document.getElementById("btn-tv-play-pause")?.focus(), 40);
        return;
      }
      if (e.code === "ArrowLeft") { e.preventDefault(); seekWebLiveTimeshift(-10); return; }
      if (e.code === "ArrowRight") { e.preventDefault(); seekWebLiveTimeshift(+10); return; }
    }

    if (e.code === "Space" || e.key === "k" || e.key === "K") {
      e.preventDefault();
      if (videoEl.paused) { videoEl.play().catch(() => {}); scheduleHudHide(); }
      else { videoEl.pause(); showHud(false); }
    } else if (e.code === "ArrowLeft") {
      e.preventDefault();
      if (state.isLiveTvPlayback) seekWebLiveTimeshift(-10);
      else triggerDoubleTapSeek(-10);
    } else if (e.code === "ArrowRight") {
      e.preventDefault();
      if (state.isLiveTvPlayback) seekWebLiveTimeshift(10);
      else triggerDoubleTapSeek(10);
    } else if (e.key === "f" || e.key === "F") {
      e.preventDefault();
      if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
      else if (playerOverlay.requestFullscreen) playerOverlay.requestFullscreen().catch(() => {});
    } else if (e.key === "c" || e.key === "C") {
      e.preventDefault();
      sourcesDrawer.classList.add("hidden");
      renderPlayerAvDrawer();
      avDrawer.classList.toggle("hidden");
      showHud(false);
    } else if (e.key === "Escape" || e.key === "BrowserBack" || e.key === "GoBack") {
      e.preventDefault();
      if (webTvInfoOpen) {
        webTvInfoOpen = false;
        updateTvBoxHudEpgNow();
      } else if (!avDrawer.classList.contains("hidden") || !sourcesDrawer.classList.contains("hidden")) {
        avDrawer.classList.add("hidden");
        sourcesDrawer.classList.add("hidden");
        scheduleHudHide();
      } else if (!isActivePlayerHudHidden()) {
        // 1er appui sur Retour / Échap lorsque l'interface du lecteur est visible -> masque le HUD
        hideHud(true);
      } else if (!document.fullscreenElement) {
        // 2e appui lorsque l'interface est déjà masquée -> quitte l'épisode / la chaîne
        closePlayer();
      }
    }
  });

  // Navigation Retour télécommande / clavier dans l'application (hors lecteur) :
  // Ferme d'abord les fenêtres ouvertes, sinon remonte en haut de page et place le focus sur la barre supérieure (sans quitter l'app !)
  document.addEventListener("keydown", (e) => {
    if (!playerOverlay.classList.contains("hidden")) return;
    const isBackKey = (e.key === "Escape" || e.key === "BrowserBack" || e.key === "GoBack");
    if (!isBackKey) return;

    const tag = (e.target && e.target.tagName || "").toLowerCase();
    if (tag === "input" || tag === "textarea" || tag === "select") {
      if (e.key === "Escape" && typeof e.target.blur === "function") {
        e.preventDefault();
        e.target.blur();
      }
      return;
    }

    const isVisible = (el) => !!(el && !el.classList.contains("hidden"));
    const ssEl = document.getElementById("screensaver-overlay");
    if (isVisible(ssEl)) { e.preventDefault(); ssEl.classList.add("hidden"); return; }

    for (const modalId of ["pf-watched-modal", "pf-action-modal", "nuvio-modal", "profile-modal"]) {
      const m = document.getElementById(modalId);
      if (isVisible(m)) { e.preventDefault(); m.classList.add("hidden"); return; }
    }
    if (isVisible(collectionOverlay)) { e.preventDefault(); closeWebCollectionModal(); return; }
    if (isVisible(personOverlay)) { e.preventDefault(); personOverlay.classList.add("hidden"); return; }
    if (isVisible(detailOverlay)) { e.preventDefault(); closeDetailOverlay(); return; }

    const appShellEl = document.getElementById("app-shell");
    if (!isVisible(appShellEl)) return;

    const inTopBar = !!(document.activeElement && document.activeElement.closest && document.activeElement.closest(".top-bar"));
    const activeNavBtn = document.querySelector(".top-nav .nav-btn.active:not(.hidden)") || document.querySelector(".top-nav .nav-btn:not(.hidden)");
    const scrolledDown = (window.scrollY || document.documentElement.scrollTop || 0) > 40;

    if (!inTopBar || scrolledDown) {
      e.preventDefault();
      lastReturnOrigin = null;
      window.scrollTo({ top: 0, behavior: "smooth" });
      if (activeNavBtn && typeof activeNavBtn.focus === "function") {
        activeNavBtn.focus({ preventScroll: true });
      }
      return;
    }

    if (activeNavBtn && activeNavBtn.dataset.tab && activeNavBtn.dataset.tab !== "home") {
      e.preventDefault();
      switchTab("home");
      window.scrollTo({ top: 0, behavior: "smooth" });
      const homeBtn = document.querySelector('.top-nav .nav-btn[data-tab="home"]');
      if (homeBtn && typeof homeBtn.focus === "function") {
        homeBtn.focus({ preventScroll: true });
      }
    }
  });

  // Défilement rapide fluide sans saccade (pause marquee/transitions pendant le scroll continu)
  // + navigation directionnelle télécommande / clavier dans le Calendrier et les listes
  let fastScrollTimer = null;
  function markFastScrolling() {
    if (!document.body.classList.contains("pf-fast-scrolling")) {
      document.body.classList.add("pf-fast-scrolling");
    }
    clearTimeout(fastScrollTimer);
    fastScrollTimer = setTimeout(() => document.body.classList.remove("pf-fast-scrolling"), 180);
  }
  window.addEventListener("scroll", markFastScrolling, { passive: true });

  function getWebGridCols(cards) {
    if (!cards || cards.length < 2) return 1;
    const top0 = cards[0].offsetTop;
    let cols = 1;
    for (let i = 1; i < cards.length; i++) {
      if (Math.abs(cards[i].offsetTop - top0) <= 12) cols++;
      else break;
    }
    return Math.max(1, cols);
  }

  function handleWebGridArrow(e, cards, onTopUp, onBottomDown) {
    if (!cards.length) return false;
    const ae = document.activeElement;
    const idx = cards.indexOf(ae);
    if (idx < 0) return false;
    const cols = getWebGridCols(cards);
    const col = idx % cols;
    const row = Math.floor(idx / cols);
    const lastRow = Math.floor((cards.length - 1) / cols);
    const beh = e.repeat ? "auto" : "smooth";

    if (e.key === "ArrowRight") {
      e.preventDefault();
      if (col < cols - 1 && idx + 1 < cards.length) {
        cards[idx + 1].focus({ preventScroll: true });
        cards[idx + 1].scrollIntoView({ behavior: beh, block: "nearest", inline: "nearest" });
      }
      return true;
    }
    if (e.key === "ArrowLeft") {
      e.preventDefault();
      if (col > 0) {
        cards[idx - 1].focus({ preventScroll: true });
        cards[idx - 1].scrollIntoView({ behavior: beh, block: "nearest", inline: "nearest" });
      }
      return true;
    }
    if (e.key === "ArrowDown") {
      e.preventDefault();
      const target = (idx + cols < cards.length) ? (idx + cols) : (row < lastRow ? cards.length - 1 : -1);
      if (target >= 0) {
        cards[target].focus({ preventScroll: true });
        cards[target].scrollIntoView({ behavior: beh, block: "nearest" });
      } else if (typeof onBottomDown === "function") {
        onBottomDown();
      }
      return true;
    }
    if (e.key === "ArrowUp") {
      e.preventDefault();
      if (idx - cols >= 0) {
        cards[idx - cols].focus({ preventScroll: true });
        cards[idx - cols].scrollIntoView({ behavior: beh, block: "nearest" });
      } else if (typeof onTopUp === "function") {
        onTopUp();
      }
      return true;
    }
    return false;
  }

  let lastHoveredHomeRow = null;
  document.addEventListener("mouseover", (ev) => {
    const rb = ev.target?.closest?.("#home-rows .row-block");
    if (rb && !rb.classList.contains("hidden")) lastHoveredHomeRow = rb;
  }, { passive: true });
  document.addEventListener("focusin", (ev) => {
    const card = ev.target?.closest?.("#home-rows .row-block .poster-card, #home-rows .row-block .see-all-card");
    if (!card) return;
    const rb = card.closest(".row-block");
    if (!rb) return;
    const items = Array.from(rb.querySelectorAll(".poster-card, .see-all-card"));
    const idx = items.indexOf(card);
    if (idx >= 0) rb.dataset.lastFocusIdx = String(idx);
  });

  function pickTargetCardInHomeRow(row, fromEl) {
    if (!row) return null;
    const items = Array.from(row.querySelectorAll(".poster-card, .see-all-card"));
    if (!items.length) return null;
    const saved = Number(row.dataset.lastFocusIdx);
    if (Number.isFinite(saved) && saved >= 0 && saved < items.length) {
      return items[saved];
    }
    if (fromEl && typeof fromEl.getBoundingClientRect === "function") {
      const fromRect = fromEl.getBoundingClientRect();
      const fromCx = fromRect.left + fromRect.width * 0.5;
      let best = items[0];
      let bestDist = Infinity;
      for (const it of items) {
        const r = it.getBoundingClientRect();
        if (r.width <= 0) continue;
        const d = Math.abs((r.left + r.width * 0.5) - fromCx);
        if (d < bestDist) { bestDist = d; best = it; }
      }
      return best;
    }
    return items[0];
  }

  function pickBestVisibleHomeRow(homeRows) {
    if (lastHoveredHomeRow && lastHoveredHomeRow.isConnected && !lastHoveredHomeRow.classList.contains("hidden")) {
      const r = lastHoveredHomeRow.getBoundingClientRect();
      if (r.bottom > 40 && r.top < window.innerHeight - 40) return lastHoveredHomeRow;
    }
    const midY = window.innerHeight * 0.45;
    let best = null;
    let bestDist = Infinity;
    for (const row of homeRows) {
      const r = row.getBoundingClientRect();
      if (r.bottom < 0 || r.top > window.innerHeight) continue;
      const dist = Math.abs((r.top + r.bottom) * 0.5 - midY);
      if (dist < bestDist) { bestDist = dist; best = row; }
    }
    return best || homeRows[0] || null;
  }

  let lastNavArrowAt = 0;
  document.addEventListener("keydown", (e) => {
    if (!playerOverlay.classList.contains("hidden")) return;
    if (e.key !== "ArrowDown" && e.key !== "ArrowUp" && e.key !== "ArrowLeft" && e.key !== "ArrowRight") return;
    const tag = (e.target && e.target.tagName || "").toLowerCase();
    if (tag === "input" || tag === "textarea" || tag === "select") return;
    const appShellEl = document.getElementById("app-shell");
    if (!appShellEl || appShellEl.classList.contains("hidden")) return;
    if (!personOverlay?.classList.contains("hidden")) return;

    // Navigation horizontale clavier dans la fiche Détails (Casting + « Parce que vous avez regardé »)
    if (!detailOverlay.classList.contains("hidden")) {
      if (e.key === "ArrowLeft" || e.key === "ArrowRight") {
        const aeDet = document.activeElement;
        const sc = aeDet?.closest?.(".row-scroll, .cast-row");
        if (sc) {
          const kids = Array.from(sc.querySelectorAll(".poster-card, .cast-chip, button"));
          const i = kids.indexOf(aeDet);
          if (i >= 0) {
            e.preventDefault();
            const nxt = kids[Math.max(0, Math.min(kids.length - 1, i + (e.key === "ArrowRight" ? 1 : -1)))];
            if (nxt) {
              nxt.focus({ preventScroll: true });
              nxt.scrollIntoView({ behavior: "smooth", block: "nearest", inline: "center" });
            }
          }
        }
      }
      return;
    }

    const now = performance.now();
    const isRapid = e.repeat || (now - lastNavArrowAt < 210);
    if (isRapid) {
      markFastScrolling();
    }
    if (e.repeat) {
      const minGap = (e.key === "ArrowUp" || e.key === "ArrowDown") ? 95 : 70;
      if (now - lastNavArrowAt < minGap) {
        e.preventDefault();
        return;
      }
    }
    lastNavArrowAt = now;

    // 0. Navigation flèches dans la modale « Voir toute la collection »
    if (collectionOverlay && !collectionOverlay.classList.contains("hidden")) {
      const cards = Array.from(collectionGridEl?.querySelectorAll(".poster-card") || []);
      const closeBtn = document.getElementById("btn-close-collection");
      const ae = document.activeElement;
      if (handleWebGridArrow(
        e,
        cards,
        () => { (btnColTop && !btnColTop.classList.contains("hidden") ? btnColTop : closeBtn)?.focus({ preventScroll: true }); },
        () => {
          if (btnColLoadMore && !btnColLoadMore.classList.contains("hidden")) {
            btnColLoadMore.focus({ preventScroll: true });
            btnColLoadMore.scrollIntoView({ behavior: "smooth", block: "nearest" });
          }
        }
      )) return;
      if (e.key === "ArrowDown" && (ae === closeBtn || ae === btnColTop) && cards.length) {
        e.preventDefault();
        cards[0].focus({ preventScroll: true });
        cards[0].scrollIntoView({ behavior: "smooth", block: "nearest" });
      }
      return;
    }

    const activeTopBtn = document.querySelector(".top-nav .nav-btn.active:not(.hidden)") || document.querySelector(".top-nav .nav-btn:not(.hidden)");
    const ae = document.activeElement;
    // Récupération anti-perte de focus sur PC & Web TV : si le focus est tombé sur body, cible la ligne survolée ou centrée à l'écran !
    if (!ae || ae === document.body || ae === document.documentElement) {
      const homeTabEl = document.getElementById("tab-home");
      if (homeTabEl && !homeTabEl.classList.contains("hidden")) {
        const visRows = Array.from(homeTabEl.querySelectorAll("#home-rows .row-block:not(.hidden)"));
        const targetRow = pickBestVisibleHomeRow(visRows);
        const firstCard = targetRow?.querySelector(".poster-card, .see-all-card");
        if (firstCard) {
          e.preventDefault();
          if (e.key === "ArrowRight" || e.key === "ArrowLeft") {
            const sc = targetRow.querySelector(".row-scroll");
            if (sc) sc.scrollBy({ left: (e.key === "ArrowRight" ? 1 : -1) * Math.max(280, Math.round(sc.clientWidth * 0.72)), behavior: "smooth" });
          }
          firstCard.focus({ preventScroll: true });
          return;
        }
      }
      const fallbackEl = document.querySelector(".tab-view:not(.hidden) .poster-card, .tab-view:not(.hidden) .cal-entry-card, .tab-view:not(.hidden) .tv-channel-card, .tab-view:not(.hidden) button:not(.hidden)") || activeTopBtn;
      if (fallbackEl) {
        e.preventDefault();
        fallbackEl.focus({ preventScroll: true });
        fallbackEl.scrollIntoView({ behavior: "auto", block: "nearest", inline: "nearest" });
        return;
      }
    }

    // 0b. Navigation horizontale fluide dans la barre supérieure (.top-bar) : onglets + avatar profil sans jamais perdre le focus
    if (ae && ae.closest(".top-bar") && (e.key === "ArrowLeft" || e.key === "ArrowRight")) {
      const topItems = Array.from(document.querySelectorAll(".top-bar .nav-btn:not(.hidden), .top-bar #btn-active-profile:not(.hidden)"))
        .filter(el => el.offsetParent !== null);
      const tIdx = topItems.indexOf(ae);
      if (tIdx >= 0) {
        e.preventDefault();
        const nxt = topItems[Math.max(0, Math.min(topItems.length - 1, tIdx + (e.key === "ArrowRight" ? 1 : -1)))];
        if (nxt) nxt.focus({ preventScroll: true });
        return;
      }
    }

    // 1. Navigation dédiée dans l'onglet Accueil (bords horizontaux verrouillés + chaîne complète TopBar <-> Bannière MAJ <-> Hero <-> Thèmes <-> Lignes)
    const homeTab = document.getElementById("tab-home");
    if (homeTab && !homeTab.classList.contains("hidden")) {
      const homeRows = Array.from(homeTab.querySelectorAll("#home-rows .row-block:not(.hidden)"));
      const updBanner = document.getElementById("home-update-banner");
      const updVisible = Boolean(updBanner && !updBanner.classList.contains("hidden"));
      const updBtns = updVisible ? Array.from(updBanner.querySelectorAll("button:not(.hidden)")).filter(b => b.offsetParent !== null) : [];
      const themeBar = document.getElementById("home-theme-bar");
      const themeVisible = Boolean(themeBar && !themeBar.classList.contains("hidden") && themeBar.querySelector(".home-theme-pill"));
      const activeThemePill = themeVisible ? (themeBar.querySelector(".home-theme-pill.active") || themeBar.querySelector(".home-theme-pill")) : null;
      const heroSlidesEls = Array.from(homeTab.querySelectorAll("#home-hero-carousel .hero-slide"));
      const activeHeroSlideEl = heroSlidesEls[state.heroIndex] || heroSlidesEls[0] || null;
      const heroPlayBtn = activeHeroSlideEl?.querySelector(".hero-play-btn") || homeTab.querySelector("#home-hero-carousel button");
      const heroFavBtn = activeHeroSlideEl?.querySelector(".hero-fav-btn") || null;
      const curRow = ae?.closest?.(".row-block");
      const beh = isRapid ? "auto" : "smooth";

      const pinHeroTop = () => {
        const heroEl = document.getElementById("home-hero-carousel");
        if (updVisible && heroEl) {
          heroEl.scrollIntoView({ behavior: beh, block: "start" });
        } else {
          window.scrollTo({ top: 0, behavior: beh });
        }
      };

      // Bannière de mise à jour sur l'Accueil (Gauche/Droite entre boutons, Haut -> TopBar, Bas -> Hero)
      if (ae && updVisible && ae.closest("#home-update-banner")) {
        const uIdx = updBtns.indexOf(ae);
        if (e.key === "ArrowLeft" || e.key === "ArrowRight") {
          e.preventDefault();
          const nxt = updBtns[Math.max(0, Math.min(updBtns.length - 1, uIdx + (e.key === "ArrowRight" ? 1 : -1)))];
          if (nxt) nxt.focus({ preventScroll: true });
          return;
        }
        if (e.key === "ArrowUp" && activeTopBtn) {
          e.preventDefault();
          activeTopBtn.focus({ preventScroll: true });
          window.scrollTo({ top: 0, behavior: beh });
          return;
        }
        if (e.key === "ArrowDown") {
          e.preventDefault();
          const nextDown = heroPlayBtn || activeThemePill || pickTargetCardInHomeRow(homeRows[0], ae);
          if (nextDown) {
            nextDown.focus({ preventScroll: true });
            if (nextDown === heroPlayBtn) pinHeroTop();
            else nextDown.scrollIntoView({ behavior: beh, block: "center" });
          }
          return;
        }
      }

      if (ae && themeVisible && ae.closest("#home-theme-bar")) {
        const pills = Array.from(themeBar.querySelectorAll(".home-theme-pill"));
        const pIdx = pills.indexOf(ae);
        if (e.key === "ArrowRight" || e.key === "ArrowLeft") {
          e.preventDefault();
          const nxt = pills[Math.max(0, Math.min(pills.length - 1, pIdx + (e.key === "ArrowRight" ? 1 : -1)))];
          if (nxt) { nxt.focus({ preventScroll: true }); nxt.scrollIntoView({ behavior: beh, block: "nearest", inline: "center" }); }
          return;
        }
        if (e.key === "ArrowDown" && homeRows.length) {
          e.preventDefault();
          const fc = pickTargetCardInHomeRow(homeRows[0], ae);
          if (fc) { fc.focus({ preventScroll: true }); fc.scrollIntoView({ behavior: beh, block: "center", inline: "nearest" }); }
          return;
        }
        if (e.key === "ArrowUp") {
          e.preventDefault();
          const hp = heroPlayBtn || updBtns[0] || activeTopBtn;
          if (hp) {
            hp.focus({ preventScroll: true });
            if (hp === heroPlayBtn) pinHeroTop();
            else window.scrollTo({ top: 0, behavior: beh });
          }
          return;
        }
      }

      // Navigation naturelle Gauche / Droite dans le carrousel Hero (verrouillé plein cadre, zéro découpe en haut) :
      // - Sur « Lecture » + Flèche Gauche -> affiche précédente (focus conservé sur Lecture)
      // - Sur « + Ma liste » + Flèche Droite -> affiche suivante (focus conservé sur + Ma liste)
      if (ae && ae.closest("#home-hero-carousel")) {
        if (e.key === "ArrowLeft") {
          e.preventDefault();
          if (ae.classList.contains("hero-fav-btn") && heroPlayBtn) {
            heroPlayBtn.focus({ preventScroll: true });
          } else if (state.heroSlides.length > 1) {
            goToHeroSlide(state.heroIndex - 1);
            startHeroAutoSlide();
            const newSlide = homeTab.querySelectorAll("#home-hero-carousel .hero-slide")[state.heroIndex];
            newSlide?.querySelector(".hero-play-btn")?.focus({ preventScroll: true });
          }
          pinHeroTop();
          return;
        }
        if (e.key === "ArrowRight") {
          e.preventDefault();
          if (ae.classList.contains("hero-play-btn") && heroFavBtn) {
            heroFavBtn.focus({ preventScroll: true });
          } else if (state.heroSlides.length > 1) {
            goToHeroSlide(state.heroIndex + 1);
            startHeroAutoSlide();
            const newSlide = homeTab.querySelectorAll("#home-hero-carousel .hero-slide")[state.heroIndex];
            newSlide?.querySelector(".hero-fav-btn")?.focus({ preventScroll: true });
          }
          pinHeroTop();
          return;
        }
      }

      if (curRow && (e.key === "ArrowRight" || e.key === "ArrowLeft")) {
        const items = Array.from(curRow.querySelectorAll(".poster-card, .see-all-card"));
        const idx = items.indexOf(ae);
        if (idx >= 0) {
          e.preventDefault();
          const scroller = curRow.querySelector(".row-scroll");
          const scrollCardComfortably = (cardEl) => {
            if (!scroller) {
              cardEl.scrollIntoView({ behavior: beh, block: "nearest", inline: "nearest" });
              return;
            }
            const sr = scroller.getBoundingClientRect();
            const cr = cardEl.getBoundingClientRect();
            const margin = Math.min(84, Math.max(24, Math.round(sr.width * 0.08)));
            if (cr.right > sr.right - margin) {
              scroller.scrollBy({ left: Math.round(cr.right - (sr.right - margin)), behavior: beh });
            } else if (cr.left < sr.left + margin) {
              scroller.scrollBy({ left: Math.round(cr.left - (sr.left + margin)), behavior: beh });
            }
          };
          if (e.key === "ArrowRight") {
            if (idx + 1 < items.length) {
              items[idx + 1].focus({ preventScroll: true });
              scrollCardComfortably(items[idx + 1]);
            } else if (ae.classList.contains("see-all-card") && !e.repeat) {
              // Appui franc Droite une fois sur « Voir toute la collection → » : ouvre directement la suite !
              ae.click();
            }
          } else if (idx > 0) {
            items[idx - 1].focus({ preventScroll: true });
            scrollCardComfortably(items[idx - 1]);
          }
          return;
        }
      }
      if (curRow && (e.key === "ArrowDown" || e.key === "ArrowUp")) {
        const rIdx = homeRows.indexOf(curRow);
        if (rIdx >= 0) {
          e.preventDefault();
          if (e.key === "ArrowDown") {
            if (rIdx + 1 < homeRows.length) {
              const target = pickTargetCardInHomeRow(homeRows[rIdx + 1], ae);
              if (target) {
                target.focus({ preventScroll: true });
                target.scrollIntoView({ behavior: beh, block: "center", inline: "nearest" });
              }
            }
          } else {
            if (rIdx > 0) {
              const target = pickTargetCardInHomeRow(homeRows[rIdx - 1], ae);
              if (target) {
                target.focus({ preventScroll: true });
                target.scrollIntoView({ behavior: beh, block: "center", inline: "nearest" });
              }
            } else if (activeThemePill) {
              activeThemePill.focus({ preventScroll: true });
              activeThemePill.scrollIntoView({ behavior: beh, block: "center", inline: "center" });
            } else if (heroPlayBtn) {
              heroPlayBtn.focus({ preventScroll: true });
              pinHeroTop();
            } else if (updBtns[0]) {
              updBtns[0].focus({ preventScroll: true });
              window.scrollTo({ top: 0, behavior: beh });
            } else if (activeTopBtn) {
              activeTopBtn.focus({ preventScroll: true });
              window.scrollTo({ top: 0, behavior: beh });
            }
          }
          return;
        }
      }
      if (e.key === "ArrowDown" && ae && ae.closest(".top-bar")) {
        const firstTarget = updBtns[0] || heroPlayBtn || activeThemePill || pickTargetCardInHomeRow(homeRows[0], ae);
        if (firstTarget) {
          e.preventDefault();
          firstTarget.focus({ preventScroll: true });
          if (firstTarget === updBtns[0]) {
            window.scrollTo({ top: 0, behavior: beh });
          } else if (firstTarget === heroPlayBtn) {
            pinHeroTop();
          } else {
            firstTarget.scrollIntoView({ behavior: beh, block: "center", inline: "nearest" });
          }
          return;
        }
      }
      if (e.key === "ArrowDown" && ae && ae.closest("#home-hero-carousel")) {
        const nextDown = activeThemePill || pickTargetCardInHomeRow(homeRows[0], ae);
        if (nextDown) {
          e.preventDefault();
          nextDown.focus({ preventScroll: true });
          nextDown.scrollIntoView({ behavior: beh, block: "center", inline: "nearest" });
          return;
        }
      }
      if (e.key === "ArrowUp" && ae && ae.closest("#home-hero-carousel")) {
        const nextUp = updBtns[0] || activeTopBtn;
        if (nextUp) {
          e.preventDefault();
          nextUp.focus({ preventScroll: true });
          window.scrollTo({ top: 0, behavior: beh });
          return;
        }
      }
    }

    // 2. Navigation dédiée dans l'onglet Ma liste (filtres <-> grille complète sans blocage)
    const favTab = document.getElementById("tab-favorites");
    if (favTab && !favTab.classList.contains("hidden")) {
      const filters = Array.from(favTab.querySelectorAll("#favorites-filter-row .pill-btn"));
      const activeFilterBtn = favTab.querySelector("#favorites-filter-row .pill-btn.active") || filters[0];
      const cards = Array.from(favTab.querySelectorAll("#favorites-grid .poster-card"));
      if (handleWebGridArrow(e, cards, () => { (activeFilterBtn || activeTopBtn)?.focus({ preventScroll: true }); })) return;
      if (e.key === "ArrowDown" && ae && ae.closest("#favorites-filter-row") && cards.length) {
        e.preventDefault();
        cards[0].focus({ preventScroll: true });
        cards[0].scrollIntoView({ behavior: e.repeat ? "auto" : "smooth", block: "center" });
        return;
      }
      if (e.key === "ArrowUp" && ae && ae.closest("#favorites-filter-row") && activeTopBtn) {
        e.preventDefault();
        activeTopBtn.focus({ preventScroll: true });
        return;
      }
      if (e.key === "ArrowDown" && ae && ae.closest(".top-bar") && (activeFilterBtn || cards[0])) {
        e.preventDefault();
        (activeFilterBtn || cards[0]).focus({ preventScroll: true });
        return;
      }
      const fIdx = filters.indexOf(ae);
      if (fIdx >= 0 && (e.key === "ArrowRight" || e.key === "ArrowLeft")) {
        e.preventDefault();
        const nxt = filters[Math.max(0, Math.min(filters.length - 1, fIdx + (e.key === "ArrowRight" ? 1 : -1)))];
        nxt.focus({ preventScroll: true });
        return;
      }
    }

    // 2b. Navigation dédiée dans l'onglet « Au hasard » (barre haute -> Films/Séries/Autre tirage <-> Regarder/Ma liste)
    const randTab = document.getElementById("tab-random");
    if (randTab && !randTab.classList.contains("hidden")) {
      const randFilters = Array.from(randTab.querySelectorAll(".random-filters .random-filter-btn"));
      const randRollBtn = document.getElementById("btn-roll-random");
      const randTopRow = [...randFilters, ...(randRollBtn ? [randRollBtn] : [])];
      const randCardBtns = Array.from(randTab.querySelectorAll("#random-stage button:not(.hidden)"));
      const firstMovieFilter = randFilters[0] || randRollBtn;
      if (e.key === "ArrowDown" && ae && ae.closest(".top-bar") && firstMovieFilter) {
        e.preventDefault();
        firstMovieFilter.focus({ preventScroll: true });
        return;
      }
      const topIdx = randTopRow.indexOf(ae);
      if (topIdx >= 0) {
        if (e.key === "ArrowRight") {
          e.preventDefault();
          if (topIdx + 1 < randTopRow.length) randTopRow[topIdx + 1].focus({ preventScroll: true });
          return;
        }
        if (e.key === "ArrowLeft") {
          e.preventDefault();
          if (topIdx > 0) randTopRow[topIdx - 1].focus({ preventScroll: true });
          return;
        }
        if (e.key === "ArrowUp" && activeTopBtn) {
          e.preventDefault();
          activeTopBtn.focus({ preventScroll: true });
          return;
        }
        if (e.key === "ArrowDown" && randCardBtns.length) {
          e.preventDefault();
          randCardBtns[0].focus({ preventScroll: true });
          return;
        }
      }
      const cardIdx = randCardBtns.indexOf(ae);
      if (cardIdx >= 0) {
        if (e.key === "ArrowRight") {
          e.preventDefault();
          if (cardIdx + 1 < randCardBtns.length) randCardBtns[cardIdx + 1].focus({ preventScroll: true });
          return;
        }
        if (e.key === "ArrowLeft") {
          e.preventDefault();
          if (cardIdx > 0) randCardBtns[cardIdx - 1].focus({ preventScroll: true });
          return;
        }
        if (e.key === "ArrowUp" && firstMovieFilter) {
          e.preventDefault();
          firstMovieFilter.focus({ preventScroll: true });
          return;
        }
        if (e.key === "ArrowDown" && randRollBtn && ae !== randRollBtn) {
          e.preventDefault();
          randRollBtn.focus({ preventScroll: true });
          return;
        }
      }
    }

    // 3. Navigation dédiée dans l'onglet Recherche (barre haute <-> champ <-> historique <-> filtres <-> résultats <-> personnalités)
    const searchTab = document.getElementById("tab-search");
    if (searchTab && !searchTab.classList.contains("hidden")) {
      const searchInput = document.getElementById("search-input");
      const histBtns = Array.from(searchTab.querySelectorAll("#search-history-row .pill-btn"));
      const filterBtns = Array.from(searchTab.querySelectorAll("#search-filter-row .pill-btn"));
      const activeFilterBtn = searchTab.querySelector("#search-filter-row .pill-btn.active") || filterBtns[0] || null;
      const cards = Array.from(searchTab.querySelectorAll("#search-results .poster-card"));
      const peopleBtns = Array.from(searchTab.querySelectorAll("#search-people-row .cast-chip, #search-results .cast-chip"));
      const firstResultTarget = cards[0] || peopleBtns[0] || null;
      const upperFromResults = () => {
        (activeFilterBtn || histBtns[0] || searchInput || activeTopBtn)?.focus({ preventScroll: true });
      };

      if (handleWebGridArrow(e, cards, upperFromResults)) return;

      if (e.key === "ArrowDown") {
        if (ae && ae.closest(".top-bar") && searchInput) {
          e.preventDefault(); searchInput.focus({ preventScroll: true }); return;
        }
        if (ae === searchInput) {
          const nxt = histBtns[0] || activeFilterBtn || firstResultTarget;
          if (nxt) { e.preventDefault(); nxt.focus({ preventScroll: true }); nxt.scrollIntoView({ behavior: "smooth", block: "center" }); return; }
        }
        if (ae && ae.closest("#search-history-row")) {
          const nxt = activeFilterBtn || firstResultTarget;
          if (nxt) { e.preventDefault(); nxt.focus({ preventScroll: true }); nxt.scrollIntoView({ behavior: "smooth", block: "center" }); return; }
        }
        if (ae && ae.closest("#search-filter-row") && firstResultTarget) {
          e.preventDefault();
          firstResultTarget.focus({ preventScroll: true });
          firstResultTarget.scrollIntoView({ behavior: "smooth", block: "center" });
          return;
        }
      } else if (e.key === "ArrowUp") {
        if (ae === searchInput && activeTopBtn) {
          e.preventDefault(); activeTopBtn.focus({ preventScroll: true }); return;
        }
        if (ae && ae.closest("#search-history-row") && searchInput) {
          e.preventDefault(); searchInput.focus({ preventScroll: true }); return;
        }
        if (ae && ae.closest("#search-filter-row")) {
          e.preventDefault(); (histBtns[0] || searchInput || activeTopBtn)?.focus({ preventScroll: true }); return;
        }
        const pIdx = peopleBtns.indexOf(ae);
        if (pIdx >= 0) {
          e.preventDefault();
          const up = cards[cards.length - 1] || activeFilterBtn || searchInput;
          up?.focus({ preventScroll: true });
          up?.scrollIntoView({ behavior: "smooth", block: "center" });
          return;
        }
      } else if (e.key === "ArrowLeft" || e.key === "ArrowRight") {
        const fIdx = filterBtns.indexOf(ae);
        if (fIdx >= 0) {
          e.preventDefault();
          filterBtns[Math.max(0, Math.min(filterBtns.length - 1, fIdx + (e.key === "ArrowRight" ? 1 : -1)))]?.focus({ preventScroll: true });
          return;
        }
        const hIdx = histBtns.indexOf(ae);
        if (hIdx >= 0) {
          e.preventDefault();
          histBtns[Math.max(0, Math.min(histBtns.length - 1, hIdx + (e.key === "ArrowRight" ? 1 : -1)))]?.focus({ preventScroll: true });
          return;
        }
        const pIdx = peopleBtns.indexOf(ae);
        if (pIdx >= 0) {
          e.preventDefault();
          peopleBtns[Math.max(0, Math.min(peopleBtns.length - 1, pIdx + (e.key === "ArrowRight" ? 1 : -1)))]?.focus({ preventScroll: true });
          return;
        }
      }
    }

    // 4. Navigation dédiée dans l'onglet Calendrier : filtres <-> liste complète des sorties (sans blocage !)
    const calTab = document.getElementById("tab-calendar");
    if (calTab && !calTab.classList.contains("hidden")) {
      const cards = Array.from(calTab.querySelectorAll("#calendar-list .calendar-card"));
      const filters = Array.from(calTab.querySelectorAll("#calendar-filter-row .pill-btn"));
      const activeFilterBtn = calTab.querySelector("#calendar-filter-row .pill-btn.active") || filters[0];

      if (e.key === "ArrowDown") {
        if (ae && ae.closest("#calendar-filter-row")) {
          if (cards.length) {
            e.preventDefault();
            cards[0].focus({ preventScroll: true });
            cards[0].scrollIntoView({ behavior: e.repeat ? "auto" : "smooth", block: "center" });
          }
          return;
        }
        const idx = cards.indexOf(ae);
        if (idx >= 0) {
          e.preventDefault();
          const next = cards[Math.min(cards.length - 1, idx + 1)];
          next.focus({ preventScroll: true });
          next.scrollIntoView({ behavior: e.repeat ? "auto" : "smooth", block: "nearest" });
          return;
        }
        if (ae && ae.closest(".top-bar") && activeFilterBtn) {
          e.preventDefault();
          activeFilterBtn.focus({ preventScroll: true });
          return;
        }
      } else if (e.key === "ArrowUp") {
        if (ae && ae.closest("#calendar-filter-row") && activeTopBtn) {
          e.preventDefault();
          activeTopBtn.focus({ preventScroll: true });
          return;
        }
        const idx = cards.indexOf(ae);
        if (idx > 0) {
          e.preventDefault();
          const prev = cards[idx - 1];
          prev.focus({ preventScroll: true });
          prev.scrollIntoView({ behavior: e.repeat ? "auto" : "smooth", block: "nearest" });
          return;
        }
        if (idx === 0 && activeFilterBtn) {
          e.preventDefault();
          activeFilterBtn.focus({ preventScroll: true });
          window.scrollTo({ top: 0, behavior: e.repeat ? "auto" : "smooth" });
          return;
        }
      } else if (e.key === "ArrowRight" || e.key === "ArrowLeft") {
        const fIdx = filters.indexOf(ae);
        if (fIdx >= 0) {
          e.preventDefault();
          const nxt = filters[Math.max(0, Math.min(filters.length - 1, fIdx + (e.key === "ArrowRight" ? 1 : -1)))];
          nxt.focus({ preventScroll: true });
          return;
        }
      }
    }
  });

  let prefetchedNextEpId = "";
  async function prefetchNextEpisodeWebStream() {
    const nextEp = getNextEpisodeObj();
    const prof = activeProfile();
    if (!nextEp || !prof || !state.currentDetail || prefetchedNextEpId === nextEp.id) return;
    prefetchedNextEpId = nextEp.id;
    const base = baseUrl(prof.manifestUrl);
    const stType = state.currentDetail.type || "series";
    const ck = `${stType}:${nextEp.id}`;
    try {
      let raw = webStreamsCache.get(ck)?.streams || [];
      if (!raw.length) {
        const d = await fetchJson(`${base}/stream/${stType}/${encodeURIComponent(nextEp.id)}.json`, 8000);
        raw = (d?.streams || []).filter(s => isSafeDirectStream(s, stType === "tv"));
        if (raw.length) webStreamsCache.set(ck, { ts: Date.now(), streams: raw });
      }
      if (raw.length && getActiveGateway()) {
        const savedLang = getSavedTitleLangPref(state.currentPreview) || state.activeLangMode || state.settings.langMode || "vf";
        const seasonPeers = (state.currentEpisodes || []).filter(e => (e.season ?? 1) === (nextEp.season ?? 1));
        const ordered = prepareWebStreamsForEpisode(raw, nextEp.season ?? 1, nextEp.episode ?? 1, nextEp.title || nextEp.name || "", seasonPeers, savedLang);
        if (ordered.length) {
          // Pré-chauffe légère uniquement (probe/redirect, NE TUE JAMAIS la session en cours de lecture !)
          prewarmTopStreams([ordered[0]]);
        }
      }
    } catch {}
  }

  let isLoadingNextEpisodeWeb = false;
  let webNextEpTransitionGuardUntil = 0;
  const webPlayedEpisodeUrls = new Map();

  btnNextEpisode.addEventListener("click", async () => {
    if (isLoadingNextEpisodeWeb) return;
    const nextEp = getNextEpisodeObj();
    const prof = activeProfile();
    if (!nextEp || !prof || !state.currentDetail || nextEp.id === state.currentEpisodeId) return;
    isLoadingNextEpisodeWeb = true;
    webNextEpTransitionGuardUntil = Date.now() + 10000;
    saveWatchProgress(realCurrentTime(), realDuration());
    // Masquer IMMEDIATEMENT l'encart fin d'épisode et couper l'ancienne vidéo AVANT le fetch réseau !
    resetPlayerNetflixOverlays();
    const base = baseUrl(prof.manifestUrl);
    const stType = state.currentDetail.type || "series";
    setSpinner(true, `Chargement de ${formatEpLabel(nextEp)}...`);
    videoEl.pause();
    stopSpeech();
    try { videoEl.removeAttribute("src"); videoEl.load(); } catch {}

    try {
      const ck = `${stType}:${nextEp.id}`;
      const cachedStreams = webStreamsCache.get(ck);
      const [stRes, subRes] = await Promise.allSettled([
        (cachedStreams && (Date.now() - cachedStreams.ts) < 300000 && cachedStreams.streams.length)
          ? Promise.resolve({ streams: cachedStreams.streams })
          : fetchJson(`${base}/stream/${stType}/${encodeURIComponent(nextEp.id)}.json`),
        fetchJson(`${base}/subtitles/${stType}/${encodeURIComponent(nextEp.id)}.json`)
      ]);
      const raw = (stRes.status === "fulfilled" ? (stRes.value.streams || []) : []).filter(s => isSafeDirectStream(s, stType === "tv"));
      if (raw.length) webStreamsCache.set(ck, { ts: Date.now(), streams: raw });

      const origLangIso = inferWebOriginalLanguage(state.currentDetail?.originalLanguage || state.currentPreview?.originalLanguage, state.currentDetail?.country || state.currentPreview?.country, state.currentDetail?.language || state.currentPreview?.language, state.currentPreview?.id);
      const isFrOrigNext = isFrenchOriginalWeb(origLangIso);
      const savedNextLang = getSavedTitleLangPref(state.currentPreview);
      const savedNextAd = getSavedTitleAdPref(state.currentPreview);
      const nextMode = savedNextAd ? "ad" : (isFrOrigNext ? "vf" : (savedNextLang || state.activeLangMode || state.settings.langMode || "vf"));
      const seasonPeers = (state.currentEpisodes || []).filter(e => (e.season ?? 1) === (nextEp.season ?? 1));
      const matchedNext = prepareWebStreamsForEpisode(raw, nextEp.season ?? 1, nextEp.episode ?? 1, nextEp.title || nextEp.name || "", seasonPeers, nextMode, {
        title: state.currentDetail?.name || state.currentPreview?.name || "",
        type: stType,
        year: extractWebYearInt(state.currentDetail?.releaseInfo || state.currentPreview?.releaseInfo || "")
      });
      const sortedStreams = await filterHealthyStreamsRealtimeWeb(matchedNext, false, 6);
      // Garde anti-doublon stricte : ne JAMAIS rejouer une URL vidéo déjà jouée pour un épisode précédent !
      const nonDupStreams = sortedStreams.filter(st => {
        const prevEp = webPlayedEpisodeUrls.get(st.url);
        return !prevEp || prevEp === nextEp.id;
      });
      const streams = nonDupStreams.length ? nonDupStreams : sortedStreams;
      if (!streams.length) {
        setSpinner(false, "");
        nfSubline.textContent = `Aucun flux pour ${formatEpLabel(nextEp)}.`;
        return;
      }
      const subs = (subRes.status === "fulfilled" ? (subRes.value.subtitles || []) : [])
        .sort((a, b) => (isFrenchLang(b.lang) ? 1 : 0) - (isFrenchLang(a.lang) ? 1 : 0));
      const langSel = selectWebStreamForLanguage(streams, subs, nextMode === "ad" ? "vf" : nextMode, origLangIso);
      const bestNextIdx = langSel.unavailableMessage ? 0 : langSel.streamIndex;

      state.currentEpisodeId = nextEp.id;
      webHasQueuedNextEpisode = false;
      prefetchedNextEpId = "";
      state.currentEpisodeTitle = formatEpLabel(nextEp);
      state.currentSubtitles = subs;
      state.selectedSubUrl = isFrOrigNext ? null : ((subs.find(s => isFrenchLang(s.lang)) || subs[0])?.url || null);
      state.selectedSubLabel = "";
      state.activeAdMode = Boolean(savedNextAd);
      state.activeLangMode = (state.activeAdMode || isFrOrigNext) ? "vf" : (savedNextLang || state.activeLangMode || state.settings.langMode || "vf");
      state.userSubPref = (state.activeLangMode === "vf") ? "off" : "auto";
      updateLangToggleButton();
      updateAdToggleButton();
      state.multiAudioMuxed = false;
      state.muxedAudioIndices = [];
      state.activeStreams = streams;
      state.activeMediaTitle = `${state.currentDetail.name} — ${state.currentEpisodeTitle}`;
      state.pendingResumeSeconds = 0;
      state.hlsStartOffset = 0;
      state.hlsTotalDuration = 0;
      state.selectedAudioIdx = null;
      state.lastSpokenIdx = -1;
      lastSpokenCueKey = "";
      lastSpokenVoText = "";
      triedCount = 0;
      failedWebStreamIndices = new Set();
      document.getElementById("player-title").textContent = state.activeMediaTitle;
      btnNextEpisode.classList.toggle("hidden", !getNextEpisodeObj());
      resetPlayerNetflixOverlays();
      loadWebSkipSegments();
      playStreamAtIndex(bestNextIdx, { desiredLangMode: state.activeLangMode, wantAudioDesc: state.activeAdMode });
      if (state.activeLangMode === "vostfr" && !isFrOrigNext && state.selectedSubUrl) {
        await loadSubtitleCues(state.selectedSubUrl);
      } else {
        state.cues = [];
        subBanner.classList.add("hidden");
        subBanner.textContent = "";
      }
    } finally {
      isLoadingNextEpisodeWeb = false;
    }
  });

  function refreshOpenDetailResumeButton() {
    if (!state.currentPreview) return;
    const quickBtn = document.getElementById("btn-quick-play");
    if (quickBtn && !detailOverlay.classList.contains("hidden")) {
      const rSec = getSavedResume(state.currentPreview, state.currentEpisodeId);
      quickBtn.textContent = formatWebResumeBtnLabel(rSec, state.currentEpisodeId);
    }
    const oldCw = document.getElementById("continue-watching-row");
    const newCw = renderContinueWatchingRow();
    if (oldCw && newCw) oldCw.replaceWith(newCw);
    else if (!oldCw && newCw) {
      const homeRows = document.getElementById("home-rows");
      if (homeRows) homeRows.prepend(newCw);
    }
  }

  function closePlayer() {
    const wasLiveTv = state.isLiveTvPlayback;
    const wasTrailer = Boolean(state.isTrailerPlayback);
    state.isTrailerPlayback = false;
    state.trailerBundle = null;
    removeWebTrailerFallbackIframe();
    const playedPreview = (!wasLiveTv && !wasTrailer) ? state.currentPreview : null;
    const playedEpId = (!wasLiveTv && !wasTrailer) ? state.currentEpisodeId : null;
    if (!wasLiveTv && !wasTrailer && playedPreview) {
      webLastWatchedPreview = playedPreview;
      webPendingReturnToCw = true;
    }
    if (!wasLiveTv && !wasTrailer) {
      const curPos = realCurrentTime();
      const curDur = realDuration();
      if (!webHasQueuedNextEpisode) {
        const endCardVisible = nextEpCard && !nextEpCard.classList.contains("hidden");
        const nearEnd = curDur > 30 && (curPos / curDur) >= 0.90;
        if ((endCardVisible || nearEnd) && getNextEpisodeObj()) {
          queueNextEpisodeWebIfAvailable();
        } else {
          saveWatchProgress(curPos, curDur, true);
        }
      }
      trackerScrobble("stop", curPos, curDur).catch(() => {});
    }
    if (tvBoxClockTimer) { clearInterval(tvBoxClockTimer); tvBoxClockTimer = null; }
    state.isLiveTvPlayback = false;
    state.activeTvChannel = null;
    webTvStripOpen = false;
    webTvStripIdx = 0;
    webTvInfoOpen = false;
    document.getElementById("tv-box-info-card")?.classList.add("hidden");
    document.getElementById("tv-box-hud")?.classList.add("hidden");
    document.getElementById("tv-epg-drawer")?.classList.add("hidden");
    nfHud.classList.remove("hidden");
    resetPlayerNetflixOverlays();
    stopSubtitleTicker();
    stopWebSpeedBoost();
    hideSeekPreview();
    if (webPreviewScrubVideo) {
      try { webPreviewScrubVideo.pause(); webPreviewScrubVideo.removeAttribute("src"); webPreviewScrubVideo.load(); } catch {}
    }
    clearTimeout(playbackCheckTimer);
    clearTimeout(videoBlackCheckTimer);
    clearTimeout(hudHideTimer);
    clearTimeout(waitingSpinnerTimer);
    clearVideoFreezeFrame(true);
    clearEmbeddedSubTimers();
    subLoadGen++;
    destroyHls();
    clearVideoFreezeFrame(true);
    playerOverlay.classList.add("hidden");
    resetWebActivity();
    setBackgroundInertForPlayer(false);
    state.activeStreams = [];
    state.isSearchingAd = false;
    videoEl.pause();
    videoEl.querySelectorAll("track").forEach(tr => tr.remove());
    videoEl.removeAttribute("src");
    videoEl.load();
    stopSpeech();
    setSpinner(false, "");
    mkvNotice.classList.add("hidden");
    sourcesDrawer.classList.add("hidden");
    avDrawer.classList.add("hidden");
    if (!wasLiveTv && playedPreview) {
      // 1er Retour depuis le lecteur -> TOUJOURS revenir sur la fiche détail exacte de la série/film regardé (jamais un autre titre ni l'accueil) !
      const detailOpenForSame = !detailOverlay.classList.contains("hidden")
        && state.currentDetail
        && (state.currentDetail.id === playedPreview.id || state.currentPreview?.id === playedPreview.id);
      if (detailOpenForSame) {
        refreshOpenDetailResumeButton();
        requestAnimationFrame(() => {
          const qb = document.getElementById("btn-quick-play");
          if (qb && !qb.classList.contains("hidden")) {
            try { qb.focus({ preventScroll: true }); } catch {}
          }
        });
      } else {
        openDetail(playedPreview, false, playedEpId);
      }
    } else if (detailOverlay.classList.contains("hidden")) {
      restoreHomeReturnOrigin();
    }
  }

  document.getElementById("btn-close-player").addEventListener("click", closePlayer);
  document.getElementById("btn-tv-close-player")?.addEventListener("click", closePlayer);
  document.getElementById("btn-tv-player-fav")?.addEventListener("click", () => {
    if (!state.activeTvChannel) return;
    toggleTvFavorite(state.activeTvChannel);
    updateTvBoxHudEpgNow();
    showToast(isTvChannelFav(state.activeTvChannel) ? "⭐ Ajouté aux Favoris" : "Retiré des Favoris");
  });
  document.getElementById("btn-tv-restart")?.addEventListener("click", () => restartWebLiveFromStart());
  document.getElementById("btn-tv-rw-10s")?.addEventListener("click", () => seekWebLiveTimeshift(-10));
  document.getElementById("btn-tv-ff-10s")?.addEventListener("click", () => seekWebLiveTimeshift(+10));
  document.getElementById("btn-tv-go-live")?.addEventListener("click", () => returnWebLiveToDirect());
  document.getElementById("btn-tv-play-pause")?.addEventListener("click", () => {
    if (videoEl.paused) videoEl.play().catch(() => {}); else videoEl.pause();
    updateTvBoxHudEpgNow();
    showHud(true);
  });
  document.getElementById("btn-tv-info")?.addEventListener("click", () => {
    webTvInfoOpen = !webTvInfoOpen;
    updateTvBoxHudEpgNow();
    showHud(true);
  });
  document.getElementById("btn-tv-open-epg")?.addEventListener("click", () => openWebTvOqeeDrawer());
  document.getElementById("btn-tv-close-epg")?.addEventListener("click", () => closeWebTvOqeeDrawer());
  document.getElementById("tv-oqee-backdrop")?.addEventListener("click", () => closeWebTvOqeeDrawer());
  document.getElementById("btn-tv-strip-back")?.addEventListener("click", () => {
    webTvStripOpen = false;
    webTvStripIdx = 0;
    renderWebTvEpgDrawer();
  });
  document.getElementById("btn-tv-tab-favs")?.addEventListener("click", () => {
    const favs = loadTvFavsForProfile(activeProfile());
    if (!favs.length) { showToast("Aucun favori TV — ajoutez des chaînes avec ★"); return; }
    webTvDrawerTab = "favs";
    webTvDrawerIdx = 0;
    webTvStripOpen = false;
    renderWebTvEpgDrawer();
  });
  document.getElementById("btn-tv-tab-all")?.addEventListener("click", () => {
    webTvDrawerTab = "all";
    webTvStripOpen = false;
    const list = getWebTvDrawerChannels();
    const cur = state.activeTvChannel;
    const idx = cur ? list.findIndex(c => `${c.type}:${c.id}` === `${cur.type}:${cur.id}`) : 0;
    webTvDrawerIdx = idx >= 0 ? idx : 0;
    renderWebTvEpgDrawer();
  });
  document.getElementById("btn-tv-open-sources")?.addEventListener("click", () => {
    renderPlayerSourcesDrawer();
    sourcesDrawer.classList.remove("hidden");
    clearTimeout(hudHideTimer);
  });
  document.getElementById("btn-tv-fullscreen")?.addEventListener("click", () => {
    if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
    else playerOverlay.requestFullscreen?.().catch(() => { videoEl.webkitEnterFullscreen?.(); });
  });
  document.getElementById("btn-copy-stream").addEventListener("click", () => navigator.clipboard?.writeText(state.currentStreamUrl));

  function updateVoiceButton() {
    if (avVoiceToggle) avVoiceToggle.checked = state.voiceStActive;
    if (btnPlayerVoiceLabel) btnPlayerVoiceLabel.textContent = state.voiceStActive ? "Voix ST : ON" : "Voix ST : OFF";
    if (btnPlayerVoiceToggle) {
      btnPlayerVoiceToggle.style.background = state.voiceStActive ? "rgba(147, 51, 234, 0.85)" : "";
      btnPlayerVoiceToggle.setAttribute("aria-pressed", state.voiceStActive ? "true" : "false");
    }
    updateVoiceOverSeekButtons();
    updatePlayerStatusLine();
  }

  videoEl.addEventListener("pause", () => {
    syncPlayPauseButtonUi(true);
    stopSubtitleTicker();
    stopSpeech();
    if (!state.isLiveTvPlayback) {
      saveWatchProgress(realCurrentTime(), realDuration());
      trackerScrobble("pause", realCurrentTime(), realDuration()).catch(() => {});
    } else {
      updateTvBoxHudEpgNow();
    }
    showHud(false);
  });

  videoEl.addEventListener("play", () => {
    syncPlayPauseButtonUi(false);
    updateMediaSessionHandlers();
    if (!state.isLiveTvPlayback) {
      startSubtitleTicker();
      trackerScrobble("start", realCurrentTime(), realDuration()).catch(() => {});
    } else {
      updateTvBoxHudEpgNow();
    }
  });

  videoEl.addEventListener("timeupdate", () => {
    if (videoEl.currentTime > 0.05 && videoEl.videoWidth > 0 && (!videoFreezeBackdrop?.classList.contains("hidden") || !videoFreezeCanvas?.classList.contains("hidden"))) {
      clearVideoFreezeFrame(false);
    }
    if (state.isLiveTvPlayback) return;
    const cur = realCurrentTime();
    const dur = realDuration();

    // Ne jamais muter le slider/temps quand le HUD est masqué (évite les événements AXValueChanged 4x/sec dans WebKit VoiceOver !)
    if (!nfHud.classList.contains("hud-hidden") && !isSeekingSlider && !isRemoteSeeking && dur > 1) {
      nfSeek.max = String(dur);
      nfSeek.value = String(Math.min(cur, dur));
      nfTimeCur.textContent = formatShortTime(cur);
      nfTimeDur.textContent = formatShortTime(dur);
    }

    const now = Date.now();
    if (!videoEl.paused && now - state.lastProgressSaveTs > 5000) {
      state.lastProgressSaveTs = now;
      saveWatchProgress(cur, dur);
    }
    // Préchargement silencieux de l'épisode suivant à mi-épisode (ou dès 15s sur épisode court ex. Kaamelott) -> enchaînement quasi-instantané !
    if (!videoEl.paused && dur > 15 && ((dur < 600 && cur >= 15) || (dur >= 600 && cur >= dur * 0.55))) {
      prefetchNextEpisodeWebStream();
    }
    evaluateWebSkipAndEndOverlays(cur, dur, false);
    if (!videoEl.paused && !playerOverlay.classList.contains("hidden") && !subTickerTimer) {
      startSubtitleTicker();
    }
    evaluateSubtitlesNow(true);
  });

  function findCueIndex(t) {
    let lo = 0, hi = state.cues.length - 1, cand = -1;
    while (lo <= hi) {
      const mid = (lo + hi) >> 1;
      if (state.cues[mid].start <= t) { cand = mid; lo = mid + 1; }
      else hi = mid - 1;
    }
    if (cand < 0) return -1;
    for (let i = cand; i >= Math.max(0, cand - 2); i--) {
      if (t >= state.cues[i].start && t <= state.cues[i].end) return i;
    }
    return -1;
  }

  let lastWebSpokenAt = 0;
  function pickBestFrenchWebVoice() {
    if (!("speechSynthesis" in window)) return null;
    const all = window.speechSynthesis.getVoices() || [];
    const fr = all.filter(v => (v.lang || "").toLowerCase().startsWith("fr"));
    if (!fr.length) return null;
    const preferred = fr.find(v => /audrey|thomas|am[ée]lie|marie|aurelie/i.test(v.name || "") && (v.lang || "").toLowerCase().startsWith("fr-fr"))
      || fr.find(v => (v.lang || "").toLowerCase().startsWith("fr-fr"))
      || fr[0];
    return preferred || null;
  }
  function dispatchVoNow(cleanTxt) {
    if (!voLivePool.length) return;
    // Anneau 3 pistes dans le viewport (z-index 220, opacité 1) :
    // 1) Vide uniquement le slot le plus ancien (n'interrompt JAMAIS celui qui vient de parler)
    // 2) Insère un nouveau nœud <span> dans un conteneur garanti vide -> AXLiveRegionChanged fiable à 100 % sur iPadOS !
    voAnnounceIdx = (voAnnounceIdx + 1) % voLivePool.length;
    if (voLivePool.length >= 3) {
      const oldestIdx = (voAnnounceIdx + 1) % voLivePool.length;
      const oldestEl = voLivePool[oldestIdx];
      if (oldestEl && oldestEl.firstChild) oldestEl.textContent = "";
    }
    const target = voLivePool[voAnnounceIdx];
    if (target.firstChild) target.textContent = "";
    const sp = document.createElement("span");
    sp.lang = "fr";
    sp.textContent = cleanTxt;
    target.appendChild(sp);
    const nowMs = Date.now();
    lastSpokenVoAt = nowMs;
    lastSpokenVoText = cleanTxt;
  }

  function normalizeSpeechDedup(raw) {
    return String(raw || "")
      .toLowerCase()
      .replace(/[^\p{L}\p{N}]+/gu, " ")
      .trim();
  }

  function speakLine(text, force = false) {
    const cleanTxt = String(text || "").replace(/\s+/g, " ").trim();
    const normTxt = normalizeSpeechDedup(cleanTxt);
    if (!cleanTxt || !normTxt) return true;
    const nowMs = Date.now();
    // Anti-doublon strict (15 s) sur texte normalisé : empêche la Voix HD de lire deux fois la même réplique d'affilée
    if (!force) {
      if (normTxt === normalizeSpeechDedup(lastSpokenVoText) && (nowMs - lastSpokenVoAt) < 15000) return true;
      if ((nowMs - lastSpokenVoAt) < 220) return false;
    }

    const mode = state.settings.mode || "neural";
    if (mode === "neural") {
      lastSpokenVoAt = nowMs;
      lastSpokenVoText = cleanTxt;
      playNeuralTts(cleanTxt, force);
      return true;
    }
    if (mode !== "speech") {
      dispatchVoNow(cleanTxt);
      return true;
    }
    if (!("speechSynthesis" in window)) return true;
    try {
      if (window.speechSynthesis.paused) window.speechSynthesis.resume();
      window.speechSynthesis.cancel();
      const u = new SpeechSynthesisUtterance(cleanTxt);
      u.lang = "fr-FR";
      u.rate = Number(state.settings.rate) || 1.05;
      const bestVoice = pickBestFrenchWebVoice();
      if (bestVoice) u.voice = bestVoice;
      window.speechSynthesis.speak(u);
    } catch {}
    return true;
  }

  function stopSpeech() {
    stopTtsAudio();
    clearTimeout(pendingVoTimer);
    pendingVoTimer = null;
    pendingVoLine = "";
    estimatedVoEndAt = 0;
    lastSpokenCueKey = "";
    lastSpokenVoText = "";
    voLivePool.forEach(el => { if (el && el.firstChild) el.textContent = ""; });
    if (state.settings.mode === "speech" && "speechSynthesis" in window) window.speechSynthesis.cancel();
  }

  function normalizeParsedCues(list) {
    if (!list || !list.length) return [];
    const sorted = [...list].sort((a, b) => (a.start - b.start) || (a.end - b.end));
    const merged = [];
    for (const c of sorted) {
      const txt = String(c.text || "").replace(/\s+/g, " ").trim();
      if (!txt) continue;
      const prev = merged[merged.length - 1];
      if (prev) {
        // 1) Déduplique les calques ASS/VTT identiques superposés ou collés (< 1.2s) sur texte normalisé
        if ((prev.text === txt || normalizeSpeechDedup(prev.text) === normalizeSpeechDedup(txt)) && c.start <= prev.end + 1.2) {
          prev.end = Math.max(prev.end, c.end);
          continue;
        }
        // 2) Fusionne 2 répliques simultanées (début à <= 0.35s) en une seule phrase fluide -> évite qu'elles se coupent mutuellement dans VoiceOver !
        if (Math.abs(c.start - prev.start) <= 0.35) {
          if (!prev.text.includes(txt)) {
            const sep = /[.!?…]$/.test(prev.text) ? " " : ". ";
            prev.text = `${prev.text}${sep}${txt}`;
          }
          prev.end = Math.max(prev.end, c.end);
          continue;
        }
      }
      merged.push({ start: c.start, end: c.end, text: txt });
    }
    return merged;
  }

  function parseSubtitles(raw) {
    const norm = raw.replace(/\uFEFF/g, "").replace(/\r\n/g, "\n").replace(/\r/g, "\n");
    if (norm.includes("[Events]") || norm.includes("Dialogue:")) {
      const ass = parseASS(norm);
      if (ass.length) return ass;
    }
    const blocks = norm.split(/\n\n+/);
    const out = [];
    for (const b of blocks) {
      const lines = b.split("\n").map(l => l.trim()).filter(Boolean);
      const tIdx = lines.findIndex(l => l.includes("-->"));
      if (tIdx === -1) continue;
      const parts = lines[tIdx].split("-->");
      const start = parseTime(parts[0]);
      const end = parseTime(parts[1]);
      if (start == null || end == null) continue;
      const text = cleanSubText(lines.slice(tIdx + 1).join(" "));
      if (text) out.push({ start, end, text });
    }
    return normalizeParsedCues(out);
  }

  function parseASS(text) {
    const out = [];
    for (const rawLine of text.split("\n")) {
      const line = rawLine.trim();
      if (!line.startsWith("Dialogue:")) continue;
      const body = line.slice("Dialogue:".length);
      const cols = [];
      let cur = "", commas = 0;
      for (let i = 0; i < body.length; i++) {
        if (body[i] === "," && commas < 9) { cols.push(cur); cur = ""; commas++; }
        else cur += body[i];
      }
      cols.push(cur);
      if (cols.length < 10) continue;
      const start = parseTime(cols[1]);
      const end = parseTime(cols[2]);
      if (start == null || end == null) continue;
      const txt = cleanSubText(cols[9].replace(/\\N|\\n|\\h/g, " "));
      if (txt) out.push({ start, end, text: txt });
    }
    return normalizeParsedCues(out);
  }

  function cleanSubText(s) {
    return s
      .replace(/<[^>]+>/g, "")
      .replace(/\{[^}]+\}/g, "")
      .replace(/&amp;/g, "&").replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&nbsp;/g, " ")
      .replace(/\s+/g, " ").trim();
  }

  function parseTime(s) {
    const tok = (s || "").trim().split(/\s+/)[0].replace(",", ".");
    const p = tok.split(":").map(Number);
    if (p.some(isNaN)) return null;
    if (p.length === 3) return p[0] * 3600 + p[1] * 60 + p[2];
    if (p.length === 2) return p[0] * 60 + p[1];
    return null;
  }

  function getActiveAppTheme() {
    return state?.settings?.appTheme === "pinceflix" ? "pinceflix" : "pirateflix";
  }

  function getActiveBrandName() {
    return getActiveAppTheme() === "pinceflix" ? "Pinceflix" : "PirateFlix";
  }

  function applyAppTheme(themeOverride = null) {
    const theme = (themeOverride || getActiveAppTheme()) === "pinceflix" ? "pinceflix" : "pirateflix";
    const isPirate = theme === "pirateflix";
    const brandName = isPirate ? "PirateFlix" : "Pinceflix";
    document.documentElement.dataset.theme = theme;
    document.title = brandName;
    const metaTheme = document.querySelector('meta[name="theme-color"]');
    if (metaTheme) metaTheme.setAttribute("content", isPirate ? "#060B11" : "#0B0B0F");

    document.querySelectorAll(".brand-logo").forEach(el => {
      el.setAttribute("aria-label", brandName);
      if (isPirate) {
        el.innerHTML = `<img class="brand-pirate-img" src="pirateflix-logo.jpg?v=${APP_VERSION}" alt="" aria-hidden="true" /><span>PIRATEFLIX</span>`;
      } else {
        el.innerHTML = `<img class="brand-claw" src="pince-claw.png" alt="" aria-hidden="true" /><span>INCEFLIX</span>`;
      }
    });
    document.querySelectorAll('.nav-btn[data-tab="settings"]').forEach(btn => {
      const sp = btn.querySelector("span");
      const isBottom = Boolean(btn.closest(".bottom-nav"));
      const label = isBottom ? brandName : `Mon ${brandName}`;
      if (sp) sp.textContent = label;
      else btn.textContent = label;
    });
    const lblIntro = document.getElementById("lbl-set-intro");
    if (lblIntro) lblIntro.textContent = `Jouer l'intro ${brandName.toUpperCase()} au démarrage`;
    const setThemeEl = document.getElementById("set-app-theme");
    if (setThemeEl) setThemeEl.value = theme;

    if (window.PINCEFLIX_DESKTOP && window.chrome?.webview) {
      try { window.chrome.webview.postMessage({ type: "themeChanged", theme }); } catch {}
    }
  }

  // ==================== INTRO CINÉMATIQUE & SON (LANCÉE JUSTE APRÈS LE CHOIX DU PROFIL, ZÉRO BOUTON) ====================
  let introTimer = null;
  let pirateIntroKeyHandler = null;

  function pickRandomPirateIntroIndex() {
    let last = 0;
    try { last = Number(localStorage.getItem("pirateflix_last_intro_idx") || 0); } catch {}
    const pool = [1, 2, 3].filter(n => n !== last);
    const chosen = pool[Math.floor(Math.random() * pool.length)] || 1;
    try { localStorage.setItem("pirateflix_last_intro_idx", String(chosen)); } catch {}
    return chosen;
  }

  function releaseIntroAudio() {
    try {
      const audioEl = document.getElementById("intro-audio-el");
      if (audioEl) {
        audioEl.pause();
        if (audioEl.readyState >= 1) audioEl.currentTime = 0;
      }
    } catch {}
    try {
      const pv = document.getElementById("pirate-intro-video");
      if (pv) {
        pv.pause();
        pv.removeAttribute("src");
        pv.load();
      }
    } catch {}
    if (pirateIntroKeyHandler) {
      window.removeEventListener("keydown", pirateIntroKeyHandler, true);
      pirateIntroKeyHandler = null;
    }
  }

  function playTudumSynth(ctx) {
    const now = ctx.currentTime;
    const hit = (start, freqStart, freqEnd, dur, gainPeak, type = "triangle") => {
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.type = type;
      osc.frequency.setValueAtTime(freqStart, start);
      osc.frequency.exponentialRampToValueAtTime(freqEnd, start + dur);
      gain.gain.setValueAtTime(0.0001, start);
      gain.gain.exponentialRampToValueAtTime(gainPeak, start + 0.025);
      gain.gain.exponentialRampToValueAtTime(0.0001, start + dur);
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start(start);
      osc.stop(start + dur + 0.05);
    };
    hit(now + 0.06, 125, 55, 0.28, 0.55, "triangle");
    hit(now + 0.06, 62, 42, 0.25, 0.45, "sine");
    hit(now + 0.36, 98, 44, 1.35, 0.75, "sine");
    hit(now + 0.36, 146.8, 138.6, 1.45, 0.22, "triangle");
    hit(now + 0.38, 220, 207.6, 1.5, 0.14, "sine");
  }

  function fadeOutMediaVolume(el, durationMs = 450) {
    if (!el || el.muted) return;
    const startVol = Number.isFinite(el.volume) ? el.volume : 1;
    if (startVol <= 0.01) return;
    const t0 = performance.now();
    const step = () => {
      const p = Math.min(1, (performance.now() - t0) / Math.max(80, durationMs));
      try { el.volume = Math.max(0, startVol * (1 - p)); } catch {}
      if (p < 1 && !el.paused) requestAnimationFrame(step);
    };
    requestAnimationFrame(step);
  }

  function isIntroSkipKey(ev) {
    const k = ev?.key || "";
    const code = ev?.code || "";
    return k === "Enter" || k === " " || k === "Spacebar" || k === "Select" || code === "Enter" || code === "NumpadEnter" || code === "Space";
  }

  function runIntro(onDone) {
    clearTimeout(introTimer);
    releaseIntroAudio();

    const prepAppCrossfade = () => {
      appShell.classList.remove("intro-revealed");
      appShell.classList.add("intro-entering");
    };
    const revealAppCrossfade = (fadeMs) => {
      requestAnimationFrame(() => {
        appShell.classList.remove("intro-entering");
        appShell.classList.add("intro-revealed");
        setTimeout(() => appShell.classList.remove("intro-revealed"), fadeMs + 120);
      });
    };

    if (getActiveAppTheme() === "pirateflix") {
      const pov = document.getElementById("pirate-intro-overlay");
      const pv = document.getElementById("pirate-intro-video");
      if (!pov || !pv) { if (onDone) onDone(); return; }
      const voiceIdx = pickRandomPirateIntroIndex();
      let settled = false;
      const finishPirate = (userSkipped = false) => {
        if (settled) return;
        settled = true;
        clearTimeout(introTimer);
        pv.ontimeupdate = null;
        pv.onended = null;
        pv.onerror = null;
        pov.onclick = null;
        if (pirateIntroKeyHandler) {
          window.removeEventListener("keydown", pirateIntroKeyHandler, true);
          pirateIntroKeyHandler = null;
        }
        const fadeMs = userSkipped ? 420 : 850;
        fadeOutMediaVolume(pv, Math.min(fadeMs, 520));
        pov.classList.add(userSkipped ? "is-fading-out-fast" : "is-fading-out");
        revealAppCrossfade(fadeMs);
        setTimeout(() => {
          releaseIntroAudio();
          pov.classList.add("hidden");
          pov.classList.remove("is-fading-out", "is-fading-out-fast");
          if (onDone) onDone();
        }, fadeMs);
      };
      prepAppCrossfade();
      pov.classList.remove("hidden", "is-fading-out", "is-fading-out-fast");
      pv.muted = (state.settings.introSound === "mute");
      pv.volume = 1.0;
      pv.src = `intro-pirate-${voiceIdx}.mp4?v=${APP_VERSION}`;
      pv.currentTime = 0;
      // Amorcer le fondu enchaîné ~0.72 s avant la toute fin de la vidéo pour une entrée 100 % fluide sans coupure sèche !
      pv.ontimeupdate = () => {
        if (!settled && Number.isFinite(pv.duration) && pv.duration > 1.5 && (pv.duration - pv.currentTime) <= 0.72) {
          finishPirate(false);
        }
      };
      pv.onended = () => finishPirate(false);
      pv.onerror = () => finishPirate(true);
      pov.onclick = () => finishPirate(true);
      pirateIntroKeyHandler = (ev) => {
        if (isIntroSkipKey(ev)) {
          ev.preventDefault();
          ev.stopPropagation();
          finishPirate(true);
        }
      };
      window.addEventListener("keydown", pirateIntroKeyHandler, true);
      introTimer = setTimeout(() => finishPirate(false), 11800);
      pv.play().catch(() => {
        // Fallback muet si autoplay bloqué sur un navigateur strict
        pv.muted = true;
        pv.play().catch(() => finishPirate(true));
      });
      return;
    }

    const cur = document.getElementById("intro-overlay");
    if (!cur) { if (onDone) onDone(); return; }
    const clone = cur.cloneNode(true);
    cur.parentNode.replaceChild(clone, cur);
    prepAppCrossfade();
    clone.classList.remove("hidden", "is-fading-out", "is-fading-out-fast");

    let classicDone = false;
    const finish = (userSkipped = false) => {
      if (classicDone) return;
      classicDone = true;
      clearTimeout(introTimer);
      if (pirateIntroKeyHandler) {
        window.removeEventListener("keydown", pirateIntroKeyHandler, true);
        pirateIntroKeyHandler = null;
      }
      const ov = document.getElementById("intro-overlay");
      const audioEl = document.getElementById("intro-audio-el");
      const fadeMs = userSkipped ? 420 : 850;
      if (audioEl) fadeOutMediaVolume(audioEl, Math.min(fadeMs, 420));
      if (ov) {
        ov.onclick = null;
        ov.classList.add(userSkipped ? "is-fading-out-fast" : "is-fading-out");
      }
      revealAppCrossfade(fadeMs);
      setTimeout(() => {
        releaseIntroAudio();
        const ovEnd = document.getElementById("intro-overlay");
        if (ovEnd) {
          ovEnd.classList.add("hidden");
          ovEnd.classList.remove("is-fading-out", "is-fading-out-fast");
        }
        if (onDone) onDone();
      }, fadeMs);
    };
    clone.onclick = () => finish(true);
    pirateIntroKeyHandler = (ev) => {
      if (isIntroSkipKey(ev)) {
        ev.preventDefault();
        ev.stopPropagation();
        finish(true);
      }
    };
    window.addEventListener("keydown", pirateIntroKeyHandler, true);

    introTimer = setTimeout(() => finish(false), 2150);
    const mode = state.settings.introSound || "custom";
    if (mode === "mute") return;

    // Comme l'utilisateur vient tout juste de cliquer sur son profil, Safari iOS/iPadOS & Chrome autorisent l'audio 100 % sans aucun bouton supplémentaire !
    if (mode === "custom" || mode === "krabs") {
      try {
        const audioEl = document.getElementById("intro-audio-el");
        if (audioEl) {
          if (!audioEl.getAttribute("src")) audioEl.setAttribute("src", `intro-audio.mp3?v=${APP_VERSION}`);
          audioEl.muted = false;
          audioEl.volume = 1.0;
          if (audioEl.readyState >= 1) audioEl.currentTime = 0;
          audioEl.play().catch(() => {});
        }
      } catch {}
      return;
    }

    try {
      const AudioCtx = window.AudioContext || window.webkitAudioContext;
      if (!AudioCtx) return;
      const ctx = new AudioCtx();
      if (ctx.state === "running") {
        playTudumSynth(ctx);
      } else {
        ctx.resume().then(() => {
          if (ctx.state === "running") playTudumSynth(ctx);
        }).catch(() => {});
      }
    } catch {}
  }

  // ==================== PONT NATIF WINDOWS PC (WebView2 <-> LibVLC) ====================
  if (window.PINCEFLIX_DESKTOP && window.chrome?.webview && !window.__pinceflixWinBridgeWired) {
    window.__pinceflixWinBridgeWired = true;
    let isAdvancingWinNative = false;
    async function launchNextEpisodeForWindowsNative() {
      if (isAdvancingWinNative) return;
      const nextEp = getNextEpisodeObj();
      const prof = activeProfile();
      if (!nextEp || !prof || !state.currentDetail || nextEp.id === state.currentEpisodeId) {
        isWindowsNativePlayerOpen = false;
        resetWebActivity();
        window.chrome.webview.postMessage({ type: "closeNativePlayer" });
        return;
      }
      isAdvancingWinNative = true;
      try {
        const base = baseUrl(prof.manifestUrl);
        const stType = state.currentDetail.type || "series";
        const ck = `${stType}:${nextEp.id}`;
        const cached = webStreamsCache.get(ck);
        const [stRes, subRes] = await Promise.allSettled([
          (cached && (Date.now() - cached.ts) < 300000 && cached.streams.length)
            ? Promise.resolve({ streams: cached.streams })
            : fetchJson(`${base}/stream/${stType}/${encodeURIComponent(nextEp.id)}.json`),
          fetchJson(`${base}/subtitles/${stType}/${encodeURIComponent(nextEp.id)}.json`)
        ]);
        const raw = (stRes.status === "fulfilled" ? (stRes.value.streams || []) : []).filter(s => isSafeDirectStream(s, false));
        if (raw.length) webStreamsCache.set(ck, { ts: Date.now(), streams: raw });
        const origLangIso = inferWebOriginalLanguage(
          state.currentDetail?.originalLanguage || state.currentPreview?.originalLanguage,
          state.currentDetail?.country || state.currentPreview?.country,
          state.currentDetail?.language || state.currentPreview?.language,
          state.currentPreview?.id
        );
        const isFrOrigWin = isFrenchOriginalWeb(origLangIso);
        const savedNextLang = getSavedTitleLangPref(state.currentPreview);
        const savedNextAd = getSavedTitleAdPref(state.currentPreview);
        const nextMode = savedNextAd ? "ad" : (isFrOrigWin ? "vf" : (savedNextLang || state.activeLangMode || state.settings.langMode || "vf"));
        const seasonPeers = (state.currentEpisodes || []).filter(e => (e.season ?? 1) === (nextEp.season ?? 1));
        const matchedNextWin = prepareWebStreamsForEpisode(raw, nextEp.season ?? 1, nextEp.episode ?? 1, nextEp.title || nextEp.name || "", seasonPeers, nextMode, {
          title: state.currentDetail?.name || state.currentPreview?.name || "",
          type: stType,
          year: extractWebYearInt(state.currentDetail?.releaseInfo || state.currentPreview?.releaseInfo || "")
        });
        const sortedStreams = await filterHealthyStreamsRealtimeWeb(matchedNextWin, false, 6);
        const nonDupStreams = sortedStreams.filter(st => {
          const prevEp = webPlayedEpisodeUrls.get(st.url);
          return !prevEp || prevEp === nextEp.id;
        });
        const streams = nonDupStreams.length ? nonDupStreams : sortedStreams;
        if (!streams.length) {
          isWindowsNativePlayerOpen = false;
          resetWebActivity();
          window.chrome.webview.postMessage({ type: "closeNativePlayer" });
          showToast(`Aucun flux disponible pour ${formatEpLabel(nextEp)}`);
          return;
        }
        const subs = (subRes.status === "fulfilled" ? (subRes.value.subtitles || []) : [])
          .sort((a, b) => (isFrenchLang(b.lang) ? 1 : 0) - (isFrenchLang(a.lang) ? 1 : 0));
        const langSel = selectWebStreamForLanguage(streams, subs, nextMode === "ad" ? "vf" : nextMode, origLangIso);
        const bestNextIdx = langSel.unavailableMessage ? 0 : langSel.streamIndex;
        state.currentEpisodeId = nextEp.id;
        state.currentEpisodeTitle = formatEpLabel(nextEp);
        state.currentSubtitles = subs;
        if (streams[bestNextIdx]?.url) webPlayedEpisodeUrls.set(streams[bestNextIdx].url, nextEp.id);
        await openPlayerWithList(streams, bestNextIdx, `${state.currentDetail.name} — ${state.currentEpisodeTitle}`, 0, { isLiveTv: false });
      } finally {
        isAdvancingWinNative = false;
      }
    }

    window.chrome.webview.addEventListener("message", (event) => {
      const msg = event?.data;
      if (!msg || typeof msg !== "object") return;
      const evType = msg.type;
      const data = msg.data || {};
      if (evType === "progress") {
        resetWebActivity();
        const pos = Number(data.position || 0);
        const dur = Number(data.duration || 0);
        if (dur > 30 && pos / dur >= 0.90) {
          saveWatchProgress(dur, dur, Boolean(data.finalSave));
          if (!webHasQueuedNextEpisode) {
            webHasQueuedNextEpisode = true;
            queueNextEpisodeWebIfAvailable();
          }
        } else if (pos >= 5) {
          saveWatchProgress(pos, dur, Boolean(data.finalSave));
        }
      } else if (evType === "ended") {
        if (!webHasQueuedNextEpisode) {
          webHasQueuedNextEpisode = true;
          queueNextEpisodeWebIfAvailable();
        }
        refreshOpenDetailResumeButton();
        refreshAllPosterBadges();
      } else if (evType === "nextEpisode") {
        launchNextEpisodeForWindowsNative().catch(() => {
          isWindowsNativePlayerOpen = false;
          resetWebActivity();
          window.chrome.webview.postMessage({ type: "closeNativePlayer" });
        });
      } else if (evType === "langChanged") {
        const lm = data.langMode === "vostfr" ? "vostfr" : "vf";
        state.activeLangMode = lm;
        saveTitleLangPref(state.currentPreview, lm);
      } else if (evType === "streamHealth") {
        if (data.url) {
          if (data.ok) reportWebStreamSuccess(data.url, 120);
          else reportWebStreamFailure(data.url, data.reason || "vlc_error");
        }
      } else if (evType === "voiceToggle") {
        state.voiceStActive = Boolean(data.enabled);
        saveProfileVoicePref(state.voiceStActive);
      } else if (evType === "closed") {
        isWindowsNativePlayerOpen = false;
        resetWebActivity();
        refreshOpenDetailResumeButton();
        refreshAllPosterBadges();
      }
    });
  }

  // ==================== VÉRIFICATION & MISE À JOUR DIRECTE DÈS L'ACCUEIL ====================
  async function applyAppUpdateNow(version) {
    const targetVer = version || pendingUpdateVersion || APP_VERSION;
    if (window.PINCEFLIX_DESKTOP && window.chrome?.webview) {
      const exeUrl = pendingWindowsExeUrl || "https://github.com/b8df8ty7fw-art/Pinceflix/releases/latest/download/Pinceflix-Windows-Setup.exe";
      window.chrome.webview.postMessage({
        type: "installWindowsUpdate",
        url: exeUrl,
        version: targetVer
      });
      return;
    }
    try {
      if ("caches" in window) {
        const keys = await caches.keys();
        await Promise.all(keys.map(k => caches.delete(k)));
      }
      if ("serviceWorker" in navigator) {
        const regs = await navigator.serviceWorker.getRegistrations();
        await Promise.all(regs.map(r => r.unregister()));
      }
    } catch {}
    const u = new URL(window.location.href);
    u.searchParams.set("v", targetVer);
    u.searchParams.set("t", String(Date.now()));
    window.location.replace(u.toString());
  }

  function renderHomeUpdateBanner(version, notes) {
    const banner = document.getElementById("home-update-banner");
    const titleEl = document.getElementById("home-update-title");
    const notesEl = document.getElementById("home-update-notes");
    if (!banner) return;
    if (!version || updateDismissedForSession) {
      banner.classList.add("hidden");
      return;
    }
    if (titleEl) titleEl.textContent = `Mise à jour ${getActiveBrandName()} v${version} disponible`;
    if (notesEl) notesEl.textContent = notes || "Nouvelles améliorations et correctifs prêts à installer.";
    banner.classList.remove("hidden");
  }

  async function checkForAppUpdate(applyImmediately = false) {
    const statusEl = document.getElementById("update-status");
    const checkBtn = document.getElementById("btn-check-update");
    const installedVer = (window.PINCEFLIX_DESKTOP && window.PINCEFLIX_DESKTOP.version) ? window.PINCEFLIX_DESKTOP.version : APP_VERSION;
    if (statusEl) statusEl.textContent = `Version actuelle : v${installedVer} — Vérification en cours...`;
    if (checkBtn) checkBtn.textContent = "Vérification en cours...";
    try {
      const versionUrl = window.PINCEFLIX_DESKTOP
        ? `https://b8df8ty7fw-art.github.io/Pinceflix/version.json?ts=${Date.now()}`
        : `./version.json?ts=${Date.now()}`;
      const resp = await fetch(versionUrl, { cache: "no-store" });
      if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
      const remote = await resp.json();
      if (remote.windowsExeUrl && isTrustedUpdateUrlWeb(remote.windowsExeUrl)) pendingWindowsExeUrl = remote.windowsExeUrl;
      if (remote.version && isRemoteVersionNewer(remote.version, installedVer)) {
        pendingUpdateVersion = remote.version;
        if (statusEl) statusEl.textContent = `Nouvelle version v${remote.version} disponible ! ${remote.notes || ""}`;
        renderHomeUpdateBanner(remote.version, remote.notes || "");
        if (applyImmediately) {
          await applyAppUpdateNow(remote.version);
          return;
        }
      } else {
        pendingUpdateVersion = null;
        renderHomeUpdateBanner(null, "");
        if (statusEl) statusEl.textContent = `Vous utilisez déjà la dernière version (v${installedVer}).`;
      }
    } catch {
      if (statusEl) statusEl.textContent = `Version actuelle : v${installedVer} (vérification hors-ligne impossible).`;
    } finally {
      if (checkBtn) checkBtn.textContent = "Vérifier / Mettre à jour maintenant";
    }
  }

  document.getElementById("btn-home-apply-update")?.addEventListener("click", async () => {
    const btn = document.getElementById("btn-home-apply-update");
    if (btn) btn.textContent = "Mise à jour en cours...";
    if (pendingUpdateVersion) {
      await applyAppUpdateNow(pendingUpdateVersion);
    } else {
      await checkForAppUpdate(true);
    }
  });
  document.getElementById("btn-home-dismiss-update")?.addEventListener("click", () => {
    updateDismissedForSession = true;
    renderHomeUpdateBanner(null, "");
    const hp = document.querySelector("#home-hero-carousel .hero-slide .hero-play-btn") || document.querySelector("#home-rows .poster-card");
    if (hp) hp.focus({ preventScroll: true });
  });
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "visible") {
      checkForAppUpdate(false);
    }
  });

  // ==================== RÉGLAGES ====================
  const setAppTheme = document.getElementById("set-app-theme");
  const setIntro = document.getElementById("set-intro");
  const setIntroSound = document.getElementById("set-intro-sound");
  const setAutoPlay = document.getElementById("set-autoplay");
  const setAutoNextEp = document.getElementById("set-auto-next-ep");
  const setAutoShortEp = document.getElementById("set-auto-short-ep");
  const setLangMode = document.getElementById("set-lang-mode");
  const setPlayer = document.getElementById("set-player");
  const setRemux = document.getElementById("set-remux");
  const setAutoRead = document.getElementById("set-autoread");
  const setCinechatAutoVoice = document.getElementById("set-cinechat-autovoice");
  const setMode = document.getElementById("set-mode");
  const setTtsVoice = document.getElementById("set-tts-voice");
  const avTtsVoice = document.getElementById("av-tts-voice");
  const setTtsVolume = document.getElementById("set-tts-volume");
  const avTtsVolume = document.getElementById("av-tts-volume");
  const setRate = document.getElementById("set-rate");
  const avTtsRate = document.getElementById("av-tts-rate");
  const setSubSize = document.getElementById("set-sub-size");
  const setSubTextOpacity = document.getElementById("set-sub-text-opacity");
  const setSubBgOpacity = document.getElementById("set-sub-bg-opacity");
  const setAdaptScreen = document.getElementById("set-adapt-screen");
  const setHideIncompat = document.getElementById("set-hide-incompat");
  const setMaxQuality = document.getElementById("set-max-quality");
  const setHoldSpeed = document.getElementById("set-hold-speed");
  const setSeekPreview = document.getElementById("set-seek-preview");
  const screenCapsHint = document.getElementById("screen-caps-hint");
  const setScreensaverDelay = document.getElementById("set-screensaver-delay");
  const setPosterSize = document.getElementById("set-poster-size");
  const remuxStatus = document.getElementById("remux-status");

  function applyPosterCardSize() {
    const raw = String(state.settings.posterCardSize || "standard");
    const sz = (raw === "compact" || raw === "large") ? raw : "standard";
    document.documentElement.dataset.posterSize = sz;
    if (setPosterSize) setPosterSize.value = sz;
  }

  function syncAllSettingsControlsFromState() {
    applyAppTheme();
    if (setIntro) setIntro.checked = Boolean(state.settings.playIntro);
    if (setIntroSound) setIntroSound.value = state.settings.introSound === "krabs" ? "custom" : (state.settings.introSound || "custom");
    if (setScreensaverDelay) setScreensaverDelay.value = String(state.settings.screensaverDelaySeconds ?? 300);
    applyPosterCardSize();
    if (setAutoPlay) setAutoPlay.checked = Boolean(state.settings.autoPlayFirst);
    if (setAutoNextEp) setAutoNextEp.checked = Boolean(state.settings.autoPlayNextEpisode);
    if (setAutoShortEp) setAutoShortEp.checked = state.settings.autoPlayShortEpisodes !== false;
    if (setLangMode) setLangMode.value = state.settings.langMode || "vf";
    if (setAdaptScreen) setAdaptScreen.checked = state.settings.adaptToScreen !== false;
    if (setHideIncompat) setHideIncompat.checked = state.settings.hideIncompatibleQuality !== false;
    if (setMaxQuality) setMaxQuality.value = String(state.settings.maxQualityPref || "auto");
    if (setHoldSpeed) setHoldSpeed.value = String(state.settings.holdSpeedRate ?? 2);
    if (setSeekPreview) setSeekPreview.checked = state.settings.seekPreviewEnabled !== false;
    if (screenCapsHint) screenCapsHint.textContent = `Écran détecté : ${detectWebScreenCapabilities().label}`;
    if (setPlayer) setPlayer.value = state.settings.defaultPlayer || "auto";
    if (setRemux) setRemux.value = state.settings.remuxUrl || "";
    if (setAutoRead) setAutoRead.checked = Boolean(state.settings.autoRead);
    if (setCinechatAutoVoice) setCinechatAutoVoice.checked = state.settings.cinechatAutoVoice !== false;
    syncCinechatAutoVoiceUi();
    if (setMode) setMode.value = state.settings.mode || "neural";
    if (setTtsVoice) setTtsVoice.value = state.settings.ttsVoice || "fr-FR-HenriNeural";
    if (avTtsVoice) avTtsVoice.value = state.settings.ttsVoice || "fr-FR-HenriNeural";
    applyTtsVolumePct(Math.round(getEffectiveTtsVolume() * 100), false);
    applyTtsRate(getEffectiveTtsRate(), false, false, false);
    if (setSubSize) setSubSize.value = state.settings.subSize || "normal";
    if (setSubTextOpacity) setSubTextOpacity.value = String(state.settings.subTextOpacity ?? 1);
    if (setSubBgOpacity) setSubBgOpacity.value = String(state.settings.subBgOpacity ?? 0);
    applySubtitleBannerSize();
  }

  syncAllSettingsControlsFromState();

  if (setAppTheme) setAppTheme.addEventListener("change", () => {
    state.settings.appTheme = setAppTheme.value === "pinceflix" ? "pinceflix" : "pirateflix";
    saveState();
    applyAppTheme(state.settings.appTheme);
  });
  document.getElementById("btn-replay-intro")?.addEventListener("click", () => runIntro());
  setIntro.addEventListener("change", () => { state.settings.playIntro = setIntro.checked; saveState(); });
  setIntroSound.addEventListener("change", () => { state.settings.introSound = setIntroSound.value; saveState(); });
  if (setScreensaverDelay) setScreensaverDelay.addEventListener("change", () => {
    const val = Number(setScreensaverDelay.value);
    state.settings.screensaverDelaySeconds = Number.isFinite(val) ? val : 300;
    if (state.settings.screensaverDelaySeconds <= 0) closeWebScreensaver();
    saveState();
    resetWebActivity();
  });
  if (setPosterSize) setPosterSize.addEventListener("change", () => { state.settings.posterCardSize = setPosterSize.value; saveState(); applyPosterCardSize(); });
  document.getElementById("btn-launch-screensaver")?.addEventListener("click", () => openWebScreensaver(true));
  setAutoPlay.addEventListener("change", () => { state.settings.autoPlayFirst = setAutoPlay.checked; saveState(); });
  if (setAutoNextEp) setAutoNextEp.addEventListener("change", () => { state.settings.autoPlayNextEpisode = setAutoNextEp.checked; saveState(); });
  if (setAutoShortEp) setAutoShortEp.addEventListener("change", () => { state.settings.autoPlayShortEpisodes = setAutoShortEp.checked; saveState(); });

  // Navigation par catégories dans Mon Pinceflix (2 colonnes + raccourcis clavier/télécommande sans remonter en haut)
  function openSettingsCategory(cat) {
    document.querySelectorAll(".settings-cat-btn").forEach(b => b.classList.toggle("active", b.dataset.scat === cat));
    document.querySelectorAll(".settings-cat-panel").forEach(p => p.classList.toggle("hidden", p.dataset.spanel !== cat));
  }
  const settingsCatBtns = Array.from(document.querySelectorAll(".settings-cat-btn"));
  settingsCatBtns.forEach((btn, idx) => {
    btn.addEventListener("click", () => openSettingsCategory(btn.dataset.scat || "playback"));
    btn.addEventListener("focus", () => {
      if (window.matchMedia && window.matchMedia("(min-width: 760px)").matches) {
        openSettingsCategory(btn.dataset.scat || "playback");
      }
    });
    btn.addEventListener("keydown", (e) => {
      if (e.key === "ArrowDown" || e.key === "ArrowRight") {
        if (e.key === "ArrowRight" && window.matchMedia("(min-width: 760px)").matches) {
          const panel = document.querySelector(`.settings-cat-panel[data-spanel="${btn.dataset.scat}"]`);
          const firstCtrl = panel?.querySelector("button, input, select, a");
          if (firstCtrl) { e.preventDefault(); firstCtrl.focus(); }
        } else if (e.key === "ArrowDown") {
          e.preventDefault();
          const next = settingsCatBtns[(idx + 1) % settingsCatBtns.length];
          next?.focus();
        }
      } else if (e.key === "ArrowUp") {
        e.preventDefault();
        const prev = settingsCatBtns[(idx - 1 + settingsCatBtns.length) % settingsCatBtns.length];
        prev?.focus();
      }
    });
  });
  document.querySelectorAll(".settings-cat-panel").forEach(panel => {
    panel.addEventListener("keydown", (e) => {
      if (e.key === "ArrowLeft" && window.matchMedia("(min-width: 760px)").matches) {
        const tag = (document.activeElement?.tagName || "").toLowerCase();
        const type = (document.activeElement?.type || "").toLowerCase();
        if (tag === "input" && (type === "text" || type === "email" || type === "password" || type === "url" || type === "range")) return;
        const activeBtn = document.querySelector(`.settings-cat-btn[data-scat="${panel.dataset.spanel}"]`);
        if (activeBtn) { e.preventDefault(); activeBtn.focus(); }
      }
    });
  });
  function refreshSettingsStatusPills() {
    const nPill = document.getElementById("pill-st-nuvio");
    const tPill = document.getElementById("pill-st-trakt");
    const sPill = document.getElementById("pill-st-simkl");
    const ns = loadNuvioSession(), ts = loadTraktSession(), ss = loadSimklSession();
    if (nPill) { nPill.textContent = ns ? `Nuvio : ${ns.email}` : "Nuvio : non lié"; nPill.classList.toggle("is-on", !!ns); }
    if (tPill) { tPill.textContent = ts ? `Trakt : @${ts.username}` : "Trakt : non lié"; tPill.classList.toggle("is-on", !!ts); }
    if (sPill) { sPill.textContent = ss ? `Simkl : @${ss.username}` : "Simkl : non lié"; sPill.classList.toggle("is-on", !!ss); }
  }
  if (setLangMode) setLangMode.addEventListener("change", () => { state.settings.langMode = setLangMode.value; saveState(); });
  setPlayer.addEventListener("change", () => { state.settings.defaultPlayer = setPlayer.value; saveState(); });
  if (setRemux) setRemux.addEventListener("change", () => { state.settings.remuxUrl = setRemux.value.trim(); saveState(); });
  setAutoRead.addEventListener("change", () => { state.settings.autoRead = setAutoRead.checked; saveState(); });
  if (setCinechatAutoVoice) setCinechatAutoVoice.addEventListener("change", () => {
    state.settings.cinechatAutoVoice = setCinechatAutoVoice.checked;
    saveState();
    syncCinechatAutoVoiceUi();
    if (!state.settings.cinechatAutoVoice) stopCinephileSpeech();
  });
  setMode.addEventListener("change", () => { state.settings.mode = setMode.value; saveState(); updateVoiceOverSeekButtons(); });
  if (setTtsVoice) setTtsVoice.addEventListener("change", () => { applyTtsVoiceSelection(setTtsVoice.value, false); unlockTtsAudioContext(); speakLine("Voici la nouvelle voix sélectionnée.", true); });
  if (avTtsVoice) avTtsVoice.addEventListener("change", () => { applyTtsVoiceSelection(avTtsVoice.value, true); });
  if (setTtsVolume) setTtsVolume.addEventListener("input", () => applyTtsVolumePct(setTtsVolume.value, true));
  if (avTtsVolume) avTtsVolume.addEventListener("input", () => applyTtsVolumePct(avTtsVolume.value, true));
  document.querySelectorAll(".tts-vol-preset").forEach(btn => {
    btn.addEventListener("click", (e) => {
      e.stopPropagation();
      applyTtsVolumePct(btn.dataset.vol, true);
      if (!playerOverlay.classList.contains("hidden")) showToast(`Volume voix : ${btn.dataset.vol} %`);
    });
  });
  if (setRate) {
    setRate.addEventListener("input", () => applyTtsRate(setRate.value, false, false, false));
    setRate.addEventListener("change", () => {
      applyTtsRate(setRate.value, true, true, false);
      unlockTtsAudioContext();
      speakLine("Voici la vitesse de lecture sélectionnée.", true);
    });
  }
  if (avTtsRate) {
    avTtsRate.addEventListener("input", () => applyTtsRate(avTtsRate.value, false, false, false));
    avTtsRate.addEventListener("change", () => applyTtsRate(avTtsRate.value, true, true, true));
  }
  document.querySelectorAll(".tts-rate-preset").forEach(btn => {
    btn.addEventListener("click", (e) => {
      e.stopPropagation();
      const inPlayer = !playerOverlay.classList.contains("hidden");
      applyTtsRate(btn.dataset.rate, true, true, inPlayer);
      if (!inPlayer) {
        unlockTtsAudioContext();
        speakLine("Voici la vitesse de lecture sélectionnée.", true);
      }
    });
  });
  if (setSubSize) setSubSize.addEventListener("change", () => { state.settings.subSize = setSubSize.value; saveState(); applySubtitleBannerSize(); });
  if (setSubTextOpacity) setSubTextOpacity.addEventListener("change", () => { state.settings.subTextOpacity = Number(setSubTextOpacity.value); saveState(); applySubtitleBannerSize(); });
  if (setSubBgOpacity) setSubBgOpacity.addEventListener("change", () => { state.settings.subBgOpacity = Number(setSubBgOpacity.value); saveState(); applySubtitleBannerSize(); });
  if (setAdaptScreen) setAdaptScreen.addEventListener("change", () => { state.settings.adaptToScreen = setAdaptScreen.checked; saveState(); });
  if (setHideIncompat) setHideIncompat.addEventListener("change", () => { state.settings.hideIncompatibleQuality = setHideIncompat.checked; saveState(); });
  if (setMaxQuality) setMaxQuality.addEventListener("change", () => { state.settings.maxQualityPref = setMaxQuality.value; saveState(); });
  if (setHoldSpeed) setHoldSpeed.addEventListener("change", () => { state.settings.holdSpeedRate = Number(setHoldSpeed.value); saveState(); });
  if (setSeekPreview) setSeekPreview.addEventListener("change", () => { state.settings.seekPreviewEnabled = setSeekPreview.checked; saveState(); });

  document.getElementById("btn-test-remux")?.addEventListener("click", async () => {
    const base = (setRemux?.value || "").trim().replace(/\/+$/, "");
    if (!base) { remuxStatus.textContent = "Entrez l'URL https://...trycloudflare.com ou ouvrez http://192.168.1.168:8787/"; return; }
    if (window.location.protocol === "https:" && base.startsWith("http://")) {
      remuxStatus.textContent = "⚠️ Safari bloque http:// depuis une page https://. Utilisez l'URL https://...trycloudflare.com !";
      return;
    }
    state.settings.remuxUrl = base;
    saveState();
    remuxStatus.textContent = "Test en cours...";
    try {
      const res = await fetchJson(`${base}/health`);
      remuxStatus.textContent = res.ok ? `✅ Passerelle Apple HLS connectée (v${res.version || "2.1"})` : "⚠️ Réponse inattendue";
    } catch {
      remuxStatus.textContent = "❌ Impossible de joindre la passerelle (vérifiez qu'elle tourne sur le PC)";
    }
  });

  document.getElementById("btn-test-voice").addEventListener("click", () => {
    unlockSafariSpeech();
    speakLine("Bonjour, la lecture vocale des sous-titres en français est prête.", true);
  });
  document.getElementById("btn-refresh-catalogs").addEventListener("click", () => { switchTab("home"); loadHome(); });
  document.getElementById("set-profile-tv-mode")?.addEventListener("change", (e) => {
    const p = activeProfile();
    if (!p) return;
    setProfileTvMode(p, e.target.checked);
    applyProfileUiMode();
    updateActiveAvatarBtn();
    renderProfileScreen();
    renderMyList();
    loadHome();
  });
  document.getElementById("set-profile-kids-mode")?.addEventListener("change", (e) => {
    const p = activeProfile();
    if (!p) return;
    setProfileKidsMode(p, e.target.checked);
    applyProfileUiMode();
    updateActiveAvatarBtn();
    renderProfileScreen();
    loadHome();
  });
  document.getElementById("btn-clear-history")?.addEventListener("click", () => {
    state.history = [];
    saveState();
    loadHome();
  });
  document.getElementById("btn-check-update").addEventListener("click", () => checkForAppUpdate(true));
  document.getElementById("btn-replay-intro").addEventListener("click", () => runIntro());

  function escapeHtml(str) {
    return String(str || "").replace(/[&<>"']/g, m => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[m]));
  }

  // Auto-configuration FORCÉE sur le serveur Cloud permanent 24h/24 (jamais le PC, zéro configuration manuelle)
  async function initGatewayAutoConfig() {
    let cloudUrl = CLOUD_REMUX_URL;
    try {
      const gw = await fetchJson(`./gateway.json?ts=${Date.now()}`);
      const candidate = (gw.remuxUrl || "").trim().replace(/\/+$/, "");
      if (candidate && candidate.startsWith("https://") && !isLocalOrTempGateway(candidate)) {
        cloudUrl = candidate;
      }
    } catch {}

    // Écrase systématiquement toute ancienne URL locale/PC/tunnel temporaire par le serveur Cloud permanent
    if (state.settings.remuxUrl !== cloudUrl) {
      state.settings.remuxUrl = cloudUrl;
      saveState();
    }
    if (setRemux) setRemux.value = cloudUrl;

    // Keep-alive toutes les 4 min tant que la Web App est ouverte
    if (!window.__pinceflixKeepAliveStarted) {
      window.__pinceflixKeepAliveStarted = true;
      setInterval(() => {
        if (document.visibilityState === "visible") {
          fetch(`${cloudUrl}/health`, { cache: "no-store" }).catch(() => {});
        }
      }, 240000);
    }

    // Réveille et vérifie immédiatement la passerelle Cloud en arrière-plan
    if (remuxStatus) remuxStatus.textContent = "⏳ Connexion au serveur Cloud 24h/24...";
    try {
      const r = await fetch(`${cloudUrl}/health`, { cache: "no-store" });
      if (r.ok) {
        const d = await r.json();
        if (d && d.hls) {
          if (remuxStatus) remuxStatus.textContent = `✅ Serveur Cloud 24h/24 actif automatiquement (v${d.version || "3.5.0"} • PC éteint OK)`;
          return;
        }
      }
    } catch {}
    if (remuxStatus) remuxStatus.textContent = "✅ Serveur Cloud 24h/24 configuré automatiquement (réveil à la demande)";
  }

  // ==================== SYNCHRONISATION COMPTE NUVIO (MULTI-APPAREILS) ====================
  function loadNuvioSession() {
    try { return JSON.parse(localStorage.getItem(NUVIO_SESSION_KEY) || "null"); } catch { return null; }
  }
  function saveNuvioSession(sess) {
    if (sess) localStorage.setItem(NUVIO_SESSION_KEY, JSON.stringify(sess));
    else localStorage.removeItem(NUVIO_SESSION_KEY);
  }
  let webNuvioAuthMode = "qr"; // "qr" (prioritaire) | "email"

  function setWebNuvioAuthMode(mode) {
    webNuvioAuthMode = mode === "email" ? "email" : "qr";
    const tabQr = document.getElementById("tab-nuvio-mode-qr");
    const tabEmail = document.getElementById("tab-nuvio-mode-email");
    const qrSec = document.getElementById("nuvio-qr-section");
    const fields = document.getElementById("nuvio-login-fields");
    const loggedIn = Boolean(loadNuvioSession()?.email);
    if (tabQr) { tabQr.classList.toggle("active", webNuvioAuthMode === "qr"); tabQr.setAttribute("aria-selected", String(webNuvioAuthMode === "qr")); }
    if (tabEmail) { tabEmail.classList.toggle("active", webNuvioAuthMode === "email"); tabEmail.setAttribute("aria-selected", String(webNuvioAuthMode === "email")); }
    if (!loggedIn) {
      if (qrSec) qrSec.classList.toggle("hidden", webNuvioAuthMode !== "qr");
      if (fields) fields.classList.toggle("hidden", webNuvioAuthMode !== "email");
      if (webNuvioAuthMode === "email") stopNuvioQrPolling();
    }
  }

  function updateNuvioUi(msg) {
    const sess = loadNuvioSession();
    const stEl = document.getElementById("nuvio-sync-status");
    const modeTabs = document.getElementById("nuvio-auth-mode-tabs");
    const qrSec = document.getElementById("nuvio-qr-section");
    const fields = document.getElementById("nuvio-login-fields");
    const qrBox = document.getElementById("nuvio-qr-box");
    const btnQr = document.getElementById("btn-nuvio-qr");
    const btnIn = document.getElementById("btn-nuvio-login");
    const btnSync = document.getElementById("btn-nuvio-sync");
    const btnOut = document.getElementById("btn-nuvio-logout");
    const btnProf = document.getElementById("btn-profile-nuvio");
    const btnProfEmail = document.getElementById("btn-profile-nuvio-email");
    if (sess && sess.email) {
      if (modeTabs) modeTabs.classList.add("hidden");
      if (qrSec) qrSec.classList.add("hidden");
      if (fields) fields.classList.add("hidden");
      if (qrBox) qrBox.classList.add("hidden");
      if (btnQr) btnQr.classList.add("hidden");
      if (btnIn) btnIn.classList.add("hidden");
      if (btnSync) btnSync.classList.remove("hidden");
      if (btnOut) btnOut.classList.remove("hidden");
      if (btnProf) btnProf.textContent = `Synchro Nuvio : ${sess.email}`;
      if (btnProfEmail) btnProfEmail.classList.add("hidden");
      if (stEl) stEl.textContent = msg || `✅ Connecté à Nuvio (${sess.email}) — profils, réglages, Mode TV et historique synchronisés.`;
    } else {
      if (modeTabs) modeTabs.classList.remove("hidden");
      if (btnQr) btnQr.classList.remove("hidden");
      if (btnIn) btnIn.classList.remove("hidden");
      if (btnSync) btnSync.classList.add("hidden");
      if (btnOut) btnOut.classList.add("hidden");
      if (btnProf) btnProf.textContent = "📱 Connexion Nuvio (QR Code)";
      if (btnProfEmail) btnProfEmail.classList.remove("hidden");
      setWebNuvioAuthMode(webNuvioAuthMode);
      if (stEl && msg) stEl.textContent = msg;
    }
  }
  async function getNuvioToken() {
    let sess = loadNuvioSession();
    if (!sess) return null;
    if (sess.expiresAt && Date.now() < sess.expiresAt - 30000) return sess.accessToken;
    try {
      const r = await fetch(`${NUVIO_URL}/auth/v1/token?grant_type=refresh_token`, {
        method: "POST",
        headers: { "apikey": NUVIO_APIKEY, "Content-Type": "application/json" },
        body: JSON.stringify({ refresh_token: sess.refreshToken })
      });
      if (!r.ok) { saveNuvioSession(null); updateNuvioUi("Session Nuvio expirée, reconnectez-vous."); return null; }
      const d = await r.json();
      sess = {
        email: d.user?.email || sess.email,
        accessToken: d.access_token,
        refreshToken: d.refresh_token,
        expiresAt: Date.now() + Math.max(60, (d.expires_in || 3600) - 60) * 1000
      };
      saveNuvioSession(sess);
      return sess.accessToken;
    } catch { return sess.accessToken; }
  }
  async function nuvioRpc(name, params = {}, keepalive = false) {
    const tok = await getNuvioToken();
    if (!tok) throw new Error("Non connecté à Nuvio");
    const fetchOpts = {
      method: "POST",
      headers: { "apikey": NUVIO_APIKEY, "Authorization": `Bearer ${tok}`, "Content-Type": "application/json" },
      body: JSON.stringify(params)
    };
    if (keepalive) fetchOpts.keepalive = true;
    const r = await fetch(`${NUVIO_URL}/rest/v1/rpc/${name}`, fetchOpts);
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    const txt = await r.text();
    return txt ? JSON.parse(txt) : null;
  }
  async function nuvioPushProgressBatch(entries, keepalive = false) {
    const sess = loadNuvioSession();
    if (!sess || !Array.isArray(entries) || !entries.length) return;
    const profIdx = activeProfile()?.nuvioProfileIndex || 1;
    const formatted = entries.filter(e => e && e.item).map(entry => {
      let season = null, episode = null;
      if (entry.episodeId && String(entry.episodeId).includes(":")) {
        const p = String(entry.episodeId).split(":");
        const s = Number(p[p.length - 2]), e = Number(p[p.length - 1]);
        if (Number.isFinite(s) && Number.isFinite(e)) { season = s; episode = e; }
      }
      const progressKey = (season != null && episode != null) ? `${entry.item.id}_s${season}e${episode}` : entry.item.id;
      return {
        content_id: entry.item.id,
        content_type: entry.item.type,
        video_id: entry.episodeId || entry.item.id,
        season,
        episode,
        position: Math.round((entry.position || 0) * 1000),
        duration: Math.round((entry.duration || 0) * 1000),
        last_watched: entry.updatedAt || Date.now(),
        progress_key: progressKey
      };
    });
    for (let i = 0; i < formatted.length; i += 50) {
      await nuvioRpc("sync_push_watch_progress", {
        p_profile_id: profIdx,
        p_entries: formatted.slice(i, i + 50)
      }, keepalive);
    }
  }
  async function nuvioPushProgress(entry, keepalive = false) {
    if (!entry || !entry.item) return;
    await nuvioPushProgressBatch([entry], keepalive);
  }
  function looksLikeRawId(title, id) {
    const t = String(title || "").trim();
    if (!t) return true;
    if (id && t.toLowerCase() === String(id).trim().toLowerCase()) return true;
    const low = t.toLowerCase();
    if (/^(tmdb:|imdb:|kitsu:|mal:|trakt:)/.test(low)) return true;
    if (/^tt\d{5,}$/.test(low)) return true;
    if (/^\d+$/.test(t)) return true;
    return false;
  }
  function needsMetaRepair(item) {
    if (!item) return true;
    if (!String(item.poster || "").trim()) return true;
    if (isPoisonedAddonTitle(item.name)) return true;
    return looksLikeRawId(item.name, item.id);
  }
  async function resolveHistoryMeta(type, id, base) {
    const normType = type === "movie" ? "movie" : "series";
    const cleanId = String(id || "").trim();
    if (!cleanId) return null;
    const key = (activeProfile()?.tmdbKey || "").trim();

    // 1) TMDB API directe FR si clé disponible
    if (key) {
      try {
        let tid = null;
        if (cleanId.startsWith("tmdb:")) tid = cleanId.slice(5);
        else if (/^\d+$/.test(cleanId)) tid = cleanId;
        else if (cleanId.startsWith("tt")) {
          const f = await fetchJson(`https://api.themoviedb.org/3/find/${encodeURIComponent(cleanId)}?api_key=${encodeURIComponent(key)}&external_source=imdb_id&language=fr-FR`);
          tid = (normType === "movie" ? f.movie_results?.[0]?.id : f.tv_results?.[0]?.id) || null;
        }
        if (tid) {
          const ep = normType === "movie" ? "movie" : "tv";
          const d = await fetchJson(`https://api.themoviedb.org/3/${ep}/${tid}?api_key=${encodeURIComponent(key)}&language=fr-FR&append_to_response=external_ids`);
          const title = (d.title || d.name || "").trim();
          const poster = d.poster_path ? `https://image.tmdb.org/t/p/w500${d.poster_path}` : (d.backdrop_path ? `https://image.tmdb.org/t/p/w1280${d.backdrop_path}` : "");
          const canonId = (String(d.external_ids?.imdb_id || d.imdb_id || "").startsWith("tt")) ? (d.external_ids?.imdb_id || d.imdb_id) : cleanId;
          if (title && poster) {
            return {
              id: canonId, type: normType, name: title, poster,
              background: d.backdrop_path ? `https://image.tmdb.org/t/p/w1280${d.backdrop_path}` : "",
              description: d.overview || "", releaseInfo: (d.release_date || d.first_air_date || "").slice(0, 4),
              imdbRating: d.vote_average ? Number(d.vote_average).toFixed(1) : "",
              genres: (d.genres || []).map(g => g.name)
            };
          }
        }
      } catch {}
    }

    // 2) AIOStreams actif
    if (base) {
      try {
        const m = await fetchJson(`${base}/meta/${normType}/${encodeURIComponent(cleanId)}.json`);
        if (m?.meta && !isPoisonedAddonMeta(m.meta) && !looksLikeRawId(m.meta.name, cleanId) && m.meta.poster) return { ...m.meta, id: cleanId, type: normType };
      } catch {}
    }

    // 3) TMDB Public Addon FR (résout `tmdb:...` et `tt...` sans clé API)
    const lookupId = (cleanId.startsWith("tmdb:") || cleanId.startsWith("tt")) ? cleanId : (/^\d+$/.test(cleanId) ? `tmdb:${cleanId}` : cleanId);
    if (lookupId.startsWith("tmdb:") || lookupId.startsWith("tt")) {
      try {
        const m = await fetchJson(`https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D/meta/${normType}/${encodeURIComponent(lookupId)}.json`);
        if (m?.meta && !looksLikeRawId(m.meta.name, cleanId) && (m.meta.poster || m.meta.background)) {
          return { ...m.meta, id: cleanId, type: normType, poster: m.meta.poster || m.meta.background };
        }
      } catch {}
    }

    // 4) Cinemeta + Metahub pour `tt...`
    if (cleanId.startsWith("tt")) {
      try {
        const m = await fetchJson(`https://v3-cinemeta.strem.io/meta/${normType}/${encodeURIComponent(cleanId)}.json`);
        if (m?.meta && !looksLikeRawId(m.meta.name, cleanId)) {
          return {
            ...m.meta, id: cleanId, type: normType,
            poster: m.meta.poster || `https://images.metahub.space/poster/medium/${cleanId}/img`,
            background: m.meta.background || `https://images.metahub.space/background/medium/${cleanId}/img`
          };
        }
      } catch {}
    }
    return null;
  }
  async function repairWebHistoryMetadata() {
    const base = activeProfile() ? baseUrl(activeProfile().manifestUrl) : "";
    const broken = state.history.filter(h => needsMetaRepair(h.item));
    if (!broken.length) return;
    await Promise.allSettled(broken.map(async h => {
      const fixed = await resolveHistoryMeta(h.item.type, h.item.id, base);
      if (fixed && !needsMetaRepair(fixed)) h.item = fixed;
    }));
    state.history = deduplicateWebHistory(state.history).slice(0, 25);
    saveState();
    upsertContinueWatchingRow();
  }
  async function pullNuvioTmdbKey(profIdx) {
    try {
      const rows = (await nuvioRpc("sync_pull_provider_credentials", { p_profile_id: profIdx })) || [];
      for (const r of rows) {
        if (String(r?.provider || "").toLowerCase() === "tmdb") {
          const c = typeof r.credential_json === "string" ? JSON.parse(r.credential_json) : (r.credential_json || {});
          const k = String(c.api_key || c.apiKey || c.key || "").trim();
          const target = state.profiles.find(p => p.nuvioProfileIndex === profIdx) || activeProfile();
          if (k && target && !target.tmdbKey) {
            saveScopedTmdbForProfile(target, k);
            saveState();
            updateActiveAvatarBtn();
            return k;
          }
        }
      }
    } catch {}
    return "";
  }
  async function fetchNuvioAddonRows(query, tok) {
    try {
      const ar = await fetch(`${NUVIO_URL}/rest/v1/${query}`, {
        headers: { "apikey": NUVIO_APIKEY, "Authorization": `Bearer ${tok}` }
      });
      if (!ar.ok) return [];
      const rows = await ar.json();
      return (Array.isArray(rows) ? rows : [])
        .filter(x => String(x?.url || "").trim().length > 0)
        .sort((a, b) => (a.sort_order || 0) - (b.sort_order || 0));
    } catch { return []; }
  }
  function pickBestNuvioManifest(rows) {
    const norm = r => {
      const u = String(r.url || "").trim().replace(/\/+$/, "");
      return u.endsWith("/manifest.json") ? u : `${u}/manifest.json`;
    };
    const enabled = rows.filter(r => r.enabled !== false).map(norm);
    const all = rows.map(norm);
    return enabled.find(u => u.toLowerCase().includes("aiostreams"))
      || enabled.find(u => !u.toLowerCase().includes("cinemeta"))
      || enabled[0]
      || all.find(u => u.toLowerCase().includes("aiostreams"))
      || all.find(u => !u.toLowerCase().includes("cinemeta"))
      || all[0] || null;
  }
  let webNuvioSyncInFlight = null;
  async function nuvioSyncAll(pullProfiles = false) {
    if (webNuvioSyncInFlight) {
      try { await webNuvioSyncInFlight; } catch {}
      if (!pullProfiles) return;
    }
    const run = _nuvioSyncAllInner(pullProfiles);
    webNuvioSyncInFlight = run;
    try { return await run; } finally {
      if (webNuvioSyncInFlight === run) webNuvioSyncInFlight = null;
    }
  }
  async function _nuvioSyncAllInner(pullProfiles = false) {
    const tok = await getNuvioToken();
    if (!tok) return;
    updateNuvioUi("Synchronisation avec Nuvio en cours...");
    try {
      if (pullProfiles) {
        // 1 seul aller-retour parallèle (profils + tous les addons de tous les profils) -> 5x plus rapide au lancement !
        const [rawRemoteProfiles, allAddonRows] = await Promise.all([
          nuvioRpc("sync_pull_profiles", {}).catch(() => []),
          fetchNuvioAddonRows("addons?select=*&order=profile_id.asc,sort_order.asc", tok)
        ]);
        const remoteProfiles = Array.isArray(rawRemoteProfiles) ? rawRemoteProfiles.slice() : [];
        remoteProfiles.sort((a, b) => (a.profile_index || 0) - (b.profile_index || 0));

        const addonCache = {};
        for (const row of (allAddonRows || [])) {
          const pid = row.profile_id == null ? 1 : Number(row.profile_id);
          if (!addonCache[pid]) addonCache[pid] = [];
          addonCache[pid].push(row);
        }
        const primaryRows = addonCache[1] || [];

        if (!remoteProfiles.some(rp => rp.profile_index === 1) && primaryRows.length) {
          remoteProfiles.unshift({ profile_index: 1, name: "Profil principal", avatar_color_hex: "#b91c1c", uses_primary_addons: false });
        }

        for (const rp of remoteProfiles) {
          const effIdx = (rp.uses_primary_addons && rp.profile_index !== 1) ? 1 : rp.profile_index;
          const effRows = addonCache[effIdx] || [];
          const normUrl = r => {
            const u = String(r.url || "").trim().replace(/\/+$/, "");
            return u.endsWith("/manifest.json") ? u : `${u}/manifest.json`;
          };
          const extraUrls = effRows.filter(r => r.enabled !== false).map(normUrl).filter(Boolean);
          let manifestUrl = pickBestNuvioManifest(effRows);
          if (!manifestUrl && effIdx !== 1) manifestUrl = pickBestNuvioManifest(primaryRows);
          if (!manifestUrl) manifestUrl = pickBestNuvioManifest(allAddonRows || []);
          if (!manifestUrl) continue;

          const cleanName = String(rp.name || "").trim();
          const displayName = cleanName || (rp.profile_index === 1 ? "Profil principal" : `Profil ${rp.profile_index}`);
          // 1) Correspondance stricte par index Nuvio (#1, #2, #3...) pour ne jamais écraser un autre profil partageant la même URL AIOStreams
          let existing = state.profiles.find(p => p.nuvioProfileIndex === rp.profile_index);
          if (!existing && cleanName) {
            existing = state.profiles.find(p => p.nuvioProfileIndex == null && (p.name || "").trim().toLowerCase() === cleanName.toLowerCase());
          }
          const remoteAvatarUrl = (rp.avatar_url && /^https?:\/\//i.test(String(rp.avatar_url).trim())) ? String(rp.avatar_url).trim() : "";
          if (existing) {
            existing.name = displayName;
            existing.manifestUrl = manifestUrl;
            existing.extraManifestUrls = extraUrls;
            if (!existing.color && rp.avatar_color_hex) existing.color = rp.avatar_color_hex;
            if (!getProfileAvatarSrc(existing) && remoteAvatarUrl) {
              existing.avatarImage = remoteAvatarUrl;
            }
            existing.nuvioProfileIndex = rp.profile_index;
          } else {
            const avatarMap = loadCustomAvatarsMap();
            const tmdbMap = loadCustomTmdbMap();
            state.profiles.push({
              id: `nuvio_${rp.profile_index}_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
              name: displayName,
              manifestUrl,
              extraManifestUrls: extraUrls,
              tmdbKey: tmdbMap[`nuvio_${rp.profile_index}`] || "",
              color: rp.avatar_color_hex || AVATAR_COLORS[Math.max(0, rp.profile_index - 1) % AVATAR_COLORS.length].bg,
              nuvioProfileIndex: rp.profile_index,
              avatarImage: avatarMap[`nuvio_${rp.profile_index}`] || remoteAvatarUrl || ""
            });
          }
        }
        state.profiles.sort((a, b) => (a.nuvioProfileIndex ?? 999) - (b.nuvioProfileIndex ?? 999));
        // Toujours préserver le dernier profil actif (y compris profils #2, #3 ou profils personnalisés #4+)
        if (!state.activeId || !state.profiles.some(p => p.id === state.activeId)) {
          const primaryProf = state.profiles.find(p => p.nuvioProfileIndex === 1) || state.profiles[0];
          if (primaryProf) state.activeId = primaryProf.id;
        }
        saveState(false);
        renderProfileScreen();
        updateActiveAvatarBtn();
      }
      // Synchronisation cloud bidirectionnelle de la configuration de TOUS les profils (Mode TV, Mode Enfant, profils supplémentaires...)
      await syncAllWebProfileConfigsWithNuvio();

      const targetProfileId = state.activeId;
      const profIdx = activeProfile()?.nuvioProfileIndex;
      // Garder les profils supplémentaires (#4, #5, Enfant, Invité...) 100 % isolés de l'historique Nuvio du profil #1 !
      if (profIdx == null) {
        updateNuvioUi(`Synchronisé avec Nuvio (${state.profiles.length} profils)`);
        return;
      }
      if (!activeProfile()?.tmdbKey) {
        await pullNuvioTmdbKey(profIdx);
      }
      const remoteLib = (await nuvioRpc("sync_pull_library", { p_profile_id: profIdx, p_limit: 200, p_offset: 0 })) || [];
      if (state.activeId !== targetProfileId) return;
      const prevFavMap = new Map(state.favs.map(f => [`${f.type}:${f.id}`, f]));
      const freshFavs = [];
      const seenFavKeys = new Set();
      for (const it of remoteLib) {
        const k = `${it.content_type}:${it.content_id}`;
        if (seenFavKeys.has(k)) continue;
        seenFavKeys.add(k);
        const rem = {
          id: it.content_id, type: it.content_type, name: it.name || it.content_id,
          poster: it.poster || null, background: it.background || null,
          description: it.description || null, releaseInfo: it.release_info || null,
          imdbRating: it.imdb_rating != null ? String(it.imdb_rating) : null, genres: it.genres || []
        };
        const cached = prevFavMap.get(k);
        freshFavs.push((needsMetaRepair(rem) && cached && !needsMetaRepair(cached)) ? cached : rem);
      }
      state.favs = freshFavs;

      const remoteProg = (await nuvioRpc("sync_pull_watch_progress", { p_profile_id: profIdx })) || [];
      if (state.activeId !== targetProfileId) return;
      const prevHistMap = new Map(state.history.map(h => [h.key, h]));
      const poolMap = new Map([...state.allCatalogItems, ...state.favs].map(i => [`${i.type}:${i.id}`, i]));
      const base = activeProfile() ? baseUrl(activeProfile().manifestUrl) : "";
      const latestByKey = new Map();
      let webWatchedSet;
      try { webWatchedSet = new Set(JSON.parse(localStorage.getItem(`pf_watched_${targetProfileId || "default"}`) || "[]")); } catch { webWatchedSet = new Set(); }
      for (const rec of remoteProg) {
        const pos = (rec.position || 0) / 1000, dur = (rec.duration || 0) / 1000;
        const baseCid = canonicalBaseMediaId(rec.content_id);
        const wk = (rec.season != null && rec.episode != null) ? `${baseCid}:${rec.season}:${rec.episode}` : `${baseCid}:0:0`;
        if (dur > 30 && (pos / dur) >= 0.90) {
          webWatchedSet.add(wk);
          continue;
        }
        if (pos === 0 && dur >= 1000) {
          webWatchedSet.delete(wk);
          continue;
        }
        if (pos < 1 || dur < 30 || (pos / dur) >= 0.94) continue;
        const key = `${rec.content_type}:${rec.content_id}`;
        const ts = rec.last_watched || 0;
        const prev = latestByKey.get(key);
        if (prev && (prev.last_watched || 0) >= ts) continue;
        latestByKey.set(key, rec);
      }
      try { localStorage.setItem(`pf_watched_${targetProfileId || "default"}`, JSON.stringify([...webWatchedSet])); } catch {}
      const freshHist = [];
      await Promise.allSettled(Array.from(latestByKey.entries()).map(async ([key, rec]) => {
        const pos = (rec.position || 0) / 1000, dur = (rec.duration || 0) / 1000;
        const ts = rec.last_watched || Date.now();
        const prev = prevHistMap.get(key);
        const candPrev = prev?.item && !needsMetaRepair(prev.item) ? prev.item : null;
        const candPool = poolMap.get(key) && !needsMetaRepair(poolMap.get(key)) ? poolMap.get(key) : null;
        let item = candPrev || candPool || await resolveHistoryMeta(rec.content_type, rec.content_id, base);
        item = item || prev?.item || { id: rec.content_id, type: rec.content_type, name: rec.content_id };
        const epId = (rec.season != null && rec.episode != null)
          ? (String(rec.video_id || "").includes(":") ? rec.video_id : `${rec.content_id}:${rec.season}:${rec.episode}`)
          : (rec.content_type === "series" ? rec.video_id : null);
        const epTitle = (rec.season != null && rec.episode != null)
          ? `S${String(rec.season).padStart(2, "0")}E${String(rec.episode).padStart(2, "0")}` : null;
        freshHist.push({ key, item, episodeId: epId, episodeTitle: epTitle, position: pos, duration: dur, updatedAt: ts });
      }));
      if (state.activeId !== targetProfileId) return;
      // Fusion intelligente : ne JAMAIS écraser une reprise locale plus récente avec un état Nuvio en retard !
      // Note : on conserve une reprise active (< 90 %) même si le film porte déjà le badge permanent « Déjà vu » (re-visionnage).
      const keptLocal = (state.history || []).filter(h => {
        if (!h || !h.item) return false;
        return h.isUpNext || (h.position >= 1 && h.duration > 30 && (h.position / h.duration) < 0.90);
      });
      state.history = deduplicateWebHistory([...freshHist, ...keptLocal]).slice(0, 25);
      await repairWebHistoryMetadata();
      state.history = deduplicateWebHistory(state.history).slice(0, 25);
      saveState(false);
      refreshOpenDetailResumeButton();
      upsertContinueWatchingRow();
      refreshAllPosterBadges();
      const nowTxt = new Date().toLocaleTimeString("fr-FR", { hour: "2-digit", minute: "2-digit" });
      updateNuvioUi(`✅ Synchronisé avec Nuvio (${loadNuvioSession()?.email} • ${nowTxt})`);
    } catch (e) {
      updateNuvioUi(`⚠️ Synchro Nuvio : ${e.message || e}`);
    }
  }

  // ==================== SYNCHRONISATION CLOUD COMPLÈTE PAR PROFIL (MODE TV + RÉGLAGES + TMDB + AVATAR + FAVORIS TV) ====================
  const WEB_CFG_TS_MAP_KEY = "pinceflix_web_profile_cfg_ts_v1";
  const webProfileConfigPushTimers = new Map();

  function getWebOriginClientId() {
    let cid = localStorage.getItem("pinceflix_web_origin_client_id");
    if (!cid) {
      cid = "pinceflix-web-" + Math.random().toString(36).slice(2, 14);
      localStorage.setItem("pinceflix_web_origin_client_id", cid);
    }
    return cid;
  }

  function getWebProfileCfgTs(prof) {
    if (!prof) return 0;
    const map = loadJSON(WEB_CFG_TS_MAP_KEY, {});
    for (const k of profileTvKeys(prof)) {
      if (typeof map[k] === "number" && map[k] > 0) return map[k];
    }
    return 0;
  }

  function setWebProfileCfgTs(prof, ts) {
    if (!prof) return;
    const map = loadJSON(WEB_CFG_TS_MAP_KEY, {});
    for (const k of profileTvKeys(prof)) map[k] = ts;
    localStorage.setItem(WEB_CFG_TS_MAP_KEY, JSON.stringify(map));
  }

  function webSubSizeToFontScale(sz) {
    if (sz === "small") return 0.85;
    if (sz === "normal" || sz === "medium") return 1.0;
    if (sz === "large") return 1.2;
    if (sz === "xlarge") return 1.45;
    if (sz === "giant") return 1.75;
    return 1.0;
  }
  function fontScaleToWebSubSize(scale) {
    const n = Number(scale);
    if (!Number.isFinite(n)) return "normal";
    if (n <= 0.90) return "small";
    if (n <= 1.08) return "normal";
    if (n <= 1.30) return "large";
    if (n <= 1.60) return "xlarge";
    return "giant";
  }

  function parseNuvioSettingsBlobField(row) {
    if (!row || typeof row !== "object") return {};
    if ("settings_json" in row) {
      if (row.settings_json && typeof row.settings_json === "object") return row.settings_json;
      if (typeof row.settings_json === "string" && row.settings_json.trim().startsWith("{")) {
        try { return JSON.parse(row.settings_json); } catch {}
      }
      return {};
    }
    return row;
  }

  async function nuvioPullRawSettingsBlob(profIdx) {
    try {
      const raw = await nuvioRpc("sync_pull_profile_settings_blob", { p_profile_id: profIdx, p_platform: "tv" });
      if (Array.isArray(raw) && raw.length) return parseNuvioSettingsBlobField(raw[0]);
      if (raw && typeof raw === "object") return parseNuvioSettingsBlobField(raw);
    } catch {}
    return null;
  }

  async function nuvioPullRawHomeCatalogSettings(profIdx) {
    try {
      const raw = await nuvioRpc("sync_pull_home_catalog_settings", { p_profile_id: profIdx, p_platform: "tv" });
      if (Array.isArray(raw) && raw.length) return parseNuvioSettingsBlobField(raw[0]);
      if (raw && typeof raw === "object") return parseNuvioSettingsBlobField(raw);
    } catch {}
    return null;
  }

  function mergeWebLightFlags(baseCfg, flags) {
    if (!flags || typeof flags !== "object") return baseCfg;
    const out = baseCfg ? Object.assign({}, baseCfg) : {};
    const fUp = Number(flags.updatedAtMs) || 0;
    const bUp = Number(out.updatedAtMs) || 0;
    const fTvTs = Number(flags.tvModeUpdatedAtMs) || fUp;
    const bTvTs = Number(out.tvModeUpdatedAtMs) || bUp;
    if (typeof flags.isTvMode === "boolean" && (typeof out.isTvMode !== "boolean" || fTvTs >= bTvTs)) {
      out.isTvMode = flags.isTvMode;
      if (fTvTs > 0) out.tvModeUpdatedAtMs = fTvTs;
    }
    const fKidsTs = Number(flags.kidsModeUpdatedAtMs) || fUp;
    const bKidsTs = Number(out.kidsModeUpdatedAtMs) || bUp;
    if (typeof flags.isKidsMode === "boolean" && (typeof out.isKidsMode !== "boolean" || fKidsTs >= bKidsTs)) {
      out.isKidsMode = flags.isKidsMode;
      if (fKidsTs > 0) out.kidsModeUpdatedAtMs = fKidsTs;
    }
    if (fUp > bUp) out.updatedAtMs = fUp;
    return out;
  }

  async function nuvioPullAllPinceflixProfileConfigs(profileIndices) {
    const out = new Map();
    const tok = await getNuvioToken();
    if (!tok) return out;
    const uniquePids = Array.from(new Set(profileIndices));
    const authHeaders = { "apikey": NUVIO_APIKEY, "Authorization": `Bearer ${tok}` };

    // 1 seul aller-retour parallèle pour les 2 tables Supabase (blobs complets + drapeaux légers)
    const flagsMap = new Map();
    await Promise.all([
      fetch(`${NUVIO_URL}/rest/v1/profile_settings_blobs?select=profile_id,settings_json,updated_at&platform=eq.tv`, { headers: authHeaders })
        .then(r => r.ok ? r.json() : null)
        .then(rows => {
          if (!Array.isArray(rows)) return;
          for (const row of rows) {
            const pid = Number(row?.profile_id);
            if (!Number.isFinite(pid) || pid <= 0) continue;
            const root = parseNuvioSettingsBlobField(row);
            if (root && root.pinceflix_v1 && typeof root.pinceflix_v1 === "object") {
              out.set(pid, root.pinceflix_v1);
            }
          }
        }).catch(() => {}),
      fetch(`${NUVIO_URL}/rest/v1/home_catalog_settings?select=profile_id,settings_json,updated_at&platform=eq.tv`, { headers: authHeaders })
        .then(r => r.ok ? r.json() : null)
        .then(rows => {
          if (!Array.isArray(rows)) return;
          for (const row of rows) {
            const pid = Number(row?.profile_id);
            if (!Number.isFinite(pid) || pid <= 0) continue;
            const root = parseNuvioSettingsBlobField(row);
            if (root && root.pinceflix_flags_v1 && typeof root.pinceflix_flags_v1 === "object") {
              flagsMap.set(pid, root.pinceflix_flags_v1);
            }
          }
        }).catch(() => {})
    ]);

    // Secours RPC en parallèle uniquement pour les profils non retournés par la vue REST
    const missingBlobs = uniquePids.filter(pid => !out.has(pid));
    const missingFlags = uniquePids.filter(pid => !flagsMap.has(pid));
    if (missingBlobs.length || missingFlags.length) {
      await Promise.all([
        ...missingBlobs.map(async (pid) => {
          const root = await nuvioPullRawSettingsBlob(pid);
          if (root && root.pinceflix_v1 && typeof root.pinceflix_v1 === "object") out.set(pid, root.pinceflix_v1);
        }),
        ...missingFlags.map(async (pid) => {
          const root = await nuvioPullRawHomeCatalogSettings(pid);
          if (root && root.pinceflix_flags_v1 && typeof root.pinceflix_flags_v1 === "object") flagsMap.set(pid, root.pinceflix_flags_v1);
        })
      ]);
    }
    for (const pid of uniquePids) {
      const merged = mergeWebLightFlags(out.get(pid) || null, flagsMap.get(pid) || null);
      if (merged) out.set(pid, merged);
    }
    return out;
  }

  async function nuvioPushPinceflixProfileConfig(profIdx, cfg) {
    let ok = false;
    let existingRoot = {};
    try {
      existingRoot = (await nuvioPullRawSettingsBlob(profIdx)) || {};
      existingRoot.pinceflix_v1 = cfg;
      await nuvioRpc("sync_push_profile_settings_blob", {
        p_profile_id: profIdx,
        p_platform: "tv",
        p_origin_client_id: getWebOriginClientId(),
        p_settings_json: existingRoot
      });
      ok = true;
    } catch {
      ok = false;
    }
    // Fallback sans avatar base64 si payload trop volumineuse
    if (!ok && cfg && cfg.avatarImageBase64) {
      try {
        const slimCfg = Object.assign({}, cfg, { avatarImageBase64: "" });
        const slimRoot = Object.assign({}, existingRoot, { pinceflix_v1: slimCfg });
        await nuvioRpc("sync_push_profile_settings_blob", {
          p_profile_id: profIdx,
          p_platform: "tv",
          p_origin_client_id: getWebOriginClientId(),
          p_settings_json: slimRoot
        });
        ok = true;
      } catch {}
    }
    // Miroir ultra-léger (< 250 octets) des drapeaux critiques (Mode Box TV / Mode Enfant)
    try {
      const hRoot = (await nuvioPullRawHomeCatalogSettings(profIdx)) || {};
      const upMs = Number(cfg?.updatedAtMs) || Date.now();
      hRoot.pinceflix_flags_v1 = {
        version: 1,
        isTvMode: Boolean(cfg?.isTvMode),
        tvModeUpdatedAtMs: Number(cfg?.tvModeUpdatedAtMs) || upMs,
        isKidsMode: Boolean(cfg?.isKidsMode),
        kidsModeUpdatedAtMs: Number(cfg?.kidsModeUpdatedAtMs) || upMs,
        updatedAtMs: upMs
      };
      await nuvioRpc("sync_push_home_catalog_settings", {
        p_profile_id: profIdx,
        p_platform: "tv",
        p_origin_client_id: getWebOriginClientId(),
        p_settings_json: hRoot
      });
      ok = true;
    } catch {}
    return ok;
  }

  function buildWebProfileConfigPayload(prof, updatedAtMs) {
    const isActive = prof.id === state.activeId;
    const keys = profileTvKeys(prof);
    const sMap = loadJSON(PROFILE_SETTINGS_MAP_KEY, {});
    const s = isActive ? state.settings : (keys.map(k => sMap[k]).find(x => x && typeof x === "object") || makeDefaultProfileSettings());
    const tlMap = loadJSON(PROFILE_TITLE_LANGS_MAP_KEY, {});
    const tl = isActive ? (state.titleLangPrefs || {}) : (keys.map(k => tlMap[k]).find(x => x && typeof x === "object") || {});
    const adMap = loadJSON(PROFILE_TITLE_ADS_MAP_KEY, {});
    const ad = isActive ? (state.titleAdPrefs || {}) : (keys.map(k => adMap[k]).find(x => x && typeof x === "object") || {});
    const tvFavs = loadTvFavsForProfile(prof).slice(0, 60).map(ch => ({
      id: ch.id, type: ch.type || "tv", name: ch.name || ch.id,
      logo: ch.logo || ch.poster || "", group: ch.group || ch.category || "Chaînes TV",
      sourceBaseUrl: ch.sourceBaseUrl || ""
    }));
    const rawAvatar = getProfileAvatarSrc(prof) || "";
    let avatarUrl = "";
    let avatarB64 = "";
    if (rawAvatar.startsWith("data:")) {
      const comma = rawAvatar.indexOf(",");
      const b64Part = comma >= 0 ? rawAvatar.slice(comma + 1) : rawAvatar;
      if (b64Part.length <= 320000) avatarB64 = b64Part;
    } else if (/^https?:\/\//i.test(rawAvatar)) {
      avatarUrl = rawAvatar;
    }
    const avatarMeta = getWebAvatarMeta(prof);
    const rMap = loadRatingsMapForProfile(prof);
    const ratingsArr = Object.values(rMap)
      .sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0))
      .slice(0, 120)
      .map(r => ({
        key: r.key, id: r.id, type: r.type, name: r.name,
        genres: Array.isArray(r.genres) ? r.genres : [],
        rating: r.rating, ts: r.updatedAt || 0
      }));

    const payload = {
      version: 1,
      updatedAtMs,
      isTvMode: isProfileTvMode(prof),
      tvModeUpdatedAtMs: getProfileTvModeUpdatedAt(prof) || updatedAtMs,
      isKidsMode: isProfileKidsMode(prof),
      kidsModeUpdatedAtMs: getProfileKidsModeUpdatedAt(prof) || updatedAtMs,
      appTheme: s.appTheme === "pinceflix" ? "pinceflix" : "pirateflix",
      playIntro: s.playIntro !== false,
      introSound: s.introSound || "custom",
      autoPlayFirst: s.autoPlayFirst !== false,
      autoPlayNextEpisode: Boolean(s.autoPlayNextEpisode),
      autoPlayShortEpisodes: s.autoPlayShortEpisodes !== false,
      langMode: s.langMode === "vostfr" ? "vostfr" : "vf",
      autoReadSubtitles: Boolean(s.autoRead),
      cinechatAutoVoice: s.cinechatAutoVoice !== false,
      subtitleReadMode: s.mode || "neural",
      neuralTtsVoice: s.ttsVoice || "fr-FR-HenriNeural",
      neuralTtsVolume: Number.isFinite(Number(s.ttsVolume)) ? Number(s.ttsVolume) : 0.65,
      neuralTtsRate: Number.isFinite(Number(s.rate)) ? Number(s.rate) : 1.0,
      subtitleFontScale: webSubSizeToFontScale(s.subSize),
      subtitleBgOpacity: Number.isFinite(Number(s.subBgOpacity)) ? Number(s.subBgOpacity) : 0,
      subtitleTextOpacity: Number.isFinite(Number(s.subTextOpacity)) ? Number(s.subTextOpacity) : 1.0,
      adaptToScreen: s.adaptToScreen !== false,
      hideIncompatibleQuality: s.hideIncompatibleQuality !== false,
      maxQualityPref: String(s.maxQualityPref || "auto"),
      holdSpeedRate: Number.isFinite(Number(s.holdSpeedRate)) ? Number(s.holdSpeedRate) : 2.0,
      seekPreviewEnabled: s.seekPreviewEnabled !== false,
      screensaverDelaySeconds: Number.isFinite(Number(s.screensaverDelaySeconds)) ? Number(s.screensaverDelaySeconds) : 300,
      posterCardSize: s.posterCardSize || "standard",
      tmdbApiKey: (prof.tmdbKey || "").trim(),
      avatarColorHex: prof.color || "#b91c1c",
      avatarImageUrl: avatarUrl,
      avatarImageBase64: avatarB64,
      avatarDeleted: avatarMeta.deleted && !avatarB64 && !avatarUrl,
      avatarUpdatedAtMs: avatarMeta.ts || 0,
      titleLangPrefs: tl,
      titleAdPrefs: ad,
      tvFavorites: tvFavs,
      searchHistory: loadWebSearchHistory(prof).slice(0, 10),
      contentRatings: ratingsArr
    };
    if (prof.nuvioProfileIndex === 1) {
      payload.extraProfiles = state.profiles.filter(x => x.nuvioProfileIndex == null).slice(0, 12).map(ep => {
        const av = getProfileAvatarSrc(ep);
        const isData = av.startsWith("data:");
        const eb64 = isData ? av.split(",")[1] || "" : "";
        return {
          id: ep.id,
          name: ep.name,
          manifestUrl: ep.manifestUrl,
          extraManifestUrls: ep.extraManifestUrls || [],
          colorHex: ep.color || "#1d4ed8",
          tmdbApiKey: (ep.tmdbKey || "").trim(),
          isTvMode: isProfileTvMode(ep),
          isKidsMode: isProfileKidsMode(ep),
          avatarImageUrl: isData ? "" : av,
          avatarImageBase64: eb64.length <= 160000 ? eb64 : ""
        };
      });
      payload.deletedExtraProfileIds = Array.from(getDeletedWebExtraProfileIds());
    }
    return payload;
  }

  function schedulePushWebProfileConfig(prof, immediate = false) {
    if (!prof || suppressWebProfileCloudPush) return;
    const now = Date.now();
    setWebProfileCfgTs(prof, now);
    if (!loadNuvioSession()) return;
    if (prof.nuvioProfileIndex == null) {
      pushWebPrimaryExtraProfilesSync();
      return;
    }
    const profIdx = prof.nuvioProfileIndex;
    const snapshot = buildWebProfileConfigPayload(prof, now);
    if (webProfileConfigPushTimers.has(profIdx)) {
      clearTimeout(webProfileConfigPushTimers.get(profIdx));
    }
    const exec = () => {
      webProfileConfigPushTimers.delete(profIdx);
      nuvioPushPinceflixProfileConfig(profIdx, snapshot).catch(() => {});
    };
    if (immediate) exec();
    else webProfileConfigPushTimers.set(profIdx, setTimeout(exec, 750));
  }

  function applyRemoteWebProfileConfig(prof, cfg, opts = {}) {
    if (!prof || !cfg || typeof cfg !== "object") return false;
    suppressWebProfileCloudPush = true;
    let needsBackfillPush = false;
    try {
      const isActive = prof.id === state.activeId;
      const remoteTs = Number(cfg.updatedAtMs) || Date.now();
      const prevTv = isProfileTvMode(prof);
      const hasRemoteTv = typeof cfg.isTvMode === "boolean";
      const remoteTvTs = Number(cfg.tvModeUpdatedAtMs) || remoteTs;
      const localTvTs = getProfileTvModeUpdatedAt(prof);
      const remoteTv = (hasRemoteTv && (remoteTvTs >= localTvTs || localTvTs === 0)) ? cfg.isTvMode : prevTv;
      if (localTvTs > remoteTvTs && hasRemoteTv && prevTv !== cfg.isTvMode) needsBackfillPush = true;
      setProfileTvMode(prof, remoteTv, false);
      setProfileTvModeUpdatedAt(prof, Math.max(localTvTs, remoteTvTs));

      const prevKids = isProfileKidsMode(prof);
      const hasRemoteKids = typeof cfg.isKidsMode === "boolean";
      const remoteKidsTs = Number(cfg.kidsModeUpdatedAtMs) || remoteTs;
      const localKidsTs = getProfileKidsModeUpdatedAt(prof);
      const remoteKids = remoteTv ? false : ((hasRemoteKids && (remoteKidsTs >= localKidsTs || localKidsTs === 0)) ? cfg.isKidsMode : prevKids);
      if (localKidsTs > remoteKidsTs && hasRemoteKids && prevKids !== cfg.isKidsMode) needsBackfillPush = true;
      setProfileKidsMode(prof, remoteKids, false);
      setProfileKidsModeUpdatedAt(prof, Math.max(localKidsTs, remoteKidsTs));

      const keys = profileTvKeys(prof);
      const sMap = loadJSON(PROFILE_SETTINGS_MAP_KEY, {});
      const prevS = keys.map(k => sMap[k]).find(x => x && typeof x === "object") || makeDefaultProfileSettings();
      const mergedS = Object.assign(makeDefaultProfileSettings(), prevS, {
        appTheme: cfg.appTheme === "pinceflix" ? "pinceflix" : (cfg.appTheme === "pirateflix" ? "pirateflix" : (prevS.appTheme || "pirateflix")),
        playIntro: cfg.playIntro !== false,
        introSound: cfg.introSound || "custom",
        autoPlayFirst: cfg.autoPlayFirst !== false,
        autoPlayNextEpisode: Boolean(cfg.autoPlayNextEpisode),
        autoPlayShortEpisodes: cfg.autoPlayShortEpisodes !== false,
        langMode: cfg.langMode === "vostfr" ? "vostfr" : "vf",
        autoRead: Boolean(cfg.autoReadSubtitles),
        cinechatAutoVoice: cfg.cinechatAutoVoice !== false,
        mode: cfg.subtitleReadMode || "neural",
        ttsVoice: cfg.neuralTtsVoice || "fr-FR-HenriNeural",
        ttsVolume: Number.isFinite(Number(cfg.neuralTtsVolume)) ? Math.min(1.5, Math.max(0.1, Number(cfg.neuralTtsVolume))) : 0.65,
        rate: Number.isFinite(Number(cfg.neuralTtsRate)) ? Math.min(1.5, Math.max(0.75, Number(cfg.neuralTtsRate))) : 1.0,
        subSize: fontScaleToWebSubSize(cfg.subtitleFontScale),
        subBgOpacity: Number.isFinite(Number(cfg.subtitleBgOpacity)) ? Math.min(1, Math.max(0, Number(cfg.subtitleBgOpacity))) : 0,
        subTextOpacity: Number.isFinite(Number(cfg.subtitleTextOpacity)) ? Math.min(1, Math.max(0.3, Number(cfg.subtitleTextOpacity))) : 1.0,
        adaptToScreen: cfg.adaptToScreen !== false,
        hideIncompatibleQuality: cfg.hideIncompatibleQuality !== false,
        maxQualityPref: ["auto", "2160", "1080", "720"].includes(String(cfg.maxQualityPref)) ? String(cfg.maxQualityPref) : "auto",
        holdSpeedRate: Number.isFinite(Number(cfg.holdSpeedRate)) ? Math.min(3.0, Math.max(1.0, Number(cfg.holdSpeedRate))) : 2.0,
        seekPreviewEnabled: cfg.seekPreviewEnabled !== false,
        screensaverDelaySeconds: Number.isFinite(Number(cfg.screensaverDelaySeconds)) ? Number(cfg.screensaverDelaySeconds) : 300,
        posterCardSize: ["compact", "standard", "large"].includes(cfg.posterCardSize) ? cfg.posterCardSize : "standard"
      });
      keys.forEach(k => { sMap[k] = mergedS; });
      localStorage.setItem(PROFILE_SETTINGS_MAP_KEY, JSON.stringify(sMap));
      localStorage.setItem(profileVoiceKey(prof.id), mergedS.autoRead ? "1" : "0");

      if (cfg.titleLangPrefs && typeof cfg.titleLangPrefs === "object") {
        const tlMap = loadJSON(PROFILE_TITLE_LANGS_MAP_KEY, {});
        keys.forEach(k => { tlMap[k] = Object.assign({}, cfg.titleLangPrefs); });
        localStorage.setItem(PROFILE_TITLE_LANGS_MAP_KEY, JSON.stringify(tlMap));
      }
      if (cfg.titleAdPrefs && typeof cfg.titleAdPrefs === "object") {
        const adMap = loadJSON(PROFILE_TITLE_ADS_MAP_KEY, {});
        keys.forEach(k => { adMap[k] = Object.assign({}, cfg.titleAdPrefs); });
        localStorage.setItem(PROFILE_TITLE_ADS_MAP_KEY, JSON.stringify(adMap));
      }
      if ("tmdbApiKey" in cfg) {
        saveScopedTmdbForProfile(prof, String(cfg.tmdbApiKey || "").trim());
      }
      if (cfg.avatarColorHex && /^#[0-9a-f]{3,8}$/i.test(String(cfg.avatarColorHex).trim())) {
        prof.color = String(cfg.avatarColorHex).trim();
      }
      const localAvatar = getProfileAvatarSrc(prof);
      const b64 = String(cfg.avatarImageBase64 || "").trim();
      const url = String(cfg.avatarImageUrl || "").trim();
      const remoteHasAvatar = Boolean(b64 || url);
      const remoteDeleted = Boolean(cfg.avatarDeleted);
      if (remoteHasAvatar) {
        const combined = b64 ? (b64.startsWith("data:") ? b64 : `data:image/jpeg;base64,${b64}`) : url;
        saveCustomAvatarForProfile(prof, combined, false);
        setWebAvatarMeta(prof, false, Number(cfg.updatedAtMs) || Date.now());
      } else if (remoteDeleted) {
        saveCustomAvatarForProfile(prof, "", false);
        setWebAvatarMeta(prof, true, Number(cfg.updatedAtMs) || Date.now());
      } else if (localAvatar) {
        // Protection anti-écrasement : un autre appareil sans photo ne doit jamais effacer la photo choisie ici !
        needsBackfillPush = true;
      }

      if (Array.isArray(cfg.tvFavorites)) {
        const favs = cfg.tvFavorites.filter(x => x && x.id).map(x => ({
          id: x.id, type: x.type || "tv", name: x.name || x.id,
          logo: x.logo || "", poster: x.logo || "",
          group: x.group || "Chaînes TV", category: x.group || "Chaînes TV",
          sourceBaseUrl: x.sourceBaseUrl || ""
        }));
        saveTvFavsForProfile(favs, prof);
      }
      if (Array.isArray(cfg.searchHistory)) {
        saveWebSearchHistory(cfg.searchHistory.filter(Boolean).slice(0, 10), prof, false);
      }
      if (Array.isArray(cfg.contentRatings)) {
        const mergedR = Object.assign({}, loadRatingsMapForProfile(prof));
        for (const r of cfg.contentRatings) {
          if (!r || !r.key || (r.rating !== "liked" && r.rating !== "disliked")) continue;
          const ts = Number(r.ts) || 0;
          if (mergedR[r.key] && (mergedR[r.key].updatedAt || 0) > ts) continue;
          mergedR[r.key] = {
            key: r.key, id: r.id || r.key, type: r.type || "movie", name: r.name || r.key,
            genres: Array.isArray(r.genres) ? r.genres : [],
            rating: r.rating, updatedAt: ts
          };
        }
        saveRatingsMapForProfile(mergedR, prof);
      }
      setWebProfileCfgTs(prof, Number(cfg.updatedAtMs) || Date.now());

      if (prof.nuvioProfileIndex === 1) {
        const delSet = getDeletedWebExtraProfileIds();
        if (Array.isArray(cfg.deletedExtraProfileIds)) {
          cfg.deletedExtraProfileIds.forEach(idStr => { if (idStr) delSet.add(String(idStr)); });
          saveDeletedWebExtraProfileIds(delSet);
        }
        if (Array.isArray(cfg.extraProfiles)) {
          state.profiles = state.profiles.filter(x => !(x.nuvioProfileIndex == null && delSet.has(x.id)));
          for (const eo of cfg.extraProfiles) {
            if (!eo || !eo.id || !eo.name || !eo.manifestUrl || delSet.has(eo.id)) continue;
            const eAvB64 = String(eo.avatarImageBase64 || "").trim();
            const eAvUrl = String(eo.avatarImageUrl || "").trim();
            const eAv = eAvB64 ? (eAvB64.startsWith("data:") ? eAvB64 : `data:image/jpeg;base64,${eAvB64}`) : eAvUrl;
            let ex = state.profiles.find(x => x.id === eo.id);
            if (!ex) {
              ex = { id: eo.id, name: eo.name, manifestUrl: eo.manifestUrl, nuvioProfileIndex: null };
              state.profiles.push(ex);
            }
            ex.name = eo.name;
            ex.manifestUrl = eo.manifestUrl;
            ex.extraManifestUrls = Array.isArray(eo.extraManifestUrls) ? eo.extraManifestUrls.filter(Boolean) : [];
            ex.color = eo.colorHex || "#1d4ed8";
            setProfileTvMode(ex, Boolean(eo.isTvMode), false);
            setProfileKidsMode(ex, Boolean(eo.isKidsMode), false);
            saveScopedTmdbForProfile(ex, String(eo.tmdbApiKey || "").trim());
            if (eAv) saveCustomAvatarForProfile(ex, eAv, false);
          }
        }
      }

      if (isActive) {
        loadScopedSettingsForProfile(prof);
        if (typeof syncAllSettingsControlsFromState === "function") syncAllSettingsControlsFromState();
        applyPosterCardSize();
        applyProfileUiMode();
        updateActiveAvatarBtn();
        renderWebSearchHistory();
        refreshWebRecommendedRow();
        if ((prevTv !== remoteTv || prevKids !== remoteKids) && !document.getElementById("app-shell")?.classList.contains("hidden")) {
          loadHome();
        }
      }
      if (!opts.deferRender) renderProfileScreen();
      saveState(false);
    } finally {
      suppressWebProfileCloudPush = false;
    }
    return needsBackfillPush;
  }

  function clearWebNuvioAccountScopedLocalState() {
    const oldNuvioIds = new Set(state.profiles.filter(x => x.nuvioProfileIndex != null).map(x => String(x.id)));
    const purgeMap = (key) => {
      const m = loadJSON(key, {});
      let changed = false;
      for (const k of Object.keys(m)) {
        if (k.startsWith("nuvio:") || oldNuvioIds.has(k)) { delete m[k]; changed = true; }
      }
      if (changed) localStorage.setItem(key, JSON.stringify(m));
    };
    purgeMap(STORAGE.tvModes);
    purgeMap(STORAGE.kidsModes);
    purgeMap(TV_MODE_TS_KEY);
    purgeMap(KIDS_MODE_TS_KEY);
    purgeMap(PROFILE_CFG_TS_MAP_KEY);
    state.profiles = state.profiles.filter(x => x.nuvioProfileIndex == null);
    if (!state.profiles.some(x => x.id === state.activeId)) {
      state.activeId = state.profiles[0]?.id || null;
    }
    saveState(false);
  }

  function prepareWebNuvioAccountSwitch(newEmail) {
    const cleanNew = String(newEmail || "").trim().toLowerCase();
    const prev = String(localStorage.getItem(LAST_NUVIO_EMAIL_KEY) || "").trim().toLowerCase();
    if (cleanNew && prev && prev !== cleanNew) {
      clearWebNuvioAccountScopedLocalState();
    }
    if (cleanNew) localStorage.setItem(LAST_NUVIO_EMAIL_KEY, cleanNew);
  }

  let lastWebQuickConfigSyncAt = 0;
  async function syncWebProfileConfigsQuickIfNeeded() {
    if (!loadNuvioSession()) return;
    if (Date.now() - lastWebQuickConfigSyncAt < 25000) return;
    lastWebQuickConfigSyncAt = Date.now();
    await syncAllWebProfileConfigsWithNuvio();
  }

  async function syncAllWebProfileConfigsWithNuvio() {
    if (!loadNuvioSession()) return;
    const nuvioProfs = state.profiles.filter(p => p.nuvioProfileIndex != null);
    if (!nuvioProfs.length) return;
    const remoteMap = await nuvioPullAllPinceflixProfileConfigs(nuvioProfs.map(p => p.nuvioProfileIndex));
    for (const prof of nuvioProfs) {
      const idx = prof.nuvioProfileIndex;
      const remote = remoteMap.get(idx);
      const localTs = getWebProfileCfgTs(prof);
      const localTvTs = getProfileTvModeUpdatedAt(prof);
      const hasLocalCustom = Boolean(
        getProfileAvatarSrc(prof) ||
        isProfileTvMode(prof) ||
        isProfileKidsMode(prof) ||
        (prof.tmdbKey || "").trim() ||
        Object.keys(loadRatingsMapForProfile(prof)).length ||
        loadTvFavsForProfile(prof).length
      );
      if (remote) {
        const remoteTs = Number(remote.updatedAtMs) || 0;
        const remoteTvTs = Number(remote.tvModeUpdatedAtMs) || remoteTs;
        const remoteTvFlagNewer = typeof remote.isTvMode === "boolean" &&
          (remoteTvTs > localTvTs || (localTvTs === 0 && remote.isTvMode !== isProfileTvMode(prof)));
        if (remoteTs > localTs || localTs === 0 || remoteTvFlagNewer) {
          const needsBackfill = applyRemoteWebProfileConfig(prof, remote, { deferRender: true });
          if (needsBackfill || localTs > remoteTs) {
            const pushTs = Math.max(Date.now(), remoteTs + 1);
            setWebProfileCfgTs(prof, pushTs);
            nuvioPushPinceflixProfileConfig(idx, buildWebProfileConfigPayload(prof, pushTs)).catch(() => {});
          }
        } else if (localTs > remoteTs || localTvTs > remoteTvTs) {
          const pushTs = Math.max(localTs, localTvTs);
          nuvioPushPinceflixProfileConfig(idx, buildWebProfileConfigPayload(prof, pushTs)).catch(() => {});
        }
      } else if (localTs > 0 || localTvTs > 0 || hasLocalCustom) {
        const pushTs = Math.max(localTs, localTvTs) || Date.now();
        setWebProfileCfgTs(prof, pushTs);
        nuvioPushPinceflixProfileConfig(idx, buildWebProfileConfigPayload(prof, pushTs)).catch(() => {});
      }
    }
    updateActiveAvatarBtn();
    renderProfileScreen();
  }
  async function submitWebNuvioEmailLogin() {
    const email = (document.getElementById("input-nuvio-email")?.value || "").trim();
    const pass = document.getElementById("input-nuvio-pass")?.value || "";
    if (!email || !pass) { updateNuvioUi("Entrez votre e-mail et votre mot de passe Nuvio."); return; }
    updateNuvioUi("Connexion au compte Nuvio...");
    try {
      const r = await fetch(`${NUVIO_URL}/auth/v1/token?grant_type=password`, {
        method: "POST",
        headers: { "apikey": NUVIO_APIKEY, "Content-Type": "application/json" },
        body: JSON.stringify({ email, password: pass })
      });
      const d = await r.json();
      if (!r.ok || !d.access_token) throw new Error(d.error_description || d.msg || `HTTP ${r.status}`);
      document.getElementById("input-nuvio-pass").value = "";
      const signedEmail = d.user?.email || email;
      prepareWebNuvioAccountSwitch(signedEmail);
      saveNuvioSession({
        email: signedEmail,
        accessToken: d.access_token,
        refreshToken: d.refresh_token,
        expiresAt: Date.now() + Math.max(60, (d.expires_in || 3600) - 60) * 1000
      });
      await nuvioSyncAll(true);
      updateActiveAvatarBtn();
      if (state.profiles.length && !document.getElementById("app-shell").classList.contains("hidden")) {
        loadHome();
      }
    } catch (e) {
      updateNuvioUi(`❌ Connexion Nuvio échouée : ${e.message || e}`);
    }
  }
  document.getElementById("btn-nuvio-sync")?.addEventListener("click", async () => {
    await nuvioSyncAll(true);
    loadHome();
  });
  let nuvioQrPollTimer = null;
  let nuvioQrActivePollFn = null;
  function stopNuvioQrPolling() {
    if (nuvioQrPollTimer) { clearInterval(nuvioQrPollTimer); nuvioQrPollTimer = null; }
    nuvioQrActivePollFn = null;
  }
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "visible" && typeof nuvioQrActivePollFn === "function") {
      nuvioQrActivePollFn();
    }
  });
  window.addEventListener("focus", () => {
    if (typeof nuvioQrActivePollFn === "function") nuvioQrActivePollFn();
  });
  document.getElementById("btn-nuvio-qr")?.addEventListener("click", async () => {
    stopNuvioQrPolling();
    const qrBox = document.getElementById("nuvio-qr-box");
    const qrImg = document.getElementById("nuvio-qr-img");
    const qrCodeEl = document.getElementById("nuvio-qr-code");
    const qrLinkEl = document.getElementById("nuvio-qr-link");
    const qrHintEl = document.getElementById("nuvio-qr-hint");
    updateNuvioUi("Génération du QR Code Nuvio...");
    try {
      const sRes = await fetch(`${NUVIO_URL}/auth/v1/signup`, {
        method: "POST",
        headers: { "apikey": NUVIO_APIKEY, "Authorization": `Bearer ${NUVIO_APIKEY}`, "Content-Type": "application/json" },
        body: JSON.stringify({ data: {} })
      });
      const sData = await sRes.json();
      if (!sRes.ok || !sData.access_token) throw new Error(`HTTP ${sRes.status}`);
      const anonTok = sData.access_token;
      const nonce = (crypto.randomUUID ? crypto.randomUUID().replace(/-/g, "") : String(Date.now()) + Math.random().toString(16).slice(2));

      const dRes = await fetch(`${NUVIO_URL}/rest/v1/rpc/start_device_login_session`, {
        method: "POST",
        headers: { "apikey": NUVIO_APIKEY, "Authorization": `Bearer ${anonTok}`, "Content-Type": "application/json" },
        body: JSON.stringify({ p_device_nonce: nonce, p_redirect_base_url: "https://nuvio.tv/link", p_device_type: "tv", p_device_name: "Pinceflix Web" })
      });
      const rows = await dRes.json();
      const first = Array.isArray(rows) ? rows[0] : null;
      if (!dRes.ok || !first) throw new Error("Impossible de démarrer la session QR Nuvio");

      const completeUrl = first.verification_uri_complete || `https://nuvio.tv/link?code=${encodeURIComponent(first.user_code)}`;
      if (qrImg) qrImg.src = `https://api.qrserver.com/v1/create-qr-code/?size=220x220&margin=6&data=${encodeURIComponent(completeUrl)}`;
      if (qrCodeEl) qrCodeEl.textContent = first.user_code;
      if (qrLinkEl) qrLinkEl.href = completeUrl;
      if (qrHintEl) qrHintEl.textContent = `Scannez le QR code ou cliquez le bouton ci-dessus (${first.verification_uri}), autorisez Pinceflix puis revenez ici…`;
      if (qrBox) qrBox.classList.remove("hidden");
      updateNuvioUi(`QR Code prêt (${first.user_code}) — en attente d'autorisation sur Nuvio...`);

      let ticks = 0;
      let pollBusy = false;
      const pollOnce = async () => {
        if (pollBusy || !nuvioQrPollTimer) return;
        pollBusy = true;
        ticks += 1;
        if (ticks > 160) { stopNuvioQrPolling(); updateNuvioUi("QR Code expiré. Cliquez à nouveau pour en générer un neuf."); pollBusy = false; return; }
        try {
          const pRes = await fetch(`${NUVIO_URL}/rest/v1/rpc/poll_tv_login_session`, {
            method: "POST",
            headers: { "apikey": NUVIO_APIKEY, "Authorization": `Bearer ${anonTok}`, "Content-Type": "application/json" },
            body: JSON.stringify({ p_code: first.device_code, p_device_nonce: nonce })
          });
          const pRows = await pRes.json();
          const st = String(pRows?.[0]?.status || "pending").toLowerCase();
          if (st === "approved") {
            stopNuvioQrPolling();
            updateNuvioUi("Autorisation reçue ! Connexion au compte Nuvio...");
            const exRes = await fetch(`${NUVIO_URL}/functions/v1/tv-logins-exchange`, {
              method: "POST",
              headers: { "apikey": NUVIO_APIKEY, "Authorization": `Bearer ${anonTok}`, "Content-Type": "application/json" },
              body: JSON.stringify({ code: first.device_code, device_nonce: nonce })
            });
            const ex = await exRes.json();
            if (!exRes.ok || !ex.access_token) throw new Error("Échec de l'échange de session Nuvio");
            let email = "Compte Nuvio";
            try {
              const uRes = await fetch(`${NUVIO_URL}/auth/v1/user`, {
                headers: { "apikey": NUVIO_APIKEY, "Authorization": `Bearer ${ex.access_token}` }
              });
              if (uRes.ok) { const u = await uRes.json(); if (u?.email) email = u.email; }
            } catch {}
            prepareWebNuvioAccountSwitch(email);
            saveNuvioSession({
              email,
              accessToken: ex.access_token,
              refreshToken: ex.refresh_token,
              expiresAt: Date.now() + Math.max(60, (ex.expires_in || 3600) - 60) * 1000
            });
            if (qrBox) qrBox.classList.add("hidden");
            await nuvioSyncAll(true);
            updateActiveAvatarBtn();
            if (state.profiles.length) {
              showProfileScreen(false);
            }
          } else if (st === "expired" || st === "denied" || st === "cancelled") {
            stopNuvioQrPolling();
            updateNuvioUi("QR Code expiré ou refusé. Cliquez pour en générer un nouveau.");
          }
        } catch {}
        pollBusy = false;
      };
      nuvioQrActivePollFn = pollOnce;
      const everyMs = Math.max(2500, (first.poll_interval_seconds || 3) * 1000);
      nuvioQrPollTimer = setInterval(pollOnce, everyMs);
    } catch (e) {
      updateNuvioUi(`❌ Erreur QR Code Nuvio : ${e.message || e}`);
    }
  });
  document.getElementById("btn-nuvio-logout")?.addEventListener("click", () => {
    stopNuvioQrPolling();
    saveNuvioSession(null);
    clearWebNuvioAccountScopedLocalState();
    localStorage.removeItem(LAST_NUVIO_EMAIL_KEY);
    updateNuvioUi("Déconnecté du compte Nuvio.");
    renderProfileScreen();
  });
  document.getElementById("nuvio-login-fields")?.addEventListener("submit", (ev) => {
    ev.preventDefault();
    submitWebNuvioEmailLogin();
  });
  document.getElementById("tab-nuvio-mode-qr")?.addEventListener("click", () => {
    setWebNuvioAuthMode("qr");
  });
  document.getElementById("tab-nuvio-mode-email")?.addEventListener("click", () => {
    setWebNuvioAuthMode("email");
    setTimeout(() => document.getElementById("input-nuvio-email")?.focus(), 40);
  });
  document.getElementById("btn-nuvio-switch-email")?.addEventListener("click", () => {
    setWebNuvioAuthMode("email");
    setTimeout(() => document.getElementById("input-nuvio-email")?.focus(), 40);
  });
  document.getElementById("btn-nuvio-switch-qr")?.addEventListener("click", () => {
    setWebNuvioAuthMode("qr");
    document.getElementById("btn-nuvio-qr")?.click();
  });
  document.getElementById("btn-profile-nuvio")?.addEventListener("click", () => {
    profileScreen.classList.add("hidden");
    appShell.classList.remove("hidden");
    switchTab("settings");
    openSettingsCategory("accounts");
    setWebNuvioAuthMode("qr");
    updateNuvioUi();
    setTimeout(() => {
      document.getElementById("nuvio-sync-status")?.scrollIntoView({ behavior: "smooth", block: "center" });
    }, 60);
    if (!loadNuvioSession()) {
      document.getElementById("btn-nuvio-qr")?.click();
    }
  });
  document.getElementById("btn-profile-nuvio-email")?.addEventListener("click", () => {
    profileScreen.classList.add("hidden");
    appShell.classList.remove("hidden");
    switchTab("settings");
    openSettingsCategory("accounts");
    setWebNuvioAuthMode("email");
    updateNuvioUi();
    setTimeout(() => {
      document.getElementById("input-nuvio-email")?.scrollIntoView({ behavior: "smooth", block: "center" });
      document.getElementById("input-nuvio-email")?.focus();
    }, 80);
  });

  // ==================== LIAISON QR CODE & SYNCHRO TRAKT + SIMKL ====================
  const TRAKT_AUTH_BASE = "https://auth.trakt.tv";
  const TRAKT_API_BASE = "https://api.trakt.tv";
  const SIMKL_API_BASE = "https://api.simkl.com";
  const TRACKER_CREDS_KEY = "pinceflix_tracker_creds_web_v1";
  const TRAKT_SESSION_KEY = "pinceflix_trakt_session_web_v1";
  const SIMKL_SESSION_KEY = "pinceflix_simkl_session_web_v1";

  function loadTrackerCreds() {
    try { return Object.assign({ traktId: "", traktSecret: "", simklId: "" }, JSON.parse(localStorage.getItem(TRACKER_CREDS_KEY) || "{}")); }
    catch { return { traktId: "", traktSecret: "", simklId: "" }; }
  }
  function saveTrackerCreds(c) {
    localStorage.setItem(TRACKER_CREDS_KEY, JSON.stringify(c));
    if (loadNuvioSession()) {
      const rows = [];
      if (c.traktId && c.traktSecret) rows.push({ provider: "trakt", credential_json: { client_id: c.traktId, client_secret: c.traktSecret } });
      if (c.simklId) rows.push({ provider: "simkl", credential_json: { client_id: c.simklId } });
      if (rows.length) {
        const profIdx = activeProfile()?.nuvioProfileIndex || 1;
        nuvioRpc("sync_push_provider_credentials", { p_profile_id: profIdx, p_rows: rows }).catch(() => {});
      }
    }
  }
  function loadTraktSession() { try { return JSON.parse(localStorage.getItem(TRAKT_SESSION_KEY) || "null"); } catch { return null; } }
  function saveTraktSession(s) { if (s) localStorage.setItem(TRAKT_SESSION_KEY, JSON.stringify(s)); else localStorage.removeItem(TRAKT_SESSION_KEY); }
  function loadSimklSession() { try { return JSON.parse(localStorage.getItem(SIMKL_SESSION_KEY) || "null"); } catch { return null; } }
  function saveSimklSession(s) { if (s) localStorage.setItem(SIMKL_SESSION_KEY, JSON.stringify(s)); else localStorage.removeItem(SIMKL_SESSION_KEY); }

  function buildTrackerIds(rawId) {
    const clean = String(rawId || "").trim();
    if (clean.startsWith("tt")) return { imdb: clean.split(":")[0] };
    if (clean.toLowerCase().startsWith("tmdb:")) { const n = parseInt(clean.slice(5).split(":")[0], 10); if (n > 0) return { tmdb: n }; }
    if (clean.toLowerCase().startsWith("kitsu:")) { const n = parseInt(clean.slice(6).split(":")[0], 10); if (n > 0) return { kitsu: n }; }
    if (clean.toLowerCase().startsWith("mal:")) { const n = parseInt(clean.slice(4).split(":")[0], 10); if (n > 0) return { mal: n }; }
    return null;
  }
  function extractTrackerContentId(ids) {
    if (!ids) return null;
    if (ids.imdb && String(ids.imdb).startsWith("tt")) return String(ids.imdb);
    if (ids.tmdb) return `tmdb:${ids.tmdb}`;
    if (ids.kitsu) return `kitsu:${ids.kitsu}`;
    if (ids.mal) return `mal:${ids.mal}`;
    return null;
  }
  function parseEpSE(epId) {
    const parts = String(epId || "").split(":");
    if (parts.length >= 3) {
      const s = parseInt(parts[parts.length - 2], 10), e = parseInt(parts[parts.length - 1], 10);
      if (Number.isFinite(s) && Number.isFinite(e)) return { season: s, episode: e };
    }
    return null;
  }

  function updateTrackersUi(traktMsg, simklMsg) {
    const creds = loadTrackerCreds();
    const inTid = document.getElementById("input-trakt-id");
    const inTsec = document.getElementById("input-trakt-secret");
    const inSid = document.getElementById("input-simkl-id");
    if (inTid && !inTid.value && creds.traktId) inTid.value = creds.traktId;
    if (inTsec && !inTsec.value && creds.traktSecret) inTsec.value = creds.traktSecret;
    if (inSid && !inSid.value && creds.simklId) inSid.value = creds.simklId;

    const ts = loadTraktSession();
    const tSt = document.getElementById("trakt-sync-status");
    const tCred = document.getElementById("trakt-cred-fields");
    const tQr = document.getElementById("trakt-qr-box");
    const tBtnQr = document.getElementById("btn-trakt-qr");
    const tBtnSync = document.getElementById("btn-trakt-sync");
    const tBtnOut = document.getElementById("btn-trakt-logout");
    if (ts) {
      if (tCred) tCred.classList.add("hidden");
      if (tQr) tQr.classList.add("hidden");
      if (tBtnQr) tBtnQr.classList.add("hidden");
      if (tBtnSync) tBtnSync.classList.remove("hidden");
      if (tBtnOut) tBtnOut.classList.remove("hidden");
      if (tSt) tSt.textContent = traktMsg || `✅ Connecté à Trakt (@${ts.username}) — suivi multi-appareils actif.`;
    } else {
      if (tCred) tCred.classList.remove("hidden");
      if (tBtnQr) tBtnQr.classList.remove("hidden");
      if (tBtnSync) tBtnSync.classList.add("hidden");
      if (tBtnOut) tBtnOut.classList.add("hidden");
      if (tSt && traktMsg) tSt.textContent = traktMsg;
    }

    const ss = loadSimklSession();
    const sSt = document.getElementById("simkl-sync-status");
    const sCred = document.getElementById("simkl-cred-fields");
    const sQr = document.getElementById("simkl-qr-box");
    const sBtnQr = document.getElementById("btn-simkl-qr");
    const sBtnSync = document.getElementById("btn-simkl-sync");
    const sBtnOut = document.getElementById("btn-simkl-logout");
    if (ss) {
      if (sCred) sCred.classList.add("hidden");
      if (sQr) sQr.classList.add("hidden");
      if (sBtnQr) sBtnQr.classList.add("hidden");
      if (sBtnSync) sBtnSync.classList.remove("hidden");
      if (sBtnOut) sBtnOut.classList.remove("hidden");
      if (sSt) sSt.textContent = simklMsg || `✅ Connecté à Simkl (@${ss.username}) — films, séries & animés synchronisés.`;
    } else {
      if (sCred) sCred.classList.remove("hidden");
      if (sBtnQr) sBtnQr.classList.remove("hidden");
      if (sBtnSync) sBtnSync.classList.add("hidden");
      if (sBtnOut) sBtnOut.classList.add("hidden");
      if (sSt && simklMsg) sSt.textContent = simklMsg;
    }
    if (typeof refreshSettingsStatusPills === "function") refreshSettingsStatusPills();
  }

  async function pullTrackerCredsFromNuvio() {
    if (!loadNuvioSession()) return;
    try {
      const profIdx = activeProfile()?.nuvioProfileIndex || 1;
      const rows = (await nuvioRpc("sync_pull_provider_credentials", { p_profile_id: profIdx })) || [];
      const creds = loadTrackerCreds();
      let changed = false;
      for (const r of rows) {
        const prov = String(r.provider || "").toLowerCase();
        const cj = typeof r.credential_json === "string" ? JSON.parse(r.credential_json) : (r.credential_json || {});
        if (prov === "trakt") {
          if (!creds.traktId && cj.client_id) { creds.traktId = cj.client_id; changed = true; }
          if (!creds.traktSecret && cj.client_secret) { creds.traktSecret = cj.client_secret; changed = true; }
        } else if (prov === "simkl") {
          if (!creds.simklId && cj.client_id) { creds.simklId = cj.client_id; changed = true; }
        }
      }
      if (changed) {
        localStorage.setItem(TRACKER_CREDS_KEY, JSON.stringify(creds));
        updateTrackersUi();
      }
    } catch {}
  }

  async function trackerScrobble(action, pos, dur) {
    if (!state.currentPreview || !Number.isFinite(dur) || dur < 30) return;
    const ids = buildTrackerIds(state.currentPreview.id);
    if (!ids) return;
    const pct = Math.max(0, Math.min(100, Math.round(((pos || 0) / dur) * 1000) / 10));
    const se = parseEpSE(state.currentEpisodeId);
    const creds = loadTrackerCreds();

    const ts = loadTraktSession();
    if (ts?.accessToken && creds.traktId) {
      const body = { progress: pct, app_version: APP_VERSION };
      if (se && state.currentPreview.type !== "movie") {
        body.show = { title: state.currentPreview.name, ids };
        body.episode = { season: se.season, number: se.episode };
      } else {
        body.movie = { title: state.currentPreview.name, ids };
      }
      fetch(`${TRAKT_API_BASE}/scrobble/${action}`, {
        method: "POST",
        headers: { "Content-Type": "application/json", "trakt-api-version": "2", "trakt-api-key": creds.traktId, "Authorization": `Bearer ${ts.accessToken}` },
        body: JSON.stringify(body)
      }).catch(() => {});
    }

    const ss = loadSimklSession();
    if (ss?.accessToken && creds.simklId) {
      const body = { progress: pct };
      if (se && state.currentPreview.type !== "movie") {
        body.show = { title: state.currentPreview.name, ids };
        body.episode = { season: se.season, episode: se.episode };
      } else {
        body.movie = { title: state.currentPreview.name, ids };
      }
      fetch(`${SIMKL_API_BASE}/scrobble/${action}?client_id=${encodeURIComponent(creds.simklId)}&app-name=pinceflix&app-version=${APP_VERSION}`, {
        method: "POST",
        headers: { "Content-Type": "application/json", "simkl-api-key": creds.simklId, "Authorization": `Bearer ${ss.accessToken}` },
        body: JSON.stringify(body)
      }).catch(() => {});
    }
  }

  async function trackerPushWatchlist(item, removed) {
    const ids = buildTrackerIds(item?.id);
    if (!ids) return;
    const creds = loadTrackerCreds();
    const key = item.type === "movie" ? "movies" : "shows";
    const ts = loadTraktSession();
    if (ts?.accessToken && creds.traktId) {
      fetch(`${TRAKT_API_BASE}/sync/watchlist${removed ? "/remove" : ""}`, {
        method: "POST",
        headers: { "Content-Type": "application/json", "trakt-api-version": "2", "trakt-api-key": creds.traktId, "Authorization": `Bearer ${ts.accessToken}` },
        body: JSON.stringify({ [key]: [{ title: item.name, ids }] })
      }).catch(() => {});
    }
    const ss = loadSimklSession();
    if (!removed && ss?.accessToken && creds.simklId) {
      fetch(`${SIMKL_API_BASE}/sync/add-to-list?client_id=${encodeURIComponent(creds.simklId)}&app-name=pinceflix&app-version=${APP_VERSION}`, {
        method: "POST",
        headers: { "Content-Type": "application/json", "simkl-api-key": creds.simklId, "Authorization": `Bearer ${ss.accessToken}` },
        body: JSON.stringify({ [key]: [{ to: "plantowatch", title: item.name, ids }] })
      }).catch(() => {});
    }
  }

  async function mergeTrackerPlayback(items) {
    if (!items.length) return;
    let changed = false;
    const base = activeProfile() ? baseUrl(activeProfile().manifestUrl) : "";
    for (const p of items.slice(0, 20)) {
      const key = `${p.type}:${p.id}`;
      const existing = state.history.find(h => h.key === key);
      if (existing && (existing.updatedAt || 0) >= p.updatedAt) continue;
      const dur = existing?.duration || (p.type === "movie" ? 6600 : 1800);
      const pos = Math.max(15, (p.progress / 100) * dur);
      let meta = existing?.item || await resolveHistoryMeta(p.type, p.id, base);
      meta = meta || { id: p.id, type: p.type, name: p.title || p.id };
      const epId = (p.type !== "movie" && p.season != null && p.episode != null) ? `${p.id}:${p.season}:${p.episode}` : null;
      const epTitle = (p.season != null && p.episode != null) ? `S${String(p.season).padStart(2, "0")}E${String(p.episode).padStart(2, "0")}` : null;
      state.history = [{ key, item: meta, episodeId: epId, episodeTitle: epTitle, position: pos, duration: dur, updatedAt: p.updatedAt }, ...state.history.filter(h => h.key !== key)].slice(0, 20);
      changed = true;
    }
    if (changed) {
      state.history.sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
      saveState();
      upsertContinueWatchingRow();
    }
  }

  async function syncTraktNow() {
    const ts = loadTraktSession();
    const creds = loadTrackerCreds();
    if (!ts?.accessToken || !creds.traktId) return;
    try {
      const r = await fetch(`${TRAKT_API_BASE}/sync/playback?limit=30`, {
        headers: { "trakt-api-version": "2", "trakt-api-key": creds.traktId, "Authorization": `Bearer ${ts.accessToken}` }
      });
      if (!r.ok) throw new Error(`HTTP ${r.status}`);
      const arr = await r.json();
      const items = [];
      for (const row of (arr || [])) {
        const pct = Number(row.progress || 0);
        if (pct < 1 || pct >= 94) continue;
        const tsMs = Date.parse(row.paused_at || "") || Date.now();
        if (row.type === "movie" && row.movie) {
          const cid = extractTrackerContentId(row.movie.ids);
          if (cid) items.push({ id: cid, type: "movie", title: row.movie.title, progress: pct, updatedAt: tsMs });
        } else if (row.type === "episode" && row.show && row.episode) {
          const cid = extractTrackerContentId(row.show.ids);
          if (cid) items.push({ id: cid, type: "series", title: row.show.title, season: row.episode.season, episode: row.episode.number, progress: pct, updatedAt: tsMs });
        }
      }
      await mergeTrackerPlayback(items);
      const nowTxt = new Date().toLocaleTimeString("fr-FR", { hour: "2-digit", minute: "2-digit" });
      updateTrackersUi(`✅ Synchronisé avec Trakt (@${ts.username} • ${items.length} en cours • ${nowTxt})`, null);
    } catch (e) {
      updateTrackersUi(`⚠️ Synchro Trakt : ${e.message || e}`, null);
    }
  }

  async function syncSimklNow() {
    const ss = loadSimklSession();
    const creds = loadTrackerCreds();
    if (!ss?.accessToken || !creds.simklId) return;
    try {
      const r = await fetch(`${SIMKL_API_BASE}/sync/playback?client_id=${encodeURIComponent(creds.simklId)}&app-name=pinceflix&app-version=${APP_VERSION}`, {
        headers: { "simkl-api-key": creds.simklId, "Authorization": `Bearer ${ss.accessToken}` }
      });
      if (!r.ok) throw new Error(`HTTP ${r.status}`);
      const arr = await r.json();
      const items = [];
      for (const row of (arr || [])) {
        const pct = Number(row.progress || 0);
        if (pct < 1 || pct >= 94) continue;
        const tsMs = Date.parse(row.paused_at || "") || Date.now();
        if (row.type === "movie" && row.movie) {
          const cid = extractTrackerContentId(row.movie.ids);
          if (cid) items.push({ id: cid, type: "movie", title: row.movie.title, progress: pct, updatedAt: tsMs });
        } else if ((row.show || row.anime) && row.episode) {
          const sh = row.show || row.anime;
          const cid = extractTrackerContentId(sh.ids);
          if (cid) items.push({ id: cid, type: "series", title: sh.title, season: row.episode.season || 1, episode: row.episode.episode || row.episode.number, progress: pct, updatedAt: tsMs });
        }
      }
      await mergeTrackerPlayback(items);
      const nowTxt = new Date().toLocaleTimeString("fr-FR", { hour: "2-digit", minute: "2-digit" });
      updateTrackersUi(null, `✅ Synchronisé avec Simkl (@${ss.username} • ${items.length} en cours • ${nowTxt})`);
    } catch (e) {
      updateTrackersUi(null, `⚠️ Synchro Simkl : ${e.message || e}`);
    }
  }

  let traktQrTimer = null, simklQrTimer = null;
  function stopTraktQr() { if (traktQrTimer) { clearInterval(traktQrTimer); traktQrTimer = null; } }
  function stopSimklQr() { if (simklQrTimer) { clearInterval(simklQrTimer); simklQrTimer = null; } }

  document.getElementById("btn-trakt-qr")?.addEventListener("click", async () => {
    stopTraktQr();
    const cid = (document.getElementById("input-trakt-id")?.value || "").trim();
    const csec = (document.getElementById("input-trakt-secret")?.value || "").trim();
    if (!cid || !csec) { updateTrackersUi("Renseignez votre Trakt Client ID et Client Secret (trakt.tv/oauth/applications).", null); return; }
    const creds = loadTrackerCreds();
    creds.traktId = cid; creds.traktSecret = csec;
    saveTrackerCreds(creds);
    updateTrackersUi("Génération du QR Code Trakt...", null);
    try {
      const r = await fetch(`${TRAKT_AUTH_BASE}/oauth/device/code`, {
        method: "POST",
        headers: { "Content-Type": "application/json", "trakt-api-version": "2", "trakt-api-key": cid },
        body: JSON.stringify({ client_id: cid })
      });
      const d = await r.json();
      if (!r.ok || !d.device_code || !d.user_code) throw new Error(`HTTP ${r.status}`);
      const verUrl = d.verification_url || "https://trakt.tv/activate";
      const qrUrl = `${verUrl}${verUrl.includes("?") ? "&" : "?"}code=${encodeURIComponent(d.user_code)}`;
      document.getElementById("trakt-qr-img").src = `https://api.qrserver.com/v1/create-qr-code/?size=220x220&margin=6&data=${encodeURIComponent(qrUrl)}`;
      document.getElementById("trakt-qr-code").textContent = d.user_code;
      document.getElementById("trakt-qr-link").href = qrUrl;
      document.getElementById("trakt-qr-box").classList.remove("hidden");
      updateTrackersUi(`QR Code Trakt prêt (${d.user_code}) — en attente d'autorisation...`, null);

      let ticks = 0;
      const everyMs = Math.max(4000, (d.interval || 5) * 1000);
      traktQrTimer = setInterval(async () => {
        ticks += 1;
        if (ticks > 120) { stopTraktQr(); updateTrackersUi("QR Code Trakt expiré.", null); return; }
        try {
          const pr = await fetch(`${TRAKT_AUTH_BASE}/oauth/device/token`, {
            method: "POST",
            headers: { "Content-Type": "application/json", "trakt-api-version": "2", "trakt-api-key": cid },
            body: JSON.stringify({ code: d.device_code, client_id: cid, client_secret: csec })
          });
          if (pr.ok) {
            stopTraktQr();
            const td = await pr.json();
            let username = "Compte Trakt";
            try {
              const ur = await fetch(`${TRAKT_API_BASE}/users/settings`, {
                headers: { "trakt-api-version": "2", "trakt-api-key": cid, "Authorization": `Bearer ${td.access_token}` }
              });
              if (ur.ok) { const u = await ur.json(); username = u?.user?.username || u?.user?.name || username; }
            } catch {}
            saveTraktSession({ accessToken: td.access_token, refreshToken: td.refresh_token || "", username });
            updateTrackersUi(`✅ Connecté à Trakt (@${username}) !`, null);
            syncTraktNow();
          } else if (pr.status === 410 || pr.status === 418) {
            stopTraktQr();
            updateTrackersUi("Code Trakt expiré ou refusé.", null);
          }
        } catch {}
      }, everyMs);
    } catch (e) {
      updateTrackersUi(`❌ Erreur Trakt : ${e.message || e}`, null);
    }
  });
  document.getElementById("btn-trakt-sync")?.addEventListener("click", () => syncTraktNow());
  document.getElementById("btn-trakt-logout")?.addEventListener("click", () => { stopTraktQr(); saveTraktSession(null); updateTrackersUi("Déconnecté de Trakt.", null); });

  document.getElementById("btn-simkl-qr")?.addEventListener("click", async () => {
    stopSimklQr();
    const sid = (document.getElementById("input-simkl-id")?.value || "").trim();
    if (!sid) { updateTrackersUi(null, "Renseignez votre Simkl Client ID (simkl.com/settings/developer)."); return; }
    const creds = loadTrackerCreds();
    creds.simklId = sid;
    saveTrackerCreds(creds);
    updateTrackersUi(null, "Génération du QR Code Simkl (OAuth 2.0)...");
    try {
      let isV2 = false;
      let d = null;
      // 1) Flux officiel Simkl OAuth 2.0 Device Flow (RFC 8628 — apps Simkl 2025/2026)
      try {
        const v2Body = new URLSearchParams({ client_id: sid, scope: "media:read media:write" }).toString();
        const r2 = await fetch(`${SIMKL_API_BASE}/oauth2/device`, {
          method: "POST",
          headers: { "Content-Type": "application/x-www-form-urlencoded", "Accept": "application/json" },
          body: v2Body
        });
        if (r2.ok) {
          const j2 = await r2.json();
          if (j2 && j2.user_code) { d = j2; isV2 = true; }
        }
      } catch {}
      // 2) Repli automatique vers Simkl PIN V1 si ancien Client ID
      if (!d) {
        const r = await fetch(`${SIMKL_API_BASE}/oauth/pin?client_id=${encodeURIComponent(sid)}&redirect=urn:ietf:wg:oauth:2.0:oob&app-name=pinceflix&app-version=${APP_VERSION}`);
        const j1 = await r.json();
        if (!r.ok || !j1.user_code) throw new Error(`HTTP ${r.status} (vérifiez votre Client ID sur simkl.com/settings/developer)`);
        d = j1;
      }
      const verUrl = d.verification_uri || d.verification_url || "https://simkl.com/pin";
      const qrUrl = d.verification_uri_complete || `${verUrl}${verUrl.includes("?") ? "&" : "?"}code=${encodeURIComponent(d.user_code)}`;
      document.getElementById("simkl-qr-img").src = `https://api.qrserver.com/v1/create-qr-code/?size=220x220&margin=6&data=${encodeURIComponent(qrUrl)}`;
      document.getElementById("simkl-qr-code").textContent = d.user_code;
      document.getElementById("simkl-qr-link").href = qrUrl;
      document.getElementById("simkl-qr-box").classList.remove("hidden");
      updateTrackersUi(null, `QR Code Simkl prêt (${d.user_code}) — en attente d'autorisation...`);

      let ticks = 0;
      const everyMs = Math.max(5000, (d.interval || 5) * 1000);
      simklQrTimer = setInterval(async () => {
        ticks += 1;
        if (ticks > 150) { stopSimklQr(); updateTrackersUi(null, "QR Code Simkl expiré."); return; }
        try {
          let accessToken = null;
          let refreshToken = null;
          if (isV2) {
            const pBody = new URLSearchParams({
              grant_type: "urn:ietf:params:oauth:grant-type:device_code",
              client_id: sid,
              device_code: d.device_code || d.user_code
            }).toString();
            const pr = await fetch(`${SIMKL_API_BASE}/oauth2/token`, {
              method: "POST",
              headers: { "Content-Type": "application/x-www-form-urlencoded", "Accept": "application/json" },
              body: pBody
            });
            const pd = await pr.json().catch(() => ({}));
            if (pr.ok && pd.access_token) {
              accessToken = pd.access_token;
              refreshToken = pd.refresh_token || null;
            } else if (pd.error === "expired_token" || pd.error === "access_denied") {
              stopSimklQr();
              updateTrackersUi(null, "Autorisation Simkl expirée ou refusée.");
              return;
            }
          } else {
            const pr = await fetch(`${SIMKL_API_BASE}/oauth/pin/${encodeURIComponent(d.user_code)}?client_id=${encodeURIComponent(sid)}&app-name=pinceflix&app-version=${APP_VERSION}`);
            const pd = await pr.json().catch(() => ({}));
            if (String(pd.result || "").toUpperCase() === "OK" && pd.access_token) {
              accessToken = pd.access_token;
            }
          }
          if (accessToken) {
            stopSimklQr();
            let username = "Compte Simkl";
            try {
              const ur = await fetch(`${SIMKL_API_BASE}/users/settings?client_id=${encodeURIComponent(sid)}&app-name=pinceflix&app-version=${APP_VERSION}`, {
                method: "POST",
                headers: { "simkl-api-key": sid, "Authorization": `Bearer ${accessToken}`, "Content-Type": "application/json", "Accept": "application/json" },
                body: "{}"
              });
              if (ur.ok) { const u = await ur.json(); username = u?.user?.name || username; }
            } catch {}
            saveSimklSession({ accessToken, refreshToken, username });
            updateTrackersUi(null, `✅ Connecté à Simkl (@${username}) !`);
            syncSimklNow();
          }
        } catch {}
      }, everyMs);
    } catch (e) {
      updateTrackersUi(null, `❌ Erreur Simkl : ${e.message || e}`);
    }
  });
  document.getElementById("btn-simkl-sync")?.addEventListener("click", () => syncSimklNow());
  document.getElementById("btn-simkl-logout")?.addEventListener("click", () => { stopSimklQr(); saveSimklSession(null); updateTrackersUi(null, "Déconnecté de Simkl."); });

  // ==================== J'AIME / J'AIME PAS, SKIP INTRO/OUTRO & FIN NETFLIX (v3.10.0) ====================
  const RATINGS_KEY_BASE = "pinceflix_ratings_web_v1";
  function ratingsKeyForProfile(prof = activeProfile()) {
    const pid = prof?.id || state.activeId;
    return pid ? `${RATINGS_KEY_BASE}_${pid}` : RATINGS_KEY_BASE;
  }
  function loadRatingsMapForProfile(prof = activeProfile()) {
    try { return JSON.parse(localStorage.getItem(ratingsKeyForProfile(prof)) || "{}"); } catch { return {}; }
  }
  function saveRatingsMapForProfile(map, prof = activeProfile()) {
    try { localStorage.setItem(ratingsKeyForProfile(prof), JSON.stringify(map || {})); } catch {}
  }
  function loadRatingsMap() { return loadRatingsMapForProfile(activeProfile()); }
  function saveRatingsMap(map) {
    saveRatingsMapForProfile(map, activeProfile());
    const p = activeProfile();
    if (p) schedulePushWebProfileConfig(p, false);
  }
  function getItemRating(item) {
    if (!item) return null;
    const map = loadRatingsMap();
    const direct = map[`${item.type}:${item.id}`]?.rating;
    if (direct) return direct;
    const baseId = canonicalBaseMediaId(item.id);
    const fam = item.type === "movie" ? "movie" : "series";
    const norm = looksLikeRawMediaId(item.name) ? "" : normalizeTitleKey(item.name);
    for (const r of Object.values(map)) {
      if (!r) continue;
      if ((r.type === "movie" ? "movie" : "series") !== fam) continue;
      if ((baseId && canonicalBaseMediaId(r.id) === baseId) || (norm && !looksLikeRawMediaId(r.name) && normalizeTitleKey(r.name) === norm)) {
        return r.rating || null;
      }
    }
    return null;
  }
  function isDislikedItem(item) { return getItemRating(item) === "disliked"; }
  function setItemRating(item, newRating) {
    if (!item) return null;
    const key = `${item.type}:${item.id}`;
    const map = loadRatingsMap();
    if (map[key]?.rating === newRating) {
      delete map[key];
      saveRatingsMap(map);
      refreshWebRecommendedRow();
      refreshAllPosterBadges();
      return null;
    }
    const genres = translateGenres(item.genres || []).map(g => String(g).trim().toLowerCase()).filter(Boolean);
    map[key] = { key, id: item.id, type: item.type, name: item.name || item.id, genres, rating: newRating, updatedAt: Date.now() };
    saveRatingsMap(map);
    refreshWebRecommendedRow();
    refreshAllPosterBadges();
    return newRating;
  }
  function computeGenreWeights() {
    const w = {};
    const add = (genres, d) => { for (const g of translateGenres(genres || [])) { const k = String(g).trim().toLowerCase(); if (k) w[k] = (w[k] || 0) + d; } };
    for (const r of Object.values(loadRatingsMap())) add(r.genres, r.rating === "liked" ? 3.5 : -4.0);
    for (const f of state.favs) add(f.genres, 1.5);
    for (const h of state.history) add(h.item?.genres, 1.0);
    return w;
  }
  function computeTasteScore(item, weights) {
    const r = getItemRating(item);
    if (r === "disliked") return -1000;
    if (r === "liked") return 20;
    let sc = 0;
    for (const g of translateGenres(item.genres || [])) sc += (weights[String(g).trim().toLowerCase()] || 0);
    const num = parseFloat(item.imdbRating || "0");
    if (Number.isFinite(num) && num > 0) sc += (num - 6.0) * 0.7;
    return sc;
  }
  async function fetchWebRecommendations(item) {
    if (!item) return [];
    const isMovie = item.type === "movie";
    const ep = isMovie ? "movie" : "tv";
    const mType = isMovie ? "movie" : "series";
    const key = (activeProfile()?.tmdbKey || "").trim();
    const seedNorm = normalizeTitleKey(item.name || "");
    const seedBase = canonicalBaseMediaId(item.id);
    const out = [];
    const seenKeys = new Set([`${item.type}:${item.id}`]);
    const seenTitles = new Set(seedNorm ? [seedNorm] : []);
    const addUnique = (m) => {
      if (!m || !(m.poster || m.background) || isDislikedItem(m)) return;
      if (canonicalBaseMediaId(m.id) === seedBase) return;
      const nt = normalizeTitleKey(m.name || "");
      if (nt && seenTitles.has(nt)) return;
      const k = `${m.type}:${m.id}`;
      if (seenKeys.has(k)) return;
      seenKeys.add(k);
      if (nt) seenTitles.add(nt);
      out.push(m);
    };
    if (key) {
      let tid = null;
      if (String(item.id).toLowerCase().startsWith("tmdb:")) tid = parseInt(String(item.id).slice(5), 10);
      else if (String(item.id).startsWith("tt")) {
        try {
          const fd = await fetchJson(`https://api.themoviedb.org/3/find/${encodeURIComponent(item.id)}?api_key=${encodeURIComponent(key)}&external_source=imdb_id&language=fr-FR`);
          tid = (isMovie ? fd.movie_results?.[0]?.id : fd.tv_results?.[0]?.id) || null;
        } catch {}
      }
      if (!tid && item.name) {
        try {
          const sd = await fetchJson(`https://api.themoviedb.org/3/search/${ep}?api_key=${encodeURIComponent(key)}&language=fr-FR&query=${encodeURIComponent(item.name)}&page=1`);
          tid = sd?.results?.[0]?.id || null;
        } catch {}
      }
      if (tid) {
        const sagaPromise = isMovie ? (async () => {
          try {
            const det = await fetchJson(`https://api.themoviedb.org/3/movie/${tid}?api_key=${encodeURIComponent(key)}&language=fr-FR`);
            const cid = det?.belongs_to_collection?.id;
            if (!cid) return [];
            const coll = await fetchJson(`https://api.themoviedb.org/3/collection/${cid}?api_key=${encodeURIComponent(key)}&language=fr-FR`);
            return (coll?.parts || []).filter(p => p && p.id !== tid).map(p => tmdbResultToMeta(p, "movie", ""));
          } catch { return []; }
        })() : Promise.resolve([]);
        const [sagaRes, r1, r2] = await Promise.allSettled([
          sagaPromise,
          fetchJson(`https://api.themoviedb.org/3/${ep}/${tid}/recommendations?api_key=${encodeURIComponent(key)}&language=fr-FR&page=1`),
          fetchJson(`https://api.themoviedb.org/3/${ep}/${tid}/similar?api_key=${encodeURIComponent(key)}&language=fr-FR&page=1`)
        ]);
        if (sagaRes.status === "fulfilled") (sagaRes.value || []).forEach(addUnique);
        for (const res of [r1, r2]) {
          if (res.status !== "fulfilled") continue;
          for (const raw of (res.value?.results || [])) {
            addUnique(tmdbResultToMeta(raw, mType, ""));
          }
        }
      }
    }
    if (out.length < 10) {
      const seedTokens = new Set(String(item.name || "").toLowerCase().split(/[^a-z0-9\u00C0-\u024F]+/).filter(w => w.length >= 3));
      const seedGenres = new Set(translateGenres(item.genres || []).map(g => g.toLowerCase()));
      const scoredLocal = [];
      for (const m of (state.allCatalogItems || [])) {
        if ((m.type === "movie") !== isMovie) continue;
        if (!(m.poster || m.background) || isDislikedItem(m)) continue;
        if (canonicalBaseMediaId(m.id) === seedBase) continue;
        const nt = normalizeTitleKey(m.name || "");
        if (nt && seenTitles.has(nt)) continue;
        let sc = 0;
        const mTokens = new Set(String(m.name || "").toLowerCase().split(/[^a-z0-9\u00C0-\u024F]+/).filter(w => w.length >= 3));
        for (const tok of seedTokens) if (mTokens.has(tok)) sc += 14;
        for (const g of translateGenres(m.genres || [])) if (seedGenres.has(g.toLowerCase())) sc += 4.5;
        const num = parseFloat(m.imdbRating || "0");
        if (Number.isFinite(num) && num > 0) sc += (num - 5.5) * 0.6;
        if (sc > 0.5) scoredLocal.push({ m, sc });
      }
      scoredLocal.sort((a, b) => b.sc - a.sc).forEach(x => addUnique(x.m));
    }
    return out.slice(0, 18);
  }
  async function refreshWebRecommendedRow() {
    const rowsEl = document.getElementById("home-rows");
    if (!rowsEl || isProfileTvMode()) return;
    const ratings = Object.values(loadRatingsMap());
    const liked = ratings.filter(r => r.rating === "liked").sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));

    const seedsFor = (isMovie) => {
      const out = [], seen = new Set();
      const add = (m) => {
        if (!m || !m.id) return;
        const match = isMovie ? (m.type === "movie") : (m.type === "series" || m.type === "anime");
        const k = `${m.type}:${m.id}`;
        if (match && !seen.has(k)) { seen.add(k); out.push(m); }
      };
      liked.forEach(l => add({ id: l.id, type: l.type, name: l.name, genres: l.genres }));
      state.history.forEach(h => add(h.item));
      state.favs.forEach(f => add(f));
      return out.slice(0, 3);
    };

    const mSeeds = seedsFor(true);
    const sSeeds = seedsFor(false);
    if (!mSeeds.length && !sSeeds.length && !state.allCatalogItems.length) return;

    const [mBatches, sBatches] = await Promise.all([
      Promise.allSettled(mSeeds.map(s => fetchWebRecommendations(s))),
      Promise.allSettled(sSeeds.map(s => fetchWebRecommendations(s)))
    ]);

    const excluded = new Set([...ratings.map(r => r.key), ...state.history.map(h => h.key)]);
    const w = computeGenreWeights();
    const kidsOnly = isProfileKidsMode();
    const buildPool = (batches, isMovie) => {
      const seen = new Set(), pool = [];
      const add = (m) => {
        if (!m || !m.id || !(m.poster || m.background)) return;
        if (kidsOnly && !isAllowedInWebKidsMode(m)) return;
        const match = isMovie ? (m.type === "movie") : (m.type !== "movie");
        const k = `${m.type}:${m.id}`;
        if (match && !excluded.has(k) && !seen.has(k) && !isDislikedItem(m)) { seen.add(k); pool.push(m); }
      };
      for (const b of batches) if (b.status === "fulfilled") (b.value || []).forEach(add);
      (state.allCatalogItems || []).forEach(add);
      return pool.sort((a, b) => computeTasteScore(b, w) - computeTasteScore(a, w)).slice(0, 32);
    };

    const rankedMovies = buildPool(mBatches, true);
    const rankedSeries = buildPool(sBatches, false);
    state.recommendedMovies = rankedMovies;
    state.recommendedSeries = rankedSeries;

    document.getElementById("recommended-for-you-row")?.remove();
    const upsertRow = (rowId, title, list, afterEl) => {
      const old = document.getElementById(rowId);
      if (!list.length) { if (old) old.remove(); return afterEl; }
      const node = createRowElement(title, list);
      node.id = rowId;
      if (old) { old.replaceWith(node); return node; }
      if (afterEl && afterEl.nextSibling) rowsEl.insertBefore(node, afterEl.nextSibling);
      else if (afterEl) rowsEl.appendChild(node);
      else rowsEl.prepend(node);
      return node;
    };

    const anchor = document.getElementById("top10-fr-series-row")
      || document.getElementById("top10-fr-movies-row")
      || document.getElementById("continue-watching-row");
    const mNode = upsertRow("recommended-movies-row", "✨ Films pour vous", rankedMovies, anchor);
    const sNode = upsertRow("recommended-series-row", "✨ Séries pour vous", rankedSeries, mNode || anchor);

    // Rangée dédiée « Parce que vous avez regardé [Dernier titre] » sur l'Accueil
    const primarySeed = (state.history || []).find(h => h?.item && !looksLikeRawMediaId(h.item.name) && !isPoisonedAddonTitle(h.item.name))?.item
      || (liked.find(l => l && !isPoisonedAddonTitle(l.name)) ? (() => { const l = liked.find(x => x && !isPoisonedAddonTitle(x.name)); return { id: l.id, type: l.type, name: l.name, genres: l.genres }; })() : null)
      || (state.favs || []).find(f => f && !looksLikeRawMediaId(f.name) && !isPoisonedAddonTitle(f.name))
      || null;
    if (primarySeed && primarySeed.name && !isPoisonedAddonTitle(primarySeed.name)) {
      try {
        const bwRaw = await fetchWebRecommendations(primarySeed);
        const bwFiltered = bwRaw.filter(m => !isPoisonedAddonTitle(m.name) && (!kidsOnly || isAllowedInWebKidsMode(m)) && !isDislikedItem(m)).slice(0, 18);
        upsertRow("because-watched-row", `✨ Parce que vous avez regardé « ${primarySeed.name} »`, bwFiltered, sNode || mNode || anchor);
      } catch {}
    } else {
      document.getElementById("because-watched-row")?.remove();
    }
  }

  // ==================== TOP 10 FILMS & SÉRIES EN FRANCE AUJOURD'HUI (TOUTES PLATEFORMES, ACTUALISÉ CHAQUE JOUR) ====================
  function todayParisIsoWeb() {
    try {
      const parts = new Intl.DateTimeFormat("en-CA", {
        timeZone: "Europe/Paris",
        year: "numeric",
        month: "2-digit",
        day: "2-digit"
      }).formatToParts(new Date());
      const y = parts.find(p => p.type === "year")?.value || "2026";
      const m = parts.find(p => p.type === "month")?.value || "01";
      const d = parts.find(p => p.type === "day")?.value || "01";
      return `${y}-${m}-${d}`;
    } catch {
      return new Date().toISOString().slice(0, 10);
    }
  }

  async function fetchWebTop10France(type, tmdbKey, kidsMode = false) {
    const today = todayParisIsoWeb();
    const cacheKey = `pinceflix_top10_fr_v1_${type}_${kidsMode ? "kids" : "std"}_${today}`;
    try {
      const cachedRaw = localStorage.getItem(cacheKey);
      if (cachedRaw) {
        const parsed = JSON.parse(cachedRaw);
        if (Array.isArray(parsed) && parsed.length >= 6) return parsed.slice(0, 10);
      }
    } catch {}

    const isMovie = type === "movie";
    const ep = isMovie ? "movie" : "tv";
    const providers = "8|119|337|350|1899|381|531|283|56";
    const key = (tmdbKey || "").trim();
    const scoreMap = new Map();

    const addRanked = (list, weight) => {
      (list || []).forEach((raw, idx) => {
        if (!raw || !(raw.poster || raw.background)) return;
        if (kidsMode && !isAllowedInWebKidsMode(raw)) return;
        const rankScore = Math.max(1, 25 - idx) * weight;
        const ratingVal = parseFloat(String(raw.imdbRating || "").replace(",", ".")) || 0;
        const qualityBonus = ratingVal >= 7.6 ? 10 : (ratingVal >= 6.8 ? 6 : (ratingVal >= 6.0 ? 2 : (ratingVal > 0 && ratingVal <= 5.3 ? -7 : 0)));
        const hasLatin = /[A-Za-z]/.test(raw.name || "");
        const langPenalty = hasLatin ? 0 : -18;
        const k = `${raw.type || type}:${raw.id}`;
        const prev = scoreMap.get(k);
        if (!prev) {
          scoreMap.set(k, { item: raw, score: rankScore + qualityBonus + langPenalty });
        } else {
          if (!prev.item.poster && raw.poster) prev.item = raw;
          prev.score += rankScore;
        }
      });
    };

    const parseTmdbArr = (data) => (data?.results || []).map(x => tmdbResultToMeta(x, type, "")).filter(Boolean);

    if (key) {
      const k = encodeURIComponent(key);
      const trendUrl = kidsMode
        ? (isMovie
            ? `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&region=FR&with_genres=16,10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc`
            : `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=10762&sort_by=popularity.desc`)
        : `https://api.themoviedb.org/3/trending/${ep}/day?api_key=${k}&language=fr-FR`;
      const frAllUrl = kidsMode
        ? (isMovie
            ? `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&region=FR&watch_region=FR&with_watch_providers=${providers}&with_genres=10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc`
            : `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&watch_region=FR&with_watch_providers=${providers}&with_genres=16,10762&sort_by=popularity.desc`)
        : `https://api.themoviedb.org/3/discover/${ep}?api_key=${k}&language=fr-FR&region=FR&watch_region=FR&with_watch_providers=${providers}&with_watch_monetization_types=flatrate|free|ads&sort_by=popularity.desc&vote_count.gte=40`;
      const ratedUrl = kidsMode
        ? (isMovie
            ? `https://api.themoviedb.org/3/discover/movie?api_key=${k}&language=fr-FR&region=FR&with_genres=10751&certification_country=FR&certification.lte=U&sort_by=vote_average.desc&vote_count.gte=150`
            : `https://api.themoviedb.org/3/discover/tv?api_key=${k}&language=fr-FR&with_genres=10762&sort_by=vote_average.desc&vote_count.gte=80`)
        : `https://api.themoviedb.org/3/discover/${ep}?api_key=${k}&language=fr-FR&region=FR&watch_region=FR&with_watch_providers=${providers}&with_watch_monetization_types=flatrate|free|ads&sort_by=vote_average.desc&vote_count.gte=300`;
      const [r1, r2, r3] = await Promise.allSettled([
        fetchJson(trendUrl, 9000),
        fetchJson(frAllUrl, 9000),
        fetchJson(ratedUrl, 9000)
      ]);
      if (r1.status === "fulfilled") addRanked(parseTmdbArr(r1.value), 2.6);
      if (r2.status === "fulfilled") addRanked(parseTmdbArr(r2.value), 2.1);
      if (r3.status === "fulfilled") addRanked(parseTmdbArr(r3.value), 0.9);
    }

    if (scoreMap.size < 10) {
      const [p1, p2, p3] = await Promise.allSettled([
        fetchJson(`${PUBLIC_TMDB_FR_BASE}/catalog/${type}/tmdb.trending.json`, 9000),
        fetchJson(`${PUBLIC_TMDB_FR_BASE}/catalog/${type}/tmdb.popular.json`, 9000),
        fetchJson(`${PUBLIC_TMDB_FR_BASE}/catalog/${type}/tmdb.top.json`, 9000)
      ]);
      if (p1.status === "fulfilled") addRanked(p1.value?.metas || [], 2.6);
      if (p2.status === "fulfilled") addRanked(p2.value?.metas || [], 2.0);
      if (p3.status === "fulfilled") addRanked(p3.value?.metas || [], 0.8);
    }

    const sorted = Array.from(scoreMap.values()).sort((a, b) => b.score - a.score).map(x => x.item);
    const seenNames = new Set();
    const out = [];
    for (const m of sorted) {
      const n = String(m.name || "").toLowerCase().trim();
      if (n && !seenNames.has(n)) {
        seenNames.add(n);
        out.push(m);
        if (out.length >= 10) break;
      }
    }
    if (out.length) {
      try { localStorage.setItem(cacheKey, JSON.stringify(out)); } catch {}
    }
    return out;
  }

  function createTop10RowElement(rowId, title, items) {
    const block = document.createElement("div");
    block.className = "row-block top10-row-block";
    block.id = rowId;
    block.innerHTML = `
      <div class="top10-header">
        <span class="top10-badge">TOP 10</span>
        <h3 class="row-title" style="margin:0">${escapeHtml(title)}</h3>
        <span class="top10-sub">Toutes plateformes • Mis à jour aujourd'hui</span>
      </div>
      <div class="row-scroll top10-row-scroll"></div>
    `;
    const scroller = block.querySelector(".row-scroll");
    const frag = document.createDocumentFragment();
    items.slice(0, 10).forEach((item, idx) => {
      const rank = idx + 1;
      const slot = document.createElement("div");
      slot.className = "top10-slot";
      const num = document.createElement("span");
      num.className = `top10-num${rank >= 10 ? " is-ten" : ""}`;
      num.setAttribute("aria-hidden", "true");
      num.textContent = String(rank);
      const card = createPosterCard(item);
      card.setAttribute("aria-label", `Numéro ${rank} : ${item.name || ""}`);
      slot.appendChild(num);
      slot.appendChild(card);
      frag.appendChild(slot);
    });
    scroller.appendChild(frag);
    enhanceHorizontalScroller(scroller, title);
    return block;
  }

  async function refreshWebTop10FranceRows() {
    const rowsEl = document.getElementById("home-rows");
    const p = activeProfile();
    if (!rowsEl || !p || isProfileTvMode(p)) return;
    const kidsMode = isProfileKidsMode(p);
    const [mRaw, sRaw] = await Promise.all([
      fetchWebTop10France("movie", p.tmdbKey, kidsMode),
      fetchWebTop10France("series", p.tmdbKey, kidsMode)
    ]);
    if (!activeProfile() || activeProfile().id !== p.id || isProfileTvMode(activeProfile())) return;
    const top10M = (mRaw || []).filter(m => !isDislikedItem(m)).slice(0, 10);
    const top10S = (sRaw || []).filter(m => !isDislikedItem(m)).slice(0, 10);

    const upsertTop10 = (rowId, title, list, afterEl) => {
      const old = document.getElementById(rowId);
      if (!list.length) { if (old) old.remove(); return afterEl; }
      const node = createTop10RowElement(rowId, title, list);
      if (old) { old.replaceWith(node); return node; }
      if (afterEl && afterEl.nextSibling) rowsEl.insertBefore(node, afterEl.nextSibling);
      else if (afterEl) rowsEl.appendChild(node);
      else rowsEl.prepend(node);
      return node;
    };

    const cw = document.getElementById("continue-watching-row");
    const mTitle = kidsMode ? "Top 10 des films Jeunesse en France" : "Top 10 des films en France aujourd'hui";
    const sTitle = kidsMode ? "Top 10 des séries Jeunesse en France" : "Top 10 des séries en France aujourd'hui";
    const mNode = upsertTop10("top10-fr-movies-row", mTitle, top10M, cw);
    upsertTop10("top10-fr-series-row", sTitle, top10S, mNode || cw);
  }

  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "visible" && activeProfile()) {
      syncWebProfileConfigsQuickIfNeeded().catch(() => {});
      if (state.settings?.autoRead) warmUpWebNeuralGateway();
      if (!isProfileTvMode(activeProfile())) {
        refreshWebTop10FranceRows().catch(() => {});
      }
    }
  });

  let webSkipSegments = [], webDismissedSkipIds = new Set(), webEndDismissed = false, webNextEpTimer = null, webNextEpSec = 10, webEndSuggestionsList = [];
  const btnSkipSeg = document.getElementById("btn-skip-segment");
  const endBackdropEl = document.getElementById("nf-end-backdrop");
  const nextEpCard = document.getElementById("nf-next-ep-card");
  const nextEpSeriesEl = document.getElementById("nf-next-ep-series");
  const nextEpThumbEl = document.getElementById("nf-next-ep-thumb");
  const nextEpTitleEl = document.getElementById("nf-next-ep-title");
  const nextEpOverviewEl = document.getElementById("nf-next-ep-overview");
  const nextEpTimerEl = document.getElementById("nf-next-ep-timer");
  const endSugOverlay = document.getElementById("nf-end-suggestions");
  const endSugGrid = document.getElementById("nf-end-grid");

  function applyWebEndBackdrop(nextEp) {
    if (!endBackdropEl) return;
    const bgUrl = state.currentDetail?.background || nextEp?.thumbnail || state.currentPreview?.background || state.currentPreview?.poster || "";
    if (bgUrl) {
      endBackdropEl.style.backgroundImage = `url('${String(bgUrl).replace(/'/g, "%27")}')`;
    } else {
      endBackdropEl.style.backgroundImage = "";
    }
    endBackdropEl.classList.remove("hidden");
  }
  function populateWebNextEpContent(nextEp, isEnded) {
    if (!nextEp) return;
    const prefix = `S${String(nextEp.season || 1).padStart(2, "0")}E${String(nextEp.episode || 1).padStart(2, "0")}`;
    const rawT = String(nextEp.title || nextEp.name || "").trim();
    const rawO = String(nextEp.overview || "").trim();
    if (nextEpTitleEl) nextEpTitleEl.textContent = rawT ? `${prefix} • ${rawT}` : prefix;
    if (nextEpOverviewEl) {
      if (isEnded && rawO) {
        nextEpOverviewEl.textContent = rawO;
        nextEpOverviewEl.classList.remove("hidden");
      } else {
        nextEpOverviewEl.textContent = "";
        nextEpOverviewEl.classList.add("hidden");
      }
    }
    if (nextEpSeriesEl) {
      if (isEnded) {
        const metaRef = state.currentDetail || state.currentPreview;
        if (metaRef) {
          nextEpSeriesEl.innerHTML = buildOfficialTitleHtml(metaRef, "div", "nf-next-ep-series-text", "official-title-logo-detail");
          bindOfficialLogoFallbacks(nextEpSeriesEl);
          nextEpSeriesEl.classList.remove("hidden");
        }
      } else {
        nextEpSeriesEl.classList.add("hidden");
      }
    }
    if (nextEpThumbEl) {
      const thumbUrl = nextEp.thumbnail || state.currentDetail?.background || state.currentPreview?.background || state.currentPreview?.poster || "";
      if (isEnded && thumbUrl) {
        nextEpThumbEl.src = thumbUrl;
        nextEpThumbEl.classList.remove("hidden");
      } else {
        nextEpThumbEl.classList.add("hidden");
      }
    }
    // Sécurité 100 % FR à la volée si le titre ou le résumé de l'épisode suivant est encore en anglais
    const targetEpId = nextEp.id;
    if (rawT && needsWebFrenchTranslation(rawT)) {
      translateWebToFrench(rawT).then((frT) => {
        if (!frT) return;
        nextEp.title = frT;
        nextEp.name = frT;
        const curNext = getNextEpisodeObj();
        if (curNext && curNext.id === targetEpId && nextEpTitleEl) {
          nextEpTitleEl.textContent = `${prefix} • ${frT}`;
        }
      }).catch(() => {});
    }
    if (isEnded && rawO && needsWebFrenchTranslation(rawO)) {
      translateWebToFrench(rawO).then((frO) => {
        if (!frO) return;
        nextEp.overview = frO;
        const curNext = getNextEpisodeObj();
        if (curNext && curNext.id === targetEpId && nextEpOverviewEl && nextEpCard?.classList.contains("is-ended")) {
          nextEpOverviewEl.textContent = frO;
          nextEpOverviewEl.classList.remove("hidden");
        }
      }).catch(() => {});
    }
  }

  function cancelWebNextEpCountdown() { if (webNextEpTimer) { clearInterval(webNextEpTimer); webNextEpTimer = null; } }
  function resetPlayerNetflixOverlays() {
    cancelWebNextEpCountdown();
    webSkipSegments = [];
    webDismissedSkipIds = new Set();
    webEndDismissed = false;
    btnSkipSeg?.classList.add("hidden");
    endBackdropEl?.classList.add("hidden");
    nextEpCard?.classList.remove("is-ended");
    nextEpCard?.classList.add("hidden");
    endSugOverlay?.classList.add("hidden");
  }
  function returnToHomeWeb() {
    closePlayer();
    detailOverlay?.classList.add("hidden");
    switchTab("home");
  }
  async function loadWebSkipSegments() {
    if (!state.currentPreview) return;
    const rawId = String(state.currentPreview.id || "");
    const baseId = rawId.startsWith("tt") ? rawId.split(":")[0] : rawId.split(":").slice(0, 2).join(":");
    const se = parseEpSE(state.currentEpisodeId);
    const isMovie = state.currentPreview.type === "movie";
    let imdbId = baseId.startsWith("tt") ? baseId : null;
    let malId = baseId.toLowerCase().startsWith("mal:") ? parseInt(baseId.slice(4), 10) : null;
    try {
      if (!imdbId && baseId.toLowerCase().startsWith("tmdb:")) {
        const arm = await fetchJson(`https://arm.haglund.dev/api/v2/themoviedb?id=${encodeURIComponent(baseId.slice(5))}`);
        const hit = Array.isArray(arm) ? arm[0] : arm;
        if (hit?.imdb) imdbId = hit.imdb;
        if (hit?.myanimelist) malId = hit.myanimelist;
      } else if (imdbId && !malId && !isMovie) {
        const arm = await fetchJson(`https://arm.haglund.dev/api/v2/imdb?id=${encodeURIComponent(imdbId)}`);
        const hit = Array.isArray(arm) ? arm[0] : arm;
        if (hit?.myanimelist) malId = hit.myanimelist;
      }
    } catch {}
    const found = [], seenKind = new Set();
    if (imdbId) {
      try {
        const q = isMovie ? `imdb_id=${encodeURIComponent(imdbId)}` : `imdb_id=${encodeURIComponent(imdbId)}${se ? `&season=${se.season}&episode=${se.episode}` : ""}`;
        const d = await fetchJson(`https://api.introdb.app/segments?${q}`);
        for (const [k, lbl] of [["recap", "Passer le récap"], ["intro", "Passer l'intro"], ["outro", "Passer l'outro"]]) {
          const obj = d?.[k];
          if (obj && obj.end_sec > obj.start_sec + 3) {
            seenKind.add(k);
            found.push({ id: `${k}_${Math.round(obj.start_sec)}`, kind: k, label: lbl, start: obj.start_sec, end: obj.end_sec });
          }
        }
      } catch {}
    }
    if (!isMovie && malId && se?.episode) {
      try {
        const d = await fetchJson(`https://api.aniskip.com/v2/skip-times/${malId}/${se.episode}?types=op&types=ed&types=recap&episodeLength=0`);
        for (const r of (d?.results || [])) {
          const st = r?.interval?.startTime, en = r?.interval?.endTime;
          if (!(en > st + 3)) continue;
          const t = String(r.skipType || "").toLowerCase();
          const kind = t.includes("op") ? "intro" : (t.includes("ed") ? "outro" : (t === "recap" ? "recap" : null));
          const lbl = kind === "intro" ? "Passer l'intro" : (kind === "outro" ? "Passer l'outro" : "Passer le récap");
          if (kind && !seenKind.has(kind)) {
            seenKind.add(kind);
            found.push({ id: `${kind}_${Math.round(st)}`, kind, label: lbl, start: st, end: en });
          }
        }
      } catch {}
    }
    webSkipSegments = found.sort((a, b) => a.start - b.start);
  }
  async function preloadWebEndSuggestions() {
    webEndSuggestionsList = [];
    if (!state.currentPreview) return;
    webEndSuggestionsList = await fetchWebRecommendations(state.currentPreview);
  }
  function updateEndRatingButtons() {
    const r = getItemRating(state.currentPreview);
    document.getElementById("btn-end-like")?.classList.toggle("btn-rate-like", r === "liked");
    document.getElementById("btn-end-dislike")?.classList.toggle("btn-rate-dislike", r === "disliked");
  }
  function showWebEndSuggestions() {
    if (!endSugOverlay) return;
    const sub = document.getElementById("nf-end-sub");
    if (sub && state.currentPreview) sub.textContent = `Sélectionné selon vos goûts après « ${state.currentPreview.name} »`;
    updateEndRatingButtons();
    if (endSugGrid) {
      endSugGrid.innerHTML = "";
      for (const sug of webEndSuggestionsList.slice(0, 8)) {
        const card = createPosterCard(sug);
        card.addEventListener("click", (ev) => {
          ev.preventDefault();
          ev.stopPropagation();
          closePlayer();
          openDetail(sug, false);
        }, true);
        endSugGrid.appendChild(card);
      }
    }
    btnSkipSeg?.classList.add("hidden");
    applyWebEndBackdrop(null);
    endSugOverlay.classList.remove("hidden");
  }
  function evaluateWebSkipAndEndOverlays(cur, dur, forceEnd) {
    if (isLoadingNextEpisodeWeb || Date.now() < webNextEpTransitionGuardUntil) return;
    const nextEp = getNextEpisodeObj();
    const cardOpen = !nextEpCard?.classList.contains("hidden") || !endSugOverlay?.classList.contains("hidden");
    // 1. Bouton CLIQUABLE Passer Intro / Récap / Outro (JAMAIS de saut auto !)
    const activeSeg = !cardOpen ? webSkipSegments.find(s => !webDismissedSkipIds.has(s.id) && cur >= s.start && cur < Math.max(s.start + 2, s.end - 1.5)) : null;
    if (activeSeg && btnSkipSeg) {
      if (btnSkipSeg.dataset.segId !== activeSeg.id || btnSkipSeg.classList.contains("hidden")) {
        btnSkipSeg.textContent = `${activeSeg.label} ⏭`;
        btnSkipSeg.setAttribute("aria-label", activeSeg.label);
        btnSkipSeg.dataset.segId = activeSeg.id;
        btnSkipSeg.dataset.segEnd = String(activeSeg.end);
        btnSkipSeg.classList.remove("hidden");
      }
    } else if (btnSkipSeg && !btnSkipSeg.classList.contains("hidden")) {
      btnSkipSeg.classList.add("hidden");
    }

    // 2. Écran fin d'épisode :
    // RÈGLE UNIVERSELLE : l'enchaînement automatique ne se déclenche JAMAIS avant la fin COMPLÈTE du flux (`forceEnd === true`).
    // Pendant le générique, la carte propose les boutons manuels ; si l'utilisateur n'a pas cliqué (ou a cliqué « Regarder le générique »),
    // le lecteur attend la fin complète du flux pour lancer automatiquement l'épisode suivant linéaire !
    const realDur = realDuration() > 15 ? realDuration() : dur;
    const isShortEp = Boolean(nextEp && !state.isLiveTvPlayback && realDur > 15 && realDur < 600);
    const autoNext = Boolean(state.settings.autoPlayNextEpisode || (state.settings.autoPlayShortEpisodes !== false && isShortEp));
    const badgeEl = document.getElementById("nf-next-ep-badge");
    const btnPlayNext = document.getElementById("btn-play-next-now");

    if (forceEnd) {
      if (nextEp) {
        if (autoNext) {
          // Fin complète du flux atteinte -> lancement automatique immédiat de l'épisode suivant linéaire !
          cancelWebNextEpCountdown();
          endBackdropEl?.classList.add("hidden");
          nextEpCard?.classList.remove("is-ended");
          nextEpCard?.classList.add("hidden");
          btnNextEpisode.click();
          return;
        }
        if (nextEpCard) {
          btnSkipSeg?.classList.add("hidden");
          applyWebEndBackdrop(nextEp);
          nextEpCard.classList.add("is-ended");
          if (badgeEl) badgeEl.textContent = isShortEp ? "ÉPISODE COURT TERMINÉ" : "ÉPISODE TERMINÉ";
          populateWebNextEpContent(nextEp, true);
          nextEpCard.classList.remove("hidden");
          cancelWebNextEpCountdown();
          if (nextEpTimerEl) nextEpTimerEl.textContent = "Enchaînement automatique désactivé";
          if (btnPlayNext) btnPlayNext.textContent = "▶ Lancer l'épisode suivant";
        }
      } else {
        showWebEndSuggestions();
      }
      return;
    }

    if (webEndDismissed || cardOpen || !(dur > 15)) return;
    const remaining = Math.max(0, dur - cur);
    const outro = webSkipSegments.find(s => s.kind === "outro");
    let trigger = false;
    if (isShortEp) {
      // Épisodes courts (< 10 min) : afficher la carte cliquable sur la fin/outro sans JAMAIS couper avant la fin complète
      trigger = outro ? (cur >= outro.start || remaining <= 8) : (remaining <= 8 && cur > 10);
    } else if (dur <= 120) {
      trigger = false;
    } else if (outro) {
      trigger = (outro.end < dur - 12) ? (cur >= outro.end || remaining <= 20) : (cur >= outro.start);
    } else if (nextEp) {
      trigger = (remaining <= 45 && cur > 60);
    } else {
      trigger = (remaining <= (state.currentPreview?.type === "movie" ? 75 : 40) && cur > 60);
    }
    if (!trigger) return;

    if (nextEp && nextEpCard) {
      btnSkipSeg?.classList.add("hidden");
      endBackdropEl?.classList.add("hidden");
      nextEpCard.classList.remove("is-ended");
      if (badgeEl) badgeEl.textContent = isShortEp ? "ÉPISODE SUIVANT (COURT)" : "ÉPISODE SUIVANT";
      populateWebNextEpContent(nextEp, false);
      nextEpCard.classList.remove("hidden");
      // JAMAIS de compte à rebours avant la fin complète du flux : seul un clic explicite avance plus tôt !
      cancelWebNextEpCountdown();
      if (nextEpTimerEl) nextEpTimerEl.textContent = autoNext ? "Lancement auto à la fin" : "Enchaînement manuel";
      if (btnPlayNext) btnPlayNext.textContent = "▶ Lancer l'épisode suivant";
    } else {
      showWebEndSuggestions();
    }
  }
  function startWebNextEpCountdown(btnPlayNext, isShortEp = false) {
    webNextEpSec = isShortEp ? 3 : 10;
    const labelPrefix = isShortEp ? "Épisode court • dans " : "dans ";
    if (nextEpTimerEl) nextEpTimerEl.textContent = `${labelPrefix}${webNextEpSec}s`;
    if (btnPlayNext) btnPlayNext.textContent = `▶ Épisode suivant (${webNextEpSec}s)`;
    cancelWebNextEpCountdown();
    webNextEpTimer = setInterval(() => {
      webNextEpSec -= 1;
      if (nextEpTimerEl) nextEpTimerEl.textContent = `${labelPrefix}${Math.max(0, webNextEpSec)}s`;
      if (btnPlayNext) btnPlayNext.textContent = `▶ Épisode suivant (${Math.max(0, webNextEpSec)}s)`;
      if (webNextEpSec <= 0) {
        cancelWebNextEpCountdown();
        nextEpCard?.classList.add("hidden");
        btnNextEpisode.click();
      }
    }, 1000);
  }
  btnSkipSeg?.addEventListener("click", (e) => {
    e.stopPropagation();
    e.preventDefault();
    const id = btnSkipSeg.dataset.segId;
    const target = parseFloat(btnSkipSeg.dataset.segEnd || "0");
    if (id) webDismissedSkipIds.add(id);
    btnSkipSeg.classList.add("hidden");
    stopSpeech();
    resumeSpeakGateUntil = Date.now() + 350;
    parkVoiceOverFocusOffscreen();
    if (Number.isFinite(target) && target > 0) {
      seekToRealSeconds(target);
    }
  });
  document.getElementById("btn-play-next-now")?.addEventListener("click", (e) => {
    e.stopPropagation();
    stopSpeech();
    cancelWebNextEpCountdown();
    endBackdropEl?.classList.add("hidden");
    nextEpCard?.classList.remove("is-ended");
    nextEpCard?.classList.add("hidden");
    btnNextEpisode.click();
  });
  function queueNextEpisodeWebIfAvailable() {
    if (!state.currentPreview || !state.currentEpisodes?.length || !state.currentEpisodeId) return;
    const idx = state.currentEpisodes.findIndex(e => e.id === state.currentEpisodeId);
    if (idx < 0 || idx + 1 >= state.currentEpisodes.length) return;
    const nextEp = state.currentEpisodes[idx + 1];
    const rawStreamId = state.currentDetail?.streamLookupId || state.currentPreview.streamLookupId || state.currentPreview.imdb_id || "";
    const canonId = String(rawStreamId).startsWith("tt") ? rawStreamId : state.currentPreview.id;
    const s = nextEp.season ?? 1, e = nextEp.episode ?? 1;
    const epId = canonId.startsWith("tt") ? `${canonId}:${s}:${e}` : nextEp.id;
    const epLabel = `À suivre • S${String(s).padStart(2, "0")}E${String(e).padStart(2, "0")}`;
    const canonItem = (canonId !== state.currentPreview.id) ? Object.assign({}, state.currentPreview, { id: canonId }) : state.currentPreview;
    const entry = {
      key: `${canonItem.type}:${canonItem.id}`,
      item: canonItem,
      episodeId: epId,
      episodeTitle: epLabel,
      position: 16,
      duration: 1800,
      updatedAt: Date.now(),
      isUpNext: true
    };
    webHasQueuedNextEpisode = true;
    state.history = deduplicateWebHistory([entry, ...state.history]).slice(0, 25);
    saveState();
    const oldCw = document.getElementById("continue-watching-row");
    const newCw = renderContinueWatchingRow();
    if (oldCw && newCw) oldCw.replaceWith(newCw);
    else if (!oldCw && newCw) {
      const homeRows = document.getElementById("home-rows");
      if (homeRows) homeRows.prepend(newCw);
    }
    nuvioPushProgress(entry).catch(() => {});
  }

  document.getElementById("btn-next-ep-home")?.addEventListener("click", (e) => {
    e.stopPropagation();
    stopSpeech();
    queueNextEpisodeWebIfAvailable();
    returnToHomeWeb();
  });
  document.getElementById("btn-watch-credits")?.addEventListener("click", (e) => {
    e.stopPropagation();
    cancelWebNextEpCountdown();
    webEndDismissed = true;
    endBackdropEl?.classList.add("hidden");
    nextEpCard?.classList.add("hidden");
    parkVoiceOverFocusOffscreen();
  });
  document.getElementById("btn-end-credits")?.addEventListener("click", (e) => {
    e.stopPropagation();
    endBackdropEl?.classList.add("hidden");
    webEndDismissed = true;
    endSugOverlay?.classList.add("hidden");
    parkVoiceOverFocusOffscreen();
  });
  document.getElementById("btn-end-close")?.addEventListener("click", (e) => { e.stopPropagation(); stopSpeech(); returnToHomeWeb(); });
  document.getElementById("btn-end-like")?.addEventListener("click", () => { setItemRating(state.currentPreview, "liked"); updateEndRatingButtons(); });
  document.getElementById("btn-end-dislike")?.addEventListener("click", () => { setItemRating(state.currentPreview, "disliked"); updateEndRatingButtons(); });
  videoEl.addEventListener("ended", () => {
    stopSubtitleTicker();
    queueNextEpisodeWebIfAvailable();
    evaluateWebSkipAndEndOverlays(realDuration(), Math.max(realDuration(), 180), true);
  });

  // Écran de veille Cinéma pur style Netflix : UNIQUEMENT affiche HD + logo officiel (zéro bouton), sortie sur n'importe quelle touche ou toucher
  var lastWebActivity = performance.now();
  var isWindowsNativePlayerOpen = false;
  var webScreensaverEl = null;
  var webScreensaverTimer = null;
  var webScreensaverDismissHandler = null;
  function resetWebActivity() { lastWebActivity = performance.now(); }
  ["mousemove", "pointerdown", "keydown", "touchstart", "click", "wheel", "scroll", "focusin"].forEach(ev =>
    window.addEventListener(ev, resetWebActivity, { passive: true, capture: true })
  );
  document.addEventListener("visibilitychange", () => { if (!document.hidden) resetWebActivity(); });
  window.addEventListener("focus", resetWebActivity);

  function closeWebScreensaver() {
    clearInterval(webScreensaverTimer);
    webScreensaverTimer = null;
    if (webScreensaverDismissHandler) {
      window.removeEventListener("keydown", webScreensaverDismissHandler, true);
      webScreensaverDismissHandler = null;
    }
    if (webScreensaverEl) { webScreensaverEl.remove(); webScreensaverEl = null; }
    resetWebActivity();
  }

  function openWebScreensaver(manual = false) {
    if (webScreensaverEl || isProfileTvMode() || isWindowsNativePlayerOpen || !playerOverlay.classList.contains("hidden")) return;
    if (!manual) {
      const introOv = document.getElementById("intro-overlay");
      if (document.hidden || !profileScreen.classList.contains("hidden") || (introOv && !introOv.classList.contains("hidden"))) return;
    }
    const sourceItems = [...(state.heroSlides || []), ...(state.allCatalogItems || [])];
    if (!sourceItems.length) return;
    const pool = [];
    const seen = new Set();
    for (const it of sourceItems) {
      if (!it || !it.id) continue;
      const k = `${it.type}:${it.id}`;
      if (seen.has(k) || !(it.background || it.poster)) continue;
      seen.add(k);
      pool.push({ item: it });
      if (pool.length >= 20) break;
    }
    if (!pool.length) return;

    let idx = 0;
    const ov = document.createElement("div");
    ov.className = "cinema-screensaver";
    ov.setAttribute("role", "dialog");
    ov.setAttribute("aria-label", "Écran de veille Pinceflix");
    ov.innerHTML = `<div class="cinema-screensaver-scrim"></div><div id="ss-logo-wrap" class="cinema-screensaver-logo-wrap"></div>`;
    document.body.appendChild(ov);
    webScreensaverEl = ov;

    const renderSlide = () => {
      const slideIdx = idx % pool.length;
      const s = pool[slideIdx];
      ov.style.backgroundImage = `url("${s.item.background || s.item.poster}")`;
      const lw = ov.querySelector("#ss-logo-wrap");
      const paintLogo = (logoUrl) => {
        if (!webScreensaverEl || (idx % pool.length) !== slideIdx) return;
        const safeTitle = escapeHtml(s.item.name);
        if (logoUrl) {
          lw.innerHTML = `<img class="cinema-screensaver-logo" src="${escapeHtml(logoUrl)}" alt="${safeTitle}" /><h1 class="cinema-screensaver-fallback hidden">${safeTitle}</h1>`;
          const img = lw.querySelector("img");
          img?.addEventListener("error", () => {
            img.classList.add("hidden");
            lw.querySelector("h1")?.classList.remove("hidden");
          }, { once: true });
        } else {
          lw.innerHTML = `<h1 class="cinema-screensaver-fallback">${safeTitle}</h1>`;
        }
      };
      if (s.item.logo) {
        paintLogo(s.item.logo);
      } else {
        paintLogo(null);
        fetchWebOfficialLogo(s.item).then((url) => {
          if (url) paintLogo(url);
        }).catch(() => {});
      }
    };
    renderSlide();

    webScreensaverDismissHandler = (ev) => {
      ev.preventDefault();
      ev.stopPropagation();
      closeWebScreensaver();
    };
    window.addEventListener("keydown", webScreensaverDismissHandler, true);
    ov.addEventListener("click", closeWebScreensaver);
    ov.addEventListener("touchstart", closeWebScreensaver, { passive: true });
    webScreensaverTimer = setInterval(() => { idx = (idx + 1) % pool.length; renderSlide(); }, 10000);
  }
  setInterval(() => {
    const delaySec = Number(state.settings.screensaverDelaySeconds ?? 300);
    const introOv = document.getElementById("intro-overlay");
    if (
      delaySec > 0 &&
      !document.hidden &&
      !webScreensaverEl &&
      !isProfileTvMode() &&
      !isWindowsNativePlayerOpen &&
      playerOverlay.classList.contains("hidden") &&
      !appShell.classList.contains("hidden") &&
      profileScreen.classList.contains("hidden") &&
      (!introOv || introOv.classList.contains("hidden"))
    ) {
      if (performance.now() - lastWebActivity >= delaySec * 1000) openWebScreensaver(false);
    }
  }, 2000);

  applySubtitleBannerSize();
  updateVoiceOverSeekButtons();
  updateNuvioUi();
  updateTrackersUi();
  refreshSettingsStatusPills();
  initGatewayAutoConfig();
  // Processus inversé sur toutes les plateformes : d'abord sélection du profil (« Qui est-ce ? », pré-focalisé sur le dernier profil),
  // puis lancement automatique de l'intro PINCEFLIX avec audio garanti (zéro bouton sous le logo) !
  showProfileScreen(false);
  checkForAppUpdate(false);
  if (loadNuvioSession()) nuvioSyncAll(true).then(() => pullTrackerCredsFromNuvio()).catch(() => {});
  if (loadTraktSession()) syncTraktNow().catch(() => {});
  if (loadSimklSession()) syncSimklNow().catch(() => {});
  function persistActivePlaybackProgress() {
    if (!playerOverlay.classList.contains("hidden") && state.currentPreview) {
      if (webHasQueuedNextEpisode) return;
      const cur = realCurrentTime();
      const dur = realDuration();
      if (dur > 30 && (cur / dur) >= 0.90 && getNextEpisodeObj()) {
        queueNextEpisodeWebIfAvailable();
      } else if (cur >= 5) {
        saveWatchProgress(cur, dur, true);
      }
    }
  }
  window.addEventListener("pagehide", persistActivePlaybackProgress);
  window.addEventListener("beforeunload", persistActivePlaybackProgress);
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "hidden") {
      persistActivePlaybackProgress();
    } else if (document.visibilityState === "visible" && loadNuvioSession()) {
      nuvioSyncAll(false).catch(() => {});
    }
  });
})();
