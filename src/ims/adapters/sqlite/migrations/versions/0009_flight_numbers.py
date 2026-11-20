"""Flight numbers, mission names and take-off / landing times.

Existing flights are numbered per project in the order they were flown and logged, so
the numbering continues from them.

Revision ID: 0009
Revises: 0008
Create Date: 2026-11-20
"""

from __future__ import annotations

import sqlalchemy as sa
from alembic import op

revision = "0009"
down_revision = "0008"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("sorties") as batch:
        batch.add_column(sa.Column("flight_no", sa.Integer(), nullable=False, server_default="0"))
        batch.add_column(sa.Column("mission", sa.Text(), nullable=False, server_default=""))
        batch.add_column(sa.Column("took_off_at", sa.String(8)))
        batch.add_column(sa.Column("landed_at", sa.String(8)))
    op.execute(
        """
        update sorties set flight_no = (
            select n from (
                select id, row_number() over (
                    partition by project_id order by flown_on, recorded_at, id) as n
                from sorties) numbered
            where numbered.id = sorties.id)
        """
    )


def downgrade() -> None:
    with op.batch_alter_table("sorties") as batch:
        for column in ("landed_at", "took_off_at", "mission", "flight_no"):
            batch.drop_column(column)
