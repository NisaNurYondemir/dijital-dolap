"""E-posta doğrulama, şifre sıfırlama kodları ve profil fotoğrafı."""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = 'c2d3e4f5a6b7'
down_revision: Union[str, Sequence[str], None] = 'b1c2d3e4f5a6'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    # Mevcut hesaplar doğrulanmış sayılır (geriye dönük olarak kilitlenmesinler);
    # sonra varsayılan false yapılır, yeni kayıtlar kodla doğrulanır.
    op.add_column(
        'users',
        sa.Column('email_verified', sa.Boolean(), nullable=False,
                  server_default=sa.true()),
    )
    op.alter_column('users', 'email_verified', server_default=sa.false())
    op.add_column('users', sa.Column('avatar_path', sa.String(), nullable=True))

    op.create_table(
        'email_codes',
        sa.Column('id', sa.Integer(), primary_key=True),
        sa.Column('user_id', sa.Integer(),
                  sa.ForeignKey('users.id', ondelete='CASCADE'),
                  nullable=False),
        sa.Column('purpose', sa.String(length=16), nullable=False),
        sa.Column('code_hash', sa.String(length=64), nullable=False),
        sa.Column('expires_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('attempts', sa.Integer(), nullable=False, server_default='0'),
        sa.Column('used', sa.Boolean(), nullable=False,
                  server_default=sa.false()),
        sa.Column('created_at', sa.DateTime(timezone=True),
                  server_default=sa.func.now()),
    )
    op.create_index('ix_email_codes_user_id', 'email_codes', ['user_id'])


def downgrade() -> None:
    op.drop_index('ix_email_codes_user_id', table_name='email_codes')
    op.drop_table('email_codes')
    op.drop_column('users', 'avatar_path')
    op.drop_column('users', 'email_verified')
