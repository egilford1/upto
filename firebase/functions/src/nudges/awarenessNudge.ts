import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { logger } from "firebase-functions";
import { onDocumentWritten } from "firebase-functions/v2/firestore";

const NOTES_COLLECTION = "yourCollection";

const SIMILARITY_THRESHOLD = 0.82;
const MIN_SIMILAR_NOTES = 5;
const MAX_CANDIDATES = 300;
const MIN_DISTINCT_DAYS = 2;

const NUDGE_TTL_DAYS = 14;
const NUDGE_DEDUPE_DAYS = 7;

type NoteDoc = {
  userId?: string;
  field1?: string;
  createdAt?: FirebaseFirestore.Timestamp;

  embeddingStatus?: "pending" | "ready" | "error";
  embedding?: number[];

  autoSemanticClusterId?: string | null;
};

function cosineSimilarity(a: number[], b: number[]): number {
  let dot = 0;
  let normA = 0;
  let normB = 0;
  const n = Math.min(a.length, b.length);
  for (let i = 0; i < n; i++) {
    const av = a[i] ?? 0;
    const bv = b[i] ?? 0;
    dot += av * bv;
    normA += av * av;
    normB += bv * bv;
  }
  if (normA === 0 || normB === 0) return 0;
  return dot / (Math.sqrt(normA) * Math.sqrt(normB));
}

function dayKey(ts: FirebaseFirestore.Timestamp): string {
  const d = ts.toDate();
  const yyyy = d.getUTCFullYear();
  const mm = String(d.getUTCMonth() + 1).padStart(2, "0");
  const dd = String(d.getUTCDate()).padStart(2, "0");
  return `${yyyy}-${mm}-${dd}`;
}

export const awarenessNudgeOnEmbeddingReady = onDocumentWritten(
  {
    document: `${NOTES_COLLECTION}/{noteId}`,
    region: "europe-west3",
    maxInstances: 20,
  },
  async (event) => {
    const beforeSnap = event.data?.before;
    const afterSnap = event.data?.after;
    if (!afterSnap?.exists) return;

    const before = (beforeSnap?.exists ? (beforeSnap.data() as NoteDoc) : undefined) ?? {};
    const after = (afterSnap.data() as NoteDoc) ?? {};

    // Only run when embedding becomes ready.
    if (after.embeddingStatus !== "ready" || before.embeddingStatus === "ready") return;
    if (!Array.isArray(after.embedding) || after.embedding.length === 0) return;
    if (!after.userId) return;

    const userId = after.userId;
    const noteId = afterSnap.id;

    const db = getFirestore();

    // Candidate pool: last N embedded notes for this user.
    const candidatesSnap = await db
      .collection(NOTES_COLLECTION)
      .where("userId", "==", userId)
      .where("embeddingStatus", "==", "ready")
      .orderBy("createdAt", "desc")
      .limit(MAX_CANDIDATES)
      .get();

    const baseEmbedding = after.embedding;
    const similar: Array<{ id: string; createdAt: FirebaseFirestore.Timestamp; sim: number; clusterId?: string | null }> =
      [];

    for (const doc of candidatesSnap.docs) {
      if (doc.id === noteId) continue;
      const data = doc.data() as NoteDoc;
      if (!Array.isArray(data.embedding) || data.embedding.length === 0) continue;
      if (!data.createdAt) continue;

      const sim = cosineSimilarity(baseEmbedding, data.embedding);
      if (sim >= SIMILARITY_THRESHOLD) {
        similar.push({ id: doc.id, createdAt: data.createdAt, sim, clusterId: data.autoSemanticClusterId });
      }
    }

    if (similar.length < MIN_SIMILAR_NOTES) return;

    // Multiple-sessions heuristic: require at least 2 distinct UTC dates.
    const days = new Set(similar.map((s) => dayKey(s.createdAt)));
    if (days.size < MIN_DISTINCT_DAYS) return;

    const clusterId = after.autoSemanticClusterId ?? similar[0]?.clusterId ?? null;

    // Dedupe: don't create the same awareness nudge too frequently.
    const dedupeSince = Timestamp.fromDate(new Date(Date.now() - NUDGE_DEDUPE_DAYS * 24 * 60 * 60 * 1000));
    let existingQuery = db
      .collection("users")
      .doc(userId)
      .collection("nudges")
      .where("type", "==", "awareness")
      .where("createdAt", ">=", dedupeSince);
    if (clusterId) {
      existingQuery = existingQuery.where("clusterId", "==", clusterId);
    }
    const existing = await existingQuery.limit(1).get();
    if (!existing.empty) return;

    let message = `You've saved ${similar.length + 1} related notes lately.`;
    if (clusterId) {
      const clusterSnap = await db
        .collection("users")
        .doc(userId)
        .collection("clusters")
        .doc(clusterId)
        .get();
      const label = (clusterSnap.exists ? (clusterSnap.data() as any)?.label : null) as string | null;
      if (label) {
        const cleaned = label.replace(/^You've been thinking about\s+/i, "").trim();
        if (cleaned.length > 0) {
          message = `You've saved ${similar.length + 1} things about ${cleaned} lately.`;
        }
      }
    }

    const now = Timestamp.now();
    const expiresAt = Timestamp.fromDate(new Date(Date.now() + NUDGE_TTL_DAYS * 24 * 60 * 60 * 1000));

    const nudgeRef = db.collection("users").doc(userId).collection("nudges").doc();
    await nudgeRef.set({
      type: "awareness",
      message,
      createdAt: now,
      expiresAt,
      dismissedAt: null,
      sourceNoteId: noteId,
      clusterId,
      similarNoteIds: similar
        .sort((a, b) => b.sim - a.sim)
        .slice(0, 10)
        .map((s) => s.id),
    });

    logger.info("Awareness nudge created", { userId, noteId, clusterId, count: similar.length + 1 });
  }
);

