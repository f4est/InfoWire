import crypto from 'node:crypto';
import fs from 'node:fs/promises';
import path from 'node:path';
import admin from 'firebase-admin';

function parseJsonEnv(name) {
  const raw = process.env[name];
  if (!raw) throw new Error(`Missing required environment variable: ${name}`);
  return JSON.parse(raw);
}

function deriveAesKey(firebaseCreds) {
  const custom = (process.env.BACKUP_ENCRYPTION_KEY || '').trim();
  const seed = custom || `${firebaseCreds.project_id}:${firebaseCreds.private_key_id}`;
  return crypto.createHash('sha256').update(seed).digest();
}

function encryptAesGcm(plainText, key) {
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
  const encrypted = Buffer.concat([
    cipher.update(plainText, 'utf8'),
    cipher.final(),
  ]);
  const tag = cipher.getAuthTag();
  // Format: IWBAK1 + 12B IV + 16B AuthTag + Ciphertext
  return Buffer.concat([Buffer.from('IWBAK1'), iv, tag, encrypted]);
}

async function main() {
  const firebaseCreds = parseJsonEnv('FIREBASE_SERVICE_ACCOUNT_JSON');
  if (!admin.apps.length) {
    admin.initializeApp({ credential: admin.credential.cert(firebaseCreds) });
  }
  const db = admin.firestore();
  const outputDir = (process.env.BACKUP_OUTPUT_DIR || './backups').trim();
  await fs.mkdir(outputDir, { recursive: true });

  const collections = [
    'car_models',
    'tracker_guides',
    'brand_logos',
    'app_users',
    'app_settings',
  ];

  const dump = {
    exportedAtIso: new Date().toISOString(),
    collections: {},
  };

  for (const col of collections) {
    const snap = await db.collection(col).get();
    dump.collections[col] = snap.docs.map((d) => ({
      id: d.id,
      data: d.data(),
    }));
  }

  const jsonStr = JSON.stringify(dump);
  const key = deriveAesKey(firebaseCreds);
  const encryptedBuf = encryptAesGcm(jsonStr, key);

  const dateStr = new Date().toISOString().slice(0, 10);
  const fileName = `backup_${dateStr}.json.enc`;
  await fs.writeFile(path.join(outputDir, fileName), encryptedBuf);

  // Keep only the latest 8 backups
  const files = (await fs.readdir(outputDir))
    .filter((f) => f.startsWith('backup_') && f.endsWith('.json.enc'))
    .sort()
    .reverse();
  for (const oldFile of files.slice(8)) {
    await fs.unlink(path.join(outputDir, oldFile)).catch(() => {});
  }

  console.log(
    `Encrypted backup written: ${fileName} (${(encryptedBuf.length / 1024).toFixed(1)} KB)`
  );
}

main().catch((err) => {
  console.error('Backup failed:', err);
  process.exitCode = 1;
});
