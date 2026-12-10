"""The keep-alive function answers for the public (anon) key and reveals nothing."""

from __future__ import annotations

from conftest import Db


def test_keep_alive_answers_ok_for_anyone(db: Db) -> None:
    answer = db.one("select public.keep_alive()")
    assert answer["ok"] is True and set(answer) == {"ok", "at"}
    assert db.one("select has_function_privilege('anon', 'public.keep_alive()', 'execute')")
