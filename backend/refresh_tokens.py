"""Yenileme anahtarları (refresh token) ve oturum yönetimi.

Girişte cihaza iki anahtar verilir:
  * erişim anahtarı (access token): kısa ömürlü JWT (varsayılan 1 saat),
    her istekte gönderilir;
  * yenileme anahtarı (refresh token): uzun ömürlü rastgele dize (varsayılan
    90 gün), yalnızca /auth/refresh'e gönderilir. Sunucuda özeti tutulduğu
    için tek tek veya topluca iptal edilebilir.

Her yenilemede eski yenileme anahtarı "döndürülür" (rotation) ve yenisi
verilir; süre de baştan başlar. Böylece uygulamayı kullanan kişi hiç çıkış
yapmak zorunda kalmaz, ama çalınan bir anahtar kısa sürede işe yaramaz olur.

Döndürülmüş bir anahtar tekrar kullanılırsa (ör. biri çalıp kullandıysa)
o kullanıcının bütün oturumları kapatılır. Ağ kopması gibi durumlarda
uygulama aynı anahtarı kısa süre içinde ikinci kez gönderebileceği için
ROTATION_GRACE_SECONDS kadar tolerans tanınır.
"""
import hashlib
import os
import secrets
from datetime import datetime, timedelta, timezone

from sqlalchemy import or_
from sqlalchemy.orm import Session

import auth
from models.user import RefreshToken, User

REFRESH_DAYS = int(os.getenv("REFRESH_TOKEN_EXPIRE_DAYS") or 0) or 90
ROTATION_GRACE_SECONDS = 60
# Döndürülmüş/iptal edilmiş kayıtlar bu kadar gün sonra silinir.
KEEP_USED_DAYS = 7


class InvalidRefreshToken(Exception):
    pass


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _aware(dt: datetime | None) -> datetime | None:
    # SQLite gibi tz saklamayan veritabanlarında naive döner; UTC kabul et.
    if dt is None:
        return None
    return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)


def hash_token(raw: str) -> str:
    return hashlib.sha256(raw.encode()).hexdigest()


def _cleanup(db: Session, user_id: int) -> None:
    now = _now()
    old = now - timedelta(days=KEEP_USED_DAYS)
    (
        db.query(RefreshToken)
        .filter(
            RefreshToken.user_id == user_id,
            or_(
                RefreshToken.expires_at < now,
                RefreshToken.rotated_at < old,
                RefreshToken.revoked_at < old,
            ),
        )
        .delete(synchronize_session=False)
    )


def issue_refresh_token(db: Session, user: User, device: str | None = None) -> str:
    _cleanup(db, user.id)
    raw = secrets.token_urlsafe(48)
    now = _now()
    db.add(RefreshToken(
        user_id=user.id,
        token_hash=hash_token(raw),
        created_at=now,
        expires_at=now + timedelta(days=REFRESH_DAYS),
        device=(device or "")[:120] or None,
    ))
    db.commit()
    return raw


def issue_session(db: Session, user: User, device: str | None = None) -> dict:
    """Giriş cevabı: erişim + yenileme anahtarı."""
    return {
        "access_token": auth.access_token_for(user),
        "refresh_token": issue_refresh_token(db, user, device),
        "token_type": "bearer",
        "expires_in": auth.EXPIRE_MIN * 60,
    }


def revoke_all(db: Session, user: User) -> None:
    """Kullanıcının bütün oturumlarını kapatır (tüm cihazlardan çıkış).

    Yenileme anahtarları iptal edilir ve oturum sürümü artırılır; böylece
    dağıtılmış erişim anahtarları da süreleri dolmadan geçersiz olur.
    """
    now = _now()
    (
        db.query(RefreshToken)
        .filter(RefreshToken.user_id == user.id, RefreshToken.revoked_at.is_(None))
        .update({RefreshToken.revoked_at: now}, synchronize_session=False)
    )
    user.token_version = (user.token_version or 1) + 1
    db.commit()


def revoke(db: Session, raw: str) -> None:
    """Tek bir cihazın oturumunu kapatır (normal çıkış)."""
    row = db.query(RefreshToken).filter(RefreshToken.token_hash == hash_token(raw or "")).first()
    if row is not None and row.revoked_at is None:
        row.revoked_at = _now()
        db.commit()


def rotate(db: Session, raw: str, device: str | None = None) -> dict:
    """Yenileme anahtarını yenisiyle değiştirir ve yeni oturum anahtarlarını döner."""
    row = db.query(RefreshToken).filter(RefreshToken.token_hash == hash_token(raw or "")).first()
    if row is None:
        raise InvalidRefreshToken()
    now = _now()
    user = db.query(User).filter(User.id == row.user_id).first()
    if user is None or row.revoked_at is not None or _aware(row.expires_at) <= now:
        raise InvalidRefreshToken()
    if row.rotated_at is not None:
        if now - _aware(row.rotated_at) > timedelta(seconds=ROTATION_GRACE_SECONDS):
            # Çoktan değiştirilmiş anahtar yeniden geldi: çalınmış olabilir.
            revoke_all(db, user)
            raise InvalidRefreshToken()
    else:
        row.rotated_at = now
    return issue_session(db, user, device or row.device)
