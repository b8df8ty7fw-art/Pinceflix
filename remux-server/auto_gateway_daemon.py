"""
Daemon Windows silencieux PirateFlix Turbo + Tunnel HTTPS Cloudflare illimité.
1. S'assure que start_remuxer.py (port 8787 avec av + imageio-ffmpeg + edge-tts) tourne.
2. Lance cloudflared tunnel --url http://127.0.0.1:8787 (bande passante illimitée, 0 €).
3. Met à jour automatiquement le registre GitHub Gist pinceflix-gateway.json (UTF-8 sans BOM)
   pour que iPhone, iPad, Mac, Android et PC Web App utilisent la passerelle instantanément sans rien saisir.
4. Surveille et relance automatiquement si le tunnel se déconnecte.
"""

import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import time
import urllib.request

GIST_ID = "e7a0f88b59d4d410e66be60768bfa6ba"
SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
USER_HOME = pathlib.Path.home()
LOCAL_BIN = USER_HOME / ".local" / "bin"
UV_EXE = LOCAL_BIN / "uv.exe"
CLOUDFLARED_EXE = LOCAL_BIN / "cloudflared.exe"
GH_EXE = LOCAL_BIN / "gh.exe"
PERMANENT_EDGE_URL = "https://pinceflix-edge-gateway.pinceflix-ezio.workers.dev"
FALLBACK_URLS = [PERMANENT_EDGE_URL, "https://pinceflix-hls-v3.onrender.com"]
TUNNEL_RE = re.compile(r"https://[a-z0-9-]+\.trycloudflare\.com")


def is_local_remuxer_up() -> bool:
    try:
        with urllib.request.urlopen("http://127.0.0.1:8787/health", timeout=2) as r:
            return r.status == 200
    except Exception:
        return False


def ensure_remuxer_started():
    if is_local_remuxer_up():
        return None
    env = os.environ.copy()
    env["PATH"] = f"{env.get('PATH', '')};{LOCAL_BIN}"
    if UV_EXE.is_file():
        cmd = [str(UV_EXE), "run", "--with", "av", "--with", "imageio-ffmpeg", "--with", "edge-tts", "--with", "yt-dlp", "python", "start_remuxer.py"]
    else:
        cmd = [sys.executable, "start_remuxer.py"]
    flags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
    return subprocess.Popen(cmd, cwd=str(SCRIPT_DIR), env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, creationflags=flags)


def publish_gateway_url(tunnel_url: str) -> bool:
    if not GH_EXE.is_file():
        return False
    payload = {
        "updatedAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "edgeUrl": PERMANENT_EDGE_URL,
        "cloudUrl": tunnel_url,
        "fallbackUrls": FALLBACK_URLS,
    }
    tmp_path = pathlib.Path(tempfile.gettempdir()) / "pinceflix-gateway.json"
    tmp_path.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    try:
        flags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
        res = subprocess.run(
            [str(GH_EXE), "gist", "edit", GIST_ID, str(tmp_path)],
            capture_output=True,
            text=True,
            timeout=20,
            creationflags=flags,
        )
        return res.returncode == 0
    except Exception:
        return False


def main():
    ensure_remuxer_started()
    for _ in range(25):
        if is_local_remuxer_up():
            break
        time.sleep(0.5)

    if not CLOUDFLARED_EXE.is_file():
        return

    flags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
    while True:
        ensure_remuxer_started()
        proc = subprocess.Popen(
            [str(CLOUDFLARED_EXE), "tunnel", "--no-autoupdate", "--url", "http://127.0.0.1:8787"],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            encoding="utf-8",
            errors="replace",
            creationflags=flags,
        )
        published = False
        try:
            assert proc.stdout is not None
            for line in proc.stdout:
                if not published:
                    m = TUNNEL_RE.search(line)
                    if m:
                        url = m.group(0)
                        published = publish_gateway_url(url)
            proc.wait()
        except Exception:
            try:
                proc.kill()
            except Exception:
                pass
        time.sleep(5)


if __name__ == "__main__":
    main()
