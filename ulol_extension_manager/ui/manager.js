function escapeHtml(value) {
  return String(value ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function statusLabel(status) {
  switch (status) {
    case 'up_to_date':       return 'Up to date';
    case 'update_available': return 'Update available';
    case 'not_installed':    return 'Not installed';
    default:                 return status || 'Unknown';
  }
}

function actionHtml(row) {
  const id = escapeHtml(row.id);

  if (row.status === 'update_available') {
    return `
      <button class="btn-primary" onclick="installExtension('${id}')">Update</button>
      <button class="btn-danger"  onclick="uninstallExtension('${id}')">Delete</button>
    `;
  }
  if (row.status === 'not_installed') {
    return `<button class="btn-primary" onclick="installExtension('${id}')">Install</button>`;
  }
  return `
    <button disabled>Latest</button>
    <button class="btn-danger" onclick="uninstallExtension('${id}')">Delete</button>
  `;
}

function rowHtml(row, index) {
  const id         = escapeHtml(row.id);
  const name       = escapeHtml(row.name);
  const local      = escapeHtml(row.local_version || '—');
  const latest     = escapeHtml(row.version);
  const statusKey  = escapeHtml(row.status);
  const statusText = escapeHtml(statusLabel(row.status));
  const desc       = escapeHtml(row.description || '설명이 없습니다.');
  const detailId   = `detail-${index}`;
  const toggleId   = `toggle-${index}`;

  return `
    <tr class="ext-main">
      <td class="col-name">${name}</td>
      <td class="col-version">${local}</td>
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
  // ↑ Description 버튼 제거 — 디테일 행 자체가 description 영역이므로 중복 불필요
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

/* ── SketchUp callbacks ──────────────────────── */
function installExtension(id) {
  if (!confirm(id + ' 설치/업데이트를 진행할까요?')) return;
  sketchup.install_extension(id);
}

function uninstallExtension(id) {
  if (!confirm(id + ' 삭제할까요?\n\nSketchUp 재시작 후 완전히 반영됩니다.')) return;
  sketchup.uninstall_extension(id);
}

function openReleaseNote(id) {
  sketchup.open_release_note(id);
}

/* ── Ready ───────────────────────────────────── */
document.addEventListener('DOMContentLoaded', function() {
  if (window.sketchup && sketchup.ready) {
    sketchup.ready();
  }
});