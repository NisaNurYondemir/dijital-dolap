"""Okul amaç gruplarını yeni "school" etkinlik tipine taşır.

Önceden "Okul" grupları "casual" sayılıyordu; bu yüzden tayt/eşofman
okula önerilebiliyordu. Adı okulu çağrıştıran ve tipi hâlâ "casual"
olan gruplar "school" yapılır (kullanıcının bilinçli seçtiği diğer
tiplere dokunulmaz).

Revision ID: a1b2c3d4e5f7
Revises: f1a2b3c4d5e6
Create Date: 2026-12-16
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "a1b2c3d4e5f7"
down_revision: Union[str, Sequence[str], None] = "f1a2b3c4d5e6"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

_TR = str.maketrans("İIıŞşĞğÜüÖöÇç", "iiissgguuoocc")
_SCHOOL = ("okul", "universite", "kampus", "lise", "sinav")


def _norm(value: str) -> str:
    value = (value or "").translate(_TR).lower()
    for ch in (" ", "-", "_"):
        value = value.replace(ch, "")
    return value.strip()


def _is_school(name: str) -> bool:
    n = _norm(name)
    return n == "ders" or any(word in n for word in _SCHOOL)


def upgrade() -> None:
    bind = op.get_bind()
    groups = sa.table(
        "occasion_groups",
        sa.column("id", sa.Integer),
        sa.column("name", sa.String),
        sa.column("occasion_type", sa.String),
    )
    rows = bind.execute(
        sa.select(groups.c.id, groups.c.name)
        .where(groups.c.occasion_type == "casual")
    ).fetchall()
    ids = [r.id for r in rows if _is_school(r.name)]
    if ids:
        bind.execute(
            groups.update().where(groups.c.id.in_(ids)).values(occasion_type="school")
        )


def downgrade() -> None:
    bind = op.get_bind()
    groups = sa.table("occasion_groups", sa.column("occasion_type", sa.String))
    bind.execute(
        groups.update().where(groups.c.occasion_type == "school")
        .values(occasion_type="casual")
    )
