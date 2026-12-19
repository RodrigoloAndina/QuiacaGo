'use strict';

const docLabels = {
  dni_front: 'DNI frente', dni_back: 'DNI dorso', license: 'Licencia',
  insurance: 'Seguro', vtv: 'VTV / RTO'
};
const datedDocs = {license: 'licencia_expiration', insurance: 'seguro_expiration', vtv: 'vtv_expiration'};
const byId = id => document.getElementById(id);
const localDay = date => new Intl.DateTimeFormat('sv-SE', {timeZone: AdminCore.zone}).format(date);
let directoryRequest = 0;
let editingDriver = null;

function driverState(p, now = new Date()) {
  const today = localDay(now);
  const dates = [];
  const issues = [];
  for (const [type, label] of Object.entries(docLabels)) {
    const doc = p.documents?.find(row => row.document_type === type);
    if (!doc) issues.push('Falta ' + label);
    else if (doc.status === 'rejected') issues.push(label + ' observado');
    else if (doc.status === 'expired') issues.push(label + ' vencido');
    if (datedDocs[type]) {
      if (doc && !doc.expires_at) issues.push(label + ' sin fecha');
      const date = [doc?.expires_at, p[datedDocs[type]]].filter(Boolean).sort()[0];
      if (date) dates.push({label, date});
    }
  }
  const until = p.approved_until && new Date(p.approved_until);
  if (until) dates.push({label:'Permiso', date:localDay(new Date(+until - 1)), instant:until});
  dates.sort((a,b) => a.date.localeCompare(b.date));
  const first = dates[0];
  const expired = dates.find(item => item.instant ? item.instant <= now : item.date < today);
  const days = first && (Date.parse(first.date) - Date.parse(today)) / 86400000;
  const next = first ? first.label + ' · ' + (first.instant ? AdminCore.formatDate(first.instant) : first.date.split('-').reverse().join('/')) : 'Sin fecha';
  const suspended = p.deletion_requested_at || new Date(p.account_suspended_until) > now;
  const off = p.suspension_reason === 'Baja administrativa';
  if (suspended || off) return {key:'off', label:suspended ? 'Suspendido' : 'Baja', next,
    detail:p.deletion_requested_at ? 'Eliminación solicitada' : suspended ? 'Hasta ' + AdminCore.formatDate(p.account_suspended_until) : 'Baja administrativa'};
  if (expired) return {key:'expired', label:'Vencido', next, detail:expired.label + ' fuera de vigencia'};
  if (!p.operational) return {key:'pending', label:'En revisión', next,
    detail:issues[0] || p.suspension_reason || (p.is_approved && !until ? 'Permiso sin fecha' : 'Revisar legajo')};
  return {key:days <= 7 ? 'soon' : 'active', label:'Habilitado', next,
    detail:days === 0 ? 'Vence hoy' : 'Vence en ' + days + (days === 1 ? ' día' : ' días')};
}

function showDrivers(filter = '') {
  byId('driverFilter').value = filter;
  byId('driverSearchInput').value = '';
  renderDrivers(true);
  switchTab('tab-conductores', document.querySelectorAll('.nav-item')[1]);
}

function filteredDrivers() {
  const normalize = value => value.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g,'');
  const q = normalize(byId('driverSearchInput').value.trim());
  const filter = byId('driverFilter').value;
  return window.profilesList.filter(p => {
    const state = driverState(p);
    return (!filter || state.key === filter || (filter === 'active' && state.key === 'soon')) &&
      normalize([p.full_name,p.name,p.phone,p.email,p.plate,p.taxi_number,p.vehicle_info].join(' ')).includes(q);
  });
}

function renderDrivers(reset = false) {
  if (reset) driversPage = 0;
  const all = filteredDrivers();
  driversPage = Math.min(driversPage, Math.max(0, Math.ceil(all.length / PAGE_SIZE) - 1));
  const rows = updatePager('drivers', driversPage, all.slice(driversPage * PAGE_SIZE));
  byId('driversPageStatus').textContent = all.length + (all.length === 1 ? ' resultado · Página ' : ' resultados · Página ') + (driversPage + 1);
  byId('driversTableBody').innerHTML = rows.map(p => {
    const state = driverState(p);
    return `<tr>
      <td><strong>${escapeHtml(p.full_name || p.name || 'Sin nombre')}</strong><small>${escapeHtml(p.phone || p.email)}</small></td>
      <td>${escapeHtml([p.plate,p.taxi_number].filter(Boolean).join(' · ') || 'Sin patente')}<small>${escapeHtml(p.vehicle_info)}</small></td>
      <td><span class="badge state-${state.key}">${state.label}</span><small>${escapeHtml(state.detail)}</small></td>
      <td>${escapeHtml(state.next)}</td>
      <td><button class="btn-sm btn-blue" onclick="openDocsModal('${p.id}')">Ver legajo</button></td>
    </tr>`;
  }).join('') || '<tr><td colspan="5">No hay conductores que coincidan con estos filtros.</td></tr>';
}

async function fetchDriversTable() {
  const request = ++directoryRequest;
  const rows = [];
  try {
    for (;;) {
      const response = await adminFetch(`${SUPABASE_URL}/rest/v1/rpc/admin_driver_directory?limit=500&offset=${rows.length}`,
        {method:'POST', headers:apiHeaders({'Content-Type':'application/json'}), body:'{}'});
      if (!response.ok) throw new Error('No se pudo cargar el registro de conductores.');
      const page = await response.json();
      if (request !== directoryRequest) return;
      rows.push(...page);
      if (page.length < 500) break;
    }
    window.profilesList = rows;
    const states = rows.map(p => driverState(p).key);
    for (const el of document.querySelectorAll('[data-count]')) {
      el.textContent = states.filter(key => key === el.dataset.count).length;
    }
    renderDrivers();
  } catch (error) {
    if (request !== directoryRequest) return;
    window.profilesList = [];
    document.querySelectorAll('[data-count]').forEach(el => el.textContent = '—');
    byId('driversTableBody').innerHTML = `<tr><td colspan="5" role="alert">${escapeHtml(error.message)} Volvé a actualizar.</td></tr>`;
  }
}

async function reviewDriver(id, approve) {
  const driver = window.profilesList.find(p => p.id === id);
  if (!driver || editingDriver !== id) return;
  const name = driver.full_name || driver.name || 'este conductor';
  const days = Number(byId('permitDays').value);
  const question = approve
    ? `¿Confirmás la revisión de los cinco documentos de ${name} y su habilitación por hasta ${days} días desde ahora? El primer vencimiento limita el permiso.`
    : `¿Dar de baja a ${name}? No podrá tomar nuevos viajes. Se conserva el legajo.`;
  if (!confirm(question)) return;
  const buttons = byId('docsModalContent').querySelectorAll('button:not(:disabled)');
  buttons.forEach(b => b.disabled = true);
  const status = byId('driverRecordStatus');
  status.textContent = 'Aplicando cambios…';
  try {
    const response = await adminFetch(SUPABASE_URL + '/rest/v1/rpc/review_driver_and_notify', {
      method:'POST', headers:apiHeaders({'Content-Type':'application/json'}),
      body:JSON.stringify({p_driver_id:id, p_approved:approve, p_days:days,
        p_title:approve ? 'Habilitación aprobada' : 'Baja administrativa',
        p_message:byId('reviewMessage').value.trim() || (approve
          ? 'Tu legajo fue aprobado. Consultá la vigencia del permiso en tu perfil.'
          : 'Tu habilitación fue dada de baja. Contactá a administración para solicitar una revisión.')})
    });
    if (!response.ok) throw new Error((await response.json()).message || 'No se pudo completar la revisión.');
    if (editingDriver === id) closeDocsModal();
    byId('driverFeedback').textContent = name + (approve ? ' · Habilitación confirmada.' : ' · Baja confirmada.');
    await fetchDriversTable();
    updateRealMetrics();
  } catch (error) {
    status.textContent = error.message;
    status.style.color = 'var(--accent-red)';
  } finally { buttons.forEach(b => b.disabled = false); }
}
