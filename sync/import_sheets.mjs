import fs from 'node:fs/promises';
import path from 'node:path';
import admin from 'firebase-admin';
import { google } from 'googleapis';
import sharp from 'sharp';
import { processMediaCleanupQueue } from './cloudinary_cleanup.mjs';
import { exportCarsBundle, exportSheetPreview } from './export_bundle.mjs';
import {
  normalizeText,
  parseFieldWithRaw,
  parseSheetRows,
} from './parser.mjs';

const DEFAULT_SHEET_ID = '1jLMBTDSfWqem3b1jXc0EQZnjwGkroBJp9j3HPztCTNc';
const COLLECTION_NAME = 'car_models';
const LOGS_COLLECTION = 'sync_logs';
const MAX_AUTO_PHOTO_LOOKUPS_PER_RUN = 40;

async function queryWikipediaThumb(lang, searchQuery) {
  const url =
    `https://${lang}.wikipedia.org/w/api.php?action=query` +
    `&generator=search&gsrsearch=${encodeURIComponent(searchQuery)}&gsrlimit=2` +
    `&prop=pageimages&pithumbsize=800&format=json&origin=*`;
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 4000);
    const res = await fetch(url, {
      signal: controller.signal,
      headers: { 'User-Agent': 'InfoWireSync/1.0 (https://github.com/f4est/InfoWire)' },
    });
    clearTimeout(timer);
    if (!res.ok) return '';
    const json = await res.json();
    const pages = json?.query?.pages ? Object.values(json.query.pages) : [];
    pages.sort((a, b) => (a.index ?? 99) - (b.index ?? 99));
    for (const p of pages) {
      const src = p?.thumbnail?.source || '';
      if (
        src &&
        /\.(jpe?g|png|webp)(\?|$)/i.test(src) &&
        !/flag|logo|icon|map|coat_of_arms/i.test(src)
      ) {
        return src;
      }
    }
  } catch {
    // Best-effort auto-photo lookup; ignore network timeouts
  }
  return '';
}

async function resolveAutoCarPhoto(brand, model, year, cache) {
  const b = (brand || '').trim();
  const m = (model || '').trim();
  if (!b || !m) return '';
  const yearMatch = (year || '').match(/(19|20)\d{2}/);
  const y = yearMatch ? yearMatch[0] : '';
  const cacheKey = `${b.toLowerCase()}|${m.toLowerCase()}|${y}`;
  if (cache.has(cacheKey)) return cache.get(cacheKey);

  let url = '';
  if (y) {
    url = await queryWikipediaThumb('en', `${b} ${m} ${y} car`);
  }
  if (!url) {
    url = await queryWikipediaThumb('en', `${b} ${m}`);
  }
  if (!url) {
    url = await queryWikipediaThumb('ru', `${b} ${m}`);
  }
  cache.set(cacheKey, url);
  return url;
}

async function downloadAndSaveWebp({
  sourceUrl,
  docId,
  mediaOutputDir,
  mediaCdnBase,
}) {
  if (!sourceUrl || !mediaOutputDir || !mediaCdnBase) return sourceUrl;
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 6000);
    const res = await fetch(sourceUrl, {
      signal: controller.signal,
      headers: {
        'User-Agent': 'InfoWireSync/1.0 (https://github.com/f4est/InfoWire)',
      },
    });
    clearTimeout(timer);
    if (!res.ok) return '';
    const buf = Buffer.from(await res.arrayBuffer());
    const carsDir = path.join(mediaOutputDir, 'cars');
    await fs.mkdir(carsDir, { recursive: true });
    const outPath = path.join(carsDir, `${docId}.webp`);
    await sharp(buf)
      .rotate()
      .resize({
        width: 640,
        height: 480,
        fit: 'inside',
        withoutEnlargement: true,
      })
      .webp({ quality: 65 })
      .toFile(outPath);
    const cleanBase = mediaCdnBase.replace(/\/+$/, '');
    return `${cleanBase}/cars/${docId}.webp`;
  } catch {
    return '';
  }
}

function parseJsonEnv(name) {
  const raw = process.env[name];
  if (!raw) {
    throw new Error(`Missing required environment variable: ${name}`);
  }
  try {
    return JSON.parse(raw);
  } catch (err) {
    throw new Error(`Invalid JSON in ${name}: ${err.message}`);
  }
}

async function fetchSheetValues(serviceAccount, sheetId, range) {
  const auth = new google.auth.GoogleAuth({
    credentials: {
      client_email: serviceAccount.client_email,
      private_key: serviceAccount.private_key,
    },
    scopes: ['https://www.googleapis.com/auth/spreadsheets.readonly'],
  });

  const sheets = google.sheets({ version: 'v4', auth });

  // If no explicit range is provided, read the first sheet tab automatically
  let targetRange = range;
  if (!targetRange) {
    const meta = await sheets.spreadsheets.get({
      spreadsheetId: sheetId,
      fields: 'sheets.properties.title',
    });
    const firstTitle = meta.data.sheets?.[0]?.properties?.title;
    if (!firstTitle) {
      throw new Error('Spreadsheet has no sheets');
    }
    targetRange = `'${firstTitle.replace(/'/g, "''")}'!A1:Z5000`;
  }

  const res = await sheets.spreadsheets.values.get({
    spreadsheetId: sheetId,
    range: targetRange,
  });

  return res.data.values || [];
}

async function syncTrackersTabIfPresent(serviceAccount, sheetId, db, nowTs) {
  try {
    const auth = new google.auth.GoogleAuth({
      credentials: {
        client_email: serviceAccount.client_email,
        private_key: serviceAccount.private_key,
      },
      scopes: ['https://www.googleapis.com/auth/spreadsheets.readonly'],
    });
    const sheets = google.sheets({ version: 'v4', auth });
    const meta = await sheets.spreadsheets.get({
      spreadsheetId: sheetId,
      fields: 'sheets.properties.title',
    });
    const trackerSheet = (meta.data.sheets || []).find((s) => {
      const t = normalizeText(s.properties?.title || '');
      return t === 'трекеры' || t === 'trackers' || t.includes('трекер');
    });
    const title = trackerSheet?.properties?.title;
    if (!title) return;

    const res = await sheets.spreadsheets.values.get({
      spreadsheetId: sheetId,
      range: `'${title.replace(/'/g, "''")}'!A1:Z1000`,
    });
    const rows = res.data.values || [];
    if (rows.length < 2) return;

    const header = rows[0].map((c) => normalizeText(c));
    const colOf = (keys) => header.findIndex((h) => keys.some((k) => h.includes(k)));
    const cModel = colOf(['модел', 'трекер', 'назван', 'model', 'title']);
    const cPlus = colOf(['плюс', 'plus', '+']);
    const cMinus = colOf(['минус', 'minus', 'gnd', '-']);
    const cIgn = colOf(['ign', 'зажиг']);
    const cOut = colOf(['out', 'выход', 'блок']);
    const cDesc = colOf(['описан', 'инструкц', 'замет', 'sms', 'desc']);
    if (cModel < 0) return;

    const existingSnap = await db.collection('tracker_guides').get();
    const existingById = new Map(existingSnap.docs.map((d) => [d.id, d.data()]));

    const batch = db.batch();
    let count = 0;
    for (let i = 1; i < rows.length; i++) {
      const r = rows[i] || [];
      const name = String(r[cModel] || '').trim();
      if (!name) continue;
      const id = `trk_${normalizeText(name).replace(/[^a-zа-я0-9]+/gi, '_')}`;
      const cur = existingById.get(id) || {};
      const mergeWire = (key, idx) => {
        const raw = idx >= 0 ? String(r[idx] || '').trim() : '';
        const old = cur.wires?.[key] || {};
        if (!raw && old.raw) return old;
        return parseFieldWithRaw(raw, old.photoUrl || '');
      };
      const payload = {
        id,
        title: name,
        description: cDesc >= 0 ? String(r[cDesc] || '').trim() : (cur.description || ''),
        wires: {
          plus: mergeWire('plus', cPlus),
          minus: mergeWire('minus', cMinus),
          ign: mergeWire('ign', cIgn),
          out: mergeWire('out', cOut),
        },
        photos: Array.isArray(cur.photos) ? cur.photos : [],
        updatedAt: nowTs,
      };
      batch.set(db.collection('tracker_guides').doc(id), payload, { merge: true });
      count++;
    }
    if (count > 0) {
      await batch.commit();
      console.log(`Synced ${count} trackers from sheet tab "${title}".`);
    }
  } catch (err) {
    console.warn('Trackers tab sync skipped:', err?.message || err);
  }
}

async function main() {
  const startedAt = Date.now();
  const sheetId = process.env.GOOGLE_SHEET_ID || DEFAULT_SHEET_ID;
  const sheetRange = process.env.GOOGLE_SHEET_RANGE || '';

  const firebaseCreds = parseJsonEnv('FIREBASE_SERVICE_ACCOUNT_JSON');
  const googleCreds = process.env.GOOGLE_SERVICE_ACCOUNT_JSON
    ? parseJsonEnv('GOOGLE_SERVICE_ACCOUNT_JSON')
    : firebaseCreds;

  if (!admin.apps.length) {
    admin.initializeApp({
      credential: admin.credential.cert(firebaseCreds),
    });
  }

  const db = admin.firestore();
  const nowTs = admin.firestore.FieldValue.serverTimestamp();
  const nowIso = new Date().toISOString();

  let totalRows = 0;
  let upsertedCount = 0;
  let preservedManualCount = 0;

  try {
    console.log(`Fetching Google Sheet ${sheetId}...`);
    const cfgSnap = await db
      .collection('app_settings')
      .doc('sheet_import_config')
      .get();
    const importCfg = cfgSnap.exists ? cfgSnap.data() || {} : {};
    const fieldEnabled = {
      starter: importCfg.importStarter !== false,
      fuelPump: importCfg.importFuelPump !== false,
      ignition: importCfg.importIgnition !== false,
      plus: importCfg.importPlus !== false,
      minus: importCfg.importMinus !== false,
    };
    const importSide = importCfg.importSide !== false;
    const onlyFillEmpty = importCfg.onlyFillEmpty === true;
    const ignoredBrands = new Set(
      (Array.isArray(importCfg.ignoredBrands) ? importCfg.ignoredBrands : [])
        .map((s) => String(s).trim().toLowerCase())
        .filter(Boolean)
    );
    const ignoredModels = (
      Array.isArray(importCfg.ignoredModels) ? importCfg.ignoredModels : []
    )
      .map((s) => String(s).trim().toLowerCase())
      .filter(Boolean);
    const ignoredDocIds = new Set(
      (Array.isArray(importCfg.ignoredDocIds) ? importCfg.ignoredDocIds : [])
        .map((s) => String(s).trim())
        .filter(Boolean)
    );

    const rows = await fetchSheetValues(googleCreds, sheetId, sheetRange);
    const allParsed = parseSheetRows(rows);
    const records = allParsed.filter((r) => {
      if (ignoredDocIds.has(r.docId)) return false;
      if (ignoredBrands.has(r.brandNormalized)) return false;
      if (
        ignoredModels.some(
          (m) => r.modelNormalized === m || r.modelNormalized.includes(m)
        )
      ) {
        return false;
      }
      return true;
    });
    totalRows = records.length;
    console.log(
      `Parsed ${allParsed.length} rows, ${totalRows} after import filters.`
    );

    // Deduplicate within the same sheet run by docId (last row wins if duplicate exists in sheet)
    const dedupedMap = new Map();
    for (const rec of records) {
      dedupedMap.set(rec.docId, rec);
    }
    const uniqueRecords = Array.from(dedupedMap.values());
    const mediaOutputDir = (process.env.MEDIA_OUTPUT_DIR || '').trim();
    const mediaCdnBase = (process.env.MEDIA_CDN_BASE || '').trim();
    const autoPhotoCache = new Map();
    let autoPhotoLookups = 0;

    // Process in chunks of 400 (Firestore batch limit is 500)
    const CHUNK_SIZE = 400;
    for (let i = 0; i < uniqueRecords.length; i += CHUNK_SIZE) {
      const chunk = uniqueRecords.slice(i, i + CHUNK_SIZE);
      const docRefs = chunk.map((r) => db.collection(COLLECTION_NAME).doc(r.docId));
      const existingSnaps = await db.getAll(...docRefs);

      const batch = db.batch();

      for (let idx = 0; idx < chunk.length; idx++) {
        const rec = chunk[idx];
        const snap = existingSnaps[idx];
        const existingData = snap.exists ? snap.data() : null;
        const ref = docRefs[idx];

        const hasUserPhoto =
          Boolean(existingData?.photoUrl) ||
          (Array.isArray(existingData?.photos) && existingData.photos.length > 0);
        let autoPhotoUrl = existingData?.autoPhotoUrl || '';
        const needsMediaMigration =
          Boolean(mediaOutputDir && mediaCdnBase) &&
          (autoPhotoUrl.includes('wikipedia.org') ||
            autoPhotoUrl.includes('wikimedia.org'));

        if (
          !hasUserPhoto &&
          (!autoPhotoUrl || needsMediaMigration) &&
          autoPhotoLookups < MAX_AUTO_PHOTO_LOOKUPS_PER_RUN
        ) {
          autoPhotoLookups++;
          const sourceUrl =
            autoPhotoUrl ||
            (await resolveAutoCarPhoto(
              rec.brand,
              rec.model,
              rec.year,
              autoPhotoCache
            ));
          if (sourceUrl) {
            if (mediaOutputDir && mediaCdnBase) {
              const cdnUrl = await downloadAndSaveWebp({
                sourceUrl,
                docId: rec.docId,
                mediaOutputDir,
                mediaCdnBase,
              });
              if (cdnUrl) autoPhotoUrl = cdnUrl;
            } else {
              autoPhotoUrl = sourceUrl;
            }
          }
        }

        // Never overwrite photoUrl, notes, or manual edits
        if (existingData?.isManuallyEdited === true) {
          preservedManualCount++;
          const manualPatch = {
            sheetSnapshot: {
              brand: rec.brand,
              model: rec.model,
              year: rec.year,
              wires: rec.wires,
              side: rec.side,
              syncedAtIso: nowIso,
            },
            lastSheetSyncAt: nowTs,
          };
          if (autoPhotoUrl && autoPhotoUrl !== existingData?.autoPhotoUrl) {
            manualPatch.autoPhotoUrl = autoPhotoUrl;
          }
          batch.set(ref, manualPatch, { merge: true });
          continue;
        }

        // Respect admin sheet import config & preserve per-wire photoUrl
        const mergedWires = {};
        for (const [wKey, wVal] of Object.entries(rec.wires)) {
          const existingWire = existingData?.wires?.[wKey];
          const existingRaw = (existingWire?.raw || '').trim();
          const existingWirePhoto = (existingWire?.photoUrl || '').trim();
          const enabled = fieldEnabled[wKey] !== false;
          if (!enabled) {
            mergedWires[wKey] = existingWire || {
              raw: '',
              normalized: '',
              variants: [],
              photoUrl: '',
            };
          } else if (onlyFillEmpty && existingRaw) {
            mergedWires[wKey] = existingWire;
          } else {
            mergedWires[wKey] = existingWirePhoto
              ? { ...wVal, photoUrl: existingWirePhoto }
              : wVal;
          }
        }

        const existingSide = existingData?.side;
        const existingSideRaw = (existingSide?.raw || '').trim();
        const mergedSide = !importSide
          ? existingSide || { raw: '', normalized: '', variants: [] }
          : onlyFillEmpty && existingSideRaw
            ? existingSide
            : rec.side;

        const wireChanged = Object.keys(mergedWires).some(
          (k) =>
            (mergedWires[k]?.raw || '') !==
            (existingData?.wires?.[k]?.raw || '')
        );
        const sideChanged =
          (mergedSide?.raw || '') !== (existingData?.side?.raw || '');
        const metaChanged =
          !snap.exists ||
          rec.brand !== (existingData?.brand || '') ||
          rec.model !== (existingData?.model || '') ||
          rec.year !== (existingData?.year || '') ||
          (autoPhotoUrl && autoPhotoUrl !== (existingData?.autoPhotoUrl || ''));

        if (!wireChanged && !sideChanged && !metaChanged) {
          continue;
        }

        const payload = {
          docId: rec.docId,
          normalizedKey: rec.normalizedKey,
          brand: rec.brand,
          brandNormalized: rec.brandNormalized,
          model: rec.model,
          modelNormalized: rec.modelNormalized,
          modelRaw: rec.modelRaw,
          year: rec.year,
          yearNormalized: rec.yearNormalized,
          wires: mergedWires,
          side: mergedSide,
          source: 'google_sheet',
          lastSheetSyncAt: nowTs,
          updatedAt: nowTs,
        };

        if (autoPhotoUrl) {
          payload.autoPhotoUrl = autoPhotoUrl;
        }

        if (!snap.exists) {
          payload.createdAt = nowTs;
          payload.photoUrl = '';
          payload.photos = [];
          payload.notes = '';
          payload.isManuallyEdited = false;
        }

        batch.set(ref, payload, { merge: true });
        upsertedCount++;
      }

      await batch.commit();
    }

    const durationMs = Date.now() - startedAt;
    await db.collection(LOGS_COLLECTION).add({
      timestamp: nowTs,
      timestampIso: nowIso,
      status: 'success',
      totalRows,
      uniqueRecords: uniqueRecords.length,
      upsertedCount,
      preservedManualCount,
      durationMs,
      error: '',
    });

    console.log(
      `Sync complete in ${durationMs}ms: ${upsertedCount} upserted, ${preservedManualCount} manual preserved.`
    );

    await exportSheetPreview(mediaOutputDir, allParsed);
    await syncTrackersTabIfPresent(googleCreds, sheetId, db, nowTs);
    await exportCarsBundle(db, mediaOutputDir);
    await processMediaCleanupQueue(db);
  } catch (err) {
    const durationMs = Date.now() - startedAt;
    console.error('Sync failed:', err);
    try {
      await db.collection(LOGS_COLLECTION).add({
        timestamp: nowTs,
        timestampIso: nowIso,
        status: 'error',
        totalRows,
        upsertedCount,
        preservedManualCount,
        durationMs,
        error: err?.message || String(err),
      });
    } catch (logErr) {
      console.error('Failed to write error log to Firestore:', logErr);
    }
    process.exitCode = 1;
  }
}

main();
