import { initializeApp } from 'https://www.gstatic.com/firebasejs/11.1.0/firebase-app.js';
import { getAuth, signInAnonymously } from 'https://www.gstatic.com/firebasejs/11.1.0/firebase-auth.js';
import {
  addDoc,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  getFirestore,
  limit,
  onSnapshot,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  startAfter,
  Timestamp,
  where,
} from 'https://www.gstatic.com/firebasejs/11.1.0/firebase-firestore.js';

const $ = (id) => document.getElementById(id);
const CLOUDINARY_CLOUD = 'ugo29luh';
const CLOUDINARY_PRESET = 'infowire_unsigned';

let db;
let auth;
let currentUser = null;
let allModels = [];
let trackerGuides = [];
let brandLogos = {};
let globalWatermark = false;

let selectedPickerBrand = null;
let showIncompleteOnly = false;
let activeAdminSubtab = 'requests';
let adminSearch = '';
let adminFilter = 'all';
let adminSort = 'newest';

const PERM_LABELS = [
  ['canViewCars', 'Просмотр авто и подбора'],
  ['canProposeAdd', 'Предлагать добавление авто'],
  ['canProposeEdit', 'Предлагать правки авто'],
  ['canDirectEdit', 'Прямое редактирование без модерации'],
  ['canDeleteCar', 'Удаление карточек авто'],
  ['canUploadPhotos', 'Загрузка фото'],
  ['canViewTrackers', 'Просмотр трекеров'],
  ['canEditTrackers', 'Добавление / правка трекеров'],
  ['canSyncDatabase', 'Синхронизация базы'],
  ['canViewImportLogs', 'Просмотр истории импорта'],
  ['canManageUsers', 'Управление пользователями'],
  ['canApproveChanges', 'Одобрение / отклонение заявок'],
  ['canCopyData', 'Копирование текста и инструкций'],
  ['canScreenshot', 'Разрешить скриншоты'],
  ['allowMultipleDevices', 'Безлимит устройств'],
];

const SIDE_PRESETS = [
  'Левый порог',
  'Правый порог',
  'За блоком предохранителей',
  'На замке зажигания',
  'Под рулём',
  'За приборной панелью',
  'В багажнике',
];

function normalizeText(value) {
  return String(value || '')
    .trim()
    .toLowerCase()
    .replaceAll('ё', 'е')
    .replace(/[–—−]/g, '-')
    .replace(/\s+/g, ' ');
}

function buildField(rawValue, photoUrl = '') {
  const raw = String(rawValue || '').trim();
  const normalized = normalizeText(raw);
  const variants = raw
    ? raw.split(/[,;]|\s+или\s+/i).map((s) => s.trim()).filter(Boolean)
    : [];
  return { raw, normalized, variants, photoUrl: String(photoUrl || '').trim() };
}

async function sha256Hex(input) {
  const buf = new TextEncoder().encode(input);
  const hash = await crypto.subtle.digest('SHA-256', buf);
  return Array.from(new Uint8Array(hash))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

async function buildDocId(brand, model, year) {
  const b = normalizeText(brand);
  const m = normalizeText(model);
  const y = normalizeText(year);
  const key = `${b}|${m}|${y}`;
  const hex = await sha256Hex(key);
  return { key, docId: hex.slice(0, 24), b, m, y };
}

function formatDate(ms) {
  if (!ms) return '—';
  const d = new Date(ms);
  const p = (n) => String(n).padStart(2, '0');
  return `${p(d.getDate())}.${p(d.getMonth() + 1)}.${d.getFullYear()}`;
}

function formatDateTime(ms) {
  if (!ms) return '—';
  const d = new Date(ms);
  const p = (n) => String(n).padStart(2, '0');
  return `${p(d.getDate())}.${p(d.getMonth() + 1)} ${p(d.getHours())}:${p(d.getMinutes())}`;
}

function isAdminUser(u = currentUser) {
  return u && (u.role === 'super_admin' || u.role === 'admin');
}

function getPerms(u = currentUser) {
  if (!u) return {};
  if (u.role === 'super_admin') {
    return Object.fromEntries(PERM_LABELS.map(([k]) => [k, true]));
  }
  return u.permissions || {};
}

async function compressAndUploadWebp(file, maxDim = 1080, quality = 0.65) {
  const bitmap = await createImageBitmap(file);
  const scale = Math.min(1, maxDim / Math.max(bitmap.width, bitmap.height));
  const w = Math.max(1, Math.round(bitmap.width * scale));
  const h = Math.max(1, Math.round(bitmap.height * scale));
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext('2d');
  ctx.drawImage(bitmap, 0, 0, w, h);

  const blob = await new Promise((resolve) =>
    canvas.toBlob(resolve, 'image/webp', quality)
  );
  const form = new FormData();
  form.append('upload_preset', CLOUDINARY_PRESET);
  form.append('file', blob || file, `web_${Date.now()}.webp`);

  const res = await fetch(
    `https://api.cloudinary.com/v1_1/${CLOUDINARY_CLOUD}/image/upload`,
    { method: 'POST', body: form }
  );
  if (!res.ok) throw new Error('Ошибка загрузки фото в Cloudinary');
  const json = await res.json();
  if (!json.secure_url) throw new Error('Cloudinary не вернул ссылку');
  return json.secure_url;
}

function resolveColorGradient(raw) {
  const t = normalizeText(raw);
  const map = [
    ['красн', '#ef4444'],
    ['син', '#3b82f6'],
    ['голуб', '#38bdf8'],
    ['зелен', '#22c55e'],
    ['желт', '#eab308'],
    ['бел', '#f8fafc'],
    ['черн', '#1e293b'],
    ['сер', '#94a3b8'],
    ['оранж', '#f97316'],
    ['фиолет', '#a855f7'],
    ['розов', '#ec4899'],
    ['коричн', '#92400e'],
  ];
  const found = [];
  for (const [k, hex] of map) {
    if (t.includes(k) && !found.includes(hex)) found.push(hex);
  }
  if (!found.length) return null;
  if (found.length === 1) return found[0];
  return `linear-gradient(90deg, ${found[0]} 65%, ${found[1]} 65%)`;
}

function getCarUserPhotos(car) {
  const list = [];
  if (car.photoUrl) list.push(car.photoUrl);
  if (Array.isArray(car.photos)) {
    for (const p of car.photos) {
      if (p && !list.includes(p)) list.push(p);
    }
  }
  return list;
}

function getCarPhotos(car) {
  const u = getCarUserPhotos(car);
  if (u.length) return u;
  return car.autoPhotoUrl ? [car.autoPhotoUrl] : [];
}

function extractCloudinaryUrls(car) {
  const set = new Set();
  const add = (u) => {
    if (typeof u === 'string' && u.includes('res.cloudinary.com')) set.add(u.trim());
  };
  getCarUserPhotos(car).forEach(add);
  Object.values(car.wires || {}).forEach((w) => add(w?.photoUrl));
  Object.values(car.canWires || {}).forEach((w) => add(w?.photoUrl));
  return set;
}

function isCarIncomplete(car) {
  const w = car.wires || {};
  const c = car.canWires || {};
  const has = (f) => f && ((f.raw || '').trim() || (f.photoUrl || '').trim());
  return (
    !has(w.starter) && !has(w.fuelPump) && !has(w.ignition) && !has(w.plus) && !has(w.minus) &&
    !has(c.canH) && !has(c.canL) && !has(c.canPlus) && !has(c.canMinus)
  );
}

async function logAudit(action, target = '') {
  try {
    await addDoc(collection(db, 'audit_logs'), {
      actorLogin: currentUser?.login || 'web',
      action,
      target,
      timestamp: serverTimestamp(),
      timestampMillis: Date.now(),
    });
  } catch {}
}

function renderWatermark() {
  const el = $('watermark-overlay');
  if (!globalWatermark || !currentUser) {
    el.classList.add('hidden');
    return;
  }
  el.classList.remove('hidden');
  const txt = `${currentUser.login} • ${new Date().toLocaleDateString()}`;
  el.innerHTML = Array.from({ length: 18 }, () => `<span>${txt}</span>`).join('');
}

async function initFirebase() {
  const res = await fetch('/api/firebase-config');
  if (!res.ok) {
    const err = await res.json().catch(() => ({}));
    throw new Error(err.error || 'Не удалось загрузить конфигурацию Firebase');
  }
  const cfg = await res.json();
  const app = initializeApp(cfg);
  auth = getAuth(app);
  db = getFirestore(app);
  if (!auth.currentUser) {
    await signInAnonymously(auth);
  }
}

async function syncAuthSession(user) {
  const uid = auth.currentUser?.uid;
  if (!uid) return;
  const perms = getPerms(user);
  await setDoc(doc(db, 'auth_sessions', uid), {
    login: user.login,
    loginNormalized: user.loginNormalized,
    role: user.role,
    isBlocked: user.isBlocked === true,
    canDirectEdit: perms.canDirectEdit === true,
    canEditTrackers: perms.canEditTrackers === true,
    canManageUsers: perms.canManageUsers === true,
    canApproveChanges: perms.canApproveChanges === true,
    deviceId: 'web-localhost',
    expiresAtMillis: user.expiresAtMillis || 0,
    updatedAt: serverTimestamp(),
  });
}

async function handleLogin(loginText, password) {
  const norm = normalizeText(loginText);
  const snap = await getDoc(doc(db, 'app_users', norm));
  if (!snap.exists()) throw new Error('Неверный логин или пароль');
  const user = snap.data();
  const hash = await sha256Hex(`infowire_v1:${password}`);
  if (user.passwordHash !== hash) throw new Error('Неверный логин или пароль');
  if (user.isBlocked) throw new Error('Аккаунт заблокирован администратором');
  if (user.role !== 'super_admin' && user.expiresAtMillis > 0 && Date.now() > user.expiresAtMillis) {
    throw new Error('Срок действия подписки истёк');
  }
  currentUser = { ...user, loginNormalized: norm };
  await syncAuthSession(currentUser);
  localStorage.setItem('infowire_web_login', norm);
  localStorage.setItem('infowire_web_pass_hash', hash);
  await enterApp();
}

async function tryRestoreSession() {
  const norm = localStorage.getItem('infowire_web_login');
  const savedHash = localStorage.getItem('infowire_web_pass_hash');
  if (!norm || !savedHash) return false;
  try {
    const snap = await getDoc(doc(db, 'app_users', norm));
    if (!snap.exists()) return false;
    const user = snap.data();
    if (user.passwordHash !== savedHash || user.isBlocked) return false;
    if (user.role !== 'super_admin' && user.expiresAtMillis > 0 && Date.now() > user.expiresAtMillis) {
      return false;
    }
    currentUser = { ...user, loginNormalized: norm };
    await syncAuthSession(currentUser);
    await enterApp();
    return true;
  } catch {
    return false;
  }
}

async function loadData() {
  let loadedFromBundle = false;
  let bundleTs = 0;
  try {
    const res = await fetch('https://cdn.jsdelivr.net/gh/f4est/InfoWire@media/cars_bundle.json');
    if (res.ok) {
      const bundle = await res.json();
      if (Array.isArray(bundle?.models) && bundle.models.length > 0) {
        allModels = bundle.models;
        trackerGuides = Array.isArray(bundle.trackers) ? bundle.trackers : [];
        brandLogos = bundle.brandLogos || {};
        bundleTs = Number(bundle.generatedAtMillis || 0);
        loadedFromBundle = true;
      }
    }
  } catch {
    // Fallback to Firestore below
  }

  if (loadedFromBundle && bundleTs > 0) {
    try {
      const deltaSnap = await getDocs(
        query(
          collection(db, 'car_models'),
          where('updatedAt', '>', Timestamp.fromMillis(Math.max(0, bundleTs - 60000)))
        )
      );
      if (!deltaSnap.empty) {
        const map = new Map(allModels.map((m) => [m.docId, m]));
        deltaSnap.docs.forEach((d) => map.set(d.id, { docId: d.id, ...d.data() }));
        allModels = Array.from(map.values());
      }
    } catch {
      // Ignore delta errors if offline
    }
  } else {
    const [carsSnap, trackersSnap, logosSnap] = await Promise.all([
      getDocs(collection(db, 'car_models')),
      getDocs(collection(db, 'tracker_guides')),
      getDocs(collection(db, 'brand_logos')),
    ]);
    allModels = carsSnap.docs.map((d) => ({ docId: d.id, ...d.data() }));
    trackerGuides = trackersSnap.docs.map((d) => ({ id: d.id, ...d.data() }));
    brandLogos = {};
    logosSnap.docs.forEach((d) => {
      if (d.data().photoUrl) brandLogos[d.id] = d.data().photoUrl;
    });
  }

  populateFilterSelects();
  renderCatalog();
  renderPicker();
  renderTrackers();
  renderMyRequests();
  renderSettings();
}

function setupRealtimeListeners() {
  const perms = getPerms();
  if (isAdminUser() || perms.canApproveChanges) {
    onSnapshot(
      query(collection(db, 'pending_changes'), where('status', '==', 'pending')),
      (snap) => {
        const badge = $('pending-badge');
        if (snap.size > 0) {
          badge.textContent = String(snap.size);
          badge.classList.remove('hidden');
        } else {
          badge.classList.add('hidden');
        }
        if ($('tab-admin').classList.contains('active') && activeAdminSubtab === 'requests') {
          renderAdmin();
        }
      }
    );
  }
  onSnapshot(doc(db, 'app_settings', 'global'), (d) => {
    globalWatermark = d.exists() && d.data()?.watermarkEnabled === true;
    $('global-watermark-toggle').checked = globalWatermark;
    renderWatermark();
  });
}

async function enterApp() {
  $('login-view').classList.add('hidden');
  $('app-view').classList.remove('hidden');
  $('current-user-login').textContent = currentUser.login;
  $('current-user-role').textContent =
    currentUser.role === 'super_admin' ? 'Главный админ' : currentUser.role === 'admin' ? 'Админ' : 'Пользователь';

  const perms = getPerms();
  const canAdmin = isAdminUser() || perms.canManageUsers || perms.canApproveChanges;
  document.querySelectorAll('.admin-only').forEach((el) => el.classList.toggle('hidden', !canAdmin));

  const canAddCar = isAdminUser() || perms.canDirectEdit || perms.canProposeAdd;
  $('add-car-btn').classList.toggle('hidden', !canAddCar);
  $('add-tracker-btn').classList.toggle('hidden', !(isAdminUser() || perms.canEditTrackers));

  setupRealtimeListeners();
  await loadData();
}

function populateFilterSelects() {
  const bSel = $('brand-filter');
  const prevB = bSel.value;
  const brands = [...new Set(allModels.map((m) => m.brand).filter(Boolean))].sort((a, b) => a.localeCompare(b));
  bSel.innerHTML = '<option value="">Все марки</option>' + brands.map((b) => `<option value="${b}">${b}</option>`).join('');
  bSel.value = prevB;

  const sSel = $('side-filter');
  const prevS = sSel.value;
  const sides = [...new Set(allModels.map((m) => m.side?.raw).filter(Boolean))].sort((a, b) => a.localeCompare(b));
  sSel.innerHTML = '<option value="">Любое расположение</option>' + sides.map((s) => `<option value="${s}">${s}</option>`).join('');
  sSel.value = prevS;
}

function getFilteredModels() {
  const q = normalizeText($('global-search').value);
  const brand = $('brand-filter').value;
  const side = $('side-filter').value;
  const yMin = Number($('year-min').value) || 0;
  const yMax = Number($('year-max').value) || 0;
  const onlyPhoto = $('only-photo-filter').checked;
  const canMode = $('can-filter-select').value;
  const sort = $('sort-select').value;

  const list = allModels.filter((m) => {
    if (brand && m.brand !== brand) return false;
    if (side && m.side?.raw !== side) return false;
    if (onlyPhoto && getCarPhotos(m).length === 0) return false;
    const hasCan = Boolean(
      m.canWires?.canH?.raw ||
      m.canWires?.canL?.raw ||
      (Array.isArray(m.starlineSections) && m.starlineSections.length > 0)
    );
    const hasMainWires = Boolean(
      m.wires?.starter?.raw ||
      m.wires?.fuelPump?.raw ||
      m.wires?.ignition?.raw ||
      m.wires?.plus?.raw ||
      m.wires?.minus?.raw
    );
    if (canMode === 'withoutCan' && m.source === 'starline' && !m.isManuallyEdited && !hasMainWires) return false;
    if (canMode === 'withCan' && !hasCan) return false;
    if (yMin || yMax) {
      const years = (m.year || '').match(/(19|20)\d{2}/g)?.map(Number) || [];
      if (years.length) {
        const minY = Math.min(...years);
        const maxY = Math.max(...years);
        if (yMin && maxY < yMin) return false;
        if (yMax && minY > yMax) return false;
      }
    }
    if (!q) return true;
    const blob = normalizeText([
      m.brand, m.model, m.year, m.side?.raw, m.notes,
      m.wires?.starter?.raw, m.wires?.fuelPump?.raw, m.wires?.ignition?.raw,
      m.wires?.plus?.raw, m.wires?.minus?.raw,
      m.canWires?.canH?.raw, m.canWires?.canL?.raw, m.canWires?.canPlus?.raw, m.canWires?.canMinus?.raw,
    ].join(' '));
    return q.split(' ').every((tok) => blob.includes(tok));
  });

  list.sort((a, b) => {
    if (sort === 'nameDesc') return `${b.brand} ${b.model}`.localeCompare(`${a.brand} ${a.model}`);
    if (sort === 'newest') return (b.updatedAtMillis || 0) - (a.updatedAtMillis || 0);
    if (sort === 'oldest') return (a.updatedAtMillis || 0) - (b.updatedAtMillis || 0);
    return `${a.brand} ${a.model}`.localeCompare(`${b.brand} ${b.model}`);
  });
  return list;
}

function createCarCardEl(car) {
  const photos = getCarPhotos(car);
  const showPhotos = $('show-photos-toggle').checked;
  const showColors = $('show-colors-toggle').checked;
  const logo = brandLogos[normalizeText(car.brand)] || '';
  const hasCan = Boolean(car.canWires?.canH?.raw || car.canWires?.canL?.raw);
  const isAuto = getCarUserPhotos(car).length === 0 && Boolean(car.autoPhotoUrl);
  const wires = [
    ['Стартер', car.wires?.starter?.raw],
    ['Бензонасос', car.wires?.fuelPump?.raw],
    ['Зажигание', car.wires?.ignition?.raw],
    ['Плюс', car.wires?.plus?.raw],
  ].filter(([, v]) => v);

  const el = document.createElement('div');
  el.className = 'car-card';
  el.onclick = () => openCarModal(car);
  el.innerHTML = `
    ${showPhotos ? `
    <div class="car-cover">
      ${photos[0] ? `<img src="${photos[0]}" loading="lazy" alt="${car.brand} ${car.model}" />` : logo ? `<img src="${logo}" style="width:72px;height:72px;object-fit:contain" />` : `<div class="placeholder">${(car.brand || '?')[0]}</div>`}
      <div class="overlay-pills">
        ${hasCan ? '<span class="overlay-pill can">CAN</span>' : ''}
        ${isAuto ? '<span class="overlay-pill">Автофото</span>' : ''}
        ${photos.length > 1 ? `<span class="overlay-pill">${photos.length} фото</span>` : ''}
        ${car.year ? `<span class="overlay-pill">${car.year}</span>` : ''}
      </div>
    </div>` : ''}
    <div class="car-body">
      <div class="car-title">${car.brand} ${car.model} ${!showPhotos && car.year ? `<span class="muted">(${car.year})</span>` : ''}</div>
      ${car.side?.raw ? `<div class="car-side">📍 ${car.side.raw}</div>` : ''}
      <div class="wire-pills">
        ${wires.slice(0, 3).map(([lbl, val]) => {
          const grad = showColors ? resolveColorGradient(val) : null;
          return `<span class="wire-pill">${grad ? `<span class="color-dot" style="background:${grad}"></span>` : ''}<strong>${lbl}:</strong> ${val}</span>`;
        }).join('')}
      </div>
    </div>
  `;
  return el;
}

function renderCatalog() {
  const models = getFilteredModels();
  $('models-count-badge').textContent = `${models.length} авто`;
  const grid = $('catalog-grid');
  grid.className = `cards-grid ${$('density-select').value}`;
  grid.innerHTML = '';
  models.slice(0, 150).forEach((m) => grid.appendChild(createCarCardEl(m)));
}

function renderPicker() {
  const q = normalizeText($('global-search').value);
  const header = $('picker-header');
  const brandsGrid = $('brands-grid');
  const modelsGrid = $('picker-models-grid');
  const incompleteBanner = $('picker-incomplete-banner');
  const popularWrap = $('picker-popular-wrap');
  const azBar = $('picker-az-bar');
  const uploadLogoWrap = $('upload-brand-logo-wrap');

  const incomplete = allModels.filter(isCarIncomplete);
  const perms = getPerms();

  if (selectedPickerBrand || showIncompleteOnly || q) {
    incompleteBanner.classList.add('hidden');
    popularWrap.classList.add('hidden');
    azBar.classList.add('hidden');
    header.classList.remove('hidden');
    brandsGrid.classList.add('hidden');
    modelsGrid.classList.remove('hidden');
    modelsGrid.className = `cards-grid ${$('density-select').value}`;
    uploadLogoWrap.classList.toggle('hidden', !(selectedPickerBrand && (isAdminUser() || perms.canUploadPhotos)));

    $('picker-title').textContent = showIncompleteOnly
      ? `Незаполненные карточки (${incomplete.length})`
      : selectedPickerBrand || 'Результаты поиска';
    const list = allModels.filter((m) => {
      if (showIncompleteOnly) return isCarIncomplete(m);
      if (selectedPickerBrand && m.brand !== selectedPickerBrand) return false;
      if (!q) return true;
      return normalizeText(`${m.brand} ${m.model} ${m.year}`).includes(q);
    });
    modelsGrid.innerHTML = '';
    list.slice(0, 150).forEach((m) => modelsGrid.appendChild(createCarCardEl(m)));
    return;
  }

  header.classList.add('hidden');
  brandsGrid.classList.remove('hidden');
  modelsGrid.classList.add('hidden');
  azBar.classList.remove('hidden');

  if (incomplete.length > 0) {
    incompleteBanner.classList.remove('hidden');
    $('incomplete-count-text').textContent = `${incomplete.length} моделей без указанных проводов`;
  } else {
    incompleteBanner.classList.add('hidden');
  }

  const counts = {};
  allModels.forEach((m) => {
    if (m.brand) counts[m.brand] = (counts[m.brand] || 0) + 1;
  });
  const brands = Object.keys(counts).sort((a, b) => a.localeCompare(b));
  const topBrands = [...brands].sort((a, b) => counts[b] - counts[a]).slice(0, 6);

  popularWrap.classList.toggle('hidden', brands.length < 4);
  $('popular-brands-bar').innerHTML = '';
  topBrands.forEach((b) => {
    const btn = document.createElement('button');
    btn.className = 'btn-outline small';
    btn.textContent = `${b} (${counts[b]})`;
    btn.onclick = () => { selectedPickerBrand = b; renderPicker(); };
    $('popular-brands-bar').appendChild(btn);
  });

  const letters = [...new Set(brands.map((b) => b[0].toUpperCase()))];
  azBar.innerHTML = '';
  letters.forEach((l) => {
    const btn = document.createElement('button');
    btn.className = 'az-btn';
    btn.textContent = l;
    btn.onclick = () => {
      const target = brandsGrid.querySelector(`[data-letter="${l}"]`);
      if (target) target.scrollIntoView({ behavior: 'smooth', block: 'center' });
    };
    azBar.appendChild(btn);
  });

  brandsGrid.innerHTML = '';
  brands.forEach((b) => {
    const logo = brandLogos[normalizeText(b)] || '';
    const tile = document.createElement('div');
    tile.className = 'brand-tile';
    tile.dataset.letter = b[0].toUpperCase();
    tile.onclick = () => { selectedPickerBrand = b; renderPicker(); };
    tile.innerHTML = `
      ${logo ? `<img src="${logo}" alt="${b}" />` : `<div style="width:38px;height:38px;border-radius:10px;background:var(--surface-2);display:flex;align-items:center;justify-content:center;font-weight:800">${b[0]}</div>`}
      <div>
        <div style="font-weight:800">${b}</div>
        <div class="muted" style="font-size:12px">${counts[b]} мод.</div>
      </div>
    `;
    brandsGrid.appendChild(tile);
  });
}

function renderTrackers() {
  const q = normalizeText($('global-search').value);
  const grid = $('trackers-grid');
  grid.innerHTML = '';
  const perms = getPerms();
  const canEdit = isAdminUser() || perms.canEditTrackers;
  const canCopy = isAdminUser() || perms.canCopyData;

  trackerGuides
    .filter((t) => !q || normalizeText(`${t.title} ${t.description}`).includes(q))
    .forEach((t) => {
      const photos = Array.isArray(t.photoUrls) ? t.photoUrls : [];
      const card = document.createElement('div');
      card.className = 'tracker-card';
      card.innerHTML = `
        <div style="display:flex;justify-content:space-between;align-items:center;gap:8px">
          <h3 style="margin:0">${t.title || 'Без названия'}</h3>
          <div style="display:flex;gap:6px">
            ${canCopy ? `<button class="btn-outline small copy-t">📋</button>` : ''}
            ${canEdit ? `<button class="btn-outline small edit-t">✏️</button>` : ''}
          </div>
        </div>
        <pre>${t.description || ''}</pre>
        ${photos.length ? `<div class="tracker-photos">${photos.map((u) => `<img src="${u}" onclick="window.openLightbox('${u}')" />`).join('')}</div>` : ''}
      `;
      if (canCopy) {
        card.querySelector('.copy-t').onclick = () => navigator.clipboard.writeText(`${t.title}\n${t.description || ''}`);
      }
      if (canEdit) {
        card.querySelector('.edit-t').onclick = () => openTrackerFormModal(t);
      }
      grid.appendChild(card);
    });
}

async function renderMyRequests() {
  const container = $('my-requests-list');
  const snap = await getDocs(
    query(collection(db, 'pending_changes'), where('proposedBy', '==', currentUser.login))
  );
  if (snap.empty) {
    container.innerHTML = '<div class="muted">Вы ещё не отправляли заявок.</div>';
    return;
  }
  const items = snap.docs.map((d) => ({ id: d.id, ...d.data() })).sort((a, b) => (b.createdAtMillis || 0) - (a.createdAtMillis || 0));
  container.innerHTML = items.map((r) => {
    const statusLabel = r.status === 'approved' ? '✅ Одобрено' : r.status === 'rejected' ? '❌ Отклонено' : '⏳ На проверке';
    return `
      <div class="admin-item">
        <div>
          <strong>${r.carData?.brand || ''} ${r.carData?.model || ''}</strong> (${r.type === 'add' ? 'Добавление' : 'Правка'})
          <div class="muted">${formatDateTime(r.createdAtMillis)}</div>
        </div>
        <span>${statusLabel}</span>
      </div>
    `;
  }).join('');
}

async function renderSettings() {
  const u = currentUser;
  const subText = u.role === 'super_admin'
    ? 'Безлимит устройств • Бессрочно'
    : `${u.deviceName || 'Web'} • ${u.expiresAtMillis > 0 ? `До ${formatDate(u.expiresAtMillis)}` : 'Бессрочно'}`;
  $('settings-account-info').textContent = `${u.login} (${u.role}) • ${subText}`;

  const renew = $('renew-sub-link');
  if (u.role !== 'super_admin' && u.expiresAtMillis > 0) {
    const hrs = (u.expiresAtMillis - Date.now()) / 3600000;
    if (hrs <= 72) {
      renew.classList.remove('hidden');
      renew.href = `https://wa.me/77473012579?text=${encodeURIComponent(`Здравствуйте! Хочу продлить подписку InfoWire (логин: ${u.login}).`)}`;
    }
  }

  $('admin-watermark-wrap').classList.toggle('hidden', !isAdminUser());
  $('import-history-card').classList.toggle('hidden', !isAdminUser());
  if (isAdminUser()) loadSyncLogs();
}

async function loadSyncLogs() {
  const listEl = $('sync-logs-list');
  const snap = await getDocs(query(collection(db, 'sync_logs'), orderBy('timestamp', 'desc'), limit(10)));
  if (snap.empty) {
    listEl.innerHTML = '<div class="muted">Логов импорта пока нет</div>';
    return;
  }
  listEl.innerHTML = snap.docs.map((d) => {
    const l = d.data();
    return `
      <div class="admin-item">
        <div>
          <strong>${l.status === 'success' ? '✅ Успешно' : '❌ Ошибка'}</strong> • ${l.timestampIso ? formatDateTime(Date.parse(l.timestampIso)) : ''}
          <div class="muted">Записей: ${l.totalRows || 0}, обновлено: ${l.upsertedCount || 0}, ручных сохранено: ${l.preservedManualCount || 0}</div>
        </div>
      </div>
    `;
  }).join('');
}

function openCarModal(car) {
  const photos = getCarPhotos(car);
  const hideEmpty = $('hide-empty-toggle').checked;
  const showColors = $('show-colors-toggle').checked;
  const perms = getPerms();
  const canEdit = isAdminUser() || perms.canDirectEdit || perms.canProposeEdit;
  const canDelete = isAdminUser() || perms.canDeleteCar;

  const mainWires = [
    ['Провод стартера', car.wires?.starter],
    ['Провод бензонасоса', car.wires?.fuelPump],
    ['Провод зажигания', car.wires?.ignition],
    ['Плюс (+)', car.wires?.plus],
    ['Минус (-)', car.wires?.minus],
  ];
  const canWires = [
    ['CAN-H', car.canWires?.canH],
    ['CAN-L', car.canWires?.canL],
    ['CAN Плюс (+)', car.canWires?.canPlus],
    ['CAN Минус (-)', car.canWires?.canMinus],
  ];

  const getCanTabPhotos = () => {
    const sections = Array.isArray(car.starlineSections) ? car.starlineSections : [];
    const sorted = [...sections].sort((a, b) => {
      const score = (s) => {
        const t = (s?.title || '').toLowerCase();
        return t.includes('can-a') ? 0 : t.includes('can') ? 1 : 2;
      };
      return score(a) - score(b);
    });
    let mainPhoto = '';
    let canHPhoto = '';
    let canLPhoto = '';
    let canPlusPhoto = '';
    let canMinusPhoto = '';
    for (const sec of sorted) {
      const secTitle = (sec?.title || '').toLowerCase();
      for (const pt of (sec?.points || [])) {
        const ptPhotos = Array.isArray(pt?.photos) ? pt.photos.filter(Boolean) : [];
        if (!ptPhotos.length) continue;
        if (!mainPhoto && secTitle.includes('can')) mainPhoto = ptPhotos[0];
        const wires = Array.isArray(pt?.wires) ? pt.wires : [];
        wires.forEach((w, idx) => {
          const wName = (w?.name || '').toLowerCase();
          const wireUrl = ptPhotos.length > 1 + idx ? ptPhotos[1 + idx] : (ptPhotos[1] || ptPhotos[0]);
          if (!canHPhoto && (wName.includes('can-h') || wName === 'can h')) canHPhoto = wireUrl;
          else if (!canLPhoto && (wName.includes('can-l') || wName === 'can l')) canLPhoto = wireUrl;
          else if (!canPlusPhoto && (wName.includes('питание +') || wName.includes('питание (+') || wName.includes('+12') || wName === 'can+' || wName === 'can +')) canPlusPhoto = wireUrl;
          else if (!canMinusPhoto && (wName.includes('масса') || wName.includes('минус') || wName.includes('питание (-') || wName === 'can-' || wName === 'can -')) canMinusPhoto = wireUrl;
        });
      }
    }
    return { mainPhoto, canHPhoto, canLPhoto, canPlusPhoto, canMinusPhoto };
  };
  const canTabPhotos = getCanTabPhotos();
  const mainCanPhoto = canTabPhotos.mainPhoto || photos[0] || '';
  const canFallbackByLabel = {
    'CAN-H': canTabPhotos.canHPhoto,
    'CAN-L': canTabPhotos.canLPhoto,
    'CAN Плюс (+)': canTabPhotos.canPlusPhoto,
    'CAN Минус (-)': canTabPhotos.canMinusPhoto,
  };
  const canWiresWithPhotos = canWires.map(([label, f]) => {
    const fb = canFallbackByLabel[label] || '';
    const hasRaw = Boolean(f?.raw && String(f.raw).trim());
    return [label, (!hasRaw || f?.photoUrl || !fb) ? f : { ...(f || {}), photoUrl: fb }];
  });

  const renderWires = (items) => {
    const filtered = hideEmpty ? items.filter(([, f]) => f?.raw || f?.photoUrl) : items;
    if (!filtered.length) return '<div class="muted">Нет заполненных проводов</div>';
    return filtered.map(([title, f]) => {
      const raw = f?.raw || 'Не указано';
      const grad = showColors ? resolveColorGradient(raw) : null;
      return `
        <div class="wire-row">
          <div style="display:flex;justify-content:space-between;align-items:center">
            <strong>${title}</strong>
            ${grad ? `<span class="color-dot" style="width:46px;height:14px;background:${grad}"></span>` : ''}
          </div>
          <div style="margin-top:6px;font-size:15px">${raw}</div>
          ${f?.photoUrl ? `<img src="${f.photoUrl}" onclick="window.openLightbox('${f.photoUrl}')" />` : ''}
        </div>
      `;
    }).join('');
  };

  const renderStarline = (sections) => {
    if (!Array.isArray(sections) || !sections.length) {
      return '<div class="muted">Данных StarLine для этой модели пока нет</div>';
    }
    return sections.map((sec) => `
      <div class="wire-row">
        <strong style="color:var(--primary)">🔗 ${sec.title || 'Подключение'}</strong>
        ${(sec.points || []).map((pt, idx) => `
          <div style="margin-top:8px;padding-top:8px;border-top:1px solid var(--border)">
            ${(sec.points || []).length > 1 ? `<span class="badge" style="margin-bottom:4px;display:inline-block">Вариант ${idx + 1}</span>` : ''}
            ${pt.description ? `<div style="font-weight:700;color:var(--primary);margin-bottom:4px">📍 Где: ${pt.description}</div>` : ''}
            ${pt.commentary ? `<div class="muted" style="margin-bottom:6px">Как / примечание: ${pt.commentary}</div>` : ''}
            ${(pt.wires || []).map((w) => {
              const grad = showColors ? (resolveColorGradient(w.description) || (w.primaryColor ? (w.secondaryColor && w.secondaryColor !== w.primaryColor ? `linear-gradient(90deg, ${w.primaryColor} 65%, ${w.secondaryColor} 65%)` : w.primaryColor) : null)) : null;
              return `<div style="display:flex;justify-content:space-between;align-items:center;margin:4px 0"><span><strong>${w.name}:</strong> ${w.description}</span>${grad ? `<span class="color-dot" style="width:40px;height:13px;background:${grad}"></span>` : ''}</div>`;
            }).join('')}
            ${Array.isArray(pt.photos) && pt.photos.length ? `<div class="tracker-photos" style="margin-top:8px">${pt.photos.map((u) => `<img src="${u}" onclick="window.openLightbox('${u}')" />`).join('')}</div>` : ''}
          </div>
        `).join('')}
      </div>
    `).join('');
  };

  $('modal-body').innerHTML = `
    <div style="display:flex;justify-content:space-between;align-items:flex-start;gap:12px;padding-right:36px;flex-wrap:wrap">
      <h2 style="margin:0">${car.brand} ${car.model} ${car.year ? `(${car.year})` : ''}</h2>
      <div style="display:flex;gap:8px">
        ${canEdit ? `<button id="modal-edit-car" class="btn-outline small">✏️ Редактировать</button>` : ''}
        ${canDelete ? `<button id="modal-del-car" class="btn-danger small">🗑️ Удалить</button>` : ''}
      </div>
    </div>
    ${car.side?.raw ? `<div class="car-side" style="margin:10px 0">📍 Сторона / расположение: ${car.side.raw}</div>` : ''}
    ${photos.length ? `<div class="detail-gallery">${photos.map((u) => `<img src="${u}" onclick="window.openLightbox('${u}')" />`).join('')}</div>` : ''}
    <div class="admin-tabs" style="margin:14px 0">
      <button class="admin-subtab active" id="tab-btn-main">Основные провода</button>
      <button class="admin-subtab" id="tab-btn-can">Подключение CAN</button>
      <button class="admin-subtab" id="tab-btn-starline">StarLine</button>
    </div>
    <div id="wires-panel-main">${renderWires(mainWires)}</div>
    <div id="wires-panel-can" class="hidden">
      ${mainCanPhoto ? `<div class="wire-row"><strong>${canTabPhotos.mainPhoto ? 'Главное фото подключения CAN' : 'Главное фото авто'}</strong><img src="${mainCanPhoto}" onclick="window.openLightbox('${mainCanPhoto}')" /></div>` : ''}
      ${renderWires(canWiresWithPhotos)}
    </div>
    <div id="wires-panel-starline" class="hidden">${renderStarline(car.starlineSections)}</div>
    ${car.notes ? `<h3>Заметки</h3><div class="wire-row">${car.notes}</div>` : ''}
  `;

  $('tab-btn-main').onclick = () => {
    $('tab-btn-main').classList.add('active');
    $('tab-btn-can').classList.remove('active');
    $('tab-btn-starline').classList.remove('active');
    $('wires-panel-main').classList.remove('hidden');
    $('wires-panel-can').classList.add('hidden');
    $('wires-panel-starline').classList.add('hidden');
  };
  $('tab-btn-can').onclick = () => {
    $('tab-btn-can').classList.add('active');
    $('tab-btn-main').classList.remove('active');
    $('tab-btn-starline').classList.remove('active');
    $('wires-panel-can').classList.remove('hidden');
    $('wires-panel-main').classList.add('hidden');
    $('wires-panel-starline').classList.add('hidden');
  };
  $('tab-btn-starline').onclick = () => {
    $('tab-btn-starline').classList.add('active');
    $('tab-btn-main').classList.remove('active');
    $('tab-btn-can').classList.remove('active');
    $('wires-panel-starline').classList.remove('hidden');
    $('wires-panel-main').classList.add('hidden');
    $('wires-panel-can').classList.add('hidden');
  };
  if (canEdit) $('modal-edit-car').onclick = () => openCarFormModal(car);
  if (canDelete) {
    $('modal-del-car').onclick = async () => {
      if (!confirm(`Удалить «${car.brand} ${car.model}»?`)) return;
      await deleteDoc(doc(db, 'car_models', car.docId));
      try {
        const pSnap = await getDocs(
          query(collection(db, 'pending_changes'), where('targetDocId', '==', car.docId))
        );
        for (const pDoc of pSnap.docs) {
          await deleteDoc(pDoc.ref);
        }
      } catch (_) {}
      await logAudit('Удалил модель', `${car.brand} ${car.model}`);
      $('detail-modal').classList.add('hidden');
      await loadData();
    };
  }
  $('detail-modal').classList.remove('hidden');
}

function openCarFormModal(existingCar = null) {
  const isEdit = Boolean(existingCar);
  const perms = getPerms();
  const isModeration = !(isAdminUser() || perms.canDirectEdit);
  let carPhotos = existingCar ? [...getCarUserPhotos(existingCar)] : [];
  const wirePhotos = {
    starter: existingCar?.wires?.starter?.photoUrl || '',
    fuelPump: existingCar?.wires?.fuelPump?.photoUrl || '',
    ignition: existingCar?.wires?.ignition?.photoUrl || '',
    plus: existingCar?.wires?.plus?.photoUrl || '',
    minus: existingCar?.wires?.minus?.photoUrl || '',
    canH: existingCar?.canWires?.canH?.photoUrl || '',
    canL: existingCar?.canWires?.canL?.photoUrl || '',
    canPlus: existingCar?.canWires?.canPlus?.photoUrl || '',
    canMinus: existingCar?.canWires?.canMinus?.photoUrl || '',
  };

  const renderStarline = (sections) => {
    if (!Array.isArray(sections) || !sections.length) {
      return '<div class="muted">Данных StarLine для этой модели пока нет</div>';
    }
    return sections.map((sec) => `
      <div class="wire-row">
        <strong style="color:var(--primary)">🔗 ${sec.title || 'Подключение'}</strong>
        ${(sec.points || []).map((pt, idx) => `
          <div style="margin-top:8px;padding-top:8px;border-top:1px solid var(--border)">
            ${(sec.points || []).length > 1 ? `<span class="badge" style="margin-bottom:4px;display:inline-block">Вариант ${idx + 1}</span>` : ''}
            ${pt.description ? `<div style="font-weight:700;color:var(--primary);margin-bottom:4px">📍 Где: ${pt.description}</div>` : ''}
            ${pt.commentary ? `<div class="muted" style="margin-bottom:6px">Как / примечание: ${pt.commentary}</div>` : ''}
            ${(pt.wires || []).map((w) => {
              const grad = showColors ? (resolveColorGradient(w.description) || (w.primaryColor ? (w.secondaryColor && w.secondaryColor !== w.primaryColor ? `linear-gradient(90deg, ${w.primaryColor} 65%, ${w.secondaryColor} 65%)` : w.primaryColor) : null)) : null;
              return `<div style="display:flex;justify-content:space-between;align-items:center;margin:4px 0"><span><strong>${w.name}:</strong> ${w.description}</span>${grad ? `<span class="color-dot" style="width:40px;height:13px;background:${grad}"></span>` : ''}</div>`;
            }).join('')}
            ${Array.isArray(pt.photos) && pt.photos.length ? `<div class="tracker-photos" style="margin-top:8px">${pt.photos.map((u) => `<img src="${u}" onclick="window.openLightbox('${u}')" />`).join('')}</div>` : ''}
          </div>
        `).join('')}
      </div>
    `).join('');
  };

  $('modal-body').innerHTML = `
    <h2 style="margin:0 0 12px">${isEdit ? 'Редактировать модель' : 'Добавить модель'}</h2>
    ${isModeration ? `<div class="incomplete-banner" style="margin-bottom:14px">Заявка отправится администратору и появится в базе после его одобрения.</div>` : ''}
    <form id="car-form" style="display:flex;flex-direction:column;gap:12px">
      <div class="form-grid">
        <label><span>Марка *</span><input id="cf-brand" value="${existingCar?.brand || ''}" required /></label>
        <label><span>Модель *</span><input id="cf-model" value="${existingCar?.model || ''}" required /></label>
        <label><span>Год</span><input id="cf-year" value="${existingCar?.year || ''}" placeholder="2019-" /></label>
      </div>
      <label><span>Сторона / расположение</span><input id="cf-side" value="${existingCar?.side?.raw || ''}" /></label>
      <div class="popular-bar" id="cf-side-presets"></div>

      <h3>Основные провода</h3>
      <div class="form-grid">
        ${[
          ['starter', 'Стартер', existingCar?.wires?.starter?.raw],
          ['fuelPump', 'Бензонасос', existingCar?.wires?.fuelPump?.raw],
          ['ignition', 'Зажигание', existingCar?.wires?.ignition?.raw],
          ['plus', 'Плюс (+)', existingCar?.wires?.plus?.raw],
          ['minus', 'Минус (-)', existingCar?.wires?.minus?.raw],
        ].map(([k, lbl, v]) => `
          <div class="wire-row">
            <label><span>${lbl}</span><input id="cf-${k}" value="${v || ''}" /></label>
            <div style="margin-top:6px;display:flex;align-items:center;gap:8px">
              <label class="btn-outline small" style="cursor:pointer;flex-direction:row">📷 Фото <input type="file" accept="image/*" class="hidden wire-file" data-wire="${k}" /></label>
              <span id="wp-status-${k}" class="muted">${wirePhotos[k] ? '✅ Загружено' : ''}</span>
            </div>
          </div>
        `).join('')}
      </div>

      <h3>Подключение CAN</h3>
      <div class="form-grid">
        ${[
          ['canH', 'CAN-H', existingCar?.canWires?.canH?.raw],
          ['canL', 'CAN-L', existingCar?.canWires?.canL?.raw],
          ['canPlus', 'CAN Плюс (+)', existingCar?.canWires?.canPlus?.raw],
          ['canMinus', 'CAN Минус (-)', existingCar?.canWires?.canMinus?.raw],
        ].map(([k, lbl, v]) => `
          <div class="wire-row">
            <label><span>${lbl}</span><input id="cf-${k}" value="${v || ''}" /></label>
            <div style="margin-top:6px;display:flex;align-items:center;gap:8px">
              <label class="btn-outline small" style="cursor:pointer;flex-direction:row">📷 Фото <input type="file" accept="image/*" class="hidden wire-file" data-wire="${k}" /></label>
              <span id="wp-status-${k}" class="muted">${wirePhotos[k] ? '✅ Загружено' : ''}</span>
            </div>
          </div>
        `).join('')}
      </div>

      <div>
        <div style="display:flex;align-items:center;gap:10px">
          <strong>Фото авто</strong>
          <label class="btn-outline small" style="cursor:pointer;flex-direction:row">+ Загрузить фото <input id="cf-photo-file" type="file" accept="image/*" class="hidden" /></label>
        </div>
        <div id="cf-photos-list" class="photo-chip-list"></div>
      </div>

      <label><span>Заметки</span><textarea id="cf-notes" rows="3">${existingCar?.notes || ''}</textarea></label>
      <button type="submit" class="btn-primary">${isModeration ? 'Отправить заявку' : 'Сохранить'}</button>
    </form>
  `;

  SIDE_PRESETS.forEach((p) => {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'btn-outline small';
    b.textContent = p;
    b.onclick = () => { $('cf-side').value = p; };
    $('cf-side-presets').appendChild(b);
  });

  const renderCarPhotos = () => {
    $('cf-photos-list').innerHTML = carPhotos.map((u, idx) => `
      <div class="photo-thumb-box ${idx === 0 ? 'main' : ''}">
        <img src="${u}" />
        <div class="photo-thumb-actions">
          <button type="button" data-main="${idx}" title="Главное">${idx === 0 ? '★' : '☆'}</button>
          <button type="button" data-del="${idx}" title="Удалить">✕</button>
        </div>
      </div>
    `).join('');
    $('cf-photos-list').querySelectorAll('[data-main]').forEach((btn) => {
      btn.onclick = () => {
        const i = Number(btn.dataset.main);
        const [picked] = carPhotos.splice(i, 1);
        carPhotos.unshift(picked);
        renderCarPhotos();
      };
    });
    $('cf-photos-list').querySelectorAll('[data-del]').forEach((btn) => {
      btn.onclick = () => {
        carPhotos.splice(Number(btn.dataset.del), 1);
        renderCarPhotos();
      };
    });
  };
  renderCarPhotos();

  $('cf-photo-file').onchange = async (e) => {
    const file = e.target.files?.[0];
    if (!file) return;
    const url = await compressAndUploadWebp(file, 1080, 0.65);
    carPhotos.push(url);
    renderCarPhotos();
  };

  $('modal-body').querySelectorAll('.wire-file').forEach((inp) => {
    inp.onchange = async (e) => {
      const file = e.target.files?.[0];
      if (!file) return;
      const key = inp.dataset.wire;
      $(`wp-status-${key}`).textContent = '⏳...';
      wirePhotos[key] = await compressAndUploadWebp(file, 1080, 0.65);
      $(`wp-status-${key}`).textContent = '✅ Загружено';
    };
  });

  $('car-form').onsubmit = async (e) => {
    e.preventDefault();
    const brand = $('cf-brand').value.trim();
    const model = $('cf-model').value.trim();
    const year = $('cf-year').value.trim();
    const keyInfo = await buildDocId(brand, model, year);
    const docId = existingCar?.docId || keyInfo.docId;

    const payload = {
      docId,
      normalizedKey: keyInfo.key,
      brand,
      brandNormalized: keyInfo.b,
      model,
      modelNormalized: keyInfo.m,
      modelRaw: model,
      year,
      yearNormalized: keyInfo.y,
      side: buildField($('cf-side').value),
      wires: {
        starter: buildField($('cf-starter').value, wirePhotos.starter),
        fuelPump: buildField($('cf-fuelPump').value, wirePhotos.fuelPump),
        ignition: buildField($('cf-ignition').value, wirePhotos.ignition),
        plus: buildField($('cf-plus').value, wirePhotos.plus),
        minus: buildField($('cf-minus').value, wirePhotos.minus),
      },
      canWires: {
        canH: buildField($('cf-canH').value, wirePhotos.canH),
        canL: buildField($('cf-canL').value, wirePhotos.canL),
        canPlus: buildField($('cf-canPlus').value, wirePhotos.canPlus),
        canMinus: buildField($('cf-canMinus').value, wirePhotos.canMinus),
      },
      photoUrl: carPhotos[0] || '',
      photos: carPhotos,
      autoPhotoUrl: existingCar?.autoPhotoUrl || '',
      notes: $('cf-notes').value.trim(),
      isManuallyEdited: true,
      source: 'web',
    };

    if (isModeration) {
      await addDoc(collection(db, 'pending_changes'), {
        type: isEdit ? 'edit' : 'add',
        targetDocId: docId,
        proposedBy: currentUser.login,
        status: 'pending',
        carData: payload,
        createdAt: serverTimestamp(),
        createdAtMillis: Date.now(),
      });
      await logAudit(isEdit ? 'Заявка на правку' : 'Заявка на добавление', `${brand} ${model}`);
      alert('Заявка отправлена администратору');
    } else {
      await setDoc(doc(db, 'car_models', docId), { ...payload, updatedAt: serverTimestamp(), updatedAtMillis: Date.now() }, { merge: true });
      await logAudit(isEdit ? 'Отредактировал модель' : 'Добавил модель', `${brand} ${model}`);
    }
    $('detail-modal').classList.add('hidden');
    await loadData();
  };
  $('detail-modal').classList.remove('hidden');
}

function openTrackerFormModal(existing = null) {
  let photoUrls = Array.isArray(existing?.photoUrls) ? [...existing.photoUrls] : [];
  const renderStarline = (sections) => {
    if (!Array.isArray(sections) || !sections.length) {
      return '<div class="muted">Данных StarLine для этой модели пока нет</div>';
    }
    return sections.map((sec) => `
      <div class="wire-row">
        <strong style="color:var(--primary)">🔗 ${sec.title || 'Подключение'}</strong>
        ${(sec.points || []).map((pt, idx) => `
          <div style="margin-top:8px;padding-top:8px;border-top:1px solid var(--border)">
            ${(sec.points || []).length > 1 ? `<span class="badge" style="margin-bottom:4px;display:inline-block">Вариант ${idx + 1}</span>` : ''}
            ${pt.description ? `<div style="font-weight:700;color:var(--primary);margin-bottom:4px">📍 Где: ${pt.description}</div>` : ''}
            ${pt.commentary ? `<div class="muted" style="margin-bottom:6px">Как / примечание: ${pt.commentary}</div>` : ''}
            ${(pt.wires || []).map((w) => {
              const grad = showColors ? (resolveColorGradient(w.description) || (w.primaryColor ? (w.secondaryColor && w.secondaryColor !== w.primaryColor ? `linear-gradient(90deg, ${w.primaryColor} 65%, ${w.secondaryColor} 65%)` : w.primaryColor) : null)) : null;
              return `<div style="display:flex;justify-content:space-between;align-items:center;margin:4px 0"><span><strong>${w.name}:</strong> ${w.description}</span>${grad ? `<span class="color-dot" style="width:40px;height:13px;background:${grad}"></span>` : ''}</div>`;
            }).join('')}
            ${Array.isArray(pt.photos) && pt.photos.length ? `<div class="tracker-photos" style="margin-top:8px">${pt.photos.map((u) => `<img src="${u}" onclick="window.openLightbox('${u}')" />`).join('')}</div>` : ''}
          </div>
        `).join('')}
      </div>
    `).join('');
  };

  $('modal-body').innerHTML = `
    <h2 style="margin:0 0 12px">${existing ? 'Редактировать трекер' : 'Добавить трекер'}</h2>
    <form id="tracker-form" style="display:flex;flex-direction:column;gap:12px">
      <label><span>Название трекера *</span><input id="tf-title" value="${existing?.title || ''}" required /></label>
      <label><span>Инструкция / команды *</span><textarea id="tf-desc" rows="6" required>${existing?.description || ''}</textarea></label>
      <div>
        <label class="btn-outline small" style="cursor:pointer;flex-direction:row;width:fit-content">+ Загрузить фото <input id="tf-file" type="file" accept="image/*" class="hidden" /></label>
        <div id="tf-photos" class="photo-chip-list"></div>
      </div>
      <div style="display:flex;gap:10px;justify-content:space-between">
        ${existing ? `<button type="button" id="tf-del" class="btn-danger">Удалить</button>` : '<span></span>'}
        <button type="submit" class="btn-primary">Сохранить</button>
      </div>
    </form>
  `;
  const renderP = () => {
    $('tf-photos').innerHTML = photoUrls.map((u, i) => `
      <div class="photo-thumb-box"><img src="${u}" /><div class="photo-thumb-actions"><span></span><button type="button" data-del="${i}">✕</button></div></div>
    `).join('');
    $('tf-photos').querySelectorAll('[data-del]').forEach((b) => {
      b.onclick = () => { photoUrls.splice(Number(b.dataset.del), 1); renderP(); };
    });
  };
  renderP();
  $('tf-file').onchange = async (e) => {
    const f = e.target.files?.[0];
    if (!f) return;
    photoUrls.push(await compressAndUploadWebp(f, 1080, 0.65));
    renderP();
  };
  if (existing) {
    $('tf-del').onclick = async () => {
      await deleteDoc(doc(db, 'tracker_guides', existing.id));
      $('detail-modal').classList.add('hidden');
      await loadData();
    };
  }
  $('tracker-form').onsubmit = async (e) => {
    e.preventDefault();
    const id = existing?.id || `tr_${Date.now()}`;
    await setDoc(doc(db, 'tracker_guides', id), {
      id,
      title: $('tf-title').value.trim(),
      description: $('tf-desc').value.trim(),
      photoUrls,
      updatedAt: serverTimestamp(),
    });
    $('detail-modal').classList.add('hidden');
    await loadData();
  };
  $('detail-modal').classList.remove('hidden');
}

function renderAdminToolbar() {
  const bar = $('admin-toolbar');
  const filtersByTab = {
    requests: [['all', 'Все'], ['add', 'Добавление'], ['edit', 'Редактирование']],
    users: [['all', 'Все'], ['admins', 'Админы'], ['users', 'Пользователи'], ['bound', 'С устройством'], ['blocked', 'Заблокированные']],
    audit: [['all', 'Все'], ['auth', 'Вход и аккаунты'], ['changes', 'База и заявки'], ['security', 'Права и защита']],
  };
  const sortsByTab = {
    requests: [['newest', 'Сначала новые'], ['oldest', 'Сначала старые'], ['author', 'По автору']],
    users: [['role', 'По роли'], ['name', 'По логину'], ['lastLogin', 'По последнему входу']],
    audit: [['newest', 'Сначала новые'], ['oldest', 'Сначала старые'], ['actor', 'По автору']],
  };
  bar.innerHTML = `
    <input id="adm-search" type="search" placeholder="Поиск в разделе..." value="${adminSearch}" style="flex:1;min-width:200px" />
    <select id="adm-filter">${filtersByTab[activeAdminSubtab].map(([id, lbl]) => `<option value="${id}" ${adminFilter === id ? 'selected' : ''}>${lbl}</option>`).join('')}</select>
    <select id="adm-sort">${sortsByTab[activeAdminSubtab].map(([id, lbl]) => `<option value="${id}" ${adminSort === id ? 'selected' : ''}>${lbl}</option>`).join('')}</select>
  `;
  $('adm-search').oninput = (e) => { adminSearch = e.target.value; renderAdmin(); };
  $('adm-filter').onchange = (e) => { adminFilter = e.target.value; renderAdmin(); };
  $('adm-sort').onchange = (e) => { adminSort = e.target.value; renderAdmin(); };
}

async function renderAdmin() {
  const container = $('admin-content');
  container.innerHTML = '<div class="muted">Загрузка...</div>';
  const q = normalizeText(adminSearch);

  if (activeAdminSubtab === 'requests') {
    const snap = await getDocs(query(collection(db, 'pending_changes'), where('status', '==', 'pending')));
    let list = snap.docs.map((d) => ({ id: d.id, ...d.data() })).filter((r) => {
      if (adminFilter === 'add' && r.type !== 'add') return false;
      if (adminFilter === 'edit' && r.type === 'add') return false;
      if (!q) return true;
      return normalizeText(`${r.carData?.brand} ${r.carData?.model} ${r.proposedBy}`).includes(q);
    });
    list.sort((a, b) => {
      if (adminSort === 'oldest') return (a.createdAtMillis || 0) - (b.createdAtMillis || 0);
      if (adminSort === 'author') return (a.proposedBy || '').localeCompare(b.proposedBy || '');
      return (b.createdAtMillis || 0) - (a.createdAtMillis || 0);
    });
    if (!list.length) {
      container.innerHTML = '<div class="muted">Новых заявок нет</div>';
      return;
    }
    container.innerHTML = '';
    list.forEach((req) => {
      const car = req.carData || {};
      const existing = req.type !== 'add' ? allModels.find((m) => m.docId === req.targetDocId) : null;
      const row = document.createElement('div');
      row.className = 'admin-item';
      row.innerHTML = `
        <div style="flex:1">
          <strong>${car.brand || ''} ${car.model || ''}</strong> (${req.type === 'add' ? 'Добавление' : 'Правка'})
          <div class="muted">От: ${req.proposedBy || '—'} • ${formatDateTime(req.createdAtMillis)}</div>
          ${existing ? `<div class="diff-box">Сторона: ${existing.side?.raw || '—'} → ${car.side?.raw || '—'}</div>` : ''}
        </div>
        <div style="display:flex;gap:8px">
          <button class="btn-outline small preview-btn">Просмотр</button>
          <button class="btn-outline small reject-btn">Отклонить</button>
          <button class="btn-primary small approve-btn">Одобрить</button>
        </div>
      `;
      row.querySelector('.preview-btn').onclick = () => openCarModal({ ...car, docId: req.targetDocId || car.docId });
      row.querySelector('.approve-btn').onclick = async () => {
        await setDoc(doc(db, 'car_models', car.docId), { ...car, updatedAt: serverTimestamp(), approvedBy: currentUser.login }, { merge: true });
        await setDoc(doc(db, 'pending_changes', req.id), { status: 'approved', reviewedBy: currentUser.login, reviewedAt: serverTimestamp() }, { merge: true });
        await logAudit('Одобрил заявку', `${car.brand} ${car.model} (от ${req.proposedBy})`);
        await loadData();
        renderAdmin();
      };
      row.querySelector('.reject-btn').onclick = async () => {
        const proposedUrls = extractCloudinaryUrls(car);
        const existingUrls = existing ? extractCloudinaryUrls(existing) : new Set();
        const toDelete = [...proposedUrls].filter((u) => !existingUrls.has(u));
        if (toDelete.length) {
          await addDoc(collection(db, 'media_cleanup_queue'), {
            urls: toDelete,
            reason: 'rejected_change',
            rejectedBy: currentUser.login,
            createdAt: serverTimestamp(),
          });
        }
        await deleteDoc(doc(db, 'pending_changes', req.id));
        await logAudit('Отклонил заявку', `${car.brand} ${car.model} (от ${req.proposedBy})`);
        await loadData();
        renderAdmin();
      };
      container.appendChild(row);
    });
  } else if (activeAdminSubtab === 'users') {
    const snap = await getDocs(collection(db, 'app_users'));
    let users = snap.docs.map((d) => ({ docId: d.id, ...d.data() })).filter((u) => {
      if (adminFilter === 'admins' && u.role !== 'admin' && u.role !== 'super_admin') return false;
      if (adminFilter === 'users' && (u.role === 'admin' || u.role === 'super_admin')) return false;
      if (adminFilter === 'blocked' && !u.isBlocked) return false;
      if (adminFilter === 'bound' && !u.activeDeviceId) return false;
      if (!q) return true;
      return normalizeText(`${u.login} ${u.deviceName} ${u.role}`).includes(q);
    });
    users.sort((a, b) => {
      if (adminSort === 'name') return (a.loginNormalized || '').localeCompare(b.loginNormalized || '');
      if (adminSort === 'lastLogin') return (b.lastLoginMillis || 0) - (a.lastLoginMillis || 0);
      const r = { super_admin: 0, admin: 1, user: 2 };
      return (r[a.role] ?? 2) - (r[b.role] ?? 2) || (a.loginNormalized || '').localeCompare(b.loginNormalized || '');
    });
    container.innerHTML = '';
    users.forEach((u) => {
      const row = document.createElement('div');
      row.className = 'admin-item';
      const maxDev = u.maxDevices || 1;
      const devCount = Array.isArray(u.devices) ? u.devices.length : (u.activeDeviceId ? 1 : 0);
      row.innerHTML = `
        <div>
          <strong>${u.login}</strong> (${u.role}) ${u.isBlocked ? '🚫 Заблокирован' : ''}
          <div class="muted">${u.deviceName || 'Свободно'} • ${u.permissions?.allowMultipleDevices || u.role === 'super_admin' ? '∞' : `${devCount}/${maxDev}`} устр. • ${u.expiresAtMillis > 0 ? `До ${formatDate(u.expiresAtMillis)}` : 'Бессрочно'}</div>
        </div>
        ${u.role !== 'super_admin' ? `<button class="btn-outline small edit-u">⚙️ Настроить</button>` : ''}
      `;
      const btn = row.querySelector('.edit-u');
      if (btn) btn.onclick = () => openUserEditorModal(u);
      container.appendChild(row);
    });
  } else {
    let auditCursor = null;
    let auditHasMore = false;
    const allAuditDocs = [];

    const renderAuditRows = () => {
      let logs = allAuditDocs.map((d) => d.data()).filter((l) => {
        const act = normalizeText(l.action);
        if (adminFilter === 'auth' && !['вход', 'выход', 'устройств', 'пользовател', 'блок', 'парол'].some((k) => act.includes(k))) return false;
        if (adminFilter === 'changes' && !['модел', 'заяв', 'импорт', 'одобр', 'отклон', 'добав', 'редакт', 'удал', 'action'].some((k) => act.includes(k))) return false;
        if (adminFilter === 'security' && !['скрин', 'копир', 'прав', 'доступ', 'роль', 'парол'].some((k) => act.includes(k))) return false;
        if (!q) return true;
        return normalizeText(`${l.actorLogin} ${l.action} ${l.target}`).includes(q);
      });
      if (adminSort === 'oldest') logs.reverse();
      container.innerHTML = `<div class="muted" style="margin-bottom:8px">Показано событий: ${logs.length}</div>`;
      logs.forEach((l) => {
        const row = document.createElement('div');
        row.className = 'admin-item';
        row.innerHTML = `<div><strong>${l.actorLogin}:</strong> ${l.action} <span class="muted">${l.target || ''}</span></div><span class="muted">${formatDateTime(l.timestampMillis)}</span>`;
        container.appendChild(row);
      });
      if (auditHasMore) {
        const moreBtn = document.createElement('button');
        moreBtn.className = 'btn-outline small';
        moreBtn.textContent = 'Загрузить ещё 25';
        moreBtn.onclick = loadNextAuditPage;
        container.appendChild(moreBtn);
      }
    };

    const loadNextAuditPage = async () => {
      const qRef = auditCursor
        ? query(collection(db, 'audit_logs'), orderBy('timestamp', 'desc'), startAfter(auditCursor), limit(25))
        : query(collection(db, 'audit_logs'), orderBy('timestamp', 'desc'), limit(25));
      const snap = await getDocs(qRef);
      allAuditDocs.push(...snap.docs);
      auditCursor = snap.docs.length ? snap.docs[snap.docs.length - 1] : auditCursor;
      auditHasMore = snap.docs.length === 25;
      renderAuditRows();
    };

    await loadNextAuditPage();
  }
}

function openCreateUserModal() {
  const genPass = () => {
    const chars = 'abcdefghjkmnpqrstuvwxyz23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
    return Array.from(crypto.getRandomValues(new Uint8Array(8)), (x) => chars[x % chars.length]).join('');
  };
  const renderStarline = (sections) => {
    if (!Array.isArray(sections) || !sections.length) {
      return '<div class="muted">Данных StarLine для этой модели пока нет</div>';
    }
    return sections.map((sec) => `
      <div class="wire-row">
        <strong style="color:var(--primary)">🔗 ${sec.title || 'Подключение'}</strong>
        ${(sec.points || []).map((pt, idx) => `
          <div style="margin-top:8px;padding-top:8px;border-top:1px solid var(--border)">
            ${(sec.points || []).length > 1 ? `<span class="badge" style="margin-bottom:4px;display:inline-block">Вариант ${idx + 1}</span>` : ''}
            ${pt.description ? `<div style="font-weight:700;color:var(--primary);margin-bottom:4px">📍 Где: ${pt.description}</div>` : ''}
            ${pt.commentary ? `<div class="muted" style="margin-bottom:6px">Как / примечание: ${pt.commentary}</div>` : ''}
            ${(pt.wires || []).map((w) => {
              const grad = showColors ? (resolveColorGradient(w.description) || (w.primaryColor ? (w.secondaryColor && w.secondaryColor !== w.primaryColor ? `linear-gradient(90deg, ${w.primaryColor} 65%, ${w.secondaryColor} 65%)` : w.primaryColor) : null)) : null;
              return `<div style="display:flex;justify-content:space-between;align-items:center;margin:4px 0"><span><strong>${w.name}:</strong> ${w.description}</span>${grad ? `<span class="color-dot" style="width:40px;height:13px;background:${grad}"></span>` : ''}</div>`;
            }).join('')}
            ${Array.isArray(pt.photos) && pt.photos.length ? `<div class="tracker-photos" style="margin-top:8px">${pt.photos.map((u) => `<img src="${u}" onclick="window.openLightbox('${u}')" />`).join('')}</div>` : ''}
          </div>
        `).join('')}
      </div>
    `).join('');
  };

  $('modal-body').innerHTML = `
    <h2 style="margin:0 0 14px">Создать пользователя</h2>
    <form id="cu-form" style="display:flex;flex-direction:column;gap:12px">
      <label><span>Логин *</span><input id="cu-login" required /></label>
      <div style="display:flex;gap:8px;align-items:flex-end">
        <label style="flex:1"><span>Пароль * (мин. 4 символа)</span><input id="cu-pass" required /></label>
        <button type="button" id="cu-gen" class="btn-outline">🎲 Сгенерировать</button>
      </div>
      ${currentUser.role === 'super_admin' ? `
      <label><span>Роль</span><select id="cu-role"><option value="user">Пользователь</option><option value="admin">Админ</option></select></label>` : ''}
      <label><span>Срок доступа</span>
        <select id="cu-exp">
          <option value="0">Бессрочно</option>
          <option value="30">1 месяц</option>
          <option value="90">3 месяца</option>
          <option value="365">1 год</option>
        </select>
      </label>
      <button type="submit" class="btn-primary">Создать</button>
    </form>
  `;
  $('cu-gen').onclick = () => { $('cu-pass').value = genPass(); };
  $('cu-form').onsubmit = async (e) => {
    e.preventDefault();
    const login = $('cu-login').value.trim();
    const norm = normalizeText(login);
    const pass = $('cu-pass').value;
    if (pass.length < 4) return alert('Пароль минимум 4 символа');
    const role = $('cu-role')?.value || 'user';
    const days = Number($('cu-exp').value);
    const expiresAtMillis = days > 0 ? Date.now() + days * 86400000 : 0;
    const hash = await sha256Hex(`infowire_v1:${pass}`);
    await setDoc(doc(db, 'app_users', norm), {
      login,
      loginNormalized: norm,
      passwordHash: hash,
      role,
      isBlocked: false,
      activeDeviceId: '',
      deviceName: '',
      devices: [],
      maxDevices: 1,
      lastLoginMillis: 0,
      expiresAtMillis,
      permissions: role === 'admin'
        ? { canViewCars: true, canProposeAdd: true, canProposeEdit: true, canDirectEdit: true, canDeleteCar: true, canUploadPhotos: true, canViewTrackers: true, canEditTrackers: true, canSyncDatabase: true, canViewImportLogs: true, canManageUsers: true, canApproveChanges: true, canCopyData: true, canScreenshot: false, allowMultipleDevices: false }
        : { canViewCars: true, canProposeAdd: true, canProposeEdit: true, canDirectEdit: false, canDeleteCar: false, canUploadPhotos: true, canViewTrackers: true, canEditTrackers: false, canSyncDatabase: true, canViewImportLogs: false, canManageUsers: false, canApproveChanges: false, canCopyData: false, canScreenshot: false, allowMultipleDevices: false },
      createdAt: serverTimestamp(),
    });
    await logAudit('Создал пользователя', `${login} (${role})`);

    const msg = [
      'Доступ к приложению InfoWire:',
      `Логин: ${login}`,
      `Пароль: ${pass}`,
      `Срок действия: ${expiresAtMillis ? `До ${formatDate(expiresAtMillis)}` : 'Бессрочно'}`,
      'Скачать приложение: https://github.com/f4est/InfoWire/releases/latest/download/app-release.apk',
      'Важно: логин привязывается к 1 устройству при первом входе.',
    ].join('\n');

    const renderStarline = (sections) => {
    if (!Array.isArray(sections) || !sections.length) {
      return '<div class="muted">Данных StarLine для этой модели пока нет</div>';
    }
    return sections.map((sec) => `
      <div class="wire-row">
        <strong style="color:var(--primary)">🔗 ${sec.title || 'Подключение'}</strong>
        ${(sec.points || []).map((pt, idx) => `
          <div style="margin-top:8px;padding-top:8px;border-top:1px solid var(--border)">
            ${(sec.points || []).length > 1 ? `<span class="badge" style="margin-bottom:4px;display:inline-block">Вариант ${idx + 1}</span>` : ''}
            ${pt.description ? `<div style="font-weight:700;color:var(--primary);margin-bottom:4px">📍 Где: ${pt.description}</div>` : ''}
            ${pt.commentary ? `<div class="muted" style="margin-bottom:6px">Как / примечание: ${pt.commentary}</div>` : ''}
            ${(pt.wires || []).map((w) => {
              const grad = showColors ? (resolveColorGradient(w.description) || (w.primaryColor ? (w.secondaryColor && w.secondaryColor !== w.primaryColor ? `linear-gradient(90deg, ${w.primaryColor} 65%, ${w.secondaryColor} 65%)` : w.primaryColor) : null)) : null;
              return `<div style="display:flex;justify-content:space-between;align-items:center;margin:4px 0"><span><strong>${w.name}:</strong> ${w.description}</span>${grad ? `<span class="color-dot" style="width:40px;height:13px;background:${grad}"></span>` : ''}</div>`;
            }).join('')}
            ${Array.isArray(pt.photos) && pt.photos.length ? `<div class="tracker-photos" style="margin-top:8px">${pt.photos.map((u) => `<img src="${u}" onclick="window.openLightbox('${u}')" />`).join('')}</div>` : ''}
          </div>
        `).join('')}
      </div>
    `).join('');
  };

  $('modal-body').innerHTML = `
      <h2 style="margin:0 0 12px">Данные клиента готовы</h2>
      <pre class="wire-row" style="white-space:pre-wrap">${msg}</pre>
      <button id="copy-cred-btn" class="btn-primary">📋 Скопировать для клиента</button>
    `;
    $('copy-cred-btn').onclick = () => {
      navigator.clipboard.writeText(msg);
      $('detail-modal').classList.add('hidden');
      renderAdmin();
    };
  };
  $('detail-modal').classList.remove('hidden');
}

function openUserEditorModal(u) {
  let maxDevices = u.maxDevices || 1;
  let expiresAtMillis = u.expiresAtMillis || 0;
  const perms = { ...(u.permissions || {}) };

  const renderStarline = (sections) => {
    if (!Array.isArray(sections) || !sections.length) {
      return '<div class="muted">Данных StarLine для этой модели пока нет</div>';
    }
    return sections.map((sec) => `
      <div class="wire-row">
        <strong style="color:var(--primary)">🔗 ${sec.title || 'Подключение'}</strong>
        ${(sec.points || []).map((pt, idx) => `
          <div style="margin-top:8px;padding-top:8px;border-top:1px solid var(--border)">
            ${(sec.points || []).length > 1 ? `<span class="badge" style="margin-bottom:4px;display:inline-block">Вариант ${idx + 1}</span>` : ''}
            ${pt.description ? `<div style="font-weight:700;color:var(--primary);margin-bottom:4px">📍 Где: ${pt.description}</div>` : ''}
            ${pt.commentary ? `<div class="muted" style="margin-bottom:6px">Как / примечание: ${pt.commentary}</div>` : ''}
            ${(pt.wires || []).map((w) => {
              const grad = showColors ? (resolveColorGradient(w.description) || (w.primaryColor ? (w.secondaryColor && w.secondaryColor !== w.primaryColor ? `linear-gradient(90deg, ${w.primaryColor} 65%, ${w.secondaryColor} 65%)` : w.primaryColor) : null)) : null;
              return `<div style="display:flex;justify-content:space-between;align-items:center;margin:4px 0"><span><strong>${w.name}:</strong> ${w.description}</span>${grad ? `<span class="color-dot" style="width:40px;height:13px;background:${grad}"></span>` : ''}</div>`;
            }).join('')}
            ${Array.isArray(pt.photos) && pt.photos.length ? `<div class="tracker-photos" style="margin-top:8px">${pt.photos.map((u) => `<img src="${u}" onclick="window.openLightbox('${u}')" />`).join('')}</div>` : ''}
          </div>
        `).join('')}
      </div>
    `).join('');
  };

  $('modal-body').innerHTML = `
    <h2 style="margin:0 0 14px">${u.login}</h2>
    <div style="display:flex;gap:8px;flex-wrap:wrap;margin-bottom:14px">
      <button id="eu-reset-dev" class="btn-outline small">📱 Сбросить устройство</button>
      <button id="eu-minus-dev" class="btn-outline small">-</button>
      <span id="eu-dev-lbl" class="stat-pill">Мест: ${maxDevices}</span>
      <button id="eu-plus-dev" class="btn-outline small">+1 место</button>
    </div>
    ${currentUser.role === 'super_admin' ? `
    <label style="margin-bottom:12px"><span>Роль</span><select id="eu-role"><option value="user" ${u.role === 'user' ? 'selected' : ''}>Пользователь</option><option value="admin" ${u.role === 'admin' ? 'selected' : ''}>Админ</option></select></label>` : ''}
    <label class="chip-toggle" style="margin-bottom:12px"><input type="checkbox" id="eu-blocked" ${u.isBlocked ? 'checked' : ''} /> Заблокировать аккаунт</label>
    <div style="margin-bottom:12px">
      <div id="eu-exp-lbl" style="font-weight:700;margin-bottom:6px">Доступ: ${expiresAtMillis ? `до ${formatDate(expiresAtMillis)}` : 'бессрочно'}</div>
      <div style="display:flex;gap:6px;flex-wrap:wrap">
        <button type="button" class="btn-outline small" data-days="0">Бессрочно</button>
        <button type="button" class="btn-outline small" data-days="30">+30 дней</button>
        <button type="button" class="btn-outline small" data-days="90">+90 дней</button>
        <button type="button" class="btn-outline small" data-days="365">+1 год</button>
      </div>
    </div>
    <label style="margin-bottom:12px"><span>Новый пароль (если нужно сменить)</span><input id="eu-new-pass" type="text" /></label>
    <h3>Права доступа</h3>
    <div class="perm-grid">
      ${PERM_LABELS.map(([k, lbl]) => `
        <label class="chip-toggle"><input type="checkbox" data-perm="${k}" ${perms[k] ? 'checked' : ''} /> ${lbl}</label>
      `).join('')}
    </div>
    <div style="display:flex;justify-content:space-between;margin-top:16px">
      <button id="eu-delete" class="btn-danger">Удалить</button>
      <button id="eu-save" class="btn-primary">Сохранить</button>
    </div>
  `;

  $('eu-reset-dev').onclick = async () => {
    await setDoc(doc(db, 'app_users', u.docId), { activeDeviceId: '', deviceName: '', devices: [] }, { merge: true });
    await logAudit('Сбросил устройство', u.login);
    $('detail-modal').classList.add('hidden');
    renderAdmin();
  };
  $('eu-minus-dev').onclick = () => { if (maxDevices > 1) { maxDevices--; $('eu-dev-lbl').textContent = `Мест: ${maxDevices}`; } };
  $('eu-plus-dev').onclick = () => { maxDevices++; $('eu-dev-lbl').textContent = `Мест: ${maxDevices}`; };
  $('modal-body').querySelectorAll('[data-days]').forEach((b) => {
    b.onclick = () => {
      const d = Number(b.dataset.days);
      if (d === 0) expiresAtMillis = 0;
      else {
        const base = expiresAtMillis > Date.now() ? expiresAtMillis : Date.now();
        expiresAtMillis = base + d * 86400000;
      }
      $('eu-exp-lbl').textContent = `Доступ: ${expiresAtMillis ? `до ${formatDate(expiresAtMillis)}` : 'бессрочно'}`;
    };
  });
  $('eu-delete').onclick = async () => {
    if (!confirm(`Удалить пользователя ${u.login}?`)) return;
    await deleteDoc(doc(db, 'app_users', u.docId));
    await logAudit('Удалил пользователя', u.login);
    $('detail-modal').classList.add('hidden');
    renderAdmin();
  };
  $('eu-save').onclick = async () => {
    const nextPerms = {};
    $('modal-body').querySelectorAll('[data-perm]').forEach((cb) => { nextPerms[cb.dataset.perm] = cb.checked; });
    const patch = {
      role: $('eu-role')?.value || u.role,
      isBlocked: $('eu-blocked').checked,
      maxDevices,
      expiresAtMillis,
      permissions: nextPerms,
    };
    if (!nextPerms.allowMultipleDevices && Array.isArray(u.devices)) {
      const kept = u.devices.slice(0, maxDevices);
      patch.devices = kept;
      patch.activeDeviceId = kept[0]?.deviceId || '';
      patch.deviceName = kept[0]?.deviceName || '';
    }
    const np = $('eu-new-pass').value.trim();
    if (np.length >= 4) patch.passwordHash = await sha256Hex(`infowire_v1:${np}`);
    await setDoc(doc(db, 'app_users', u.docId), patch, { merge: true });
    await logAudit('Изменил права/статус', u.login);
    $('detail-modal').classList.add('hidden');
    renderAdmin();
  };
  $('detail-modal').classList.remove('hidden');
}

window.openLightbox = (url) => {
  $('lightbox-img').src = url;
  $('lightbox').classList.remove('hidden');
};

$('lightbox-close').onclick = () => $('lightbox').classList.add('hidden');
$('lightbox').onclick = (e) => { if (e.target === $('lightbox')) $('lightbox').classList.add('hidden'); };
$('modal-close').onclick = () => $('detail-modal').classList.add('hidden');
document.querySelector('.modal-backdrop').onclick = () => $('detail-modal').classList.add('hidden');

$('theme-toggle').onclick = () => {
  const html = document.documentElement;
  html.setAttribute('data-theme', html.getAttribute('data-theme') === 'dark' ? 'light' : 'dark');
};

$('logout-btn').onclick = async () => {
  const uid = auth.currentUser?.uid;
  if (uid) await deleteDoc(doc(db, 'auth_sessions', uid)).catch(() => {});
  localStorage.removeItem('infowire_web_login');
  localStorage.removeItem('infowire_web_pass_hash');
  location.reload();
};

$('refresh-btn').onclick = () => loadData();
$('add-car-btn').onclick = () => openCarFormModal();
$('add-tracker-btn').onclick = () => openTrackerFormModal();
$('create-user-btn').onclick = openCreateUserModal;
$('open-actions-btn').onclick = async () => {
  const secSnap = await getDoc(doc(db, 'app_settings', 'admin_secrets')).catch(() => null);
  let savedToken = secSnap?.exists() ? (secSnap.data()?.githubActionsToken || '') : '';
  const workflows = [
    ['daily-sheet-sync.yml', '📊 Импорт Google Таблицы'],
    ['sync-starline.yml', '🔗 Синхронизация StarLine'],
    ['compress-cloudinary.yml', '🗜️ Сжатие и очистка Cloudinary'],
    ['backup-firestore.yml', '💾 Бэкап базы данных'],
    ['android-release.yml', '🤖 Сборка нового APK'],
  ];
  const renderStarline = (sections) => {
    if (!Array.isArray(sections) || !sections.length) {
      return '<div class="muted">Данных StarLine для этой модели пока нет</div>';
    }
    return sections.map((sec) => `
      <div class="wire-row">
        <strong style="color:var(--primary)">🔗 ${sec.title || 'Подключение'}</strong>
        ${(sec.points || []).map((pt, idx) => `
          <div style="margin-top:8px;padding-top:8px;border-top:1px solid var(--border)">
            ${(sec.points || []).length > 1 ? `<span class="badge" style="margin-bottom:4px;display:inline-block">Вариант ${idx + 1}</span>` : ''}
            ${pt.description ? `<div style="font-weight:700;color:var(--primary);margin-bottom:4px">📍 Где: ${pt.description}</div>` : ''}
            ${pt.commentary ? `<div class="muted" style="margin-bottom:6px">Как / примечание: ${pt.commentary}</div>` : ''}
            ${(pt.wires || []).map((w) => {
              const grad = showColors ? (resolveColorGradient(w.description) || (w.primaryColor ? (w.secondaryColor && w.secondaryColor !== w.primaryColor ? `linear-gradient(90deg, ${w.primaryColor} 65%, ${w.secondaryColor} 65%)` : w.primaryColor) : null)) : null;
              return `<div style="display:flex;justify-content:space-between;align-items:center;margin:4px 0"><span><strong>${w.name}:</strong> ${w.description}</span>${grad ? `<span class="color-dot" style="width:40px;height:13px;background:${grad}"></span>` : ''}</div>`;
            }).join('')}
            ${Array.isArray(pt.photos) && pt.photos.length ? `<div class="tracker-photos" style="margin-top:8px">${pt.photos.map((u) => `<img src="${u}" onclick="window.openLightbox('${u}')" />`).join('')}</div>` : ''}
          </div>
        `).join('')}
      </div>
    `).join('');
  };

  $('modal-body').innerHTML = `
    <h2 style="margin:0 0 12px">Запуск GitHub Actions</h2>
    <div style="display:flex;gap:8px;margin-bottom:14px">
      <input id="gh-token-inp" type="password" value="${savedToken}" placeholder="GitHub Token (Actions: Read & write)" style="flex:1" />
      <button id="gh-token-save" class="btn-outline small">Сохранить</button>
    </div>
    <div style="display:flex;flex-direction:column;gap:8px">
      ${workflows.map(([file, title]) => `
        <div class="admin-item" style="margin:0">
          <strong>${title}</strong>
          <button class="btn-primary small run-wf-btn" data-wf="${file}">▶ Запустить</button>
        </div>
      `).join('')}
    </div>
  `;
  $('gh-token-save').onclick = async () => {
    savedToken = $('gh-token-inp').value.trim();
    await setDoc(doc(db, 'app_settings', 'admin_secrets'), { githubActionsToken: savedToken, updatedAt: serverTimestamp() }, { merge: true });
    alert('Токен сохранён');
  };
  $('modal-body').querySelectorAll('.run-wf-btn').forEach((btn) => {
    btn.onclick = async () => {
      const token = $('gh-token-inp').value.trim() || savedToken;
      if (!token) return alert('Сначала укажите GitHub Token');
      btn.disabled = true;
      btn.textContent = '⏳ Запуск...';
      const wf = btn.dataset.wf;
      const res = await fetch(`https://api.github.com/repos/f4est/InfoWire/actions/workflows/${wf}/dispatches`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${token}`,
          Accept: 'application/vnd.github+json',
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({ ref: 'main' }),
      });
      if (res.ok) {
        await new Promise((r) => setTimeout(r, 2000));
        let statusText = 'В очереди (204 OK)';
        try {
          const runsRes = await fetch(`https://api.github.com/repos/f4est/InfoWire/actions/workflows/${wf}/runs?per_page=1`, {
            headers: { Authorization: `Bearer ${token}`, Accept: 'application/vnd.github+json' },
          });
          if (runsRes.ok) {
            const rJson = await runsRes.json();
            const run = rJson.workflow_runs?.[0];
            if (run) statusText = `#${run.run_number} • ${run.status}`;
          }
        } catch {}
        await logAudit('Запустил GitHub Action', `${wf} (${statusText})`);
        btn.textContent = `✅ ${statusText}`;
      } else {
        btn.textContent = `❌ Ошибка (${res.status})`;
      }
      btn.disabled = false;
    };
  });
  $('detail-modal').classList.remove('hidden');
};
$('reload-sync-logs-btn').onclick = loadSyncLogs;
$('open-incomplete-btn').onclick = () => { showIncompleteOnly = true; renderPicker(); };

$('global-watermark-toggle').onchange = async (e) => {
  await setDoc(doc(db, 'app_settings', 'global'), {
    watermarkEnabled: e.target.checked,
    updatedBy: currentUser.login,
    updatedAt: serverTimestamp(),
  }, { merge: true });
};

$('brand-logo-file').onchange = async (e) => {
  const f = e.target.files?.[0];
  if (!f || !selectedPickerBrand) return;
  const url = await compressAndUploadWebp(f, 360, 0.65);
  const key = normalizeText(selectedPickerBrand);
  await setDoc(doc(db, 'brand_logos', key), { brand: selectedPickerBrand, photoUrl: url, updatedAt: serverTimestamp() });
  brandLogos[key] = url;
  renderPicker();
};

$('change-own-pass-btn').onclick = () => {
  const renderStarline = (sections) => {
    if (!Array.isArray(sections) || !sections.length) {
      return '<div class="muted">Данных StarLine для этой модели пока нет</div>';
    }
    return sections.map((sec) => `
      <div class="wire-row">
        <strong style="color:var(--primary)">🔗 ${sec.title || 'Подключение'}</strong>
        ${(sec.points || []).map((pt, idx) => `
          <div style="margin-top:8px;padding-top:8px;border-top:1px solid var(--border)">
            ${(sec.points || []).length > 1 ? `<span class="badge" style="margin-bottom:4px;display:inline-block">Вариант ${idx + 1}</span>` : ''}
            ${pt.description ? `<div style="font-weight:700;color:var(--primary);margin-bottom:4px">📍 Где: ${pt.description}</div>` : ''}
            ${pt.commentary ? `<div class="muted" style="margin-bottom:6px">Как / примечание: ${pt.commentary}</div>` : ''}
            ${(pt.wires || []).map((w) => {
              const grad = showColors ? (resolveColorGradient(w.description) || (w.primaryColor ? (w.secondaryColor && w.secondaryColor !== w.primaryColor ? `linear-gradient(90deg, ${w.primaryColor} 65%, ${w.secondaryColor} 65%)` : w.primaryColor) : null)) : null;
              return `<div style="display:flex;justify-content:space-between;align-items:center;margin:4px 0"><span><strong>${w.name}:</strong> ${w.description}</span>${grad ? `<span class="color-dot" style="width:40px;height:13px;background:${grad}"></span>` : ''}</div>`;
            }).join('')}
            ${Array.isArray(pt.photos) && pt.photos.length ? `<div class="tracker-photos" style="margin-top:8px">${pt.photos.map((u) => `<img src="${u}" onclick="window.openLightbox('${u}')" />`).join('')}</div>` : ''}
          </div>
        `).join('')}
      </div>
    `).join('');
  };

  $('modal-body').innerHTML = `
    <h2 style="margin:0 0 12px">Сменить пароль</h2>
    <form id="cp-form" style="display:flex;flex-direction:column;gap:12px">
      <label><span>Текущий пароль</span><input id="cp-old" type="password" required /></label>
      <label><span>Новый пароль (мин. 4 символа)</span><input id="cp-new" type="password" required /></label>
      <button type="submit" class="btn-primary">Сохранить</button>
    </form>
  `;
  $('cp-form').onsubmit = async (e) => {
    e.preventDefault();
    const oldHash = await sha256Hex(`infowire_v1:${$('cp-old').value}`);
    if (oldHash !== currentUser.passwordHash) return alert('Текущий пароль неверен');
    const np = $('cp-new').value.trim();
    if (np.length < 4) return alert('Минимум 4 символа');
    const newHash = await sha256Hex(`infowire_v1:${np}`);
    await setDoc(doc(db, 'app_users', currentUser.loginNormalized), { passwordHash: newHash }, { merge: true });
    currentUser.passwordHash = newHash;
    localStorage.setItem('infowire_web_pass_hash', newHash);
    await logAudit('Сменил пароль', currentUser.login);
    $('detail-modal').classList.add('hidden');
    alert('Пароль изменён');
  };
  $('detail-modal').classList.remove('hidden');
};

let _webSearchTimer = null;
$('global-search').oninput = () => {
  clearTimeout(_webSearchTimer);
  _webSearchTimer = setTimeout(() => {
    renderCatalog();
    renderPicker();
    renderTrackers();
  }, 150);
};
$('brand-filter').onchange = renderCatalog;
$('side-filter').onchange = renderCatalog;
$('year-min').oninput = renderCatalog;
$('year-max').oninput = renderCatalog;
$('sort-select').onchange = renderCatalog;
$('only-photo-filter').onchange = renderCatalog;
$('can-filter-select').onchange = renderCatalog;
$('density-select').onchange = renderCatalog;
$('show-photos-toggle').onchange = renderCatalog;
$('show-colors-toggle').onchange = renderCatalog;
$('hide-empty-toggle').onchange = renderCatalog;
$('font-scale-slider').oninput = (e) => {
  const pct = Number(e.target.value);
  $('font-scale-val').textContent = `${pct}%`;
  document.documentElement.style.setProperty('--font-scale', String(pct / 100));
};

$('reset-filters-btn').onclick = () => {
  $('global-search').value = '';
  $('brand-filter').value = '';
  $('side-filter').value = '';
  $('year-min').value = '';
  $('year-max').value = '';
  $('only-photo-filter').checked = false;
  $('can-filter-select').value = 'withoutCan';
  renderCatalog();
};
$('picker-back-btn').onclick = () => { selectedPickerBrand = null; showIncompleteOnly = false; renderPicker(); };

document.querySelectorAll('.nav-item').forEach((btn) => {
  btn.onclick = () => {
    document.querySelectorAll('.nav-item').forEach((b) => b.classList.remove('active'));
    document.querySelectorAll('.tab-panel').forEach((p) => p.classList.remove('active'));
    btn.classList.add('active');
    const tab = btn.dataset.tab;
    $(`tab-${tab}`).classList.add('active');
    if (tab === 'admin') { renderAdminToolbar(); renderAdmin(); }
  };
});

document.querySelectorAll('.admin-subtab').forEach((btn) => {
  btn.onclick = () => {
    document.querySelectorAll('.admin-subtab').forEach((b) => b.classList.remove('active'));
    btn.classList.add('active');
    activeAdminSubtab = btn.dataset.sub;
    adminFilter = 'all';
    adminSearch = '';
    renderAdminToolbar();
    renderAdmin();
  };
});

$('login-form').onsubmit = async (e) => {
  e.preventDefault();
  const errBox = $('login-error');
  errBox.classList.add('hidden');
  $('login-btn').disabled = true;
  try {
    await handleLogin($('login-input').value, $('password-input').value);
  } catch (err) {
    errBox.textContent = err.message || 'Ошибка входа';
    errBox.classList.remove('hidden');
  } finally {
    $('login-btn').disabled = false;
  }
};

(async () => {
  try {
    await initFirebase();
    await tryRestoreSession();
  } catch (err) {
    const errBox = $('login-error');
    errBox.textContent = err.message;
    errBox.classList.remove('hidden');
  }
})();
