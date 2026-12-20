"""Tesettür ayarı ve şal/atkı ayrımı.

- users.tesettur (bool, varsayılan kapalı): açıksa öneri motoru her
  kombine bir şal ekler.
- "sal" kategorisi artık yalnızca şal (örtü/pashmina) demek; kışlık boyun
  atkısı için yeni "atki" alt türü var. Eski "Şal/atkı" kayıtları SQL ile
  ayrılamaz (fotoğrafa bakmak gerekir); bunun için
  `python scripts/sal_atki_ayir.py` CLIP ile yeniden sınıflandırır.

Revision ID: b7c8d9e0f1a2
Revises: a1b2c3d4e5f7
Create Date: 2026-12-20
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "b7c8d9e0f1a2"
down_revision: Union[str, Sequence[str], None] = "a1b2c3d4e5f7"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        "users",
        sa.Column("tesettur", sa.Boolean(), nullable=False, server_default=sa.false()),
    )


def downgrade() -> None:
    op.execute("UPDATE clothes SET category = 'sal' WHERE category = 'atki'")
    op.drop_column("users", "tesettur")
