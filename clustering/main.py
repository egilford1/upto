import argparse
import hashlib
import os
from dataclasses import dataclass
from typing import Any, Dict, List, Optional, Tuple

import json
from collections import Counter

import numpy as np
from google.cloud import firestore
from sklearn.preprocessing import normalize

import hdbscan
from openai import OpenAI


NOTES_COLLECTION = "yourCollection"
CLUSTERS_COLLECTION = "clusters"

MIN_CLUSTER_SIZE_DEFAULT = 3
MIN_SAMPLES_DEFAULT = 2

LABEL_MODEL_DEFAULT = "gpt-4o-mini"
LABEL_PROMPT_VERSION = "2026-02-27_v1"
MAX_NOTES_PER_CLUSTER_SAMPLE = 12
MAX_NOTE_CHARS = 500
MAX_CLUSTERS_TO_LABEL_PER_RUN = 30

LABEL_EMBEDDING_MODEL = "text-embedding-3-small"
DEDUP_SIMILARITY_THRESHOLD = 0.93

LOCATION_HOME_MIN_NOTES = 10
LOCATION_TRIP_MIN_NOTES = 10
LOCATION_CELL_DECIMALS = 1

TRAVEL_KEYWORDS = [
    "flight",
    "hotel",
    "airbnb",
    "booking",
    "reservation",
    "restaurant",
    "cafe",
    "bar",
    "beach",
    "ski",
    "hike",
    "museum",
    "itinerary",
    "rent",
    "car",
    "train",
    "ferry",
    "passport",
    "packing",
    "maps",
    "walk",
    "tour",
]


@dataclass(frozen=True)
class NoteRow:
    note_id: str
    created_at: Any
    text: str
    embedding: np.ndarray
    manually_assigned: bool
    confirmed_cluster_id: Optional[str]
    location_cell: Optional[str]


def _sha1_hex(s: str) -> str:
    return hashlib.sha1(s.encode("utf-8")).hexdigest()


def _chunked(xs: List[Any], size: int) -> List[List[Any]]:
    return [xs[i : i + size] for i in range(0, len(xs), size)]


def _get_firestore(project_id: Optional[str]) -> firestore.Client:
    # Uses ADC for prod; uses FIRESTORE_EMULATOR_HOST automatically if set.
    if project_id:
        return firestore.Client(project=project_id)
    return firestore.Client()


def _bump_semantic_version(db: firestore.Client, user_id: str) -> int:
    state_ref = (
        db.collection("users")
        .document(user_id)
        .collection("clusteringState")
        .document("semantic")
    )
    tx = db.transaction()

    @firestore.transactional
    def _bump(transaction: firestore.Transaction) -> int:
        snap = state_ref.get(transaction=transaction)
        prev = int(snap.get("semanticVersion")) if snap.exists and snap.get("semanticVersion") else 0
        new_version = prev + 1
        transaction.set(
            state_ref,
            {
                "semanticVersion": new_version,
                "lastRunAt": firestore.SERVER_TIMESTAMP,
            },
            merge=True,
        )
        return new_version

    return _bump(tx)


def _load_notes_for_user(db: firestore.Client, user_id: str, limit: int) -> List[NoteRow]:
    query = (
        db.collection(NOTES_COLLECTION)
        .where("userId", "==", user_id)
        .where("embeddingStatus", "==", "ready")
        .order_by("createdAt", direction=firestore.Query.DESCENDING)
        .limit(limit)
    )

    rows: List[NoteRow] = []
    for doc in query.stream():
        data = doc.to_dict() or {}
        emb = data.get("embedding")
        if not isinstance(emb, list) or len(emb) == 0:
            continue
        try:
            vec = np.asarray(emb, dtype=np.float32)
        except Exception:
            continue

        location_cell = None
        loc = data.get("location")
        try:
            if loc is not None and hasattr(loc, "latitude") and hasattr(loc, "longitude"):
                lat = round(float(loc.latitude), LOCATION_CELL_DECIMALS)
                lon = round(float(loc.longitude), LOCATION_CELL_DECIMALS)
                location_cell = f"{lat}:{lon}"
        except Exception:
            location_cell = None

        rows.append(
            NoteRow(
                note_id=doc.id,
                created_at=data.get("createdAt"),
                text=str(data.get("field1") or "").strip(),
                embedding=vec,
                manually_assigned=bool(data.get("manuallyAssigned", False)),
                confirmed_cluster_id=(str(data.get("confirmedClusterId")) if data.get("confirmedClusterId") else None),
                location_cell=location_cell,
            )
        )
    return rows


def _cluster(rows: List[NoteRow], min_cluster_size: int, min_samples: int) -> Tuple[np.ndarray, np.ndarray]:
    X = np.stack([r.embedding for r in rows], axis=0)
    X = normalize(X, norm="l2")

    clusterer = hdbscan.HDBSCAN(
        min_cluster_size=min_cluster_size,
        min_samples=min_samples,
        metric="euclidean",
        cluster_selection_method="eom",
    )
    labels = clusterer.fit_predict(X)
    probs = getattr(clusterer, "probabilities_", None)
    if probs is None:
        probs = np.ones(len(rows), dtype=np.float32)
    return labels.astype(int), probs.astype(np.float32)


def _cluster_id_for_note_ids(note_ids: List[str]) -> str:
    # Stable ID as long as membership stays the same.
    sig = "|".join(sorted(note_ids))
    return f"as_{_sha1_hex(sig)[:12]}"


def _truncate(s: str, max_chars: int) -> str:
    s2 = (s or "").strip()
    if len(s2) <= max_chars:
        return s2
    return s2[: max_chars - 1] + "…"


def _label_and_summarize_cluster(
    client: OpenAI,
    *,
    model: str,
    note_texts: List[str],
) -> Tuple[str, str]:
    sampled = [_truncate(t, MAX_NOTE_CHARS) for t in note_texts if t.strip()]
    sampled = sampled[:MAX_NOTES_PER_CLUSTER_SAMPLE]

    system = (
        "You are Upto's background reflection layer. "
        "Your job is to name a cluster of personal notes in a way that feels observational and human, not clinical."
    )
    user = {
        "prompt_version": LABEL_PROMPT_VERSION,
        "task": "Generate a short observational label and a 1–2 sentence summary for the cluster.",
        "style": {
            "label": "Concise, natural language. Avoid 'Cluster:' or taxonomy words. Prefer 'You've been thinking about …'.",
            "summary": "One or two sentences that orient the user. No bullet points."
        },
        "notes": sampled,
        "output_json_schema": {
            "label": "string",
            "summary": "string"
        }
    }

    resp = client.chat.completions.create(
        model=model,
        temperature=0.4,
        messages=[
            {"role": "system", "content": system},
            {"role": "user", "content": json.dumps(user, ensure_ascii=False)},
        ],
        response_format={"type": "json_object"},
    )

    content = resp.choices[0].message.content or "{}"
    data = json.loads(content)
    label = str(data.get("label") or "").strip()
    summary = str(data.get("summary") or "").strip()
    if not label or not summary:
        raise ValueError("Labeling response missing label/summary")
    return label, summary


def _maybe_label_clusters(
    db: firestore.Client,
    *,
    user_id: str,
    semantic_version: int,
    rows: List[NoteRow],
    cluster_members: Dict[int, List[str]],
    cluster_id_by_label: Dict[int, str],
    label_model: str,
    dry_run: bool,
) -> None:
    api_key = os.getenv("OPENAI_API_KEY", "").strip()
    if not api_key:
        print("[label] OPENAI_API_KEY not set; skipping labeling")
        return

    client = OpenAI(api_key=api_key)

    # Build note_id -> text lookup.
    text_by_id: Dict[str, str] = {r.note_id: r.text for r in rows}

    labeled = 0
    for label, note_ids in cluster_members.items():
        if labeled >= MAX_CLUSTERS_TO_LABEL_PER_RUN:
            break
        if label not in cluster_id_by_label:
            continue

        cluster_id = cluster_id_by_label[label]
        cluster_ref = db.collection("users").document(user_id).collection(CLUSTERS_COLLECTION).document(cluster_id)

        # Skip if already labeled for this version/prompt.
        snap = cluster_ref.get()
        if snap.exists:
            existing = snap.to_dict() or {}
            if (
                existing.get("clusterVersion") == semantic_version
                and existing.get("labelPromptVersion") == LABEL_PROMPT_VERSION
                and existing.get("labelModel") == label_model
                and existing.get("label")
                and existing.get("summary")
            ):
                continue

        note_texts = [text_by_id.get(nid, "") for nid in note_ids]
        try:
            label_text, summary = _label_and_summarize_cluster(client, model=label_model, note_texts=note_texts)
        except Exception as e:
            print(f"[label] failed cluster={cluster_id}: {e}")
            continue

        labeled += 1
        print(f"[label] cluster={cluster_id} label={label_text!r}")

        if dry_run:
            continue

        cluster_ref.set(
            {
                "label": label_text,
                "summary": summary,
                "labelModel": label_model,
                "labelPromptVersion": LABEL_PROMPT_VERSION,
                "labelUpdatedAt": firestore.SERVER_TIMESTAMP,
                "clusterVersion": semantic_version,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            },
            merge=True,
        )


def _write_clusters_and_assignments(
    db: firestore.Client,
    user_id: str,
    semantic_version: int,
    rows: List[NoteRow],
    labels: np.ndarray,
    probs: np.ndarray,
    label_model: Optional[str],
    dry_run: bool,
) -> None:
    # Build cluster -> member note IDs (excluding manually assigned notes for assignment writes).
    cluster_members: Dict[int, List[str]] = {}
    for idx, label in enumerate(labels.tolist()):
        if label < 0:
            continue
        cluster_members.setdefault(label, []).append(rows[idx].note_id)

    # Upsert cluster docs.
    cluster_id_by_label: Dict[int, str] = {}
    for label, note_ids in cluster_members.items():
        if len(note_ids) < MIN_CLUSTER_SIZE_DEFAULT:
            continue
        cluster_id = _cluster_id_for_note_ids(note_ids)
        cluster_id_by_label[label] = cluster_id

        if dry_run:
            continue

        cluster_ref = (
            db.collection("users").document(user_id).collection(CLUSTERS_COLLECTION).document(cluster_id)
        )

        # lastNoteAt: best-effort max from loaded docs
        last_note_at = None
        for r in rows:
            if r.note_id in set(note_ids) and r.created_at is not None:
                if last_note_at is None or r.created_at > last_note_at:
                    last_note_at = r.created_at

        cluster_ref.set(
            {
                "type": "auto_semantic",
                "status": "active",
                "noteCount": len(note_ids),
                "lastNoteAt": last_note_at,
                "clusterVersion": semantic_version,
                "updatedAt": firestore.SERVER_TIMESTAMP,
                "createdAt": firestore.SERVER_TIMESTAMP,
            },
            merge=True,
        )

    if label_model:
        _maybe_label_clusters(
            db,
            user_id=user_id,
            semantic_version=semantic_version,
            rows=rows,
            cluster_members=cluster_members,
            cluster_id_by_label=cluster_id_by_label,
            label_model=label_model,
            dry_run=dry_run,
        )

    # Write note assignments in batches (<= 500 writes).
    ops: List[Tuple[firestore.DocumentReference, Dict[str, Any]]] = []

    for idx, r in enumerate(rows):
        if r.manually_assigned or r.confirmed_cluster_id:
            continue

        label = int(labels[idx])
        prob = float(probs[idx])

        if label < 0 or label not in cluster_id_by_label:
            update = {
                "autoSemanticClusterId": None,
                "autoSemanticScore": None,
                "clusterVersion": semantic_version,
            }
        else:
            update = {
                "autoSemanticClusterId": cluster_id_by_label[label],
                "autoSemanticScore": prob,
                "clusterVersion": semantic_version,
            }

        ops.append((db.collection(NOTES_COLLECTION).document(r.note_id), update))

    if dry_run:
        return

    for chunk in _chunked(ops, 450):
        batch = db.batch()
        for ref, update in chunk:
            batch.set(ref, update, merge=True)
        batch.commit()


def run_for_user(
    *,
    project_id: Optional[str],
    user_id: str,
    limit: int,
    min_cluster_size: int,
    min_samples: int,
    label_model: Optional[str],
    run_location: bool,
    run_dedup: bool,
    dry_run: bool,
) -> None:
    db = _get_firestore(project_id)

    rows = _load_notes_for_user(db, user_id, limit=limit)
    eligible = [r for r in rows if (not r.manually_assigned and not r.confirmed_cluster_id)]
    if len(eligible) < min_cluster_size:
        print(f"[{user_id}] not enough eligible embedded notes to cluster: {len(eligible)}")
        return

    semantic_version = _bump_semantic_version(db, user_id) if not dry_run else 0

    labels, probs = _cluster(eligible, min_cluster_size=min_cluster_size, min_samples=min_samples)
    n_clusters = len(set(labels.tolist())) - (1 if -1 in labels else 0)
    n_noise = int(np.sum(labels == -1))

    print(
        f"[{user_id}] eligible_notes={len(eligible)} clusters={n_clusters} noise={n_noise} version={semantic_version} dry_run={dry_run}"
    )

    _write_clusters_and_assignments(
        db=db,
        user_id=user_id,
        semantic_version=semantic_version,
        rows=eligible,
        labels=labels,
        probs=probs,
        label_model=label_model,
        dry_run=dry_run,
    )

    if run_location:
        _run_location_clustering(db=db, user_id=user_id, rows=rows, dry_run=dry_run)
    if run_dedup:
        _run_cluster_dedup(db=db, user_id=user_id, dry_run=dry_run)


def _is_travelish(text: str) -> bool:
    t = (text or "").lower()
    return any(k in t for k in TRAVEL_KEYWORDS)


def _bump_location_version(db: firestore.Client, user_id: str) -> int:
    state_ref = (
        db.collection("users")
        .document(user_id)
        .collection("clusteringState")
        .document("location")
    )
    tx = db.transaction()

    @firestore.transactional
    def _bump(transaction: firestore.Transaction) -> int:
        snap = state_ref.get(transaction=transaction)
        prev = int(snap.get("locationVersion")) if snap.exists and snap.get("locationVersion") else 0
        new_version = prev + 1
        transaction.set(
            state_ref,
            {
                "locationVersion": new_version,
                "lastRunAt": firestore.SERVER_TIMESTAMP,
            },
            merge=True,
        )
        return new_version

    return _bump(tx)


def _run_location_clustering(db: firestore.Client, user_id: str, rows: List[NoteRow], dry_run: bool) -> None:
    eligible = [
        r
        for r in rows
        if (r.location_cell is not None and not r.manually_assigned and not r.confirmed_cluster_id)
    ]
    if not eligible:
        print(f"[{user_id}] location: no eligible notes with location")
        return

    counts = Counter(r.location_cell for r in eligible if r.location_cell is not None)
    total = sum(counts.values())
    top = counts.most_common()
    if not top:
        return

    (k1, c1) = top[0]
    if c1 < LOCATION_HOME_MIN_NOTES:
        print(f"[{user_id}] location: no home baseline yet (top={c1})")
        return

    home_cell: Optional[str] = None
    major_cells: List[str] = []
    trip_cells: List[str] = []

    if c1 > total / 2:
        home_cell = k1
        major_cells = [k1]
        trip_cells = [k for (k, c) in top[1:] if c >= LOCATION_TRIP_MIN_NOTES]
    else:
        if len(top) >= 2:
            (k2, c2) = top[1]
            if c2 >= LOCATION_HOME_MIN_NOTES and abs(c1 - c2) / max(c1, c2) <= 0.2:
                major_cells = [k1, k2]
                trip_cells = [k for (k, c) in top[2:] if c >= LOCATION_TRIP_MIN_NOTES]
            else:
                major_cells = [k1] + ([k2] if c2 >= LOCATION_HOME_MIN_NOTES else [])
                trip_cells = [k for (k, c) in top[2:] if c >= LOCATION_TRIP_MIN_NOTES]
        else:
            major_cells = [k1]

    if not trip_cells:
        print(f"[{user_id}] location: no trip candidates")
        return

    location_version = _bump_location_version(db, user_id) if not dry_run else 0
    print(f"[{user_id}] location: home={home_cell} majors={major_cells} trips={trip_cells} version={location_version}")

    # Create/Update auto_location clusters for each trip cell.
    for cell in trip_cells:
        cluster_id = f"al_{_sha1_hex(cell)[:12]}"
        cell_notes = [r for r in eligible if r.location_cell == cell]
        last_note_at = None
        for r in cell_notes:
            if r.created_at is not None and (last_note_at is None or r.created_at > last_note_at):
                last_note_at = r.created_at

        if not dry_run:
            cluster_ref = (
                db.collection("users").document(user_id).collection(CLUSTERS_COLLECTION).document(cluster_id)
            )
            cluster_ref.set(
                {
                    "type": "auto_location",
                    "status": "active",
                    "label": f"Trip ({cell})",
                    "summary": None,
                    "noteCount": len(cell_notes),
                    "lastNoteAt": last_note_at,
                    "locationCell": cell,
                    "locationKind": "trip",
                    "homeCell": home_cell,
                    "locationVersion": location_version,
                    "updatedAt": firestore.SERVER_TIMESTAMP,
                    "createdAt": firestore.SERVER_TIMESTAMP,
                },
                merge=True,
            )

        # Assign membership with a simple semantic-ish heuristic (travel keywords).
        ops: List[Tuple[firestore.DocumentReference, Dict[str, Any]]] = []
        for r in cell_notes:
            assign = _is_travelish(r.text)
            update: Dict[str, Any]
            if assign:
                update = {
                    "autoLocationClusterId": cluster_id,
                    "autoLocationScore": 1.0,
                    "locationClusterVersion": location_version,
                }
            else:
                update = {
                    "autoLocationClusterId": None,
                    "autoLocationScore": None,
                    "locationClusterVersion": location_version,
                }
            ops.append((db.collection(NOTES_COLLECTION).document(r.note_id), update))

        if dry_run:
            continue

        for chunk in _chunked(ops, 450):
            batch = db.batch()
            for ref, update in chunk:
                batch.set(ref, update, merge=True)
            batch.commit()


def _cosine(a: np.ndarray, b: np.ndarray) -> float:
    denom = (np.linalg.norm(a) * np.linalg.norm(b))
    if denom == 0:
        return 0.0
    return float(np.dot(a, b) / denom)


def _run_cluster_dedup(db: firestore.Client, user_id: str, dry_run: bool) -> None:
    api_key = os.getenv("OPENAI_API_KEY", "").strip()
    if not api_key:
        print("[dedup] OPENAI_API_KEY not set; skipping dedup")
        return

    client = OpenAI(api_key=api_key)

    # Only dedup confirmed clusters.
    clusters_q = (
        db.collection("users")
        .document(user_id)
        .collection(CLUSTERS_COLLECTION)
        .where("type", "==", "confirmed")
        .where("status", "==", "active")
    )

    clusters: List[Dict[str, Any]] = []
    for doc in clusters_q.stream():
        data = doc.to_dict() or {}
        label = str(data.get("label") or "").strip()
        if not label:
            continue
        clusters.append(
            {
                "id": doc.id,
                "label": label,
                "labelEmbedding": data.get("labelEmbedding"),
                "labelEmbeddingModel": data.get("labelEmbeddingModel"),
            }
        )

    if len(clusters) < 2:
        return

    # Ensure embeddings exist.
    for c in clusters:
        emb = c.get("labelEmbedding")
        if (
            isinstance(emb, list)
            and len(emb) > 0
            and c.get("labelEmbeddingModel") == LABEL_EMBEDDING_MODEL
        ):
            continue

        resp = client.embeddings.create(model=LABEL_EMBEDDING_MODEL, input=c["label"])
        vec = resp.data[0].embedding
        c["labelEmbedding"] = vec
        c["labelEmbeddingModel"] = LABEL_EMBEDDING_MODEL

        if dry_run:
            continue

        db.collection("users").document(user_id).collection(CLUSTERS_COLLECTION).document(c["id"]).set(
            {
                "labelEmbedding": vec,
                "labelEmbeddingModel": LABEL_EMBEDDING_MODEL,
                "labelEmbeddingUpdatedAt": firestore.SERVER_TIMESTAMP,
            },
            merge=True,
        )

    # Pairwise similarity.
    ids = [c["id"] for c in clusters]
    labels = {c["id"]: c["label"] for c in clusters}
    vecs = {c["id"]: np.asarray(c["labelEmbedding"], dtype=np.float32) for c in clusters}

    best: Dict[str, Tuple[str, float]] = {}
    for i in range(len(ids)):
        for j in range(i + 1, len(ids)):
            a = ids[i]
            b = ids[j]
            sim = _cosine(vecs[a], vecs[b])
            if sim < DEDUP_SIMILARITY_THRESHOLD:
                continue
            if a not in best or sim > best[a][1]:
                best[a] = (b, sim)
            if b not in best or sim > best[b][1]:
                best[b] = (a, sim)

    if not best:
        return

    print(f"[{user_id}] dedup: suggestions={len(best)}")

    if dry_run:
        return

    for cluster_id, (other_id, sim) in best.items():
        db.collection("users").document(user_id).collection(CLUSTERS_COLLECTION).document(cluster_id).set(
            {
                "dedupSuggestion": {
                    "otherClusterId": other_id,
                    "otherLabel": labels.get(other_id),
                    "similarity": sim,
                    "createdAt": firestore.SERVER_TIMESTAMP,
                },
                "dedupSuggestionUpdatedAt": firestore.SERVER_TIMESTAMP,
            },
            merge=True,
        )


def main() -> None:
    parser = argparse.ArgumentParser(description="Upto semantic clustering job (HDBSCAN).")
    parser.add_argument("--project-id", default=os.getenv("GOOGLE_CLOUD_PROJECT"))
    parser.add_argument("--user-id", required=True)
    parser.add_argument("--limit", type=int, default=2000)
    parser.add_argument("--min-cluster-size", type=int, default=MIN_CLUSTER_SIZE_DEFAULT)
    parser.add_argument("--min-samples", type=int, default=MIN_SAMPLES_DEFAULT)
    parser.add_argument("--label", action="store_true", help="Generate label + summary via gpt-4o-mini.")
    parser.add_argument("--label-model", default=LABEL_MODEL_DEFAULT)
    parser.add_argument("--location", action="store_true", help="Run location clustering pass (requires note location metadata).")
    parser.add_argument("--dedup", action="store_true", help="Compute near-duplicate confirmed clusters and write merge suggestions.")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    run_for_user(
        project_id=args.project_id,
        user_id=args.user_id,
        limit=args.limit,
        min_cluster_size=args.min_cluster_size,
        min_samples=args.min_samples,
        label_model=(args.label_model if args.label else None),
        run_location=bool(args.location),
        run_dedup=bool(args.dedup),
        dry_run=args.dry_run,
    )


if __name__ == "__main__":
    main()

