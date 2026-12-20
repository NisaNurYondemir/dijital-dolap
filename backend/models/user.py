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

    # Tesettür ayarı: açıksa öneri motoru her kombine dolaptaki şallardan
    # renk uyumu en iyi olanı ekler (bkz. suggestion.suggest_outfits).
    tesettur = Column(Boolean, nullable=False, default=False, server_default=false())

  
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

