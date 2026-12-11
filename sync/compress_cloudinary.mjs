import crypto from 'node:crypto';
import fs from 'node:fs/promises';
import path from 'node:path';
import admin from 'firebase-admin';
import sharp from 'sharp';
import {
  DEFAULT_CLOUD_NAME,
  destroyCloudinaryAsset,
  extractCloudinaryPublicId,
  processMediaCleanupQueue,
} from './cloudinary_cleanup.mjs';

const DEFAULT_UPLOAD_PRESET = 'infowire_unsigned';

function parseJsonEnv(name) {
  const raw = process.env[name];
  if (!raw) throw new Error(`Missing required environment variable: ${name}`);
  return JSON.parse(raw);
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
  const mediaOutputDir = (process.env.MEDIA_OUTPUT_DIR || '').trim();
  const mediaCdnBase = (process.env.MEDIA_CDN_BASE || '').trim();
  if (!mediaOutputDir && /\.webp(\?|$)/i.test(url)) {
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

  let newUrl = '';
  if (mediaOutputDir && mediaCdnBase) {
    const uploadsDir = path.join(mediaOutputDir, 'uploads');
    await fs.mkdir(uploadsDir, { recursive: true });
    const hash = crypto.createHash('sha1').update(url).digest('hex').slice(0, 16);
    const fileName = `${hash}.webp`;
    await fs.writeFile(path.join(uploadsDir, fileName), webpBuf);
    newUrl = `${mediaCdnBase.replace(/\/+$/, '')}/uploads/${fileName}`;
  } else {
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
    newUrl = upJson.secure_url || '';
    if (!newUrl) throw new Error('Cloudinary did not return secure_url');
  }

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

  await processMediaCleanupQueue(db);
  await deleteOrphanedCloudinaryAssets({ db, cloudName, apiKey, apiSecret });
}

async function collectReferencedPublicIds(db, cloudName) {
  const refs = new Set();
  const addUrl = (u) => {
    if (typeof u !== 'string') return;
    const pid = extractCloudinaryPublicId(u.trim(), cloudName);
    if (pid) refs.add(pid);
  };
  const scanCarData = (data) => {
    if (!data || typeof data !== 'object') return;
    addUrl(data.photoUrl);
    if (Array.isArray(data.photos)) data.photos.forEach(addUrl);
    for (const grp of [data.wires, data.canWires]) {
      if (!grp || typeof grp !== 'object') continue;
      for (const val of Object.values(grp)) {
        if (val && typeof val === 'object') addUrl(val.photoUrl);
      }
    }
  };

  const [cars, trackers, logos, pending] = await Promise.all([
    db.collection('car_models').get(),
    db.collection('tracker_guides').get(),
    db.collection('brand_logos').get(),
    db.collection('pending_changes').get(),
  ]);

  cars.docs.forEach((d) => scanCarData(d.data()));
  pending.docs.forEach((d) => scanCarData(d.data()?.carData));
  trackers.docs.forEach((d) => {
    const urls = d.data()?.photoUrls;
    if (Array.isArray(urls)) urls.forEach(addUrl);
  });
  logos.docs.forEach((d) => addUrl(d.data()?.photoUrl));
  return refs;
}

async function deleteOrphanedCloudinaryAssets({
  db,
  cloudName,
  apiKey,
  apiSecret,
}) {
  if (!apiKey || !apiSecret) return;
  const referenced = await collectReferencedPublicIds(db, cloudName);
  const authHeader =
    'Basic ' + Buffer.from(`${apiKey}:${apiSecret}`).toString('base64');

  let nextCursor = '';
  let orphanCount = 0;
  let freedBytes = 0;
  const oneHourAgo = Date.now() - 60 * 60 * 1000;

  do {
    const qs = new URLSearchParams({ max_results: '500' });
    if (nextCursor) qs.set('next_cursor', nextCursor);

    const res = await fetch(
      `https://api.cloudinary.com/v1_1/${cloudName}/resources/image?${qs}`,
      { headers: { Authorization: authHeader } }
    );
    if (!res.ok) {
      console.warn(`Failed to list Cloudinary resources: ${res.status}`);
      break;
    }
    const json = await res.json();
    const resources = Array.isArray(json.resources) ? json.resources : [];
    for (const item of resources) {
      const pid = item.public_id;
      if (!pid || referenced.has(pid)) continue;
      const createdMs = Date.parse(item.created_at || '');
      if (!Number.isNaN(createdMs) && createdMs > oneHourAgo) continue;

      const deleted = await destroyCloudinaryAsset({
        cloudName,
        apiKey,
        apiSecret,
        publicId: pid,
      });
      if (deleted) {
        orphanCount++;
        freedBytes += Number(item.bytes || 0);
      }
    }
    nextCursor = json.next_cursor || '';
  } while (nextCursor);

  if (orphanCount > 0) {
    const mb = (freedBytes / (1024 * 1024)).toFixed(2);
    console.log(
      `Orphan cleanup: deleted ${orphanCount} unreferenced images from Cloudinary (~${mb} MB freed).`
    );
  }
}

main().catch((err) => {
  console.error('Cloudinary recompression failed:', err);
  process.exitCode = 1;
});
