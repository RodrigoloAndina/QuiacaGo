document.querySelectorAll('#year').forEach((node) => {
  node.textContent = String(new Date().getFullYear());
});
const privacyEmail = window.QUIACAGO_LEGAL_CONFIG?.privacyEmail?.trim();
const isDraft = window.QUIACAGO_LEGAL_CONFIG?.draft !== false;
if (!isDraft) {
  document.querySelectorAll('.draft-notice').forEach((node) => node.remove());
  document.querySelector('#footer-status')?.replaceChildren('Privacidad y eliminación de cuenta');
}
document.querySelectorAll('[data-privacy-email]').forEach((node) => {
  if (privacyEmail) {
    const link = document.createElement('a');
    link.href = `mailto:${privacyEmail}`;
    link.textContent = privacyEmail;
    node.replaceChildren(link);
  }
});
