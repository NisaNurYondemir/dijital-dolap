import os
from datetime import datetime, timedelta, timezone
from jose import JWTError, jwt
from passlib.context import CryptContext
from fastapi import Depends, HTTPException, status
from fastapi.security import OAuth2PasswordBearer
from sqlalchemy.orm import Session
from database import SessionLocal
from models.user import User

pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")
oauth2_scheme = OAuth2PasswordBearer(tokenUrl="/auth/login")

SECRET_KEY = os.getenv("SECRET_KEY")
ALGORITHM  = os.getenv("ALGORITHM", "HS256")

# Erişim anahtarının (access token) ömrü, dakika. Kısa tutulur: çalınan bir
# anahtar en fazla bu kadar işe yarar. Kullanıcı yine de oturumda kalır, çünkü
# uygulama süresi dolunca yenileme anahtarıyla (refresh token, bkz.
# refresh_tokens.py) sessizce yenisini alır. Boş ya da 0 = varsayılan (60).
DEFAULT_EXPIRE_MIN = 60
EXPIRE_MIN = int(os.getenv("ACCESS_TOKEN_EXPIRE_MINUTES") or 0) or DEFAULT_EXPIRE_MIN

ACCESS_TOKEN_TYPE = "access"


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()

def hash_password(password: str) -> str:
    return pwd_context.hash(password)

def verify_password(plain: str, hashed: str) -> bool:
    return pwd_context.verify(plain, hashed)

def create_access_token(data: dict) -> str:
    """Süreli erişim anahtarı üretir (her zaman "exp" içerir)."""
    now = datetime.now(timezone.utc)
    to_encode = data.copy()
    to_encode.setdefault("typ", ACCESS_TOKEN_TYPE)
    to_encode["iat"] = now
    to_encode["exp"] = now + timedelta(minutes=EXPIRE_MIN)
    return jwt.encode(to_encode, SECRET_KEY, algorithm=ALGORITHM)


def access_token_for(user: User) -> str:
    """Kullanıcının güncel oturum sürümüyle erişim anahtarı üretir."""
    return create_access_token({"sub": str(user.id), "ver": user.token_version or 1})


def get_current_user(token: str = Depends(oauth2_scheme), db: Session = Depends(get_db)) -> User:
    credentials_exception = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Geçersiz token",
        headers={"WWW-Authenticate": "Bearer"},
    )
    try:
        payload = jwt.decode(token, SECRET_KEY, algorithms=[ALGORITHM])
        # Süresiz eski anahtarlar ("typ" yok) artık kabul edilmez.
        if payload.get("typ") != ACCESS_TOKEN_TYPE:
            raise credentials_exception
        user_id = int(payload.get("sub"))
        version = int(payload.get("ver"))
    except (JWTError, TypeError, ValueError):
        raise credentials_exception

    user = db.query(User).filter(User.id == user_id).first()
    if user is None:
        raise credentials_exception
    # "Tüm cihazlardan çıkış" / şifre değişikliği sonrası eski anahtarlar düşer.
    if version != (user.token_version or 1):
        raise credentials_exception
    return user
