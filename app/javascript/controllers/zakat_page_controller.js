import { Controller } from "@hotwired/stimulus";

// Opens the zakat page's dialogs (record payment, give away interest) from
// buttons outside them. The dialogs render with auto_open: false.
export default class extends Controller {
  open(event) {
    const dialog = document.getElementById(event.params.dialog);
    if (dialog && !dialog.open) dialog.showModal();
  }
}
