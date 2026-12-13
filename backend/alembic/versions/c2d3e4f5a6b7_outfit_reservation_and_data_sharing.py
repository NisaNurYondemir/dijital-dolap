"""Kombini etkinlik için ayırma + gönüllü veri paylaşımı izni."""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = 'c2d3e4f5a6b7'
down_revision: Union[str, Sequence[str], None] = 'b1c2d3e4f5a6'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        'outfits',
        sa.Column('reserved_event_id', sa.Integer(), nullable=True),
    )
    op.create_foreign_key(
        'fk_outfits_reserved_event_id', 'outfits', 'calendar_events',
        ['reserved_event_id'], ['id'], ondelete='SET NULL',
    )
    op.create_index(
        'ix_outfits_reserved_event_id', 'outfits', ['reserved_event_id'],
    )
    op.add_column(
        'users',
        sa.Column('data_sharing', sa.Boolean(), nullable=False,
                  server_default=sa.false()),
    )
    op.add_column(
        'users',
        sa.Column('data_sharing_updated_at', sa.DateTime(timezone=True),
                  nullable=True),
    )


def downgrade() -> None:
    op.drop_column('users', 'data_sharing_updated_at')
    op.drop_column('users', 'data_sharing')
    op.drop_index('ix_outfits_reserved_event_id', table_name='outfits')
    op.drop_constraint('fk_outfits_reserved_event_id', 'outfits', type_='foreignkey')
    op.drop_column('outfits', 'reserved_event_id')
