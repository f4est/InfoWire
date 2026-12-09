import crypto from 'node:crypto';
import admin from 'firebase-admin';
import sharp from 'sharp';

const DEFAULT_CLOUD_NAME = 'ugo29luh';
const DEFAULT_UPLOAD_PRESET = 'infowire_unsigned';

function parseJsonEnv(name) {
  const raw = process.env[name];
  if (!raw) throw new Error(`Missing required environment variable: ${name}`);
  return JSON.parse(raw);
}

function extractCloudinaryPublicId(url, cloudName) {
  const prefix = `https://res.cloudinary.com/${cloudName}/image/upload/`;
  if (!url.startsWith(prefix)) return null;
  let rest = url.slice(prefix.length);
  // Strip optional transformation segments before version `v123456/` or directly
  const vMatch = rest.match(/(?:^|\/)v\d+\/(.+)$/);
  if (vMatch) {
    rest = vMatch[1];
  }
  // Remove file extension
  return rest.replace(/\.[a-z0-9]+$/i, '');
}

async function destroyCloudinaryAsset({ cloudName, apiKey, apiSecret, publicId }) {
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

async function recompressUrl({
  url,
  cloudName,
  uploadPreset,
  apiKey,
  apiSecret,
  maxDimension,
  quality,
  cache,
}) {
  if (!url || typeof url !== 'string') return { url, changed: false, savedBytes: 0 };
  if (!url.startsWith(`https://res.cloudinary.com/${cloudName}/image/upload/`)) {
    return { url, changed: false, savedBytes: 0 };
  }
  if (/\.webp(\?|$)/i.test(url)) {
    return { url, changed: false, savedBytes: 0 };
  }
  if (cache.has(url)) {
    return { url: cache.get(url), changed: cache.get(url) !== url, savedBytes: 0 };
  }

  const res = await fetch(url);
  if (!res.ok) {
    console.warn(`Failed to download ${url}: ${res.status}`);
    return { url, changed: false, savedBytes: 0 };
  }
  const origBuf = Buffer.from(await res.arrayBuffer());
  const webpBuf = await sharp(origBuf)
    .rotate()
    .resize({
      width: maxDimension,
      height: maxDimension,
      fit: 'inside',
      withoutEnlargement: true,
    })
    .webp({ quality })
    .toBuffer();

  if (webpBuf.length >= origBuf.length) {
    cache.set(url, url);
    return { url, changed: false, savedBytes: 0 };
  }

  const form = new FormData();
  form.append('upload_preset', uploadPreset);
  form.append(
    'file',
    new Blob([webpBuf], { type: 'image/webp' }),
    `recompressed_${Date.now()}.webp`
  );

  const upRes = await fetch(
    `https://api.cloudinary.com/v1_1/${cloudName}/image/upload`,
    { method: 'POST', body: form }
  );
  if (!upRes.ok) {
    const text = await upRes.text();
    throw new Error(`Cloudinary upload failed (${upRes.status}): ${text}`);
  }
  const upJson = await upRes.json();
  const newUrl = upJson.secure_url;
  if (!newUrl) throw new Error('Cloudinary did not return secure_url');

  const oldPublicId = extractCloudinaryPublicId(url, cloudName);
  if (oldPublicId && apiKey && apiSecret) {
    await destroyCloudinaryAsset({
      cloudName,
      apiKey,
      apiSecret,
      publicId: oldPublicId,
    });
  }

  cache.set(url, newUrl);
  return {
    url: newUrl,
    changed: true,
    savedBytes: origBuf.length - webpBuf.length,
  };
}

async function main() {
  const firebaseCreds = parseJsonEnv('FIREBASE_SERVICE_ACCOUNT_JSON');
  const cloudName = (process.env.CLOUDINARY_CLOUD_NAME || DEFAULT_CLOUD_NAME).trim();
  const uploadPreset = (
    process.env.CLOUDINARY_UPLOAD_PRESET || DEFAULT_UPLOAD_PRESET
  ).trim();
  const apiKey = (process.env.CLOUDINARY_API_KEY || '').trim();
  const apiSecret = (process.env.CLOUDINARY_API_SECRET || '').trim();

  if (!admin.apps.length) {
    admin.initializeApp({ credential: admin.credential.cert(firebaseCreds) });
  }
  const db = admin.firestore();

  const urlCache = new Map();
  let updatedDocs = 0;
  let recompressedFiles = 0;
  let totalSavedBytes = 0;

  if (!apiKey || !apiSecret) {
    console.log(
      'NOTE: CLOUDINARY_API_KEY / CLOUDINARY_API_SECRET not set — new WebP images will be uploaded and linked, but old files will NOT be deleted from Cloudinary.'
    );
  }

  // 1. car_models
  const carSnap = await db.collection('car_models').get();
  for (const doc of carSnap.docs) {
    const data = doc.data();
    const patch = {};
    let docChanged = false;

    if (data.photoUrl) {
      const r = await recompressUrl({
        url: data.photoUrl,
        cloudName,
        uploadPreset,
        apiKey,
        apiSecret,
        maxDimension: 1080,
        quality: 62,
        cache: urlCache,
      });
      if (r.changed) {
        patch.photoUrl = r.url;
        docChanged = true;
        recompressedFiles++;
        totalSavedBytes += r.savedBytes;
      }
    }

    if (Array.isArray(data.photos) && data.photos.length > 0) {
      const nextPhotos = [];
      let photosChanged = false;
      for (const p of data.photos) {
        const r = await recompressUrl({
          url: p,
          cloudName,
          uploadPreset,
          apiKey,
          apiSecret,
          maxDimension: 1080,
          quality: 62,
          cache: urlCache,
        });
        nextPhotos.push(r.url);
        if (r.changed) {
          photosChanged = true;
          recompressedFiles++;
          totalSavedBytes += r.savedBytes;
        }
      }
      if (photosChanged) {
        patch.photos = nextPhotos;
        docChanged = true;
      }
    }

    for (const wireGroup of ['wires', 'canWires']) {
      const group = data[wireGroup];
      if (!group || typeof group !== 'object') continue;
      let groupChanged = false;
      const nextGroup = { ...group };
      for (const [key, val] of Object.entries(group)) {
        if (val && typeof val === 'object' && val.photoUrl) {
          const r = await recompressUrl({
            url: val.photoUrl,
            cloudName,
            uploadPreset,
            apiKey,
            apiSecret,
            maxDimension: 1080,
            quality: 62,
            cache: urlCache,
          });
          if (r.changed) {
            nextGroup[key] = { ...val, photoUrl: r.url };
            groupChanged = true;
            recompressedFiles++;
            totalSavedBytes += r.savedBytes;
          }
        }
      }
      if (groupChanged) {
        patch[wireGroup] = nextGroup;
        docChanged = true;
      }
    }

    if (docChanged) {
      await doc.ref.set(patch, { merge: true });
      updatedDocs++;
    }
  }

  // 2. tracker_guides
  const trackerSnap = await db.collection('tracker_guides').get();
  for (const doc of trackerSnap.docs) {
    const data = doc.data();
    if (!Array.isArray(data.photoUrls) || data.photoUrls.length === 0) continue;
    const nextPhotos = [];
    let changed = false;
    for (const p of data.photoUrls) {
      const r = await recompressUrl({
        url: p,
        cloudName,
        uploadPreset,
        apiKey,
        apiSecret,
        maxDimension: 1080,
        quality: 62,
        cache: urlCache,
      });
      nextPhotos.push(r.url);
      if (r.changed) {
        changed = true;
        recompressedFiles++;
        totalSavedBytes += r.savedBytes;
      }
    }
    if (changed) {
      await doc.ref.set({ photoUrls: nextPhotos }, { merge: true });
      updatedDocs++;
    }
  }

  // 3. brand_logos
  const logoSnap = await db.collection('brand_logos').get();
  for (const doc of logoSnap.docs) {
    const data = doc.data();
    if (!data.photoUrl) continue;
    const r = await recompressUrl({
      url: data.photoUrl,
      cloudName,
      uploadPreset,
      apiKey,
      apiSecret,
      maxDimension: 360,
      quality: 65,
      cache: urlCache,
    });
    if (r.changed) {
      await doc.ref.set({ photoUrl: r.url }, { merge: true });
      updatedDocs++;
      recompressedFiles++;
      totalSavedBytes += r.savedBytes;
    }
  }

  const savedMb = (totalSavedBytes / (1024 * 1024)).toFixed(2);
  console.log(
    `Done. Recompressed ${recompressedFiles} images across ${updatedDocs} Firestore docs. Saved ~${savedMb} MB.`
  );
}

main().catch((err) => {
  console.error('Cloudinary recompression failed:', err);
  process.exitCode = 1;
});
