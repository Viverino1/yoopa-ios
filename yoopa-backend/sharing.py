import os
import sqlite3
import time
from contextlib import contextmanager
from pathlib import Path
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel, Field


class Location(BaseModel):
    latitude: float = Field(ge=-90, le=90, allow_inf_nan=False)
    longitude: float = Field(ge=-180, le=180, allow_inf_nan=False)
    accuracy: float = Field(ge=0, allow_inf_nan=False)
    updatedAt: float = Field(gt=0, allow_inf_nan=False)


@contextmanager
def transaction():
    if os.getenv("VERCEL") and not os.getenv("YOOPA_DB_PATH"):
        raise HTTPException(503, "Sharing needs persistent database storage")
    path = Path(os.getenv("YOOPA_DB_PATH", Path(__file__).with_name("sharing.sqlite3")))
    db = sqlite3.connect(path, isolation_level=None)
    db.row_factory = sqlite3.Row
    try:
        db.executescript("""
            CREATE TABLE IF NOT EXISTS connections (
                id TEXT PRIMARY KEY, first TEXT NOT NULL, second TEXT NOT NULL,
                UNIQUE(first, second)
            );
            CREATE INDEX IF NOT EXISTS connections_second ON connections(second);
            CREATE TABLE IF NOT EXISTS invites (
                id TEXT PRIMARY KEY, sender TEXT NOT NULL, expires REAL NOT NULL,
                recipient TEXT, connection_id TEXT
            );
            CREATE INDEX IF NOT EXISTS invites_sender ON invites(sender);
            CREATE TABLE IF NOT EXISTS locations (
                user_id TEXT PRIMARY KEY, latitude REAL NOT NULL, longitude REAL NOT NULL,
                accuracy REAL NOT NULL, updated_at REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS pauses (
                user_id TEXT PRIMARY KEY, paused_at REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS resumes (
                user_id TEXT PRIMARY KEY, resumed_at REAL NOT NULL
            );
        """)
        db.execute("BEGIN IMMEDIATE")
        yield db
        db.commit()
    finally:
        db.close()


def sharing_routes(current_user):
    router = APIRouter(prefix="/sharing")
    require_user = Depends(current_user)

    @router.post("/invite")
    def invite(response: Response, user: str = require_user):
        response.headers["Cache-Control"] = "no-store"
        now = time.time()
        with transaction() as db:
            existing = db.execute(
                "SELECT id FROM invites WHERE sender = ? AND recipient IS NULL AND expires > ?",
                (user, now),
            ).fetchone()
            if existing:
                return {"token": existing["id"]}
            token = str(uuid4())
            db.execute("DELETE FROM invites WHERE sender = ? AND expires <= ?", (user, now))
            db.execute(
                "INSERT INTO invites (id, sender, expires) VALUES (?, ?, ?)",
                (token, user, now + 86400),
            )
            return {"token": token}

    @router.post("/invite/{token}/accept", status_code=204)
    def accept(token: UUID, user: str = require_user):
        with transaction() as db:
            record = db.execute("SELECT * FROM invites WHERE id = ?", (str(token),)).fetchone()
            if not record or record["expires"] <= time.time() or record["sender"] == user:
                raise HTTPException(404, "Invite is unavailable")
            if record["recipient"]:
                active = db.execute(
                    "SELECT 1 FROM connections WHERE id = ?", (record["connection_id"],)
                ).fetchone()
                if record["recipient"] != user or not active:
                    raise HTTPException(409, "Invite has already been used")
                return
            first, second = sorted((user, record["sender"]))
            db.execute(
                "INSERT INTO connections VALUES (?, ?, ?) ON CONFLICT(first, second) DO NOTHING",
                (str(uuid4()), first, second),
            )
            connection_id = db.execute(
                "SELECT id FROM connections WHERE first = ? AND second = ?", (first, second)
            ).fetchone()["id"]
            db.execute(
                "UPDATE invites SET recipient = ?, connection_id = ? WHERE id = ?",
                (user, connection_id, str(token)),
            )

    @router.get("/state")
    def state(response: Response, locations: bool = False, user: str = require_user):
        response.headers["Cache-Control"] = "no-store"
        with transaction() as db:
            rows = db.execute("""
                SELECT c.id, CASE WHEN c.first = ? THEN c.second ELSE c.first END AS friend,
                       CASE WHEN p.paused_at > MAX(COALESCE(r.resumed_at, 0),
                           COALESCE(l.updated_at, 0)) THEN 1 ELSE 0 END AS paused,
                       l.latitude, l.longitude, l.accuracy, l.updated_at
                FROM connections c
                LEFT JOIN pauses p ON p.user_id = CASE WHEN c.first = ? THEN c.second ELSE c.first END
                LEFT JOIN resumes r ON r.user_id = p.user_id
                LEFT JOIN locations l
                       ON l.user_id = CASE WHEN c.first = ? THEN c.second ELSE c.first END
                WHERE c.first = ? OR c.second = ?
                ORDER BY friend
            """, (user, user, user, user, user)).fetchall()
            cutoff = time.time() - 120
            return {"friends": [{
                "id": row["id"],
                "userID": row["friend"],
                "locationPaused": bool(row["paused"]),
                "location": None if not locations or row["paused"] or (row["updated_at"] or 0) <= cutoff else {
                    "latitude": row["latitude"], "longitude": row["longitude"],
                    "accuracy": row["accuracy"], "updatedAt": row["updated_at"],
                },
            } for row in rows]}

    @router.delete("/connections/{connection_id}", status_code=204)
    def remove(connection_id: UUID, user: str = require_user):
        with transaction() as db:
            removed = db.execute(
                "DELETE FROM connections WHERE id = ? AND (first = ? OR second = ?) RETURNING first, second",
                (str(connection_id), user, user),
            ).fetchone()
            if removed:
                for participant in (removed["first"], removed["second"]):
                    db.execute("""
                        DELETE FROM locations WHERE user_id = ?
                            AND NOT EXISTS (SELECT 1 FROM connections WHERE first = ? OR second = ?)
                    """, (participant, participant, participant))

    @router.put("/location", status_code=204)
    def publish(location: Location, user: str = require_user):
        if abs(location.updatedAt - time.time()) >= 30:
            raise HTTPException(422, "Location must be recent")
        with transaction() as db:
            if not db.execute(
                "SELECT 1 FROM connections WHERE first = ? OR second = ?", (user, user)
            ).fetchone():
                return
            pause = db.execute("""
                SELECT p.paused_at, r.resumed_at FROM pauses p
                LEFT JOIN resumes r ON r.user_id = p.user_id WHERE p.user_id = ?
            """, (user,)).fetchone()
            if pause and location.updatedAt <= pause["paused_at"]:
                return
            if pause and (pause["resumed_at"] or 0) <= pause["paused_at"]:
                existing = db.execute("SELECT updated_at FROM locations WHERE user_id = ?", (user,)).fetchone()
                if not existing or existing["updated_at"] <= pause["paused_at"]:
                    return
            db.execute("""
                INSERT INTO locations VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(user_id) DO UPDATE SET latitude = excluded.latitude,
                    longitude = excluded.longitude, accuracy = excluded.accuracy,
                    updated_at = excluded.updated_at
                WHERE excluded.updated_at > locations.updated_at
            """, (user, location.latitude, location.longitude, location.accuracy, location.updatedAt))

    @router.delete("/location", status_code=204)
    def pause(user: str = require_user):
        with transaction() as db:
            db.execute("DELETE FROM locations WHERE user_id = ?", (user,))
            db.execute("""
                INSERT INTO pauses VALUES (?, ?) ON CONFLICT(user_id)
                DO UPDATE SET paused_at = excluded.paused_at
            """, (user, time.time()))

    @router.post("/location/resume", status_code=204)
    def resume(user: str = require_user):
        with transaction() as db:
            db.execute("""
                INSERT INTO resumes VALUES (?, ?) ON CONFLICT(user_id)
                DO UPDATE SET resumed_at = excluded.resumed_at
            """, (user, time.time()))

    return router
