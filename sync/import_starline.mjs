import fs from 'node:fs/promises';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import admin from 'firebase-admin';
import sharp from 'sharp';
import {
  buildDocKeyAndId,
  extractStarlineConnections,
  normalizeText,
  parseFieldWithRaw,
} from './parser.mjs';

const STARLINE_API = 'https://can.starline.ru/api/v1';
const COLLECTION_NAME = 'car_models';
const BRAND_LOGOS_COLLECTION = 'brand_logos';
const LOGS_COLLECTION = 'sync_logs';

function parseJsonEnv(name) {
  const raw = process.env[name];
  if (!raw) throw new Error(`Missing required environment variable: ${name}`);
  return JSON.parse(raw);
}

async function fetchJson(url, timeoutMs = 8000) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(url, {
      signal: controller.signal,
      headers: {
        'User-Agent': 'InfoWireSync/1.0 (https://github.com/f4est/InfoWire)',
        Accept: 'application/vnd.api+json, application/json',
      },
    });
    if (!res.ok) return null;
    return await res.json();
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

async function fetchAllPages(firstPath) {
  const items = [];
  let page = 1;
  while (true) {
    const sep = firstPath.includes('?') ? '&' : '?';
    const json = await fetchJson(
      `${STARLINE_API}${firstPath}${sep}page[size]=50&page[number]=${page}`
    );
    const data = Array.isArray(json?.data) ? json.data : [];
    items.push(...data);
    if (!json?.links?.next || data.length === 0) break;
    page++;
  }
  return items;
}

async function saveStarlineAutoPhoto({
  imageRelPath,
  docId,
  mediaOutputDir,
  mediaCdnBase,
}) {
  if (!imageRelPath) return '';
  const fullUrl = imageRelPath.startsWith('http')
    ? imageRelPath
    : `https://can.starline.ru${imageRelPath}`;
  if (!mediaOutputDir || !mediaCdnBase) return fullUrl;

  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 6000);
    const res = await fetch(fullUrl, { signal: controller.signal });
    clearTimeout(timer);
    if (!res.ok) return fullUrl;
    const buf = Buffer.from(await res.arrayBuffer());
    const carsDir = path.join(mediaOutputDir, 'cars');
    await fs.mkdir(carsDir, { recursive: true });
    await sharp(buf)
      .rotate()
      .resize({
        width: 640,
        height: 480,
        fit: 'inside',
        withoutEnlargement: true,
      })
      .webp({ quality: 65 })
      .toFile(path.join(carsDir, `${docId}.webp`));
    return `${mediaCdnBase.replace(/\/+$/, '')}/cars/${docId}.webp`;
  } catch {
    return fullUrl;
  }
}

async function mapConcurrent(items, concurrency, fn) {
  const results = [];
  let index = 0;
  async function worker() {
    while (index < items.length) {
      const i = index++;
      results[i] = await fn(items[i], i);
    }
  }
  await Promise.all(
    Array.from({ length: Math.min(concurrency, items.length) }, worker)
  );
  return results;
}

async function main() {
  const startedAt = Date.now();
  const firebaseCreds = parseJsonEnv('FIREBASE_SERVICE_ACCOUNT_JSON');
  if (!admin.apps.length) {
    admin.initializeApp({ credential: admin.credential.cert(firebaseCreds) });
  }
  const db = admin.firestore();
  const nowTs = admin.firestore.FieldValue.serverTimestamp();
  const nowIso = new Date().toISOString();

  const mediaOutputDir = (process.env.MEDIA_OUTPUT_DIR || '').trim();
  const mediaCdnBase = (process.env.MEDIA_CDN_BASE || '').trim();
  const maxCars = Number(process.env.STARLINE_MAX_CARS || 0);

  let totalFetched = 0;
  let createdCount = 0;
  let enrichedCount = 0;

  try {
    console.log('Fetching StarLine brands...');
    const brands = await fetchAllPages('/brands');
    console.log(`Found ${brands.length} brands on StarLine.`);

    // Sync missing brand logos
    const existingLogosSnap = await db.collection(BRAND_LOGOS_COLLECTION).get();
    const existingLogos = new Set(existingLogosSnap.docs.map((d) => d.id));
    for (const b of brands) {
      const name = (b.attributes?.name || '').trim();
      const img = b.attributes?.image;
      const key = normalizeText(name);
      if (name && img && !existingLogos.has(key)) {
        const logoUrl = img.startsWith('http')
          ? img
          : `https://can.starline.ru${img}`;
        await db.collection(BRAND_LOGOS_COLLECTION).doc(key).set(
          { brand: name, photoUrl: logoUrl, updatedAt: nowTs },
          { merge: true }
        );
        existingLogos.add(key);
      }
    }

    // Collect cars across all brands
    const allCarStubs = [];
    await mapConcurrent(brands, 6, async (b) => {
      const brandName = (b.attributes?.name || '').trim();
      if (!brandName) return;
      const cars = await fetchAllPages(`/brands/${b.id}/cars`);
      for (const c of cars) {
        allCarStubs.push({ brandName, car: c });
      }
    });

    const targets = maxCars > 0 ? allCarStubs.slice(0, maxCars) : allCarStubs;
    totalFetched = targets.length;
    console.log(`Processing ${totalFetched} StarLine vehicles...`);

    const details = await mapConcurrent(targets, 8, async (item) => {
      const detail = await fetchJson(
        `${STARLINE_API}/cars/${item.car.id}?include=interfaces.group`
      );
      return { ...item, detail };
    });

    const CHUNK_SIZE = 350;
    for (let i = 0; i < details.length; i += CHUNK_SIZE) {
      const chunk = details.slice(i, i + CHUNK_SIZE);
      const recs = chunk.map((entry) => {
        const attrs = entry.car.attributes || {};
        const modelRaw = (attrs.name || '').trim();
        const bodyNum = (attrs.body_number || '').trim();
        const modelDisplay = bodyNum && !modelRaw.includes(bodyNum)
          ? `${modelRaw} ${bodyNum}`
          : modelRaw;
        const year = (attrs.period || '').replace(/\s*-\s*/g, '-').trim();
        const keyInfo = buildDocKeyAndId(entry.brandName, modelDisplay, year);
        return { ...entry, modelDisplay, year, keyInfo };
      });

      const docRefs = recs.map((r) =>
        db.collection(COLLECTION_NAME).doc(r.keyInfo.docId)
      );
      const existingSnaps = await db.getAll(...docRefs);
      const batch = db.batch();

      for (let idx = 0; idx < recs.length; idx++) {
        const rec = recs[idx];
        const snap = existingSnaps[idx];
        const existing = snap.exists ? snap.data() : null;
        const ref = docRefs[idx];

        const conn = extractStarlineConnections(rec.detail);
        const imageRel = rec.car.attributes?.image?.original || '';

        if (!snap.exists) {
          const autoPhotoUrl = await saveStarlineAutoPhoto({
            imageRelPath: imageRel,
            docId: rec.keyInfo.docId,
            mediaOutputDir,
            mediaCdnBase,
          });
          batch.set(ref, {
            docId: rec.keyInfo.docId,
            normalizedKey: rec.keyInfo.key,
            brand: rec.brandName,
            brandNormalized: rec.keyInfo.normBrand,
            model: rec.modelDisplay,
            modelNormalized: rec.keyInfo.normModel,
            modelRaw: rec.modelDisplay,
            year: rec.year,
            yearNormalized: rec.keyInfo.normYear,
            wires: {
              starter: parseFieldWithRaw(''),
              fuelPump: parseFieldWithRaw(''),
              ignition: parseFieldWithRaw(''),
              plus: parseFieldWithRaw(''),
              minus: parseFieldWithRaw(''),
            },
            canWires: {
              canH: parseFieldWithRaw(conn.canH, conn.canPhotoUrl),
              canL: parseFieldWithRaw(conn.canL, conn.canPhotoUrl),
              canPlus: parseFieldWithRaw(''),
              canMinus: parseFieldWithRaw(''),
            },
            side: parseFieldWithRaw(''),
            starlineSections: conn.starlineSections,
            photoUrl: '',
            photos: [],
            autoPhotoUrl,
            notes: '',
            isManuallyEdited: false,
            source: 'starline',
            createdAt: nowTs,
            updatedAt: nowTs,
          });
          createdCount++;
        } else {
          // Enrich only empty CAN / photo fields and update starlineSections
          const patch = {};
          let changed = false;
          const existingCanH = existing?.canWires?.canH?.raw || '';
          const existingCanL = existing?.canWires?.canL?.raw || '';
          const existingCanHPhoto = existing?.canWires?.canH?.photoUrl || '';
          const existingCanLPhoto = existing?.canWires?.canL?.photoUrl || '';
          if ((!existingCanH && conn.canH) || (!existingCanHPhoto && conn.canPhotoUrl)) {
            patch.canWires = {
              ...(existing?.canWires || {}),
              canH: parseFieldWithRaw(
                existingCanH || conn.canH,
                existingCanHPhoto || conn.canPhotoUrl
              ),
            };
            changed = true;
          }
          if ((!existingCanL && conn.canL) || (!existingCanLPhoto && conn.canPhotoUrl)) {
            patch.canWires = {
              ...(patch.canWires || existing?.canWires || {}),
              canL: parseFieldWithRaw(
                existingCanL || conn.canL,
                existingCanLPhoto || conn.canPhotoUrl
              ),
            };
            changed = true;
          }
          if (conn.starlineSections.length > 0) {
            patch.starlineSections = conn.starlineSections;
            changed = true;
          }
          const hasAnyPhoto =
            Boolean(existing?.photoUrl) ||
            (Array.isArray(existing?.photos) && existing.photos.length > 0) ||
            Boolean(existing?.autoPhotoUrl);
          if (!hasAnyPhoto && imageRel) {
            const autoUrl = await saveStarlineAutoPhoto({
              imageRelPath: imageRel,
              docId: rec.keyInfo.docId,
              mediaOutputDir,
              mediaCdnBase,
            });
            if (autoUrl) {
              patch.autoPhotoUrl = autoUrl;
              changed = true;
            }
          }
          if (changed) {
            patch.updatedAt = nowTs;
            batch.set(ref, patch, { merge: true });
            enrichedCount++;
          }
        }
      }

      await batch.commit();
    }

    const durationMs = Date.now() - startedAt;
    await db.collection(LOGS_COLLECTION).add({
      timestamp: nowTs,
      timestampIso: nowIso,
      status: 'success',
      source: 'starline',
      totalRows: totalFetched,
      upsertedCount: createdCount + enrichedCount,
      preservedManualCount: 0,
      durationMs,
      error: '',
    });

    console.log(
      `StarLine sync complete in ${durationMs}ms: ${createdCount} created, ${enrichedCount} enriched.`
    );
  } catch (err) {
    const durationMs = Date.now() - startedAt;
    console.error('StarLine sync failed:', err);
    await db
      .collection(LOGS_COLLECTION)
      .add({
        timestamp: nowTs,
        timestampIso: nowIso,
        status: 'error',
        source: 'starline',
        totalRows: totalFetched,
        upsertedCount: createdCount + enrichedCount,
        preservedManualCount: 0,
        durationMs,
        error: err?.message || String(err),
      })
      .catch(() => {});
    process.exitCode = 1;
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main();
}
