// Entry point for the build script in your package.json
import { Turbo } from "@hotwired/turbo-rails"
import "./controllers"

// Morph is a one-page app: the morph controller changes the layout in place
// and keeps the goal in the URL itself. Turbo is used for Turbo Frames only.
// Turbo Drive must stay out of the way, because it also listens for the back
// button and would restore its own cached copy of the page over the morph.
Turbo.session.drive = false
Turbo.session.history.stop()
