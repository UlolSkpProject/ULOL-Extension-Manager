function escapeHtml(value) {
  return String(value ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function currentHtml(row) {
  if (row.status === 'not_installed') {
    return `<span class="current-not-installed">Not Installed</span>`;
  }

  if (row.status === 'up_to_date') {
    return `<span class="current-latest">Latest</span>`;
  }

  return escapeHtml(row.local_version || '—');
}

function distributionLabel(distribution) {
  switch (distribution) {
    case 'active':     return 'Active';
    case 'preview':    return 'Preview';
    case 'deprecated': return 'Deprecated';
    case 'disabled':   return 'Disabled';
    default:           return 'Unknown';
  }
}

function actionHtml(row) {
  const id = escapeHtml(row.id);
  const distribution = row.distribution || 'active';

  if (distribution === 'disabled') {
    return `<button disabled>Disabled</button>`;
  }

  if (row.status === 'not_installed') {
    return `<button class="btn-primary" onclick="installExtension('${id}', '${distribution}', 'install')">Install</button>`;
  }

  if (row.status === 'update_available') {
    return `
      <button class="btn-primary" onclick="installExtension('${id}', '${distribution}', 'update')">Update</button>
      <button class="btn-danger" onclick="uninstallExtension('${id}')">Delete</button>
    `;
  }

  return `<button class="btn-danger" onclick="uninstallExtension('${id}')">Delete</button>`;
}

function rowHtml(row, index) {
  const id           = escapeHtml(row.id);
  const name         = escapeHtml(row.name);
  const latest       = escapeHtml(row.version);
  const distribution = row.distribution || 'active';
  const statusKey    = escapeHtml(distribution);
  const statusText   = escapeHtml(distributionLabel(distribution));
  const desc         = escapeHtml(row.description || '설명이 없습니다.');
  const detailId     = `detail-${index}`;
  const toggleId     = `toggle-${index}`;

  return `
    <tr class="ext-main">
      <td class="col-name">${name}</td>
      <td class="col-current">${currentHtml(row)}</td>
      <td class="col-version">${latest}</td>
      <td><span class="badge ${statusKey}">${statusText}</span></td>
      <td class="col-action">${actionHtml(row)}</td>
      <td>
        <button
          id="${toggleId}"
          class="btn-toggle"
          aria-expanded="false"
          aria-controls="${detailId}"
          onclick="toggleDetail('${detailId}', '${toggleId}')"
        >&#8250;</button>
      </td>
    </tr>

    <tr class="ext-detail">
      <td colspan="6">
        <div class="detail-inner" id="${detailId}">
          <div class="detail-body">
            <div class="detail-section">
              <span class="detail-label">Description</span>
              <span class="detail-text">${desc}</span>
            </div>

            <div class="detail-actions">
              <button class="btn-ghost" onclick="openReleaseNote('${id}')">Release Note</button>
            </div>
          </div>
        </div>
      </td>
    </tr>
  `;
}

/* ── Toggle ──────────────────────────────────── */
window.toggleDetail = function(detailId, toggleId) {
  const inner  = document.getElementById(detailId);
  const toggle = document.getElementById(toggleId);
  if (!inner || !toggle) return;

  const isOpen = inner.classList.contains('open');
  inner.classList.toggle('open', !isOpen);
  toggle.classList.toggle('open', !isOpen);
  toggle.setAttribute('aria-expanded', String(!isOpen));
};

/* ── Render ──────────────────────────────────── */
window.renderExtensions = function(rows) {
  const tbody = document.getElementById('extensionRows');
  tbody.innerHTML = rows.map((r, i) => rowHtml(r, i)).join('');

  const count = document.getElementById('headerCount');
  if (count) count.textContent = rows.length + ' extensions';
};

window.setManagerVersion = function(version) {
  const elem = document.getElementById('managerVersion');
  if (elem) elem.textContent = `v${version}`;
};

/* ── SketchUp callbacks ──────────────────────── */
function installExtension(id, distribution, mode) {
  const isUpdate = mode === 'update';

  let title = isUpdate ? 'Update Extension' : 'Install Extension';
  let message = id + (isUpdate ? ' 업데이트를 진행할까요?' : ' 설치를 진행할까요?');
  let type = 'info';

  if (distribution === 'preview') {
    title = 'Preview Extension';
    message = id + '는 Preview 상태입니다.\n\n테스트 버전일 수 있습니다. 계속할까요?';
    type = 'warning';
  } else if (distribution === 'deprecated') {
    title = 'Deprecated Extension';
    message = id + '는 Deprecated 상태입니다.\n\n신규 사용을 권장하지 않습니다. 계속할까요?';
    type = 'warning';
  }

  if (isUpdate) {
    message += '\n\n업데이트는 SketchUp 재시작 후 완전히 반영됩니다.';
  }

  showConfirmModal(title, message, type, function() {
    sketchup.install_extension(id, mode);
  }, {
    okText: isUpdate ? 'Update' : 'Install'
  });
}

function uninstallExtension(id) {
  showConfirmModal(
    'Delete Extension',
    id + ' 삭제할까요?\n\nSketchUp 재시작 후 완전히 반영됩니다.',
    'warning',
    function() {
      sketchup.uninstall_extension(id);
    },
    {
      okText: 'Delete'
    }
  );
}

function openReleaseNote(id) {
  sketchup.open_release_note(id);
}

function openDeveloperPage() {
  sketchup.open_developer_page();
}

function copyDeveloperEmail() {
  navigator.clipboard.writeText('jeffk0408@naver.com');
  alert('이메일 주소가 복사되었습니다.');
}

window.setManagerName = function(name) {
  const element = document.getElementById('managerName');
  if (!element) return;

  element.textContent = name || '';
};

window.setManagerUpdateStatus = function(status) {
  const button = document.getElementById('managerUpdateButton');
  if (!button || !status || !status.update_available) return;

  button.textContent = `Update Available v${status.latest_version}`;
  button.classList.remove('hidden');
};

window.setManagerDescription = function(description) {
  const element = document.getElementById('managerDescription');
  if (!element) return;

  element.textContent = description || '';
};

function updateManager() {
  showConfirmModal(
    'Update Manager',
    'ULOL Extension Manager를 업데이트할까요?\n\nSketchUp 재시작 후 완전히 반영됩니다.',
    'warning',
    function() {
      sketchup.update_manager();
    },
    {
      okText: 'Update'
    }
  );
}

/* ── Ready ───────────────────────────────────── */
document.addEventListener('DOMContentLoaded', function() {
  if (window.sketchup && sketchup.ready) {
    sketchup.ready();
  }
});