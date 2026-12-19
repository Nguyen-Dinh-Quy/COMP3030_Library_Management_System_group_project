import os
from contextlib import contextmanager

from app.repositories.connection import connect


@contextmanager
def seed_transaction():
    user = os.environ.get("LIBRARY_ADMIN_USER", "lib_admin")
    password = os.environ.get("LIBRARY_ADMIN_PASSWORD")
    if not password:
        raise RuntimeError("Set LIBRARY_ADMIN_PASSWORD before seeding.")
    with connect(user, password, autocommit=False) as db, db.cursor() as cursor:
        cursor.execute("SELECT GET_LOCK(CONCAT(DATABASE(), ':demo-seed'), 5)")
        if cursor.fetchone()[0] != 1:
            raise RuntimeError("Another seeding process holds the database lock.")
        try:
            yield cursor
            db.commit()
        except BaseException:
            db.rollback()
            raise
        finally:
            cursor.execute("SELECT RELEASE_LOCK(CONCAT(DATABASE(), ':demo-seed'))")
            cursor.fetchone()
