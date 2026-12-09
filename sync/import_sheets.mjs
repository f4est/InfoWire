import admin from 'firebase-admin';
import { google } from 'googleapis';
import { parseSheetRows } from './parser.mjs';

const DEFAULT_SHEET_ID = '1jLMBTDSfWqem3b1jXc0EQZnjwGkroBJp9j3HPztCTNc';
const COLLECTION_NAME = 'car_models';
const LOGS_COLLECTION = 'sync_logs';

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
    const rows = await fetchSheetValues(googleCreds, sheetId, sheetRange);
    const records = parseSheetRows(rows);
    totalRows = records.length;
    console.log(`Parsed ${totalRows} valid model rows.`);

    // Deduplicate within the same sheet run by docId (last row wins if duplicate exists in sheet)
    const dedupedMap = new Map();
    for (const rec of records) {
      dedupedMap.set(rec.docId, rec);
    }
    const uniqueRecords = Array.from(dedupedMap.values());

    // Process in chunks of 400 (Firestore batch limit is 500)
    const CHUNK_SIZE = 400;
    for (let i = 0; i < uniqueRecords.length; i += CHUNK_SIZE) {
      const chunk = uniqueRecords.slice(i, i + CHUNK_SIZE);
      const docRefs = chunk.map((r) => db.collection(COLLECTION_NAME).doc(r.docId));
      const existingSnaps = await db.getAll(...docRefs);

      const batch = db.batch();

      chunk.forEach((rec, idx) => {
        const snap = existingSnaps[idx];
        const existingData = snap.exists ? snap.data() : null;
        const ref = docRefs[idx];

        // Never overwrite photoUrl, notes, or manual edits
        if (existingData?.isManuallyEdited === true) {
          preservedManualCount++;
          batch.set(
            ref,
            {
              sheetSnapshot: {
                brand: rec.brand,
                model: rec.model,
                year: rec.year,
                wires: rec.wires,
                side: rec.side,
                syncedAtIso: nowIso,
              },
              lastSheetSyncAt: nowTs,
            },
            { merge: true }
          );
          return;
        }

        // Preserve per-wire photoUrl if previously uploaded in the app
        const mergedWires = {};
        for (const [wKey, wVal] of Object.entries(rec.wires)) {
          const existingWirePhoto = existingData?.wires?.[wKey]?.photoUrl || '';
          mergedWires[wKey] = existingWirePhoto
            ? { ...wVal, photoUrl: existingWirePhoto }
            : wVal;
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
          side: rec.side,
          source: 'google_sheet',
          lastSheetSyncAt: nowTs,
          updatedAt: nowTs,
        };

        if (!snap.exists) {
          payload.createdAt = nowTs;
          payload.photoUrl = '';
          payload.photos = [];
          payload.notes = '';
          payload.isManuallyEdited = false;
        }

        batch.set(ref, payload, { merge: true });
        upsertedCount++;
      });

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
