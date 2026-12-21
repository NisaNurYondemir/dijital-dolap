from sqlalchemy import (
    JSON,
    Boolean,
    and_,
    Column,
    DateTime,
    Float,
    ForeignKey,
    Integer,
    String,
    Table,
    UniqueConstraint,
    func,
)
from sqlalchemy.orm import relationship
from sqlalchemy.sql import expression
from database import Base

# Outfits ↔ Clothes arası many-to-many köprü tablosu
outfit_items = Table(
    "outfit_items",
    Base.metadata,
    Column("outfit_id",   Integer, ForeignKey("outfits.id"),  primary_key=True),
    Column("clothing_id", Integer, ForeignKey("clothes.id"),  primary_key=True),
)

# Outfits ↔ OccasionGroups arası many-to-many köprü tablosu.
# Bir kombin birden fazla amaca hizmet edebilir (okul + günlük gibi).
outfit_occasions = Table(
    "outfit_occasions",
    Base.metadata,
    Column(
        "outfit_id",
        Integer,
        ForeignKey("outfits.id", ondelete="CASCADE"),
        primary_key=True,
    ),
    Column(
        "occasion_group_id",
        Integer,
        ForeignKey("occasion_groups.id", ondelete="CASCADE"),
        primary_key=True,
    ),
)

# WearHistory ↔ Clothes arası many-to-many köprü tablosu.
# Kombin kaydedilmemiş olsa bile tek tek parça giyimi kaydedilebilsin diye.
wear_items = Table(
    "wear_items",
    Base.metadata,
    Column(
        "wear_id",
        Integer,
        ForeignKey("wear_history.id", ondelete="CASCADE"),
        primary_key=True,
    ),
    Column(
        "clothing_id",
        Integer,
        ForeignKey("clothes.id", ondelete="CASCADE"),
        primary_key=True,
    ),
    # Önerilen/kaydedilen kombine kullanıcının giyerken kendi eklediği parça
    # (ör. öneride olmayan bir atkı). Ayrıntıda "sonradan eklendi" görünür.
    Column(
        "is_extra",
        Boolean,
        nullable=False,
        default=False,
        server_default=expression.false(),
    ),
)


class Outfit(Base):
    __tablename__ = "outfits"

    id         = Column(Integer, primary_key=True, index=True)
    user_id    = Column(Integer, ForeignKey("users.id"), nullable=False)
    is_favorite = Column(Boolean, default=False, nullable=False)
    name        = Column(String(60), nullable=True)     # kullanıcı verirse
    description = Column(String(300), nullable=True)    # serbest açıklama
    # Kombinin parçalar bir aradayken (giyilmiş) fotoğrafı, ör. boydan
    # fotoğraftan parça eklerken çekilen fotoğraf. İsteğe bağlı.
    photo_path  = Column(String, nullable=True)
    created_at = Column(DateTime(timezone=True), server_default=func.now())
    # İleri tarihli bir etkinlik için ayrılmış kombin (düğün, mülakat...).
    # Etkinlik silinirse ayırma da kalkar.
    reserved_event_id = Column(
        Integer,
        ForeignKey("calendar_events.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )

    owner    = relationship("User",     back_populates="outfits")
    reserved_event = relationship("CalendarEvent")
    clothes  = relationship("Clothing", secondary=outfit_items)
    groups   = relationship(
        "OccasionGroup",
        secondary=outfit_occasions,
        back_populates="outfits",
    )


class WearHistory(Base):
    __tablename__ = "wear_history"

    id         = Column(Integer, primary_key=True, index=True)
    user_id    = Column(Integer, ForeignKey("users.id"),  nullable=False)
    # Kombin silinse bile giyim geçmişi korunsun
    outfit_id  = Column(
        Integer,
        ForeignKey("outfits.id", ondelete="SET NULL"),
        nullable=True,
    )
    worn_at    = Column(DateTime(timezone=True), server_default=func.now())

    # Kullanıcı geri bildirimi
    rating     = Column(Integer, nullable=True)    # 1-5
    # Sıcaklık hissi: -2 çok üşüdüm, -1 biraz üşüdüm, 0 tam ayarında,
    # +1 biraz sıcakladım, +2 çok sıcakladım. Öneri motoru bu sinyalle
    # kullanıcının üşüme/sıcaklama eğilimini öğrenir.
    comfort    = Column(Integer, nullable=True)
    occasion   = Column(String, nullable=True)     # okul, iş, arkadaş, romantik...
    occasion_group_id = Column(
        Integer,
        ForeignKey("occasion_groups.id", ondelete="SET NULL"),
        nullable=True,
    )
    note       = Column(String, nullable=True)

    # İleride hava durumu entegrasyonu için anlık görüntü
    weather_temp      = Column(Float, nullable=True)
    weather_condition = Column(String, nullable=True)
    location          = Column(String, nullable=True)

    # Kombinin giyilmiş, parçalar bir aradayken çekilmiş fotoğrafı
    # (uploads/wear/...). İsteğe bağlı.
    photo_path = Column(String, nullable=True)

    created_at = Column(DateTime(timezone=True), server_default=func.now())

    outfit  = relationship("Outfit")
    clothes = relationship("Clothing", secondary=wear_items)
    # Sonradan eklenen parçalar (salt okunur; yazma `wear_items` üzerinden).
    # omit_join=False şart: selectinload'ın kısayolu ek is_extra koşulunu
    # atlayıp tüm parçaları "sonradan eklendi" sayıyordu.
    extra_clothes = relationship(
        "Clothing",
        secondary=wear_items,
        primaryjoin=lambda: and_(
            WearHistory.id == wear_items.c.wear_id,
            wear_items.c.is_extra.is_(True),
        ),
        viewonly=True,
        omit_join=False,
    )
    occasion_group = relationship("OccasionGroup")

    @property
    def extra_ids(self) -> list[int]:
        return [item.id for item in self.extra_clothes]

class OutfitFeedback(Base):
    """Öneri kartındaki "beğendim / beğenmedim" geri bildirimi.

    Kombin kaydedilmeden de verilebildiği için parça kümesiyle tutulur:
    item_key = sıralı parça id'leri ("3-17-42"). Aynı kombine yeniden
    basılırsa kayıt güncellenir. Beğenilmeyen kombin bir daha önerilmez;
    içindeki ikililer ve parçalar öneri motorunda hafif ceza/ödül alır.
    """
    __tablename__ = "outfit_feedback"
    __table_args__ = (UniqueConstraint("user_id", "item_key"),)

    id         = Column(Integer, primary_key=True, index=True)
    user_id    = Column(Integer, ForeignKey("users.id", ondelete="CASCADE"),
                        nullable=False, index=True)
    item_key   = Column(String(400), nullable=False)
    clothing_ids = Column(JSON, nullable=False)
    liked      = Column(Boolean, nullable=False)
    created_at = Column(DateTime(timezone=True), server_default=func.now())
    updated_at = Column(DateTime(timezone=True), server_default=func.now(),
                        onupdate=func.now())
