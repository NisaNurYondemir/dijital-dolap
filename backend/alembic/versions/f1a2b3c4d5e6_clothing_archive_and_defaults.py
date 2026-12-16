"""Kıyafet arşivi (deleted_at) + kategoriye göre otomatik bayraklar.

- clothes.deleted_at: giyim geçmişinde yer alan parça silinince kayıt
  arşivlenir; geçmişte görünmeye devam eder.
- Mevcut kayıtlara kategori varsayılanları uygulanır (yalnızca eksikse):
  sandalet / loafer-babet / terlik / şort yağmura dayanıksız; gömlek ve
  etek ütü ister (ütülenmiş kabul edilir); "tüm mevsim" çizmeler kışlık.
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = 'f1a2b3c4d5e6'
down_revision: Union[str, Sequence[str], None] = 'e7f8a9b0c1d2'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        'clothes',
        sa.Column('deleted_at', sa.DateTime(timezone=True), nullable=True),
    )
    op.execute(
        "UPDATE clothes SET rain_sensitive = TRUE "
        "WHERE category IN ('sandalet', 'loafer', 'terlik', 'sort') "
        "AND rain_sensitive = FALSE"
    )
    op.execute(
        "UPDATE clothes SET needs_ironing = TRUE, is_ironed = TRUE "
        "WHERE category IN ('gomlek', 'etek') AND needs_ironing = FALSE"
    )
    op.execute(
        "UPDATE clothes SET season = 'kis' "
        "WHERE category = 'cizme' AND season = 'tum'"
    )


def downgrade() -> None:
    op.drop_column('clothes', 'deleted_at')
