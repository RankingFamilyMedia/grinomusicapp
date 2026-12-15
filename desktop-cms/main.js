'use strict';

const { app, BrowserWindow, dialog, shell, session } = require('electron');
const path = require('node:path');

const DEFAULT_URL = 'https://beats.grinomusic.org';
const configuredUrl = process.env.GRINOBEATS_CMS_URL || DEFAULT_URL;

function validUrl(value) {
  try {
    const url = new URL(value);
    if (!['http:', 'https:'].includes(url.protocol)) return null;
    if (url.username || url.password || url.hash) return null;
    return url;
  } catch (_) {
    return null;
  }
}

const cmsUrl = validUrl(configuredUrl);

if (!cmsUrl) {
  throw new Error(
    'GRINOBEATS_CMS_URL must be an HTTP(S) origin without credentials or a fragment.',
  );
}

function sameOrigin(url) {
  return url.protocol === cmsUrl.protocol && url.host === cmsUrl.host;
}

function createWindow() {
  const window = new BrowserWindow({
    width: 1440,
    height: 920,
    minWidth: 1024,
    minHeight: 680,
    title: 'GrinoBeats CMS',
    backgroundColor: '#111412',
    icon: path.join(__dirname, 'icon.png'),
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      devTools: false,
    },
  });

  session.defaultSession.webRequest.onBeforeRequest(
    { urls: ['*://*/*'] },
    (details, callback) => {
      let target;
      try {
        target = new URL(details.url);
      } catch (_) {
        callback({ cancel: true });
        return;
      }
      callback({ cancel: !['http:', 'https:'].includes(target.protocol) });
    },
  );

  window.webContents.setWindowOpenHandler(({ url }) => {
    const target = validUrl(url);
    if (target && !sameOrigin(target)) shell.openExternal(target.toString());
    return { action: 'deny' };
  });

  window.webContents.on('will-navigate', (event, url) => {
    const target = validUrl(url);
    if (!target) {
      event.preventDefault();
      return;
    }
    if (!sameOrigin(target)) {
      event.preventDefault();
      shell.openExternal(target.toString());
    }
  });

  window.loadURL(cmsUrl.toString()).catch((error) => {
    dialog.showErrorBox(
      'GrinoBeats CMS could not connect',
      `Open the backend in a browser first, or set GRINOBEATS_CMS_URL.\n\n${error.message}`,
    );
  });
}

app.whenReady().then(() => {
  createWindow();
  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit();
});
