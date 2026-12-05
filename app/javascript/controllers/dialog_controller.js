import { Controller } from "@hotwired/stimulus"

// A button that opens a modal <dialog>, and a button that closes it.
// Escape closes it too (the browser does that for modal dialogs).
export default class extends Controller {
  static targets = ["dialog"]

  open() {
    this.dialogTarget.showModal()
  }

  close() {
    this.dialogTarget.close()
  }
}
