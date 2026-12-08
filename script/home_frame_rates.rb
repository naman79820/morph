# Measures the home page's frame rate, the same way script/morph_capture.rb
# measures the morph (the time between animation frames, at normal speed and
# with the CPU throttled 4x, each case run three times and the median run
# reported):
#   - the hero's demonstration: 10 seconds of its loop (a goal typed, its
#     tokens, the miniature moving into the goal's layout, the next goal),
#   - scrolling: a scroll gesture from the top of the page to the bottom
#     (Input.synthesizeScrollGesture), through every reveal, figure and count.
#
#   bin/dev                                          (in another terminal)
#   bundle exec ruby script/home_frame_rates.rb      (writes docs/screenshots/home-frame-rates.json)
require "selenium-webdriver"
require "json"

BASE = ENV.fetch("MORPH_URL", "http://localhost:3000")
OUT = File.expand_path("../docs/screenshots/home-frame-rates.json", __dir__)
RUNS = ENV.fetch("RUNS", 3).to_i

options = Selenium::WebDriver::Chrome::Options.new(args: %w[--headless=new --no-sandbox --hide-scrollbars --window-size=1440,900])
driver = Selenium::WebDriver.for(:chrome, options: options)
metrics = -> { driver.execute_cdp("Performance.getMetrics")["metrics"].to_h { |m| [ m["name"], m["value"] ] } }

START = <<~JS.freeze
  const run = (window.frameRun = (window.frameRun || 0) + 1)
  window.frameTimes = []
  const record = (now) => { if (window.frameRun !== run) return; window.frameTimes.push(now); requestAnimationFrame(record) }
  requestAnimationFrame(record)
JS

# Records frames while the block runs; returns the summary of the gaps.
measure = lambda do |&action|
  before = metrics.call
  driver.execute_script(START)
  action.call
  times = driver.execute_script("window.frameRun += 1; return window.frameTimes")
  after = metrics.call
  gaps = times.each_cons(2).map { |a, b| b - a }
  {
    frames: gaps.size, seconds: ((times.last - times.first) / 1000.0).round(2),
    average_fps: (1000.0 * gaps.size / (times.last - times.first)).round(1),
    worst_frame_ms: gaps.max.round(1),
    frames_over_33ms: gaps.count { |gap| gap > 33.4 },
    layouts: (after["LayoutCount"] - before["LayoutCount"]).to_i,
    style_recalcs: (after["RecalcStyleCount"] - before["RecalcStyleCount"]).to_i
  }
end

fresh_home = lambda do
  driver.get("#{BASE}/")
  sleep 1.6 # the entrance, and the demonstration's first pause
end

hero = lambda do
  fresh_home.call
  measure.call { sleep 10 }
end

scroll = lambda do
  fresh_home.call
  height = driver.execute_script("return document.documentElement.scrollHeight - innerHeight")
  measure.call do
    driver.execute_cdp("Input.synthesizeScrollGesture", x: 720, y: 450, yDistance: -height, speed: 1600, gestureSourceType: "mouse")
    sleep 0.8 # the last reveals and counts
  end
end

median = lambda do |runs|
  chosen = runs.sort_by { |run| run[:average_fps] }[runs.size / 2]
  chosen.merge(all_runs_fps: runs.map { |run| run[:average_fps] })
end

begin
  driver.execute_cdp("Performance.enable")
  results = {}
  { "desktop" => 1, "desktop, CPU throttled 4x" => 4 }.each do |label, rate|
    driver.execute_cdp("Emulation.setCPUThrottlingRate", rate: rate)
    results[label] = { hero_loop: median.call(Array.new(RUNS) { hero.call }),
                       scrolling: median.call(Array.new(RUNS) { scroll.call }) }
  end
  driver.execute_cdp("Emulation.setCPUThrottlingRate", rate: 1)
  puts JSON.pretty_generate(results)
  File.write(OUT, JSON.pretty_generate(results) + "\n")
ensure
  driver.quit
end
