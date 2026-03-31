import { initializeApp } from "firebase-admin/app";
import { logger } from "firebase-functions";
import { onRequest } from "firebase-functions/v2/https";

import { shareNotePage } from "./shareNotePage";
import { noteEmbeddingOnWrite } from "./embeddings/noteEmbeddings";
import { awarenessNudgeOnEmbeddingReady } from "./nudges/awarenessNudge";
import { runClusteringNow } from "./dev/runClusteringLocal";

initializeApp();

// Temporary healthcheck while we bring up the full pipeline.
export const healthcheck = onRequest({ region: "europe-west3" }, (_req, res) => {
  logger.info("healthcheck ok");
  res.status(200).json({ ok: true });
});

export { shareNotePage };

// Firestore triggers
export { noteEmbeddingOnWrite, awarenessNudgeOnEmbeddingReady };

// Dev utilities
export { runClusteringNow };

