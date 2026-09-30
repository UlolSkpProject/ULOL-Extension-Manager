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

function isInstalled(row) {
  return row.installed === true && row.status !== 'not_installed';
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
  let buttons = '';

  if (distribution === 'disabled') {
    buttons = '<button disabled>Disabled</button>';
  } else if (row.status === 'not_installed') {
    buttons = `<button class="btn-primary" onclick="installExtension('${id}', '${distribution}', 'install')">Install</button>`;
  } else if (row.status === 'migration_available') {
    buttons = `
      <button class="btn-primary" onclick="installExtension('${id}', '${distribution}', 'migrate')">Migrate</button>
      <button class="btn-danger" onclick="uninstallExtension('${id}')">Delete</button>
    `;
  } else if (row.status === 'update_available') {
    buttons = `
      <button class="btn-primary" onclick="installExtension('${id}', '${distribution}', 'update')">Update</button>
      <button class="btn-danger" onclick="uninstallExtension('${id}')">Delete</button>
    `;
  } else {
    buttons = `<button class="btn-danger" onclick="uninstallExtension('${id}')">Delete</button>`;
  }

  return `<span class="action-buttons">${buttons}</span>`;
}

function autoloadHtml(row) {
  const id = escapeHtml(row.id);
  const disabled = isInstalled(row) && row.install_location === 'managed' ? '' : 'disabled';
  const checked = row.autoload ? 'checked' : '';

  return `
    <label class="autoload-switch" title="Load automatically when SketchUp starts">
      <input
        type="checkbox"
        onchange="setExtensionAutoload('${id}', this.checked)"
        ${checked}
        ${disabled}
      >
      <span class="autoload-track"></span>
    </label>
  `;
}

function runtimeHtml(row) {
  if (!isInstalled(row) || row.install_location !== 'managed') {
    return '<button class="btn-ghost btn-runtime" disabled>—</button>';
  }

  const id = escapeHtml(row.id);
  const state = row.load_state || 'unloaded';

  if (state === 'restart_required') {
    return '<button class="btn-ghost btn-runtime" disabled>Restart</button>';
  }

  if (state === 'loaded') {
    return `<button class="btn-ghost btn-runtime loaded" onclick="runExtension('${id}', 'reload')">Reload</button>`;
  }

  const label = state === 'error' ? 'Retry Load' : 'Load';
  return `<button class="btn-ghost btn-runtime" onclick="runExtension('${id}', 'load')">${label}</button>`;
}

function rowHtml(row) {
  const id           = escapeHtml(row.id);
  const name         = escapeHtml(row.name);
  const latest       = escapeHtml(row.version);
  const distribution = row.distribution || 'active';
  const statusKey    = escapeHtml(distribution);
  const statusText   = escapeHtml(distributionLabel(distribution));
  const desc         = escapeHtml(row.description || '설명이 없습니다.');

  return `
    <tr class="ext-main">
      <td class="col-name" title="${name}">${name}</td>
      <td class="col-current">${currentHtml(row)}</td>
      <td class="col-version">${latest}</td>
      <td class="col-status"><span class="badge ${statusKey}">${statusText}</span></td>
      <td class="col-autoload">${autoloadHtml(row)}</td>
      <td class="col-runtime">${runtimeHtml(row)}</td>
      <td class="col-action">${actionHtml(row)}</td>
      <td class="col-info">
        <button class="btn-ghost btn-info" onclick="openInfo('${id}')">Info</button>
      </td>
    </tr>

    <tr class="ext-description">
      <td colspan="8">
        <div class="description-text">${desc}</div>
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
      <td colspan="8">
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
    ${group.items.map((row) => {
      return rowHtml(row)
        .replaceAll('class="ext-main"', `class="ext-main category-item${rowClass}" data-category="${safeKey}"`)
        .replaceAll('class="ext-description"', `class="ext-description category-item${rowClass}" data-category="${safeKey}"`);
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
  const isMigration = mode === 'migrate';

  let title = isUpdate ? 'Update Extension' : (isMigration ? 'Migrate Extension' : 'Install Extension');
  let message = id + (isUpdate ? ' 업데이트를 진행할까요?' : (isMigration ? ' SeoulSpaceTools 폴더로 이동할까요?' : ' 설치를 진행할까요?'));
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
    message += '\n\n설치 후 Runtime 열의 Reload 또는 Load 버튼으로 반영할 수 있습니다.';
  } else if (isMigration) {
    message += '\n\n마이그레이션은 SketchUp 재시작 후 완전히 반영됩니다.';
  }

  showConfirmModal(title, message, type, function() {
    sketchup.install_extension(id, mode);
  }, {
    okText: isUpdate ? 'Update' : (isMigration ? 'Migrate' : 'Install')
  });
}

function setExtensionAutoload(id, enabled) {
  sketchup.set_extension_autoload(id, enabled);
}

function runExtension(id, action) {
  if (action === 'reload') {
    sketchup.reload_extension(id);
  } else {
    sketchup.load_extension(id);
  }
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

function openInfo(id) {
  sketchup.open_info(id);
}

function openDeveloperPage() {
  sketchup.open_developer_page();
}

function copyDeveloperEmail() {
  const email = 'jeffk0408@naver.com';

  if (!navigator.clipboard || !navigator.clipboard.writeText) {
    showModal('복사 실패', email, 'warning');
    return;
  }

  navigator.clipboard.writeText(email)
    .then(function() {
      showModal('복사 완료', '이메일 주소가 복사되었습니다.\n\n' + email, 'success');
    })
    .catch(function() {
      showModal('복사 실패', email, 'warning');
    });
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
    'SeoulSpace Extension Manager를 업데이트할까요?\n\nSketchUp 재시작 후 완전히 반영됩니다.',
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
