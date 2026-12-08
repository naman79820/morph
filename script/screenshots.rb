# Captures the home page, and the flagship morph on the dashboard at /app:
# before, mid-transition and after, at desktop and phone widths, in light
# and dark themes.
#
#   bin/dev                                   (in another terminal)
#   bundle exec ruby script/screenshots.rb    (writes docs/screenshots/*.png)
#
# The mid-transition frame is real: the browser's animation clock is slowed
# to 5% through the DevTools protocol and the page is captured part-way.
require "selenium-webdriver"
require "base64"
require "fileutils"

BASE = ENV.fetch("MORPH_URL", "http://localhost:3000")
OUT = File.expand_path("../docs/screenshots", __dir__)
GOAL = "Investigate today's failed transactions".freeze
SLOWDOWN = 0.05
SIZES = { "1440" => [ 1440, 1100 ], "390" => [ 390, 844 ] }.freeze

FileUtils.mkdir_p(OUT)
options = Selenium::WebDriver::Chrome::Options.new(args: %w[--headless=new --no-sandbox --disable-gpu --hide-scrollbars])
driver = Selenium::WebDriver.for(:chrome, options: options)
wait = Selenium::WebDriver::Wait.new(timeout: 60)

state = -> { driver.execute_script("return document.getElementById('dashboard-grid').dataset.state") }
resize = lambda do |width, height|
  driver.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: false)
end
capture = lambda do |name|
  File.binwrite(File.join(OUT, "#{name}.png"), Base64.decode64(driver.execute_cdp("Page.captureScreenshot", format: "png")["data"]))
  puts "wrote docs/screenshots/#{name}.png"
end
# Whole-page shots: make the window as tall as the page, so sticky parts
# (the bar, the dock) sit where they belong instead of mid-picture.
capture_page = lambda do |name, width, height, settle = 0.3|
  resize.call(width, driver.execute_script("return document.documentElement.scrollHeight"))
  sleep settle
  capture.call(name)
  resize.call(width, height)
end

begin
  SIZES.each do |label, (width, height)|
    %w[light dark].each do |theme|
      resize.call(width, height)
      driver.get("#{BASE}/")
      driver.manage.delete_all_cookies # every capture starts as a new visitor
      # Light is the default whatever the system prefers; dark is a choice the page stores.
      driver.execute_script("localStorage.clear(); localStorage.setItem('theme', arguments[0])", theme)

      # The home page, at rest after its entrance. Its lower sections appear
      # and its figures count up as they come into view, which here is all at
      # once when the window is made as tall as the page: wait for them.
      driver.get("#{BASE}/")
      sleep 1.6
      capture_page.call("home-#{label}-#{theme}", width, height, 3.5)

      driver.get("#{BASE}/app")
      wait.until { state.call == "idle" }
      sleep 0.6
      capture_page.call("flagship-#{label}-#{theme}-1-before", width, height)

      driver.execute_cdp("Animation.enable")
      driver.execute_cdp("Animation.setPlaybackRate", playbackRate: SLOWDOWN)
      # Type the flagship goal into the command bar, as a user would.
      driver.execute_script(<<~JS, GOAL)
        const input = document.getElementById("goal-input")
        input.value = arguments[0]
        input.form.requestSubmit()
      JS
      wait.until { state.call == "moving" }
      sleep 0.42 / SLOWDOWN * 0.4 # 40% of the way through the 420 ms move
      capture.call("flagship-#{label}-#{theme}-2-mid")

      driver.execute_cdp("Animation.setPlaybackRate", playbackRate: 1)
      wait.until { state.call == "idle" }
      capture_page.call("flagship-#{label}-#{theme}-3-after", width, height)
    end
  end
ensure
  driver.quit
end
