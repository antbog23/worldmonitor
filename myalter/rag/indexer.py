#!/usr/bin/env python3
"""PHASE 6 — Workspaces: local RAG over your files using sqlite-vec.

Everything stays on-disk in a single SQLite database. Embeddings come from the
LiteLLM router (router/) so they follow the same local-first fallback rules as
chat — point EMBED_MODEL at an Ollama embedding model for fully-offline use.

Usage:
    pip install sqlite-vec openai
    python indexer.py index ~/Documents/notes --workspace notes
    python indexer.py search "quarterly goals" --workspace notes
    python indexer.py workspaces
"""
from __future__ import annotations

import argparse
import hashlib
import os
import sqlite3
import struct
import sys
from pathlib import Path

DB_PATH = Path.home() / "Library/Application Support/MyAlter/workspaces.db"
ROUTER_URL = os.environ.get("MYALTER_ROUTER_URL_BASE", "http://localhost:4000/v1")
ROUTER_KEY = os.environ.get("MYALTER_ROUTER_KEY", "sk-myalter")
EMBED_MODEL = os.environ.get("MYALTER_EMBED_MODEL", "text-embedding-3-small")
EMBED_DIM = int(os.environ.get("MYALTER_EMBED_DIM", "1536"))

CHUNK_CHARS = 1600
CHUNK_OVERLAP = 200
TEXT_EXTENSIONS = {".md", ".txt", ".rst", ".org", ".csv", ".json", ".py", ".swift",
                   ".js", ".ts", ".html", ".yaml", ".yml", ".toml"}


def open_db() -> sqlite3.Connection:
    import sqlite_vec

    DB_PATH.parent.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(DB_PATH)
    db.enable_load_extension(True)
    sqlite_vec.load(db)
    db.enable_load_extension(False)
    db.executescript(
        f"""
        CREATE TABLE IF NOT EXISTS chunks (
            id INTEGER PRIMARY KEY,
            workspace TEXT NOT NULL,
            path TEXT NOT NULL,
            chunk_index INTEGER NOT NULL,
            content TEXT NOT NULL,
            content_hash TEXT NOT NULL,
            UNIQUE(workspace, path, chunk_index)
        );
        CREATE VIRTUAL TABLE IF NOT EXISTS chunk_vectors USING vec0(
            chunk_id INTEGER PRIMARY KEY,
            embedding FLOAT[{EMBED_DIM}]
        );
        """
    )
    return db


def embed(texts: list[str]) -> list[list[float]]:
    from openai import OpenAI

    client = OpenAI(base_url=ROUTER_URL, api_key=ROUTER_KEY)
    response = client.embeddings.create(model=EMBED_MODEL, input=texts)
    return [item.embedding for item in response.data]


def serialize_f32(vector: list[float]) -> bytes:
    return struct.pack(f"{len(vector)}f", *vector)


def chunk_text(text: str) -> list[str]:
    chunks = []
    start = 0
    while start < len(text):
        chunks.append(text[start : start + CHUNK_CHARS])
        start += CHUNK_CHARS - CHUNK_OVERLAP
    return [c for c in chunks if c.strip()]


def cmd_index(root: Path, workspace: str) -> None:
    db = open_db()
    files = [p for p in root.rglob("*")
             if p.is_file() and p.suffix.lower() in TEXT_EXTENSIONS]
    print(f"Indexing {len(files)} files from {root} into workspace '{workspace}'")

    for path in files:
        try:
            text = path.read_text(errors="ignore")
        except OSError:
            continue
        digest = hashlib.sha256(text.encode()).hexdigest()

        row = db.execute(
            "SELECT content_hash FROM chunks WHERE workspace=? AND path=? AND chunk_index=0",
            (workspace, str(path)),
        ).fetchone()
        if row and row[0] == digest:
            continue  # unchanged

        # Re-index: drop old chunks + vectors for this file.
        old_ids = [r[0] for r in db.execute(
            "SELECT id FROM chunks WHERE workspace=? AND path=?", (workspace, str(path)))]
        if old_ids:
            db.executemany("DELETE FROM chunk_vectors WHERE chunk_id=?",
                           [(i,) for i in old_ids])
            db.execute("DELETE FROM chunks WHERE workspace=? AND path=?",
                       (workspace, str(path)))

        pieces = chunk_text(text)
        if not pieces:
            continue
        vectors = embed(pieces)
        for i, (piece, vector) in enumerate(zip(pieces, vectors)):
            cursor = db.execute(
                "INSERT INTO chunks (workspace, path, chunk_index, content, content_hash)"
                " VALUES (?,?,?,?,?)",
                (workspace, str(path), i, piece, digest),
            )
            db.execute(
                "INSERT INTO chunk_vectors (chunk_id, embedding) VALUES (?,?)",
                (cursor.lastrowid, serialize_f32(vector)),
            )
        db.commit()
        print(f"  indexed {path} ({len(pieces)} chunks)")
    print("Done.")


def cmd_search(query: str, workspace: str | None, limit: int) -> None:
    db = open_db()
    query_vec = serialize_f32(embed([query])[0])
    sql = """
        SELECT c.path, c.content, v.distance
        FROM chunk_vectors v
        JOIN chunks c ON c.id = v.chunk_id
        WHERE v.embedding MATCH ? AND v.k = ?
    """
    params: list = [query_vec, limit * 4 if workspace else limit]
    rows = db.execute(sql, params).fetchall()
    if workspace:
        rows = [r for r in rows if db.execute(
            "SELECT 1 FROM chunks WHERE path=? AND workspace=?",
            (r[0], workspace)).fetchone()][:limit]

    for path, content, distance in rows:
        snippet = " ".join(content.split())[:220]
        print(f"[{distance:.3f}] {path}\n    {snippet}\n")


def cmd_workspaces() -> None:
    db = open_db()
    for name, files, chunks in db.execute(
        "SELECT workspace, COUNT(DISTINCT path), COUNT(*) FROM chunks GROUP BY workspace"
    ):
        print(f"{name}: {files} files, {chunks} chunks")


def main() -> None:
    parser = argparse.ArgumentParser(description="MyAlter local RAG (sqlite-vec)")
    sub = parser.add_subparsers(dest="command", required=True)

    p_index = sub.add_parser("index", help="index a directory into a workspace")
    p_index.add_argument("root", type=Path)
    p_index.add_argument("--workspace", default="default")

    p_search = sub.add_parser("search", help="semantic search")
    p_search.add_argument("query")
    p_search.add_argument("--workspace", default=None)
    p_search.add_argument("--limit", type=int, default=5)

    sub.add_parser("workspaces", help="list workspaces")

    args = parser.parse_args()
    if args.command == "index":
        cmd_index(args.root.expanduser().resolve(), args.workspace)
    elif args.command == "search":
        cmd_search(args.query, args.workspace, args.limit)
    else:
        cmd_workspaces()


if __name__ == "__main__":
    sys.exit(main())
