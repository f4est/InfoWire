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
import { exportCarsBundle } from './export_bundle.mjs';

const STARLINE_API = 'https://can.starline.ru/api/v1';
const COLLECTION_NAME = 'car_models';
const BRAND_LOGOS_COLLECTION = 'brand_logos';
const LOGS_COLLECTION = 'sync_logs';

function parseJsonEnv(name) {
  const raw = process.env[name];
  if (!raw) throw new Error(`Missing required environment variable: ${name}`);
  return JSON.parse(raw);
}

async function fetchJson(url, timeoutMs = 12000, retries = 3) {
  for (let attempt = 1; attempt <= retries; attempt++) {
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
      if (res.ok) {
        return await res.json();
      }
      if ((res.status === 429 || res.status >= 500) && attempt < retries) {
        await new Promise((r) => setTimeout(r, attempt * 700));
        continue;
      }
      return null;
    } catch {
      if (attempt < retries) {
        await new Promise((r) => setTimeout(r, attempt * 500));
        continue;
      }
      return null;
    } finally {
      clearTimeout(timer);
    }
  }
  return null;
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

    const details = await mapConcurrent(targets, 5, async (item) => {
      const detail = await fetchJson(
        `${STARLINE_API}/cars/${item.car.id}?include=interfaces.group`
      );
      return { ...item, detail };
    });

    // Preload existing cars once to match both exact docId and Sheet/manual cars with slightly different model/year strings
    const allExistingSnap = await db.collection(COLLECTION_NAME).get();
    const existingById = new Map();
    const sheetCarsByBrandModel = new Map();
    for (const d of allExistingSnap.docs) {
      const data = d.data();
      existingById.set(d.id, { ref: d.ref, data });
      if (data.source !== 'starline') {
        const bNorm = normalizeText(data.brand || '');
        const mNorm = normalizeText(data.model || '');
        if (bNorm && mNorm) {
          const bmKey = `${bNorm}|${mNorm}`;
          if (!sheetCarsByBrandModel.has(bmKey)) {
            sheetCarsByBrandModel.set(bmKey, []);
          }
          sheetCarsByBrandModel.get(bmKey).push({ ref: d.ref, data });
        }
      }
    }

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
        return { ...entry, modelRaw, modelDisplay, year, keyInfo };
      });

      const batch = db.batch();

      const applyEnrichmentToExisting = (targetRef, existing, conn, imageRel, docId) => {
        const patch = {};
        let changed = false;

        const mergeCanWire = (key, newRaw, newPhoto) => {
          const cur = existing?.canWires?.[key] || {};
          const curRaw = (cur.raw || '').trim();
          const curPhoto = (cur.photoUrl || '').trim();
          const isAutoStarline =
            existing?.source === 'starline' && existing?.isManuallyEdited !== true;
          const nextRaw = isAutoStarline ? newRaw || curRaw : curRaw || newRaw;
          const nextPhoto = isAutoStarline
            ? newPhoto || curPhoto
            : curPhoto || newPhoto;
          if (nextRaw !== curRaw || nextPhoto !== curPhoto) {
            patch.canWires = {
              ...(patch.canWires || existing?.canWires || {}),
              [key]: parseFieldWithRaw(nextRaw, nextPhoto),
            };
            changed = true;
          }
        };

        mergeCanWire('canH', conn.canH, conn.canHPhotoUrl);
        mergeCanWire('canL', conn.canL, conn.canLPhotoUrl);
        mergeCanWire('canPlus', conn.canPlus, conn.canPlusPhotoUrl);
        mergeCanWire('canMinus', conn.canMinus, conn.canMinusPhotoUrl);

        if (
          conn.starlineSections.length > 0 &&
          JSON.stringify(existing?.starlineSections || []) !==
            JSON.stringify(conn.starlineSections)
        ) {
          patch.starlineSections = conn.starlineSections;
          changed = true;
        }
        return { patch, changed, targetRef, existing, imageRel, docId };
      };

      for (let idx = 0; idx < recs.length; idx++) {
        const rec = recs[idx];
        const existingEntry = existingById.get(rec.keyInfo.docId);
        const ref = existingEntry?.ref || db.collection(COLLECTION_NAME).doc(rec.keyInfo.docId);
        const existing = existingEntry?.data || null;

        const conn = extractStarlineConnections(rec.detail);
        const imageRel = rec.car.attributes?.image?.original || '';

        if (!existing) {
          if (!rec.detail) continue;
          let autoPhotoUrl = await saveStarlineAutoPhoto({
            imageRelPath: imageRel,
            docId: rec.keyInfo.docId,
            mediaOutputDir,
            mediaCdnBase,
          });
          if (!autoPhotoUrl && conn.canPhotoUrl) {
            autoPhotoUrl = conn.canPhotoUrl;
          }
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
              canH: parseFieldWithRaw(conn.canH, conn.canHPhotoUrl),
              canL: parseFieldWithRaw(conn.canL, conn.canLPhotoUrl),
              canPlus: parseFieldWithRaw(conn.canPlus, conn.canPlusPhotoUrl),
              canMinus: parseFieldWithRaw(conn.canMinus, conn.canMinusPhotoUrl),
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
          const { patch, changed } = applyEnrichmentToExisting(
            ref,
            existing,
            conn,
            imageRel,
            rec.keyInfo.docId
          );
          let finalChanged = changed;
          const isStarlineCarCdn = (u) =>
            typeof u === 'string' && u.includes('/cars/starline_');
          const curPhotos = Array.isArray(existing?.photos)
            ? existing.photos
            : [];
          const leakedAutoUrl =
            [existing?.photoUrl, ...curPhotos].find(isStarlineCarCdn) || '';
          if (leakedAutoUrl) {
            const cleanedPhotos = curPhotos.filter((u) => !isStarlineCarCdn(u));
            patch.photos = cleanedPhotos;
            patch.photoUrl = isStarlineCarCdn(existing?.photoUrl)
              ? cleanedPhotos[0] || ''
              : existing?.photoUrl || '';
            if (!existing?.autoPhotoUrl) {
              patch.autoPhotoUrl = leakedAutoUrl;
            }
            finalChanged = true;
          }
          const hasAnyPhoto =
            Boolean(patch.photoUrl ?? existing?.photoUrl) ||
            (Array.isArray(patch.photos ?? existing?.photos) &&
              (patch.photos ?? existing?.photos).length > 0) ||
            Boolean(patch.autoPhotoUrl ?? existing?.autoPhotoUrl);
          if (!hasAnyPhoto) {
            let autoUrl = imageRel
              ? await saveStarlineAutoPhoto({
                  imageRelPath: imageRel,
                  docId: rec.keyInfo.docId,
                  mediaOutputDir,
                  mediaCdnBase,
                })
              : '';
            if (!autoUrl && conn.canPhotoUrl) autoUrl = conn.canPhotoUrl;
            if (autoUrl) {
              patch.autoPhotoUrl = autoUrl;
              finalChanged = true;
            }
          }
          if (finalChanged) {
            patch.updatedAt = nowTs;
            batch.set(ref, patch, { merge: true });
            enrichedCount++;
          }
        }

        // Also enrich Sheet/manual cars that share the same brand + base model name
        const baseKey = `${rec.keyInfo.normBrand}|${normalizeText(rec.modelRaw)}`;
        const sheetMatches = sheetCarsByBrandModel.get(baseKey) || [];
        for (const sm of sheetMatches) {
          if (sm.ref.id === rec.keyInfo.docId) continue;
          const alreadyHasStarline =
            Array.isArray(sm.data?.starlineSections) &&
            sm.data.starlineSections.length > 0;
          if (alreadyHasStarline) continue;
          const { patch, changed } = applyEnrichmentToExisting(
            sm.ref,
            sm.data,
            conn,
            imageRel,
            sm.ref.id
          );
          if (changed) {
            patch.updatedAt = nowTs;
            batch.set(sm.ref, patch, { merge: true });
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
    await exportCarsBundle(db, mediaOutputDir);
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
