const form = document.querySelector('#delete-form');
const submitButton = document.querySelector('#submit-button');
const message = document.querySelector('#form-message');
const config = window.QUIACAGO_LEGAL_CONFIG ?? {};

const configured = Boolean(!config.draft && config.supabaseUrl && config.supabasePublishableKey);
submitButton.disabled = !configured;
if (configured) {
  message.textContent = 'La identidad se verifica con tus credenciales de QuiacaGo.';
}

function accountEmail(identifier) {
  const value = identifier.trim();
  if (value.includes('@')) return value.toLowerCase();
  const digits = value.replace(/[^0-9]/g, '');
  if (digits.length < 8) throw new Error('Ingresá el correo o un teléfono válido.');
  return `${digits}@usuarios.quiacago.app`;
}

form.addEventListener('submit', async (event) => {
  event.preventDefault();
  if (!configured) return;
  submitButton.disabled = true;
  message.className = 'form-message';
  message.textContent = 'Verificando la cuenta…';
  try {
    const email = accountEmail(document.querySelector('#identifier').value);
    const password = document.querySelector('#password').value;
    const baseUrl = config.supabaseUrl.replace(/\/$/, '');
    const authResponse = await fetch(`${baseUrl}/auth/v1/token?grant_type=password`, {
      method: 'POST',
      headers: {
        apikey: config.supabasePublishableKey,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify({ email, password })
    });
    const auth = await authResponse.json();
    if (!authResponse.ok || !auth.access_token) {
      throw new Error('No se pudo verificar el acceso. Revisá el correo o teléfono y la contraseña.');
    }
    message.textContent = 'Enviando la solicitud de eliminación…';
    const deletionResponse = await fetch(`${baseUrl}/functions/v1/delete-account`, {
      method: 'POST',
      headers: {
        apikey: config.supabasePublishableKey,
        Authorization: `Bearer ${auth.access_token}`,
        'Content-Type': 'application/json'
      }
    });
    const deletion = await deletionResponse.json();
    if (!deletionResponse.ok || deletion.success !== true) {
      throw new Error(deletion.error || 'No se pudo completar la baja. Contactá a soporte.');
    }
    form.reset();
    message.className = 'form-message success';
    message.textContent = 'La cuenta y los datos personales eliminables fueron borrados.';
  } catch (error) {
    message.className = 'form-message error';
    message.textContent = error instanceof Error ? error.message : 'Ocurrió un error. Contactá a soporte.';
  } finally {
    submitButton.disabled = !configured;
  }
});
