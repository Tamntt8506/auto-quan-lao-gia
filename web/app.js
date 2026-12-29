(() => {
  const state = {
    token: localStorage.getItem('tlqlg_token') || '',
    user: null,
    groups: [],
    accounts: [],
    runners: [],
    commands: [],
    logs: [],
    ktHistory: [],
    adminUsers: [],
    adminStats: null,
    activeTab: 'accounts',
    activeGroupId: '__all__',
    statusFilter: 'all',
    selectedIds: new Set(),
    cfgContext: null, // { mode: 'default' | 'group' | 'account' | 'selected', id?, config, accountIds? }
    cfgActiveTab: '1',
    calcSubtab: 'ids',
    hanlinSelected: new Set(window.TLQLG_DATA.hanlinRetainers.map(r => r.id)),
  };

  const $ = (id) => document.getElementById(id);

  function hasOpenModal() {
    return document.querySelector('.modal-backdrop:not(.hidden)') !== null;
  }

  function hasFocusedInput(container) {
    const active = document.activeElement;
    if (!container || !active || !container.contains(active)) return false;
    return active.tagName === 'INPUT' || active.tagName === 'SELECT' || active.tagName === 'TEXTAREA';
  }

  function toast(msg, type = 'ok') {
    const root = $('toast-root');
    const el = document.createElement('div');
    el.className = `toast ${type}`;
    el.textContent = msg;
    root.appendChild(el);
    setTimeout(() => el.remove(), 3800);
  }

  function esc(str) {
    return String(str ?? '')
      .replace(/&/g, '&amp;').replace(/</g, '&lt;')
      .replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  }

  function fmtTime(ms) {
    if (!ms) return '—';
    const d = new Date(ms);
    const pad = (n) => String(n).padStart(2, '0');
    return `${pad(d.getDate())}/${pad(d.getMonth() + 1)} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
  }

  function fmtCompact(v) {
    const a = Math.abs(v);
    if (a >= 1e12) return `${(v / 1e12).toFixed(2)} Nghìn Tỷ`;
    if (a >= 1e9) return `${(v / 1e9).toFixed(2)} Tỷ`;
    if (a >= 1e6) return `${(v / 1e6).toFixed(2)} Triệu`;
    if (a >= 1e3) return `${(v / 1e3).toFixed(1)} Nghìn`;
    return Math.round(v).toLocaleString('vi-VN');
  }

  async function api(path, opts = {}) {
    const headers = Object.assign({}, opts.headers || {});
    if (state.token) headers['Authorization'] = `Bearer ${state.token}`;
    if (opts.json !== undefined) {
      headers['Content-Type'] = 'application/json';
      opts.body = JSON.stringify(opts.json);
    }
    const res = await fetch(path, { method: opts.method || 'GET', headers, body: opts.body });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      if (res.status === 401 && path !== '/api/auth/login') {
        logoutLocal();
      }
      throw new Error(data.error || `HTTP ${res.status}`);
    }
    return data;
  }

  function logoutLocal() {
    state.token = '';
    state.user = null;
    localStorage.removeItem('tlqlg_token');
    $('app-view').classList.add('hidden');
    $('auth-view').classList.remove('hidden');
  }

  // Live VN Clock (UTC+7)
  function startVnClock() {
    const tick = () => {
      const now = new Date();
      const vn = new Date(now.getTime() + (now.getTimezoneOffset() + 420) * 60000);
      const pad = (n) => String(n).padStart(2, '0');
      const el = $('vn-clock');
      if (el) el.textContent = `${pad(vn.getHours())}:${pad(vn.getMinutes())}:${pad(vn.getSeconds())}`;
    };
    tick();
    setInterval(tick, 1000);
  }

  // Auth UI
  document.querySelectorAll('[data-auth-mode]').forEach(btn => {
    btn.addEventListener('click', () => {
      const mode = btn.dataset.authMode;
      document.querySelectorAll('[data-auth-mode]').forEach(b => b.classList.toggle('active', b === btn));
      $('login-form').classList.toggle('hidden', mode !== 'login');
      $('register-form').classList.toggle('hidden', mode !== 'register');
    });
  });

  $('login-form').addEventListener('submit', async (e) => {
    e.preventDefault();
    try {
      const data = await api('/api/auth/login', {
        method: 'POST',
        json: { email: $('login-email').value, password: $('login-password').value },
      });
      state.token = data.token;
      localStorage.setItem('tlqlg_token', data.token);
      await bootDashboard();
      toast('Đăng nhập thành công!');
    } catch (err) {
      toast(err.message, 'err');
    }
  });

  $('register-form').addEventListener('submit', async (e) => {
    e.preventDefault();
    try {
      const data = await api('/api/auth/register', {
        method: 'POST',
        json: {
          displayName: $('reg-name').value,
          email: $('reg-email').value,
          password: $('reg-password').value,
        },
      });
      state.token = data.token;
      localStorage.setItem('tlqlg_token', data.token);
      await bootDashboard();
      toast('Tạo tài khoản thành công!');
    } catch (err) {
      toast(err.message, 'err');
    }
  });

  // Boot Dashboard
  async function bootDashboard() {
    try {
      const me = await api('/api/me');
      state.user = me.user;
      $('auth-view').classList.add('hidden');
      $('app-view').classList.remove('hidden');
      renderHeader(me);
      await refreshAll();
      renderCalculator();
    } catch (_) {
      logoutLocal();
    }
  }

  function renderHeader(me) {
    const u = me.user;
    $('hdr-profile-btn').textContent = u.displayName || u.email;
    const rb = $('hdr-role-badge');
    rb.textContent = u.role === 'admin' ? `Admin (${u.maxAccounts} acc)` : `Thành viên (${u.maxAccounts} acc)`;
    rb.className = `badge ${u.role === 'admin' ? 'badge-amber' : 'badge-indigo'}`;

    const adminNav = document.querySelector('#main-nav [data-tab="admin"]');
    if (adminNav) {
      adminNav.classList.toggle('hidden', u.role !== 'admin');
    }
    if (u.role !== 'admin' && state.activeTab === 'admin') {
      switchTab('accounts');
    }

    const rpd = u.defaultConfig?.runsPerDay || 10;
    const hrs = (24 / rpd).toFixed(1).replace(/\.0$/, '');
    $('hdr-cycle-info').textContent = `Chu kỳ mặc định: ${rpd} lần/ngày (${hrs}h/lần)`;

    const bossPill = $('hdr-boss-pill');
    if (me.activeBosses && me.activeBosses.length > 0) {
      bossPill.textContent = `★ Giờ vàng: ${me.activeBosses.join(', ')}`;
      bossPill.classList.remove('hidden');
    } else {
      bossPill.classList.add('hidden');
    }

    $('hdr-runner-text').textContent = `${me.onlineRunners}/${me.totalRunners} Runner`;
    $('hdr-runner-dot').className = `dot ${me.onlineRunners > 0 ? 'dot-green' : 'dot-red'}`;
    renderKpi(me.kpi);
  }

  function renderKpi(kpi) {
    if (!kpi) return;
    $('kpi-total').textContent = `${kpi.total}/${kpi.maxAccounts}`;
    $('kpi-enabled').textContent = `${kpi.enabled}/${kpi.maxAccounts}`;
    $('kpi-running').textContent = `${kpi.running}`;
    $('kpi-errors').textContent = `${kpi.errors}`;
  }

  async function refreshAll(opts = {}) {
    const isAuto = Boolean(opts && opts.isAuto);
    const [me, grpRes, accRes, runRes, logRes, ktRes] = await Promise.all([
      api('/api/me'),
      api('/api/groups'),
      api('/api/accounts'),
      api('/api/runners'),
      api('/api/logs?limit=100'),
      api('/api/kinh-thanh/history'),
    ]);
    state.user = me.user;
    state.groups = grpRes.groups || [];
    state.accounts = accRes.accounts || [];
    state.runners = runRes.runners || [];
    state.commands = runRes.commands || [];
    state.lanUrls = runRes.lanUrls || [];
    state.wsScrcpyBaseUrl = runRes.wsScrcpyBaseUrl || '';
    state.logs = logRes.logs || [];
    state.ktHistory = ktRes.history || [];

    renderHeader(me);
    renderRunnerSelectOptions();
    renderGroups(isAuto);
    renderAccounts(isAuto);
    renderKinhThanh(isAuto);
    renderLogs();
    renderRunners(isAuto);
  }

  function buildRunnerOptionsHtml(autoLabel = 'Tự động (chia đều online)', selectedId = '') {
    const opts = [`<option value="" ${!selectedId ? 'selected' : ''}>${esc(autoLabel)}</option>`];
    for (const r of state.runners) {
      const icon = r.online ? '🟢' : '⚫';
      const label = `${icon} ${r.name} (${r.id})`;
      opts.push(`<option value="${esc(r.id)}" ${selectedId === r.id ? 'selected' : ''}>${esc(label)}</option>`);
    }
    return opts.join('');
  }

  function renderRunnerSelectOptions() {
    const addSel = $('add-target-runner');
    if (addSel && document.activeElement !== addSel) {
      const prev = addSel.value;
      addSel.innerHTML = buildRunnerOptionsHtml('Tự động (theo nhóm / chia đều)', prev);
    }
    const bulkSel = $('bulk-assign-runner');
    if (bulkSel && document.activeElement !== bulkSel) {
      const prev = bulkSel.value;
      bulkSel.innerHTML = buildRunnerOptionsHtml('Tự động (bỏ gán cố định)', prev);
    }
    const cfgSel = $('cfg-account-runner-select');
    if (cfgSel && document.activeElement !== cfgSel) {
      const prev = cfgSel.value;
      cfgSel.innerHTML = buildRunnerOptionsHtml('Tự động (theo nhóm / chia đều)', prev);
    }
  }

  // Navigation
  function switchTab(tab) {
    if (tab === 'admin' && state.user?.role !== 'admin') {
      toast('Chỉ Quản trị viên mới được phép vào khu vực Quản trị!', 'err');
      return;
    }
    state.activeTab = tab;
    document.querySelectorAll('#main-nav .nav-tab').forEach(b => {
      b.classList.toggle('active', b.dataset.tab === tab);
    });
    document.querySelectorAll('.tab-panel').forEach(p => {
      p.classList.toggle('hidden', p.id !== `tab-${tab}`);
    });
    if (tab === 'admin') loadAdminPanel();
  }

  document.querySelectorAll('#main-nav .nav-tab').forEach(btn => {
    btn.addEventListener('click', () => switchTab(btn.dataset.tab));
  });
  $('hdr-runner-pill').addEventListener('click', () => switchTab('runners'));

  // ================= TAB 1: GROUPS & ACCOUNTS =================
  function renderGroups(isAuto = false) {
    const bar = $('group-tabs-bar');
    const ungroupedCount = state.accounts.filter(a => !a.groupId).length;
    const html = [
      `<button type="button" class="group-tab ${state.activeGroupId === '__all__' ? 'active' : ''}" data-gid="__all__">Tất cả (${state.accounts.length})</button>`,
      `<button type="button" class="group-tab ${state.activeGroupId === '__none__' ? 'active' : ''}" data-gid="__none__">Chưa phân nhóm (${ungroupedCount})</button>`,
      ...state.groups.map(g => `
        <button type="button" class="group-tab ${state.activeGroupId === g.id ? 'active' : ''}" data-gid="${esc(g.id)}">
          ${g.hasCustomConfig ? '<span class="dot dot-green" title="Nhóm có cấu hình riêng"></span>' : ''}
          📁 ${esc(g.name)} (${g.accountCount})
        </button>
      `),
      `<button type="button" class="group-tab add-btn" id="btn-create-group">+ Tạo nhóm tab</button>`,
    ];
    bar.innerHTML = html.join('');

    bar.querySelectorAll('[data-gid]').forEach(btn => {
      btn.addEventListener('click', () => {
        state.activeGroupId = btn.dataset.gid;
        renderGroups();
        renderAccounts();
      });
    });

    $('btn-create-group').addEventListener('click', async () => {
      const name = prompt('Nhập tên nhóm tài khoản (VD: Acc chính, Clone ngồi Thương):');
      if (!name || !name.trim()) return;
      try {
        const res = await api('/api/groups', { method: 'POST', json: { name: name.trim() } });
        state.activeGroupId = res.group.id;
        await refreshAll();
        toast(`Đã tạo nhóm "${res.group.name}"`);
      } catch (err) {
        toast(err.message, 'err');
      }
    });

    // Group Action Bar
    const actionBar = $('group-action-bar');
    const activeGrp = state.groups.find(g => g.id === state.activeGroupId);
    if (!activeGrp) {
      actionBar.classList.add('hidden');
    } else if (!(isAuto && hasFocusedInput(actionBar))) {
      actionBar.classList.remove('hidden');
      const rpd = activeGrp.customConfig?.runsPerDay || state.user.defaultConfig?.runsPerDay || 10;
      actionBar.innerHTML = `
        <div>
          <strong>📁 Nhóm: ${esc(activeGrp.name)}</strong> (${activeGrp.accountCount} acc)
          · ${activeGrp.hasCustomConfig ? '<span class="badge badge-emerald">Cấu hình riêng</span>' : '<span class="badge badge-muted">Theo mặc định</span>'}
          · ${activeGrp.assignedRunnerName ? `<span class="badge badge-indigo">📱 ${esc(activeGrp.assignedRunnerName)}</span>` : '<span class="badge badge-muted">Runner: Tự động</span>'}
          · <span class="muted">${rpd} lượt/ngày</span>
        </div>
        <div class="row-actions">
          <select class="input-dark sm" id="grp-runner-select" title="Máy Runner phụ trách cho cả nhóm">${buildRunnerOptionsHtml('Runner nhóm: Tự động', activeGrp.assignedRunnerId || '')}</select>
          <button type="button" class="btn btn-primary sm" id="grp-btn-cfg">⚙ Cài nhiệm vụ nhóm này</button>
          <button type="button" class="btn btn-emerald sm" id="grp-btn-run">▶ Chạy hết nhóm</button>
          <button type="button" class="btn btn-ghost sm" id="grp-btn-on">Bật nhóm</button>
          <button type="button" class="btn btn-ghost sm" id="grp-btn-off">Tắt nhóm</button>
          <button type="button" class="btn btn-ghost sm" id="grp-btn-rename">✎ Đổi tên</button>
          <button type="button" class="btn btn-danger sm" id="grp-btn-del">🗑 Xóa nhóm</button>
        </div>
      `;
      $('grp-runner-select').onchange = async (e) => {
        try {
          const rid = e.target.value;
          await api(`/api/groups/${activeGrp.id}`, {
            method: 'PATCH',
            json: { assignedRunnerId: rid },
          });
          toast(rid ? `Đã gán máy Runner cho nhóm "${activeGrp.name}"` : `Nhóm "${activeGrp.name}" chuyển về Runner tự động`);
          await refreshAll();
        } catch (err) { toast(err.message, 'err'); }
      };
      $('grp-btn-cfg').onclick = () => openTaskConfigModal({
        mode: 'group',
        id: activeGrp.id,
        title: `⚙ Nhiệm vụ riêng nhóm: ${activeGrp.name}`,
        subtitle: activeGrp.hasCustomConfig
          ? 'Nhóm đang có cấu hình riêng — áp dụng cho mọi acc trong nhóm chưa cài riêng.'
          : 'Đang kế thừa Mặc định — lưu lại để gán cấu hình riêng cho nhóm này.',
        hasClear: activeGrp.hasCustomConfig,
        config: activeGrp.customConfig || state.user.defaultConfig,
      });
      $('grp-btn-run').onclick = async () => {
        try {
          const r = await api(`/api/groups/${activeGrp.id}/run`, { method: 'POST', json: {} });
          toast(`Đã xếp lịch chạy ${r.queuedAccounts} acc nhóm "${activeGrp.name}" tới ${r.runnerName}`);
          await refreshAll();
        } catch (err) { toast(err.message, 'err'); }
      };
      $('grp-btn-on').onclick = async () => {
        try {
          await api(`/api/groups/${activeGrp.id}/toggle`, { method: 'POST', json: { enabled: true } });
          toast(`Đã bật toàn bộ nhóm "${activeGrp.name}"`);
          await refreshAll();
        } catch (err) { toast(err.message, 'err'); }
      };
      $('grp-btn-off').onclick = async () => {
        try {
          await api(`/api/groups/${activeGrp.id}/toggle`, { method: 'POST', json: { enabled: false } });
          toast(`Đã tắt toàn bộ nhóm "${activeGrp.name}"`);
          await refreshAll();
        } catch (err) { toast(err.message, 'err'); }
      };
      $('grp-btn-rename').onclick = async () => {
        const next = prompt('Tên nhóm mới:', activeGrp.name);
        if (!next || !next.trim()) return;
        try {
          await api(`/api/groups/${activeGrp.id}`, { method: 'PATCH', json: { name: next.trim() } });
          toast('Đã đổi tên nhóm');
          await refreshAll();
        } catch (err) { toast(err.message, 'err'); }
      };
      $('grp-btn-del').onclick = async () => {
        if (!confirm(`Xóa nhóm "${activeGrp.name}"? Các acc trong nhóm sẽ chuyển về Chưa phân nhóm.`)) return;
        try {
          await api(`/api/groups/${activeGrp.id}`, { method: 'DELETE' });
          state.activeGroupId = '__all__';
          toast('Đã xóa nhóm');
          await refreshAll();
        } catch (err) { toast(err.message, 'err'); }
      };
    }

    // Update group dropdowns while preserving current selections and active focus
    const grpOpts = `<option value="">Chưa phân nhóm</option>` +
      state.groups.map(g => `<option value="${esc(g.id)}">📁 ${esc(g.name)}</option>`).join('');
    for (const selId of ['add-target-group', 'bulk-move-group', 'cfg-account-group-select']) {
      const sel = $(selId);
      if (!sel || document.activeElement === sel) continue;
      const prev = sel.value;
      sel.innerHTML = grpOpts;
      if ([...sel.options].some(o => o.value === prev)) sel.value = prev;
    }
  }

  function filteredAccounts() {
    const q = ($('acc-search').value || '').trim().toLowerCase();
    const sort = $('acc-sort').value;
    let list = state.accounts.filter(a => {
      if (state.activeGroupId === '__none__' && a.groupId) return false;
      if (state.activeGroupId !== '__all__' && state.activeGroupId !== '__none__' && a.groupId !== state.activeGroupId) return false;
      if (state.statusFilter === 'enabled' && !a.enabled) return false;
      if (state.statusFilter === 'disabled' && a.enabled) return false;
      if (state.statusFilter === 'running' && a.status !== 'running') return false;
      if (state.statusFilter === 'error' && a.status !== 'error') return false;
      if (q) {
        const hay = `${a.username} ${a.displayName} ${a.character} s${a.server} ${a.groupName || ''}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
    list.sort((a, b) => {
      if (sort === 'server') return a.server - b.server;
      if (sort === 'status') return a.status.localeCompare(b.status);
      if (sort === 'name') return (a.displayName || a.username).localeCompare(b.displayName || b.username);
      if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
      return b.createdAtMs - a.createdAtMs;
    });
    return list;
  }

  function renderAccounts(isAuto = false) {
    const tbody = $('accounts-tbody');
    if (isAuto && hasFocusedInput(tbody)) return;
    const list = filteredAccounts();
    updateSelectedBulkBar();

    if (list.length === 0) {
      tbody.innerHTML = `<tr><td colspan="8" class="muted" style="text-align:center;padding:24px;">Chưa có tài khoản nào trong bộ lọc này. Bấm <strong>+ Thêm acc</strong> để nhập hàng loạt hoặc tải file Excel.</td></tr>`;
      return;
    }

    tbody.innerHTML = list.map(a => {
      const srcBadge = a.configSource === 'account'
        ? '<span class="badge badge-gold">Cài riêng</span>'
        : a.configSource === 'group'
          ? '<span class="badge badge-emerald">Theo nhóm</span>'
          : '<span class="badge badge-muted">Mặc định</span>';
      const statusBadge = !a.enabled
        ? '<span class="badge badge-muted">Đã tắt</span>'
        : a.status === 'running'
          ? '<span class="badge badge-indigo">▶ Đang chạy</span>'
          : a.status === 'error'
            ? `<span class="badge badge-red" title="${esc(a.lastError || '')}">✕ Lỗi</span>`
            : a.status === 'waiting'
              ? '<span class="badge badge-amber">⏳ Nhường login</span>'
              : '<span class="badge badge-emerald">✓ Chờ lịch</span>';
      const hrs = (a.intervalHours || 2.4).toFixed(1).replace(/\.0$/, '');
      const runnerAutoLabel = (a.assignedRunnerSource === 'group' && a.assignedRunnerName)
        ? `Theo nhóm (${a.assignedRunnerName})`
        : 'Tự động';
      const runnerHint = a.effectiveAssignedRunnerId
        ? `<div class="muted sm-text mt-6">${a.strictRunnerBinding !== false ? '🔒 Khóa chặt' : '🔓 Cho fallback'}${a.assignedRunnerSource === 'group' ? ' · theo nhóm' : ''}</div>`
        : '';
      return `
        <tr>
          <td><input type="checkbox" class="row-chk" data-id="${esc(a.id)}" ${state.selectedIds.has(a.id) ? 'checked' : ''} /></td>
          <td><button type="button" class="pin-btn ${a.pinned ? 'pinned' : ''}" data-pin="${esc(a.id)}" title="Ghim">★</button></td>
          <td>
            <div style="font-weight:600;color:#fff;">
              ${esc(a.displayName || a.username)}
              ${a.groupName ? `<span class="badge badge-amber">📁 ${esc(a.groupName)}</span>` : ''}
              ${srcBadge}
            </div>
            <div class="muted sm-text">${esc(a.username)}${a.character ? ` · ${esc(a.character)}` : ''}</div>
          </td>
          <td><strong>S${a.server}</strong></td>
          <td>
            <select class="input-dark sm" style="max-width:190px;" data-acc-runner="${esc(a.id)}" title="Chọn máy Runner phụ trách">
              ${buildRunnerOptionsHtml(runnerAutoLabel, a.assignedRunnerId || '')}
            </select>
            ${runnerHint}
          </td>
          <td>${statusBadge}</td>
          <td class="tabular sm-text">
            <div><strong>${a.runsToday}/${a.runsPerDay} lượt</strong> (${hrs}h/lần)</div>
            <div class="muted">Kế tiếp: ${fmtTime(a.nextRunAtMs)} · Gần nhất: ${fmtTime(a.lastRunAtMs)}</div>
          </td>
          <td>
            <div class="row-actions">
              <button type="button" class="btn sm ${a.enabled ? 'btn-emerald' : 'btn-ghost'}" data-toggle="${esc(a.id)}">${a.enabled ? 'Đang bật' : 'Đã tắt'}</button>
              ${(a.status === 'waiting' || (a.blockedUntilMs && a.blockedUntilMs > Date.now())) ? `<button type="button" class="btn btn-amber sm" data-clear-block="${esc(a.id)}" title="Gỡ chờ nhường login">🔓 Gỡ chờ</button>` : ''}
              <button type="button" class="btn btn-primary sm" data-run="${esc(a.id)}" title="Chạy ngay">▶</button>
              <button type="button" class="btn btn-ghost sm" data-cfg="${esc(a.id)}" title="Cài đặt riêng">⚙</button>
              <button type="button" class="btn btn-ghost sm" data-log="${esc(a.id)}">Log</button>
              <button type="button" class="btn btn-danger sm" data-del="${esc(a.id)}" title="Xóa">✕</button>
            </div>
          </td>
        </tr>
      `;
    }).join('');

    tbody.querySelectorAll('.row-chk').forEach(chk => {
      chk.onchange = () => {
        if (chk.checked) state.selectedIds.add(chk.dataset.id);
        else state.selectedIds.delete(chk.dataset.id);
        updateSelectedBulkBar();
      };
    });
    tbody.querySelectorAll('[data-acc-runner]').forEach(sel => {
      sel.onchange = async () => {
        try {
          const rid = sel.value;
          await api(`/api/accounts/${sel.dataset.accRunner}`, {
            method: 'PATCH',
            json: { assignedRunnerId: rid },
          });
          toast(rid ? 'Đã gán cố định máy Runner cho tài khoản' : 'Đã chuyển tài khoản về Runner tự động');
          await refreshAll();
        } catch (err) { toast(err.message, 'err'); }
      };
    });
    tbody.querySelectorAll('[data-pin]').forEach(btn => {
      btn.onclick = async () => {
        try {
          const acc = state.accounts.find(x => x.id === btn.dataset.pin);
          await api(`/api/accounts/${acc.id}`, { method: 'PATCH', json: { pinned: !acc.pinned } });
          await refreshAll();
        } catch (err) { toast(err.message, 'err'); }
      };
    });
    tbody.querySelectorAll('[data-toggle]').forEach(btn => {
      btn.onclick = async () => {
        try {
          const acc = state.accounts.find(x => x.id === btn.dataset.toggle);
          await api(`/api/accounts/${acc.id}`, { method: 'PATCH', json: { enabled: !acc.enabled } });
          await refreshAll();
        } catch (err) { toast(err.message, 'err'); }
      };
    });
    tbody.querySelectorAll('[data-clear-block]').forEach(btn => {
      btn.onclick = async () => {
        try {
          await api(`/api/accounts/${btn.dataset.clearBlock}`, { method: 'PATCH', json: { clearBlock: true } });
          toast('Đã gỡ chờ nhường login');
          await refreshAll();
        } catch (err) { toast(err.message, 'err'); }
      };
    });
    tbody.querySelectorAll('[data-run]').forEach(btn => {
      btn.onclick = async () => {
        try {
          const r = await api(`/api/accounts/${btn.dataset.run}/run`, { method: 'POST', json: {} });
          toast(`Đã gửi lệnh chạy tới ${r.runnerName}`);
          await refreshAll();
        } catch (err) { toast(err.message, 'err'); }
      };
    });
    tbody.querySelectorAll('[data-cfg]').forEach(btn => {
      btn.onclick = () => {
        const acc = state.accounts.find(x => x.id === btn.dataset.cfg);
        openTaskConfigModal({
          mode: 'account',
          id: acc.id,
          groupId: acc.groupId || '',
          assignedRunnerId: acc.assignedRunnerId || '',
          strictRunnerBinding: acc.strictRunnerBinding !== false,
          title: `⚙ Cài nhiệm vụ riêng: ${acc.displayName || acc.username} (S${acc.server})`,
          subtitle: `Nguồn hiện tại: ${acc.configSourceLabel}. Tầng ưu tiên: Cài riêng > Theo nhóm > Mặc định.`,
          hasClear: acc.hasOverrideConfig,
          config: acc.effectiveConfig,
        });
      };
    });
    tbody.querySelectorAll('[data-log]').forEach(btn => {
      btn.onclick = () => {
        $('log-account-filter').value = btn.dataset.log;
        renderLogs();
        switchTab('logs');
      };
    });
    tbody.querySelectorAll('[data-del]').forEach(btn => {
      btn.onclick = async () => {
        if (!confirm('Xóa tài khoản này khỏi TLQLG Cloud?')) return;
        try {
          await api(`/api/accounts/${btn.dataset.del}`, { method: 'DELETE' });
          state.selectedIds.delete(btn.dataset.del);
          toast('Đã xóa tài khoản');
          await refreshAll();
        } catch (err) { toast(err.message, 'err'); }
      };
    });
  }

  function updateSelectedBulkBar() {
    const n = state.selectedIds.size;
    $('selected-bulk-bar').classList.toggle('hidden', n === 0);
    $('selected-count-label').textContent = `Đã tích ${n} tài khoản`;
  }

  $('chk-select-all').addEventListener('change', (e) => {
    const list = filteredAccounts();
    if (e.target.checked) list.forEach(a => state.selectedIds.add(a.id));
    else list.forEach(a => state.selectedIds.delete(a.id));
    renderAccounts();
  });

  $('acc-search').addEventListener('input', renderAccounts);
  $('acc-sort').addEventListener('change', renderAccounts);
  document.querySelectorAll('#status-pills .pill').forEach(p => {
    p.addEventListener('click', () => {
      state.statusFilter = p.dataset.status;
      document.querySelectorAll('#status-pills .pill').forEach(x => x.classList.toggle('active', x === p));
      renderAccounts();
    });
  });

  $('btn-enable-all').onclick = async () => {
    try {
      await api('/api/accounts/bulk-action', { method: 'POST', json: { action: 'enable' } });
      toast('Đã bật toàn bộ tài khoản');
      await refreshAll();
    } catch (err) { toast(err.message, 'err'); }
  };
  $('btn-disable-all').onclick = async () => {
    try {
      await api('/api/accounts/bulk-action', { method: 'POST', json: { action: 'disable' } });
      toast('Đã tắt toàn bộ tài khoản');
      await refreshAll();
    } catch (err) { toast(err.message, 'err'); }
  };
  $('btn-run-all').onclick = async () => {
    try {
      const r = await api('/api/accounts/bulk-action', { method: 'POST', json: { action: 'run' } });
      toast(`Đã gửi lệnh chạy ${r.queuedAccounts} acc tới ${r.runnerName}`);
      await refreshAll();
    } catch (err) { toast(err.message, 'err'); }
  };
  $('btn-bulk-move').onclick = async () => {
    try {
      await api('/api/accounts/bulk-action', {
        method: 'POST',
        json: { action: 'assign_group', accountIds: [...state.selectedIds], groupId: $('bulk-move-group').value },
      });
      state.selectedIds.clear();
      toast('Đã chuyển nhóm cho các tài khoản đã chọn');
      await refreshAll();
    } catch (err) { toast(err.message, 'err'); }
  };
  $('btn-bulk-runner').onclick = async () => {
    try {
      const rid = $('bulk-assign-runner').value;
      await api('/api/accounts/bulk-action', {
        method: 'POST',
        json: { action: 'assign_runner', accountIds: [...state.selectedIds], assignedRunnerId: rid },
      });
      state.selectedIds.clear();
      toast(rid ? 'Đã gán cố định máy Runner cho các tài khoản đã chọn' : 'Đã bỏ gán cố định Runner');
      await refreshAll();
    } catch (err) { toast(err.message, 'err'); }
  };
  $('btn-bulk-run').onclick = async () => {
    try {
      const r = await api('/api/accounts/bulk-action', {
        method: 'POST',
        json: { action: 'run', accountIds: [...state.selectedIds] },
      });
      toast(`Đã gửi lệnh chạy ${r.queuedAccounts} acc đã chọn tới ${r.runnerName}`);
      await refreshAll();
    } catch (err) { toast(err.message, 'err'); }
  };
  $('btn-bulk-cfg').onclick = () => {
    openTaskConfigModal({
      mode: 'selected',
      accountIds: [...state.selectedIds],
      title: `⚙ Cài nhiệm vụ cho ${state.selectedIds.size} acc đang tích`,
      subtitle: 'Lưu sẽ áp dụng cấu hình riêng trực tiếp cho các tài khoản đang tích chọn.',
      hasClear: false,
      config: state.user.defaultConfig,
    });
  };

  $('btn-default-cfg').onclick = () => {
    openTaskConfigModal({
      mode: 'default',
      title: '⚙ Nhiệm vụ mặc định (Tầng gốc)',
      subtitle: 'Áp dụng cho mọi tài khoản chưa cài riêng và chưa nằm trong nhóm có cấu hình riêng.',
      hasClear: false,
      config: state.user.defaultConfig,
    });
  };

  // Add Account Modal
  $('btn-add-acc').onclick = () => {
    if (state.activeGroupId !== '__all__' && state.activeGroupId !== '__none__') {
      $('add-target-group').value = state.activeGroupId;
    }
    $('modal-add-acc').classList.remove('hidden');
  };
  document.querySelectorAll('[data-add-mode]').forEach(btn => {
    btn.onclick = () => {
      const m = btn.dataset.addMode;
      document.querySelectorAll('[data-add-mode]').forEach(b => b.classList.toggle('active', b === btn));
      $('add-mode-text').classList.toggle('hidden', m !== 'text');
      $('add-mode-file').classList.toggle('hidden', m !== 'file');
    };
  });
  $('btn-submit-bulk-text').onclick = async () => {
    try {
      const res = await api('/api/accounts/bulk', {
        method: 'POST',
        json: {
          raw: $('add-raw-list').value,
          defaultServer: Number($('add-default-server').value) || 552,
          groupId: $('add-target-group').value || null,
          assignedRunnerId: $('add-target-runner')?.value || null,
        },
      });
      $('add-raw-list').value = '';
      $('modal-add-acc').classList.add('hidden');
      toast(`Đã thêm ${res.added} tài khoản (bỏ qua trùng/vượt mức: ${res.skipped})`);
      await refreshAll();
    } catch (err) { toast(err.message, 'err'); }
  };
  $('btn-submit-bulk-file').onclick = async () => {
    const file = $('add-file-input').files?.[0];
    if (!file) return toast('Hãy chọn file .xlsx hoặc .csv', 'err');
    try {
      const buf = await file.arrayBuffer();
      const sv = Number($('add-default-server').value) || 552;
      const gid = $('add-target-group').value || '';
      const rid = $('add-target-runner')?.value || '';
      const q = new URLSearchParams({ defaultServer: String(sv), groupId: gid, assignedRunnerId: rid, filename: file.name });
      const res = await api(`/api/accounts/import-xlsx?${q}`, {
        method: 'POST',
        body: buf,
        headers: { 'Content-Type': 'application/octet-stream' },
      });
      $('add-file-input').value = '';
      $('modal-add-acc').classList.add('hidden');
      toast(`Nhập file thành công: thêm ${res.added} acc (bỏ qua: ${res.skipped})`);
      await refreshAll();
    } catch (err) { toast(err.message, 'err'); }
  };

  // ================= 5-TAB TASK CONFIG MODAL =================
  function openTaskConfigModal(ctx) {
    state.cfgContext = {
      ...ctx,
      draft: JSON.parse(JSON.stringify(ctx.config || {})),
    };
    state.cfgActiveTab = '1';
    $('cfg-modal-title').textContent = ctx.title;
    $('cfg-modal-subtitle').textContent = ctx.subtitle || '';
    $('btn-cfg-clear-override').classList.toggle('hidden', !ctx.hasClear);
    $('btn-cfg-apply-all').classList.toggle('hidden', ctx.mode !== 'default');
    $('btn-cfg-apply-selected').classList.toggle('hidden', state.selectedIds.size === 0 || ctx.mode === 'selected');
    $('btn-cfg-apply-selected').textContent = `Áp dụng cho ${state.selectedIds.size} acc đang tích`;

    const grpRow = $('cfg-account-group-row');
    grpRow.classList.toggle('hidden', ctx.mode !== 'account');
    if (ctx.mode === 'account') {
      $('cfg-account-group-select').value = ctx.groupId || '';
      $('cfg-account-runner-select').value = ctx.assignedRunnerId || '';
      $('cfg-account-strict-runner').checked = ctx.strictRunnerBinding !== false;
    }

    document.querySelectorAll('#cfg-subtabs .subtab').forEach(b => {
      b.classList.toggle('active', b.dataset.cfgtab === '1');
    });
    renderCfgTabBody();
    $('modal-task-cfg').classList.remove('hidden');
  }

  document.querySelectorAll('#cfg-subtabs .subtab').forEach(btn => {
    btn.onclick = () => {
      readCfgInputsIntoDraft();
      state.cfgActiveTab = btn.dataset.cfgtab;
      document.querySelectorAll('#cfg-subtabs .subtab').forEach(b => b.classList.toggle('active', b === btn));
      renderCfgTabBody();
    };
  });

  function cb(key, label, isKnb = false) {
    const c = state.cfgContext.draft;
    return `<label class="check-item ${isKnb ? 'knb' : ''}">
      <input type="checkbox" data-cfg-bool="${key}" ${c[key] ? 'checked' : ''} />
      <span>${label}${isKnb ? ' <span class="badge badge-amber">KNB</span>' : ''}</span>
    </label>`;
  }

  function renderCfgTabBody() {
    const c = state.cfgContext.draft;
    const body = $('cfg-tabs-body');
    const t = state.cfgActiveTab;

    if (t === '1') {
      body.innerHTML = `
        <div class="cfg-group">
          <div class="cfg-group-title">Phủ Trạch hàng ngày</div>
          <div class="check-grid">
            ${cb('phuTrach', 'Sư Gia (Chính Vụ)')}
            ${cb('hoaAn', 'Hoa An (Trưng thu 1 chạm)')}
            ${cb('hoangCung', 'Hoàng Cung (Bái & Bổng Lộc)')}
            ${cb('hongNhan', 'Hồng Nhan (Truyền gọi 1 chạm)')}
            ${cb('nuoiCon', 'Nuôi Con (1 chạm)')}
            ${cb('thuVien', 'Thư Viện (Thu hoạch + học lại)')}
            ${cb('luuDay', 'Nhận thưởng Lưu Đày')}
            ${cb('tranThu', 'Nuôi Trân Thú (miễn phí)')}
            ${cb('duyenTanPhong', 'Nhận Duyên Tận Phòng')}
          </div>
          <div class="form-grid-2 mt-12">
            <label class="field-label">Đáp án Sư Gia
              <select class="input-dark sm" data-cfg-num="suGiaChoice">
                <option value="2" ${c.suGiaChoice === 2 ? 'selected' : ''}>2 — Lấy Chính Tích</option>
                <option value="1" ${c.suGiaChoice === 1 ? 'selected' : ''}>1 — Lấy Tài Nguyên</option>
              </select>
            </label>
            <label class="field-label">ID Môn khách ưu tiên Thư Viện (trống = cao nhất)
              <input class="input-dark sm" data-cfg-str="thuVienRetainerIds" value="${esc(c.thuVienRetainerIds || '')}" placeholder="VD: 1,9,17" />
            </label>
          </div>
        </div>
        <div class="cfg-group">
          <div class="cfg-group-title">Sứ Tiết Quan Phủ (chỉ ngồi ghế trống · reset 11:00 VN)</div>
          <div class="check-grid">
            ${cb('trungThuQuanPhu', 'Trưng thu cứ điểm Quan Phủ')}
            ${cb('tuNgoiPhu', 'Tự ngồi Phủ Đệ (cấp 1–4)')}
            ${cb('tuNgoiVien', 'Tự ngồi Quan / Thư / Thương Viện')}
            ${cb('vienQuan', 'Mục Quan Viện')}
            ${cb('vienThu', 'Mục Thư Viện')}
            ${cb('vienThuong', 'Mục Thương Viện')}
          </div>
          <div class="form-grid-3 mt-12">
            <label class="field-label">Cấp Phủ Đệ (1–4)
              <select class="input-dark sm" data-cfg-num="phuLevel">
                ${[1, 2, 3, 4].map(n => `<option value="${n}" ${c.phuLevel === n ? 'selected' : ''}>Phủ Đệ cấp ${n}</option>`).join('')}
              </select>
            </label>
            <label class="field-label">Cấp Quan Viện (1–6)
              <select class="input-dark sm" data-cfg-num="vienQuanLevel">
                ${[1, 2, 3, 4, 5, 6].map(n => `<option value="${n}" ${c.vienQuanLevel === n ? 'selected' : ''}>Quan Viện cấp ${n}</option>`).join('')}
              </select>
            </label>
            <label class="field-label">Cấp Thương Viện (1–6)
              <select class="input-dark sm" data-cfg-num="vienThuongLevel">
                ${[1, 2, 3, 4, 5, 6].map(n => `<option value="${n}" ${c.vienThuongLevel === n ? 'selected' : ''}>Thương Viện cấp ${n}</option>`).join('')}
              </select>
            </label>
            <label class="field-label">Cấp Thư Viện (1–6)
              <select class="input-dark sm" data-cfg-num="vienThuLevel">
                ${[1, 2, 3, 4, 5, 6].map(n => `<option value="${n}" ${c.vienThuLevel === n ? 'selected' : ''}>Thư Viện cấp ${n}</option>`).join('')}
              </select>
            </label>
            <label class="field-label">Số MK phái / bàn (1–5)
              <input type="number" min="1" max="5" class="input-dark sm" data-cfg-num="retainersPerSeat" value="${c.retainersPerSeat || 1}" />
            </label>
            <label class="field-label">Tìm sau hàng (Phủ / Viện)
              <input type="number" min="0" max="9999" class="input-dark sm" data-cfg-num="vienStartRow" value="${c.vienStartRow || 0}" />
            </label>
          </div>
        </div>
      `;
    } else if (t === '2') {
      body.innerHTML = `
        <div class="cfg-group">
          <div class="cfg-group-title">Bản Đồ & Vòng lặp ngày</div>
          <div class="check-grid">
            ${cb('thamHoi', 'Thăm Hỏi (chỉ lượt miễn phí)')}
            ${cb('nhaLao', 'Nhà Lao (đánh danh vọng)')}
            ${cb('bangXepHang', 'Bái BXH (SV + LSV + Huy Chương)')}
            ${cb('nganHieu', 'Ngân Hiệu (xếp HN + tiếp khách)')}
            ${cb('binhKho', 'Binh Khố (rèn miễn phí)')}
            ${cb('tangKinhCac', 'Tàng Kinh Các (nhận + học)')}
            ${cb('phuDaoTangKinhCac', 'Phụ đạo Tàng Kinh Các')}
            ${cb('trieuHoi', 'Triều Hội (nhận thu nhập)')}
            ${cb('noiCac', 'Xử lý Nội Các')}
            ${cb('thaoPhat', 'Thảo Phạt')}
            ${cb('thongThuong', 'Thông Thương')}
            ${cb('tangCapMonKhach', 'Tăng cấp Môn Khách (0/10 · +10 sôi nổi · 0 KNB)')}
            ${cb('vuotAi', 'Vượt Ải (0/16 · +10 sôi nổi · 0 KNB)')}
          </div>
          <div class="form-grid-3 mt-12">
            <label class="field-label">Chế độ đánh Nhà Lao
              <select class="input-dark sm" data-cfg-str="prisonMode">
                <option value="every_day_full" ${c.prisonMode === 'every_day_full' ? 'selected' : ''}>1 ngày 1 lần (đánh hết)</option>
                <option value="every_two_days_full" ${c.prisonMode === 'every_two_days_full' ? 'selected' : ''}>2 ngày 1 lần</option>
                <option value="cycle_5_then_full" ${c.prisonMode === 'cycle_5_then_full' ? 'selected' : ''}>Ngày 1: 5 phạm · Ngày 2: hết</option>
                <option value="cycle_7_then_full" ${c.prisonMode === 'cycle_7_then_full' ? 'selected' : ''}>Ngày 1: 7 phạm · Ngày 2: hết</option>
              </select>
            </label>
            <label class="field-label">Thảo Phạt (số ải)
              <input type="number" min="1" max="500" class="input-dark sm" data-cfg-num="thaoPhatStages" value="${c.thaoPhatStages || 10}" />
            </label>
            <label class="field-label">Thông Thương (số ải)
              <input type="number" min="1" max="500" class="input-dark sm" data-cfg-num="thongThuongStages" value="${c.thongThuongStages || 10}" />
            </label>
          </div>
        </div>
        <div class="cfg-group">
          <div class="cfg-group-title">Ghép Đạo Cụ & Cửa Tiệm (mục tiêu KNB tắt mặc định)</div>
          <div class="check-grid">
            ${cb('ghepThuKhieuChienFree', 'Ghép Thư Khiêu Chiến (0 KNB)')}
            ${cb('ghepThuMoiChienFree', 'Ghép Thư Mời Chiến (0 KNB)')}
            ${cb('ghepThuDienVoKnb', 'Ghép Thư Diễn Võ (100 KNB)', true)}
            ${cb('ghepThuTruyNaKnb', 'Ghép Thư Truy Nã (200 KNB)', true)}
            ${cb('muaTuiThomThanMatKnb', 'Mua Túi Thơm Thân Mật', true)}
            ${cb('muaTuiThomMiLucKnb', 'Mua Túi Thơm Mị Lực', true)}
          </div>
        </div>
      `;
    } else if (t === '3') {
      const shop = c.lmShopItems || {};
      body.innerHTML = `
        <div class="cfg-group">
          <div class="cfg-group-title">Hoạt động Liên Minh</div>
          <div class="form-grid-2 mb-12">
            <label class="field-label">Xây dựng Liên Minh
              <select class="input-dark sm" data-cfg-str="lmBuildMode">
                <option value="off" ${c.lmBuildMode === 'off' ? 'selected' : ''}>Tắt (an toàn KNB)</option>
                <option value="item_400" ${c.lmBuildMode === 'item_400' ? 'selected' : ''}>Đạo cụ xây (400 cống hiến)</option>
                <option value="item_1200" ${c.lmBuildMode === 'item_1200' ? 'selected' : ''}>Đạo cụ xây cao cấp (1200 CH)</option>
                <option value="knb_10" ${c.lmBuildMode === 'knb_10' ? 'selected' : ''}>Sơ cấp (10 KNB)</option>
                <option value="knb_50" ${c.lmBuildMode === 'knb_50' ? 'selected' : ''}>Trung cấp (50 KNB)</option>
                <option value="knb_200" ${c.lmBuildMode === 'knb_200' ? 'selected' : ''}>Cao cấp (200 KNB)</option>
              </select>
            </label>
            <label class="field-label">Cống nạp đẩy xe
              <select class="input-dark sm" data-cfg-num="lmCarTier">
                <option value="0" ${c.lmCarTier === 0 ? 'selected' : ''}>Tắt</option>
                <option value="1" ${c.lmCarTier === 1 ? 'selected' : ''}>Xe 1 (1000 điểm)</option>
                <option value="2" ${c.lmCarTier === 2 ? 'selected' : ''}>Xe 2 (2000 điểm)</option>
                <option value="3" ${c.lmCarTier === 3 ? 'selected' : ''}>Xe 3 (3000 điểm)</option>
              </select>
            </label>
          </div>
          <div class="check-grid">
            ${cb('lmCarFallbackLower', 'Hết xe cao tự hạ xuống xe thấp')}
            ${cb('lmBossMain', 'Boss Chính Liên Minh')}
            ${cb('lmBossElite', 'Boss Tinh Anh Liên Minh')}
            ${cb('lmQuickTutor', 'Phụ đạo nhanh trong LM')}
            ${cb('lmClaimRecharge', 'Nhận thưởng Mốc Nạp LM')}
            ${cb('lmClaimTranhBa', 'Nhận thưởng LM Tranh Bá')}
          </div>
        </div>
        <div class="cfg-group">
          <div class="cfg-group-title">Đổi vật phẩm Shop Liên Minh (nhập số lượng, 0 = không đổi)</div>
          <div class="form-grid-2">
            ${window.TLQLG_DATA.lmShopCatalog.map(item => `
              <label class="field-label">${esc(item.name)}
                <input type="number" min="0" max="99" class="input-dark sm" data-lm-shop="${item.id}" value="${shop[item.id] || 0}" />
              </label>
            `).join('')}
          </div>
        </div>
      `;
    } else if (t === '4') {
      const zones = Array.isArray(c.tranhDoatZones) ? c.tranhDoatZones : [];
      body.innerHTML = `
        <div class="cfg-group">
          <div class="cfg-group-title">Boss Giờ Vàng (Mông Cổ · Cát Nhĩ Đan · Tam Phiên)</div>
          <div class="form-grid-3">
            <label class="field-label">Mông Cổ (12h–14h hằng ngày)
              <select class="input-dark sm" data-cfg-str="bossMongCoMode">
                <option value="off" ${c.bossMongCoMode === 'off' ? 'selected' : ''}>Tắt</option>
                <option value="cycle" ${c.bossMongCoMode === 'cycle' ? 'selected' : ''}>Đánh kèm chu kỳ thường</option>
                <option value="priority" ${c.bossMongCoMode === 'priority' ? 'selected' : ''}>★ Ưu tiên chỉ đánh Boss</option>
              </select>
            </label>
            <label class="field-label">Cát Nhĩ Đan (20h–21h T2–T6)
              <select class="input-dark sm" data-cfg-str="bossCatNhiDanMode">
                <option value="off" ${c.bossCatNhiDanMode === 'off' ? 'selected' : ''}>Tắt</option>
                <option value="cycle" ${c.bossCatNhiDanMode === 'cycle' ? 'selected' : ''}>Đánh kèm chu kỳ thường</option>
                <option value="priority" ${c.bossCatNhiDanMode === 'priority' ? 'selected' : ''}>★ Ưu tiên chỉ đánh Boss</option>
              </select>
            </label>
            <label class="field-label">Tam Phiên (20h–21h T7 &amp; CN)
              <select class="input-dark sm" data-cfg-str="bossTamPhienMode">
                <option value="off" ${c.bossTamPhienMode === 'off' ? 'selected' : ''}>Tắt</option>
                <option value="cycle" ${c.bossTamPhienMode === 'cycle' ? 'selected' : ''}>Đánh kèm chu kỳ thường</option>
                <option value="priority" ${c.bossTamPhienMode === 'priority' ? 'selected' : ''}>★ Ưu tiên chỉ đánh Boss</option>
              </select>
            </label>
          </div>
          <div class="form-grid-3 mt-12">
            <label class="field-label">Giới hạn MK đánh Boss (0 = không giới hạn)
              <input type="number" min="0" max="200" class="input-dark sm" data-cfg-num="bossRetainerLimit" value="${c.bossRetainerLimit || 0}" />
            </label>
          </div>
        </div>
        <div class="cfg-group">
          <div class="cfg-group-title">Mỏ Tài Nguyên / Tranh Đoạt (chọn Khu 1–4)</div>
          <div class="check-grid">
            ${[1, 2, 3, 4].map(z => `
              <label class="check-item">
                <input type="checkbox" data-cfg-zone="${z}" ${zones.includes(z) ? 'checked' : ''} />
                <span>Khu ${z}</span>
              </label>
            `).join('')}
          </div>
        </div>
        <div class="cfg-group">
          <div class="cfg-group-title">Phụ Bản, Cửu Tử &amp; Nhất Kỵ Đương Thiên</div>
          <div class="check-grid">
            ${cb('nhaMon', 'Nha Môn')}
            ${cb('dienVoDuong', 'Diễn Võ Đường')}
            ${cb('phuongVuClaim', 'Nhận thưởng Phượng Vũ Giang Hồ Lục 2')}
            ${cb('hdPhucLoiBuySilver', 'HĐ Phúc Lợi: Mua gói Ngân Lượng')}
            ${cb('hdPhucLoiBuyKnb', 'HĐ Phúc Lợi: Mua gói', true)}
            ${cb('hdPhucLoiAutoPlay', 'HĐ Phúc Lợi: Tự chơi sự kiện')}
            ${cb('cuuTuClaimAll', 'Cửu Tử: Nhận tất cả thưởng')}
            ${cb('cuuTuClaimFlag', 'Cửu Tử: Nhận cờ phe')}
            ${cb('cuuTuThiLuyen', 'Cửu Tử: Thí Luyện Boss to nhất')}
            ${cb('nhatKyDuongThien', 'Nhất Kỵ Đương Thiên')}
          </div>
          <div class="form-grid-3 mt-12">
            <label class="field-label">Tọa độ xả Cửu Tử (X,Y)
              <input class="input-dark sm" data-cfg-str="cuuTuCoord" value="${esc(c.cuuTuCoord || '')}" placeholder="VD: 12,8" />
            </label>
            <label class="field-label">Nhất Kỵ: Võ trường chỉ định
              <select class="input-dark sm" data-cfg-nullable-num="nhatKyHallLevel">
                <option value="" ${!c.nhatKyHallLevel ? 'selected' : ''}>Tự động theo thứ tự</option>
                ${[9, 8, 7, 6, 5, 4, 3, 2, 1].map(lv => `<option value="${lv}" ${c.nhatKyHallLevel === lv ? 'selected' : ''}>Thành ${lv} (${lv === 9 ? 'Cửu' : lv === 1 ? 'Nhất' : lv} Phẩm)</option>`).join('')}
              </select>
            </label>
            <label class="field-label">Nhất Kỵ: MK chỉ định
              <input class="input-dark sm" data-cfg-str="nhatKyDesignatedRetainer" value="${esc(c.nhatKyDesignatedRetainer || '')}" placeholder="Trống = tự chọn" />
            </label>
            <label class="field-label">Nhất Kỵ: Thứ tự Môn Khách
              <select class="input-dark sm" data-cfg-str="nhatKyRetainerOrder">
                <option value="weak_to_strong" ${c.nhatKyRetainerOrder !== 'strong_to_weak' ? 'selected' : ''}>Yếu → Mạnh</option>
                <option value="strong_to_weak" ${c.nhatKyRetainerOrder === 'strong_to_weak' ? 'selected' : ''}>Mạnh → Yếu</option>
              </select>
            </label>
            <label class="field-label">Nhất Kỵ: Thứ tự Võ Trường
              <select class="input-dark sm" data-cfg-str="nhatKyHallOrder">
                <option value="weak_to_strong" ${c.nhatKyHallOrder !== 'strong_to_weak' ? 'selected' : ''}>Thấp → Cao (Yếu → Mạnh)</option>
                <option value="strong_to_weak" ${c.nhatKyHallOrder === 'strong_to_weak' ? 'selected' : ''}>Cao → Thấp (Mạnh → Yếu)</option>
              </select>
            </label>
          </div>
        </div>
      `;
    } else if (t === '5') {
      const rpd = c.runsPerDay || 10;
      const hrs = (24 / rpd).toFixed(1).replace(/\.0$/, '');
      body.innerHTML = `
        <div class="cfg-group">
          <div class="cfg-group-title">Thưởng &amp; Rương hằng ngày</div>
          <div class="check-grid">
            ${cb('homThu', 'Hòm Thư (đọc & nhận mới)')}
            ${cb('phucLoi', 'Phúc Lợi (điểm danh, thẻ tháng)')}
            ${cb('chienLenh', 'Chiến Lệnh / Chương')}
            ${cb('thuongHanGio', 'Thưởng Hạn Giờ')}
            ${cb('thuongHdServer', 'Thưởng HĐ Server (BXH)')}
            ${cb('thanhTuu', 'Thành Tựu')}
            ${cb('nvNgay', 'NV Ngày (mở rương cuối vòng)')}
            ${cb('hdLienServer', 'Nhận thưởng HĐ Liên Server')}
          </div>
        </div>
        <div class="cfg-group">
          <div class="cfg-group-title">Lịch chạy chu kỳ (Reset 00:06 VN) &amp; Xử lý đăng nhập trùng</div>
          <div class="form-grid-3">
            <label class="field-label">Số lượt chạy tối đa / ngày (1–100)
              <input type="number" min="1" max="100" id="cfg-runs-per-day-input" class="input-dark sm" data-cfg-num="runsPerDay" value="${rpd}" />
              <span id="cfg-runs-interval-hint" class="green sm-text">→ Mỗi ${Math.round(1440 / rpd)} phút (${hrs} giờ) quay lại chạy 1 lượt</span>
            </label>
            <label class="field-label">Khi bị đăng nhập trùng
              <select class="input-dark sm" data-cfg-str="loginConflictMode">
                <option value="yield_player" ${c.loginConflictMode !== 'compete' ? 'selected' : ''}>Nhường người chơi &amp; đợi N giây</option>
                <option value="compete" ${c.loginConflictMode === 'compete' ? 'selected' : ''}>Tranh login (thử lại sau 15 giây)</option>
              </select>
            </label>
            <label class="field-label">Thời gian nhường (giây)
              <input type="number" min="15" max="14400" class="input-dark sm" data-cfg-num="conflictWaitSeconds" value="${c.conflictWaitSeconds || 300}" />
            </label>
          </div>
        </div>
      `;
      const rpdEl = $('cfg-runs-per-day-input');
      const hintEl = $('cfg-runs-interval-hint');
      if (rpdEl && hintEl) {
        rpdEl.oninput = () => {
          const n = Math.max(1, Math.min(100, parseInt(rpdEl.value, 10) || 1));
          const mins = Math.round(1440 / n);
          const h = (24 / n).toFixed(1).replace(/\.0$/, '');
          hintEl.textContent = `→ Mỗi ${mins} phút (${h} giờ) quay lại chạy 1 lượt`;
        };
      }
    }
  }

  function readCfgInputsIntoDraft() {
    if (!state.cfgContext) return;
    const c = state.cfgContext.draft;
    const body = $('cfg-tabs-body');
    body.querySelectorAll('[data-cfg-bool]').forEach(el => {
      c[el.dataset.cfgBool] = el.checked;
    });
    body.querySelectorAll('[data-cfg-num]').forEach(el => {
      c[el.dataset.cfgNum] = Number(el.value) || 0;
    });
    body.querySelectorAll('[data-cfg-nullable-num]').forEach(el => {
      c[el.dataset.cfgNullableNum] = el.value ? Number(el.value) : null;
    });
    body.querySelectorAll('[data-cfg-str]').forEach(el => {
      c[el.dataset.cfgStr] = el.value;
    });
    const shopInputs = body.querySelectorAll('[data-lm-shop]');
    if (shopInputs.length > 0) {
      const shop = {};
      shopInputs.forEach(el => {
        const v = Number(el.value) || 0;
        if (v > 0) shop[el.dataset.lmShop] = v;
      });
      c.lmShopItems = shop;
    }
    const zoneChecks = body.querySelectorAll('[data-cfg-zone]');
    if (zoneChecks.length > 0) {
      const selectedZones = [];
      zoneChecks.forEach(el => {
        if (el.checked) selectedZones.push(Number(el.dataset.cfgZone));
      });
      c.tranhDoatZones = selectedZones.sort((a, b) => a - b);
    }
  }

  $('btn-cfg-safe-all').onclick = () => {
    readCfgInputsIntoDraft();
    const c = state.cfgContext.draft;
    Object.assign(c, {
      phuTrach: true, tangCapMonKhach: true, hoaAn: true, hoangCung: true, hongNhan: true, nuoiCon: true,
      thuVien: true, luuDay: true, tranThu: true, thamHoi: true, nhaLao: true, noiCac: true,
      bangXepHang: true, binhKho: true, tangKinhCac: true, thaoPhat: true, thongThuong: true, vuotAi: true,
      ghepThuKhieuChienFree: true, ghepThuMoiChienFree: true, homThu: true, phucLoi: true, nvNgay: true, thanhTuu: true,
      // Protect KNB
      ghepThuDienVoKnb: false, ghepThuTruyNaKnb: false, muaTuiThomThanMatKnb: false,
      muaTuiThomMiLucKnb: false, hdPhucLoiBuyKnb: false,
    });
    renderCfgTabBody();
    toast('Đã bật toàn bộ nhiệm vụ an toàn (0 KNB)');
  };

  async function saveTaskConfig(overrideScope) {
    readCfgInputsIntoDraft();
    const ctx = state.cfgContext;
    const cfg = ctx.draft;
    try {
      if (overrideScope === 'all') {
        await api('/api/config/default', { method: 'PUT', json: { config: cfg, applyScope: 'all' } });
        toast('Đã áp dụng đè cho toàn bộ tài khoản & nhóm!');
      } else if (overrideScope === 'selected' || ctx.mode === 'selected') {
        const ids = ctx.accountIds || [...state.selectedIds];
        await api('/api/config/default', { method: 'PUT', json: { config: cfg, applyScope: 'selected', accountIds: ids } });
        toast(`Đã áp dụng cấu hình riêng cho ${ids.length} tài khoản!`);
      } else if (ctx.mode === 'default') {
        await api('/api/config/default', { method: 'PUT', json: { config: cfg, applyScope: 'default' } });
        toast('Đã lưu Nhiệm vụ mặc định!');
      } else if (ctx.mode === 'group') {
        await api(`/api/groups/${ctx.id}/config`, { method: 'PUT', json: { config: cfg } });
        toast('Đã lưu cấu hình riêng cho nhóm!');
      } else if (ctx.mode === 'account') {
        const newGrp = $('cfg-account-group-select').value;
        const newRunner = $('cfg-account-runner-select').value;
        const strictRunner = $('cfg-account-strict-runner').checked;
        await api(`/api/accounts/${ctx.id}`, {
          method: 'PATCH',
          json: {
            groupId: newGrp,
            assignedRunnerId: newRunner,
            strictRunnerBinding: strictRunner,
          },
        });
        await api(`/api/accounts/${ctx.id}/config`, { method: 'PUT', json: { config: cfg } });
        toast('Đã lưu cấu hình riêng cho tài khoản!');
      }
      $('modal-task-cfg').classList.add('hidden');
      await refreshAll();
    } catch (err) {
      toast(err.message, 'err');
    }
  }

  $('btn-cfg-save').onclick = () => saveTaskConfig(null);
  $('btn-cfg-apply-all').onclick = () => saveTaskConfig('all');
  $('btn-cfg-apply-selected').onclick = () => saveTaskConfig('selected');
  $('btn-cfg-clear-override').onclick = async () => {
    const ctx = state.cfgContext;
    try {
      if (ctx.mode === 'group') {
        await api(`/api/groups/${ctx.id}/config`, { method: 'PUT', json: { clear: true } });
        toast('Đã xóa cấu hình riêng của nhóm (kế thừa Mặc định)');
      } else if (ctx.mode === 'account') {
        await api(`/api/accounts/${ctx.id}/config`, { method: 'PUT', json: { clear: true } });
        toast('Đã xóa cấu hình riêng của tài khoản (kế thừa Theo nhóm / Mặc định)');
      }
      $('modal-task-cfg').classList.add('hidden');
      await refreshAll();
    } catch (err) { toast(err.message, 'err'); }
  };

  // ================= TAB 2: DÒ KINH THÀNH =================
  function renderKinhThanh(isAuto = false) {
    const ktBait = $('kt-bait');
    if (ktBait && !(isAuto && document.activeElement === ktBait)) {
      const prevBait = ktBait.value;
      ktBait.innerHTML = `<option value="">-- Không chỉ định --</option>` +
        state.accounts.map(a => `<option value="${esc(a.id)}">${esc(a.displayName || a.username)} (S${a.server})</option>`).join('');
      if ([...ktBait.options].some(o => o.value === prevBait)) ktBait.value = prevBait;
    }
    const ktRunner = $('kt-runner');
    if (ktRunner && !(isAuto && document.activeElement === ktRunner)) {
      const prevRunner = ktRunner.value;
      ktRunner.innerHTML = state.runners.length === 0
        ? `<option value="">(Chưa có thiết bị Runner)</option>`
        : state.runners.map(r => `<option value="${esc(r.id)}">${r.online ? '🟢' : '🔴'} ${esc(r.name)}</option>`).join('');
      if ([...ktRunner.options].some(o => o.value === prevRunner)) ktRunner.value = prevRunner;
    }

    const tbody = $('kt-history-tbody');
    if (state.ktHistory.length === 0) {
      tbody.innerHTML = `<tr><td colspan="5" class="muted" style="text-align:center;padding:18px;">Chưa có lịch sử dò Kinh Thành.</td></tr>`;
      return;
    }
    tbody.innerHTML = state.ktHistory.map(h => `
      <tr>
        <td class="tabular sm-text">${fmtTime(h.timestampMs)}</td>
        <td><strong>${esc(h.query)}</strong></td>
        <td class="sm-text">${esc(h.baitAccount || '—')}${h.server ? ` (S${h.server})` : ''}</td>
        <td><span class="badge ${h.status === 'done' ? 'badge-emerald' : h.status === 'queued' ? 'badge-indigo' : 'badge-amber'}">${esc(h.status)}</span></td>
        <td>${esc(h.result)}</td>
      </tr>
    `).join('');
  }

  $('btn-kt-search').onclick = async () => {
    const query = $('kt-query').value.trim();
    if (!query) return toast('Nhập tên nhân vật cần dò!', 'err');
    try {
      const res = await api('/api/kinh-thanh/search', {
        method: 'POST',
        json: { query, baitAccountId: $('kt-bait').value || null, runnerId: $('kt-runner').value || null },
      });
      toast(res.record.result);
      await refreshAll();
    } catch (err) { toast(err.message, 'err'); }
  };
  $('btn-kt-refresh').onclick = async () => {
    try { await refreshAll(); } catch (err) { toast(err.message, 'err'); }
  };

  // ================= TAB 3: HOẠT ĐỘNG & LOG =================
  function renderLogs() {
    const sel = $('log-account-filter');
    const prev = sel.value;
    sel.innerHTML = `<option value="">Tất cả tài khoản</option>` +
      state.accounts.map(a => `<option value="${esc(a.id)}">${esc(a.displayName || a.username)} (S${a.server})</option>`).join('');
    if ([...sel.options].some(o => o.value === prev)) sel.value = prev;

    const filterId = sel.value;
    const rows = filterId ? state.logs.filter(l => l.accountId === filterId) : state.logs;
    const tbody = $('logs-tbody');
    if (rows.length === 0) {
      tbody.innerHTML = `<tr><td colspan="5" class="muted" style="text-align:center;padding:20px;">Chưa có nhật ký chạy nào. Khi Runner thực thi, log từng bước ✓ / • / ✕ sẽ hiển thị real-time tại đây.</td></tr>`;
      return;
    }
    tbody.innerHTML = rows.map(l => {
      const steps = l.steps || [];
      const ok = steps.filter(s => s.outcome === 'completed' || s.outcome === 'done').length;
      const skipped = steps.filter(s => s.outcome === 'noFreeAttempts' || s.outcome === 'skipped').length;
      const err = steps.length - ok - skipped;
      return `
        <tr>
          <td class="tabular sm-text">${fmtTime(l.timestampMs)}</td>
          <td><strong>${esc(l.username)}</strong> <span class="muted">(S${l.server})</span></td>
          <td><span class="badge ${err > 0 ? 'badge-amber' : 'badge-emerald'}">${esc(l.status)}</span></td>
          <td class="sm-text tabular"><span class="green">✓ ${ok}</span> · <span class="muted">• ${skipped} hết lượt</span> · <span class="red">✕ ${err}</span> · Tổng ${steps.length}</td>
          <td><button type="button" class="btn btn-ghost sm" data-view-log="${esc(l.id)}">Xem</button></td>
        </tr>
      `;
    }).join('');

    tbody.querySelectorAll('[data-view-log]').forEach(btn => {
      btn.onclick = () => {
        const log = state.logs.find(x => x.id === btn.dataset.viewLog);
        if (!log) return;
        $('log-detail-title').textContent = `${log.username} (SV ${log.server})`;
        $('log-detail-meta').textContent = `${fmtTime(log.timestampMs)} · ${log.status}`;
        $('log-detail-steps').innerHTML = (log.steps || []).length === 0
          ? '<p class="muted">Không có chi tiết từng bước.</p>'
          : log.steps.map(s => {
              const icon = (s.outcome === 'completed' || s.outcome === 'done') ? '<span class="green">✓ Thành công</span>'
                : (s.outcome === 'noFreeAttempts' || s.outcome === 'skipped') ? '<span class="muted">• Hết lượt / Bỏ qua</span>'
                : '<span class="red">✕ Chưa thành công</span>';
              return `<div class="log-step">
                <div><strong>${esc(s.task)}</strong>${s.confirmedAttempts > 0 ? ` (${s.confirmedAttempts} lượt)` : ''}${s.note ? `<div class="muted sm-text">${esc(s.note)}</div>` : ''}</div>
                <div>${icon}</div>
              </div>`;
            }).join('');
        $('modal-log-detail').classList.remove('hidden');
      };
    });
  }
  $('log-account-filter').onchange = renderLogs;
  $('btn-refresh-logs').onclick = async () => {
    try { await refreshAll(); } catch (err) { toast(err.message, 'err'); }
  };

  // ================= TAB 4: 6 CALCULATORS =================
  document.querySelectorAll('#calc-subtabs .subtab').forEach(btn => {
    btn.onclick = () => {
      state.calcSubtab = btn.dataset.calc;
      document.querySelectorAll('#calc-subtabs .subtab').forEach(b => b.classList.toggle('active', b === btn));
      renderCalculator();
    };
  });

  function renderCalculator() {
    const body = $('calc-body');
    const c = state.calcSubtab;
    const D = window.TLQLG_DATA;

    if (c === 'ids') {
      body.innerHTML = `
        <div class="form-grid-2 mb-12">
          <div class="card-soft">
            <h3 class="card-subtitle gold">161 Môn Khách</h3>
            <div class="row-actions mb-12">
              <input id="id-mk-q" class="input-dark sm" placeholder="Tìm tên hoặc ID..." />
              <select id="id-mk-spec" class="input-dark sm">
                <option value="">Tất cả chuyên môn</option>
                <option value="Võ">Võ</option><option value="Trí">Trí</option>
                <option value="Chính">Chính</option><option value="Mị">Mị</option>
                <option value="Toàn Năng">Toàn Năng</option>
              </select>
            </div>
            <div style="max-height:360px;overflow-y:auto;">
              <table class="data-table" style="min-width:0"><thead><tr><th>ID</th><th>Tên Môn Khách</th><th>Chuyên môn</th><th></th></tr></thead><tbody id="mk-tbody"></tbody></table>
            </div>
          </div>
          <div class="card-soft">
            <h3 class="card-subtitle gold">72 Hồng Nhan</h3>
            <div class="row-actions mb-12">
              <input id="id-hn-q" class="input-dark sm" placeholder="Tìm tên hoặc ID Hồng Nhan..." />
            </div>
            <div style="max-height:360px;overflow-y:auto;">
              <table class="data-table" style="min-width:0"><thead><tr><th>ID</th><th>Tên Hồng Nhan</th><th></th></tr></thead><tbody id="hn-tbody"></tbody></table>
            </div>
          </div>
        </div>
      `;
      const drawMk = () => {
        const q = $('id-mk-q').value.trim().toLowerCase();
        const sp = $('id-mk-spec').value;
        const rows = D.retainers.filter(r => (!sp || r.spec.includes(sp)) && (!q || r.name.toLowerCase().includes(q) || String(r.id) === q));
        $('mk-tbody').innerHTML = rows.map(r => `<tr><td class="tabular">#${r.id}</td><td>${esc(r.name)}</td><td><span class="badge badge-indigo">${esc(r.spec)}</span></td><td><button type="button" class="btn btn-ghost sm" data-copy="${r.id}">Copy ID</button></td></tr>`).join('');
        $('mk-tbody').querySelectorAll('[data-copy]').forEach(b => b.onclick = () => { navigator.clipboard?.writeText(b.dataset.copy); toast(`Đã copy ID #${b.dataset.copy}`); });
      };
      const drawHn = () => {
        const q = $('id-hn-q').value.trim().toLowerCase();
        const rows = D.confidants.filter(r => !q || r.name.toLowerCase().includes(q) || String(r.id) === q);
        $('hn-tbody').innerHTML = rows.map(r => `<tr><td class="tabular">#${r.id}</td><td>${esc(r.name)}</td><td><button type="button" class="btn btn-ghost sm" data-copy="${r.id}">Copy ID</button></td></tr>`).join('');
        $('hn-tbody').querySelectorAll('[data-copy]').forEach(b => b.onclick = () => { navigator.clipboard?.writeText(b.dataset.copy); toast(`Đã copy ID #${b.dataset.copy}`); });
      };
      $('id-mk-q').oninput = drawMk;
      $('id-mk-spec').onchange = drawMk;
      $('id-hn-q').oninput = drawHn;
      drawMk(); drawHn();
    } else if (c === 'power') {
      body.innerHTML = `
        <div class="form-grid-2">
          <div class="card-soft">
            <h3 class="card-subtitle gold">Dame Võ (Boss / Ải / Diễn Võ)</h3>
            <div class="form-grid-2">
              <label class="field-label">Tư chất Võ <input id="p-tcvo" type="number" class="input-dark sm" value="300" /></label>
              <label class="field-label">LV hiện tại <input id="p-lv1" type="number" class="input-dark sm" value="400" /></label>
              <label class="field-label">LV mục tiêu <input id="p-lv2" type="number" class="input-dark sm" value="450" /></label>
              <label class="field-label">Dame cộng thêm <input id="p-bonus" type="number" class="input-dark sm" value="0" /></label>
            </div>
            <label class="check-item mt-12"><input id="p-emp" type="checkbox" /> <span>Có Buff Đế (+5% Dame Võ)</span></label>
            <div id="p-dame-out" class="calc-res-box mt-12"></div>
          </div>
          <div class="card-soft">
            <h3 class="card-subtitle gold">Tổng Thế Lực MK &amp; So sánh Úp LV</h3>
            <div class="form-grid-2">
              <label class="field-label">Tổng Tư chất <input id="p-tc" type="number" class="input-dark sm" value="600" /></label>
              <label class="field-label">Tổng % Buff <input id="p-buff" type="number" class="input-dark sm" value="120" /></label>
              <label class="field-label">Buff Đan <input id="p-pill" type="number" class="input-dark sm" value="500000" /></label>
              <label class="field-label">Buff Từ Đường (%) <input id="p-td" type="number" class="input-dark sm" value="10" /></label>
            </div>
            <div id="p-power-out" class="calc-res-box mt-12"></div>
          </div>
        </div>
      `;
      const recalc = () => {
        const tcvo = +$('p-tcvo').value || 0, lv1 = +$('p-lv1').value || 1, lv2 = +$('p-lv2').value || 1;
        const bonus = +$('p-bonus').value || 0, emp = $('p-emp').checked ? 1.05 : 1;
        const d1 = (tcvo * lv1 * 5000 + bonus) * emp;
        const d2 = (tcvo * lv2 * 5000 + bonus) * emp;
        $('p-dame-out').innerHTML = `
          <div class="calc-row"><span class="muted">Dame Võ LV ${lv1}</span><strong class="green tabular">${fmtCompact(d1)}</strong></div>
          <div class="calc-row"><span class="muted">Dame Võ LV ${lv2}</span><strong class="gold tabular">${fmtCompact(d2)}</strong></div>
          <div class="calc-row"><span class="muted">Tăng thêm</span><strong class="indigo tabular">+${fmtCompact(d2 - d1)}</strong></div>
        `;
        const tc = +$('p-tc').value || 0, buff = +$('p-buff').value || 0, pill = +$('p-pill').value || 0, td = +$('p-td').value || 0;
        const calcP = (lv) => (tc * (lv * lv + lv + 18) / 10 * (1 + buff / 100) + pill) * (1 + td / 100);
        const p1 = calcP(lv1), p2 = calcP(lv2);
        $('p-power-out').innerHTML = `
          <div class="calc-row"><span class="muted">Thế Lực LV ${lv1}</span><strong class="green tabular">${fmtCompact(p1)}</strong></div>
          <div class="calc-row"><span class="muted">Thế Lực LV ${lv2}</span><strong class="gold tabular">${fmtCompact(p2)}</strong></div>
          <div class="calc-row"><span class="muted">Tăng thêm</span><strong class="indigo tabular">+${fmtCompact(p2 - p1)}</strong></div>
        `;
      };
      body.querySelectorAll('input').forEach(i => i.oninput = recalc);
      recalc();
    } else if (c === 'silver') {
      body.innerHTML = `
        <div class="form-grid-3 mb-12">
          <label class="field-label">LV hiện tại (500–599) <input id="sv-cur" type="number" min="500" max="599" class="input-dark sm" value="500" /></label>
          <label class="field-label">LV mục tiêu (501–600) <input id="sv-tgt" type="number" min="501" max="600" class="input-dark sm" value="550" /></label>
          <label class="field-label">Bạc hiện có (B = Tỷ) <input id="sv-have" type="number" min="0" class="input-dark sm" value="5000" /></label>
        </div>
        <div id="sv-summary" class="calc-res-box mb-12"></div>
        <div style="max-height:320px;overflow-y:auto;">
          <table class="data-table" style="min-width:0"><thead><tr><th>Cấp Áo</th><th>Chi phí cấp này (B)</th><th>Cộng dồn từ LV hiện tại</th></tr></thead><tbody id="sv-tbody"></tbody></table>
        </div>
      `;
      const recalc = () => {
        const cur = Math.max(500, Math.min(599, +$('sv-cur').value || 500));
        const tgt = Math.max(cur + 1, Math.min(600, +$('sv-tgt').value || 550));
        const have = +$('sv-have').value || 0;
        let need = 0, reach = cur, acc = 0;
        const rows = [];
        for (const item of D.silverLevels501to600) {
          if (item.lv <= cur) continue;
          acc += item.costB;
          if (acc <= have) reach = item.lv;
          if (item.lv <= tgt) need += item.costB;
          rows.push(`<tr><td><strong>LV ${item.lv}</strong></td><td class="tabular">${item.costB.toFixed(2)} B</td><td class="tabular">${acc >= 1000 ? (acc / 1000).toFixed(2) + ' T' : acc.toFixed(2) + ' B'}</td></tr>`);
        }
        const diff = have - need;
        $('sv-summary').innerHTML = `
          <div class="calc-row"><span class="muted">Tổng Bạc cần (LV ${cur} → ${tgt})</span><strong class="gold tabular">${need.toFixed(2)} B (${(need / 1000).toFixed(2)} T)</strong></div>
          <div class="calc-row"><span class="muted">Cấp tối đa úp được với ${have} B</span><strong class="green tabular">LV ${reach}</strong></div>
          <div class="calc-row"><span class="muted">${diff >= 0 ? 'Bạc còn dư' : 'Bạc còn thiếu'}</span><strong class="${diff >= 0 ? 'indigo' : 'red'} tabular">${Math.abs(diff).toFixed(2)} B</strong></div>
        `;
        $('sv-tbody').innerHTML = rows.join('');
      };
      body.querySelectorAll('input').forEach(i => i.oninput = recalc);
      recalc();
    } else if (c === 'hanlin') {
      body.innerHTML = `
        <div class="form-grid-3 mb-12">
          <label class="field-label">Cấp Hàn Lâm hiện tại (0–119) <input id="hl-lv" type="number" min="0" max="119" class="input-dark sm" value="20" /></label>
          <label class="field-label">EXP Hàn Lâm hiện có <input id="hl-exp" type="number" min="0" class="input-dark sm" value="25000" /></label>
          <div class="row-actions" style="align-items:flex-end;">
            <button type="button" id="hl-all" class="btn btn-ghost sm">Chọn hết 70 MK</button>
            <button type="button" id="hl-none" class="btn btn-ghost sm">Bỏ hết</button>
          </div>
        </div>
        <div id="hl-summary" class="calc-res-box mb-12"></div>
        <div class="hanlin-grid" id="hl-grid"></div>
      `;
      const draw = () => {
        const curLv = Math.max(0, Math.min(119, +$('hl-lv').value || 0));
        let exp = Math.max(0, +$('hl-exp').value || 0);
        let lv = curLv, used = 0;
        while (lv < 120) {
          const need = D.hanlinExpForLevel(lv + 1);
          if (exp >= need) { exp -= need; used += need; lv++; } else break;
        }
        const gainedLevels = lv - curLv;
        const selectedCount = state.hanlinSelected.size;
        $('hl-summary').innerHTML = `
          <div class="calc-row"><span class="muted">Đạt tới cấp Hàn Lâm</span><strong class="gold tabular">LV ${lv} (+${gainedLevels} cấp)</strong></div>
          <div class="calc-row"><span class="muted">EXP đã dùng / Còn dư</span><strong class="indigo tabular">${used.toLocaleString('vi-VN')} / ${exp.toLocaleString('vi-VN')}</strong></div>
          <div class="calc-row"><span class="muted">Tổng +Tư Chất (${selectedCount} MK đã chọn)</span><strong class="green tabular">+${gainedLevels * selectedCount} Tư Chất</strong></div>
        `;
        $('hl-grid').innerHTML = D.hanlinRetainers.map(r => {
          const on = state.hanlinSelected.has(r.id);
          return `<label class="check-item"><input type="checkbox" data-hl-id="${r.id}" ${on ? 'checked' : ''} /><span>${esc(r.name)} ${on ? `<strong class="gold">+${lv}</strong>` : ''}</span></label>`;
        }).join('');
        $('hl-grid').querySelectorAll('[data-hl-id]').forEach(chk => {
          chk.onchange = () => {
            const id = Number(chk.dataset.hlId);
            if (chk.checked) state.hanlinSelected.add(id); else state.hanlinSelected.delete(id);
            draw();
          };
        });
      };
      $('hl-lv').oninput = draw;
      $('hl-exp').oninput = draw;
      $('hl-all').onclick = () => { D.hanlinRetainers.forEach(r => state.hanlinSelected.add(r.id)); draw(); };
      $('hl-none').onclick = () => { state.hanlinSelected.clear(); draw(); };
      draw();
    } else if (c === 'heir') {
      body.innerHTML = `
        <div class="form-grid-2">
          <div class="card-soft">
            <h3 class="card-subtitle gold">Đẻ Con theo VIP &amp; Bậc Hài Nhi</h3>
            <div class="form-grid-2">
              <label class="field-label">Cấp VIP
                <select id="h-vip" class="input-dark sm">
                  <option value="2">VIP 0–2 (2 HL/đan)</option>
                  <option value="3" selected>VIP 3–4 (3 HL/đan)</option>
                  <option value="4">VIP 5–6 (4 HL/đan)</option>
                  <option value="5">VIP 7+ (5 HL/đan)</option>
                </select>
              </label>
              <label class="field-label">Bậc Hài Nhi
                <select id="h-tier" class="input-dark sm">
                  <option value="60">Thông Minh (LV 30 · 60 HL)</option>
                  <option value="100">Kỳ Tài (LV 40 · 100 HL)</option>
                  <option value="150" selected>Thiên Tài (LV 50 · 150 HL)</option>
                  <option value="210">Kỳ Nhân (LV 60 · 210 HL)</option>
                  <option value="280">Đế Tài (LV 70 · 280 HL)</option>
                  <option value="360">Quỷ Tài (LV 80 · 360 HL)</option>
                </select>
              </label>
            </div>
            <div id="h-out" class="calc-res-box mt-12"></div>
          </div>
          <div class="card-soft">
            <h3 class="card-subtitle gold">EXP Hồng Nhan / Lần Sủng Hạnh</h3>
            <div class="form-grid-2">
              <label class="field-label">Mị Lực Hồng Nhan <input id="hn-charm" type="number" class="input-dark sm" value="10000" /></label>
              <label class="field-label">Số lần Sủng Hạnh <input id="hn-cnt" type="number" class="input-dark sm" value="15" /></label>
            </div>
            <div id="hn-out" class="calc-res-box mt-12"></div>
          </div>
        </div>
      `;
      const recalc = () => {
        const hlPer = +$('h-vip').value || 3, needHl = +$('h-tier').value || 150;
        const pills = Math.ceil(needHl / hlPer);
        $('h-out').innerHTML = `
          <div class="calc-row"><span class="muted">Tổng Hoạt Lực cần</span><strong>${needHl} HL</strong></div>
          <div class="calc-row"><span class="muted">Số Đan Hoạt Lực cần (VIP chọn)</span><strong class="gold">${pills} đan</strong></div>
          <div class="calc-row"><span class="muted">So sánh VIP 0–2 / 3–4 / 5–6 / 7+</span><span class="sm-text tabular">${Math.ceil(needHl / 2)} / ${Math.ceil(needHl / 3)} / ${Math.ceil(needHl / 4)} / ${Math.ceil(needHl / 5)} đan</span></div>
        `;
        const charm = +$('hn-charm').value || 0, cnt = Math.max(1, +$('hn-cnt').value || 1);
        const per = charm * (charm * 0.01 + 1);
        $('hn-out').innerHTML = `
          <div class="calc-row"><span class="muted">EXP / 1 lần Sủng Hạnh</span><strong class="green tabular">${fmtCompact(per)}</strong></div>
          <div class="calc-row"><span class="muted">Tổng EXP (${cnt} lần)</span><strong class="gold tabular">${fmtCompact(per * cnt)}</strong></div>
          <div class="calc-row"><span class="muted">Đan Thể Lực cần (1 đan = 3 lượt)</span><strong class="indigo">${Math.ceil(cnt / 3)} đan</strong></div>
        `;
      };
      body.querySelectorAll('input,select').forEach(i => i.oninput = recalc);
      recalc();
    } else if (c === 'quick') {
      const ranks = ['Chưa phong (LV100)', 'Nam tước (LV150)', 'Tử tước (LV200)', 'Bá tước (LV250)', 'Hầu tước (LV300)', 'Công tước (LV350)', 'Vương tước (LV400)', 'Hoàng tước (LV450)', 'Đế tước (LV500)'];
      const costs = [1, 3, 9, 27, 81, 243, 729, 2187];
      body.innerHTML = `
        <div class="form-grid-3">
          <div class="card-soft">
            <h3 class="card-subtitle gold">1. Quy đổi Đan Thuộc Tính</h3>
            <label class="field-label">Số lượng Đan <input id="q-pill-n" type="number" class="input-dark sm" value="200" /></label>
            <label class="field-label mt-6">Loại Đan
              <select id="q-pill-v" class="input-dark sm"><option value="100">+100</option><option value="500">+500</option><option value="1000">+1.000</option><option value="5000" selected>+5.000</option><option value="10000">+10.000</option></select>
            </label>
            <div id="q-pill-out" class="calc-res-box mt-12"></div>
          </div>
          <div class="card-soft">
            <h3 class="card-subtitle gold">2. Ước tính Sách Tư Chất</h3>
            <label class="field-label">Số lần cần lên TC <input id="q-bk-n" type="number" class="input-dark sm" value="20" /></label>
            <label class="field-label mt-6">Cấp sao kỹ năng (1–6)
              <select id="q-bk-s" class="input-dark sm"><option value="1">1 sao (100%)</option><option value="0.5">2 sao (50%)</option><option value="0.3333">3 sao (33%)</option><option value="0.25">4 sao (25%)</option><option value="0.2" selected>5 sao (20%)</option><option value="0.1667">6 sao (17%)</option></select>
            </label>
            <div id="q-bk-out" class="calc-res-box mt-12"></div>
          </div>
          <div class="card-soft">
            <h3 class="card-subtitle gold">3. Bộ Y Phục Nâng Bậc</h3>
            <label class="field-label">Từ bậc
              <select id="q-r1" class="input-dark sm">${ranks.slice(0, -1).map((r, i) => `<option value="${i}">${r}</option>`).join('')}</select>
            </label>
            <label class="field-label mt-6">Đến bậc
              <select id="q-r2" class="input-dark sm">${ranks.slice(1).map((r, i) => `<option value="${i + 1}" ${i + 1 === 5 ? 'selected' : ''}>${r}</option>`).join('')}</select>
            </label>
            <div id="q-r-out" class="calc-res-box mt-12"></div>
          </div>
        </div>
      `;
      const recalc = () => {
        const pTotal = (+$('q-pill-n').value || 0) * (+$('q-pill-v').value || 0);
        $('q-pill-out').innerHTML = `<div class="calc-row"><span class="muted">Thế lực tăng</span><strong class="green">${fmtCompact(pTotal)}</strong></div>`;
        const bNeed = Math.ceil((+$('q-bk-n').value || 0) / (+$('q-bk-s').value || 0.2));
        $('q-bk-out').innerHTML = `<div class="calc-row"><span class="muted">Sách cần trung bình</span><strong class="gold">${bNeed} quyển</strong></div>`;
        const r1 = +$('q-r1').value, r2 = +$('q-r2').value;
        let sets = 0;
        for (let i = r1; i < r2; i++) sets += costs[i] || 0;
        $('q-r-out').innerHTML = `
          <div class="calc-row"><span class="muted">Quy đổi Bộ Nam Tước</span><strong class="gold">${sets} bộ</strong></div>
          <div class="calc-row"><span class="muted">Tổng món lẻ</span><strong class="indigo">${sets * 3} món</strong></div>
        `;
      };
      body.querySelectorAll('input,select').forEach(i => i.oninput = recalc);
      recalc();
    }
  }

  // ================= TAB 5: RUNNERS / CLOUD PHONE =================
  function getDefaultWsScrcpyUrl() {
    return (localStorage.getItem('tlqlg_ws_scrcpy_url') || state.wsScrcpyBaseUrl || '').trim();
  }

  function renderRunners(isAuto = false) {
    const listEl = $('runners-list');
    const skipListReplace = isAuto && hasFocusedInput(listEl);
    const suggestedUrl = (location.hostname === 'localhost' || location.hostname === '127.0.0.1')
      ? ((state.lanUrls && state.lanUrls[0]) || location.origin)
      : location.origin;
    const savedScrcpy = getDefaultWsScrcpyUrl();
    if (!skipListReplace) {
    const urlBanner = `<div class="card-soft" style="grid-column:1/-1;">
      <div class="toolbar-row">
        <div>
          <strong class="gold">URL máy chủ để dán vào App TLQLG (ReDroid / Cloud Phone):</strong>
          <div class="mt-6"><code>${esc(suggestedUrl)}</code> <span class="muted sm-text">(Không lưu mật khẩu game — dán URL này + Runner Token bên dưới vào App TLQLG)</span></div>
        </div>
        <button type="button" class="btn btn-primary sm" id="btn-copy-server-url">Copy URL</button>
      </div>
      <div class="toolbar-row mt-12" style="margin-bottom:0;border-top:1px solid var(--border);padding-top:10px;">
        <div style="flex:1;min-width:240px;">
          <strong class="indigo">📺 URL ws-scrcpy mặc định (Mở màn hình đăng nhập game trên trình duyệt):</strong>
          <div class="muted sm-text">Mỗi người tự bấm mở màn hình container của mình để gõ mật khẩu 1 lần duy nhất trực tiếp trong game.</div>
        </div>
        <div class="row-actions">
          <input id="global-ws-scrcpy-url" class="input-dark sm" style="min-width:250px;" value="${esc(savedScrcpy)}" placeholder="VD: https://screen.tenmien.com hoặc http://IP:8000" />
          <button type="button" class="btn btn-ghost sm" id="btn-save-global-scrcpy">Lưu URL</button>
          ${savedScrcpy ? `<a class="btn btn-emerald sm" href="${esc(savedScrcpy)}" target="_blank" rel="noopener">📺 Mở ws-scrcpy</a>` : ''}
        </div>
      </div>
    </div>`;
    if (state.runners.length === 0) {
      listEl.innerHTML = urlBanner + `<div class="card-soft muted">Chưa có thiết bị Runner nào. Bấm <strong>+ Tạo thiết bị</strong> để lấy Runner Token ghép vào ReDroid Docker hoặc Cloud Phone.</div>`;
    } else {
      listEl.innerHTML = urlBanner + state.runners.map(r => {
        const boundCount = state.accounts.filter(a => a.effectiveAssignedRunnerId === r.id).length;
        const screenUrl = (r.wsScrcpyUrl || savedScrcpy || '').trim();
        return `
        <div class="card-soft">
          <div class="toolbar-row" style="margin-bottom:6px;">
            <div>
              <strong>${esc(r.name)}</strong>
              <span class="badge badge-indigo">${esc(r.platform)}</span>
            </div>
            <span class="badge ${r.online ? 'badge-emerald' : 'badge-muted'}">${r.online ? '🟢 Online' : '⚫ Offline'}</span>
          </div>
          <div class="sm-text muted">ID: <code>${esc(r.id)}</code> · Phụ trách: <strong style="color:#fff">${boundCount} acc</strong></div>
          <div class="sm-text muted mt-6">Trạng thái: <strong style="color:#fff">${esc(r.status)}</strong> · Trợ năng: ${r.accessibilityEnabled ? '✅ Bật' : '⚠️ Tắt'}</div>
          ${r.activeTask ? `<div class="sm-text green mt-6">▶ ${esc(r.activeAccount || '')} · ${esc(r.activeTask)}</div>` : ''}
          <div class="sm-text muted mt-6">Heartbeat cuối: ${fmtTime(r.lastSeenMs)}</div>
          ${r.wsScrcpyUrl ? `<div class="sm-text muted mt-6">Màn hình riêng: <code>${esc(r.wsScrcpyUrl)}</code></div>` : ''}
          <div class="mt-6"><code>${esc(r.token)}</code></div>
          <div class="row-actions mt-12">
            <button type="button" class="btn btn-emerald sm" data-open-screen="${esc(r.id)}" data-screen-url="${esc(screenUrl)}">📺 Mở màn hình đăng nhập game</button>
            <button type="button" class="btn btn-ghost sm" data-edit-scrcpy="${esc(r.id)}">✎ Link màn hình</button>
            <button type="button" class="btn btn-ghost sm" data-copy-token="${esc(r.token)}">Copy Token</button>
            <button type="button" class="btn btn-amber sm" data-cmd-stop="${esc(r.id)}">Dừng AUTO</button>
            <button type="button" class="btn btn-danger sm" data-del-runner="${esc(r.id)}">Xóa</button>
          </div>
        </div>
      `;
      }).join('');

      listEl.querySelectorAll('[data-open-screen]').forEach(b => {
        b.onclick = async () => {
          try {
            let url = (b.dataset.screenUrl || '').trim();
            if (!url) {
              const entered = prompt(
                'Nhập URL ws-scrcpy để mở màn hình máy Android (VD: https://screen.tenmien.com hoặc http://IP_VPS:8000):',
                getDefaultWsScrcpyUrl() || `http://${location.hostname}:8000`,
              );
              if (!entered || !entered.trim()) return;
              url = entered.trim();
              await api(`/api/runners/${b.dataset.openScreen}`, {
                method: 'PATCH',
                json: { wsScrcpyUrl: url },
              });
              await refreshAll();
            }
            window.open(url, '_blank', 'noopener');
          } catch (err) { toast(err.message, 'err'); }
        };
      });
      listEl.querySelectorAll('[data-edit-scrcpy]').forEach(b => {
        b.onclick = async () => {
          try {
            const r = state.runners.find(x => x.id === b.dataset.editScrcpy);
            const next = prompt(
              `Link ws-scrcpy riêng cho ${r?.name || 'Runner'} (để trống = dùng URL mặc định):`,
              r?.wsScrcpyUrl || '',
            );
            if (next === null) return;
            await api(`/api/runners/${b.dataset.editScrcpy}`, {
              method: 'PATCH',
              json: { wsScrcpyUrl: next.trim() },
            });
            toast('Đã cập nhật link màn hình ws-scrcpy');
            await refreshAll();
          } catch (err) { toast(err.message, 'err'); }
        };
      });
      listEl.querySelectorAll('[data-copy-token]').forEach(b => {
        b.onclick = () => { navigator.clipboard?.writeText(b.dataset.copyToken); toast('Đã copy Runner Token!'); };
      });
      listEl.querySelectorAll('[data-cmd-stop]').forEach(b => {
        b.onclick = async () => {
          try {
            await api(`/api/runners/${b.dataset.cmdStop}/command`, { method: 'POST', json: { action: 'stop' } });
            toast('Đã gửi lệnh dừng tới Runner');
            await refreshAll();
          } catch (err) { toast(err.message, 'err'); }
        };
      });
      listEl.querySelectorAll('[data-del-runner]').forEach(b => {
        b.onclick = async () => {
          if (!confirm('Xóa thiết bị Runner này? Các acc đang gán máy này sẽ chuyển về Tự động.')) return;
          try {
            await api(`/api/runners/${b.dataset.delRunner}`, { method: 'DELETE' });
            toast('Đã xóa thiết bị Runner');
            await refreshAll();
          } catch (err) { toast(err.message, 'err'); }
        };
      });
    }
    const copyUrlBtn = $('btn-copy-server-url');
    if (copyUrlBtn) {
      copyUrlBtn.onclick = () => {
        navigator.clipboard?.writeText(suggestedUrl);
        toast(`Đã copy URL: ${suggestedUrl}`);
      };
    }
    const saveGlobalScrcpy = $('btn-save-global-scrcpy');
    if (saveGlobalScrcpy) {
      saveGlobalScrcpy.onclick = () => {
        const val = ($('global-ws-scrcpy-url')?.value || '').trim();
        if (val) localStorage.setItem('tlqlg_ws_scrcpy_url', val);
        else localStorage.removeItem('tlqlg_ws_scrcpy_url');
        toast('Đã lưu URL ws-scrcpy mặc định!');
        renderRunners();
      };
    }
    } // end !skipListReplace

    const cBody = $('commands-tbody');
    if (state.commands.length === 0) {
      cBody.innerHTML = `<tr><td colspan="5" class="muted" style="text-align:center;padding:16px;">Chưa có lệnh nào trong hàng đợi.</td></tr>`;
    } else {
      cBody.innerHTML = state.commands.map(c => `
        <tr>
          <td class="tabular sm-text">${fmtTime(c.createdAtMs)}</td>
          <td><code>${esc(c.id)}</code></td>
          <td><strong>${esc(c.action)}</strong></td>
          <td><span class="badge ${c.status === 'completed' ? 'badge-emerald' : c.status === 'dispatched' ? 'badge-indigo' : 'badge-amber'}">${esc(c.status)}</span></td>
          <td class="sm-text muted">${esc(c.payload?.trigger || c.payload?.query || '')} ${c.payload?.accounts ? `(${c.payload.accounts.length} acc)` : ''}</td>
        </tr>
      `).join('');
    }
  }

  $('btn-create-runner').onclick = async () => {
    try {
      await api('/api/runners', {
        method: 'POST',
        json: {
          name: $('new-runner-name').value.trim(),
          platform: $('new-runner-platform').value,
          wsScrcpyUrl: ($('new-runner-scrcpy')?.value || '').trim(),
        },
      });
      $('new-runner-name').value = '';
      if ($('new-runner-scrcpy')) $('new-runner-scrcpy').value = '';
      toast('Đã tạo thiết bị Runner mới!');
      await refreshAll();
    } catch (err) { toast(err.message, 'err'); }
  };

  $('btn-trigger-tick').onclick = async () => {
    try {
      const r = await api('/api/scheduler/tick', { method: 'POST', json: {} });
      toast(`Đã kiểm tra lịch chạy: đẩy ${r.dispatched} tài khoản đến hạn.`);
      await refreshAll();
    } catch (err) { toast(err.message, 'err'); }
  };

  // ================= TAB 7: ADMIN =================
  async function loadAdminPanel() {
    try {
      const data = await api('/api/admin/users');
      state.adminUsers = data.users || [];
      state.adminStats = data.stats || {};
      const st = state.adminStats;
      $('admin-stats').innerHTML = `
        <div class="kpi-card"><div class="kpi-label">Người dùng</div><div class="kpi-value gold">${st.totalUsers}</div></div>
        <div class="kpi-card"><div class="kpi-label">Tổng tài khoản game</div><div class="kpi-value green">${st.totalAccounts}</div></div>
        <div class="kpi-card"><div class="kpi-label">Runner Online / Tổng</div><div class="kpi-value indigo">${st.onlineRunners}/${st.totalRunners}</div></div>
        <div class="kpi-card"><div class="kpi-label">Tổng Log chạy</div><div class="kpi-value">${st.totalLogs}</div></div>
      `;
      $('admin-users-tbody').innerHTML = state.adminUsers.map(u => `
        <tr>
          <td><strong>${esc(u.displayName)}</strong></td>
          <td>${esc(u.email)}</td>
          <td><span class="badge ${u.role === 'admin' ? 'badge-amber' : 'badge-indigo'}">${esc(u.role)}</span></td>
          <td class="tabular">
            <div class="row-actions">
              <input type="number" min="1" max="5000" class="input-dark sm" style="width:84px;" data-adm-max-input="${esc(u.id)}" value="${u.maxAccounts}" />
              <button type="button" class="btn btn-ghost sm" data-adm-max-save="${esc(u.id)}">Lưu</button>
            </div>
          </td>
          <td class="tabular">${u.accountCount} acc · ${u.runnerCount} runner</td>
          <td><span class="badge ${u.active ? 'badge-emerald' : 'badge-red'}">${u.active ? 'Hoạt động' : 'Đã khóa'}</span></td>
          <td>
            <div class="row-actions">
              <button type="button" class="btn btn-ghost sm" data-adm-role="${esc(u.id)}">${u.role === 'admin' ? 'Hạ User' : 'Lên Admin'}</button>
              <button type="button" class="btn sm ${u.active ? 'btn-danger' : 'btn-emerald'}" data-adm-act="${esc(u.id)}">${u.active ? 'Khóa' : 'Mở khóa'}</button>
            </div>
          </td>
        </tr>
      `).join('');

      $('admin-users-tbody').querySelectorAll('[data-adm-max-save]').forEach(b => {
        b.onclick = async () => {
          try {
            const uid = b.dataset.admMaxSave;
            const inp = $('admin-users-tbody').querySelector(`[data-adm-max-input="${uid}"]`);
            const val = Math.max(1, Math.min(5000, parseInt(inp?.value || '100', 10) || 100));
            await api(`/api/admin/users/${uid}`, { method: 'PATCH', json: { maxAccounts: val } });
            toast(`Đã cập nhật giới hạn ${val} tài khoản`);
            await loadAdminPanel();
          } catch (err) { toast(err.message, 'err'); }
        };
      });
      $('admin-users-tbody').querySelectorAll('[data-adm-role]').forEach(b => {
        b.onclick = async () => {
          try {
            const u = state.adminUsers.find(x => x.id === b.dataset.admRole);
            await api(`/api/admin/users/${u.id}`, { method: 'PATCH', json: { role: u.role === 'admin' ? 'user' : 'admin' } });
            toast('Đã cập nhật vai trò');
            await loadAdminPanel();
          } catch (err) { toast(err.message, 'err'); }
        };
      });
      $('admin-users-tbody').querySelectorAll('[data-adm-act]').forEach(b => {
        b.onclick = async () => {
          try {
            const u = state.adminUsers.find(x => x.id === b.dataset.admAct);
            await api(`/api/admin/users/${u.id}`, { method: 'PATCH', json: { active: !u.active } });
            toast('Đã cập nhật trạng thái người dùng');
            await loadAdminPanel();
          } catch (err) { toast(err.message, 'err'); }
        };
      });
    } catch (err) { toast(err.message, 'err'); }
  }

  // ================= PROFILE & MODALS =================
  function renderProfileBox() {
    const u = state.user;
    $('profile-info-box').innerHTML = `
      <div><strong>${esc(u.displayName)}</strong> · <span class="badge badge-indigo">${esc(u.role)}</span></div>
      <div class="muted sm-text mt-6">Email: ${esc(u.email)} · Giới hạn: ${u.maxAccounts} tài khoản</div>
    `;
    $('email-new').value = u.email || '';
  }

  $('hdr-profile-btn').onclick = () => {
    renderProfileBox();
    $('modal-profile').classList.remove('hidden');
  };

  $('change-email-form').onsubmit = async (e) => {
    e.preventDefault();
    try {
      const data = await api('/api/me/email', {
        method: 'POST',
        json: { newEmail: $('email-new').value.trim(), currentPassword: $('email-pw').value },
      });
      if (data && data.user) state.user = data.user;
      $('email-pw').value = '';
      renderProfileBox();
      toast('Đã đổi Email đăng nhập thành công!');
    } catch (err) { toast(err.message, 'err'); }
  };

  $('change-pw-form').onsubmit = async (e) => {
    e.preventDefault();
    try {
      await api('/api/me/password', {
        method: 'POST',
        json: { currentPassword: $('pw-current').value, newPassword: $('pw-new').value },
      });
      $('pw-current').value = '';
      $('pw-new').value = '';
      toast('Đã đổi mật khẩu thành công!');
    } catch (err) { toast(err.message, 'err'); }
  };

  $('btn-logout').onclick = async () => {
    try { await api('/api/auth/logout', { method: 'POST' }); } catch (_) {}
    $('modal-profile').classList.add('hidden');
    logoutLocal();
    toast('Đã đăng xuất');
  };

  document.querySelectorAll('[data-close-modal]').forEach(btn => {
    btn.onclick = () => $(btn.dataset.closeModal).classList.add('hidden');
  });

  // Auto-refresh every 15s when logged in (paused while a modal is open)
  setInterval(() => {
    if (!state.token || !state.user) return;
    if (hasOpenModal()) return;
    refreshAll({ isAuto: true }).catch(() => {});
  }, 15000);

  startVnClock();
  if (state.token) {
    bootDashboard();
  }
})();
