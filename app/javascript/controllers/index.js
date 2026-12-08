// Register each Stimulus controller here (or run bin/rails stimulus:manifest:update).
import { application } from "./application"

import MorphController from "./morph_controller"
application.register("morph", MorphController)

import ProfileController from "./profile_controller"
application.register("profile", ProfileController)

import SuggestController from "./suggest_controller"
application.register("suggest", SuggestController)

import TimerController from "./timer_controller"
application.register("timer", TimerController)

import DialogController from "./dialog_controller"
application.register("dialog", DialogController)

import ThemeController from "./theme_controller"
application.register("theme", ThemeController)

import ChartController from "./chart_controller"
application.register("chart", ChartController)

import SceneController from "./scene_controller"
application.register("scene", SceneController)

import ControlsController from "./controls_controller"
application.register("controls", ControlsController)

import HomeController from "./home_controller"
application.register("home", HomeController)

import MiniController from "./mini_controller"
application.register("mini", MiniController)
