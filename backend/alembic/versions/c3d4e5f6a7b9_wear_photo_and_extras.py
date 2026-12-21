"""Giyim kaydına kombin fotoğrafı ve sonradan eklenen parça işareti."""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = "c3d4e5f6a7b9"
down_revision: Union[str, Sequence[str], None] = "b7c8d9e0f1a2"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column("wear_history", sa.Column("photo_path", sa.String(), nullable=True))
    op.add_column(
        "wear_items",
        sa.Column("is_extra", sa.Boolean(), nullable=False,
                  server_default=sa.false()),
    )


def downgrade() -> None:
    op.drop_column("wear_items", "is_extra")
    op.drop_column("wear_history", "photo_path")
