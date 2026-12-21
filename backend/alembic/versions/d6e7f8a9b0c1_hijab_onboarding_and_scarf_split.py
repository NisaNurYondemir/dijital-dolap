"""Atkı/şal ayrımı, tesettür ayarı ve kayıt sonrası tanıtım akışı.

- "sal" alt türü eskiden hem kışlık atkıyı hem şalı tutuyordu. Artık
  "atki" (kışlık atkı) ve "sal" (tesettür şalı/eşarbı) ayrıdır. Eski "sal"
  kayıtları soğukta katman olarak kullanıldığı için "atki"ya taşınır;
  kullanıcı şal olanları düzenleme ekranından "Şal" yapabilir. Kullanıcının
  "sal" için kaydettiği çamaşır kuralı "atki"ya kopyalanır.
- users.hijab: tesettür ayarı (açıkken her kombine şal eklenir).
- users.preferences: tarz, renk ve etkinliğe göre istenmeyen parçalar.
- users.onboarded_at: tanıtım akışı bitti mi. Mevcut hesaplar için
  doldurulur; böylece akış yalnızca yeni kayıtlarda açılır.

Revision ID: d6e7f8a9b0c1
Revises: c4d5e6f7a8b9
Create Date: 2026-12-16
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "d6e7f8a9b0c1"
down_revision: Union[str, Sequence[str], None] = "c4d5e6f7a8b9"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        "users",
        sa.Column("hijab", sa.Boolean(), nullable=False, server_default=sa.false()),
    )
    op.add_column("users", sa.Column("preferences", sa.JSON(), nullable=True))
    op.add_column(
        "users",
        sa.Column("onboarded_at", sa.DateTime(timezone=True), nullable=True),
    )

    bind = op.get_bind()
    users = sa.table(
        "users",
        sa.column("id", sa.Integer),
        sa.column("laundry_rules", sa.JSON),
        sa.column("onboarded_at", sa.DateTime(timezone=True)),
    )
    bind.execute(users.update().values(onboarded_at=sa.func.now()))

    clothes = sa.table("clothes", sa.column("category", sa.String))
    bind.execute(
        clothes.update().where(clothes.c.category == "sal").values(category="atki")
    )

    for row in bind.execute(sa.select(users.c.id, users.c.laundry_rules)).fetchall():
        rules = row.laundry_rules
        if isinstance(rules, dict) and "sal" in rules and "atki" not in rules:
            updated = dict(rules)
            updated["atki"] = rules["sal"]
            bind.execute(
                users.update().where(users.c.id == row.id).values(laundry_rules=updated)
            )


def downgrade() -> None:
    bind = op.get_bind()
    clothes = sa.table("clothes", sa.column("category", sa.String))
    bind.execute(
        clothes.update().where(clothes.c.category == "atki").values(category="sal")
    )
    op.drop_column("users", "onboarded_at")
    op.drop_column("users", "preferences")
    op.drop_column("users", "hijab")
