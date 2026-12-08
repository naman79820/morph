module Charts
  # A rows x columns grid of cells, each coloured by which band its value
  # falls in (a six-step scale from one hue, light to dark), with the bands
  # spelled out in a numeric legend. The worst cells print their value, so
  # the most important reading needs neither colour nor hovering. Each cell
  # has a title with the exact figure.
  class Heatmap < Base
    Row = Data.define(:label, :cells)
    Cell = Data.define(:value, :title)

    # Band edges (the value's own unit, failure % by default): below 1,
    # 1 to 5, 5 to 10, 10 to 20, 20 to 30, 30 and above.
    BANDS = [ 1, 5, 10, 20, 30 ].freeze

    attr_reader :rows, :column_labels, :label, :bands, :unit

    # rows: [{ label:, cells: [{ value: num or nil, title: }] }]
    # column_labels: { index => "12" }
    def initialize(rows:, column_labels:, label:, bands: BANDS, unit: "%")
      @rows = rows.map { |r| Row.new(label: r[:label], cells: r[:cells].map { |c| Cell.new(**c) }) }
      @column_labels = column_labels
      @label = label
      @bands = bands
      @unit = unit
    end

    def columns = rows.first&.cells&.size.to_i

    # 0..5, or nil where there is no data (drawn as an empty cell).
    def level(value)
      return nil if value.nil?
      bands.count { |edge| value >= edge }
    end

    # Cells in the top two bands print their value.
    def labelled?(value) = !value.nil? && level(value) >= bands.size - 1

    def value_text(value) = value.round.to_s

    # The legend: [[level, "1–5"], ...] with the unit on the last.
    def legend
      edges = [ nil ] + bands + [ nil ]
      edges.each_cons(2).with_index.map do |(low, high), level|
        text = if low.nil? then "under #{high}"
        elsif high.nil? then "#{low}+"
        else "#{low}–#{high}"
        end
        [ level, text ]
      end
    end

    def column_percent(index) = 100.0 * (index + 0.5) / columns
  end
end
