require "rails_helper"
require "webmock"

WebMock.disable! # only switched on inside the examples about the language model

# The command bar's suggestion list.
RSpec.describe "Command bar suggestions", type: :system do
  include_context "with demo data"

  let(:flagship) { "Investigate today's failed transactions" }

  before do
    visit root_path
    wait_for_goal("")
    wait_for_entrance
  end

  def input = find("#goal-input")

  def type(text)
    input.click
    input.send_keys(text)
  end

  def option_texts = page.all("#goal-suggestions [role='option']").map { |option| option.text.squish }

  def active_option
    id = input["aria-activedescendant"]
    id.present? ? find("##{id}").text.squish : nil
  end

  it "is a combobox with a listbox: closed at first, open while typing" do
    expect(input["role"]).to eq("combobox")
    expect(input["aria-expanded"]).to eq("false")
    expect(input["aria-controls"]).to eq("goal-suggestions")
    expect(page).to have_no_css(".suggest", visible: :visible)

    type("kav")
    expect(page).to have_css("#goal-suggestions[role='listbox']", visible: :visible)
    expect(input["aria-expanded"]).to eq("true")
  end

  it "completes a partial bank name, marking the part that matched" do
    type("why is kav")
    expect(page).to have_css("[role='option'][data-kind='name']", text: /Kaveri Bank\s*Bank/)
    expect(page).to have_css("[role='option'][data-kind='name'] mark", text: "Kav")

    input.send_keys(:tab) # Tab completes the name
    expect(input.value).to eq("why is Kaveri Bank ")
    expect(page).to have_css("#dashboard-grid[data-mode='dashboard']") # completing did not run anything
  end

  it "forgives one wrong or missing letter" do
    type("kavri")
    expect(page).to have_css("[role='option'][data-kind='name']", text: "Kaveri Bank")
    input.set("")
    type("refunds for urbam")
    expect(page).to have_css("[role='option'][data-kind='name']", text: "Urban Threads")
  end

  it "completes merchants, payment methods and failure reasons too" do
    type("pix")
    expect(page).to have_css("[role='option'][data-kind='name']", text: /Pixel Bazaar\s*Merchant/)
    input.set("")
    type("netb")
    expect(page).to have_css("[role='option'][data-kind='name']", text: /Netbanking\s*Method/)
    input.set("")
    type("insuff")
    expect(page).to have_css("[role='option'][data-kind='name']", text: /Insufficient funds\s*Reason/)
  end

  it "offers payment references that match" do
    reference = Transaction.order(occurred_at: :desc).pick(:reference)
    type(reference.first(13).downcase)
    expect(page).to have_css("[role='option'][data-kind='name']", text: /#{Regexp.escape(reference.first(13))}[\d-]*\s*Payment/)
  end

  it "shows what will be understood right now, as tokens that follow the typing" do
    type("why are kaveri")
    run = find("[role='option'][data-kind='run']")
    expect(run).to have_css(".suggest-token", text: /Task\s*Investigate/i)
    expect(run).to have_css(".suggest-token", text: /Bank\s*Kaveri Bank/i)
    expect(run).to have_no_css(".suggest-token", text: /Method/i)

    input.send_keys(" upi payments failing")
    expect(page).to have_css("[role='option'][data-kind='run'] .suggest-token", text: /Method\s*UPI/i)
  end

  it "lists matching suggested goals, and runs the one chosen with the arrow keys and Enter" do
    type("settle")
    expect(page).to have_css("[role='option'][data-kind='goal']", text: /Prepare yesterday's settlement report\s*Suggested/)
    expect(page).to have_css("[role='option'][data-kind='goal'] mark", text: "settle")

    input.send_keys(:down) until active_option.to_s.start_with?("Prepare yesterday's settlement report")
    expect(page).to have_css("[role='option'][aria-selected='true']", count: 1)
    input.send_keys(:enter)
    wait_for_goal("Prepare yesterday's settlement report")
    expect(page).to have_no_css(".suggest", visible: :visible)
  end

  it "offers recent goals, most recent first, and matches them as the user types" do
    type_goal("compare Kaveri and Lotus")
    wait_for_goal("compare Kaveri and Lotus")
    type_goal("settlement report for yesterday")
    wait_for_goal("settlement report for yesterday")
    click_link "Dashboard"
    wait_for_goal("")

    input.click
    input.send_keys(:down) # opens the list on an empty field
    goals = page.all("[role='option'][data-kind='goal']").map { |option| option.text.squish }
    expect(goals.first(2)).to eq([ "settlement report for yesterday Recent", "compare Kaveri and Lotus Recent" ])

    input.send_keys("lotus")
    expect(page).to have_css("[role='option'][data-kind='goal']", text: /compare Kaveri and Lotus\s*Recent/)
    expect(page).to have_no_css("[role='option'][data-kind='goal']", text: "settlement report for yesterday")
  end

  it "says so when nothing matches, and offers the suggested goals" do
    type("zzzz qqqq")
    expect(page).to have_css(".suggest-none", text: "Nothing matches that yet", visible: :visible)
    expect(page.all("[role='option'][data-kind='goal']").map { |option| option.text.squish })
      .to eq(SampleIntents::ALL.values.map { |sample| "#{sample[:goal_text]} Suggested" })
  end

  describe "the keyboard" do
    it "moves through the options with the arrow keys, wrapping back to the field" do
      type("kaveri upi")
      expect(page).to have_css("[role='option']", minimum: 2)
      expect(active_option).to be_nil

      input.send_keys(:down)
      expect(active_option).to start_with("Run")
      input.send_keys(:up)
      expect(active_option).to be_nil # back in the field
      input.send_keys(:up)
      expect(active_option).to eq(option_texts.last) # and round to the last option
      expect(focused).to eq("goal-input") # focus never leaves the field
    end

    it "runs the typed text on Enter when no option is chosen" do
      type(flagship)
      input.send_keys(:enter)
      wait_for_goal(flagship)
      expect(page).to have_no_css(".suggest", visible: :visible)
    end

    it "closes the list on Escape without leaving the goal on screen" do
      choose_goal("investigate_failures")
      type(" and more")
      expect(page).to have_css(".suggest", visible: :visible)

      input.send_keys(:escape)
      expect(page).to have_no_css(".suggest", visible: :visible)
      expect(input["aria-expanded"]).to eq("false")
      expect(page).to have_css("#dashboard-grid[data-mode='intent']") # Escape closed only the list
    end

    it "closes when the field loses focus" do
      type("kav")
      expect(page).to have_css(".suggest", visible: :visible)
      find(".hero-line, .widget-title", match: :first).click
      expect(page).to have_no_css(".suggest", visible: :visible)
    end
  end

  it "answers at once from the browser, and opens without moving the page" do
    position = "document.getElementById('dashboard-grid').getBoundingClientRect().top + ' ' + document.documentElement.scrollHeight"
    before = page.evaluate_script(position)
    # Set the text and fire one input event; the completion must be in the list before the script returns.
    found = page.evaluate_script(<<~JS)
      (() => {
        const input = document.getElementById("goal-input")
        input.focus()
        input.value = "why is kav"
        const started = performance.now()
        input.dispatchEvent(new Event("input", { bubbles: true }))
        const offered = [...document.querySelectorAll("#goal-suggestions [data-kind='name']")].some((option) => option.textContent.includes("Kaveri Bank"))
        return [offered, performance.now() - started]
      })()
    JS
    expect(found[0]).to be(true)
    expect(found[1]).to be < 50
    expect(page).to have_css(".suggest", visible: :visible)
    expect(page.evaluate_script(position)).to eq(before)
  end

  describe "the language model" do
    include WebMock::API

    around do |example|
      original = ENV.fetch("GROQ_API_KEY", nil)
      ENV["GROQ_API_KEY"] = "test-key-never-sent"
      WebMock.enable!
      WebMock.disable_net_connect!(allow_localhost: true)
      example.run
    ensure
      WebMock.reset!
      WebMock.disable!
      original ? ENV["GROQ_API_KEY"] = original : ENV.delete("GROQ_API_KEY")
    end

    def model_calls = WebMock::RequestRegistry.instance.times_executed(WebMock::RequestPattern.new(:post, LlmAdapters::Groq::ENDPOINT.to_s))

    it "is never called while the user types, only (if at all) after they submit" do
      stub_request(:post, LlmAdapters::Groq::ENDPOINT.to_s).to_return(status: 500)

      type("something odd is going on with money somewhere")
      expect(page).to have_css("[role='option'][data-kind='run']", text: /Nothing recognised yet|a best guess|Task/)
      input.send_keys(" today", :backspace, :backspace)
      sleep 0.3 # longer than the debounce: any request would have gone by now
      expect(model_calls).to eq(0)
    end
  end

  %w[light dark].each do |theme|
    it "passes the automated accessibility checks with the list open, #{theme} theme" do
      page.execute_script("document.documentElement.dataset.theme = '#{theme}'")
      type("why is kav")
      expect(page).to have_css("[role='option'][data-kind='name']", text: "Kaveri Bank")
      expect(page).to have_css("[role='option'][data-kind='run'] .suggest-token")
      input.send_keys(:down)
      expect(page).to be_axe_clean
    end
  end
end
