import fs from 'node:fs/promises';
import path from 'node:path';

function serializeTimestamps(obj) {
  if (obj === null || obj === undefined) return obj;
  if (typeof obj.toMillis === 'function') return obj.toMillis();
  if (Array.isArray(obj)) return obj.map(serializeTimestamps);
  if (typeof obj === 'object') {
    const out = {};
    for (const [k, v] of Object.entries(obj)) {
      out[k] = serializeTimestamps(v);
    }
    return out;
  }
  return obj;
}

/**
 * Exports a static JSON snapshot of car_models, tracker_guides, and brand_logos
 * into MEDIA_OUTPUT_DIR (served via free jsDelivr CDN). New clients download this
 * once with 0 Firestore reads and only query Firestore for incremental deltas.
 */
export async function exportCarsBundle(db, mediaOutputDir) {
  if (!mediaOutputDir) return;
  try {
    const [carsSnap, trackersSnap, logosSnap] = await Promise.all([
      db.collection('car_models').get(),
      db.collection('tracker_guides').get(),
      db.collection('brand_logos').get(),
    ]);

    const models = carsSnap.docs.map((d) => ({
      docId: d.id,
      ...serializeTimestamps(d.data()),
    }));
    const trackers = trackersSnap.docs.map((d) => ({
      id: d.id,
      ...serializeTimestamps(d.data()),
    }));
    const brandLogos = {};
    for (const d of logosSnap.docs) {
      const url = (d.data()?.photoUrl || '').toString().trim();
      if (url) brandLogos[d.id] = url;
    }

    await fs.mkdir(mediaOutputDir, { recursive: true });
    await fs.writeFile(
      path.join(mediaOutputDir, 'cars_bundle.json'),
      JSON.stringify({
        generatedAtMillis: Date.now(),
        models,
        trackers,
        brandLogos,
      })
    );
    console.log(`Exported cars_bundle.json (${models.length} cars).`);
  } catch (err) {
    console.warn('Bundle export warning:', err?.message || err);
  }
}

export async function exportSheetPreview(mediaOutputDir, records) {
  if (!mediaOutputDir || !Array.isArray(records)) return;
  try {
    await fs.mkdir(mediaOutputDir, { recursive: true });
    await fs.writeFile(
      path.join(mediaOutputDir, 'sheet_preview.json'),
      JSON.stringify({
        generatedAtMillis: Date.now(),
        rows: records.map((r) => ({
          docId: r.docId,
          brand: r.brand,
          model: r.model,
          year: r.year,
          starter: r.wires?.starter?.raw || '',
          fuelPump: r.wires?.fuelPump?.raw || '',
          ignition: r.wires?.ignition?.raw || '',
          plus: r.wires?.plus?.raw || '',
          minus: r.wires?.minus?.raw || '',
          side: r.side?.raw || '',
        })),
      })
    );
    console.log(`Exported sheet_preview.json (${records.length} rows).`);
  } catch (err) {
    console.warn('Sheet preview export warning:', err?.message || err);
  }
}
