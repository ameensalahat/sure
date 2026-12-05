import { Controller } from "@hotwired/stimulus";

// Opens the zakat page's dialogs (record payment, give away interest) from
// buttons outside them. The dialogs render with auto_open: false.
export default class extends Controller {
  open(event) {
    const dialog = document.getElementById(event.params.dialog);
    if (dialog && !dialog.open) dialog.showModal();
  }

  // Shows or hides the element a button names in aria-controls: the reason
  // and sources under a breakdown line.
  toggle(event) {
    const button = event.currentTarget;
    const panel = document.getElementById(button.getAttribute("aria-controls"));
    if (!panel) return;

    panel.hidden = !panel.hidden;
    button.setAttribute("aria-expanded", String(!panel.hidden));
  }
}
