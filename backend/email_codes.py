"""Tek kullanımlık e-posta kodları (kayıt doğrulama, şifre sıfırlama).

Kod 6 hanelidir; veritabanında yalnızca SECRET_KEY ile tuzlanmış SHA-256
özeti tutulur. Her kodun süresi ve en fazla deneme sayısı vardır; aynı amaçla
yeni kod üretilince eskileri geçersiz olur.
"""
import hashlib
import hmac
import os
import secrets
from datetime import datetime, timedelta, timezone

from sqlalchemy.orm import Session

from models.user import EmailCode

PURPOSE_VERIFY = "verify"
PURPOSE_RESET = "reset"

CODE_TTL_MINUTES = {PURPOSE_VERIFY: 30, PURPOSE_RESET: 15}
MAX_ATTEMPTS = 5
# Aynı amaçla iki kod arasında en az bu kadar beklenir (e-posta seli olmasın).
RESEND_COOLDOWN_SECONDS = 60


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _aware(dt: datetime) -> datetime:
    # SQLite gibi tz saklamayan veritabanlarında naive döner; UTC kabul et.
    return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)


def generate_code() -> str:
    return f"{secrets.randbelow(1_000_000):06d}"


def hash_code(code: str) -> str:
    key = (os.getenv("SECRET_KEY") or "dev-secret").encode()
    return hmac.new(key, code.strip().encode(), hashlib.sha256).hexdigest()


def seconds_until_resend(db: Session, user_id: int, purpose: str) -> int:
    """Yeni kod istemek için kaç saniye beklenmeli (0 = hemen)."""
    last = (
        db.query(EmailCode)
        .filter(EmailCode.user_id == user_id, EmailCode.purpose == purpose)
        .order_by(EmailCode.id.desc())
        .first()
    )
    if last is None or last.created_at is None:
        return 0
    elapsed = (_now() - _aware(last.created_at)).total_seconds()
    return max(0, int(RESEND_COOLDOWN_SECONDS - elapsed))


def issue_code(db: Session, user_id: int, purpose: str) -> str:
    """Yeni kod üretir, eskilerini geçersiz kılar, düz kodu döner (commit eder)."""
    db.query(EmailCode).filter(
        EmailCode.user_id == user_id,
        EmailCode.purpose == purpose,
        EmailCode.used.is_(False),
    ).update({EmailCode.used: True}, synchronize_session=False)
    code = generate_code()
    db.add(EmailCode(
        user_id=user_id,
        purpose=purpose,
        code_hash=hash_code(code),
        expires_at=_now() + timedelta(minutes=CODE_TTL_MINUTES[purpose]),
        created_at=_now(),
    ))
    db.commit()
    return code


def check_code(db: Session, user_id: int, purpose: str, code: str) -> str | None:
    """Kodu doğrular ve kullanıldı işaretler. Hata varsa Türkçe metin döner."""
    entry = (
        db.query(EmailCode)
        .filter(
            EmailCode.user_id == user_id,
            EmailCode.purpose == purpose,
            EmailCode.used.is_(False),
        )
        .order_by(EmailCode.id.desc())
        .first()
    )
    if entry is None:
        return "Geçerli bir kod yok. Yeni kod iste."
    if _aware(entry.expires_at) < _now():
        entry.used = True
        db.commit()
        return "Kodun süresi dolmuş. Yeni kod iste."
    if entry.attempts >= MAX_ATTEMPTS:
        entry.used = True
        db.commit()
        return "Çok fazla hatalı deneme. Yeni kod iste."
    if not hmac.compare_digest(entry.code_hash, hash_code(code or "")):
        entry.attempts += 1
        if entry.attempts >= MAX_ATTEMPTS:
            entry.used = True
        db.commit()
        return "Kod hatalı"
    entry.used = True
    db.commit()
    return None
