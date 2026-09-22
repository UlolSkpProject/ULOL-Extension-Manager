function escapeHtml(value) {
  return String(value ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

const CATEGORY_CONFIG = [
  { name: 'SeoulSpace', defaultOpen: true },
  { name: 'Dev', defaultOpen: false },
  { name: 'Etc', defaultOpen: false }
];

const CATEGORY_ORDER = CATEGORY_CONFIG.reduce((acc, item, index) => {
  acc[item.name] = index;
  return acc;
}, {});

const EXTENSION_ORDER = {
  tag_helper: 0,
  rm_helper: 1,
  seoul_space_verify: 2,
  indoor3d: 3,
  better_ruby_console: 4
};

const CATEGORY_BY_EXTENSION_ID = {
  indoor3d: 'SeoulSpace',
  rm_helper: 'SeoulSpace',
  seoul_space_verify: 'SeoulSpace',
  tag_helper: 'SeoulSpace',
  better_ruby_console: 'Dev'
};

const categoryOpenState = {};

function currentHtml(row) {
  if (row.status === 'not_installed') {
    return `<span class="current-not-installed">Not Installed</span>`;
  }

  if (row.status === 'up_to_date') {
    return `<span class="current-latest">Latest</span>`;
  }

  return escapeHtml(row.local_version || 'Unknown');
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
      <td class="col-name" title="${name}">${name}</td>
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
          aria-label="Toggle ${name} details"
          onclick="toggleDetail('${detailId}', '${toggleId}')"
        ><span class="row-caret" aria-hidden="true"></span></button>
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
              <button class="btn-ghost" onclick="openReleaseNote('${id}')">Page</button>
            </div>
          </div>
        </div>
      </td>
    </tr>
  `;
}

function categoryFor(row) {
  return row.category || CATEGORY_BY_EXTENSION_ID[row.id] || 'Etc';
}

function categoryKey(category) {
  return String(category || 'Etc')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '') || 'etc';
}

function isCategoryOpen(category) {
  if (Object.prototype.hasOwnProperty.call(categoryOpenState, category)) {
    return categoryOpenState[category];
  }

  const config = CATEGORY_CONFIG.find((item) => item.name === category);
  return config ? config.defaultOpen : false;
}

function groupedRows(rows) {
  const groups = {};

  rows.forEach((row) => {
    const category = categoryFor(row);
    if (!groups[category]) groups[category] = [];
    groups[category].push(row);
  });

  return Object.keys(groups)
    .sort((a, b) => {
      const orderA = CATEGORY_ORDER[a] ?? 999;
      const orderB = CATEGORY_ORDER[b] ?? 999;
      if (orderA !== orderB) return orderA - orderB;
      return a.localeCompare(b);
    })
    .map((category) => {
      const items = groups[category].slice().sort((a, b) => {
        const orderA = EXTENSION_ORDER[a.id] ?? 999;
        const orderB = EXTENSION_ORDER[b.id] ?? 999;
        if (orderA !== orderB) return orderA - orderB;
        return String(a.name || '').localeCompare(String(b.name || ''));
      });

      return {
        name: category,
        key: categoryKey(category),
        open: isCategoryOpen(category),
        items
      };
    });
}

function categoryHtml(group) {
  const safeName = escapeHtml(group.name);
  const safeKey = escapeHtml(group.key);
  const openClass = group.open ? ' open' : '';
  const rowClass = group.open ? '' : ' category-collapsed';

  return `
    <tr class="category-row${openClass}" data-category="${safeKey}">
      <td colspan="6">
        <button
          class="category-toggle${openClass}"
          aria-expanded="${group.open}"
          onclick="toggleCategory('${safeKey}')"
        >
          <span class="category-caret" aria-hidden="true"></span>
          <span class="category-name">${safeName}</span>
          <span class="category-count">${group.items.length}</span>
        </button>
      </td>
    </tr>
    ${group.items.map((row, index) => {
      return rowHtml(row, `${safeKey}-${index}`)
        .replaceAll('class="ext-main"', `class="ext-main category-item${rowClass}" data-category="${safeKey}"`)
        .replaceAll('class="ext-detail"', `class="ext-detail category-item${rowClass}" data-category="${safeKey}"`);
    }).join('')}
  `;
}

window.toggleCategory = function(key) {
  const header = document.querySelector(`tr.category-row[data-category="${key}"]`);
  if (!header) return;

  const category = header.querySelector('.category-name')?.textContent || 'Etc';
  const isOpen = !header.classList.contains('open');
  categoryOpenState[category] = isOpen;

  header.classList.toggle('open', isOpen);

  const button = header.querySelector('.category-toggle');
  if (button) {
    button.classList.toggle('open', isOpen);
    button.setAttribute('aria-expanded', String(isOpen));
  }

  document.querySelectorAll(`tr.category-item[data-category="${key}"]`).forEach((row) => {
    row.classList.toggle('category-collapsed', !isOpen);
  });
};

/* -- Toggle ------------------------------------ */
window.toggleDetail = function(detailId, toggleId) {
  const inner  = document.getElementById(detailId);
  const toggle = document.getElementById(toggleId);
  if (!inner || !toggle) return;

  const isOpen = inner.classList.contains('open');
  inner.classList.toggle('open', !isOpen);
  toggle.classList.toggle('open', !isOpen);
  toggle.setAttribute('aria-expanded', String(!isOpen));
};

/* -- Render ------------------------------------ */
window.renderExtensions = function(rows) {
  const tbody = document.getElementById('extensionRows');
  tbody.innerHTML = groupedRows(rows).map(categoryHtml).join('');

  const count = document.getElementById('headerCount');
  if (count) count.textContent = rows.length + ' extensions';
};

window.setManagerVersion = function(version) {
  const elem = document.getElementById('managerVersion');
  if (elem) elem.textContent = `v${version}`;
};

/* -- SketchUp callbacks ------------------------ */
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
    'SeoulSpace-Extension-Manager를 업데이트할까요?\n\nSketchUp 재시작 후 완전히 반영됩니다.',
    'warning',
    function() {
      sketchup.update_manager();
    },
    {
      okText: 'Update'
    }
  );
}

/* -- Ready ------------------------------------- */
initExternalFileDropGuard();

function notifySketchUpReady() {
  if (window.sketchup && sketchup.ready) {
    sketchup.ready();
  }
}

if (document.readyState === 'loading') {
  document.addEventListener('DOMContentLoaded', notifySketchUpReady);
} else {
  notifySketchUpReady();
}
