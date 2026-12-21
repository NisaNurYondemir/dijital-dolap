from sqlalchemy import (
    JSON, Boolean, Column, DateTime, Float, ForeignKey, Integer, String, false, func,
)
from sqlalchemy.orm import relationship
from database import Base

class Clothing(Base):
    __tablename__ = "clothes"
    
    id          = Column(Integer, primary_key=True, index=True)
    user_id     = Column(Integer, ForeignKey("users.id"), nullable=False)

    # Kategori
    # Alt tür anahtarı ("tshirt", "jean", "takim elbise" ...; bkz. taxonomy.py)
    category    = Column(String, nullable=False)
    # Ana kategori ("ust", "alt", "dis", "tek", "ayakkabi", "aksesuar", "ic", "diger")
    main_category = Column(String, nullable=False, index=True)
    category_source = Column(String, nullable=True)       # clip | manual
    category_confidence = Column(Float, nullable=True)    # CLIP alt tür olasılığı (0-1)
    season      = Column(String, nullable=False)   # "yaz", "kis", "ilkbahar", "sonbahar", "tum"

    # Renk (HSL) - baskın renk
    hue         = Column(Float, nullable=True)     # 0-360
    saturation  = Column(Float, nullable=True)     # 0-100
    lightness   = Column(Float, nullable=True)     # 0-100
    color_name  = Column(String, nullable=True)    # "lacivert", "kırmızı" vb.

    # Renk paleti: [{name, hue, saturation, lightness, ratio}, ...]
    # İlk eleman baskın renktir; çok renkli kıyafetlerde yan renkler de tutulur.
    palette     = Column(JSON, nullable=True)

    # Desen
    pattern            = Column(String, nullable=True)   # duz/cizgili/ekose/...
    pattern_scale      = Column(String, nullable=True)   # ince/orta/iri/bilinmiyor
    pattern_source     = Column(String, nullable=True)   # zero_shot/probe/manual
    pattern_confidence = Column(Float, nullable=True)    # 0-1

    # Durum
    is_dirty    = Column(Boolean, default=False)
    needs_ironing = Column(Boolean, default=False)
    is_ironed = Column(Boolean, nullable=False, default=False, server_default=false())
    # Kullanıcı işaretler: süet, keten vb. yağmur/karda önerilmez.
    rain_sensitive = Column(Boolean, nullable=False, default=False, server_default=false())
    # Son yıkamadan beri kaç kez giyildi (kirli otomatiği bu sayıya bakar)
    wear_count_since_wash = Column(Integer, nullable=False, default=0,
                                   server_default="0")

    # Görsel
    image_path  = Column(String, nullable=True)   # sunucu diskindeki yol

    created_at  = Column(DateTime(timezone=True), server_default=func.now())
    # Silinen ama giyim geçmişinde yer alan parça arşivlenir: dolapta, önerilerde
    # ve kombinlerde görünmez, geçmiş kayıtlarında görünmeye devam eder.
    deleted_at  = Column(DateTime(timezone=True), nullable=True)
    # Elden çıkarma: "bagis" | "satis" | "geri_donusum". Doluysa parça
    # dolaptan bağışlanarak/satılarak çıkarılmıştır (deleted_at da dolu).
    removed_reason = Column(String(20), nullable=True)
    # "Elden çıkar" önerisinde "Tutuyorum" denince bu tarihe kadar
    # önerilmez (varsayılan 90 gün).
    declutter_snoozed_until = Column(DateTime(timezone=True), nullable=True)

    owner       = relationship("User", back_populates="clothes")

    @property
    def is_wearable(self) -> bool:
        """Temiz VE (ütü gerektirmiyorsa VEYA ütülenmişse) giyilebilir."""
        return (not self.is_dirty) and ((not self.needs_ironing) or bool(self.is_ironed))