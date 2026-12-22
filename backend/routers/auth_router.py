import os
import uuid
from io import BytesIO
from pathlib import Path

from fastapi import (
    APIRouter,
    BackgroundTasks,
    Depends,
    File,
    HTTPException,
    Request,
    UploadFile,
    status,
)
from fastapi.responses import JSONResponse
from fastapi.security import OAuth2PasswordRequestForm
from PIL import Image, ImageOps, UnidentifiedImageError
from sqlalchemy.orm import Session
from pydantic import BaseModel, EmailStr

from auth import get_db, hash_password, verify_password, get_current_user
from auth_validation import (
    MIN_PASSWORD_LEN,
    normalize_email,
    validate_password,
    validate_username,
)
import account_deletion
import email_codes
import mailer
import refresh_tokens
from models.user import User
from rate_limit import RateLimiter

router = APIRouter(prefix="/auth", tags=["auth"])

# Login brute-force koruması: 15 dk içinde 5 hatalı deneme -> kilit.
_login_limiter = RateLimiter(max_attempts=5, window_seconds=900)
# Kod doğrulama / şifre sıfırlama uç noktaları için IP başına deneme sınırı.
_code_limiter = RateLimiter(max_attempts=20, window_seconds=900)
# Aynı adresten toplu hesap açılmasın: saatte en fazla 10 kayıt.
_register_limiter = RateLimiter(max_attempts=10, window_seconds=3600)

# Profil fotoğrafları: backend/uploads/avatars (main.py /uploads'ı servis eder)
AVATAR_DIR = Path(__file__).resolve().parent.parent / "uploads" / "avatars"
AVATAR_SIZE = 512
MAX_AVATAR_BYTES = 10 * 1024 * 1024


def email_verification_required() -> bool:
    """REQUIRE_EMAIL_VERIFICATION=false ile doğrulama kapatılabilir."""
    return os.getenv("REQUIRE_EMAIL_VERIFICATION", "true").strip().lower() not in (
        "0", "false", "no", "hayir", "hayır",
    )


def _client_ip(request: Request) -> str:
    return request.client.host if request.client else "unknown"


def _device(request: Request) -> str | None:
    """Oturumun açıldığı cihaz (bilgi amaçlı): kısaltılmış User-Agent."""
    return (request.headers.get("user-agent") or "")[:120] or None

# --- Şemalar ---
class RegisterRequest(BaseModel):
    email: EmailStr
    username: str
    password: str

class TokenResponse(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int  # erişim anahtarının ömrü (saniye)

class RefreshRequest(BaseModel):
    refresh_token: str

class ChangePasswordRequest(BaseModel):
    current_password: str
    new_password: str

class EmailRequest(BaseModel):
    email: EmailStr

class VerifyEmailRequest(BaseModel):
    email: EmailStr
    code: str

class ResetPasswordRequest(BaseModel):
    email: EmailStr
    code: str
    new_password: str

class DeleteAccountRequest(BaseModel):
    password: str

class ChangeUsernameRequest(BaseModel):
    new_username: str
    password: str


def _user_out(user: User) -> dict:
    return {
        "id": user.id,
        "username": user.username,
        "email": user.email,
        "email_verified": bool(user.email_verified),
        "avatar_url": user.avatar_path,
        # False ise uygulama kayıt sonrası tanıtım akışını gösterir.
        "onboarded": user.onboarded_at is not None,
        "hijab": bool(user.hijab),
    }


def _check_code_limit(request: Request) -> str:
    key = f"code:{_client_ip(request)}"
    if _code_limiter.blocked_for(key) is not None:
        raise HTTPException(
            status.HTTP_429_TOO_MANY_REQUESTS,
            "Çok fazla deneme yapıldı. Lütfen birkaç dakika sonra tekrar dene.",
        )
    return key


def _queue_verification(bg: BackgroundTasks, db: Session, user: User) -> None:
    code = email_codes.issue_code(db, user.id, email_codes.PURPOSE_VERIFY)
    bg.add_task(
        mailer.send_verification_code, user.email, user.username, code,
        email_codes.CODE_TTL_MINUTES[email_codes.PURPOSE_VERIFY],
    )

@router.post("/change-password", status_code=200)
def change_password(
    req: ChangePasswordRequest,
    request: Request,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    if not verify_password(req.current_password, current_user.hashed_password):
        raise HTTPException(400, "Mevcut şifre hatalı")
    error = validate_password(req.new_password)
    if error:
        raise HTTPException(400, error)
    if verify_password(req.new_password, current_user.hashed_password):
        raise HTTPException(400, "Yeni şifre mevcut şifreyle aynı olamaz")
    current_user.hashed_password = hash_password(req.new_password)
    db.commit()
    # Şifre değişince diğer cihazlardaki oturumlar kapanır; bu cihaz yeni
    # anahtarlarla oturumda kalır.
    refresh_tokens.revoke_all(db, current_user)
    return {
        "message": "Şifre başarıyla değiştirildi",
        **refresh_tokens.issue_session(db, current_user, _device(request)),
    }
# --- Endpoint'ler ---
@router.post("/register", status_code=201)
def register(
    req: RegisterRequest,
    request: Request,
    bg: BackgroundTasks,
    db: Session = Depends(get_db),
):
    email = normalize_email(req.email)
    username = (req.username or "").strip()

    error = validate_username(username)
    if error:
        raise HTTPException(400, error)
    error = validate_password(req.password)
    if error:
        raise HTTPException(400, error)

    if db.query(User).filter(User.email == email).first():
        raise HTTPException(400, "Bu e-posta zaten kayıtlı")
    if db.query(User).filter(User.username == username).first():
        raise HTTPException(400, "Bu kullanıcı adı zaten alınmış")

    limit_key = f"register:{_client_ip(request)}"
    if _register_limiter.blocked_for(limit_key) is not None:
        raise HTTPException(
            status.HTTP_429_TOO_MANY_REQUESTS,
            "Bu ağdan çok fazla hesap açıldı. Lütfen daha sonra tekrar dene.",
        )
    _register_limiter.hit(limit_key)

    required = email_verification_required()
    user = User(
        email=email,
        username=username,
        hashed_password=hash_password(req.password),
        email_verified=not required,
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    if required:
        _queue_verification(bg, db, user)
    return {**_user_out(user), "verification_required": required}

@router.post("/login", response_model=TokenResponse)
def login(
    request: Request,
    bg: BackgroundTasks,
    form: OAuth2PasswordRequestForm = Depends(),
    db: Session = Depends(get_db),
):
    email = normalize_email(form.username)
    key = f"{_client_ip(request)}:{email}"

    remaining = _login_limiter.blocked_for(key)
    if remaining is not None:
        raise HTTPException(
            status.HTTP_429_TOO_MANY_REQUESTS,
            "Çok fazla hatalı deneme. Lütfen birkaç dakika sonra tekrar dene.",
        )

    user = db.query(User).filter(User.email == email).first()
    if not user or not verify_password(form.password, user.hashed_password):
        _login_limiter.hit(key)
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "E-posta veya şifre hatalı")

    _login_limiter.reset(key)
    if email_verification_required() and not user.email_verified:
        # Şifre doğru ama e-posta doğrulanmamış: (bekleme süresi geçtiyse)
        # yeni kod gönder; uygulama 403'ü görünce kod ekranını açar.
        if email_codes.seconds_until_resend(db, user.id, email_codes.PURPOSE_VERIFY) == 0:
            _queue_verification(bg, db, user)
        # HTTPException fırlatılırsa arka plan görevleri çalışmaz; bu yüzden
        # 403 cevabı görevlerle birlikte elle dönülür.
        return JSONResponse(
            status_code=status.HTTP_403_FORBIDDEN,
            content={"detail": "E-posta adresin henüz doğrulanmadı. "
                               "Mailine gelen 6 haneli kodu gir."},
            background=bg,
        )
    return refresh_tokens.issue_session(db, user, _device(request))


@router.post("/refresh", response_model=TokenResponse)
def refresh(req: RefreshRequest, request: Request, db: Session = Depends(get_db)):
    """Yenileme anahtarıyla yeni erişim + yenileme anahtarı verir.

    Uygulama bunu erişim anahtarının süresi dolunca sessizce çağırır.
    """
    try:
        return refresh_tokens.rotate(db, req.refresh_token, _device(request))
    except refresh_tokens.InvalidRefreshToken:
        raise HTTPException(
            status.HTTP_401_UNAUTHORIZED,
            "Oturumun sona erdi. Lütfen tekrar giriş yap.",
        )


@router.post("/logout")
def logout(req: RefreshRequest, db: Session = Depends(get_db)):
    """Bu cihazın oturumunu kapatır (yenileme anahtarını iptal eder)."""
    refresh_tokens.revoke(db, req.refresh_token)
    return {"message": "Çıkış yapıldı"}


@router.post("/logout-all")
def logout_all(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Tüm cihazlardaki oturumları (bu cihaz dahil) kapatır."""
    refresh_tokens.revoke_all(db, current_user)
    return {"message": "Tüm cihazlardan çıkış yapıldı"}

@router.get("/me")
def me(current_user: User = Depends(get_current_user)):
    return _user_out(current_user)


# ---------- E-posta doğrulama ----------

@router.post("/verify-email", response_model=TokenResponse)
def verify_email(
    req: VerifyEmailRequest,
    request: Request,
    db: Session = Depends(get_db),
):
    """Kayıtta gelen kodu doğrular; başarılıysa doğrudan oturum açar."""
    limit_key = _check_code_limit(request)
    user = db.query(User).filter(User.email == normalize_email(req.email)).first()
    if user is None:
        _code_limiter.hit(limit_key)
        raise HTTPException(400, "Kod hatalı")
    if user.email_verified:
        # Önceden burada kod sorulmadan oturum açılıyordu: e-postayı bilen
        # herkes doğrulanmış bir hesaba girebiliyordu. Doğrulanmış hesap
        # artık yalnızca şifreyle giriş yapar.
        raise HTTPException(400, "Bu hesap zaten doğrulanmış. Şifrenle giriş yapabilirsin.")
    error = email_codes.check_code(db, user.id, email_codes.PURPOSE_VERIFY, req.code)
    if error:
        _code_limiter.hit(limit_key)
        raise HTTPException(400, error)
    user.email_verified = True
    db.commit()
    return refresh_tokens.issue_session(db, user, _device(request))


@router.post("/resend-verification")
def resend_verification(
    req: EmailRequest,
    request: Request,
    bg: BackgroundTasks,
    db: Session = Depends(get_db),
):
    _check_code_limit(request)
    user = db.query(User).filter(User.email == normalize_email(req.email)).first()
    # Hesabın var olup olmadığını belli etmemek için aynı cevap döner.
    if user is not None and not user.email_verified:
        wait = email_codes.seconds_until_resend(db, user.id, email_codes.PURPOSE_VERIFY)
        if wait > 0:
            raise HTTPException(429, f"Yeni kod için {wait} saniye bekle.")
        _queue_verification(bg, db, user)
    return {"message": "Kod e-posta adresine gönderildi"}


# ---------- Şifremi unuttum ----------

@router.post("/forgot-password")
def forgot_password(
    req: EmailRequest,
    request: Request,
    bg: BackgroundTasks,
    db: Session = Depends(get_db),
):
    """Kayıtlıysa e-postaya şifre sıfırlama kodu gönderir.

    Kayıtlı olmayan adres için de aynı cevap döner (hesap varlığı sızmasın).
    """
    _check_code_limit(request)
    user = db.query(User).filter(User.email == normalize_email(req.email)).first()
    if user is not None:
        wait = email_codes.seconds_until_resend(db, user.id, email_codes.PURPOSE_RESET)
        if wait > 0:
            raise HTTPException(429, f"Yeni kod için {wait} saniye bekle.")
        code = email_codes.issue_code(db, user.id, email_codes.PURPOSE_RESET)
        bg.add_task(
            mailer.send_reset_code, user.email, user.username, code,
            email_codes.CODE_TTL_MINUTES[email_codes.PURPOSE_RESET],
        )
    return {
        "message": "Bu adres kayıtlıysa şifre sıfırlama kodu gönderildi",
    }


@router.post("/reset-password")
def reset_password(
    req: ResetPasswordRequest,
    request: Request,
    db: Session = Depends(get_db),
):
    limit_key = _check_code_limit(request)
    error = validate_password(req.new_password)
    if error:
        raise HTTPException(400, error)
    user = db.query(User).filter(User.email == normalize_email(req.email)).first()
    if user is None:
        _code_limiter.hit(limit_key)
        raise HTTPException(400, "Kod hatalı")
    error = email_codes.check_code(db, user.id, email_codes.PURPOSE_RESET, req.code)
    if error:
        _code_limiter.hit(limit_key)
        raise HTTPException(400, error)
    user.hashed_password = hash_password(req.new_password)
    # Mailine gelen kodu girebildiğine göre adresin sahibi: doğrulanmış say.
    user.email_verified = True
    db.commit()
    # Şifre sıfırlandı: açık kalmış (belki çalınmış) bütün oturumları kapat.
    refresh_tokens.revoke_all(db, user)
    return {"message": "Şifren yenilendi. Yeni şifrenle giriş yapabilirsin."}


# ---------- Hesabı silme ----------

@router.post("/delete-account")
def delete_account(
    req: DeleteAccountRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Hesabı, dolabı ve bütün fotoğrafları kalıcı olarak siler (şifre ister)."""
    key = f"delete:{current_user.id}"
    if _login_limiter.blocked_for(key) is not None:
        raise HTTPException(
            status.HTTP_429_TOO_MANY_REQUESTS,
            "Çok fazla hatalı deneme. Lütfen birkaç dakika sonra tekrar dene.",
        )
    if not verify_password(req.password, current_user.hashed_password):
        _login_limiter.hit(key)
        raise HTTPException(400, "Şifre hatalı")
    account_deletion.delete_account(db, current_user)
    return {"message": "Hesabın silindi"}


# ---------- Profil: kullanıcı adı ve fotoğraf ----------

@router.post("/change-username")
def change_username(
    req: ChangeUsernameRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    if not verify_password(req.password, current_user.hashed_password):
        raise HTTPException(400, "Şifre hatalı")
    username = (req.new_username or "").strip()
    error = validate_username(username)
    if error:
        raise HTTPException(400, error)
    if username == current_user.username:
        raise HTTPException(400, "Yeni kullanıcı adı mevcut adla aynı")
    taken = (
        db.query(User)
        .filter(User.username == username, User.id != current_user.id)
        .first()
    )
    if taken:
        raise HTTPException(400, "Bu kullanıcı adı zaten alınmış")
    current_user.username = username
    db.commit()
    return _user_out(current_user)


def _remove_avatar_file(path: str | None) -> None:
    if not path:
        return
    name = Path(path).name
    try:
        (AVATAR_DIR / name).unlink(missing_ok=True)
    except OSError:
        pass


def make_avatar(data: bytes) -> bytes:
    """Görseli ortadan kare kırpar, 512 px JPEG'e çevirir."""
    img = Image.open(BytesIO(data))
    img = ImageOps.exif_transpose(img)  # telefon fotoğrafları yan dönmesin
    img = ImageOps.fit(img.convert("RGB"), (AVATAR_SIZE, AVATAR_SIZE),
                       Image.Resampling.LANCZOS)
    out = BytesIO()
    img.save(out, format="JPEG", quality=88)
    return out.getvalue()


@router.post("/me/avatar")
async def upload_avatar(
    file: UploadFile = File(...),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    data = await file.read()
    if len(data) > MAX_AVATAR_BYTES:
        raise HTTPException(400, "Fotoğraf en fazla 10 MB olabilir")
    try:
        jpeg = make_avatar(data)
    except (UnidentifiedImageError, OSError, ValueError):
        raise HTTPException(400, "Geçerli bir fotoğraf seçilmedi")
    AVATAR_DIR.mkdir(parents=True, exist_ok=True)
    filename = f"{current_user.id}_{uuid.uuid4().hex}.jpg"
    (AVATAR_DIR / filename).write_bytes(jpeg)
    _remove_avatar_file(current_user.avatar_path)
    current_user.avatar_path = f"uploads/avatars/{filename}"
    db.commit()
    return _user_out(current_user)


@router.delete("/me/avatar")
def delete_avatar(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    _remove_avatar_file(current_user.avatar_path)
    current_user.avatar_path = None
    db.commit()
    return _user_out(current_user)

