'use strict';

/**
 * Ludo admin console.
 * Plain JS SPA: no build step, no inline code (CSP-safe), token kept in
 * sessionStorage so closing the tab ends the session.
 */

const API = '/api';
const TOKEN_KEY = 'ludo.admin.token';

const state = {
  token: sessionStorage.getItem(TOKEN_KEY) || '',
  user: null,
  section: 'overview',
  users: { page: 1, limit: 25, search: '', total: 0 },
  games: { page: 1, limit: 25, status: '', mode: '' },
  overview: null,
};

const el = (id) => document.getElementById(id);

function h(tag, attrs, children) {
  const node = document.createElement(tag);
  if (attrs) {
    for (const [key, value] of Object.entries(attrs)) {
      if (value === undefined || value === null || value === false) continue;
      if (key === 'class') node.className = value;
      else if (key === 'text') node.textContent = value;
      else if (key.startsWith('on') && typeof value === 'function') node.addEventListener(key.slice(2), value);
      else node.setAttribute(key, String(value));
    }
  }
  const list = Array.isArray(children) ? children : children ? [children] : [];
  for (const child of list) {
    if (child === null || child === undefined) continue;
    node.appendChild(typeof child === 'string' ? document.createTextNode(child) : child);
  }
  return node;
}

function clear(node) {
  while (node.firstChild) node.removeChild(node.firstChild);
}

let toastTimer = null;
function toast(message, isError) {
  const node = el('toast');
  node.textContent = message;
  node.className = isError ? 'toast error' : 'toast';
  node.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    node.hidden = true;
  }, 3800);
}

async function api(path, options = {}) {
  const headers = { 'Content-Type': 'application/json', ...(options.headers || {}) };
  if (state.token) headers.Authorization = `Bearer ${state.token}`;
  const response = await fetch(API + path, {
    method: options.method || 'GET',
    headers,
    body: options.body ? JSON.stringify(options.body) : undefined,
  });
  if (response.status === 204) return null;
  let payload = null;
  try {
    payload = await response.json();
  } catch {
    payload = null;
  }
  if (!response.ok) {
    const error = new Error((payload && payload.error && payload.error.message) || `Request failed (${response.status})`);
    error.code = payload && payload.error && payload.error.code;
    error.status = response.status;
    throw error;
  }
  return payload;
}

/* ---------------- Auth ---------------- */

async function boot() {
  bindEvents();
  if (state.token) {
    try {
      const me = await api('/me');
      state.user = me.user;
      if (state.user.role !== 'admin') throw new Error('not admin');
      showApp();
      return;
    } catch {
      state.token = '';
      sessionStorage.removeItem(TOKEN_KEY);
    }
  }
  el('login-view').hidden = false;
  el('app-view').hidden = true;
  el('login-identifier').focus();
}

function showApp() {
  el('login-view').hidden = true;
  el('app-view').hidden = false;
  el('whoami').textContent = `${state.user.displayName} (${state.user.username})`;
  switchSection('overview');
}

async function login(event) {
  event.preventDefault();
  const error = el('login-error');
  error.hidden = true;
  try {
    const res = await api('/auth/login', {
      method: 'POST',
      body: {
        identifier: el('login-identifier').value.trim(),
        password: el('login-password').value,
      },
    });
    if (res.user.role !== 'admin') {
      throw new Error('This account does not have administrator access');
    }
    state.token = res.tokens.accessToken;
    state.user = res.user;
    sessionStorage.setItem(TOKEN_KEY, state.token);
    el('login-password').value = '';
    showApp();
  } catch (err) {
    error.textContent = err.message;
    error.hidden = false;
  }
}

function logout() {
  state.token = '';
  state.user = null;
  state.overview = null;
  sessionStorage.removeItem(TOKEN_KEY);
  el('login-view').hidden = false;
  el('app-view').hidden = true;
}

/** Any 401 means the session is gone; return to login. */
function handleAuthError(error) {
  if (error && error.status === 401) {
    logout();
    toast('Your session expired, please sign in again', true);
    return true;
  }
  return false;
}

/* ---------------- Navigation ---------------- */

const TITLES = {
  overview: 'Overview',
  users: 'Users',
  games: 'Games',
  reports: 'Reports',
  settings: 'Settings',
};

function switchSection(section) {
  state.section = section;
  el('section-title').textContent = TITLES[section];
  for (const item of document.querySelectorAll('.nav-item')) {
    item.classList.toggle('active', item.dataset.section === section);
  }
  for (const name of Object.keys(TITLES)) {
    el(`section-${name}`).hidden = name !== section;
  }
  loadSection(section).catch((error) => {
    if (!handleAuthError(error)) toast(error.message, true);
  });
}

function loadSection(section) {
  if (section === 'overview') return loadOverview();
  if (section === 'users') return loadUsers();
  if (section === 'games') return loadGames();
  if (section === 'reports') return loadReports();
  if (section === 'settings') return loadSettings();
  return Promise.resolve();
}

/* ---------------- Overview ---------------- */

async function loadOverview() {
  const data = await api('/admin/overview');
  state.overview = data;
  const totals = data.totals;
  const cards = [
    ['Users', totals.users],
    ['Registered', totals.registered_users],
    ['Guests', totals.guests],
    ['Games', totals.total_games],
    ['Active games', totals.active_games],
    ['Finished games', totals.finished_games],
    ['New users (7d)', totals.new_users_7d],
    ['Open reports', totals.open_reports],
  ];
  const grid = el('stat-grid');
  clear(grid);
  for (const [label, value] of cards) {
    grid.appendChild(
      h('div', { class: 'stat-card' }, [
        h('div', { class: 'label', text: label }),
        h('div', { class: 'value', text: String(value ?? 0) }),
      ]),
    );
  }

  renderChart(data.daily);
  renderRecentGames(data.recentGames);
  renderTopPlayers(data.topPlayers);
}

function renderChart(daily) {
  const chart = el('chart');
  clear(chart);
  if (!daily || daily.length === 0) {
    chart.appendChild(h('p', { class: 'empty', text: 'No games recorded in the last 7 days.' }));
    return;
  }
  const max = Math.max(...daily.map((d) => d.games), 1);
  for (const day of daily) {
    chart.appendChild(
      h('div', { class: 'bar-wrap' }, [
        h('span', { class: 'bar-value', text: String(day.games) }),
        h('div', { class: 'bar', style: `height:${Math.round((day.games / max) * 110) + 2}px` }),
        h('span', { class: 'bar-label', text: day.day.slice(5) }),
      ]),
    );
  }
}

function renderRecentGames(games) {
  const table = el('recent-games');
  clear(table);
  table.appendChild(
    h('thead', null, [
      h('tr', null, [
        h('th', { text: 'Mode' }),
        h('th', { text: 'Status' }),
        h('th', { text: 'Players' }),
        h('th', { text: 'Winner' }),
        h('th', { text: 'Started' }),
      ]),
    ]),
  );
  const body = h('tbody');
  if (!games || games.length === 0) {
    body.appendChild(h('tr', null, [h('td', { colspan: 5 }, [h('p', { class: 'empty', text: 'No games yet.' })])]));
  } else {
    for (const game of games) {
      body.appendChild(
        h('tr', null, [
          h('td', { text: `${game.mode}P` }),
          h('td', null, [statusBadge(game.status)]),
          h('td', { text: String(game.playerCount) }),
          h('td', { text: game.winnerName || '—' }),
          h('td', { text: formatDate(game.createdAt) }),
        ]),
      );
    }
  }
  table.appendChild(body);
}

function renderTopPlayers(players) {
  const table = el('top-players');
  clear(table);
  table.appendChild(
    h('thead', null, [
      h('tr', null, [h('th', { text: '#' }), h('th', { text: 'Player' }), h('th', { text: 'Wins' }), h('th', { text: 'Played' }), h('th', { text: 'Streak' })]),
    ]),
  );
  const body = h('tbody');
  if (!players || players.length === 0) {
    body.appendChild(h('tr', null, [h('td', { colspan: 5 }, [h('p', { class: 'empty', text: 'No ranked players yet.' })])]));
  } else {
    players.forEach((player, index) => {
      body.appendChild(
        h('tr', null, [
          h('td', { text: String(index + 1) }),
          h('td', { text: player.displayName }),
          h('td', { text: String(player.gamesWon) }),
          h('td', { text: String(player.gamesPlayed) }),
          h('td', { text: String(player.bestStreak) }),
        ]),
      );
    });
  }
  table.appendChild(body);
}

/* ---------------- Users ---------------- */

async function loadUsers() {
  const params = new URLSearchParams({
    page: String(state.users.page),
    limit: String(state.users.limit),
  });
  if (state.users.search) params.set('search', state.users.search);
  const data = await api(`/admin/users?${params.toString()}`);
  state.users.total = data.total;
  el('user-count').textContent = `${data.total} account${data.total === 1 ? '' : 's'}`;
  el('users-page').textContent = `Page ${data.page} of ${Math.max(1, Math.ceil(data.total / data.limit))}`;
  el('users-prev').disabled = data.page <= 1;
  el('users-next').disabled = data.page * data.limit >= data.total;

  const table = el('users-table');
  clear(table);
  table.appendChild(
    h('thead', null, [
      h('tr', null, [
        h('th', { text: 'Player' }),
        h('th', { text: 'Email' }),
        h('th', { text: 'Role' }),
        h('th', { text: 'Games' }),
        h('th', { text: 'Wins' }),
        h('th', { text: 'Status' }),
        h('th', { text: 'Joined' }),
        h('th', { text: 'Actions' }),
      ]),
    ]),
  );
  const body = h('tbody');
  if (data.users.length === 0) {
    body.appendChild(h('tr', null, [h('td', { colspan: 8 }, [h('p', { class: 'empty', text: 'No matching accounts.' })])]));
  }
  for (const user of data.users) {
    const actions = h('td', { class: 'actions' });
    if (user.isBanned) {
      actions.appendChild(
        h('button', {
          class: 'btn ghost small',
          type: 'button',
          onclick: () => toggleBan(user, false),
          text: 'Unban',
        }),
      );
    } else {
      actions.appendChild(
        h('button', {
          class: 'btn danger small',
          type: 'button',
          onclick: () => toggleBan(user, true),
          text: 'Ban',
        }),
      );
    }
    body.appendChild(
      h('tr', null, [
        h('td', null, [
          h('div', { text: user.displayName }),
          h('div', { class: 'muted small', text: `@${user.username}${user.isGuest ? ' · guest' : ''}` }),
        ]),
        h('td', { text: user.email || '—' }),
        h('td', null, [h('span', { class: `badge ${user.role === 'admin' ? 'info' : ''}`, text: user.role })]),
        h('td', { text: String(user.gamesPlayed) }),
        h('td', { text: String(user.gamesWon) }),
        h('td', null, [user.isBanned ? h('span', { class: 'badge warn', text: 'banned' }) : h('span', { class: 'badge ok', text: 'active' })]),
        h('td', { text: formatDate(user.createdAt) }),
        actions,
      ]),
    );
  }
  table.appendChild(body);
}

async function toggleBan(user, ban) {
  let reason = '';
  if (ban) {
    const input = window.prompt(`Reason for banning ${user.username}:`, 'Community guidelines violation');
    if (input === null) return;
    reason = input.trim();
  }
  try {
    await api(`/admin/users/${user.id}`, {
      method: 'PATCH',
      body: ban ? { isBanned: true, banReason: reason || undefined } : { isBanned: false },
    });
    toast(ban ? `Banned ${user.username}` : `Unbanned ${user.username}`);
    await loadUsers();
  } catch (error) {
    if (!handleAuthError(error)) toast(error.message, true);
  }
}

/* ---------------- Games ---------------- */

async function loadGames() {
  const params = new URLSearchParams({
    page: String(state.games.page),
    limit: String(state.games.limit),
    status: state.games.status,
    mode: state.games.mode,
  });
  const data = await api(`/admin/games?${params.toString()}`);
  el('game-count').textContent = `${data.total} game${data.total === 1 ? '' : 's'}`;
  el('games-page').textContent = `Page ${data.page} of ${Math.max(1, Math.ceil(data.total / data.limit))}`;
  el('games-prev').disabled = data.page <= 1;
  el('games-next').disabled = data.page * data.limit >= data.total;

  const table = el('games-table');
  clear(table);
  table.appendChild(
    h('thead', null, [
      h('tr', null, [
        h('th', { text: 'Game' }),
        h('th', { text: 'Mode' }),
        h('th', { text: 'Status' }),
        h('th', { text: 'Players' }),
        h('th', { text: 'Humans / AI' }),
        h('th', { text: 'Winner' }),
        h('th', { text: 'Started' }),
        h('th', { text: 'Finished' }),
        h('th', { text: 'Actions' }),
      ]),
    ]),
  );
  const body = h('tbody');
  if (data.games.length === 0) {
    body.appendChild(h('tr', null, [h('td', { colspan: 9 }, [h('p', { class: 'empty', text: 'No games match these filters.' })])]));
  }
  for (const game of data.games) {
    body.appendChild(
      h('tr', null, [
        h('td', null, [h('div', { class: 'small', text: game.id.slice(0, 12) + '…' })]),
        h('td', { text: `${game.mode}P` }),
        h('td', null, [statusBadge(game.status)]),
        h('td', { text: String(game.playerCount) }),
        h('td', { text: `${game.playerCount - game.aiCount} / ${game.aiCount}` }),
        h('td', { text: game.winnerName || '—' }),
        h('td', { text: formatDate(game.createdAt) }),
        h('td', { text: game.finishedAt ? formatDate(game.finishedAt) : '—' }),
        h('td', null, [
          h('button', {
            class: 'btn ghost small',
            type: 'button',
            onclick: () => inspectGame(game.id),
            text: 'Inspect',
          }),
        ]),
      ]),
    );
  }
  table.appendChild(body);
}

async function inspectGame(id) {
  try {
    const data = await api(`/admin/games/${id}`);
    const game = data.game;
    const players = data.players
      .map((p) => `#${p.seat + 1} ${p.name}${p.is_ai ? ' (AI)' : ''} — rank ${p.result_rank ?? '—'}, captures ${p.captures}`)
      .join('\n');
    window.alert(
      `Game ${game.id}\nMode: ${game.mode}P\nStatus: ${game.status}\nDuration: ${game.durationSeconds ?? '—'}s\n\nPlayers:\n${players}\n\nRecorded actions: ${data.moves.length}`,
    );
  } catch (error) {
    if (!handleAuthError(error)) toast(error.message, true);
  }
}

/* ---------------- Reports ---------------- */

async function loadReports() {
  const status = el('report-status').value;
  const data = await api(`/admin/reports${status ? `?status=${encodeURIComponent(status)}` : ''}`);
  const table = el('reports-table');
  clear(table);
  table.appendChild(
    h('thead', null, [
      h('tr', null, [
        h('th', { text: 'Reported' }),
        h('th', { text: 'By' }),
        h('th', { text: 'Reason' }),
        h('th', { text: 'Details' }),
        h('th', { text: 'Status' }),
        h('th', { text: 'Filed' }),
        h('th', { text: 'Actions' }),
      ]),
    ]),
  );
  const body = h('tbody');
  if (data.reports.length === 0) {
    body.appendChild(h('tr', null, [h('td', { colspan: 7 }, [h('p', { class: 'empty', text: 'No reports.' })])]));
  }
  for (const report of data.reports) {
    const actions = h('td', { class: 'actions' });
    if (report.status === 'resolved' || report.status === 'dismissed') {
      actions.appendChild(h('span', { class: 'muted small', text: 'Closed' }));
    } else {
      actions.appendChild(
        h('button', {
          class: 'btn ghost small',
          type: 'button',
          onclick: () => setReportStatus(report.id, 'reviewing'),
          text: 'Review',
        }),
      );
      actions.appendChild(
        h('button', {
          class: 'btn primary small',
          type: 'button',
          onclick: () => setReportStatus(report.id, 'resolved'),
          text: 'Resolve',
        }),
      );
      actions.appendChild(
        h('button', {
          class: 'btn ghost small',
          type: 'button',
          onclick: () => setReportStatus(report.id, 'dismissed'),
          text: 'Dismiss',
        }),
      );
    }
    body.appendChild(
      h('tr', null, [
        h('td', null, [
          h('div', { text: report.reported.displayName }),
          h('div', { class: 'muted small', text: `@${report.reported.username}` }),
        ]),
        h('td', { text: `@${report.reporter.username}` }),
        h('td', { text: report.reason.replace(/_/g, ' ') }),
        h('td', { class: 'small', text: report.details || '—' }),
        h('td', null, [reportBadge(report.status)]),
        h('td', { text: formatDate(report.createdAt) }),
        actions,
      ]),
    );
  }
  table.appendChild(body);
}

async function setReportStatus(id, status) {
  try {
    await api(`/admin/reports/${id}`, { method: 'PATCH', body: { status } });
    toast(`Report marked ${status}`);
    await loadReports();
  } catch (error) {
    if (!handleAuthError(error)) toast(error.message, true);
  }
}

/* ---------------- Settings ---------------- */

async function loadSettings() {
  const data = await api('/admin/settings');
  const list = el('settings-list');
  clear(list);
  if (data.settings.length === 0) {
    list.appendChild(h('p', { class: 'empty', text: 'No application settings stored yet.' }));
    return;
  }
  for (const setting of data.settings) {
    const input = h('input', { type: 'text', value: JSON.stringify(setting.value) });
    list.appendChild(
      h('div', { class: 'setting-row' }, [
        h('span', { class: 'key', text: setting.key }),
        input,
        h('button', {
          class: 'btn primary small',
          type: 'button',
          onclick: () => saveSetting(setting.key, input),
          text: 'Save',
        }),
      ]),
    );
  }
}

async function saveSetting(key, input) {
  let value;
  try {
    value = JSON.parse(input.value);
  } catch {
    toast('Value must be valid JSON', true);
    return;
  }
  try {
    await api(`/admin/settings/${encodeURIComponent(key)}`, { method: 'PUT', body: { value } });
    toast(`Saved ${key}`);
  } catch (error) {
    if (!handleAuthError(error)) toast(error.message, true);
  }
}

/* ---------------- Helpers ---------------- */

function statusBadge(status) {
  const cls = status === 'finished' ? 'ok' : status === 'active' ? 'info' : status === 'abandoned' ? 'warn' : '';
  return h('span', { class: `badge ${cls}`, text: status });
}

function reportBadge(status) {
  const cls = status === 'resolved' ? 'ok' : status === 'open' ? 'warn' : status === 'reviewing' ? 'info' : '';
  return h('span', { class: `badge ${cls}`, text: status });
}

function formatDate(value) {
  if (!value) return '—';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '—';
  return date.toLocaleDateString(undefined, { month: 'short', day: 'numeric' }) +
    ' ' + date.toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' });
}

let searchTimer = null;

function bindEvents() {
  el('login-form').addEventListener('submit', login);
  el('logout').addEventListener('click', logout);
  el('refresh').addEventListener('click', () => {
    loadSection(state.section).then(() => toast('Refreshed')).catch((error) => {
      if (!handleAuthError(error)) toast(error.message, true);
    });
  });

  for (const item of document.querySelectorAll('.nav-item')) {
    item.addEventListener('click', () => switchSection(item.dataset.section));
  }

  el('user-search').addEventListener('input', (event) => {
    clearTimeout(searchTimer);
    const value = event.target.value.trim();
    searchTimer = setTimeout(() => {
      state.users.search = value;
      state.users.page = 1;
      loadUsers().catch((error) => {
        if (!handleAuthError(error)) toast(error.message, true);
      });
    }, 300);
  });
  el('users-prev').addEventListener('click', () => {
    state.users.page = Math.max(1, state.users.page - 1);
    loadUsers().catch((error) => !handleAuthError(error) && toast(error.message, true));
  });
  el('users-next').addEventListener('click', () => {
    state.users.page += 1;
    loadUsers().catch((error) => !handleAuthError(error) && toast(error.message, true));
  });

  el('game-status').addEventListener('change', (event) => {
    state.games.status = event.target.value;
    state.games.page = 1;
    loadGames().catch((error) => !handleAuthError(error) && toast(error.message, true));
  });
  el('game-mode').addEventListener('change', (event) => {
    state.games.mode = event.target.value;
    state.games.page = 1;
    loadGames().catch((error) => !handleAuthError(error) && toast(error.message, true));
  });
  el('games-prev').addEventListener('click', () => {
    state.games.page = Math.max(1, state.games.page - 1);
    loadGames().catch((error) => !handleAuthError(error) && toast(error.message, true));
  });
  el('games-next').addEventListener('click', () => {
    state.games.page += 1;
    loadGames().catch((error) => !handleAuthError(error) && toast(error.message, true));
  });

  el('report-status').addEventListener('change', () => {
    loadReports().catch((error) => !handleAuthError(error) && toast(error.message, true));
  });
}

boot();
