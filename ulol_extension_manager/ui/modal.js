window.showModal = function(
    title,
    message,
    type = 'success'
  ) {
    const backdrop = document.getElementById('appModal');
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

        case 'info':
            icon.textContent = 'i';
            break;

        default:
        iconElem.textContent = 'i';
        break;
    }
  
    backdrop.classList.remove('hidden');
  };
  
  window.closeModal = function() {
    document
      .getElementById('appModal')
      .classList
      .add('hidden');
  };
  
  document.addEventListener(
    'keydown',
    function(event) {
      if (event.key === 'Escape') {
        closeModal();
      }
    }
  );