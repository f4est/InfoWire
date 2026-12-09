import crypto from 'node:crypto';

export const DEFAULT_CLOUD_NAME = 'ugo29luh';

export function extractCloudinaryPublicId(url, cloudName) {
  const prefix = `https://res.cloudinary.com/${cloudName}/image/upload/`;
  if (!url || !url.startsWith(prefix)) return null;
  let rest = url.slice(prefix.length);
  const vMatch = rest.match(/(?:^|\/)v\d+\/(.+)$/);
  if (vMatch) {
    rest = vMatch[1];
  }
  return rest.replace(/\.[a-z0-9]+$/i, '');
}

export async function destroyCloudinaryAsset({
  cloudName,
  apiKey,
  apiSecret,
  publicId,
}) {
  if (!apiKey || !apiSecret || !publicId) return false;
  const timestamp = Math.floor(Date.now() / 1000);
  const sigRaw = `public_id=${publicId}&timestamp=${timestamp}${apiSecret}`;
  const signature = crypto.createHash('sha1').update(sigRaw).digest('hex');

  const form = new URLSearchParams({
    public_id: publicId,
    timestamp: String(timestamp),
    api_key: apiKey,
    signature,
  });

  const res = await fetch(
    `https://api.cloudinary.com/v1_1/${cloudName}/image/destroy`,
    { method: 'POST', body: form }
  );
  if (!res.ok) return false;
  const data = await res.json();
  return data.result === 'ok' || data.result === 'not found';
}

export async function processMediaCleanupQueue(db) {
  const cloudName = (process.env.CLOUDINARY_CLOUD_NAME || DEFAULT_CLOUD_NAME).trim();
  const apiKey = (process.env.CLOUDINARY_API_KEY || '').trim();
  const apiSecret = (process.env.CLOUDINARY_API_SECRET || '').trim();
  if (!apiKey || !apiSecret) {
    return 0;
  }

  const snap = await db.collection('media_cleanup_queue').limit(100).get();
  if (snap.empty) return 0;

  let deletedCount = 0;
  for (const doc of snap.docs) {
    const urls = Array.isArray(doc.data()?.urls) ? doc.data().urls : [];
    let allHandled = true;
    for (const url of urls) {
      const publicId = extractCloudinaryPublicId(String(url), cloudName);
      if (!publicId) continue;
      const ok = await destroyCloudinaryAsset({
        cloudName,
        apiKey,
        apiSecret,
        publicId,
      });
      if (ok) {
        deletedCount++;
      } else {
        allHandled = false;
      }
    }
    if (allHandled) {
      await doc.ref.delete();
    }
  }
  if (deletedCount > 0) {
    console.log(`Media cleanup queue: deleted ${deletedCount} rejected images from Cloudinary.`);
  }
  return deletedCount;
}
