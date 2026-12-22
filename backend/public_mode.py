"""Sunucu internete açıkken (PUBLIC_SERVER=true) uygulanan ek kurallar."""
import os

MIN_SECRET_LENGTH = 32


def is_public() -> bool:
    return os.getenv("PUBLIC_SERVER", "false").strip().lower() in ("1", "true", "yes", "evet")


def check_settings() -> None:
    """Zayıf ya da boş gizli anahtarla internete açılmayı engeller.

    Anahtarı bilen biri istediği kullanıcı adına oturum açabilir.
    """
    if is_public() and len((os.getenv("SECRET_KEY") or "").strip()) < MIN_SECRET_LENGTH:
        raise RuntimeError(
            "PUBLIC_SERVER=true iken SECRET_KEY en az "
            f"{MIN_SECRET_LENGTH} karakter olmalı. Üretmek için: "
            'python -c "import secrets; print(secrets.token_hex(32))"'
        )
