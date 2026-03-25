import { getFirestore } from "firebase-admin/firestore";
import { defineSecret } from "firebase-functions/params";
import { logger } from "firebase-functions";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import crypto from "node:crypto";
import OpenAI from "openai";
import { HDBSCAN } from "hdbscan-ts";

const OPENAI_API_KEY = defineSecret("OPENAI_API_KEY");

const NOTES_COLLECTION = "yourCollection";
const USER_CLUSTERS_COLLECTION = "clusters";

const DEFAULT_LIMIT = 2000;
// Temporary early-stage setting: allow clusters of 2 so users see value quickly.
const MIN_CLUSTER_SIZE = 2;
const MIN_SAMPLES = 1;
const MAX_CLUSTERS_TO_LABEL = 30;
const MAX_NOTES_PER_CLUSTER_SAMPLE = 12;
const MAX_NOTE_CHARS = 500;
const LABEL_MODEL = "gpt-4o-mini";
const LABEL_PROMPT_VERSION = "2026-02-27_v3_short_label_short_summary";

type NoteDoc = {
  field1?: string;
  userId?: string;
  createdAt?: FirebaseFirestore.Timestamp;

  embeddingStatus?: "pending" | "ready" | "error";
  embedding?: number[];

  manuallyAssigned?: boolean;
  confirmedClusterId?: string | null;
};

function sha1Hex(s: string): string {
  return crypto.createHash("sha1").update(s, "utf8").digest("hex");
}

function clusterIdForNoteIds(noteIds: string[]): string {
  const sig = [...noteIds].sort().join("|");
  return `as_${sha1Hex(sig).slice(0, 12)}`;
}

function truncate(s: string, maxChars: number): string {
  const t = (s ?? "").trim();
  if (t.length <= maxChars) return t;
  return `${t.slice(0, maxChars - 1)}…`;
}

function l2Normalize(v: number[]): number[] {
  let sum = 0;
  for (const x of v) sum += x * x;
  if (sum === 0) return v;
  const denom = Math.sqrt(sum);
  return v.map((x) => x / denom);
}

function clampToMaxWords(input: string, maxWords: number): string {
  const cleaned = String(input ?? "")
    .trim()
    .replace(/\s+/g, " ")
    .replace(/[“”]/g, "\"")
    .replace(/[’]/g, "'");

  if (!cleaned) return cleaned;
  const words = cleaned.split(" ").filter(Boolean);
  if (words.length <= maxWords) return cleaned;
  return words.slice(0, maxWords).join(" ");
}

function normalizeLabel(input: string): string {
  let s = String(input ?? "")
    .trim()
    .replace(/\s+/g, " ")
    .replace(/^"+|"+$/g, "")
    .replace(/[“”]/g, "\"")
    .replace(/[’]/g, "'");

  // Remove our old "You've been thinking about ..." style if the model still uses it.
  s = s.replace(/^you['’]ve been thinking about\s+/i, "");
  s = s.replace(/^thinking about\s+/i, "");

  // Remove trailing punctuation/full stops.
  s = s.replace(/[.?!,:;]+$/g, "");

  // Clamp to 3 words max.
  s = clampToMaxWords(s, 3);

  // Capitalize first letter only.
  if (s.length > 0) {
    s = s[0].toUpperCase() + s.slice(1);
  }
  return s.trim();
}

function clampToMaxChars(input: string, maxChars: number): string {
  const s = String(input ?? "").trim().replace(/\s+/g, " ");
  if (!s) return s;
  if (s.length <= maxChars) return s;
  return `${s.slice(0, Math.max(0, maxChars - 1)).trimEnd()}…`;
}

function normalizeSummary(input: string): string {
  let s = String(input ?? "").trim().replace(/\s+/g, " ");
  s = clampToMaxChars(s, 420);
  if (s.length > 0) s = s[0].toUpperCase() + s.slice(1);
  return s.trim();
}

async function labelCluster(
  client: OpenAI,
  noteTexts: string[]
): Promise<{ label: string; summary: string }> {
  const sampled = noteTexts
    .filter((t) => t.trim().length > 0)
    .slice(0, MAX_NOTES_PER_CLUSTER_SAMPLE)
    .map((t) => truncate(t, MAX_NOTE_CHARS));

  const system =
    "You are Upto's background reflection layer. " +
    "Name clusters of personal notes in a way that feels observational and human, not clinical.";

  const user = {
    prompt_version: LABEL_PROMPT_VERSION,
    task: "Generate a short label and a helpful collection summary.",
    style: {
      label:
        "2–3 words maximum. No prefix. No punctuation at the end. Capitalize the first letter. Examples: 'Career direction', 'Cat rescue', 'Home renovation'.",
      summary:
        "2–4 sentences (short paragraph). Observational, human. No bullet points. No emojis. Keep under ~400 characters.",
    },
    notes: sampled,
    output_json_schema: { label: "string", summary: "string" },
  };

  const resp = await client.chat.completions.create({
    model: LABEL_MODEL,
    temperature: 0.4,
    messages: [
      { role: "system", content: system },
      { role: "user", content: JSON.stringify(user) },
    ],
    response_format: { type: "json_object" },
  });

  const content = resp.choices[0]?.message?.content ?? "{}";
  const data = JSON.parse(content) as any;
  const labelRaw = String(data.label ?? "").trim();
  const summaryRaw = String(data.summary ?? "").trim();

  const label = normalizeLabel(labelRaw);
  const summary = normalizeSummary(summaryRaw);
  if (!label || !summary) throw new Error("Missing label/summary");
  return { label, summary };
}

export const runClusteringNow = onCall(
  {
    region: "europe-west3",
    secrets: [OPENAI_API_KEY],
    timeoutSeconds: 540,
    memory: "1GiB",
  },
  async (req) => {
    const uid = req.auth?.uid;
    if (!uid) throw new HttpsError("unauthenticated", "Sign in required.");

    const limit = Number((req.data as any)?.limit ?? DEFAULT_LIMIT);
    const doLabel = Boolean((req.data as any)?.label ?? true);

    const db = getFirestore();

    const notesSnap = await db
      .collection(NOTES_COLLECTION)
      .where("userId", "==", uid)
      .where("embeddingStatus", "==", "ready")
      .orderBy("createdAt", "desc")
      .limit(limit)
      .get();

    const notes: Array<{
      id: string;
      createdAt?: FirebaseFirestore.Timestamp;
      text: string;
      embedding: number[];
      manuallyAssigned: boolean;
      confirmedClusterId?: string | null;
    }> = [];

    for (const doc of notesSnap.docs) {
      const data = doc.data() as NoteDoc;
      if (!Array.isArray(data.embedding) || data.embedding.length === 0) continue;
      notes.push({
        id: doc.id,
        createdAt: data.createdAt,
        text: String(data.field1 ?? "").trim(),
        embedding: l2Normalize(data.embedding),
        manuallyAssigned: Boolean(data.manuallyAssigned ?? false),
        confirmedClusterId: (data.confirmedClusterId ?? null) as string | null,
      });
    }

    const eligible = notes.filter((n) => !n.manuallyAssigned && !n.confirmedClusterId);
    if (eligible.length < MIN_CLUSTER_SIZE) {
      return { ok: true, message: "Not enough eligible notes to cluster.", eligible: eligible.length };
    }

    const points = eligible.map((n) => n.embedding);
    const model = new HDBSCAN({ minClusterSize: MIN_CLUSTER_SIZE, minSamples: MIN_SAMPLES });
    const labels = model.fit(points) as number[];

    // Build label -> noteIds
    const members = new Map<number, string[]>();
    labels.forEach((lab, idx) => {
      if (lab < 0) return;
      const arr = members.get(lab) ?? [];
      arr.push(eligible[idx].id);
      members.set(lab, arr);
    });

    // Bump semantic version (best-effort).
    const stateRef = db.collection("users").doc(uid).collection("clusteringState").doc("semantic");
    const semanticVersion = await db.runTransaction(async (tx) => {
      const snap = await tx.get(stateRef);
      const prev = (snap.exists ? Number((snap.data() as any)?.semanticVersion ?? 0) : 0) || 0;
      const next = prev + 1;
      tx.set(stateRef, { semanticVersion: next, lastRunAt: new Date() }, { merge: true });
      return next;
    });

    const clusterIdByLabel = new Map<number, string>();
    for (const [lab, noteIds] of members.entries()) {
      if (noteIds.length < MIN_CLUSTER_SIZE) continue;
      const clusterId = clusterIdForNoteIds(noteIds);
      clusterIdByLabel.set(lab, clusterId);

      // lastNoteAt best-effort
      let lastNoteAt: FirebaseFirestore.Timestamp | null = null;
      for (const n of eligible) {
        if (noteIds.includes(n.id) && n.createdAt) {
          if (!lastNoteAt || n.createdAt.toMillis() > lastNoteAt.toMillis()) lastNoteAt = n.createdAt;
        }
      }

      await db
        .collection("users")
        .doc(uid)
        .collection(USER_CLUSTERS_COLLECTION)
        .doc(clusterId)
        .set(
          {
            type: "auto_semantic",
            status: "active",
            noteCount: noteIds.length,
            noteOrder: noteIds,
            lastNoteAt,
            clusterVersion: semanticVersion,
            updatedAt: new Date(),
            createdAt: new Date(),
          },
          { merge: true }
        );
    }

    // Write note assignments
    const ops: Array<{ ref: FirebaseFirestore.DocumentReference; data: Record<string, any> }> = [];
    labels.forEach((lab, idx) => {
      const noteId = eligible[idx].id;
      const clusterId = clusterIdByLabel.get(lab) ?? null;
      ops.push({
        ref: db.collection(NOTES_COLLECTION).doc(noteId),
        data: {
          autoSemanticClusterId: clusterId,
          autoSemanticScore: clusterId ? 1.0 : null,
          clusterVersion: semanticVersion,
        },
      });
    });

    for (let i = 0; i < ops.length; i += 450) {
      const batch = db.batch();
      for (const op of ops.slice(i, i + 450)) batch.set(op.ref, op.data, { merge: true });
      await batch.commit();
    }

    // Label clusters (optional)
    if (doLabel) {
      const key = OPENAI_API_KEY.value();
      const client = new OpenAI({ apiKey: key });
      let labeled = 0;

      for (const [lab, clusterId] of clusterIdByLabel.entries()) {
        if (labeled >= MAX_CLUSTERS_TO_LABEL) break;
        const noteIds = members.get(lab) ?? [];
        const texts = noteIds
          .map((id) => eligible.find((n) => n.id === id)?.text ?? "")
          .filter(Boolean);
        if (texts.length === 0) continue;

        try {
          const { label, summary } = await labelCluster(client, texts);
          await db
            .collection("users")
            .doc(uid)
            .collection(USER_CLUSTERS_COLLECTION)
            .doc(clusterId)
            .set(
              {
                label,
                summary,
                labelModel: LABEL_MODEL,
                labelPromptVersion: LABEL_PROMPT_VERSION,
                labelUpdatedAt: new Date(),
                clusterVersion: semanticVersion,
                updatedAt: new Date(),
              },
              { merge: true }
            );
          labeled += 1;
        } catch (e) {
          logger.warn("Labeling failed", { uid, clusterId, error: String(e) });
        }
      }
    }

    logger.info("Local clustering run complete", { uid, eligible: eligible.length, clusters: clusterIdByLabel.size });
    return { ok: true, eligible: eligible.length, clusters: clusterIdByLabel.size, version: semanticVersion };
  }
);

