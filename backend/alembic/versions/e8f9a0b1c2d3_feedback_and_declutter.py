"""Kombin beğeni geri bildirimi ve elden çıkarma (bağış) alanları.

- outfit_feedback: öneri kartındaki beğendim/beğenmedim.
- clothes.removed_reason: bağış/satış/geri dönüşümle dolaptan çıkarıldı.
- clothes.declutter_snoozed_until: "Tutuyorum" denince öneri susar.

Revision ID: e8f9a0b1c2d3
Revises: d6e7f8a9b0c1
Create Date: 2026-12-16
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "e8f9a0b1c2d3"
down_revision: Union[str, Sequence[str], None] = "d6e7f8a9b0c1"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column("clothes", sa.Column("removed_reason", sa.String(length=20), nullable=True))
    op.add_column(
        "clothes",
        sa.Column("declutter_snoozed_until", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_table(
        "outfit_feedback",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("user_id", sa.Integer(),
                  sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("item_key", sa.String(length=400), nullable=False),
        sa.Column("clothing_ids", sa.JSON(), nullable=False),
        sa.Column("liked", sa.Boolean(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.func.now()),
        sa.UniqueConstraint("user_id", "item_key"),
    )
    op.create_index("ix_outfit_feedback_id", "outfit_feedback", ["id"])
    op.create_index("ix_outfit_feedback_user_id", "outfit_feedback", ["user_id"])


def downgrade() -> None:
    op.drop_index("ix_outfit_feedback_user_id", table_name="outfit_feedback")
    op.drop_index("ix_outfit_feedback_id", table_name="outfit_feedback")
    op.drop_table("outfit_feedback")
    op.drop_column("clothes", "declutter_snoozed_until")
    op.drop_column("clothes", "removed_reason")
