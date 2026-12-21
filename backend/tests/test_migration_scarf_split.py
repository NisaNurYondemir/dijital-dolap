"""d6e7f8a9b0c1: eski "sal" kayıtları atkıya taşınır, eski hesaplar tanıtım
akışını görmez, yeni sütunlar eklenir. SQLite'ta yalnızca bu adım çalıştırılır."""
import importlib.util
import json
from pathlib import Path

import sqlalchemy as sa
from alembic.migration import MigrationContext
from alembic.operations import Operations

_PATH = Path(__file__).resolve().parents[1] / "alembic" / "versions" / \
    "d6e7f8a9b0c1_hijab_onboarding_and_scarf_split.py"


def _load():
    spec = importlib.util.spec_from_file_location("mig_d6e7", _PATH)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _run(engine, fn):
    with engine.begin() as conn:
        with Operations.context(MigrationContext.configure(conn)):
            fn()


def test_upgrade_ve_downgrade():
    mig = _load()
    assert mig.down_revision == "c4d5e6f7a8b9"
    engine = sa.create_engine("sqlite://", poolclass=sa.pool.StaticPool)
    with engine.begin() as c:
        c.execute(sa.text("CREATE TABLE users (id INTEGER PRIMARY KEY, laundry_rules JSON)"))
        c.execute(sa.text("CREATE TABLE clothes (id INTEGER PRIMARY KEY, category VARCHAR)"))
        c.execute(sa.text("INSERT INTO users (id, laundry_rules) VALUES (1, :r), (2, NULL)"),
                  {"r": json.dumps({"sal": {"enabled": True, "wear_limit": 3}})})
        c.execute(sa.text("INSERT INTO clothes (category) VALUES ('sal'), ('jean')"))

    _run(engine, mig.upgrade)
    with engine.begin() as c:
        cats = [r[0] for r in c.execute(sa.text("SELECT category FROM clothes ORDER BY id"))]
        assert cats == ["atki", "jean"]
        rows = c.execute(sa.text(
            "SELECT id, hijab, onboarded_at, laundry_rules FROM users ORDER BY id"
        )).fetchall()
        assert all(r.onboarded_at is not None for r in rows)
        assert all(not r.hijab for r in rows)
        rules = json.loads(rows[0].laundry_rules)
        assert rules["atki"] == rules["sal"] == {"enabled": True, "wear_limit": 3}

    _run(engine, mig.downgrade)
    with engine.begin() as c:
        cats = [r[0] for r in c.execute(sa.text("SELECT category FROM clothes ORDER BY id"))]
        assert cats == ["sal", "jean"]
        cols = [r[1] for r in c.execute(sa.text("PRAGMA table_info(users)"))]
        assert "hijab" not in cols and "onboarded_at" not in cols
