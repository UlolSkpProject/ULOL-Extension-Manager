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
  RESTART: 'RESTART'
});

function deriveExtensionUiState(extension) {
  const installed = extension.installed === true && extension.status !== 'not_installed';
  const currentVersion = installed ? (extension.local_version || null) : null;
  const latestVersion = extension.version || null;
  const versionsDiffer = !currentVersion || !latestVersion || currentVersion !== latestVersion;
  const updateAvailable = installed && extension.status === 'update_available' && versionsDiffer;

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

  const startupState = installed
    ? (extension.autoload ? STARTUP_STATE.ON : STARTUP_STATE.OFF)
    : null;

  let statusLabel;
  let statusKey;
  let primaryAction = null;

  if (installationState === INSTALLATION_STATE.NOT_INSTALLED) {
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

  const runtimeLabel = runtimeState === RUNTIME_STATE.LOADED
    ? 'Running'
    : runtimeState === RUNTIME_STATE.RESTART_REQUIRED
      ? 'Restart required'
      : runtimeState === RUNTIME_STATE.NOT_LOADED
        ? 'Not loaded'
        : '-';

  let runtimeAction = null;
  const managed = extension.install_location === 'managed';
  if (
    managed &&
    installationState === INSTALLATION_STATE.INSTALLED &&
    runtimeState !== RUNTIME_STATE.RESTART_REQUIRED
  ) {
    runtimeAction = runtimeState === RUNTIME_STATE.LOADED ? 'RELOAD' : 'LOAD';
  }

  return {
    installationState,
    runtimeState,
    startupState,
    currentVersion,
    latestVersion,
    statusLabel,
    statusKey,
    runtimeLabel,
    primaryAction,
    runtimeAction,
    primaryActionDisabled: extension.distribution === 'disabled',
    canToggleStartup: installed,
    canUninstall: installed && extension.distribution !== 'disabled',
    canShowInfo: true
  };
}

window.deriveExtensionUiState = deriveExtensionUiState;

function currentVersionHtml(uiState) {
  return escapeHtml(uiState.currentVersion || '-');
}

function statusHtml(uiState) {
  return `<span class="badge ${uiState.statusKey}">${escapeHtml(uiState.statusLabel)}</span>`;
}

function autoloadHtml(row, uiState) {
  if (!uiState.canToggleStartup || !uiState.startupState) {
    return '<span class="empty-value">-</span>';
  }

  const id = escapeHtml(row.id);
  const checked = uiState.startupState === STARTUP_STATE.ON ? 'checked' : '';

  return `
    <label class="autoload-switch" title="Load automatically when SketchUp starts">
      <input type="checkbox" onchange="setExtensionAutoload('${id}', this.checked)" ${checked}>
      <span class="autoload-track"></span>
    </label>
  `;
}

function runtimeHtml(uiState) {
  const stateClass = uiState.runtimeState ? uiState.runtimeState.toLowerCase().replaceAll('_', '-') : 'none';
  return `<span class="runtime-state ${stateClass}">${escapeHtml(uiState.runtimeLabel)}</span>`;
}

function primaryActionHtml(row, uiState) {
  if (!uiState.primaryAction) return '';

  const id = escapeHtml(row.id);
  const distribution = row.distribution || 'active';
  const disabled = uiState.primaryActionDisabled ? 'disabled' : '';

  switch (uiState.primaryAction) {
    case PRIMARY_ACTION.INSTALL:
      return `<button class="btn-primary" onclick="installExtension('${id}', '${distribution}', 'install')" ${disabled}>Install</button>`;
    case PRIMARY_ACTION.UPDATE:
      return `<button class="btn-primary" onclick="installExtension('${id}', '${distribution}', 'update')" ${disabled}>Update</button>`;
    case PRIMARY_ACTION.RESTART:
      return `<button class="btn-primary" onclick="requestRestart('${id}')">Restart</button>`;
    default:
      return '';
  }
}

function secondaryActionHtml(row, uiState) {
  const id = escapeHtml(row.id);
  const actions = [];

  if (uiState.runtimeAction === 'LOAD') {
    actions.push(`<button class="btn-ghost" onclick="runExtension('${id}', 'load')">Load</button>`);
  } else if (uiState.runtimeAction === 'RELOAD') {
    actions.push(`<button class="btn-ghost" onclick="runExtension('${id}', 'reload')">Reload</button>`);
  }

  if (uiState.canUninstall) {
    actions.push(`<button class="btn-danger" onclick="uninstallExtension('${id}')">Delete</button>`);
  }

  return actions.join('');
}

function actionHtml(row, uiState) {
  const primary = primaryActionHtml(row, uiState);
  const secondary = secondaryActionHtml(row, uiState);

  if (!primary && !secondary) return '<span class="empty-value">-</span>';

  return `
    <span class="action-buttons">
      ${primary ? `<span class="primary-actions">${primary}</span>` : ''}
      ${secondary ? `<span class="secondary-actions">${secondary}</span>` : ''}
    </span>
  `;
}

function rowHtml(row) {
  const uiState      = deriveExtensionUiState(row);
  const id           = escapeHtml(row.id);
  const name         = escapeHtml(row.name);
  const latest       = escapeHtml(uiState.latestVersion || '-');
  const desc         = escapeHtml(row.description || '설명이 없습니다.');

  return `
    <tr class="ext-main">
      <td class="col-name" title="${name}">${name}</td>
      <td class="col-current">${currentVersionHtml(uiState)}</td>
      <td class="col-version">${latest}</td>
      <td class="col-status">${statusHtml(uiState)}</td>
      <td class="col-autoload">${autoloadHtml(row, uiState)}</td>
      <td class="col-runtime">${runtimeHtml(uiState)}</td>
      <td class="col-action">${actionHtml(row, uiState)}</td>
      <td class="col-info">
        ${uiState.canShowInfo ? `<button class="btn-ghost btn-info" onclick="openInfo('${id}')">Info</button>` : '-'}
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
