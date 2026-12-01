"""Kıyafetlere iki seviyeli taksonomi alanları ekler.

`category` alt tür anahtarı olarak kalır. Yeni alanlar:
- main_category: ana kategori (ust/dis/alt/tek/ayakkabi/aksesuar/ic/diger)
- category_source: clip | manual
- category_confidence: CLIP alt tür olasılığı

Mevcut satırların main_category alanı taxonomy.main_of(category) ile
doldurulur, ardından NOT NULL yapılır.

Revision ID: a9b8c7d6e5f4
Revises: d5e6f7a8b9c0
Create Date: 2026-12-01
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

from taxonomy import main_of

revision: str = "a9b8c7d6e5f4"
down_revision: Union[str, Sequence[str], None] = "d5e6f7a8b9c0"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column("clothes", sa.Column("main_category", sa.String(), nullable=True))
    op.add_column("clothes", sa.Column("category_source", sa.String(), nullable=True))
    op.add_column("clothes", sa.Column("category_confidence", sa.Float(), nullable=True))

    bind = op.get_bind()
    rows = bind.execute(sa.text("SELECT id, category FROM clothes")).fetchall()
    for item_id, category in rows:
        bind.execute(
            sa.text("UPDATE clothes SET main_category = :m WHERE id = :id"),
            {"m": main_of(category or ""), "id": item_id},
        )

    with op.batch_alter_table("clothes") as batch:
        batch.alter_column("main_category", existing_type=sa.String(), nullable=False)
    op.create_index("ix_clothes_main_category", "clothes", ["main_category"])


def downgrade() -> None:
    op.drop_index("ix_clothes_main_category", table_name="clothes")
    with op.batch_alter_table("clothes") as batch:
        batch.drop_column("category_confidence")
        batch.drop_column("category_source")
        batch.drop_column("main_category")
