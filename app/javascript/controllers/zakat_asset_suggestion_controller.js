import { Controller } from "@hotwired/stimulus";

// Shows "Suggest type" when the kind is "Other / not sure", enabled once a
// description is typed. Using a suggestion picks it in the kind select and
// saves the form, so the kind goes through the ordinary answers flow.
export default class extends Controller {
  static targets = ["kind", "description", "panel", "button"];
  static values = { other: { type: String, default: "other" } };

  connect() {
    this.toggle();
  }

  toggle() {
    const other = this.kindTarget.value === this.otherValue;
    this.panelTarget.classList.toggle("hidden", !other);

    const described =
      this.hasDescriptionTarget && this.descriptionTarget.value.trim() !== "";
    this.buttonTarget.disabled = !described;
  }

  use(event) {
    this.kindTarget.value = event.params.kind;
    this.kindTarget.form.requestSubmit();
  }
}
