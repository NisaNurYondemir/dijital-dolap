"""Fotoğraf bağlantılarını imzalar: /uploads altındaki dosyalar yalnızca
sunucunun giriş yapmış kullanıcıya verdiği, süreli bağlantıyla açılır.

Uygulama fotoğrafları düz bir adresle (Image.network) indirir, yani istekte
oturum anahtarı yoktur. Bu yüzden izin adresin içindedir:

    uploads/3_ab12.png?exp=1798675200&sig=<HMAC>

- SignPhotoPathsMiddleware, API'nin JSON cevaplarındaki fotoğraf yollarına
  imzayı ekler. Veritabanında ve kodda yollar imzasız kalır.
- SignedUploads imzası olmayan, bozuk ya da süresi geçmiş isteği 403 ile
  reddeder.
"""
import hashlib
import hmac
import os
import re
import time
from typing import Optional
from urllib.parse import parse_qs

from starlette.exceptions import HTTPException
from starlette.staticfiles import StaticFiles

# Bağlantı en az bir, en çok iki pencere boyunca geçerlidir. Bitiş zamanı
# pencereye yuvarlanır: aynı fotoğrafın adresi pencere içinde değişmez, böylece
# uygulamanın görsel önbelleği çalışır.
WINDOW_SECONDS = 24 * 60 * 60

# Yalnızca bu alanlardaki yollar imzalanır. Kullanıcının yazdığı metinler
# (ad, not) imzalanmaz; yoksa başkasının dosya adını yazan ona erişebilirdi.
_PHOTO_FIELD = re.compile(
    rb'("(?:image_path|photo_path|preview_path|avatar_url)"\s*:\s*")'
    rb'(uploads(?:/|\\\\)[^"?]+)"'
)


def _signature(path: str, exp: int) -> str:
    secret = os.getenv("SECRET_KEY") or ""
    if not secret:
        raise RuntimeError("SECRET_KEY ayarlı değil")
    message = f"photo:{path}:{exp}".encode()
    return hmac.new(secret.encode(), message, hashlib.sha256).hexdigest()


def sign(path: str, now: Optional[float] = None) -> str:
    """"uploads/..." yoluna bitiş zamanı ve imza ekler."""
    path = path.replace("\\", "/")
    current = int(time.time() if now is None else now)
    exp = (current // WINDOW_SECONDS + 2) * WINDOW_SECONDS
    return f"{path}?exp={exp}&sig={_signature(path, exp)}"


def is_valid(path: str, exp: str, sig: str, now: Optional[float] = None) -> bool:
    if not re.fullmatch(r"[0-9]{1,12}", exp):
        return False
    if int(exp) < (time.time() if now is None else now):
        return False
    return hmac.compare_digest(_signature(path, int(exp)).encode(), sig.encode())


def sign_json(body: bytes) -> bytes:
    """JSON gövdesindeki fotoğraf yollarını imzalar."""
    def replace(m: re.Match) -> bytes:
        path = m.group(2).decode("utf-8").replace("\\\\", "/")
        return m.group(1) + sign(path).encode("utf-8") + b'"'

    return _PHOTO_FIELD.sub(replace, body)


class SignPhotoPathsMiddleware:
    """JSON cevaplarını toplar, fotoğraf yollarını imzalayıp gönderir."""

    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        start = None
        chunks: list[bytes] = []

        async def signed_send(message):
            nonlocal start
            if message["type"] == "http.response.start":
                headers = dict(message["headers"])
                if headers.get(b"content-type", b"").startswith(b"application/json"):
                    start = message      # uzunluk değişeceği için bekletilir
                    return
            elif message["type"] == "http.response.body" and start is not None:
                chunks.append(message.get("body", b""))
                if message.get("more_body"):
                    return
                body = sign_json(b"".join(chunks))
                start["headers"] = [
                    (k, v) for k, v in start["headers"] if k != b"content-length"
                ] + [(b"content-length", str(len(body)).encode())]
                await send(start)
                await send({"type": "http.response.body", "body": body})
                return
            await send(message)

        await self.app(scope, receive, signed_send)


class SignedUploads(StaticFiles):
    """Yalnızca geçerli imzalı isteklere dosya veren StaticFiles."""

    async def get_response(self, path: str, scope):
        query = parse_qs(scope.get("query_string", b"").decode("latin-1"))
        exp = query.get("exp", [""])[0]
        sig = query.get("sig", [""])[0]
        full = "uploads/" + path.replace("\\", "/").lstrip("/")
        if not is_valid(full, exp, sig):
            raise HTTPException(403, "Fotoğraf bağlantısı geçersiz ya da süresi dolmuş")
        response = await super().get_response(path, scope)
        response.headers["Cache-Control"] = "private, max-age=86400"
        return response
