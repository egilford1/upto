import { getFirestore } from "firebase-admin/firestore";
import { defineSecret } from "firebase-functions/params";
import { logger } from "firebase-functions";
import { onDocumentCreated } from "firebase-functions/v2/firestore";
import OpenAI from "openai";
import crypto from "node:crypto";

const OPENAI_API_KEY = defineSecret("OPENAI_API_KEY");

const NOTES_COLLECTION = "yourCollection";
const EMBEDDING_MODEL = "text-embedding-3-small";
const EMBEDDING_VERSION = 1;

type NoteDoc = {
  field1?: string;
  userId?: string;

  embedding?: number[];
  embeddingModel?: string;
  embeddingVersion?: number;
  embeddingUpdatedAt?: FirebaseFirestore.Timestamp;
  embeddingStatus?: "pending" | "ready" | "error";
  embeddingTextHash?: string;
  embeddingRequestId?: string;
  embeddingError?: string | null;
};

function sha256Hex(input: string): string {
  return crypto.createHash("sha256").update(input, "utf8").digest("hex");
}

function buildEmbeddingText(note: NoteDoc): string {
  // Phase 1: only embed the note's main text field.
  // (Later: include a title field if/when the client introduces one.)
  return (note.field1 ?? "").trim();
}

function newRequestId(): string {
  // Short, unique-enough request ID for write coordination.
  return crypto.randomBytes(12).toString("hex");
}

export const noteEmbeddingOnWrite = onDocumentCreated(
  {
    document: `${NOTES_COLLECTION}/{noteId}`,
    secrets: [OPENAI_API_KEY],
    region: "europe-west3",
    maxInstances: 20
  },
  async (event) => {
    const snap = event.data;
    if (!snap?.exists) return;

    const afterSnap = snap;
    const after = afterSnap.data() as NoteDoc;

    const userId = after.userId;
    if (!userId) {
      logger.warn("Note missing userId; skipping embedding", { noteId: afterSnap.id });
      return;
    }

    const embeddingText = buildEmbeddingText(after);
    if (!embeddingText) {
      // If text is empty, we don't embed. Clear status so it can be revisited later.
      await afterSnap.ref.set(
        {
          embeddingStatus: "error",
          embeddingError: "empty_embedding_text",
          embeddingModel: EMBEDDING_MODEL,
          embeddingVersion: EMBEDDING_VERSION,
          embeddingUpdatedAt: null
        },
        { merge: true }
      );
      return;
    }

    const embeddingTextHash = sha256Hex(embeddingText);

    // Fast exit: already embedded for this exact text.
    if (
      after.embeddingStatus === "ready" &&
      after.embeddingTextHash === embeddingTextHash &&
      after.embeddingModel === EMBEDDING_MODEL &&
      after.embeddingVersion === EMBEDDING_VERSION &&
      Array.isArray(after.embedding) &&
      after.embedding.length > 0
    ) {
      return;
    }

    // Avoid thrashing if we're seeing our own writes.
    if (after.embeddingStatus === "pending" && after.embeddingTextHash === embeddingTextHash) {
      return;
    }

    const db = getFirestore();
    const requestId = newRequestId();

    // Set pending in a transaction so we don't race other updates.
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(afterSnap.ref);
      if (!snap.exists) return;
      const current = snap.data() as NoteDoc;

      const currentText = buildEmbeddingText(current);
      const currentHash = sha256Hex(currentText);

      if (
        current.embeddingStatus === "ready" &&
        current.embeddingTextHash === currentHash &&
        current.embeddingModel === EMBEDDING_MODEL &&
        current.embeddingVersion === EMBEDDING_VERSION &&
        Array.isArray(current.embedding) &&
        current.embedding.length > 0
      ) {
        return;
      }

      tx.set(
        afterSnap.ref,
        {
          embeddingStatus: "pending",
          embeddingError: null,
          embeddingModel: EMBEDDING_MODEL,
          embeddingVersion: EMBEDDING_VERSION,
          embeddingTextHash: currentHash,
          embeddingRequestId: requestId
        },
        { merge: true }
      );
    });

    const key = OPENAI_API_KEY.value();
    const client = new OpenAI({ apiKey: key });

    try {
      const response = await client.embeddings.create({
        model: EMBEDDING_MODEL,
        input: embeddingText
      });

      const vector = response.data[0]?.embedding;
      if (!Array.isArray(vector) || vector.length === 0) {
        throw new Error("OpenAI returned empty embedding");
      }

      // Only write the result if our requestId is still current.
      const fresh = await afterSnap.ref.get();
      if (!fresh.exists) return;
      const freshData = fresh.data() as NoteDoc;
      if (freshData.embeddingRequestId !== requestId) {
        logger.info("Embedding request superseded; dropping result", {
          noteId: afterSnap.id,
          requestId
        });
        return;
      }

      await afterSnap.ref.set(
        {
          embedding: vector,
          embeddingUpdatedAt: new Date(),
          embeddingStatus: "ready",
          embeddingError: null
        },
        { merge: true }
      );
    } catch (err: unknown) {
      const message = err instanceof Error ? err.message : String(err);
      logger.error("Embedding failed", { noteId: afterSnap.id, message });

      // Record error (but keep hash/model/version so we can retry deterministically later).
      await afterSnap.ref.set(
        {
          embeddingStatus: "error",
          embeddingError: message,
          embeddingUpdatedAt: new Date()
        },
        { merge: true }
      );
    }
  }
);

