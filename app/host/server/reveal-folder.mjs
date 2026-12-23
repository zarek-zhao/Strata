import { spawn } from 'node:child_process';

/**
 * Show a folder in the system file manager.
 *
 * Windows opens Explorer on the folder, macOS opens Finder, and Linux asks the desktop for its
 * file manager. The process is started detached and its exit code is ignored: `explorer.exe`
 * exits with 1 even when the window opens, so waiting for a "successful" exit would report a
 * failure for a folder that is right there on screen.
 */
export function revealFolder(folder, { platform = process.platform, start = startDetached } = {}) {
  if (typeof folder !== 'string' || !folder) return Promise.reject(new Error('No folder was given.'));
  const [command, args] = platform === 'win32' ? ['explorer.exe', [folder]]
    : platform === 'darwin' ? ['open', [folder]]
      : ['xdg-open', [folder]];
  return start(command, args);
}

/** Start a program the person keeps using after this app is done with it, and do not wait for it. */
function startDetached(command, args) {
  return new Promise((resolve, reject) => {
    let child;
    try {
      child = spawn(command, args, { detached: true, stdio: 'ignore' });
    } catch (err) {
      reject(err);
      return;
    }
    child.once('error', reject);
    child.once('spawn', () => {
      child.unref();
      resolve();
    });
  });
}
