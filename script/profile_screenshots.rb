# Captures the flagship goal in each accessibility profile at 1440px, and
# the one-step-at-a-time phone flow at 390px.
#
#   bin/dev                                          (in another terminal)
#   bundle exec ruby script/profile_screenshots.rb   (writes docs/screenshots/*.png)
require "selenium-webdriver"
require "base64"
require "fileutils"
require "uri"

BASE = ENV.fetch("MORPH_URL", "http://localhost:3000")
OUT = File.expand_path("../docs/screenshots", __dir__)
GOAL_URL = "#{BASE}/app?goal=#{URI.encode_www_form_component("Investigate today's failed transactions")}".freeze
PROFILES = %w[default low_vision keyboard_only reduced_motion simplified].freeze

FileUtils.mkdir_p(OUT)
options = Selenium::WebDriver::Chrome::Options.new(args: %w[--headless=new --no-sandbox --disable-gpu --hide-scrollbars])
driver = Selenium::WebDriver.for(:chrome, options: options)
wait = Selenium::WebDriver::Wait.new(timeout: 60)

idle = -> { wait.until { driver.execute_script("return document.getElementById('dashboard-grid').dataset.state") == "idle" } }
resize = lambda do |width, height|
  driver.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: false)
end
# Whole-page shot: make the window as tall as the page so sticky parts sit where they belong.
capture = lambda do |name, width, height|
  resize.call(width, [ driver.execute_script("return document.documentElement.scrollHeight"), height ].max)
  sleep 0.4
  File.binwrite(File.join(OUT, "#{name}.png"), Base64.decode64(driver.execute_cdp("Page.captureScreenshot", format: "png")["data"]))
  puts "wrote docs/screenshots/#{name}.png"
  resize.call(width, height)
end
# The profiles are radio buttons in the sidebar's Accessibility menu.
choose_profile = lambda do |profile|
  driver.execute_script(<<~JS, profile)
    const option = document.querySelector(`.profile-menu input[name="profile"][value="${arguments[0]}"]`)
    option.checked = true
    option.dispatchEvent(new Event("change", { bubbles: true }))
  JS
  wait.until { driver.execute_script("return document.documentElement.dataset.profile") == profile }
  sleep 1
  idle.call
end

begin
  # Each profile at desktop width.
  resize.call(1440, 1100)
  driver.get(GOAL_URL)
  idle.call
  PROFILES.each do |profile|
    choose_profile.call(profile)
    driver.execute_script("window.scrollTo(0, 0)")
    capture.call("profile-#{profile.tr('_', '-')}-1440", 1440, 1100)
  end
  choose_profile.call("default")

  # The phone flow: step 1, then step 2 after "Next". A phone is a narrow
  # window used by touch; a narrow window alone gets the one-column desktop
  # plan, so touch is emulated too.
  resize.call(390, 844)
  driver.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: true, maxTouchPoints: 5)
  driver.get(GOAL_URL)
  idle.call
  capture.call("phone-flow-390-step-1", 390, 844)
  driver.execute_script("document.querySelector('[data-morph-target=\"next\"]').click()")
  sleep 0.8
  capture.call("phone-flow-390-step-2", 390, 844)
ensure
  driver.quit
end
