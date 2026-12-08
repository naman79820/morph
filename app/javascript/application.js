// Entry point for the build script in your package.json
import { Turbo } from "@hotwired/turbo-rails"
import "./controllers"

// Morph is a one-page app: the morph controller changes the layout in place
// and keeps the goal in the URL itself. Turbo is used for Turbo Frames only.
// Turbo Drive must stay out of the way, because it also listens for the back
// button and would restore its own cached copy of the page over the morph.
Turbo.session.drive = false
Turbo.session.history.stop()

// Links within the page ("Skip to content", the home page's section links)
// scroll to and focus their target without writing "#..." into the address;
// the href is only the fallback without JavaScript.
document.addEventListener("click", (event) => {
  const link = event.target.closest?.("a[href^='#']")
  const target = link && link.hash.length > 1 && document.getElementById(link.hash.slice(1))
  if (!target || event.ctrlKey || event.metaKey || event.shiftKey) return
  event.preventDefault()
  if (!target.matches("a, button, input, select, textarea, [tabindex]")) target.tabIndex = -1
  target.scrollIntoView({ block: "start" })
  target.focus({ preventScroll: true })
})
