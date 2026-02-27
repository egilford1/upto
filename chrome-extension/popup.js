const firebaseConfig = {
  apiKey: "AIzaSyBieXB4pV9yPQNEzhh10j5TdCGU1p14ORI",
  authDomain: "conversationnotes-e34b2.firebaseapp.com",
  projectId: "conversationnotes-e34b2",
  storageBucket: "conversationnotes-e34b2.appspot.com",
  messagingSenderId: "882462184744",
  appId: "1:882462184744:ios:6c1dc06e726f0412e16c1d"
};

firebase.initializeApp(firebaseConfig);
const auth = firebase.auth();
const db = firebase.firestore();
const storage = firebase.storage();

const authButton = document.getElementById("authButton");
const statusEl = document.getElementById("status");
const saveButton = document.getElementById("saveButton");
const recentNotesEl = document.getElementById("recentNotes");

const noteTextEl = document.getElementById("noteText");
const categoryEl = document.getElementById("category");
const timeFrameEl = document.getElementById("timeFrame");
const imageUrlEl = document.getElementById("imageUrl");
const imageFileEl = document.getElementById("imageFile");
const imagePreviewEl = document.getElementById("imagePreview");
const imagePreviewImgEl = document.getElementById("imagePreviewImg");
const linkUrlEl = document.getElementById("linkUrl");
const toolbarButtons = document.querySelectorAll(".tool-btn");

const storageTimeFrames = {
  "One week": "Week",
  "One month": "Month",
  "One year": "Year"
};

window.addEventListener("error", (event) => {
  console.error(event.error || event.message);
  setStatus("Script error. Open the extension console.", false);
});

window.addEventListener("unhandledrejection", (event) => {
  console.error(event.reason);
  setStatus("Auth error. Open the extension console.", false);
});

function setStatus(message, isOk = false) {
  statusEl.textContent = message;
  statusEl.classList.toggle("ok", isOk);
}

function extractLinkAndCleanText(text) {
  const trimmed = text.trim();
  const urlMatch = trimmed.match(/https?:\/\/[^\s]+/);
  if (!urlMatch) {
    return { cleaned: trimmed, link: null };
  }
  const link = urlMatch[0];
  const cleaned = trimmed.replace(link, "").trim();
  return { cleaned, link };
}

function insertAtCursor(textarea, insertText) {
  const start = textarea.selectionStart ?? textarea.value.length;
  const end = textarea.selectionEnd ?? textarea.value.length;
  const before = textarea.value.slice(0, start);
  const after = textarea.value.slice(end);
  textarea.value = `${before}${insertText}${after}`;
  const newPos = start + insertText.length;
  textarea.selectionStart = newPos;
  textarea.selectionEnd = newPos;
  textarea.focus();
}

function insertListPrefix(textarea, prefix) {
  const start = textarea.selectionStart ?? textarea.value.length;
  const before = textarea.value.slice(0, start);
  const isLineStart = before.endsWith("\n") || before.length === 0;
  const insertText = isLineStart ? prefix : `\n${prefix}`;
  insertAtCursor(textarea, insertText);
}

function toggleBold(textarea) {
  const start = textarea.selectionStart ?? 0;
  const end = textarea.selectionEnd ?? 0;
  const value = textarea.value;
  const selection = value.slice(start, end);

  if (!selection) {
    insertAtCursor(textarea, "****");
    const cursor = start + 2;
    textarea.selectionStart = cursor;
    textarea.selectionEnd = cursor;
    return;
  }

  const selectedWithBold =
    selection.startsWith("**") && selection.endsWith("**") && selection.length > 4;

  if (selectedWithBold) {
    const unwrapped = selection.slice(2, -2);
    textarea.value = `${value.slice(0, start)}${unwrapped}${value.slice(end)}`;
    textarea.selectionStart = start;
    textarea.selectionEnd = start + unwrapped.length;
  } else {
    const wrapped = `**${selection}**`;
    textarea.value = `${value.slice(0, start)}${wrapped}${value.slice(end)}`;
    textarea.selectionStart = start;
    textarea.selectionEnd = start + wrapped.length;
  }

  textarea.focus();
}

function handleToolbarAction(action) {
  switch (action) {
    case "bullet":
      insertListPrefix(noteTextEl, "- ");
      break;
    case "subbullet":
      insertListPrefix(noteTextEl, "  - ");
      break;
    case "bold":
      toggleBold(noteTextEl);
      break;
    default:
      break;
  }
}

async function populateFromActiveTab() {
  try {
    const tabs = await new Promise((resolve) => {
      chrome.tabs.query({ active: true, currentWindow: true }, resolve);
    });
    const activeTab = tabs?.[0];
    const activeUrl = activeTab?.url || "";
    linkUrlEl.value = activeUrl;

    if (!activeTab?.id) {
      return;
    }

    const [{ result } = {}] = await chrome.scripting.executeScript({
      target: { tabId: activeTab.id },
      func: () => {
        const getMetaContent = (selector) => {
          const el = document.querySelector(selector);
          return el?.getAttribute("content") || "";
        };

        const ogImage =
          getMetaContent('meta[property="og:image"]') ||
          getMetaContent('meta[name="og:image"]') ||
          getMetaContent('meta[property="twitter:image"]') ||
          getMetaContent('meta[name="twitter:image"]');

        const iconHref =
          document.querySelector('link[rel="icon"]')?.getAttribute("href") ||
          document.querySelector('link[rel="shortcut icon"]')?.getAttribute("href") ||
          document.querySelector('link[rel="apple-touch-icon"]')?.getAttribute("href") ||
          "";

        const makeAbsolute = (url) => {
          if (!url) return "";
          try {
            return new URL(url, window.location.href).toString();
          } catch {
            return "";
          }
        };

        return {
          ogImage: makeAbsolute(ogImage),
          icon: makeAbsolute(iconHref)
        };
      }
    });

    const preferredImage = result?.ogImage || result?.icon || "";
    if (preferredImage && !imageUrlEl.value.trim()) {
      imageUrlEl.value = preferredImage;
      setImagePreview(preferredImage);
    }
  } catch (error) {
    console.warn("Failed to read active tab", error);
  }
}

async function uploadImageFile(file, userId) {
  const filePath = `photos/${userId}/${Date.now()}-${file.name}`;
  const fileRef = storage.ref(filePath);
  await fileRef.put(file);
  return fileRef.getDownloadURL();
}

function setImagePreview(url) {
  const value = (url || "").trim();
  if (!value) {
    imagePreviewImgEl.removeAttribute("src");
    imagePreviewEl.classList.add("hidden");
    return;
  }
  imagePreviewImgEl.src = value;
  imagePreviewEl.classList.remove("hidden");
}

async function saveNote() {
  if (!auth.currentUser) {
    setStatus("Please sign in first.");
    return;
  }

  const rawText = noteTextEl.value;
  const imageUrl = imageUrlEl.value.trim();
  const imageFile = imageFileEl.files[0];
  const explicitLink = linkUrlEl.value.trim();

  if (!rawText.trim()) {
    setStatus("Please add some text to your note.");
    return;
  }

  if (!imageUrl && !imageFile) {
    setStatus("Please provide an image URL or upload a file.");
    return;
  }

  setStatus("Saving note...");
  saveButton.disabled = true;

  try {
    let finalImageUrl = imageUrl;
    if (!finalImageUrl && imageFile) {
      finalImageUrl = await uploadImageFile(imageFile, auth.currentUser.uid);
    }

    const { cleaned, link } = extractLinkAndCleanText(rawText);
    const finalLink = explicitLink || link || null;
    const finalText = cleaned || (finalLink ? "Link" : "");

    await db.collection("yourCollection").add({
      userId: auth.currentUser.uid,
      field1: finalText,
      selectedButton: categoryEl.value,
      timeFrame: storageTimeFrames[timeFrameEl.value] || "Week",
      photoURL: finalImageUrl || null,
      linkURL: finalLink,
      createdAt: firebase.firestore.FieldValue.serverTimestamp()
    });

    noteTextEl.value = "";
    imageUrlEl.value = "";
    imageFileEl.value = "";
    linkUrlEl.value = "";
    setImagePreview("");
    setStatus("Note saved.", true);
    await refreshRecentNotes();
  } catch (error) {
    console.error(error);
    setStatus("Failed to save note. Check console.");
  } finally {
    saveButton.disabled = false;
  }
}

async function refreshRecentNotes() {
  if (!auth.currentUser) {
    recentNotesEl.innerHTML = "<li class='recent-item'>Sign in to see notes.</li>";
    return;
  }

  const snapshot = await db
    .collection("yourCollection")
    .where("userId", "==", auth.currentUser.uid)
    .orderBy("createdAt", "desc")
    .limit(5)
    .get();

  const items = snapshot.docs.map((doc) => ({ id: doc.id, ...doc.data() }));

  if (!items.length) {
    recentNotesEl.innerHTML = "<li class='recent-item'>No notes yet.</li>";
    return;
  }

  recentNotesEl.innerHTML = items
    .map((note) => {
      const createdAt = note.createdAt?.toDate
        ? note.createdAt.toDate().toLocaleString()
        : "Pending";
      return `
        <li class="recent-item">
          ${note.field1 || "Untitled"}
          <span>${note.selectedButton || "Category"} • ${note.timeFrame || ""}</span>
          <span>${createdAt}</span>
        </li>
      `;
    })
    .join("");
}

authButton.addEventListener("click", async () => {
  if (auth.currentUser) {
    try {
      const token = await new Promise((resolve) => {
        chrome.identity.getAuthToken({ interactive: false }, (result) => {
          resolve(result || null);
        });
      });
      if (token) {
        await new Promise((resolve) => {
          chrome.identity.removeCachedAuthToken({ token }, () => resolve());
        });
      }
    } catch (error) {
      console.warn("Token cleanup failed", error);
    }

    await auth.signOut();
    setStatus("Signed out.");
    return;
  }

  setStatus("Signing in...");
  try {
    const token = await new Promise((resolve, reject) => {
      chrome.identity.getAuthToken({ interactive: true }, (result) => {
        if (chrome.runtime.lastError) {
          reject(chrome.runtime.lastError);
        } else if (!result) {
          reject(new Error("No access token"));
        } else {
          resolve(result);
        }
      });
    });

    const credential = firebase.auth.GoogleAuthProvider.credential(null, token);
    await auth.signInWithCredential(credential);
    setStatus("Signed in.", true);
  } catch (error) {
    console.error(error);
    setStatus("Sign-in failed. Check console.");
  }
});

saveButton.addEventListener("click", saveNote);
imageUrlEl.addEventListener("input", () => setImagePreview(imageUrlEl.value));
toolbarButtons.forEach((button) => {
  button.addEventListener("click", () => {
    handleToolbarAction(button.dataset.action);
  });
});

auth.onAuthStateChanged((user) => {
  authButton.textContent = user ? "Sign out" : "Sign in";
  saveButton.disabled = !user;
  if (!user) {
    setStatus("Sign in to add notes.");
  } else {
    setStatus("");
  }
  refreshRecentNotes();
});

populateFromActiveTab();
