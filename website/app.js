import { initializeApp } from 'https://www.gstatic.com/firebasejs/11.1.0/firebase-app.js';
import { getAuth, signInAnonymously } from 'https://www.gstatic.com/firebasejs/11.1.0/firebase-auth.js';
import {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  getFirestore,
  limit,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  where,
} from 'https://www.gstatic.com/firebasejs/11.1.0/firebase-firestore.js';

const $ = (id) => document.getElementById(id);

let db;
let auth;
let currentUser = null;
let allModels = [];
let trackerGuides = [];
let brandLogos = {};
let selectedPickerBrand = null;
let showIncompleteOnly = false;
let activeAdminSubtab = 'requests';

function normalizeText(value) {
  return String(value || '')
    .trim()
    .toLowerCase()
    .replaceAll('ё', 'е')
    .replace(/[–—−]/g, '-')
    .replace(/\s+/g, ' ');
}

async function sha256Hex(input) {
  const buf = new TextEncoder().encode(input);
  const hash = await crypto.subtle.digest('SHA-256', buf);
  return Array.from(new Uint8Array(hash))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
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

function getCarPhotos(car) {
  const list = [];
  if (car.photoUrl) list.push(car.photoUrl);
  if (Array.isArray(car.photos)) {
    for (const p of car.photos) {
      if (p && !list.includes(p)) list.push(p);
    }
  }
  if (!list.length && car.autoPhotoUrl) list.push(car.autoPhotoUrl);
  return list;
}

function isCarIncomplete(car) {
  const w = car.wires || {};
  const c = car.canWires || {};
  const has = (f) => f && ((f.raw || '').trim() || (f.photoUrl || '').trim());
  return (
    !has(w.starter) &&
    !has(w.fuelPump) &&
    !has(w.ignition) &&
    !has(w.plus) &&
    !has(w.minus) &&
    !has(c.canH) &&
    !has(c.canL) &&
    !has(c.canPlus) &&
    !has(c.canMinus)
  );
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
  const perms = user.role === 'super_admin' ? { canDirectEdit: true, canEditTrackers: true, canManageUsers: true, canApproveChanges: true } : (user.permissions || {});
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

  if (currentUser.role === 'super_admin' || currentUser.role === 'admin' || currentUser.permissions?.canApproveChanges) {
    const pSnap = await getDocs(query(collection(db, 'pending_changes'), where('status', '==', 'pending')));
    const badge = $('pending-badge');
    if (pSnap.size > 0) {
      badge.textContent = String(pSnap.size);
      badge.classList.remove('hidden');
    } else {
      badge.classList.add('hidden');
    }
  }

  populateBrandSelect();
  renderCatalog();
  renderPicker();
  renderTrackers();
  if (!$('tab-admin').classList.contains('hidden') && $('tab-admin').classList.contains('active')) {
    renderAdmin();
  }
}

async function enterApp() {
  $('login-view').classList.add('hidden');
  $('app-view').classList.remove('hidden');
  $('current-user-login').textContent = currentUser.login;
  $('current-user-role').textContent =
    currentUser.role === 'super_admin' ? 'Главный админ' : currentUser.role === 'admin' ? 'Админ' : 'Пользователь';

  const isAdmin = currentUser.role === 'super_admin' || currentUser.role === 'admin';
  document.querySelectorAll('.admin-only').forEach((el) => {
    el.classList.toggle('hidden', !isAdmin && !currentUser.permissions?.canApproveChanges && !currentUser.permissions?.canManageUsers);
  });

  await loadData();
}

function populateBrandSelect() {
  const sel = $('brand-filter');
  const prev = sel.value;
  const brands = [...new Set(allModels.map((m) => m.brand).filter(Boolean))].sort((a, b) => a.localeCompare(b));
  sel.innerHTML = '<option value="">Все марки</option>' + brands.map((b) => `<option value="${b}">${b}</option>`).join('');
  sel.value = prev;
}

function getFilteredModels() {
  const q = normalizeText($('global-search').value);
  const brand = $('brand-filter').value;
  const onlyPhoto = $('only-photo-filter').checked;
  const onlyCan = $('only-can-filter').checked;
  const sort = $('sort-select').value;

  const list = allModels.filter((m) => {
    if (brand && m.brand !== brand) return false;
    if (onlyPhoto && getCarPhotos(m).length === 0) return false;
    if (onlyCan && !(m.canWires?.canH?.raw || m.canWires?.canL?.raw)) return false;
    if (!q) return true;
    const blob = normalizeText([
      m.brand, m.model, m.year, m.side?.raw,
      m.wires?.starter?.raw, m.wires?.fuelPump?.raw, m.wires?.ignition?.raw,
      m.wires?.plus?.raw, m.wires?.minus?.raw,
      m.canWires?.canH?.raw, m.canWires?.canL?.raw,
    ].join(' '));
    return q.split(' ').every((tok) => blob.includes(tok));
  });

  list.sort((a, b) => {
    if (sort === 'nameDesc') return `${b.brand} ${b.model}`.localeCompare(`${a.brand} ${a.model}`);
    if (sort === 'newest') return (b.updatedAtMillis || 0) - (a.updatedAtMillis || 0);
    return `${a.brand} ${a.model}`.localeCompare(`${b.brand} ${b.model}`);
  });
  return list;
}

function createCarCardEl(car) {
  const photos = getCarPhotos(car);
  const logo = brandLogos[normalizeText(car.brand)] || '';
  const hasCan = Boolean(car.canWires?.canH?.raw || car.canWires?.canL?.raw);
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
    <div class="car-cover">
      ${photos[0] ? `<img src="${photos[0]}" loading="lazy" alt="${car.brand} ${car.model}" />` : logo ? `<img src="${logo}" style="width:72px;height:72px;object-fit:contain" />` : `<div class="placeholder">${(car.brand || '?')[0]}</div>`}
      <div class="overlay-pills">
        ${hasCan ? '<span class="overlay-pill can">CAN</span>' : ''}
        ${photos.length > 1 ? `<span class="overlay-pill">${photos.length} фото</span>` : ''}
        ${car.year ? `<span class="overlay-pill">${car.year}</span>` : ''}
      </div>
    </div>
    <div class="car-body">
      <div class="car-title">${car.brand} ${car.model}</div>
      ${car.side?.raw ? `<div class="car-side">📍 ${car.side.raw}</div>` : ''}
      <div class="wire-pills">
        ${wires.slice(0, 3).map(([lbl, val]) => {
          const grad = resolveColorGradient(val);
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
  grid.innerHTML = '';
  models.slice(0, 120).forEach((m) => grid.appendChild(createCarCardEl(m)));
}

function renderPicker() {
  const q = normalizeText($('global-search').value);
  const header = $('picker-header');
  const brandsGrid = $('brands-grid');
  const modelsGrid = $('picker-models-grid');

  if (selectedPickerBrand || showIncompleteOnly || q) {
    header.classList.remove('hidden');
    brandsGrid.classList.add('hidden');
    modelsGrid.classList.remove('hidden');
    $('picker-title').textContent = showIncompleteOnly
      ? 'Незаполненные карточки'
      : selectedPickerBrand || 'Результаты поиска';
    const list = allModels.filter((m) => {
      if (showIncompleteOnly) return isCarIncomplete(m);
      if (selectedPickerBrand && m.brand !== selectedPickerBrand) return false;
      if (!q) return true;
      return normalizeText(`${m.brand} ${m.model} ${m.year}`).includes(q);
    });
    modelsGrid.innerHTML = '';
    list.forEach((m) => modelsGrid.appendChild(createCarCardEl(m)));
    return;
  }

  header.classList.add('hidden');
  brandsGrid.classList.remove('hidden');
  modelsGrid.classList.add('hidden');

  const counts = {};
  allModels.forEach((m) => {
    if (m.brand) counts[m.brand] = (counts[m.brand] || 0) + 1;
  });
  const brands = Object.keys(counts).sort((a, b) => a.localeCompare(b));
  brandsGrid.innerHTML = '';
  brands.forEach((b) => {
    const logo = brandLogos[normalizeText(b)] || '';
    const tile = document.createElement('div');
    tile.className = 'brand-tile';
    tile.onclick = () => {
      selectedPickerBrand = b;
      renderPicker();
    };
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
  trackerGuides
    .filter((t) => !q || normalizeText(`${t.title} ${t.description}`).includes(q))
    .forEach((t) => {
      const card = document.createElement('div');
      card.className = 'tracker-card';
      card.innerHTML = `
        <h3 style="margin:0">${t.title || 'Без названия'}</h3>
        <pre>${t.description || ''}</pre>
      `;
      grid.appendChild(card);
    });
}

function openCarModal(car) {
  const photos = getCarPhotos(car);
  const wires = [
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

  const renderWires = (items) =>
    items
      .map(([title, f]) => {
        const raw = f?.raw || 'Не указано';
        const grad = resolveColorGradient(raw);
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
      })
      .join('');

  $('modal-body').innerHTML = `
    <h2 style="margin:0 30px 8px 0">${car.brand} ${car.model} ${car.year ? `(${car.year})` : ''}</h2>
    ${car.side?.raw ? `<div class="car-side" style="margin-bottom:12px">📍 Сторона / расположение: ${car.side.raw}</div>` : ''}
    ${photos.length ? `<div class="detail-gallery">${photos.map((u) => `<img src="${u}" onclick="window.openLightbox('${u}')" />`).join('')}</div>` : ''}
    <h3>Основные провода</h3>
    ${renderWires(wires)}
    <h3>Подключение CAN</h3>
    ${renderWires(canWires)}
    ${car.notes ? `<h3>Заметки</h3><div class="wire-row">${car.notes}</div>` : ''}
  `;
  $('detail-modal').classList.remove('hidden');
}

async function renderAdmin() {
  const container = $('admin-content');
  container.innerHTML = '<div class="muted">Загрузка...</div>';

  if (activeAdminSubtab === 'requests') {
    const snap = await getDocs(query(collection(db, 'pending_changes'), where('status', '==', 'pending')));
    if (snap.empty) {
      container.innerHTML = '<div class="muted">Новых заявок нет</div>';
      return;
    }
    container.innerHTML = '';
    snap.docs.forEach((d) => {
      const req = d.data();
      const car = req.carData || {};
      const row = document.createElement('div');
      row.className = 'admin-item';
      row.innerHTML = `
        <div>
          <strong>${car.brand || ''} ${car.model || ''}</strong> (${req.type === 'add' ? 'Добавление' : 'Правка'})
          <div class="muted">От: ${req.proposedBy || '—'}</div>
        </div>
        <div style="display:flex;gap:8px">
          <button class="btn-outline small reject-btn">Отклонить</button>
          <button class="btn-primary small approve-btn">Одобрить</button>
        </div>
      `;
      row.querySelector('.approve-btn').onclick = async () => {
        await setDoc(doc(db, 'car_models', car.docId), { ...car, updatedAt: serverTimestamp(), approvedBy: currentUser.login }, { merge: true });
        await setDoc(doc(db, 'pending_changes', d.id), { status: 'approved', reviewedBy: currentUser.login, reviewedAt: serverTimestamp() }, { merge: true });
        await loadData();
        renderAdmin();
      };
      row.querySelector('.reject-btn').onclick = async () => {
        await deleteDoc(doc(db, 'pending_changes', d.id));
        await loadData();
        renderAdmin();
      };
      container.appendChild(row);
    });
  } else if (activeAdminSubtab === 'users') {
    const snap = await getDocs(collection(db, 'app_users'));
    container.innerHTML = '';
    snap.docs.forEach((d) => {
      const u = d.data();
      const row = document.createElement('div');
      row.className = 'admin-item';
      row.innerHTML = `
        <div>
          <strong>${u.login}</strong> (${u.role}) ${u.isBlocked ? '🚫 Заблокирован' : ''}
          <div class="muted">${u.deviceName || 'Устройство свободно'}</div>
        </div>
        ${u.role !== 'super_admin' ? `<button class="btn-outline small reset-btn">Сбросить устройство</button>` : ''}
      `;
      const btn = row.querySelector('.reset-btn');
      if (btn) {
        btn.onclick = async () => {
          await setDoc(doc(db, 'app_users', d.id), { activeDeviceId: '', deviceName: '', devices: [] }, { merge: true });
          renderAdmin();
        };
      }
      container.appendChild(row);
    });
  } else {
    const snap = await getDocs(query(collection(db, 'audit_logs'), orderBy('timestamp', 'desc'), limit(25)));
    container.innerHTML = '';
    snap.docs.forEach((d) => {
      const l = d.data();
      const row = document.createElement('div');
      row.className = 'admin-item';
      row.innerHTML = `<div><strong>${l.actorLogin}:</strong> ${l.action} <span class="muted">${l.target || ''}</span></div>`;
      container.appendChild(row);
    });
  }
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

$('logout-btn').onclick = () => {
  localStorage.removeItem('infowire_web_login');
  localStorage.removeItem('infowire_web_pass_hash');
  location.reload();
};

$('refresh-btn').onclick = () => loadData();
$('global-search').oninput = () => { renderCatalog(); renderPicker(); renderTrackers(); };
$('brand-filter').onchange = renderCatalog;
$('sort-select').onchange = renderCatalog;
$('only-photo-filter').onchange = renderCatalog;
$('only-can-filter').onchange = renderCatalog;
$('reset-filters-btn').onclick = () => {
  $('global-search').value = '';
  $('brand-filter').value = '';
  $('only-photo-filter').checked = false;
  $('only-can-filter').checked = false;
  renderCatalog();
};
$('picker-back-btn').onclick = () => {
  selectedPickerBrand = null;
  showIncompleteOnly = false;
  renderPicker();
};

document.querySelectorAll('.nav-item').forEach((btn) => {
  btn.onclick = () => {
    document.querySelectorAll('.nav-item').forEach((b) => b.classList.remove('active'));
    document.querySelectorAll('.tab-panel').forEach((p) => p.classList.remove('active'));
    btn.classList.add('active');
    const tab = btn.dataset.tab;
    $(`tab-${tab}`).classList.add('active');
    if (tab === 'admin') renderAdmin();
  };
});

document.querySelectorAll('.admin-subtab').forEach((btn) => {
  btn.onclick = () => {
    document.querySelectorAll('.admin-subtab').forEach((b) => b.classList.remove('active'));
    btn.classList.add('active');
    activeAdminSubtab = btn.dataset.sub;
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
