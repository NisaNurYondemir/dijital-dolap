"""Kaydedilmiş kombine fotoğraf (parçalar bir aradayken, ör. boydan fotoğraf)."""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = "f0a1b2c3d4e6"
down_revision: Union[str, Sequence[str], None] = "e8f9a0b1c2d3"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column("outfits", sa.Column("photo_path", sa.String(), nullable=True))


def downgrade() -> None:
    op.drop_column("outfits", "photo_path")
