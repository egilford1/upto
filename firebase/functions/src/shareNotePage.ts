import { getFirestore, type DocumentData } from "firebase-admin/firestore";
import { logger } from "firebase-functions";
import { onRequest } from "firebase-functions/v2/https";

const WEB_HOST = "conversationnotes-e34b2.web.app";
/** Hosted on Firebase Hosting — used as favicon / site icon in link previews (e.g. WhatsApp domain row). */
const SITE_ICON_URL = `https://${WEB_HOST}/upto-site-icon.png`;
/** Crawlers prefer raster OG images; swap for a hosted brand asset on Firebase Hosting when available. */
const DEFAULT_OG_IMAGE = "https://placehold.co/1200x630/111111/ffffff/png?text=Upto";
/** Set to your App Store product URL when the app is live (used on shared-note web pages). */
const APP_STORE_URL = "#";

function escapeHtml(s: string): string {
  return s
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function attrEscape(s: string): string {
  return escapeHtml(s).replace(/\n/g, " ");
}

function firstQueryString(query: Record<string, unknown>, key: string): string | undefined {
  const v = query[key];
  if (typeof v === "string") {
    return v;
  }
  if (Array.isArray(v) && typeof v[0] === "string") {
    return v[0];
  }
  return undefined;
}

/** Keep preview subtitle separate from og:title so WhatsApp doesn’t show the same line twice. */
const OG_DESCRIPTION_SINGLE = "Shared from Upto · Tap to open.";

type ParsedSharedPath =
  | { kind: "note"; noteId: string }
  | { kind: "collection"; shareId: string }
  | null;

/** Minimal surface used by this module (Express / Functions response). */
interface ShareHttpResponse {
  status(code: number): ShareHttpResponse;
  set(key: string, value: string): void;
  send(body: string): void;
  json(body: unknown): void;
  end(): void;
}

function parseSharedPath(path: string): ParsedSharedPath {
  const trimmed = path.replace(/\/$/, "");
  const parts = trimmed.split("/").filter(Boolean);
  if (parts.length < 2 || parts[0] !== "shared") {
    return null;
  }
  if (parts[1] === "collection") {
    const shareId = parts[2];
    if (!shareId || shareId.length === 0) {
      return null;
    }
    return { kind: "collection", shareId: decodeURIComponent(shareId) };
  }
  const noteId = parts[1];
  if (!noteId || noteId.length === 0 || parts.length > 2) {
    return null;
  }
  return { kind: "note", noteId: decodeURIComponent(noteId) };
}

/** Only pass `{ id, url, string }` strings so iOS `JSONDecoder` never sees Firestore oddities. */
function sanitizeLinks(raw: unknown): Array<{ id: string; url: string; title: string }> | null {
  if (!Array.isArray(raw)) {
    return null;
  }
  const out: Array<{ id: string; url: string; title: string }> = [];
  for (const item of raw) {
    if (item === null || typeof item !== "object") {
      continue;
    }
    const o = item as Record<string, unknown>;
    let id = "";
    if (typeof o.id === "string") {
      id = o.id;
    } else if (typeof o.id === "number") {
      id = String(o.id);
    }
    const url = typeof o.url === "string" ? o.url : "";
    const title = typeof o.title === "string" ? o.title : "";
    if (!id && !url && !title) {
      continue;
    }
    out.push({
      id: id || url || "link",
      url,
      title,
    });
  }
  return out.length > 0 ? out : null;
}

function noteJsonFromData(noteId: string, data: DocumentData) {
  const rawTitle = typeof data.field1 === "string" ? data.field1.trim() : "";
  const rawPhoto = typeof data.photoURL === "string" ? data.photoURL.trim() : "";
  const rich = typeof data.field1RichText === "string" ? data.field1RichText : null;
  return {
    noteId,
    field1: rawTitle,
    field1RichText: rich,
    selectedButton: typeof data.selectedButton === "string" ? data.selectedButton : "Story",
    timeFrame: typeof data.timeFrame === "string" ? data.timeFrame : "1d",
    photoURL: rawPhoto.length > 0 ? rawPhoto : null,
    linkURL: typeof data.linkURL === "string" ? data.linkURL : null,
    links: sanitizeLinks(data.links),
    linkTitle: typeof data.linkTitle === "string" ? data.linkTitle : null,
    linkDescription: typeof data.linkDescription === "string" ? data.linkDescription : null,
    senderUserId: typeof data.userId === "string" ? data.userId : null,
  };
}

export const shareNotePage = onRequest(
  {
    region: "europe-west3",
    memory: "256MiB",
    timeoutSeconds: 30,
  },
  async (req, res) => {
    if (req.method !== "GET" && req.method !== "HEAD") {
      res.status(405).send("Method not allowed");
      return;
    }

    const idFromQuery = firstQueryString(req.query as unknown as Record<string, unknown>, "id");
    const parsed =
      parseSharedPath(req.path) ??
      (idFromQuery && idFromQuery.length > 0 ? ({ kind: "note" as const, noteId: idFromQuery } as const) : null);

    if (!parsed) {
      res.status(404).send("Not found");
      return;
    }

    try {
      if (parsed.kind === "collection") {
        await handleCollectionShare(
        { method: req.method, path: req.path, query: req.query as unknown as Record<string, unknown> },
        res,
        parsed.shareId,
      );
        return;
      }
      await handleSingleNoteShare(
        { method: req.method, path: req.path, query: req.query as unknown as Record<string, unknown> },
        res,
        parsed.noteId,
      );
    } catch (err) {
      logger.error("shareNotePage failed", err);
      res.status(500).send("Server error");
    }
  },
);

async function handleSingleNoteShare(
  req: { method: string; path: string; query: Record<string, unknown> },
  res: ShareHttpResponse,
  noteId: string,
) {
  const snap = await getFirestore().collection("yourCollection").doc(noteId).get();
  if (!snap.exists) {
    res.status(404).send("Not found");
    return;
  }

  const data = snap.data() ?? {};
  const rawTitle = typeof data.field1 === "string" ? data.field1.trim() : "";
  const title = rawTitle.length > 0 ? rawTitle : "Note on Upto";
  const desc = OG_DESCRIPTION_SINGLE;
  const rawPhoto = typeof data.photoURL === "string" ? data.photoURL.trim() : "";
  const ogImage =
    rawPhoto.length > 0 && /^https:\/\//i.test(rawPhoto) ? rawPhoto : DEFAULT_OG_IMAGE;

  const canonicalUrl = `https://${WEB_HOST}/shared/${encodeURIComponent(noteId)}`;

  if (firstQueryString(req.query, "format") === "json") {
    res.set("Cache-Control", "public, max-age=60");
    res.set("Content-Type", "application/json; charset=utf-8");
    res.status(200).json(noteJsonFromData(noteId, data));
    return;
  }

  const bodyText = escapeHtml(rawTitle.length > 0 ? rawTitle : "This note was shared with you via Upto.");

  res.set("Cache-Control", "public, max-age=120");
  res.set("Content-Type", "text/html; charset=utf-8");

  if (req.method === "HEAD") {
    res.status(200).end();
    return;
  }

  const html = `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <link rel="icon" href="${attrEscape(SITE_ICON_URL)}" type="image/png" sizes="any" />
  <link rel="apple-touch-icon" href="${attrEscape(SITE_ICON_URL)}" />
  <title>${attrEscape(title)} · Upto</title>
  <meta name="description" content="${attrEscape(desc)}" />
  <meta property="og:type" content="website" />
  <meta property="og:site_name" content="Upto" />
  <meta property="og:title" content="${attrEscape(title)}" />
  <meta property="og:description" content="${attrEscape(desc)}" />
  <meta property="og:url" content="${attrEscape(canonicalUrl)}" />
  <meta property="og:image" content="${attrEscape(ogImage)}" />
  <meta name="twitter:card" content="summary_large_image" />
  <meta name="twitter:title" content="${attrEscape(title)}" />
  <meta name="twitter:description" content="${attrEscape(desc)}" />
  <meta name="twitter:image" content="${attrEscape(ogImage)}" />
  <style>
    :root { color-scheme: light dark; --fg: #111; --muted: #555; --bg: #f6f6f6; --card: #fff; --acc: #111; }
    @media (prefers-color-scheme: dark) {
      :root { --fg: #f3f3f3; --muted: #aaa; --bg: #121212; --card: #1c1c1c; --acc: #f3f3f3; }
    }
    body { font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", Roboto, sans-serif;
      margin: 0; padding: 24px 18px 48px; background: var(--bg); color: var(--fg); }
    .wrap { max-width: 520px; margin: 0 auto; }
    .brand { font-size: 13px; font-weight: 600; letter-spacing: 0.06em; text-transform: uppercase; color: var(--muted); margin-bottom: 18px; }
    .brand span { color: var(--acc); letter-spacing: normal; text-transform: none; font-size: 18px; font-weight: 700; }
    .card { background: var(--card); border-radius: 16px; padding: 20px; box-shadow: 0 8px 32px rgba(0,0,0,0.06); }
    .hero { width: 100%; border-radius: 12px; margin-bottom: 16px; display: block; background: #222; aspect-ratio: 16/10; object-fit: cover; }
    .title { font-size: 22px; font-weight: 700; line-height: 1.25; margin: 0; white-space: pre-wrap; }
    .download-btn {
      display: block; width: 100%; box-sizing: border-box; margin-top: 20px;
      padding: 14px 20px; background: #000; color: #fff; text-align: center;
      text-decoration: none; font-size: 17px; font-weight: 600; border-radius: 30px;
      font-family: inherit; -webkit-tap-highlight-color: transparent;
    }
    .download-btn:active { opacity: 0.85; }
    .hint { margin-top: 28px; font-size: 14px; color: var(--muted); line-height: 1.4; }
  </style>
</head>
<body>
  <div class="wrap">
    <div class="brand">Shared via <span>Upto</span></div>
    <div class="card">
      ${
        rawPhoto.length > 0 && /^https:\/\//i.test(rawPhoto)
          ? `<img class="hero" src="${attrEscape(rawPhoto)}" alt="" />`
          : ""
      }
      <h1 class="title">${bodyText.replace(/\n/g, "<br/>")}</h1>
    </div>
    <a class="download-btn" href="${attrEscape(APP_STORE_URL)}">Download App</a>
    <p class="hint">Don't have the app? You can read this note here. If you use Upto on your phone, open this same link there to jump straight into the app.</p>
  </div>
</body>
</html>`;

  res.status(200).send(html);
}

async function handleCollectionShare(
  req: { method: string; path: string; query: Record<string, unknown> },
  res: ShareHttpResponse,
  shareId: string,
) {
  const db = getFirestore();
  const bundleSnap = await db.collection("sharedCollectionBundles").doc(shareId).get();
  if (!bundleSnap.exists) {
    res.status(404).send("Not found");
    return;
  }

  const bundle = bundleSnap.data() ?? {};
  const ownerUserId = typeof bundle.ownerUserId === "string" ? bundle.ownerUserId : "";
  const collectionTitle = typeof bundle.title === "string" ? bundle.title.trim() : "";
  const noteIdsRaw = bundle.noteIds;
  if (!ownerUserId || !Array.isArray(noteIdsRaw) || noteIdsRaw.length === 0) {
    res.status(404).send("Not found");
    return;
  }

  const noteIds = [...new Set(noteIdsRaw.filter((id): id is string => typeof id === "string" && id.length > 0))].slice(
    0,
    50,
  );

  const notes: ReturnType<typeof noteJsonFromData>[] = [];
  let firstPhoto = "";

  for (const noteId of noteIds) {
    const doc = await db.collection("yourCollection").doc(noteId).get();
    if (!doc.exists) {
      continue;
    }
    const data = doc.data() ?? {};
    const docUserId = typeof data.userId === "string" ? data.userId : "";
    if (docUserId !== ownerUserId) {
      continue;
    }
    const rawPhoto = typeof data.photoURL === "string" ? data.photoURL.trim() : "";
    const row = noteJsonFromData(noteId, data);
    notes.push(row);
    if (!firstPhoto && rawPhoto.length > 0 && /^https:\/\//i.test(rawPhoto)) {
      firstPhoto = rawPhoto;
    }
  }

  if (notes.length === 0) {
    res.status(404).send("Not found");
    return;
  }

  const title = collectionTitle.length > 0 ? collectionTitle : "Collection on Upto";
  const noteCount = notes.length;
  const ogDescription = `${noteCount} note${noteCount === 1 ? "" : "s"} · Shared from Upto`;
  const ogImage = firstPhoto.length > 0 ? firstPhoto : DEFAULT_OG_IMAGE;
  const canonicalUrl = `https://${WEB_HOST}/shared/collection/${encodeURIComponent(shareId)}`;

  if (firstQueryString(req.query, "format") === "json") {
    res.set("Cache-Control", "public, max-age=60");
    res.set("Content-Type", "application/json; charset=utf-8");
    res.status(200).json({
      shareId,
      title,
      notes,
    });
    return;
  }

  res.set("Cache-Control", "public, max-age=120");
  res.set("Content-Type", "text/html; charset=utf-8");

  if (req.method === "HEAD") {
    res.status(200).end();
    return;
  }

  const subtitle = escapeHtml(ogDescription);
  const titleHtml = escapeHtml(title);

  const stacked = notes
    .slice(0, 4)
    .map((n, i) => {
      const offset = i * 14;
      const rot = (i - 1) * 2;
      const photo =
        n.photoURL && /^https:\/\//i.test(n.photoURL)
          ? `<img src="${attrEscape(n.photoURL)}" alt="" style="width:100%;height:100%;object-fit:cover;" />`
          : `<div style="width:100%;height:100%;background:#333;"></div>`;
      return `<div style="position:absolute;left:${offset}px;top:${offset * 0.4}px;width:140px;height:88px;border-radius:12px;overflow:hidden;box-shadow:0 6px 24px rgba(0,0,0,0.15);transform:rotate(${rot}deg);background:#222;">${photo}</div>`;
    })
    .join("");

  const html = `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <link rel="icon" href="${attrEscape(SITE_ICON_URL)}" type="image/png" sizes="any" />
  <link rel="apple-touch-icon" href="${attrEscape(SITE_ICON_URL)}" />
  <title>${titleHtml} · Upto</title>
  <meta name="description" content="${subtitle}" />
  <meta property="og:type" content="website" />
  <meta property="og:site_name" content="Upto" />
  <meta property="og:title" content="${titleHtml}" />
  <meta property="og:description" content="${subtitle}" />
  <meta property="og:url" content="${attrEscape(canonicalUrl)}" />
  <meta property="og:image" content="${attrEscape(ogImage)}" />
  <meta name="twitter:card" content="summary_large_image" />
  <meta name="twitter:title" content="${titleHtml}" />
  <meta name="twitter:description" content="${subtitle}" />
  <meta name="twitter:image" content="${attrEscape(ogImage)}" />
  <style>
    :root { color-scheme: light dark; --fg: #111; --muted: #555; --bg: #f6f6f6; --card: #fff; --acc: #111; }
    @media (prefers-color-scheme: dark) {
      :root { --fg: #f3f3f3; --muted: #aaa; --bg: #121212; --card: #1c1c1c; --acc: #f3f3f3; }
    }
    body { font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", Roboto, sans-serif;
      margin: 0; padding: 24px 18px 48px; background: var(--bg); color: var(--fg); }
    .wrap { max-width: 520px; margin: 0 auto; }
    .brand { font-size: 13px; font-weight: 600; letter-spacing: 0.06em; text-transform: uppercase; color: var(--muted); margin-bottom: 18px; }
    .brand span { color: var(--acc); letter-spacing: normal; text-transform: none; font-size: 18px; font-weight: 700; }
    .card { background: var(--card); border-radius: 16px; padding: 20px; box-shadow: 0 8px 32px rgba(0,0,0,0.06); }
    .stack-wrap { position: relative; height: 140px; margin-bottom: 18px; }
    .title { font-size: 22px; font-weight: 700; line-height: 1.25; margin: 0 0 8px; white-space: pre-wrap; }
    .count { font-size: 15px; color: var(--muted); margin: 0 0 16px; }
    .download-btn {
      display: block; width: 100%; box-sizing: border-box; margin-top: 20px;
      padding: 14px 20px; background: #000; color: #fff; text-align: center;
      text-decoration: none; font-size: 17px; font-weight: 600; border-radius: 30px;
      font-family: inherit; -webkit-tap-highlight-color: transparent;
    }
    .download-btn:active { opacity: 0.85; }
    .hint { margin-top: 28px; font-size: 14px; color: var(--muted); line-height: 1.4; }
  </style>
</head>
<body>
  <div class="wrap">
    <div class="brand">Collection · <span>Upto</span></div>
    <div class="card">
      <div class="stack-wrap">${stacked}</div>
      <h1 class="title">${titleHtml}</h1>
      <p class="count">${noteCount} notes</p>
    </div>
    <a class="download-btn" href="${attrEscape(APP_STORE_URL)}">Download App</a>
    <p class="hint">Open this link in the Upto app on your phone to add these notes.</p>
  </div>
</body>
</html>`;

  res.status(200).send(html);
}
