# Measures and records the flagship morph and the return to the dashboard
# (on /app, from the top bar), and the hand-off from the home page at / into
# the dashboard (one cross-document view transition).
#
#   bin/dev                                      (in another terminal)
#   bundle exec ruby script/morph_capture.rb     (writes docs/screenshots/morph-frame-rates.json and tmp/morph-frames/*)
#   python script/assemble_capture.py tmp/morph-frames/hero docs/screenshots hero-handoff
#   python script/assemble_capture.py tmp/morph-frames/bar docs/screenshots morph
#   GAPS=1 ... prints the time between every pair of frames and skips the capture.
#
# 1. Frame rate. At normal speed and with the CPU throttled 4x (Chrome
#    DevTools Protocol, Emulation.setCPUThrottlingRate), it records the time
#    between animation frames: for the morph and the return, from the click
#    until the layout is idle; for the hand-off, on the arriving page from
#    its first frame until the transition has finished. With it, Chrome's
#    own counts of layouts and style recalculations over the same span
#    (Performance.getMetrics; for the hand-off, the arriving page's). Each
#    case is run three times (RUNS=n to change) and the median run is reported.
# 2. Two full-speed captures. Frames are grabbed with the page's animation
#    clock slowed to a quarter (Animation.setPlaybackRate), so that enough
#    frames can be taken. Each frame's name records when it was taken and the
#    clock rate, and script/assemble_capture.py turns them into a GIF that
#    gives each frame the animation time it stands for: it plays at real speed.
require "selenium-webdriver"
require "base64"
require "json"
require "fileutils"

BASE = ENV.fetch("MORPH_URL", "http://localhost:3000")
OUT = File.expand_path("../docs/screenshots", __dir__)
FRAMES = File.expand_path("../tmp/morph-frames", __dir__)
GOAL = "Investigate today's failed transactions".freeze
SLOW = 0.25

options = Selenium::WebDriver::Chrome::Options.new(args: %w[--headless=new --no-sandbox --hide-scrollbars --window-size=1440,900])
driver = Selenium::WebDriver.for(:chrome, options: options)
wait = Selenium::WebDriver::Wait.new(timeout: 90)

state = -> { driver.execute_script("return document.getElementById('dashboard-grid').dataset.state") }
settled = lambda do
  wait.until { state.call == "idle" && driver.execute_script("return !document.querySelector('.is-landing, .is-counting, .dashboard.is-understood')") }
end
metrics = -> { driver.execute_cdp("Performance.getMetrics")["metrics"].to_h { |m| [ m["name"], m["value"] ] } }

START = {
  morph: "const i = document.getElementById('goal-input'); i.value = arguments[0]; i.form.requestSubmit()",
  return: "document.querySelector('.return-link').click()"
}.freeze

# Starts recording frame times, triggers the action, and returns the gaps
# between frames (ms) from the trigger until everything has settled.
measure = lambda do |action|
  before = metrics.call
  driver.execute_script(<<~JS + START.fetch(action), GOAL)
    // A fresh recorder each time, so an earlier one can never double up.
    const run = (window.frameRun = (window.frameRun || 0) + 1)
    window.frameTimes = []
    const record = (now) => { if (window.frameRun !== run) return; window.frameTimes.push(now); requestAnimationFrame(record) }
    requestAnimationFrame(record)
  JS
  wait.until { state.call != "idle" }
  settled.call
  times = driver.execute_script("window.frameRun += 1; return window.frameTimes")
  after = metrics.call
  gaps = times.each_cons(2).map { |a, b| b - a }
  puts "#{action} frame gaps (ms): #{gaps.map(&:round).join(' ')}" if ENV["GAPS"]
  {
    frames: gaps.size, seconds: ((times.last - times.first) / 1000.0).round(2),
    average_fps: (1000.0 * gaps.size / (times.last - times.first)).round(1),
    worst_frame_ms: gaps.max.round(1),
    frames_over_33ms: gaps.count { |gap| gap > 33.4 },
    layouts: (after["LayoutCount"] - before["LayoutCount"]).to_i,
    style_recalcs: (after["RecalcStyleCount"] - before["RecalcStyleCount"]).to_i
  }
end

open_dashboard = lambda do
  driver.get("#{BASE}/app")
  settled.call
end

# Every new document records its animation frames from the start, so the
# arriving page of the hand-off can be measured.
driver.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)
  window.arrivalTimes = []
  const recordArrival = (now) => { if (window.arrivalTimes.length < 2000) { window.arrivalTimes.push(now); requestAnimationFrame(recordArrival) } }
  requestAnimationFrame(recordArrival)
JS

# The hand-off: on the home page, choose the flagship goal's suggestion; on
# the dashboard, wait until the transition is over and everything settled.
handoff = lambda do
  driver.get("#{BASE}/")
  sleep 1.5 # the home page's entrance
  before = metrics.call
  driver.find_elements(css: ".hero .goal-chips a.chip").find { |chip| chip.text.strip == GOAL }.click
  wait.until { driver.current_url.include?("/app") }
  wait.until { driver.execute_script("return !document.documentElement.dataset.arrival") }
  settled.call
  times = driver.execute_script("const t = window.arrivalTimes.slice(); window.arrivalTimes.length = 2000; return t")
  after = metrics.call
  # The counters may start again with the new document; then they are its own.
  before = before.transform_values { 0 } if after["LayoutCount"] < before["LayoutCount"]
  gaps = times.each_cons(2).map { |a, b| b - a }
  puts "handoff frame gaps (ms): #{gaps.map(&:round).join(' ')}" if ENV["GAPS"]
  {
    frames: gaps.size, seconds: ((times.last - times.first) / 1000.0).round(2),
    average_fps: (1000.0 * gaps.size / (times.last - times.first)).round(1),
    worst_frame_ms: gaps.max.round(1),
    frames_over_33ms: gaps.count { |gap| gap > 33.4 },
    layouts: (after["LayoutCount"] - before["LayoutCount"]).to_i,
    style_recalcs: (after["RecalcStyleCount"] - before["RecalcStyleCount"]).to_i
  }
end

# Frame rates vary from run to run, most of all under the throttle, so each
# case is measured RUNS times and the run with the median frame rate is the
# one reported; the others' rates are kept beside it.
RUNS = ENV.fetch("RUNS", 3).to_i
median = lambda do |runs|
  chosen = runs.sort_by { |run| run[:average_fps] }[runs.size / 2]
  chosen.merge(all_runs_fps: runs.map { |run| run[:average_fps] })
end

begin
  driver.execute_cdp("Performance.enable")
  results = {}
  { "desktop" => 1, "desktop, CPU throttled 4x" => 4 }.each do |label, rate|
    results[label] = {}
    runs = Array.new(RUNS) do
      driver.execute_cdp("Emulation.setCPUThrottlingRate", rate: 1)
      open_dashboard.call
      driver.execute_cdp("Emulation.setCPUThrottlingRate", rate: rate)
      { morph: measure.call(:morph), return: measure.call(:return) }
    end
    results[label]["on the dashboard, from the top bar"] = { morph: median.call(runs.map { |run| run[:morph] }),
                                                             return: median.call(runs.map { |run| run[:return] }) }
    handoffs = Array.new(RUNS) do
      driver.execute_cdp("Emulation.setCPUThrottlingRate", rate: rate)
      handoff.call
    end
    results[label]["from the home page"] = { handoff: median.call(handoffs) }
  end
  driver.execute_cdp("Emulation.setCPUThrottlingRate", rate: 1)
  puts JSON.pretty_generate(results)
  File.write(File.join(OUT, "morph-frame-rates.json"), JSON.pretty_generate(results) + "
")

  exit if ENV["GAPS"]

  # The captures: a moment at rest, the morph, a pause, then the return.
  driver.execute_cdp("Animation.enable")
  %w[hero bar].each do |name|
    frames = File.join(FRAMES, name)
    FileUtils.mkdir_p(frames)
    Dir.glob(File.join(frames, "*.png")).each { |file| File.delete(file) }
    if name == "hero"
      driver.get("#{BASE}/")
    else
      open_dashboard.call
    end
    frame = 0
    origin = Time.now
    rate = 1
    shoot = lambda do |seconds|
      stop = Time.now + seconds
      while Time.now < stop
        taken = Time.now
        data = driver.execute_cdp("Page.captureScreenshot", format: "png")["data"]
        # The name carries when the frame was taken and how fast the page's clock was running.
        File.binwrite(File.join(frames, format("frame-%04d-%06d-%03d.png", frame, ((taken - origin) * 1000).round, (rate * 100).round)), Base64.decode64(data))
        frame += 1
      end
    end
    pace = lambda do |to|
      rate = to
      driver.execute_cdp("Animation.setPlaybackRate", playbackRate: to)
    end
    pace.call(1)
    shoot.call(name == "hero" ? 1.6 : 0.4) # long enough to see the home page's scene move
    pace.call(SLOW)
    if name == "hero"
      # The page clock's rate carries over to the arriving page.
      driver.find_elements(css: ".hero .goal-chips a.chip").find { |chip| chip.text.strip == GOAL }.click
    else
      driver.execute_script(START[:morph], GOAL)
    end
    shoot.call(1.3 / SLOW)
    pace.call(1)
    settled.call
    shoot.call(0.5)
    pace.call(SLOW)
    driver.execute_script(START[:return])
    shoot.call(1.2 / SLOW)
    pace.call(1)
    settled.call
    shoot.call(0.4)
    puts "captured #{frame} frames into tmp/morph-frames/#{name} (page clock slowed to #{SLOW}x during the two movements)"
  end
ensure
  driver.quit
end
