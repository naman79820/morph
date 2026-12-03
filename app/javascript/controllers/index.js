// Register each Stimulus controller here (or run bin/rails stimulus:manifest:update).
import { application } from "./application"

import ThemeController from "./theme_controller"
application.register("theme", ThemeController)
