import crypto from 'node:crypto';

/**
 * Normalizes a string: trims, lowercases, replaces ё -> е,
 * unifies dashes to '-', and collapses whitespace.
 */
export function normalizeText(value) {
  if (value === null || value === undefined) return '';
  return String(value)
    .trim()
    .toLowerCase()
    .replace(/ё/g, 'е')
    .replace(/[–—−]/g, '-')
    .replace(/\s+/g, ' ');
}

/**
 * Extracts a year or year range from a model string.
 * Examples:
 *  - "Camry 2010-2017" -> { model: "Camry", year: "2010-2017" }
 *  - "Corolla от 2019 -" -> { model: "Corolla", year: "от 2019 -" }
 *  - "RAV4 2025" -> { model: "RAV4", year: "2025" }
 *  - "Prius" -> { model: "Prius", year: "" }
 */
export function extractModelAndYear(rawModel) {
  const cleaned = String(rawModel ?? '').trim().replace(/[–—−]/g, '-').replace(/\s+/g, ' ');
  if (!cleaned) return { model: '', year: '' };

  // Match patterns like: "от 2019 -", "от 2019", "до 2018", "2010-2017", "2010 - 2017", "2019+", "2025"
  const patterns = [
    /(?:^|\s)((?:от|с|до)\s*(?:19|20)\d{2}\s*-?)(?=\s|$|[),])/i,
    /(?:^|\s)((?:19|20)\d{2}\s*-\s*(?:(?:19|20)\d{2}|н\.?в\.?)?)(?=\s|$|[),])/i,
    /(?:^|\s)((?:19|20)\d{2}\+?)(?=\s|$|[),])/i,
  ];

  for (const regex of patterns) {
    const match = cleaned.match(regex);
    if (match) {
      const yearRaw = match[1].trim().replace(/\s*-\s*/g, '-').replace(/\s+/g, ' ');
      const modelWithoutYear = cleaned
        .replace(match[0], ' ')
        .replace(/\(\s*\)/g, '')
        .replace(/\s+/g, ' ')
        .trim();
      return {
        model: modelWithoutYear || cleaned,
        year: yearRaw,
      };
    }
  }

  return { model: cleaned, year: '' };
}

/**
 * Builds a normalized composite key and deterministic SHA-256 docId (32 hex chars).
 */
export function buildDocKeyAndId(brand, model, year) {
  const normBrand = normalizeText(brand);
  const normModel = normalizeText(model);
  const normYear = normalizeText(year);
  const key = `${normBrand}|${normModel}|${normYear}`;
  const docId = crypto.createHash('sha256').update(key, 'utf8').digest('hex').slice(0, 32);
  return { key, docId, normBrand, normModel, normYear };
}

/**
 * Splits a wire or side cell into normalized variants while keeping raw text.
 */
export function parseFieldWithRaw(rawValue) {
  const raw = String(rawValue ?? '').trim();
  if (!raw) {
    return { raw: '', normalized: '', variants: [] };
  }
  const normalized = normalizeText(raw);
  const variants = normalized
    .split(/(?:\s*[,;/]\s*|\s+или\s+)/i)
    .map((v) => v.trim())
    .filter(Boolean);

  return {
    raw,
    normalized,
    variants: Array.from(new Set(variants)),
  };
}

/**
 * Maps Russian/flexible sheet headers to canonical field names.
 */
export function mapHeaderIndices(headers) {
  const normHeaders = headers.map((h) => normalizeText(h));
  const findCol = (candidates) =>
    normHeaders.findIndex((h) => candidates.some((c) => h === c || h.includes(c)));

  return {
    brand: findCol(['машина', 'марка', 'brand']),
    model: findCol(['модель', 'model']),
    starter: findCol(['стартер', 'starter']),
    fuelPump: findCol(['бензонасос', 'насос', 'fuel']),
    ignition: findCol(['зажигание', 'зажигания', 'ignition']),
    plus: findCol(['плюс', 'plus', '+12']),
    minus: findCol(['минус', 'масса', 'minus']),
    side: findCol(['сторона', 'место', 'порог', 'side']),
  };
}

/**
 * Parses raw 2D sheet rows (auto-detecting header row within first 15 rows) with fill-down on brand.
 */
export function parseSheetRows(rows) {
  if (!Array.isArray(rows) || rows.length < 2) {
    throw new Error(
      `Sheet returned too few rows (${rows?.length ?? 0}). First rows: ${JSON.stringify((rows || []).slice(0, 3))}`
    );
  }

  let headerRowIndex = -1;
  let cols = null;
  const maxScan = Math.min(rows.length, 15);
  for (let r = 0; r < maxScan; r++) {
    const candidate = mapHeaderIndices(rows[r] || []);
    if (candidate.brand !== -1 && candidate.model !== -1) {
      headerRowIndex = r;
      cols = candidate;
      break;
    }
  }

  if (headerRowIndex === -1 || !cols) {
    throw new Error(
      `Required columns not found in first ${maxScan} rows. Sample rows: ${JSON.stringify(rows.slice(0, 5))}`
    );
  }

  const records = [];
  let currentBrand = '';

  for (let i = headerRowIndex + 1; i < rows.length; i++) {
    const row = rows[i] || [];
    const rawBrandCell = String(row[cols.brand] ?? '').trim();
    if (rawBrandCell) {
      currentBrand = rawBrandCell;
    }

    const rawModelCell = String(row[cols.model] ?? '').trim();
    // Skip completely empty rows or header-like separator rows without a model
    if (!currentBrand || !rawModelCell) {
      continue;
    }

    const { model, year } = extractModelAndYear(rawModelCell);
    const { key, docId, normBrand, normModel, normYear } = buildDocKeyAndId(
      currentBrand,
      model,
      year
    );

    const starter = parseFieldWithRaw(cols.starter >= 0 ? row[cols.starter] : '');
    const fuelPump = parseFieldWithRaw(cols.fuelPump >= 0 ? row[cols.fuelPump] : '');
    const ignition = parseFieldWithRaw(cols.ignition >= 0 ? row[cols.ignition] : '');
    const plus = parseFieldWithRaw(cols.plus >= 0 ? row[cols.plus] : '');
    const minus = parseFieldWithRaw(cols.minus >= 0 ? row[cols.minus] : '');
    const side = parseFieldWithRaw(cols.side >= 0 ? row[cols.side] : '');

    records.push({
      docId,
      normalizedKey: key,
      brand: currentBrand,
      brandNormalized: normBrand,
      model,
      modelNormalized: normModel,
      modelRaw: rawModelCell,
      year,
      yearNormalized: normYear,
      wires: {
        starter,
        fuelPump,
        ignition,
        plus,
        minus,
      },
      side,
      rowNumber: i + 1,
    });
  }

  return records;
}

export function extractStarlineConnections(detailJson) {
  const included = Array.isArray(detailJson?.included) ? detailJson.included : [];
  const rawInterfaces = included.filter((i) => i.type === 'car_interfaces');

  // Keep natural section order for starlineSections, but process CAN-A first for CAN wire extraction
  const orderedForCan = [...rawInterfaces].sort((a, b) => {
    const aName = (a.attributes?.name || '').toLowerCase();
    const bName = (b.attributes?.name || '').toLowerCase();
    const score = (n) => (n.includes('can-a') ? 0 : n.includes('can') ? 1 : 2);
    return score(aName) - score(bName);
  });

  let canH = '';
  let canL = '';
  let canPlus = '';
  let canMinus = '';
  let canPhotoUrl = '';
  let canHPhotoUrl = '';
  let canLPhotoUrl = '';
  let canPlusPhotoUrl = '';
  let canMinusPhotoUrl = '';

  for (const iface of orderedForCan) {
    const points = Array.isArray(iface.attributes?.connection_points)
      ? iface.attributes.connection_points
      : [];
    for (const pt of points) {
      const wires = Array.isArray(pt.wires) ? pt.wires : [];
      const rawPhotos = Array.isArray(pt.photos) ? pt.photos : [];
      const photos = rawPhotos
        .map((p) => {
          const url = (p?.original || p?.thumb || '').toString().trim();
          if (!url) return '';
          return url.startsWith('http') ? url : `https://can.starline.ru${url}`;
        })
        .filter(Boolean);

      const pickWirePhoto = (wIdx) => {
        if (photos.length === 0) return '';
        if (photos.length > 1 + wIdx) return photos[1 + wIdx];
        if (photos.length > 1) return photos[1];
        return photos[0];
      };

      for (let wIdx = 0; wIdx < wires.length; wIdx++) {
        const w = wires[wIdx];
        const wName = normalizeText((w.name || '').trim());
        const wDesc = (w.description || '').trim();
        if (!wDesc) continue;

        if (!canH && (wName.includes('can-h') || wName === 'can h')) {
          canH = wDesc;
          if (!canPhotoUrl && photos.length > 0) canPhotoUrl = photos[0];
          if (!canHPhotoUrl) canHPhotoUrl = pickWirePhoto(wIdx);
        } else if (!canL && (wName.includes('can-l') || wName === 'can l')) {
          canL = wDesc;
          if (!canPhotoUrl && photos.length > 0) canPhotoUrl = photos[0];
          if (!canLPhotoUrl) canLPhotoUrl = pickWirePhoto(wIdx);
        } else if (
          !canPlus &&
          (wName.includes('питание +') ||
            wName.includes('питание (+') ||
            wName.includes('+12') ||
            wName === 'can+' ||
            wName === 'can +' ||
            wName === 'плюс (+)')
        ) {
          canPlus = wDesc;
          if (!canPlusPhotoUrl) canPlusPhotoUrl = pickWirePhoto(wIdx);
        } else if (
          !canMinus &&
          (wName.includes('масса') ||
            wName.includes('минус') ||
            wName.includes('питание (-') ||
            wName === 'can-' ||
            wName === 'can -' ||
            wName === 'gnd')
        ) {
          canMinus = wDesc;
          if (!canMinusPhotoUrl) canMinusPhotoUrl = pickWirePhoto(wIdx);
        }
      }
    }
  }

  const starlineSections = [];
  for (const iface of rawInterfaces) {
    const ifaceName = (iface.attributes?.name || '').trim();
    const points = Array.isArray(iface.attributes?.connection_points)
      ? iface.attributes.connection_points
      : [];

    const parsedPoints = [];
    for (const pt of points) {
      const desc = (pt.description || '').trim();
      const commentary = (pt.commentary || '').trim();
      const wires = Array.isArray(pt.wires) ? pt.wires : [];
      const rawPhotos = Array.isArray(pt.photos) ? pt.photos : [];
      const photos = rawPhotos
        .map((p) => {
          const url = (p?.original || p?.thumb || '').toString().trim();
          if (!url) return '';
          return url.startsWith('http') ? url : `https://can.starline.ru${url}`;
        })
        .filter(Boolean);

      const parsedWires = [];
      for (const w of wires) {
        const wRawName = (w.name || '').trim();
        const wDesc = (w.description || '').trim();
        if (!wDesc) continue;
        parsedWires.push({
          name: wRawName,
          description: wDesc,
          primaryColor: (w.primary_color || '').toString().trim(),
          secondaryColor: (w.secondary_color || '').toString().trim(),
        });
      }

      if (desc || commentary || parsedWires.length > 0 || photos.length > 0) {
        parsedPoints.push({
          description: desc,
          commentary,
          wires: parsedWires,
          photos,
        });
      }
    }

    if (parsedPoints.length === 0 && Array.isArray(iface.attributes?.functions)) {
      const supported = iface.attributes.functions
        .filter((f) => {
          const v = String(f?.value || '').trim().toLowerCase();
          return v && v !== 'missing' && v !== 'undefined' && v !== 'false';
        })
        .map((f) => (f?.name || '').trim())
        .filter(Boolean);
      if (supported.length > 0) {
        parsedPoints.push({
          description: 'Поддерживаемые функции',
          commentary: supported.join(', '),
          wires: [],
          photos: [],
        });
      }
    }

    if (parsedPoints.length > 0) {
      starlineSections.push({
        title: ifaceName || 'Подключение',
        points: parsedPoints,
      });
    }
  }

  return {
    canH,
    canL,
    canPlus,
    canMinus,
    canPhotoUrl,
    canHPhotoUrl,
    canLPhotoUrl,
    canPlusPhotoUrl,
    canMinusPhotoUrl,
    starlineSections,
  };
}
