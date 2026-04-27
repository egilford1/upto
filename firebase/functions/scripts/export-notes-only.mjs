/**
 * Export all documents from Firestore `yourCollection` (note bodies) to JSON.
 *
 * Skips `photoURL` by default so you do not persist image links unless you want them.
 *
 * Setup:
 *   - Install deps: cd firebase/functions && npm ci
 *   - Auth: gcloud auth application-default login
 *     (or set GOOGLE_APPLICATION_CREDENTIALS to a service-account JSON with datastore access)
 *   - Project id: read from firebase/.firebaserc by default, or GOOGLE_CLOUD_PROJECT / --project
 *
 * Run:
 *   npm run export-notes
 *   npm run export-notes -- --out ~/Desktop/notes.json
 *   npm run export-notes -- --keep-photo-url
 */

import { writeFileSync, readFileSync, existsSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import admin from "firebase-admin";

const COLLECTION = "yourCollection";
const PAGE_SIZE = 500;

function defaultProjectFromFirebaserc() {
  try {
    const here = dirname(fileURLToPath(import.meta.url));
    const firebaserc = join(here, "..", "..", ".firebaserc");
    if (!existsSync(firebaserc)) {
      return undefined;
    }
    const j = JSON.parse(readFileSync(firebaserc, "utf8"));
    return j?.projects?.default;
  } catch {
    return undefined;
  }
}

function parseArgs(argv) {
  let out = null;
  let keepPhotoUrl = false;
  let projectId = process.env.GOOGLE_CLOUD_PROJECT || process.env.GCLOUD_PROJECT || undefined;
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    if (a === "--out" && argv[i + 1]) {
      out = argv[i + 1];
      i += 1;
    } else if (a === "--keep-photo-url") {
      keepPhotoUrl = true;
    } else if (a === "--project" && argv[i + 1]) {
      projectId = argv[i + 1];
      i += 1;
    }
  }
  if (!projectId) {
    projectId = defaultProjectFromFirebaserc();
  }
  return { out, keepPhotoUrl, projectId };
}

function toPlain(value) {
  if (value === null || value === undefined) return value;
  if (value instanceof admin.firestore.Timestamp) {
    return value.toDate().toISOString();
  }
  if (value instanceof admin.firestore.GeoPoint) {
    return { lat: value.latitude, lng: value.longitude };
  }
  if (value instanceof admin.firestore.DocumentReference) {
    return value.path;
  }
  if (Array.isArray(value)) {
    return value.map(toPlain);
  }
  if (typeof value === "object") {
    const out = {};
    for (const [k, v] of Object.entries(value)) {
      out[k] = toPlain(v);
    }
    return out;
  }
  return value;
}

function stripPhotoUrl(obj) {
  if (!obj || typeof obj !== "object") return obj;
  const { photoURL: _p, ...rest } = obj;
  return rest;
}

async function fetchAllNotes(db, keepPhotoUrl) {
  const notes = [];
  let last = null;

  for (;;) {
    let q = db
      .collection(COLLECTION)
      .orderBy(admin.firestore.FieldPath.documentId())
      .limit(PAGE_SIZE);
    if (last) {
      q = q.startAfter(last);
    }
    const snap = await q.get();
    if (snap.empty) break;

    for (const doc of snap.docs) {
      let fields = toPlain(doc.data());
      if (!keepPhotoUrl) {
        fields = stripPhotoUrl(fields);
      }
      notes.push({ id: doc.id, ...fields });
    }

    last = snap.docs[snap.docs.length - 1];
    if (snap.size < PAGE_SIZE) break;
  }

  return notes;
}

async function main() {
  const { out, keepPhotoUrl, projectId } = parseArgs(process.argv.slice(2));

  if (!projectId) {
    throw new Error(
      "No project id: set GOOGLE_CLOUD_PROJECT, pass --project, or add projects.default to firebase/.firebaserc",
    );
  }

  if (!admin.apps.length) {
    admin.initializeApp({ projectId });
  }

  const db = admin.firestore();
  const notes = await fetchAllNotes(db, keepPhotoUrl);

  const payload = {
    collection: COLLECTION,
    exportedAt: new Date().toISOString(),
    count: notes.length,
    notes,
  };

  const json = `${JSON.stringify(payload, null, 2)}\n`;
  const path =
    out ||
    `notes-backup-${new Date().toISOString().replace(/[:.]/g, "-")}.json`;

  writeFileSync(path, json, "utf8");
  console.error(`Wrote ${notes.length} note(s) to ${path}`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
