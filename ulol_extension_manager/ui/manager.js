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

const categoryOpenState = {};

const INSTALLATION_STATE = Object.freeze({
  NOT_INSTALLED: 'NOT_INSTALLED',
  INSTALLED: 'INSTALLED',
  UPDATE_AVAILABLE: 'UPDATE_AVAILABLE'
});

const RUNTIME_STATE = Object.freeze({
  NOT_LOADED: 'NOT_LOADED',
  LOADED: 'LOADED',
  RESTART_REQUIRED: 'RESTART_REQUIRED'
});

const STARTUP_STATE = Object.freeze({
  ON: 'LOAD_ON_START_ON',
  OFF: 'LOAD_ON_START_OFF'
});

const PRIMARY_ACTION = Object.freeze({
  INSTALL: 'INSTALL',
  UPDATE: 'UPDATE',
  RESTART: 'RESTART',
  LOAD: 'LOAD'
});

const MANAGEMENT_ACTION = Object.freeze({
  DELETE: 'DELETE'
});

function deriveExtensionUiState(extension) {
  const incompatible = extension.compatible === false || extension.status === 'incompatible';
  const installed = extension.installed === true && extension.status !== 'not_installed';
  const currentVersion = installed ? (extension.local_version || null) : null;
  const latestVersion = extension.version || null;
  const versionsDiffer = !currentVersion || !latestVersion || currentVersion !== latestVersion;
  const updateAvailable = installed && extension.status === 'update_available' && versionsDiffer;
  const managed = extension.install_location === 'managed';

  const installationState = !installed
    ? INSTALLATION_STATE.NOT_INSTALLED
    : (updateAvailable ? INSTALLATION_STATE.UPDATE_AVAILABLE : INSTALLATION_STATE.INSTALLED);

  let runtimeState = null;
  if (installed) {
    if (extension.load_state === 'restart_required') {
      runtimeState = RUNTIME_STATE.RESTART_REQUIRED;
    } else if (extension.load_state === 'loaded') {
      runtimeState = RUNTIME_STATE.LOADED;
    } else {
      runtimeState = RUNTIME_STATE.NOT_LOADED;
    }
  }

  const startupState = installed && managed
    ? (extension.autoload ? STARTUP_STATE.ON : STARTUP_STATE.OFF)
    : null;

  let statusLabel;
  let statusKey;
  let primaryAction = null;

  if (incompatible) {
    const rubyAbi = extension.runtime_ruby_abi || '?';
    statusLabel = `Unsupported Ruby ${rubyAbi}`;
    statusKey = 'incompatible';
  } else if (installationState === INSTALLATION_STATE.NOT_INSTALLED) {
    statusLabel = 'Not installed';
    statusKey = 'not-installed';
    primaryAction = PRIMARY_ACTION.INSTALL;
  } else if (runtimeState === RUNTIME_STATE.RESTART_REQUIRED) {
    statusLabel = 'Restart required';
    statusKey = 'restart-required';
    primaryAction = PRIMARY_ACTION.RESTART;
  } else if (installationState === INSTALLATION_STATE.UPDATE_AVAILABLE) {
    statusLabel = 'Update available';
    statusKey = 'update-available';
    primaryAction = PRIMARY_ACTION.UPDATE;
  } else if (runtimeState === RUNTIME_STATE.LOADED) {
    statusLabel = 'Running';
    statusKey = 'running';
  } else {
    statusLabel = 'Installed';
    statusKey = 'installed';
  }

  if (
    !incompatible &&
    managed &&
    installationState === INSTALLATION_STATE.INSTALLED &&
    runtimeState === RUNTIME_STATE.NOT_LOADED
  ) {
    primaryAction = PRIMARY_ACTION.LOAD;
  }

  const versionPrimaryLabel = installationState === INSTALLATION_STATE.UPDATE_AVAILABLE
    ? `${currentVersion || '-'} → ${latestVersion || '-'}`
    : (currentVersion || latestVersion || '-');

  const versionSecondaryLabel = installationState === INSTALLATION_STATE.NOT_INSTALLED
    ? 'Available'
    : installationState === INSTALLATION_STATE.UPDATE_AVAILABLE
      ? 'Update available'
      : 'Latest';

  const statePrimaryLabel = !incompatible &&
    installationState === INSTALLATION_STATE.INSTALLED &&
    runtimeState === RUNTIME_STATE.NOT_LOADED
    ? 'Not loaded'
    : statusLabel;

  const managementActions = installed && managed && extension.distribution !== 'disabled'
    ? [MANAGEMENT_ACTION.DELETE]
    : [];

  return {
    installationState,
    runtimeState,
    startupState,
    currentVersion,
    latestVersion,
    statusLabel,
    statusKey,
    versionPrimaryLabel,
    versionSecondaryLabel,
    statePrimaryLabel,
    primaryAction,
    managementActions,
    primaryActionDisabled: incompatible || extension.distribution === 'disabled',
    canToggleStartup: !incompatible && installed && managed
  };
}

function versionHtml(uiState) {
  return `
    <div class="version-primary">${escapeHtml(uiState.versionPrimaryLabel)}</div>
    <div class="version-secondary">${escapeHtml(uiState.versionSecondaryLabel)}</div>
  `;
}

function autoloadToggleHtml(row, uiState) {
  if (!uiState.canToggleStartup || !uiState.startupState) return '';

  const id = escapeHtml(row.id);
  const checked = uiState.startupState === STARTUP_STATE.ON ? 'checked' : '';

  return `
    <label class="autoload-switch" title="Load automatically">
      <input
        type="checkbox"
        aria-label="Load automatically"
        onchange="setExtensionAutoload('${id}', this.checked)"
        ${checked}
      >
      <span class="autoload-track"></span>
    </label>
  `;
}

function stateBadgeHtml(uiState) {
  return `<span class="badge ${uiState.statusKey}">${escapeHtml(uiState.statePrimaryLabel)}</span>`;
}

function primaryActionHtml(row, uiState) {
  if (!uiState.primaryAction) return '';

  const id = escapeHtml(row.id);
  const distribution = row.distribution;
  const source = row.source || 'online';
  const disabled = uiState.primaryActionDisabled ? 'disabled' : '';

  switch (uiState.primaryAction) {
    case PRIMARY_ACTION.INSTALL:
      return `<button class="btn-primary btn-action-icon" title="Install" aria-label="Install" onclick="installExtension('${id}', '${distribution}', 'install', '${source}')" ${disabled}><span aria-hidden="true">📥</span></button>`;
    case PRIMARY_ACTION.UPDATE:
      return `<button class="btn-primary" title="Update" aria-label="Update" onclick="installExtension('${id}', '${distribution}', 'update', '${source}')" ${disabled}>Update</button>`;
    case PRIMARY_ACTION.RESTART:
      return `<button class="btn-primary" title="Restart" aria-label="Restart" onclick="requestRestart('${id}')">Restart</button>`;
    case PRIMARY_ACTION.LOAD:
      return `<button class="btn-primary btn-load btn-action-icon" title="Load" aria-label="Load" onclick="loadExtension('${id}')"><span aria-hidden="true">▶️</span></button>`;
    default:
      return '';
  }
}

function managementActionHtml(row, uiState) {
  const id = escapeHtml(row.id);
  return uiState.managementActions.map((action) => {
    if (action === MANAGEMENT_ACTION.DELETE) {
      return `<button class="btn-danger btn-action-icon" title="Delete" aria-label="Delete" onclick="uninstallExtension('${id}')"><span aria-hidden="true">🗑️</span></button>`;
    }
    return '';
  }).join('');
}

function actionHtml(row, uiState) {
  const primary = primaryActionHtml(row, uiState);
  const management = managementActionHtml(row, uiState);

  if (!primary && !management) return '<span class="empty-value">-</span>';

  return `
    <span class="action-buttons">
      ${primary ? `<span class="primary-actions">${primary}</span>` : ''}
      ${management ? `<span class="management-actions">${management}</span>` : ''}
    </span>
  `;
}

function rowHtml(row) {
  const uiState      = deriveExtensionUiState(row);
  const name         = escapeHtml(row.name);
  const desc         = escapeHtml(row.description || '설명이 없습니다.');

  return `
    <tr class="ext-main">
      <td class="col-autoload-control">${autoloadToggleHtml(row, uiState)}</td>
      <td class="col-extension" title="${name}">
        <div class="extension-title-row">
          <span class="extension-name">${name}</span>
          ${row.source === 'offline' ? '<span class="source-badge">Offline</span>' : ''}
          ${stateBadgeHtml(uiState)}
        </div>
        <div class="description-text">${desc}</div>
      </td>
      <td class="col-version">${versionHtml(uiState)}</td>
      <td class="col-action">${actionHtml(row, uiState)}</td>
    </tr>
  `;
}

function categoryFor(row) {
  return row.category;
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
      <td colspan="4">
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
        .replaceAll('class="ext-main"', `class="ext-main category-item${rowClass}" data-category="${safeKey}"`);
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

};

window.setManagerVersion = function(version) {
  const elem = document.getElementById('managerVersion');
  if (elem) elem.textContent = `v${version}`;
};

/* -- SketchUp callbacks ------------------------ */
function installExtension(id, distribution, mode, source) {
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
    message += '\n\n업데이트 후 표시되는 State 안내에 따라 변경 사항을 적용할 수 있습니다.';
  }

  showConfirmModal(title, message, type, function() {
    sketchup.install_extension(id, mode, source || 'online');
  }, {
    okText: isUpdate ? 'Update' : 'Install'
  });
}

function setExtensionAutoload(id, enabled) {
  sketchup.set_extension_autoload(id, enabled);
}

function loadExtension(id) {
  sketchup.load_extension(id);
}

function requestRestart(id) {
  showModal(
    'Restart required',
    id + '\n\nSketchUp을 종료한 뒤 다시 실행하면 변경 사항이 반영됩니다.',
    'warning'
  );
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

function openUserManual() {
  sketchup.open_user_manual();
}

function selectOfflineFolder() {
  sketchup.select_offline_folder();
}

function setCatalogMode(mode) {
  sketchup.set_catalog_mode(mode);
}

window.setCatalogModeState = function(mode, onlineAvailable) {
  const control = document.getElementById('catalogModeControl');
  const toggle = document.getElementById('catalogModeToggle');
  const onlineLabel = document.getElementById('onlineModeLabel');
  const offlineLabel = document.getElementById('offlineModeLabel');
  const lock = document.getElementById('offlineModeLock');
  if (!control || !toggle || !onlineLabel || !offlineLabel || !lock) return;

  const offline = mode === 'offline';
  const locked = onlineAvailable !== true;

  toggle.checked = offline;
  toggle.disabled = locked;
  onlineLabel.classList.toggle('active', !offline);
  offlineLabel.classList.toggle('active', offline);
  control.classList.toggle('locked', locked);
  lock.classList.toggle('hidden', !locked);
  control.title = locked
    ? 'Online repository unavailable. Offline mode is locked.'
    : 'Switch between Online and Offline extension catalogs.';
};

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
  if (!button) return;

  if (!status || !status.update_available) {
    button.classList.add('hidden');
    return;
  }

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
