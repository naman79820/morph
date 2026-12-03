// Register each Stimulus controller here (or run bin/rails stimulus:manifest:update).
import { application } from "./application"

import MorphController from "./morph_controller"
application.register("morph", MorphController)

import ProfileController from "./profile_controller"
application.register("profile", ProfileController)

import ThemeController from "./theme_controller"
application.register("theme", ThemeController)
