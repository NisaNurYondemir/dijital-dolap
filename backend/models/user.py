from sqlalchemy import Boolean, Column, Integer, String, DateTime, JSON, ForeignKey, false, func
from database import Base
from sqlalchemy.orm import relationship

class User(Base):
    __tablename__ = "users"

    id         = Column(Integer, primary_key=True, index=True)
    email      = Column(String, unique=True, nullable=False, index=True)
    username   = Column(String, unique=True, nullable=False)
    hashed_password = Column(String, nullable=False)
    created_at = Column(DateTime(timezone=True), server_default=func.now())

    # Kayıtta e-postaya gönderilen kodla doğrulanır. Doğrulanmamış hesap
    # giriş yapamaz (REQUIRE_EMAIL_VERIFICATION=false ile kapatılabilir).
    email_verified = Column(Boolean, nullable=False, default=False,
                            server_default="false")
    # Profil fotoğrafı: "uploads/avatars/<dosya>.jpg" (yoksa None)
    avatar_path = Column(String, nullable=True)

    # Çamaşır ayarları: {"<kategori>": {"enabled": bool, "wear_limit": int|null}}
    laundry_rules = Column(JSON, nullable=True)

    # Gönüllü veri paylaşımı: yalnızca kullanıcı açıkça kabul ederse
    # yüklediği kıyafet fotoğrafları ve seçtiği kategori, kategori modelini
    # iyileştirmek için saklanır. Varsayılan kapalıdır; kapatınca paylaşılan
    # örnekler silinir (bkz. contributions.py).
    data_sharing = Column(Boolean, nullable=False, default=False, server_default=false())
    data_sharing_updated_at = Column(DateTime(timezone=True), nullable=True)

    # Oturum sürümü: erişim anahtarlarına (access token) "ver" olarak yazılır.
    # "Tüm cihazlardan çıkış" ve şifre değişikliğinde 1 artırılır; böylece
    # eski erişim anahtarları süreleri dolmadan da geçersiz olur.
    token_version = Column(Integer, nullable=False, default=1, server_default="1")

    # Kombin tercihleri (kayıttaki tanıtım akışı, sonra Ayarlar).
    # Tesettür: açıkken her kombine şal eklenir.
    hijab = Column(Boolean, nullable=False, default=False, server_default=false())
    # {"styles": [...], "colors": [...], "exclusions": {"all": [...],
    #  "school": [...], ...} | yok}. Yeni tanıtım soruları buraya eklenir.
    preferences = Column(JSON, nullable=True)
    # Tanıtım akışını bitirdiği (ya da atladığı) an. None ise uygulama
    # girişte tanıtım akışını gösterir. Eski hesaplar migration'da doldurulur.
    onboarded_at = Column(DateTime(timezone=True), nullable=True)

  
    # class içine:
    clothes  = relationship("Clothing", back_populates="owner")
    outfits  = relationship("Outfit",   back_populates="owner")
    calendar_events = relationship("CalendarEvent", back_populates="owner")


class EmailCode(Base):
    """E-posta ile gönderilen tek kullanımlık 6 haneli kodlar.

    purpose: "verify" (kayıt doğrulama) veya "reset" (şifre sıfırlama).
    Kodun kendisi saklanmaz; yalnızca hash'i tutulur.
    """
    __tablename__ = "email_codes"

    id         = Column(Integer, primary_key=True)
    user_id    = Column(Integer, ForeignKey("users.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    purpose    = Column(String(16), nullable=False)
    code_hash  = Column(String(64), nullable=False)
    expires_at = Column(DateTime(timezone=True), nullable=False)
    attempts   = Column(Integer, nullable=False, default=0, server_default="0")
    used       = Column(Boolean, nullable=False, default=False,
                        server_default="false")
    created_at = Column(DateTime(timezone=True), server_default=func.now())



class RefreshToken(Base):
    """Uzun ömürlü, iptal edilebilir yenileme anahtarları (refresh token).

    Her girişte cihaza bir tane verilir. Uygulama kısa ömürlü erişim anahtarının
    süresi dolunca bununla sessizce yenisini alır; her kullanımda anahtar
    değişir (rotation). Anahtarın kendisi saklanmaz, yalnızca SHA-256 özeti.
    """
    __tablename__ = "refresh_tokens"

    id         = Column(Integer, primary_key=True)
    user_id    = Column(Integer, ForeignKey("users.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    token_hash = Column(String(64), nullable=False, unique=True, index=True)
    created_at = Column(DateTime(timezone=True), nullable=False)
    expires_at = Column(DateTime(timezone=True), nullable=False)
    # Yenilemede yerine yenisi verildiği an (eski anahtar artık kullanılmaz).
    rotated_at = Column(DateTime(timezone=True), nullable=True)
    # Çıkış, tüm cihazlardan çıkış veya şifre değişikliğiyle iptal edildiği an.
    revoked_at = Column(DateTime(timezone=True), nullable=True)
    # Hangi cihazdan açıldığı (yalnızca bilgi amaçlı, kısaltılmış User-Agent).
    device     = Column(String(120), nullable=True)
