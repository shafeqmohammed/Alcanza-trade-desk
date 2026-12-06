// Alcanza Trade Desk: desktop shell. The app talks to the Supabase backend (database, REST API, auth, realtime).
const { app, BrowserWindow, shell, Menu, session } = require("electron");
const path = require("path");

const ALLOWED = ["https://tithqmtsyfbqjdqffzvi.supabase.co", "wss://tithqmtsyfbqjdqffzvi.supabase.co", "https://fonts.googleapis.com", "https://fonts.gstatic.com"];

function createWindow() {
  const win = new BrowserWindow({
    width: 1360, height: 880, minWidth: 380, minHeight: 600,
    title: "Alcanza Trade Desk",
    backgroundColor: "#14171F",
    icon: path.join(__dirname, "build", "icon.png"),
    webPreferences: { contextIsolation: true, nodeIntegration: false, sandbox: true, spellcheck: true }
  });
  win.loadFile(path.join(__dirname, "app", "index.html"));
  // Links to websites open in the normal browser, never inside the app.
  win.webContents.setWindowOpenHandler(({ url }) => { if (/^https:\/\//i.test(url)) shell.openExternal(url); return { action: "deny" }; });
  win.webContents.on("will-navigate", (e, url) => { if (!url.startsWith("file://")) { e.preventDefault(); if (/^https:\/\//i.test(url)) shell.openExternal(url); } });
}

app.whenReady().then(() => {
  // Only the Supabase backend and Google Fonts may be reached from the app.
  session.defaultSession.webRequest.onBeforeRequest((details, cb) => {
    const u = details.url;
    const ok = u.startsWith("file://") || u.startsWith("devtools://") || u.startsWith("data:") || u.startsWith("blob:") || ALLOWED.some(a => u.startsWith(a));
    cb({ cancel: !ok });
  });
  const isMac = process.platform === "darwin";
  Menu.setApplicationMenu(Menu.buildFromTemplate([
    ...(isMac ? [{ role: "appMenu" }] : []),
    { label: "File", submenu: [isMac ? { role: "close" } : { role: "quit" }] },
    { role: "editMenu" },
    { label: "View", submenu: [{ role: "reload" }, { role: "togglefullscreen" }, { type: "separator" }, { role: "zoomIn" }, { role: "zoomOut" }, { role: "resetZoom" }] },
    { role: "windowMenu" }
  ]));
  createWindow();
  app.on("activate", () => { if (BrowserWindow.getAllWindows().length === 0) createWindow(); });
});
app.on("window-all-closed", () => { if (process.platform !== "darwin") app.quit(); });
