const fs = require('node:fs/promises');
const path = require('node:path');
const {randomUUID} = require('node:crypto');

function createSealedFile(filename, safeStorage) {
  const unavailable = () => Object.assign(new Error('Secure storage unavailable'), {code:'encryptionUnavailable'});
  return {
    async read() {
      const sealed = await fs.readFile(filename);
      if (!safeStorage.isEncryptionAvailable()) throw unavailable();
      return safeStorage.decryptString(sealed);
    },
    async write(text) {
      if (!safeStorage.isEncryptionAvailable()) throw unavailable();
      const sealed = safeStorage.encryptString(text);
      const temporary = filename + '.' + randomUUID();
      await fs.mkdir(path.dirname(filename), {recursive:true});
      try {
        await fs.writeFile(temporary, sealed, {flag:'wx',mode:0o600});
        await fs.rename(temporary, filename);
      } finally {
        await fs.unlink(temporary).catch(() => {});
      }
    },
    async clear() {
      try { await fs.unlink(filename); }
      catch (error) { if (error.code !== 'ENOENT') throw error; }
    }
  };
}

module.exports = {createSealedFile};
