"""
Serveur Apple HLS Multi-Audio PIRATEFLIX v6.0 (Local PC + Cloud Gratuit Hugging Face / Render / Koyeb) :
- Vrai Multi-Audio Apple HLS (master.m3u8 + #EXT-X-MEDIA:TYPE=AUDIO) : jusqu'à 4 pistes audio (VF / Japonais VO / Anglais...)
  multiplexées en fMP4 dans un seul processus ffmpeg => bascule audio INSTANTANÉE (< 0,2 s) sur Safari iOS/iPadOS/Mac & hls.js !
- Repli automatique singleAudio=1 si demandé par le client ou si ffmpeg échoue sur un codec exotique.
- Détection fiable des pistes forcées (disposition AV_DISPOSITION_FORCED 0x40 + mots-clés), priorité absolue aux sous-titres complets FR.
- En-tête X-Subs-Complete: 1/0 sur sub_*.vtt + /proxy/sub avec décompression gzip & UTF-8/cp1252.
- Endpoint /sub/extract?url=... pour permettre à l'App Native (VLCKit iOS/iPadOS/tvOS) de lire les sous-titres MKV via VoiceOver !
"""
import asyncio
import collections
import concurrent.futures
import gzip
import hashlib
import io
import json
import mimetypes
import os
import pathlib
import re
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import av

try:
    import imageio_ffmpeg
    FFMPEG_EXE = shutil.which("ffmpeg") or imageio_ffmpeg.get_ffmpeg_exe()
except Exception:
    FFMPEG_EXE = shutil.which("ffmpeg") or "ffmpeg"

FFPROBE_EXE = shutil.which("ffprobe") or ""
IS_CLOUD_ENV = bool(os.environ.get("RENDER") or os.environ.get("SPACE_ID") or os.environ.get("PINCEFLIX_CLOUD"))

ROOT_DIR = pathlib.Path(__file__).resolve().parent.parent
DOCS_DIR = ROOT_DIR / "docs"
HLS_ROOT = pathlib.Path(tempfile.gettempdir()) / "pinceflix_hls_sessions"
HLS_ROOT.mkdir(parents=True, exist_ok=True)

SESSIONS_LOCK = threading.Lock()
SESSIONS: dict[str, dict] = {}
PROBE_CACHE: dict[str, tuple[float, dict]] = {}
AD_SCAN_CACHE: dict[str, tuple[float, dict]] = {}
AD_PREWARM_IN_FLIGHT: set[str] = set()
AD_PREWARM_LOCK = threading.Lock()
REDIRECT_CACHE: dict[str, tuple[float, str]] = {}
TRAILER_RESOLVE_CACHE: dict[str, tuple[float, dict]] = {}
TRAILER_DISCOVER_CACHE: dict[str, tuple[float, dict]] = {}
PREWARM_IN_FLIGHT: set[str] = set()
PREWARM_LOCK = threading.Lock()
TTS_CACHE: "collections.OrderedDict[str, bytes]" = collections.OrderedDict()
TTS_CACHE_LOCK = threading.Lock()
TTS_MAX_CACHE = 260
ALLOWED_TTS_VOICES = {
    "fr-FR-HenriNeural",
    "fr-FR-DeniseNeural",
    "fr-FR-RemyMultilingualNeural",
    "fr-FR-VivienneMultilingualNeural",
    "fr-FR-EloiseNeural",
    "fr-FR-YvesNeural",
    "fr-FR-YvetteNeural",
    "fr-BE-GerardNeural",
    "fr-BE-CharlineNeural",
    "fr-CH-FabriceNeural",
    "fr-CH-ArianeNeural",
    "fr-CA-AntoineNeural",
    "fr-CA-SylvieNeural",
}


def synthesize_french_tts(text: str, voice: str = "fr-FR-HenriNeural", rate: float = 1.0) -> bytes:
    """Synthèse vocale française HD (Microsoft Edge Neural + repli instantané gTTS) avec cache LRU en RAM."""
    clean = re.sub(r"\s+", " ", (text or "")).strip()[:320]
    if not clean:
        return b""
    safe_voice = voice if voice in ALLOWED_TTS_VOICES else "fr-FR-HenriNeural"
    safe_rate = max(0.75, min(1.5, float(rate or 1.0)))
    pct = int(round((safe_rate - 1.0) * 100))
    rate_str = f"{pct:+d}%"
    cache_key = f"{safe_voice}|{rate_str}|{clean}"

    with TTS_CACHE_LOCK:
        hit = TTS_CACHE.get(cache_key)
        if hit:
            TTS_CACHE.move_to_end(cache_key)
            return hit

    mp3_bytes = b""
    try:
        import edge_tts

        async def _run_edge() -> bytes:
            comm = edge_tts.Communicate(clean, voice=safe_voice, rate=rate_str)
            out = bytearray()
            async for chunk in comm.stream():
                if chunk.get("type") == "audio":
                    out.extend(chunk["data"])
            return bytes(out)

        mp3_bytes = asyncio.run(asyncio.wait_for(_run_edge(), timeout=4.5))
    except Exception as e:
        log(f"[TTS] edge-tts fallback gTTS ({e})")

    if not mp3_bytes:
        try:
            from gtts import gTTS
            bio = io.BytesIO()
            gTTS(clean, lang="fr").write_to_fp(bio)
            mp3_bytes = bio.getvalue()
        except Exception as e:
            log(f"[TTS] gTTS erreur: {e}")
            return b""

    if mp3_bytes:
        with TTS_CACHE_LOCK:
            TTS_CACHE[cache_key] = mp3_bytes
            TTS_CACHE.move_to_end(cache_key)
            while len(TTS_CACHE) > TTS_MAX_CACHE:
                TTS_CACHE.popitem(last=False)
    return mp3_bytes

TEXT_SUB_CODECS = {"subrip", "srt", "ass", "ssa", "webvtt", "mov_text", "text", "utf8"}
FORCED_KEYWORDS = ("forced", "forc", "signs", "songs", "panneau", "chanson", "texte", "ecrit", "écrit")
FULL_SUB_KEYWORDS = ("full", "complet", "complète", "complete", "vostfr", "subfrench", "dialogue", "ass", "srt")

LANG_LABELS = {
    "fre": "Français",
    "fra": "Français",
    "fr": "Français",
    "jpn": "Japonais (VO)",
    "ja": "Japonais (VO)",
    "eng": "Anglais",
    "en": "Anglais",
    "kor": "Coréen",
    "ko": "Coréen",
    "spa": "Espagnol",
    "es": "Espagnol",
    "ger": "Allemand",
    "deu": "Allemand",
    "de": "Allemand",
    "ita": "Italien",
    "it": "Italien",
    "por": "Portugais",
    "pt": "Portugais",
    "und": "Piste originale",
}

ISO_HLS_MAP = {
    "fre": "fr", "fra": "fr", "fr": "fr",
    "jpn": "ja", "ja": "ja",
    "eng": "en", "en": "en",
    "kor": "ko", "ko": "ko",
    "spa": "es", "es": "es",
    "ger": "de", "deu": "de", "de": "de",
    "ita": "it", "it": "it",
    "por": "pt", "pt": "pt",
}


def log(msg: str):
    print(msg, flush=True)


def get_lan_ip() -> str:
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except Exception:
        return "127.0.0.1"


def resolve_direct_url(url: str) -> str:
    """Suit les redirections 301/302 (Torrentio/Comet/StremThru/UwU -> CDN AllDebrid) en 1 passe rapide."""
    cached = REDIRECT_CACHE.get(url)
    if cached and (time.time() - cached[0] < 300):
        return cached[1]
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0", "Range": "bytes=0-1"})
        with urllib.request.urlopen(req, timeout=8) as resp:
            final_url = resp.geturl() or url
            REDIRECT_CACHE[url] = (time.time(), final_url)
            return final_url
    except Exception:
        return url


def is_french_meta(lang: str, title: str) -> bool:
    l = (lang or "").lower()
    t = (title or "").lower()
    return (
        any(k in l for k in ("fre", "fra", "fr"))
        or any(k in t for k in ("french", "français", "francais", "vff", "truefrench", "vf", "fr "))
    ) and "comment" not in t


AD_TITLE_RE = re.compile(
    r"(?i)(?:\b(?:ad|audiodescription|audio[\s._-]*description|audio[\s._-]*desc|descriptive|dvs|malvoyant|visual(?:ly)?[\s._-]*impaired|avec[\s._-]*description)\b|\[\s*ad\s*\]|\(\s*ad\s*\))"
)


def is_audio_desc_meta(disposition, title: str) -> bool:
    if isinstance(disposition, dict):
        if bool(disposition.get("visual_impaired")) or bool(disposition.get("descriptions")):
            return True
    elif isinstance(disposition, int):
        # AV_DISPOSITION_VISUAL_IMPAIRED = 0x0080, AV_DISPOSITION_DESCRIPTIONS = 0x20000
        if bool(disposition & 0x0080) or bool(disposition & 0x20000):
            return True
    t = (title or "").strip()
    if not t:
        return False
    return bool(AD_TITLE_RE.search(t))


def is_forced_sub(disposition: int, title: str) -> bool:
    if bool(disposition & 0x40):  # AV_DISPOSITION_FORCED
        return True
    t = (title or "").lower()
    return any(k in t for k in FORCED_KEYWORDS)


def is_full_sub_title(title: str) -> bool:
    t = (title or "").lower()
    return any(k in t for k in FULL_SUB_KEYWORDS)


def format_audio_label(lang: str, title: str, idx: int, is_ad: bool = False) -> str:
    l = (lang or "").strip().lower()
    t = (title or "").strip()
    base = LANG_LABELS.get(l, l.upper() if l else f"Audio #{idx + 1}")
    if is_ad:
        if t and AD_TITLE_RE.search(t):
            return f"{base} — {t[:34]}"
        return f"{base} — Audiodescription (AD)"
    if t and t.lower() not in (base.lower(), l):
        return f"{base} — {t[:34]}"
    return base


def format_sub_label(lang: str, title: str, idx: int, is_forced: bool) -> str:
    l = (lang or "").strip().lower()
    t = (title or "").strip()
    base = LANG_LABELS.get(l, l.upper() if l else f"Sous-titre #{idx + 1}")
    if is_forced:
        return f"{base} — Forcés / Panneaux (MKV)"
    t_low = t.lower()
    if t and t_low not in (base.lower(), l, "full", "complet", "complete", "normal", "standard"):
        return f"{base} — {t[:30]} (MKV)"
    return f"{base} — Complet (MKV)"


def to_hls_iso_lang(lang: str) -> str:
    l = re.sub(r"[^a-z]", "", (lang or "").lower())
    if l in ISO_HLS_MAP:
        return ISO_HLS_MAP[l]
    if 2 <= len(l) <= 3:
        return l
    return "und"


def decode_subtitle_bytes(raw: bytes) -> str:
    if raw[:2] == b"\x1f\x8b":
        try:
            raw = gzip.decompress(raw)
        except Exception:
            pass
    if raw[:2] in (b"\xff\xfe", b"\xfe\xff"):
        try:
            return raw.decode("utf-16")
        except Exception:
            pass
    for enc in ("utf-8-sig", "cp1252", "latin-1"):
        try:
            return raw.decode(enc)
        except Exception:
            continue
    return raw.decode("utf-8", errors="replace")


def _probe_with_ffprobe(direct_url: str) -> dict | None:
    """Analyse ultra-fiable via ffprobe (gère parfaitement TLS/HTTPS sur Linux/Docker/Render sans jamais retomber en unknown)."""
    if not FFPROBE_EXE:
        return None
    cmd = [
        FFPROBE_EXE,
        "-v", "quiet",
        "-print_format", "json",
        "-show_format",
        "-show_streams",
        "-probesize", "350000",
        "-analyzeduration", "600000",
        "-user_agent", "Mozilla/5.0",
        direct_url,
    ]
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=6)
        if res.returncode != 0 or not res.stdout.strip():
            return None
        data = json.loads(res.stdout)
        streams = data.get("streams") or []
        fmt = data.get("format") or {}
        info = {
            "v_codec": "unknown",
            "pix_fmt": "unknown",
            "has_audio": False,
            "default_audio_idx": 0,
            "audio_tracks": [],
            "subtitle_tracks": [],
            "duration": float(fmt.get("duration") or 0.0),
        }
        v_streams = [s for s in streams if s.get("codec_type") == "video"]
        v_start_sec = 0.0
        if v_streams:
            v0 = v_streams[0]
            info["v_codec"] = (v0.get("codec_name") or "unknown").lower()
            info["pix_fmt"] = (v0.get("pix_fmt") or "unknown").lower()
            try:
                v_start_sec = float(v0.get("start_time") or 0.0)
            except Exception:
                v_start_sec = 0.0
        info["video_start_sec"] = v_start_sec

        a_streams = [s for s in streams if s.get("codec_type") == "audio"]
        if a_streams:
            info["has_audio"] = True
            tracks = []
            fr_idx = None
            fr_ad_fallback_idx = None
            for i, s in enumerate(a_streams):
                tags = s.get("tags") or {}
                disp = s.get("disposition") or {}
                lang = (tags.get("language") or tags.get("LANGUAGE") or "").lower()
                title = (tags.get("title") or tags.get("TITLE") or "").strip()
                a_codec = (s.get("codec_name") or "").lower()
                a_ch = int(s.get("channels") or 0)
                try:
                    a_start_sec = float(s.get("start_time") or 0.0)
                    av_off_ms = int(round((a_start_sec - v_start_sec) * 1000.0))
                    if abs(av_off_ms) > 12000:
                        av_off_ms = 0
                except Exception:
                    av_off_ms = 0
                is_fr = is_french_meta(lang, title)
                is_ad = is_audio_desc_meta(disp, title)
                tracks.append({
                    "index": i,
                    "lang": lang or "und",
                    "title": title,
                    "label": format_audio_label(lang, title, i, is_ad=is_ad),
                    "codec": a_codec,
                    "channels": a_ch,
                    "avOffsetMs": av_off_ms,
                    "isFrench": is_fr,
                    "isAudioDesc": is_ad,
                })
                if is_fr:
                    if not is_ad and fr_idx is None:
                        fr_idx = i
                    elif is_ad and fr_ad_fallback_idx is None:
                        fr_ad_fallback_idx = i
            info["audio_tracks"] = tracks
            info["default_audio_idx"] = fr_idx if fr_idx is not None else (fr_ad_fallback_idx if fr_ad_fallback_idx is not None else 0)

        s_streams = [s for s in streams if s.get("codec_type") == "subtitle"]
        sub_tracks = []
        for i, s in enumerate(s_streams):
            codec = (s.get("codec_name") or "").lower()
            if codec not in TEXT_SUB_CODECS:
                continue
            tags = s.get("tags") or {}
            disp = s.get("disposition") or {}
            lang = (tags.get("language") or tags.get("LANGUAGE") or "").lower()
            title = (tags.get("title") or tags.get("TITLE") or "").strip()
            is_fr = is_french_meta(lang, title)
            forced = bool(disp.get("forced")) or is_forced_sub(0, title)
            sub_tracks.append({
                "index": i,
                "lang": lang or "und",
                "title": title,
                "label": format_sub_label(lang, title, i, forced),
                "codec": codec,
                "isFrench": is_fr,
                "isForced": forced,
            })
        sub_tracks.sort(key=lambda x: (
            0 if (x["isFrench"] and not x["isForced"] and is_full_sub_title(x["title"])) else
            1 if (x["isFrench"] and not x["isForced"]) else
            2 if x["isFrench"] else
            3 if not x["isForced"] else 4,
            x["index"]
        ))
        info["subtitle_tracks"] = sub_tracks
        return info
    except Exception as e:
        log(f"[Probe/ffprobe] Avertissement : {e}")
        return None


def probe_media(direct_url: str) -> dict:
    """Analyse rapide du flux distant (ffprobe en priorité, repli PyAV). Ne met PAS en cache un résultat unknown."""
    cached = PROBE_CACHE.get(direct_url)
    if cached and (time.time() - cached[0] < 600):
        return cached[1]

    ff_info = _probe_with_ffprobe(direct_url)
    if ff_info and ff_info.get("v_codec") != "unknown":
        PROBE_CACHE[direct_url] = (time.time(), ff_info)
        return ff_info

    info = ff_info or {
        "v_codec": "unknown",
        "pix_fmt": "unknown",
        "has_audio": False,
        "default_audio_idx": 0,
        "audio_tracks": [],
        "subtitle_tracks": [],
        "duration": 0.0,
    }
    try:
        container = av.open(
            direct_url,
            options={
                "reconnect": "1",
                "reconnect_streamed": "1",
                "user_agent": "Mozilla/5.0",
                "probesize": "250000",
                "analyzeduration": "250000",
            },
            timeout=8.0,
        )
        try:
            if container.duration:
                info["duration"] = container.duration / 1_000_000.0
            v_streams = [s for s in container.streams if s.type == "video"]
            v_start_sec = 0.0
            if v_streams:
                v0 = v_streams[0]
                info["v_codec"] = (getattr(v0.codec_context, "name", None) or "unknown").lower()
                info["pix_fmt"] = (getattr(v0.codec_context, "pix_fmt", None) or "unknown").lower()
                try:
                    if v0.start_time is not None and v0.time_base is not None:
                        v_start_sec = float(v0.start_time * v0.time_base)
                except Exception:
                    v_start_sec = 0.0
            info["video_start_sec"] = v_start_sec

            a_streams = [s for s in container.streams if s.type == "audio"]
            if a_streams:
                info["has_audio"] = True
                tracks = []
                fr_idx = None
                fr_ad_fallback_idx = None
                for i, s in enumerate(a_streams):
                    lang = (s.metadata.get("language") or "").lower()
                    title = (s.metadata.get("title") or "").strip()
                    disp = int(getattr(s, "disposition", 0) or 0)
                    a_codec = (getattr(s.codec_context, "name", None) or "").lower()
                    a_ch = int(getattr(s.codec_context, "channels", 0) or 0)
                    av_off_ms = 0
                    try:
                        if s.start_time is not None and s.time_base is not None:
                            a_start_sec = float(s.start_time * s.time_base)
                            av_off_ms = int(round((a_start_sec - v_start_sec) * 1000.0))
                            if abs(av_off_ms) > 12000:
                                av_off_ms = 0
                    except Exception:
                        av_off_ms = 0
                    is_fr = is_french_meta(lang, title)
                    is_ad = is_audio_desc_meta(disp, title)
                    label = format_audio_label(lang, title, i, is_ad=is_ad)
                    tracks.append({
                        "index": i,
                        "lang": lang or "und",
                        "title": title,
                        "label": label,
                        "codec": a_codec,
                        "channels": a_ch,
                        "avOffsetMs": av_off_ms,
                        "isFrench": is_fr,
                        "isAudioDesc": is_ad,
                    })
                    if is_fr:
                        if not is_ad and fr_idx is None:
                            fr_idx = i
                        elif is_ad and fr_ad_fallback_idx is None:
                            fr_ad_fallback_idx = i
                info["audio_tracks"] = tracks
                info["default_audio_idx"] = fr_idx if fr_idx is not None else (fr_ad_fallback_idx if fr_ad_fallback_idx is not None else 0)

            s_streams = [s for s in container.streams if s.type == "subtitle"]
            sub_tracks = []
            for i, s in enumerate(s_streams):
                codec = (getattr(s.codec_context, "name", None) or "").lower()
                if codec not in TEXT_SUB_CODECS:
                    continue
                lang = (s.metadata.get("language") or "").lower()
                title = (s.metadata.get("title") or "").strip()
                disp = int(getattr(s, "disposition", 0) or 0)
                is_fr = is_french_meta(lang, title)
                forced = is_forced_sub(disp, title)
                label = format_sub_label(lang, title, i, forced)
                sub_tracks.append({
                    "index": i,
                    "lang": lang or "und",
                    "title": title,
                    "label": label,
                    "codec": codec,
                    "isFrench": is_fr,
                    "isForced": forced,
                })
            # Priorité absolue : 0 = FR complet explicite, 1 = FR non-forcé, 2 = FR forcé/panneaux, 3 = autre non-forcé, 4 = autre forcé
            sub_tracks.sort(key=lambda x: (
                0 if (x["isFrench"] and not x["isForced"] and is_full_sub_title(x["title"])) else
                1 if (x["isFrench"] and not x["isForced"]) else
                2 if x["isFrench"] else
                3 if not x["isForced"] else 4,
                x["index"]
            ))
            info["subtitle_tracks"] = sub_tracks
        finally:
            container.close()
    except Exception as e:
        log(f"[Probe] Avertissement : {e}")

    if info.get("v_codec") != "unknown":
        PROBE_CACHE[direct_url] = (time.time(), info)
    return info


def _probe_ad_fast(direct_url: str) -> list[dict]:
    """Sonde ultra-légère des pistes audio uniquement (64 Ko probesize, 4.5s max) pour accélérer 4x la recherche Audiodescription."""
    pc = PROBE_CACHE.get(direct_url)
    if pc and (time.time() - pc[0] < 600):
        return pc[1].get("audio_tracks") or []
    if FFPROBE_EXE:
        cmd = [
            FFPROBE_EXE,
            "-v", "quiet",
            "-print_format", "json",
            "-select_streams", "a",
            "-show_entries", "stream=index,codec_name,channels:stream_disposition=visual_impaired,descriptions:stream_tags=language,title,LANGUAGE,TITLE",
            "-probesize", "65536",
            "-analyzeduration", "250000",
            "-user_agent", "Mozilla/5.0",
            direct_url,
        ]
        try:
            res = subprocess.run(cmd, capture_output=True, text=True, timeout=4.5)
            if res.returncode == 0 and res.stdout.strip():
                data = json.loads(res.stdout)
                a_streams = data.get("streams") or []
                tracks = []
                for i, s in enumerate(a_streams):
                    tags = s.get("tags") or {}
                    disp = s.get("disposition") or {}
                    lang = (tags.get("language") or tags.get("LANGUAGE") or "").lower()
                    title = (tags.get("title") or tags.get("TITLE") or "").strip()
                    is_fr = is_french_meta(lang, title)
                    is_ad = is_audio_desc_meta(disp, title)
                    tracks.append({
                        "index": i,
                        "lang": lang or "und",
                        "title": title,
                        "label": format_audio_label(lang, title, i, is_ad=is_ad),
                        "codec": (s.get("codec_name") or "").lower(),
                        "channels": int(s.get("channels") or 0),
                        "isFrench": is_fr,
                        "isAudioDesc": is_ad,
                    })
                if tracks:
                    return tracks
        except Exception:
            pass
    info = probe_media(direct_url)
    return info.get("audio_tracks") or []


def find_audio_desc_stream(urls: list[str], lang: str = "fr") -> dict:
    """Sonde en parallèle (10 workers, 64 Ko/flux) les sources candidates pour trouver quasi-instantanément la 1re piste Audiodescription FR (AD)."""
    clean_urls = [u for u in (urls or []) if isinstance(u, str) and u.startswith(("http://", "https://"))][:14]
    if not clean_urls:
        return {"ok": True, "found": False, "probedCount": 0}

    want_fr = (lang or "fr").lower().startswith("fr")
    scan_key = hashlib.sha1(("|".join(clean_urls) + f"|{lang}").encode("utf-8")).hexdigest()[:16]
    cached_scan = AD_SCAN_CACHE.get(scan_key)
    if cached_scan and (time.time() - cached_scan[0] < 1800):
        out = dict(cached_scan[1])
        out["cached"] = True
        return out

    def _match_ad(tracks: list[dict]) -> dict | None:
        for tr in tracks or []:
            if not tr.get("isAudioDesc"):
                continue
            if want_fr and not (tr.get("isFrench") or is_french_meta(tr.get("lang", ""), tr.get("title", ""))):
                continue
            return tr
        return None

    # 1) Vérification instantanée dans le PROBE_CACHE (< 2 ms)
    for idx, u in enumerate(clean_urls):
        rc = REDIRECT_CACHE.get(u)
        direct = rc[1] if (rc and time.time() - rc[0] < 300) else u
        pc = PROBE_CACHE.get(direct)
        if pc and (time.time() - pc[0] < 600):
            hit = _match_ad(pc[1].get("audio_tracks") or [])
            if hit:
                res_obj = {
                    "ok": True,
                    "found": True,
                    "streamIndex": idx,
                    "audioIndex": hit["index"],
                    "audioLabel": hit["label"],
                    "audioTracks": pc[1].get("audio_tracks") or [],
                    "probedCount": idx + 1,
                    "cached": True,
                }
                AD_SCAN_CACHE[scan_key] = (time.time(), res_obj)
                return res_obj

    # 2) Sondage parallèle ultra-rapide (10 workers, 64 Ko probesize, arrêt anticipé dès le 1er flux AD FR trouvé)
    found_result = None
    probed_count = 0
    stop_evt = threading.Event()

    def _probe_one(idx: int, u: str):
        if stop_evt.is_set():
            return None
        try:
            direct = resolve_direct_url(u)
            if stop_evt.is_set():
                return None
            tracks = _probe_ad_fast(direct)
            hit = _match_ad(tracks)
            if hit:
                stop_evt.set()
                return {
                    "ok": True,
                    "found": True,
                    "streamIndex": idx,
                    "audioIndex": hit["index"],
                    "audioLabel": hit["label"],
                    "audioTracks": tracks,
                }
        except Exception as e:
            log(f"[AD-Scan] Flux #{idx} ignoré : {e}")
        return None

    with concurrent.futures.ThreadPoolExecutor(max_workers=10) as ex:
        futs = {ex.submit(_probe_one, idx, u): idx for idx, u in enumerate(clean_urls)}
        try:
            for fut in concurrent.futures.as_completed(futs, timeout=12.0):
                probed_count += 1
                try:
                    res = fut.result()
                except Exception:
                    res = None
                if res and res.get("found") and found_result is None:
                    found_result = res
                    stop_evt.set()
                    break
        except concurrent.futures.TimeoutError:
            stop_evt.set()

    if found_result:
        found_result["probedCount"] = probed_count
        AD_SCAN_CACHE[scan_key] = (time.time(), found_result)
        log(f"[AD-Scan] Trouvé flux #{found_result['streamIndex']} piste #{found_result['audioIndex']} ({found_result['audioLabel']}) après {probed_count} sondes")
        return found_result

    not_found = {"ok": True, "found": False, "probedCount": probed_count}
    if probed_count >= len(clean_urls):
        AD_SCAN_CACHE[scan_key] = (time.time(), not_found)
    log(f"[AD-Scan] Aucune audiodescription FR trouvée parmi {len(clean_urls)} sources ({probed_count} sondées)")
    return not_found


def prewarm_ad_scan_async(urls: list[str], lang: str = "fr"):
    clean_urls = [u for u in (urls or []) if isinstance(u, str) and u.startswith(("http://", "https://"))][:10]
    if not clean_urls:
        return
    scan_key = hashlib.sha1(("|".join(clean_urls) + f"|{lang}").encode("utf-8")).hexdigest()[:16]
    if scan_key in AD_SCAN_CACHE and (time.time() - AD_SCAN_CACHE[scan_key][0] < 1800):
        return
    with AD_PREWARM_LOCK:
        if scan_key in AD_PREWARM_IN_FLIGHT:
            return
        AD_PREWARM_IN_FLIGHT.add(scan_key)

    def _bg():
        try:
            find_audio_desc_stream(clean_urls, lang=lang)
        finally:
            with AD_PREWARM_LOCK:
                AD_PREWARM_IN_FLIGHT.discard(scan_key)

    threading.Thread(target=_bg, daemon=True).start()


def pick_audio_index_for_mode(tracks: list[dict], default_idx: int, lang_mode: str = "", orig_lang: str = "", is_anim: bool = False) -> int:
    """Sélectionne directement la bonne piste audio dès le 1er /hls/start (AD, VF non-AD ou vraie VO japonaise/coréenne/etc.)."""
    if not tracks or not lang_mode:
        return default_idx
    lm = lang_mode.strip().lower()
    clean = [t for t in tracks if "comment" not in (t.get("title") or "").lower() and "director" not in (t.get("title") or "").lower()]
    pool = clean or tracks

    if lm == "ad":
        for t in pool:
            if t.get("isFrench") and t.get("isAudioDesc"):
                return t["index"]
        return default_idx

    if lm == "vf":
        fr_non_ad = [t for t in pool if t.get("isFrench") and not t.get("isAudioDesc")]
        for t in fr_non_ad:
            lbl = (t.get("label") or "").lower()
            if "vff" in lbl or "truefrench" in lbl:
                return t["index"]
        for t in fr_non_ad:
            if "vfq" not in (t.get("label") or "").lower():
                return t["index"]
        if fr_non_ad:
            return fr_non_ad[0]["index"]
        return default_idx

    if lm == "vostfr":
        non_ad = [t for t in pool if not t.get("isAudioDesc")]
        vo_pool = non_ad or pool
        ol = (orig_lang or "").strip().lower()
        if ol in ("fr", "fre", "fra"):
            return pick_audio_index_for_mode(tracks, default_idx, "vf", "", False)

        def _matches_iso(iso: str, tr: dict) -> bool:
            l = (tr.get("lang") or "").lower()
            lbl = (tr.get("label") or "").lower()
            if iso in ("ja", "jp", "jpn"):
                return l in ("ja", "jpn", "jap") or "japon" in lbl or "japan" in lbl
            if iso in ("ko", "kor"):
                return l in ("ko", "kor") or "coréen" in lbl or "korean" in lbl
            if iso in ("zh", "zho", "chi"):
                return l in ("zh", "zho", "chi") or "chinois" in lbl or "chinese" in lbl
            if iso in ("en", "eng"):
                return l in ("en", "eng") or "anglais" in lbl or "english" in lbl
            if iso in ("es", "spa"):
                return l in ("es", "spa") or "espagnol" in lbl or "spanish" in lbl
            if iso in ("de", "deu", "ger"):
                return l in ("de", "deu", "ger") or "allemand" in lbl or "german" in lbl
            if iso in ("it", "ita"):
                return l in ("it", "ita") or "italien" in lbl or "italian" in lbl
            return l.startswith(iso) or iso in lbl

        if ol:
            for t in vo_pool:
                if _matches_iso(ol, t):
                    return t["index"]
        asian = [t for t in vo_pool if _matches_iso("ja", t) or _matches_iso("ko", t) or _matches_iso("zh", t)]
        if asian and (is_anim or not ol):
            return asian[0]["index"]
        if ol != "en":
            non_fr_en = [t for t in vo_pool if not t.get("isFrench") and not _matches_iso("en", t)]
            if non_fr_en:
                return non_fr_en[0]["index"]
        non_fr = [t for t in vo_pool if not t.get("isFrench")]
        if non_fr:
            return non_fr[0]["index"]
    return default_idx


def prewarm_url_async(url: str):
    """Résout la redirection CDN + analyse rapide en arrière-plan avant le clic Lecture."""
    with PREWARM_LOCK:
        if url in PREWARM_IN_FLIGHT:
            return
        cached = REDIRECT_CACHE.get(url)
        if cached and (time.time() - cached[0] < 300):
            direct = cached[1]
            pc = PROBE_CACHE.get(direct)
            if pc and (time.time() - pc[0] < 600):
                return
        PREWARM_IN_FLIGHT.add(url)

    def _worker():
        try:
            t0 = time.time()
            direct = resolve_direct_url(url)
            probe_media(direct)
            log(f"[Prewarm] Prêt en {time.time() - t0:.2f}s")
        except Exception:
            pass
        finally:
            with PREWARM_LOCK:
                PREWARM_IN_FLIGHT.discard(url)

    threading.Thread(target=_worker, daemon=True).start()


def stop_session(sid: str):
    sess = SESSIONS.pop(sid, None)
    if not sess:
        return
    proc = sess.get("proc")
    if proc and proc.poll() is None:
        if sess.get("paused_by_guard") and hasattr(signal, "SIGCONT"):
            try:
                os.kill(proc.pid, signal.SIGCONT)
            except Exception:
                pass
            sess["paused_by_guard"] = False
        try:
            proc.terminate()
            proc.wait(timeout=2)
        except Exception:
            try:
                proc.kill()
            except Exception:
                pass
    lf = sess.get("log_file")
    if lf:
        try:
            lf.close()
        except Exception:
            pass
    sdir = sess.get("dir")
    if sdir and pathlib.Path(sdir).exists():
        shutil.rmtree(sdir, ignore_errors=True)


def _cloud_ram_guard_loop():
    """Purge glissante douce de /tmp sur Render Free (512 Mo) sans JAMAIS SIGSTOP ffmpeg (zéro coupure toutes les 2s !)."""
    seg_re = re.compile(r"seg_(?:vid_)?(\d+)\.(?:ts|m4s)$")
    prune_water = 55 * 1024 * 1024
    hard_water = 160 * 1024 * 1024
    while True:
        time.sleep(2.0)
        try:
            with SESSIONS_LOCK:
                snapshot = list(SESSIONS.values())
            for sess in snapshot:
                sdir_str = sess.get("dir")
                if not sdir_str:
                    continue
                sdir = pathlib.Path(sdir_str)
                if not sdir.is_dir():
                    continue
                last_seg = int(sess.get("last_seg_num", 0) or 0)
                seg_files = []
                total_bytes = 0
                for entry in sdir.iterdir():
                    m = seg_re.search(entry.name)
                    if not m:
                        continue
                    try:
                        sz = entry.stat().st_size
                    except OSError:
                        continue
                    seg_files.append((int(m.group(1)), entry, sz))
                    total_bytes += sz

                if total_bytes > prune_water and seg_files:
                    seg_files.sort(key=lambda x: x[0])
                    max_idx = seg_files[-1][0]
                    cutoff = max(last_seg - 14, max_idx - 22 if total_bytes > hard_water else -1)
                    if cutoff > 0:
                        for idx, fpath, sz in seg_files:
                            if idx < cutoff:
                                try:
                                    fpath.unlink()
                                    total_bytes -= sz
                                except OSError:
                                    pass
        except Exception as e:
            log(f"[RAMGuard] Avertissement : {e}")


def cleanup_old_sessions(keep_sid: str | None = None):
    now = time.time()
    max_other = 0 if IS_CLOUD_ENV else 2
    idle_limit = 240 if IS_CLOUD_ENV else 600
    ordered = sorted(SESSIONS.items(), key=lambda kv: kv[1].get("last_access", 0))
    to_remove = []
    for sid, s in ordered:
        if sid == keep_sid:
            continue
        if now - s.get("last_access", 0) > idle_limit:
            to_remove.append(sid)
    remaining = [sid for sid, _ in ordered if sid != keep_sid and sid not in to_remove]
    while len(remaining) > max_other:
        to_remove.append(remaining.pop(0))
    for sid in to_remove:
        stop_session(sid)


def _audio_encode_args(track_meta: dict, out_idx: int | None = None, force_resync: bool = False) -> list[str]:
    av_off = abs(int(track_meta.get("avOffsetMs") or 0))
    need_sync = force_resync or av_off >= 90
    is_direct_aac = (
        not need_sync
        and track_meta.get("codec") == "aac"
        and 0 < int(track_meta.get("channels") or 0) <= 2
    )
    bitrate = "128k" if IS_CLOUD_ENV else "192k"
    aresample_filter = "aresample=async=1000:min_hard_comp=0.100:first_pts=0"
    if out_idx is None:
        return ["-c:a", "copy"] if is_direct_aac else ["-c:a", "aac", "-ac", "2", "-b:a", bitrate, "-ar", "48000", "-af", aresample_filter]
    sel = f":a:{out_idx}"
    if is_direct_aac:
        return [f"-c{sel}", "copy"]
    return [f"-c{sel}", "aac", f"-ac{sel}", "2", f"-b{sel}", bitrate, f"-ar{sel}", "48000", f"-filter{sel}", aresample_filter]


def build_master_playlist(sess: dict) -> str:
    """Génère un master.m3u8 RFC 8216 100 % complet (même quand ffmpeg n'a pas le bitrate en -c:v copy)."""
    mux_tracks = sess.get("mux_audio_tracks") or []
    chosen_audio = sess.get("selected_audio", 0)
    mode = sess.get("mode") or ""
    codecs = 'hvc1.1.6.L120.90,mp4a.40.2' if "hevc" in mode else 'avc1.640028,mp4a.40.2'
    used_names: dict[str, int] = {}

    def unique_name(label: str) -> str:
        clean = label.replace('"', "'").strip() or "Audio"
        cnt = used_names.get(clean, 0) + 1
        used_names[clean] = cnt
        return clean if cnt == 1 else f"{clean} #{cnt}"

    lines = ["#EXTM3U", "#EXT-X-VERSION:7", "#EXT-X-INDEPENDENT-SEGMENTS"]
    for k, tr in enumerate(mux_tracks):
        nice = unique_name(tr.get("label") or f"Audio #{k + 1}")
        iso = to_hls_iso_lang(tr.get("lang", "und"))
        is_def = "YES" if tr.get("index") == chosen_audio else "NO"
        ch = int(tr.get("channels") or 2)
        if ch <= 0:
            ch = 2
        ch = min(ch, 2)  # ffmpeg downmix en stéréo sauf copy AAC <= 2ch
        lines.append(
            f'#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="group_aud",NAME="{nice}",'
            f'LANGUAGE="{iso}",DEFAULT={is_def},AUTOSELECT=YES,CHANNELS="{ch}",'
            f'URI="stream_aud{k}.m3u8"'
        )
    lines.append(f'#EXT-X-STREAM-INF:BANDWIDTH=4500000,AVERAGE-BANDWIDTH=3000000,CODECS="{codecs}",AUDIO="group_aud"')
    lines.append("stream_vid.m3u8")
    return "\n".join(lines) + "\n"


_BLOCKED_MEDIA_EXT_RE = re.compile(r"\.(?:torrent|exe|msi|apk|dmg|pkg|bat|cmd|sh|scr|vbs|jar|iso|dll|com)(?:$|[?#])", re.I)
_PRIVATE_HOST_RE = re.compile(r"^(?:localhost|0\.0\.0\.0|127\.|10\.|192\.168\.|169\.254\.|172\.(?:1[6-9]|2\d|3[01])\.|\[::1\]|::1|fc00:|fe80:)", re.I)


def _assert_safe_media_url(raw_url: str) -> None:
    u = (raw_url or "").strip()
    low = u.lower()
    if not u or low.startswith(("magnet:", "bittorrent:", "udp:", "dht:", "file:", "javascript:", "data:")):
        raise ValueError("URL bloquée par le Bouclier Anti-P2P")
    parsed = urllib.parse.urlparse(u)
    if parsed.scheme.lower() not in ("https", "http"):
        raise ValueError("Protocole non autorisé (HTTPS requis)")
    host = (parsed.hostname or "").lower()
    if not host or _PRIVATE_HOST_RE.match(host):
        raise ValueError("Hôte privé/local interdit")
    if _BLOCKED_MEDIA_EXT_RE.search(parsed.path or "") or "btih:" in low:
        raise ValueError("Flux P2P ou fichier non média bloqué")


def start_hls_session(url: str, audio_idx: int | None = None, start_sec: float = 0.0, single_audio: bool = False, lang_mode: str = "", orig_lang: str = "", is_anim: bool = False, skip_subs: bool = False, allow_hevc: bool = True) -> dict:
    _assert_safe_media_url(url)
    direct_url = resolve_direct_url(url)
    _assert_safe_media_url(direct_url)
    info = probe_media(direct_url)
    tracks = info["audio_tracks"]
    sub_tracks = info["subtitle_tracks"]
    chosen_audio = pick_audio_index_for_mode(tracks, info["default_audio_idx"], lang_mode=lang_mode, orig_lang=orig_lang, is_anim=is_anim)
    if audio_idx is not None and 0 <= audio_idx < max(len(tracks), 1):
        chosen_audio = audio_idx
    start_sec = max(0.0, float(start_sec or 0.0))
    if info["duration"] > 30.0 and start_sec >= info["duration"] - 15.0:
        start_sec = 0.0

    use_multi = info["has_audio"] and len(tracks) > 1 and not single_audio
    hevc_tag = "hevc1" if allow_hevc else "hevc0"
    if use_multi:
        key_str = f"{url}|multi|def={chosen_audio}|t={int(start_sec)}|{hevc_tag}"
    else:
        key_str = f"{url}|single|a={chosen_audio}|t={int(start_sec)}|{hevc_tag}"
    sid = hashlib.sha1(key_str.encode("utf-8")).hexdigest()[:12]

    with SESSIONS_LOCK:
        existing = SESSIONS.get(sid)
        if existing:
            pl_name = existing.get("playlist_name", "index.m3u8")
            playlist = pathlib.Path(existing["dir"]) / pl_name
            proc = existing.get("proc")
            if playlist.exists() and (proc is None or proc.poll() is None or existing.get("subs_ready_flag")):
                existing["last_access"] = time.time()
                return existing
            if playlist.exists():
                existing["last_access"] = time.time()
                return existing
            stop_session(sid)

    sdir = HLS_ROOT / sid
    if sdir.exists():
        shutil.rmtree(sdir, ignore_errors=True)
    sdir.mkdir(parents=True, exist_ok=True)

    v_codec = info["v_codec"]
    pix_fmt = info["pix_fmt"]

    will_copy_video = (
        (v_codec in ("h264", "unknown") and pix_fmt in ("yuv420p", "yuvj420p", "unknown"))
        or (allow_hevc and v_codec in ("hevc", "h265"))
    )

    is_fast_copy = will_copy_video
    cmd = [
        FFMPEG_EXE,
        "-hide_banner",
        "-loglevel", "warning",
        "-probesize", "262144" if is_fast_copy else "750000",
        "-analyzeduration", "350000" if is_fast_copy else "700000",
        "-fflags", "+discardcorrupt+nobuffer+fastseek" if is_fast_copy else "+discardcorrupt",
        "-copyts",
        "-reconnect", "1",
        "-reconnect_streamed", "1",
        "-reconnect_delay_max", "5",
        "-user_agent", "Mozilla/5.0",
    ]
    if start_sec >= 2.0:
        if will_copy_video:
            # CRITIQUE SYNCHRO A/V : -noaccurate_seek avant -ss cale vidéo ET audio sur la MÊME keyframe !
            # Sans ce flag, ffmpeg coupe l'audio à start_sec mais démarre la vidéo 2-4s plus tôt -> décalage A/V !
            cmd += ["-noaccurate_seek"]
        cmd += ["-ss", f"{start_sec:.2f}"]
    cmd += ["-i", direct_url]

    # Segments 4s (1s init) : 2x moins d'I/O disque et de polling hls.js -> lecture continue sans micro-coupures !
    max_mux_tracks = 2 if IS_CLOUD_ENV else 4
    hls_seg_time = "4" if IS_CLOUD_ENV else "3"
    hls_init_time = "1"

    # Sur Cloud, nettoyer immédiatement les anciennes sessions AVANT de démarrer ffmpeg pour libérer toute la RAM
    if IS_CLOUD_ENV:
        with SESSIONS_LOCK:
            cleanup_old_sessions(keep_sid=sid)

    cmd += ["-map", "0:v:0"]
    mux_tracks: list[dict] = []
    if use_multi:
        selected = list(tracks[:max_mux_tracks])
        if all(t["index"] != chosen_audio for t in selected):
            picked = next((t for t in tracks if t["index"] == chosen_audio), None)
            if picked:
                selected[-1] = picked
                selected.sort(key=lambda x: x["index"])
        mux_tracks = selected
        for tr in mux_tracks:
            cmd += ["-map", f"0:a:{tr['index']}"]
    else:
        if info["has_audio"]:
            cmd += ["-map", f"0:a:{chosen_audio}"]
            if 0 <= chosen_audio < len(tracks):
                mux_tracks = [tracks[chosen_audio]]
        else:
            cmd += ["-map", "0:a:0?"]

    cmd += ["-max_muxing_queue_size", "1024", "-muxdelay", "0", "-muxpreload", "0"]

    need_init_mp4 = False
    playlist_name = "master.m3u8" if use_multi else "index.m3u8"

    if use_multi:
        if v_codec in ("h264", "unknown") and pix_fmt in ("yuv420p", "yuvj420p", "unknown"):
            mode = "copy-h264-multi"
            cmd += ["-c:v", "copy"]
        elif allow_hevc and v_codec in ("hevc", "h265"):
            mode = "copy-hevc-multi"
            cmd += ["-c:v", "copy", "-tag:v", "hvc1"]
        else:
            mode = f"transcode-h264-multi({v_codec}/{pix_fmt})"
            if IS_CLOUD_ENV:
                cmd += ["-vf", "scale=-2:'min(720,ih)'"]
            cmd += [
                "-c:v", "libx264", "-preset", "ultrafast", "-tune", "zerolatency",
                "-crf", "24" if IS_CLOUD_ENV else "23", "-pix_fmt", "yuv420p", "-profile:v", "high",
                "-level", "4.1", "-g", "48", "-keyint_min", "24",
            ]
        for k, tr in enumerate(mux_tracks):
            cmd += _audio_encode_args(tr, out_idx=k)

        vsm_parts = [
            f"a:{k},agroup:aud,language:{to_hls_iso_lang(tr.get('lang', 'und'))},name:aud{k},default:{'YES' if tr['index'] == chosen_audio else 'NO'}"
            for k, tr in enumerate(mux_tracks)
        ]
        vsm_parts.append("v:0,agroup:aud,name:vid")

        cmd += [
            "-f", "hls",
            "-hls_init_time", hls_init_time,
            "-hls_time", hls_seg_time,
            "-hls_list_size", "0",
            "-hls_playlist_type", "event",
            "-hls_segment_type", "fmp4",
            "-hls_fmp4_init_filename", "init_%v.mp4",
            "-hls_flags", "independent_segments+temp_file",
            "-master_pl_name", "master.m3u8",
            "-var_stream_map", " ".join(vsm_parts),
            "-hls_segment_filename", "seg_%v_%05d.m4s",
            "stream_%v.m3u8",
        ]
    else:
        chosen_meta = tracks[chosen_audio] if 0 <= chosen_audio < len(tracks) else {}
        a_args = _audio_encode_args(chosen_meta, out_idx=None)
        if v_codec in ("h264", "unknown") and pix_fmt in ("yuv420p", "yuvj420p", "unknown"):
            mode = "copy-h264"
            cmd += [
                "-c:v", "copy", "-bsf:v", "h264_mp4toannexb", *a_args,
                "-f", "hls", "-hls_init_time", hls_init_time, "-hls_time", hls_seg_time,
                "-hls_list_size", "0", "-hls_playlist_type", "event",
                "-hls_flags", "independent_segments+temp_file",
                "-hls_segment_filename", "seg_%05d.ts", "index.m3u8",
            ]
        elif allow_hevc and v_codec in ("hevc", "h265"):
            mode = "copy-hevc"
            need_init_mp4 = True
            cmd += [
                "-c:v", "copy", "-tag:v", "hvc1", *a_args,
                "-f", "hls", "-hls_init_time", hls_init_time, "-hls_time", hls_seg_time,
                "-hls_list_size", "0", "-hls_playlist_type", "event",
                "-hls_segment_type", "fmp4", "-hls_fmp4_init_filename", "init.mp4",
                "-hls_flags", "independent_segments+temp_file",
                "-hls_segment_filename", "seg_%05d.m4s", "index.m3u8",
            ]
        else:
            mode = f"transcode-h264({v_codec}/{pix_fmt})"
            if IS_CLOUD_ENV:
                cmd += ["-vf", "scale=-2:'min(720,ih)'"]
            cmd += [
                "-c:v", "libx264", "-preset", "ultrafast", "-tune", "zerolatency",
                "-crf", "24" if IS_CLOUD_ENV else "23", "-pix_fmt", "yuv420p", "-profile:v", "high",
                "-level", "4.1", "-g", "48", "-keyint_min", "24", *a_args,
                "-f", "hls", "-hls_init_time", hls_init_time, "-hls_time", hls_seg_time,
                "-hls_list_size", "0", "-hls_playlist_type", "event",
                "-hls_flags", "independent_segments+temp_file",
                "-hls_segment_filename", "seg_%05d.ts", "index.m3u8",
            ]

    # Sur Cloud, n'extraire les sous-titres dans le même ffmpeg que si VOSTFR (2 pistes max) pour ne pas ralentir le démarrage vidéo !
    extracted_subs = []
    if not skip_subs and (not IS_CLOUD_ENV or (lang_mode or "").lower() == "vostfr"):
        max_subs = 2 if IS_CLOUD_ENV else 4
        for st in sub_tracks[:max_subs]:
            sub_fname = f"sub_{st['index']}.vtt"
            cmd += ["-map", f"0:s:{st['index']}", "-c:s", "webvtt", "-flush_packets", "1", "-f", "webvtt", sub_fname]
            extracted_subs.append({
                "index": st["index"],
                "lang": st["lang"],
                "label": st["label"],
                "isFrench": st["isFrench"],
                "isForced": st["isForced"],
                "url": f"/hls/{sid}/{sub_fname}",
            })

    log(f"[HLS] Session {sid} | mode={mode} | defAudio=#{chosen_audio} | mux={len(mux_tracks)} | subs={len(extracted_subs)} | ss={start_sec:.1f}s")
    log_path = sdir / "ffmpeg.log"
    log_file = open(log_path, "wb")
    proc = subprocess.Popen(cmd, cwd=str(sdir), stdout=subprocess.DEVNULL, stderr=log_file)

    sess = {
        "id": sid,
        "url": url,
        "dir": str(sdir),
        "proc": proc,
        "log_file": log_file,
        "mode": mode,
        "playlist_name": playlist_name,
        "selected_audio": chosen_audio,
        "audio_tracks": tracks,
        "mux_audio_tracks": mux_tracks,
        "subtitle_tracks": extracted_subs,
        "start_sec": start_sec,
        "subs_absolute": True,
        "duration": info["duration"],
        "last_access": time.time(),
    }

    deadline = time.time() + 22.0
    ready = False
    while time.time() < deadline:
        if use_multi:
            vid_p = sdir / "stream_vid.m3u8"
            init_vid = sdir / "init_vid.mp4"
            aud_inits_ok = all((sdir / f"init_aud{k}.mp4").is_file() and (sdir / f"stream_aud{k}.m3u8").is_file() for k in range(len(mux_tracks)))
            if vid_p.is_file() and init_vid.is_file() and aud_inits_ok:
                vtxt = vid_p.read_text(encoding="utf-8", errors="ignore")
                if "seg_vid_00000." in vtxt:
                    ready = True
                    break
        else:
            playlist_path = sdir / "index.m3u8"
            if playlist_path.exists():
                txt = playlist_path.read_text(encoding="utf-8", errors="ignore")
                has_seg = "seg_00000." in txt
                has_init = (not need_init_mp4) or (sdir / "init.mp4").is_file()
                if has_seg and has_init:
                    ready = True
                    break
        if proc.poll() is not None:
            break
        time.sleep(0.025)

    if not ready:
        err_tail = ""
        try:
            log_file.flush()
            err_tail = log_path.read_text(encoding="utf-8", errors="ignore")[-500:]
        except Exception:
            pass
        if proc.poll() is None:
            try:
                proc.terminate()
                proc.wait(timeout=2)
            except Exception:
                proc.kill()
        try:
            log_file.close()
        except Exception:
            pass
        shutil.rmtree(sdir, ignore_errors=True)
        # Repli automatique : si multi-audio échoue sur un fichier atypique, retente en single_audio
        if use_multi:
            log(f"[HLS] Mode multi-audio échoué ({sid}), repli single_audio...")
            return start_hls_session(url, audio_idx=audio_idx, start_sec=start_sec, single_audio=True, lang_mode=lang_mode, orig_lang=orig_lang, is_anim=is_anim, skip_subs=skip_subs, allow_hevc=allow_hevc)
        if start_sec >= 2.0:
            log(f"[HLS] Reprise ss={start_sec}s échouée, repli sur t=0s...")
            return start_hls_session(url, audio_idx=audio_idx, start_sec=0.0, single_audio=single_audio, lang_mode=lang_mode, orig_lang=orig_lang, is_anim=is_anim, skip_subs=skip_subs, allow_hevc=allow_hevc)
        log(f"[HLS] Échec démarrage session {sid}: {err_tail}")
        raise RuntimeError(f"HLS non démarré ({mode}): {err_tail.strip() or 'flux inaccessible'}")

    # Mesure le timestamp exact de la 1re keyframe de seg_00000.ts (2ms via PyAV) pour caler les sous-titres à 0.000s !
    try:
        seg0 = sdir / ("seg_vid_00000.m4s" if use_multi else ("seg_00000.m4s" if need_init_mp4 else "seg_00000.ts"))
        if seg0.is_file() and seg0.suffix == ".ts":
            with av.open(str(seg0)) as c0:
                v0 = next((st for st in c0.streams if st.type == "video" and st.start_time is not None), None)
                if v0 is not None:
                    exact_t0 = float(v0.start_time * v0.time_base)
                    if 0.0 <= exact_t0 < max(info["duration"] + 30.0, 86400.0):
                        sess["start_sec"] = round(exact_t0, 3)
    except Exception:
        pass

    with SESSIONS_LOCK:
        SESSIONS[sid] = sess
        cleanup_old_sessions(keep_sid=sid)

    log(f"[HLS] Session {sid} prête ({mode}) -> {playlist_name} !")
    return sess


def start_sub_extract_session(url: str) -> dict:
    """Extraction ultra-rapide des sous-titres texte MKV UNIQUEMENT (-vn -an : 0 % CPU vidéo, prêt en ~2s)."""
    direct_url = resolve_direct_url(url)
    info = probe_media(direct_url)
    sub_tracks = info["subtitle_tracks"]
    if not sub_tracks:
        return {"id": "", "subtitle_tracks": []}

    sid = "sub_" + hashlib.sha1(url.encode("utf-8")).hexdigest()[:12]
    with SESSIONS_LOCK:
        existing = SESSIONS.get(sid)
        if existing:
            existing["last_access"] = time.time()
            return existing

    sdir = HLS_ROOT / sid
    if sdir.exists():
        shutil.rmtree(sdir, ignore_errors=True)
    sdir.mkdir(parents=True, exist_ok=True)

    cmd = [
        FFMPEG_EXE,
        "-hide_banner",
        "-loglevel", "warning",
        "-probesize", "250000",
        "-analyzeduration", "250000",
        "-reconnect", "1",
        "-reconnect_streamed", "1",
        "-reconnect_delay_max", "5",
        "-user_agent", "Mozilla/5.0",
        "-i", direct_url,
        "-vn", "-an",
    ]
    extracted_subs = []
    for st in sub_tracks[:4]:
        sub_fname = f"sub_{st['index']}.vtt"
        cmd += ["-map", f"0:s:{st['index']}", "-c:s", "webvtt", "-flush_packets", "1", "-f", "webvtt", sub_fname]
        extracted_subs.append({
            "index": st["index"],
            "lang": st["lang"],
            "label": st["label"],
            "isFrench": st["isFrench"],
            "isForced": st["isForced"],
            "url": f"/hls/{sid}/{sub_fname}",
        })

    log(f"[SubExtract] Session {sid} | {len(extracted_subs)} pistes texte (-vn -an)")
    log_file = open(sdir / "ffmpeg.log", "wb")
    proc = subprocess.Popen(cmd, cwd=str(sdir), stdout=subprocess.DEVNULL, stderr=log_file)

    sess = {
        "id": sid,
        "url": url,
        "dir": str(sdir),
        "proc": proc,
        "log_file": log_file,
        "mode": "sub-only",
        "playlist_name": "",
        "selected_audio": 0,
        "audio_tracks": [],
        "mux_audio_tracks": [],
        "subtitle_tracks": extracted_subs,
        "start_sec": 0.0,
        "duration": info["duration"],
        "last_access": time.time(),
    }

    # Attend jusqu'à 8s que la 1re piste VTT contienne déjà des dialogues (ou que ffmpeg termine)
    first_vtt = sdir / f"sub_{sub_tracks[0]['index']}.vtt"
    deadline = time.time() + 8.0
    while time.time() < deadline:
        if first_vtt.is_file() and first_vtt.stat().st_size > 120:
            break
        if proc.poll() is not None:
            break
        time.sleep(0.15)

    with SESSIONS_LOCK:
        SESSIONS[sid] = sess
        cleanup_old_sessions(keep_sid=sid)
    return sess


def youtube_xml_to_vtt(xml_text: str) -> str:
    """Convertit un flux XML YouTube timedtext en WebVTT propre."""
    import html as _html
    lines = ["WEBVTT"]
    def _fmt(sec: float) -> str:
        ms = max(0, int(round(sec * 1000)))
        h, rem = divmod(ms, 3600000)
        m, rem = divmod(rem, 60000)
        s, ms_rem = divmod(rem, 1000)
        return f"{h:02d}:{m:02d}:{s:02d}.{ms_rem:03d}"
    for m in re.finditer(r'<text\s+[^>]*start="([0-9.]+)"[^>]*dur="([0-9.]+)"[^>]*>(.*?)</text>', xml_text or "", re.S):
        st = float(m.group(1))
        dur = float(m.group(2))
        txt = _html.unescape(re.sub(r"<[^>]+>", "", m.group(3))).strip()
        if txt:
            lines.append(f"{_fmt(st)} --> {_fmt(st + max(0.3, dur))}")
            lines.append(txt)
            lines.append("")
    return "\n".join(lines)


def rewrite_trailer_m3u8(raw_m3u8: str, base_url: str) -> str:
    """Réécrit les URLs googlevideo.com vers /trailer/hls?url=... et ne garde que H.264/AAC (avc1) si présent (évite vp09 in-TS bloqué par hls.js)."""
    raw_lines = (raw_m3u8 or "").splitlines()
    has_avc1 = any("avc1" in ln.lower() for ln in raw_lines if ln.startswith("#EXT-X-STREAM-INF"))
    out = []
    skip_next_uri = False
    def _wrap(u: str) -> str:
        abs_u = urllib.parse.urljoin(base_url, u.strip())
        return f"/trailer/hls?url={urllib.parse.quote(abs_u, safe='')}"
    for line in raw_lines:
        s = line.strip()
        if skip_next_uri:
            if s and not s.startswith("#"):
                skip_next_uri = False
                continue
            if not s:
                continue
            skip_next_uri = False
        if has_avc1 and s.startswith("#EXT-X-STREAM-INF") and "avc1" not in s.lower():
            skip_next_uri = True
            continue
        if not s:
            out.append(line)
        elif s.startswith("#"):
            if 'URI="' in line:
                line = re.sub(r'URI="([^"]+)"', lambda m: f'URI="{_wrap(m.group(1))}"', line)
            out.append(line)
        else:
            out.append(_wrap(s))
    return "\n".join(out) + "\n"


def resolve_youtube_trailer_ios(video_id: str) -> dict:
    """Résout une bande-annonce YouTube en flux HLS natif (.m3u8) + pistes sous-titres via Innertube IOS."""
    vid = re.sub(r"[^A-Za-z0-9_-]", "", str(video_id or ""))[:16]
    if len(vid) < 6:
        return {"ok": False, "error": "videoId invalide"}
    cached = TRAILER_RESOLVE_CACHE.get(vid)
    if cached and (time.time() - cached[0] < 1200):
        return cached[1]
    try:
        body = json.dumps({
            "videoId": vid,
            "context": {
                "client": {
                    "clientName": "IOS",
                    "clientVersion": "20.10.4",
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "hl": "fr",
                    "gl": "FR",
                }
            },
        }).encode("utf-8")
        req = urllib.request.Request(
            "https://www.youtube.com/youtubei/v1/player?prettyPrint=false",
            data=body,
            headers={
                "Content-Type": "application/json",
                "User-Agent": "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X; fr_FR)",
            },
        )
        with urllib.request.urlopen(req, timeout=8) as r:
            d = json.loads(r.read().decode("utf-8", errors="ignore"))
        status = (d.get("playabilityStatus") or {}).get("status")
        sd = d.get("streamingData") or {}
        hls_url = sd.get("hlsManifestUrl") or ""
        vd = d.get("videoDetails") or {}
        caps_raw = ((d.get("captions") or {}).get("playerCaptionsTracklistRenderer") or {}).get("captionTracks") or []
        captions = []
        for c in caps_raw:
            base_u = c.get("baseUrl") or ""
            if not base_u:
                continue
            lc = (c.get("languageCode") or "").lower()
            nm = (c.get("name") or {}).get("simpleText") or (
                "".join(x.get("text", "") for x in ((c.get("name") or {}).get("runs") or []))
            ) or lc.upper()
            captions.append({
                "lang": lc,
                "name": nm,
                "isFrench": lc.startswith("fr"),
                "isAuto": c.get("kind") == "asr",
                "url": f"/trailer/captions?url={urllib.parse.quote(base_u, safe='')}",
            })
        captions.sort(key=lambda x: (0 if (x["isFrench"] and not x["isAuto"]) else 1 if x["isFrench"] else 2 if not x["isAuto"] else 3))
        if status == "OK" and hls_url:
            res = {
                "ok": True,
                "videoId": vid,
                "title": vd.get("title") or "",
                "duration": int(vd.get("lengthSeconds") or 0),
                "hlsUrl": hls_url,
                "proxyHlsUrl": f"/trailer/hls?url={urllib.parse.quote(hls_url, safe='')}",
                "captions": captions,
            }
            TRAILER_RESOLVE_CACHE[vid] = (time.time(), res)
            return res
    except Exception:
        captions = []
        vd = {}

    # Repli ultra-fiable yt-dlp (100 % des vidéos YouTube -> master HLS H.264 + AAC !)
    try:
        import yt_dlp
        with yt_dlp.YoutubeDL({"quiet": True, "no_warnings": True, "skip_download": True}) as ydl:
            info = ydl.extract_info(f"https://www.youtube.com/watch?v={vid}", download=False)
        fmts = info.get("formats") or []
        murl = next(
            (f.get("manifest_url") for f in fmts if f.get("manifest_url") and str(f.get("vcodec") or "").startswith("avc1")),
            None,
        ) or next((f.get("manifest_url") for f in fmts if f.get("manifest_url")), None)
        if murl:
            if not captions:
                for src_key, is_auto in (("subtitles", False), ("automatic_captions", True)):
                    sub_map = info.get(src_key) or {}
                    for lc in ("fr", "fr-FR", "en", "en-US"):
                        entries = sub_map.get(lc) or []
                        vtt_e = next((e for e in entries if e.get("ext") == "vtt" and e.get("url")), None)
                        if vtt_e:
                            captions.append({
                                "lang": lc.lower(),
                                "name": "Français" if lc.lower().startswith("fr") else lc.upper(),
                                "isFrench": lc.lower().startswith("fr"),
                                "isAuto": is_auto,
                                "url": f"/trailer/captions?url={urllib.parse.quote(vtt_e['url'], safe='')}",
                            })
            res = {
                "ok": True,
                "videoId": vid,
                "title": info.get("title") or vd.get("title") or "",
                "duration": int(info.get("duration") or vd.get("lengthSeconds") or 0),
                "hlsUrl": murl,
                "proxyHlsUrl": f"/trailer/hls?url={urllib.parse.quote(murl, safe='')}",
                "captions": captions,
            }
            TRAILER_RESOLVE_CACHE[vid] = (time.time(), res)
            return res
    except Exception as e:
        log(f"[Trailer] yt-dlp fallback err ({vid}): {e}")
    return {"ok": False, "videoId": vid, "error": "Pas de flux HLS", "captions": captions}


def _fetch_json_quick(url: str, timeout: float = 5.5) -> dict:
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0", "Accept": "application/json"})
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.loads(r.read().decode("utf-8", errors="ignore"))
    except Exception:
        return {}


def _extract_yt_candidates_from_tmdb(videos: list) -> list[str]:
    scored = []
    for v in (videos or []):
        if str(v.get("site") or "").lower() != "youtube":
            continue
        k = re.sub(r"[^A-Za-z0-9_-]", "", str(v.get("key") or ""))
        if len(k) < 6:
            continue
        t = str(v.get("type") or "").lower()
        name = str(v.get("name") or "").lower()
        score = 0
        if t == "trailer":
            score += 40
        elif t == "teaser":
            score += 15
        if v.get("official"):
            score += 20
        if any(w in name for w in ("vf", "français", "francais", "bande-annonce", "bande annonce")):
            score += 15
        if "vost" in name:
            score -= 10
        scored.append((-score, k))
    scored.sort()
    seen, out = set(), []
    for _, k in scored:
        if k not in seen:
            seen.add(k)
            out.append(k)
    return out


def discover_trailers_vf_vo(item_id: str, item_type: str = "movie", tmdb_key: str = "") -> dict:
    """Découvre la bande-annonce VF en priorité et la VO en secours, puis résout leurs flux HLS directs."""
    norm_type = "series" if item_type in ("series", "tv", "anime") else "movie"
    cache_key = f"{norm_type}:{item_id}:{bool(tmdb_key)}"
    cached = TRAILER_DISCOVER_CACHE.get(cache_key)
    if cached and (time.time() - cached[0] < 1200):
        return cached[1]

    vf_ids: list[str] = []
    vo_ids: list[str] = []
    tmdb_ep = "tv" if norm_type == "series" else "movie"

    def _job_tmdb_api():
        if not tmdb_key:
            return [], []
        tid = ""
        if item_id.startswith("tmdb:"):
            tid = item_id[5:].split(":")[0]
        elif item_id.startswith("tt"):
            fd = _fetch_json_quick(f"https://api.themoviedb.org/3/find/{urllib.parse.quote(item_id)}?api_key={urllib.parse.quote(tmdb_key)}&external_source=imdb_id", 4.5)
            arr = fd.get("tv_results" if norm_type == "series" else "movie_results") or fd.get("movie_results") or fd.get("tv_results") or []
            if arr:
                tid = str(arr[0].get("id") or "")
        if not tid:
            return [], []
        fr_d = _fetch_json_quick(f"https://api.themoviedb.org/3/{tmdb_ep}/{tid}/videos?api_key={urllib.parse.quote(tmdb_key)}&language=fr-FR", 4.5)
        en_d = _fetch_json_quick(f"https://api.themoviedb.org/3/{tmdb_ep}/{tid}/videos?api_key={urllib.parse.quote(tmdb_key)}&language=en-US", 4.5)
        return _extract_yt_candidates_from_tmdb(fr_d.get("results")), _extract_yt_candidates_from_tmdb(en_d.get("results"))

    def _job_tmdb_public_fr():
        d = _fetch_json_quick(f"https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D/meta/{norm_type}/{urllib.parse.quote(item_id)}.json", 5.0)
        trs = ((d.get("meta") or {}).get("trailers")) or []
        out = []
        for t in trs:
            s = re.sub(r"[^A-Za-z0-9_-]", "", str(t.get("source") or ""))
            if len(s) >= 6 and s not in out:
                out.append(s)
        return out

    def _job_cinemeta_vo():
        d = _fetch_json_quick(f"https://v3-cinemeta.strem.io/meta/{norm_type}/{urllib.parse.quote(item_id)}.json", 5.0)
        trs = ((d.get("meta") or {}).get("trailers")) or []
        out = []
        for t in trs:
            s = re.sub(r"[^A-Za-z0-9_-]", "", str(t.get("source") or ""))
            if len(s) >= 6 and s not in out:
                out.append(s)
        return out

    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as ex:
        f_api = ex.submit(_job_tmdb_api)
        f_fr = ex.submit(_job_tmdb_public_fr)
        f_vo = ex.submit(_job_cinemeta_vo)
        try:
            api_vf, api_vo = f_api.result(timeout=6.0)
            vf_ids.extend(api_vf)
            vo_ids.extend(api_vo)
        except Exception:
            pass
        try:
            for k in f_fr.result(timeout=6.0):
                if k not in vf_ids:
                    vf_ids.append(k)
        except Exception:
            pass
        try:
            for k in f_vo.result(timeout=6.0):
                if k not in vo_ids:
                    vo_ids.append(k)
        except Exception:
            pass

    # Déduplique VO vs VF si un seul ID existe partout (si TMDB Public FR a renvoyé la VO faute de VF)
    vf_distinct = [k for k in vf_ids if k not in vo_ids] or vf_ids
    vo_distinct = [k for k in vo_ids if k not in vf_distinct] or vo_ids

    def _resolve_first(cands: list[str]):
        fallback_id = cands[0] if cands else ""
        for k in cands[:3]:
            r = resolve_youtube_trailer_ios(k)
            if r.get("ok"):
                return r
        return {"ok": False, "videoId": fallback_id} if fallback_id else None

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as ex:
        f_rvf = ex.submit(_resolve_first, vf_distinct)
        f_rvo = ex.submit(_resolve_first, vo_distinct)
        vf_res = f_rvf.result(timeout=10.0)
        vo_res = f_rvo.result(timeout=10.0)

    # Si vf et vo pointent sur exactement le même videoId (aucune VF dédiée trouvée), on garde comme VO + fallback
    same_id = bool(vf_res and vo_res and vf_res.get("videoId") and vf_res.get("videoId") == vo_res.get("videoId"))
    if same_id and not any(k not in vo_ids for k in vf_ids):
        vf_res = None

    out = {
        "ok": bool((vf_res and (vf_res.get("ok") or vf_res.get("videoId"))) or (vo_res and (vo_res.get("ok") or vo_res.get("videoId")))),
        "vf": vf_res,
        "vo": vo_res,
        "vfCandidates": vf_distinct[:4],
        "voCandidates": vo_distinct[:4],
    }
    if out["ok"]:
        TRAILER_DISCOVER_CACHE[cache_key] = (time.time(), out)
    return out


class HLSHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, format, *args):
        first = str(args[0]) if args else ""
        if "/seg_" not in first and "/GET /health" not in first and '"GET /health ' not in first:
            log(f"[HTTP] {self.address_string()} - {format % args}")

    def send_cors_headers(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, HEAD, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "*")
        self.send_header("Access-Control-Allow-Private-Network", "true")
        self.send_header("Access-Control-Expose-Headers", "X-Subs-Complete")

    def do_OPTIONS(self):
        try:
            self.send_response(204)
            self.send_cors_headers()
            self.send_header("Content-Length", "0")
            self.end_headers()
        except (BrokenPipeError, ConnectionAbortedError, ConnectionResetError):
            pass

    def send_json(self, obj: dict, status: int = 200):
        try:
            body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
            self.send_response(status)
            self.send_cors_headers()
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(body)
        except (BrokenPipeError, ConnectionAbortedError, ConnectionResetError):
            pass

    def send_bytes(self, raw: bytes, content_type: str, no_cache: bool = False, extra_headers: dict | None = None):
        try:
            self.send_response(200)
            self.send_cors_headers()
            self.send_header("Content-Type", content_type)
            self.send_header("Accept-Ranges", "bytes")
            if no_cache:
                self.send_header("Cache-Control", "no-cache, no-store, must-revalidate")
            if extra_headers:
                for k, v in extra_headers.items():
                    self.send_header(k, v)
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(raw)
        except (BrokenPipeError, ConnectionAbortedError, ConnectionResetError):
            pass

    def serve_file(self, path: pathlib.Path, content_type: str | None = None, no_cache: bool = False, extra_headers: dict | None = None):
        if not path.is_file():
            try:
                self.send_error(404, "Not found")
            except (BrokenPipeError, ConnectionAbortedError, ConnectionResetError):
                pass
            return
        try:
            data = path.read_bytes()
            ctype = content_type or mimetypes.guess_type(str(path))[0] or "application/octet-stream"
            self.send_bytes(data, ctype, no_cache=no_cache, extra_headers=extra_headers)
        except (BrokenPipeError, ConnectionAbortedError, ConnectionResetError):
            pass

    def do_HEAD(self):
        self.do_GET()

    def do_POST(self):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path
        if path == "/probe":
            try:
                clen = min(int(self.headers.get("Content-Length") or 0), 256 * 1024)
                raw = self.rfile.read(clen) if clen > 0 else b"{}"
                payload = json.loads(raw.decode("utf-8", errors="replace"))
            except Exception as e:
                self.send_json({"ok": False, "error": f"JSON invalide: {e}"}, status=400)
                return
            urls = (payload.get("urls") or [])[:12]
            is_live_tv = bool(payload.get("isLiveTv"))
            private_re = re.compile(
                r"^(?:localhost|0\.0\.0\.0|127\.|10\.|192\.168\.|169\.254\.|172\.(?:1[6-9]|2\d|3[01])\.|\[?::1\]?|\[?::ffff:|\[?fc[0-9a-f]{2}:|\[?fd[0-9a-f]{2}:|\[?fe80:|metadata\.google\.internal$|.*\.local$|.*\.internal$|\d+$|0x[0-9a-f]+$)",
                re.IGNORECASE,
            )
            bad_ext_re = re.compile(r"\.(?:torrent|exe|msi|apk|dmg|pkg|bat|cmd|sh|scr|vbs|jar|iso|dll|com|zip|rar|7z|tar|gz|php|html|htm|svg)(?:$|[?#])", re.IGNORECASE)
            html_err_re = re.compile(r'^(?:<!doctype\s+html|<html\b|<head\b|<body\b|\{\s*"(?:error|status|message)")', re.IGNORECASE)

            def _probe_one(idx, raw_u):
                t0 = time.monotonic()
                u = str(raw_u or "").strip()
                if not u or len(u) > 4096 or "btih:" in u.lower() or u.lower().startswith("magnet:"):
                    return {"index": idx, "ok": False, "status": 0, "ms": 0, "reason": "blocked_url"}
                pu = urllib.parse.urlparse(u)
                sc = (pu.scheme or "").lower()
                if (sc not in ("https", "http")) if is_live_tv else (sc != "https"):
                    return {"index": idx, "ok": False, "status": 0, "ms": 0, "reason": "blocked_url"}
                host = (pu.hostname or "").lower()
                if not host or private_re.match(host) or bad_ext_re.search(pu.path or ""):
                    return {"index": idx, "ok": False, "status": 0, "ms": 0, "reason": "blocked_url"}
                is_hls = is_live_tv or ".m3u8" in u.lower()
                req = urllib.request.Request(
                    u,
                    headers={
                        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36",
                        "Range": "bytes=0-4095" if is_hls else "bytes=0-1023",
                        "Accept": "*/*",
                    },
                    method="GET",
                )
                try:
                    with urllib.request.urlopen(req, timeout=2.4) as r:
                        ms = max(1, int((time.monotonic() - t0) * 1000))
                        code = getattr(r, "status", 200)
                        ct = (r.headers.get("Content-Type") or "").lower()
                        if code < 200 or code >= 300:
                            return {"index": idx, "ok": False, "status": code, "ms": ms, "reason": f"http_{code}"}
                        if "text/html" in ct or "application/xhtml" in ct or "application/json" in ct:
                            return {"index": idx, "ok": False, "status": code, "ms": ms, "reason": "html_or_json_error"}
                        chunk = r.read(4096)
                        if len(chunk) < 16:
                            return {"index": idx, "ok": False, "status": code, "ms": ms, "reason": "empty_body"}
                        head_txt = chunk[:512].decode("utf-8", errors="ignore").lstrip()
                        if html_err_re.search(head_txt):
                            return {"index": idx, "ok": False, "status": code, "ms": ms, "reason": "error_page"}
                        if is_hls and ("mpegurl" in ct or ".m3u8" in u.lower()) and "#EXTM3U" not in head_txt:
                            return {"index": idx, "ok": False, "status": code, "ms": ms, "reason": "invalid_m3u8"}
                        return {"index": idx, "ok": True, "status": code, "ms": ms, "reason": "ok"}
                except urllib.error.HTTPError as he:
                    ms = max(1, int((time.monotonic() - t0) * 1000))
                    return {"index": idx, "ok": False, "status": he.code, "ms": ms, "reason": f"http_{he.code}"}
                except Exception:
                    ms = max(1, int((time.monotonic() - t0) * 1000))
                    return {"index": idx, "ok": False, "status": 0, "ms": ms, "reason": "network_error"}

            from concurrent.futures import ThreadPoolExecutor
            with ThreadPoolExecutor(max_workers=min(8, max(1, len(urls)))) as ex:
                results = list(ex.map(lambda p: _probe_one(p[0], p[1]), enumerate(urls)))
            self.send_json({"ok": True, "results": results})
            return
        if path == "/cinechat/recommend":
            try:
                clen = min(int(self.headers.get("Content-Length") or 0), 128 * 1024)
                raw = self.rfile.read(clen) if clen > 0 else b"{}"
                payload = json.loads(raw.decode("utf-8", errors="replace"))
            except Exception as e:
                self.send_json({"ok": False, "error": f"JSON invalide: {e}"}, status=400)
                return
            try:
                import cinechat_brain
                res = cinechat_brain.recommend_universal(payload)
                self.send_json(res, status=200)
            except Exception as e:
                log(f"[CinéChat] Erreur : {e}")
                self.send_json({"ok": False, "error": str(e)}, status=500)
            return
        if path in ("/hls/find-ad", "/hls/prewarm-ad"):
            try:
                clen = min(int(self.headers.get("Content-Length") or 0), 256 * 1024)
                raw = self.rfile.read(clen) if clen > 0 else b"{}"
                payload = json.loads(raw.decode("utf-8", errors="replace"))
            except Exception as e:
                self.send_json({"ok": False, "error": f"JSON invalide: {e}"}, status=400)
                return
            urls = payload.get("urls") or []
            lang = str(payload.get("lang") or "fr")
            if path == "/hls/prewarm-ad":
                prewarm_ad_scan_async(urls, lang=lang)
                self.send_json({"ok": True, "queued": True})
                return
            try:
                res = find_audio_desc_stream(urls, lang=lang)
                self.send_json(res)
            except Exception as e:
                self.send_json({"ok": False, "error": str(e)}, status=500)
            return
        self.send_error(404, "Not found")

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path

        if path == "/health":
            self.send_json({
                "ok": True,
                "service": "pinceflix-hls",
                "version": "5.4.0",
                "cloud": IS_CLOUD_ENV,
                "ffprobe": bool(FFPROBE_EXE),
                "hls": True,
                "multiAudio": True,
                "multiAudioMaster": True,
                "embeddedSubs": True,
                "subExtract": True,
                "fastSubExtract": True,
                "prewarm": True,
                "neuralTts": True,
                "audioDescFinder": True,
                "fastAdPrewarm": True,
                "directLangStart": True,
                "fastSeek": True,
                "hevcTranscodeFallback": True,
                "probeEndpoint": True,
                "audioStream": True,
                "fmp4Stream": True,
                "zeroSigstop": True,
                "trailerEngine": True,
            })
            return

        if path == "/trailer/resolve":
            qs = urllib.parse.parse_qs(parsed.query)
            yt = re.sub(r"[^A-Za-z0-9_-]", "", (qs.get("yt") or [""])[0])[:16]
            if len(yt) < 6:
                self.send_json({"ok": False, "error": "Paramètre yt invalide"}, status=400)
                return
            info = resolve_youtube_trailer_ios(yt)
            self.send_json(info, status=200 if info.get("ok") else 404)
            return

        if path == "/trailer/discover":
            qs = urllib.parse.parse_qs(parsed.query)
            item_id = (qs.get("id") or [""])[0].strip()[:64]
            item_type = (qs.get("type") or ["movie"])[0].strip().lower()
            tmdb_key = (qs.get("tmdbKey") or [""])[0].strip()[:64]
            if not item_id:
                self.send_json({"ok": False, "error": "Paramètre id manquant"}, status=400)
                return
            res = discover_trailers_vf_vo(item_id, item_type, tmdb_key=tmdb_key)
            self.send_json(res, status=200)
            return

        if path == "/trailer/hls":
            qs = urllib.parse.parse_qs(parsed.query)
            target_url = (qs.get("url") or [""])[0].strip()
            pu = urllib.parse.urlparse(target_url)
            host = (pu.hostname or "").lower()
            if pu.scheme != "https" or not (host.endswith(".googlevideo.com") or host == "googlevideo.com"):
                self.send_error(403, "Domaine bande-annonce non autorisé")
                return
            try:
                req = urllib.request.Request(
                    target_url,
                    headers={
                        "User-Agent": "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X; fr_FR)",
                        "Accept": "*/*",
                    },
                )
                with urllib.request.urlopen(req, timeout=14) as resp:
                    ct = (resp.headers.get("Content-Type") or "").lower()
                    is_m3u = ("mpegurl" in ct) or ("hls_playlist" in target_url) or ("hls_variant" in target_url) or target_url.lower().endswith(".m3u8")
                    if is_m3u:
                        raw_txt = resp.read(2 * 1024 * 1024).decode("utf-8", errors="ignore")
                        rewritten = rewrite_trailer_m3u8(raw_txt, target_url)
                        self.send_bytes(rewritten.encode("utf-8"), "application/vnd.apple.mpegurl", no_cache=True)
                    else:
                        data = resp.read(16 * 1024 * 1024)
                        self.send_bytes(
                            data,
                            "video/mp2t" if ("octet-stream" in ct or not ct) else ct,
                            no_cache=False,
                            extra_headers={"Cache-Control": "public, max-age=180"},
                        )
            except (BrokenPipeError, ConnectionAbortedError, ConnectionResetError):
                pass
            except Exception as e:
                log(f"[TrailerHLS] Erreur : {e}")
                try:
                    self.send_error(502, f"Trailer HLS error: {e}")
                except Exception:
                    pass
            return

        if path == "/trailer/captions":
            qs = urllib.parse.parse_qs(parsed.query)
            target_url = (qs.get("url") or [""])[0].strip()
            pu = urllib.parse.urlparse(target_url)
            if pu.scheme != "https" or (pu.hostname or "").lower() != "www.youtube.com" or not (pu.path or "").startswith("/api/timedtext"):
                self.send_error(403, "URL sous-titres bande-annonce non autorisée")
                return
            try:
                vtt_url = target_url if "fmt=" in target_url else (target_url + ("&" if "?" in target_url else "?") + "fmt=vtt")
                req = urllib.request.Request(vtt_url, headers={"User-Agent": "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X; fr_FR)"})
                with urllib.request.urlopen(req, timeout=10) as resp:
                    raw = resp.read(2 * 1024 * 1024).decode("utf-8", errors="ignore")
                if not raw.lstrip().startswith("WEBVTT"):
                    raw = youtube_xml_to_vtt(raw)
                self.send_bytes(raw.encode("utf-8"), "text/vtt; charset=utf-8", no_cache=False, extra_headers={"Cache-Control": "public, max-age=3600"})
            except Exception as e:
                log(f"[TrailerCaptions] Erreur : {e}")
                try:
                    self.send_error(502, f"Trailer captions error: {e}")
                except Exception:
                    pass
            return

        if path == "/probe/av-sync":
            qs = urllib.parse.parse_qs(parsed.query)
            target_url = (qs.get("url") or [""])[0]
            lang_mode = (qs.get("lang") or ["vf"])[0]
            if not target_url.startswith(("http://", "https://")):
                self.send_json({"ok": False, "avOffsetMs": 0}, status=400)
                return
            try:
                _assert_safe_media_url(target_url)
                direct_url = resolve_direct_url(target_url)
                _assert_safe_media_url(direct_url)
                info = probe_media(direct_url)
                tracks = info["audio_tracks"]
                rec_idx = pick_audio_index_for_mode(tracks, info["default_audio_idx"], lang_mode=lang_mode)
                t_meta = tracks[rec_idx] if 0 <= rec_idx < len(tracks) else {}
                off_ms = int(t_meta.get("avOffsetMs") or 0)
                self.send_json({
                    "ok": True,
                    "avOffsetMs": off_ms,
                    "needsSync": abs(off_ms) >= 90,
                    "severeDesync": abs(off_ms) > 2200,
                    "audioIndex": rec_idx,
                })
            except Exception as e:
                self.send_json({"ok": False, "avOffsetMs": 0, "error": str(e)}, status=200)
            return

        if path == "/media/probe":
            qs = urllib.parse.parse_qs(parsed.query)
            target_url = (qs.get("url") or [""])[0]
            lang_mode = (qs.get("lang") or [""])[0]
            orig_lang = (qs.get("orig") or [""])[0]
            is_anim = (qs.get("anim") or ["0"])[0] == "1"
            if not target_url.startswith(("http://", "https://")):
                self.send_json({"ok": False, "error": "Paramètre url manquant"}, status=400)
                return
            try:
                _assert_safe_media_url(target_url)
                direct_url = resolve_direct_url(target_url)
                _assert_safe_media_url(direct_url)
                info = probe_media(direct_url)
                if info["duration"] > 30.0 and start_sec >= info["duration"] - 15.0:
                    start_sec = 0.0
                tracks = info["audio_tracks"]
                rec_idx = pick_audio_index_for_mode(tracks, info["default_audio_idx"], lang_mode=lang_mode, orig_lang=orig_lang, is_anim=is_anim)
                rec_off = int(tracks[rec_idx].get("avOffsetMs") or 0) if 0 <= rec_idx < len(tracks) else 0
                self.send_json({
                    "ok": True,
                    "vCodec": info["v_codec"],
                    "pixFmt": info["pix_fmt"],
                    "duration": info["duration"],
                    "defaultAudio": info["default_audio_idx"],
                    "recommendedAudio": rec_idx,
                    "avOffsetMs": rec_off,
                    "audioTracks": tracks,
                    "subtitleTracks": info["subtitle_tracks"],
                })
            except Exception as e:
                self.send_json({"ok": False, "error": str(e)}, status=502)
            return

        if path == "/audio/stream":
            qs = urllib.parse.parse_qs(parsed.query)
            target_url = (qs.get("url") or [""])[0]
            if not target_url.startswith(("http://", "https://")):
                self.send_error(400, "Missing url")
                return
            audio_raw = (qs.get("audio") or [""])[0]
            audio_idx = int(audio_raw) if audio_raw.isdigit() else None
            lang_mode = (qs.get("lang") or [""])[0]
            orig_lang = (qs.get("orig") or [""])[0]
            is_anim = (qs.get("anim") or ["0"])[0] == "1"
            try:
                start_sec = max(0.0, float((qs.get("t") or ["0"])[0]))
            except Exception:
                start_sec = 0.0
            proc = None
            try:
                _assert_safe_media_url(target_url)
                direct_url = resolve_direct_url(target_url)
                _assert_safe_media_url(direct_url)
                info = probe_media(direct_url)
                if info["duration"] > 30.0 and start_sec >= info["duration"] - 15.0:
                    start_sec = 0.0
                tracks = info["audio_tracks"]
                chosen = pick_audio_index_for_mode(tracks, info["default_audio_idx"], lang_mode=lang_mode, orig_lang=orig_lang, is_anim=is_anim)
                if audio_idx is not None and 0 <= audio_idx < max(len(tracks), 1):
                    chosen = audio_idx

                cmd = [
                    FFMPEG_EXE, "-hide_banner", "-loglevel", "error",
                    "-probesize", "131072", "-analyzeduration", "250000",
                    "-fflags", "+discardcorrupt+nobuffer+fastseek",
                    "-reconnect", "1", "-reconnect_streamed", "1", "-reconnect_delay_max", "5",
                    "-user_agent", "Mozilla/5.0",
                ]
                if start_sec >= 0.25:
                    cmd += ["-ss", f"{start_sec:.2f}"]
                cmd += [
                    "-i", direct_url,
                    "-vn", "-sn", "-dn",
                    "-map", f"0:a:{chosen}",
                    "-c:a", "libmp3lame", "-b:a", "160k", "-ac", "2", "-ar", "48000",
                    "-af", "aresample=async=1",
                    "-f", "mp3", "pipe:1",
                ]
                log(f"[AudioPipe] a=#{chosen} ss={start_sec:.2f}s (0 Mo disque)")
                proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0)
                first_chunk = proc.stdout.read(8192)
                if not first_chunk:
                    self.send_error(502, "Audio stream unavailable")
                    return
                self.send_response(200)
                self.send_cors_headers()
                self.send_header("Content-Type", "audio/mpeg")
                self.send_header("Cache-Control", "no-store")
                self.send_header("Transfer-Encoding", "chunked")
                self.end_headers()
                if self.command != "HEAD":
                    self.wfile.write(f"{len(first_chunk):x}\r\n".encode("ascii") + first_chunk + b"\r\n")
                    self.wfile.flush()
                    while True:
                        chunk = proc.stdout.read(16384)
                        if not chunk:
                            break
                        self.wfile.write(f"{len(chunk):x}\r\n".encode("ascii") + chunk + b"\r\n")
                        self.wfile.flush()
                    self.wfile.write(b"0\r\n\r\n")
                    self.wfile.flush()
            except (BrokenPipeError, ConnectionAbortedError, ConnectionResetError):
                pass
            except Exception as e:
                log(f"[AudioPipe] Erreur : {e}")
                try:
                    self.send_error(502, str(e))
                except Exception:
                    pass
            finally:
                if proc and proc.poll() is None:
                    try:
                        proc.kill()
                        proc.wait(timeout=2)
                    except Exception:
                        pass
            return

        if path == "/stream/fmp4":
            qs = urllib.parse.parse_qs(parsed.query)
            target_url = (qs.get("url") or [""])[0]
            if not target_url.startswith(("http://", "https://")):
                self.send_error(400, "Missing url")
                return
            audio_raw = (qs.get("audio") or [""])[0]
            audio_idx = int(audio_raw) if audio_raw.isdigit() else None
            lang_mode = (qs.get("lang") or [""])[0]
            orig_lang = (qs.get("orig") or [""])[0]
            is_anim = (qs.get("anim") or ["0"])[0] == "1"
            allow_hevc = (qs.get("hevc") or ["1"])[0] != "0"
            allow_transcode = (qs.get("transcode") or ["0"])[0] == "1"
            try:
                start_sec = max(0.0, float((qs.get("t") or ["0"])[0]))
            except Exception:
                start_sec = 0.0
            proc = None
            try:
                _assert_safe_media_url(target_url)
                direct_url = resolve_direct_url(target_url)
                _assert_safe_media_url(direct_url)
                info = probe_media(direct_url)
                if info["duration"] > 30.0 and start_sec >= info["duration"] - 15.0:
                    start_sec = 0.0
                tracks = info["audio_tracks"]
                chosen = pick_audio_index_for_mode(tracks, info["default_audio_idx"], lang_mode=lang_mode, orig_lang=orig_lang, is_anim=is_anim)
                if audio_idx is not None and 0 <= audio_idx < max(len(tracks), 1):
                    chosen = audio_idx

                v_codec = info["v_codec"]
                pix_fmt = info["pix_fmt"]
                can_copy_h264 = v_codec in ("h264", "unknown") and pix_fmt in ("yuv420p", "yuvj420p", "unknown")
                can_copy_hevc = allow_hevc and v_codec in ("hevc", "h265") and pix_fmt in ("yuv420p", "yuvj420p", "yuv420p10le", "unknown")
                if not can_copy_h264 and not can_copy_hevc and IS_CLOUD_ENV and not allow_transcode:
                    self.send_json({"ok": False, "needH264Source": True, "vCodec": v_codec, "pixFmt": pix_fmt}, status=415)
                    return

                chosen_meta = tracks[chosen] if 0 <= chosen < len(tracks) else {}
                av_off_ms = int(chosen_meta.get("avOffsetMs") or 0)
                a_args = _audio_encode_args(chosen_meta, out_idx=None, force_resync=(abs(av_off_ms) >= 90))
                cmd = [
                    FFMPEG_EXE, "-hide_banner", "-loglevel", "error",
                    "-probesize", "262144", "-analyzeduration", "350000",
                    "-fflags", "+genpts+discardcorrupt+nobuffer+fastseek",
                    "-reconnect", "1", "-reconnect_streamed", "1", "-reconnect_delay_max", "5",
                    "-user_agent", "Mozilla/5.0",
                ]
                if start_sec >= 1.0:
                    if can_copy_h264 or can_copy_hevc:
                        cmd += ["-noaccurate_seek"]
                    cmd += ["-ss", f"{start_sec:.2f}"]
                cmd += ["-i", direct_url, "-sn", "-dn", "-map", "0:v:0"]
                if info["has_audio"]:
                    cmd += ["-map", f"0:a:{chosen}"]
                else:
                    cmd += ["-map", "0:a:0?"]

                if can_copy_h264:
                    mode_lbl = "fmp4-copy-h264"
                    cmd += ["-c:v", "copy"]
                elif can_copy_hevc:
                    mode_lbl = "fmp4-copy-hevc"
                    cmd += ["-c:v", "copy", "-tag:v", "hvc1"]
                else:
                    mode_lbl = f"fmp4-transcode({v_codec}/{pix_fmt})"
                    if IS_CLOUD_ENV:
                        cmd += ["-vf", "scale=-2:'min(720,ih)'"]
                    cmd += [
                        "-c:v", "libx264", "-preset", "ultrafast", "-tune", "zerolatency",
                        "-crf", "24", "-pix_fmt", "yuv420p", "-profile:v", "high", "-level", "4.1",
                    ]
                cmd += [
                    *a_args,
                    "-avoid_negative_ts", "make_zero",
                    "-max_interleave_delta", "0",
                    "-max_muxing_queue_size", "1024",
                    "-f", "mp4",
                    "-movflags", "frag_keyframe+empty_moov+default_base_moof",
                    "pipe:1",
                ]
                log(f"[fMP4Pipe] mode={mode_lbl} a=#{chosen} ss={start_sec:.1f}s (0 Mo disque)")
                proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0)
                first_chunk = proc.stdout.read(32768)
                if not first_chunk:
                    self.send_error(502, "fMP4 stream unavailable")
                    return
                self.send_response(200)
                self.send_cors_headers()
                self.send_header("Content-Type", "video/mp4")
                self.send_header("Cache-Control", "no-store")
                self.send_header("Transfer-Encoding", "chunked")
                self.end_headers()
                if self.command != "HEAD":
                    self.wfile.write(f"{len(first_chunk):x}\r\n".encode("ascii") + first_chunk + b"\r\n")
                    self.wfile.flush()
                    while True:
                        chunk = proc.stdout.read(65536)
                        if not chunk:
                            break
                        self.wfile.write(f"{len(chunk):x}\r\n".encode("ascii") + chunk + b"\r\n")
                        self.wfile.flush()
                    self.wfile.write(b"0\r\n\r\n")
                    self.wfile.flush()
            except (BrokenPipeError, ConnectionAbortedError, ConnectionResetError):
                pass
            except Exception as e:
                log(f"[fMP4Pipe] Erreur : {e}")
                try:
                    self.send_error(502, str(e))
                except Exception:
                    pass
            finally:
                if proc and proc.poll() is None:
                    try:
                        proc.kill()
                        proc.wait(timeout=2)
                    except Exception:
                        pass
            return

        if path == "/tts":
            qs = urllib.parse.parse_qs(parsed.query)
            text = (qs.get("text") or [""])[0]
            voice = (qs.get("voice") or ["fr-FR-HenriNeural"])[0]
            rate_raw = (qs.get("rate") or ["1.0"])[0]
            try:
                rate = float(rate_raw)
            except Exception:
                rate = 1.0
            if not text.strip():
                self.send_error(400, "Missing text")
                return
            mp3 = synthesize_french_tts(text, voice=voice, rate=rate)
            if not mp3:
                self.send_error(502, "TTS unavailable")
                return
            self.send_bytes(
                mp3,
                "audio/mpeg",
                no_cache=False,
                extra_headers={"Cache-Control": "public, max-age=86400"},
            )
            return

        if path == "/hls/prewarm":
            qs = urllib.parse.parse_qs(parsed.query)
            target_url = (qs.get("url") or [""])[0]
            if target_url.startswith(("http://", "https://")):
                prewarm_url_async(target_url)
                self.send_json({"ok": True, "queued": True})
            else:
                self.send_json({"ok": False, "error": "Missing url"}, status=400)
            return

        if path == "/proxy/sub":
            qs = urllib.parse.parse_qs(parsed.query)
            target_url = (qs.get("url") or [""])[0]
            if not target_url.startswith(("http://", "https://")):
                self.send_error(400, "Missing url")
                return
            try:
                req = urllib.request.Request(target_url, headers={"User-Agent": "Mozilla/5.0", "Accept-Encoding": "gzip, identity"})
                with urllib.request.urlopen(req, timeout=12) as resp:
                    raw = resp.read()
                text = decode_subtitle_bytes(raw)
                self.send_bytes(text.encode("utf-8"), "text/plain; charset=utf-8", no_cache=True)
            except (BrokenPipeError, ConnectionAbortedError, ConnectionResetError):
                pass
            except Exception as e:
                try:
                    self.send_error(502, f"Subtitle proxy error: {e}")
                except Exception:
                    pass
            return

        if path == "/sub/extract":
            qs = urllib.parse.parse_qs(parsed.query)
            target_url = (qs.get("url") or [""])[0]
            if not target_url.startswith(("http://", "https://")):
                self.send_json({"ok": False, "error": "Paramètre url manquant"}, status=400)
                return
            try:
                sess = start_sub_extract_session(target_url)
                self.send_json({
                    "ok": True,
                    "sessionId": sess["id"],
                    "subtitleTracks": sess["subtitle_tracks"],
                })
            except Exception as e:
                self.send_json({"ok": False, "error": str(e)}, status=502)
            return

        if path == "/hls/start":
            qs = urllib.parse.parse_qs(parsed.query)
            target_url = (qs.get("url") or [""])[0]
            if not target_url.startswith(("http://", "https://")):
                self.send_json({"ok": False, "error": "Paramètre url manquant"}, status=400)
                return
            audio_raw = (qs.get("audio") or [""])[0]
            audio_idx = int(audio_raw) if audio_raw.isdigit() else None
            single_audio = (qs.get("single") or ["0"])[0] == "1"
            lang_mode = (qs.get("lang") or [""])[0]
            orig_lang = (qs.get("orig") or [""])[0]
            is_anim = (qs.get("anim") or ["0"])[0] == "1"
            skip_subs = (qs.get("skip_subs") or ["0"])[0] == "1"
            allow_hevc = (qs.get("hevc") or ["1"])[0] != "0"
            t_raw = (qs.get("t") or ["0"])[0]
            try:
                start_sec = max(0.0, float(t_raw))
            except Exception:
                start_sec = 0.0
            try:
                sess = start_hls_session(
                    target_url,
                    audio_idx=audio_idx,
                    start_sec=start_sec,
                    single_audio=single_audio,
                    lang_mode=lang_mode,
                    orig_lang=orig_lang,
                    is_anim=is_anim,
                    skip_subs=skip_subs,
                    allow_hevc=allow_hevc,
                )
                mux_tracks = sess.get("mux_audio_tracks") or []
                self.send_json({
                    "ok": True,
                    "sessionId": sess["id"],
                    "playlistUrl": f"/hls/{sess['id']}/{sess['playlist_name']}",
                    "mode": sess["mode"],
                    "selectedAudio": sess["selected_audio"],
                    "multiAudioMuxed": len(mux_tracks) > 1,
                    "muxedAudioIndices": [t["index"] for t in mux_tracks],
                    "audioTracks": sess["audio_tracks"],
                    "subtitleTracks": sess["subtitle_tracks"],
                    "startOffset": sess["start_sec"],
                    "subsAbsolute": bool(sess.get("subs_absolute")),
                    "duration": sess["duration"],
                })
            except Exception as e:
                self.send_json({"ok": False, "error": str(e)}, status=502)
            return

        if path.startswith("/hls/"):
            parts = path.strip("/").split("/")
            if len(parts) == 3:
                _, sid, fname = parts
                if ".." in sid or ".." in fname:
                    self.send_error(403)
                    return
                with SESSIONS_LOCK:
                    sess = SESSIONS.get(sid)
                    if sess:
                        sess["last_access"] = time.time()
                fpath = HLS_ROOT / sid / fname
                if fname == "master.m3u8":
                    if not sess or not sess.get("mux_audio_tracks"):
                        self.send_error(404, "Not found")
                        return
                    fixed = build_master_playlist(sess)
                    self.send_bytes(fixed.encode("utf-8"), "application/vnd.apple.mpegurl", no_cache=True)
                elif fname.endswith(".m3u8"):
                    if not fpath.is_file():
                        self.send_error(404, "Not found")
                        return
                    m3u = fpath.read_text(encoding="utf-8", errors="ignore")
                    if "#EXT-X-START:" not in m3u and "#EXTM3U" in m3u:
                        m3u = m3u.replace("#EXTM3U\n", "#EXTM3U\n#EXT-X-START:TIME-OFFSET=0,PRECISE=YES\n", 1)
                    self.send_bytes(m3u.encode("utf-8"), "application/vnd.apple.mpegurl", no_cache=True)
                elif fname.endswith(".vtt"):
                    proc = (sess or {}).get("proc")
                    done = "1" if (proc is not None and proc.poll() is not None) else "0"
                    self.serve_file(fpath, "text/vtt; charset=utf-8", no_cache=True, extra_headers={"X-Subs-Complete": done})
                elif fname.endswith(".ts"):
                    m = re.search(r"seg_(?:vid_)?(\d+)\.(?:ts|m4s)$", fname)
                    if sess is not None and m:
                        sess["last_seg_num"] = max(int(sess.get("last_seg_num", 0) or 0), int(m.group(1)))
                    self.serve_file(fpath, "video/mp2t")
                elif fname.endswith(".m4s"):
                    m = re.search(r"seg_(?:vid_)?(\d+)\.(?:ts|m4s)$", fname)
                    if sess is not None and m:
                        sess["last_seg_num"] = max(int(sess.get("last_seg_num", 0) or 0), int(m.group(1)))
                    self.serve_file(fpath, "video/iso.segment")
                elif fname.endswith(".mp4"):
                    self.serve_file(fpath, "video/mp4")
                else:
                    self.serve_file(fpath)
                return

        rel = "index.html" if path in ("", "/") else path.lstrip("/")
        if ".." in rel:
            self.send_error(403)
            return
        doc_path = DOCS_DIR / rel
        if doc_path.is_file():
            self.serve_file(doc_path, no_cache=rel.endswith((".html", ".json", ".js", ".css")))
            return

        self.send_error(404, "Not found")


class QuietThreadingHTTPServer(ThreadingHTTPServer):
    daemon_threads = True

    def handle_error(self, request, client_address):
        _, exc, _ = sys.exc_info()
        if isinstance(exc, (BrokenPipeError, ConnectionAbortedError, ConnectionResetError)):
            return
        super().handle_error(request, client_address)


if __name__ == "__main__":
    ip = get_lan_ip()
    port = int(os.environ.get("PORT", os.environ.get("PINCEFLIX_PORT", "8787")))
    log("=" * 72)
    log(f"Moteur Apple HLS Multi-Audio PIRATEFLIX v6.0.0 (master.m3u8 + prewarm + CinéChat + Trailers + MKV VoiceOver) port {port}")
    log(f"  - Accès PC (Bureau)       : http://127.0.0.1:{port}/")
    log(f"  - Accès Wi-Fi iPhone/iPad : http://{ip}:{port}/")
    log("=" * 72)
    if IS_CLOUD_ENV:
        threading.Thread(target=_cloud_ram_guard_loop, daemon=True).start()
        log("[RAMGuard] Protection /tmp & RAM Render Free activée (SIGSTOP/SIGCONT + purge glissante)")
    QuietThreadingHTTPServer(("0.0.0.0", port), HLSHandler).serve_forever()
