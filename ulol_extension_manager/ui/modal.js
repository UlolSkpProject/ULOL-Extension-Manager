let modalConfirmCallback = null;

window.showModal = function(title, message, type = 'success') {
  modalConfirmCallback = null;

  setModalContent(title, message, type);
  setModalButtons({
    okText: 'OK',
    cancelVisible: false
  });

  openModal();
};

window.showConfirmModal = function(title, message, type = 'warning', onConfirm = null, options = {}) {
  modalConfirmCallback = onConfirm;

  setModalContent(title, message, type);
  setModalButtons({
    okText: options.okText || 'OK',
    cancelText: options.cancelText || 'Cancel',
    cancelVisible: true
  });

  openModal();
};

function setModalContent(title, message, type) {
  const titleElem = document.getElementById('modalTitle');
  const bodyElem = document.getElementById('modalMessage');
  const iconElem = document.getElementById('modalIcon');

  titleElem.textContent = title;
  bodyElem.textContent = message;
  iconElem.className = 'modal-icon ' + type;

  switch (type) {
    case 'success':
      iconElem.textContent = '✓';
      break;
    case 'warning':
      iconElem.textContent = '!';
      break;
    case 'error':
      iconElem.textContent = '×';
      break;
    default:
      iconElem.textContent = 'i';
      break;
  }
}

function setModalButtons(options) {
  const okButton = document.getElementById('modalOkButton');
  const cancelButton = document.getElementById('modalCancelButton');

  okButton.textContent = options.okText || 'OK';

  if (options.cancelVisible) {
    cancelButton.textContent = options.cancelText || 'Cancel';
    cancelButton.classList.remove('hidden');
  } else {
    cancelButton.classList.add('hidden');
  }
}

function openModal() {
  document.getElementById('appModal').classList.remove('hidden');
}

window.closeModal = function() {
  document.getElementById('appModal').classList.add('hidden');
  modalConfirmCallback = null;
};

window.cancelModal = function() {
  closeModal();
};

window.confirmModal = function() {
  const callback = modalConfirmCallback;
  closeModal();

  if (callback) callback();
};

document.addEventListener('keydown', function(event) {
  if (event.key === 'Escape') cancelModal();
});