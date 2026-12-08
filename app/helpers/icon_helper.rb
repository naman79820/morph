# Inline SVG icons: Phosphor, regular weight (MIT licence, vendored in
# app/assets/icons), and library.svg (a stack of cards) and push-pin.svg,
# drawn for this project in the same style. Inlined so an icon takes the colour of the text around
# it and needs no request of its own. Every icon is decorative: the control
# it sits in always carries a text name.
module IconHelper
  ICONS = Rails.root.join("app/assets/icons").glob("*.svg").to_h { |file| [ file.basename(".svg").to_s, file.read ] }.freeze

  def icon(name, size: 18)
    attributes = %(<svg class="icon" width="#{size.to_i}" height="#{size.to_i}" aria-hidden="true" focusable="false" )
    ICONS.fetch(name.to_s).sub("<svg ", attributes).html_safe # rubocop:disable Rails/OutputSafety -- static files from this repository
  end

  # The chip in a card's header: the time range its figures cover.
  RANGE_LABELS = { today: "Today", yesterday: "Yesterday", last_hour: "Last hour", last_7d: "Last 7 days", custom: "Custom range" }.freeze

  def range_label(context) = RANGE_LABELS.fetch(context.preset, "Today")
end
