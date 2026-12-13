from sqlalchemy import Boolean, Column, Integer, String, DateTime, JSON, false, func
from database import Base
from sqlalchemy.orm import relationship

class User(Base):
    __tablename__ = "users"

    id         = Column(Integer, primary_key=True, index=True)
    email      = Column(String, unique=True, nullable=False, index=True)
    username   = Column(String, unique=True, nullable=False)
    hashed_password = Column(String, nullable=False)
    created_at = Column(DateTime(timezone=True), server_default=func.now())

    # Çamaşır ayarları: {"<kategori>": {"enabled": bool, "wear_limit": int|null}}
    laundry_rules = Column(JSON, nullable=True)

    # Gönüllü veri paylaşımı: yalnızca kullanıcı açıkça kabul ederse
    # yüklediği kıyafet fotoğrafları ve seçtiği kategori, kategori modelini
    # iyileştirmek için saklanır. Varsayılan kapalıdır; kapatınca paylaşılan
    # örnekler silinir (bkz. contributions.py).
    data_sharing = Column(Boolean, nullable=False, default=False, server_default=false())
    data_sharing_updated_at = Column(DateTime(timezone=True), nullable=True)

  
    # class içine:
    clothes  = relationship("Clothing", back_populates="owner")
    outfits  = relationship("Outfit",   back_populates="owner")
    calendar_events = relationship("CalendarEvent", back_populates="owner")