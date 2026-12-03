module Charts
  # A rows x columns grid of cells shaded by value (0..max). Each cell has a
  # title so hovering (or a screen reader) gives the exact figure.
  class Heatmap < Base
    Row = Data.define(:label, :cells)
    Cell = Data.define(:value, :title)

    attr_reader :rows, :column_labels, :label, :tone, :max

    # rows: [{ label:, cells: [{ value: num or nil, title: }] }]
    # column_labels: { index => "12" }
    def initialize(rows:, column_labels:, label:, max: nil, tone: :danger)
      @rows = rows.map { |r| Row.new(label: r[:label], cells: r[:cells].map { |c| Cell.new(**c) }) }
      @column_labels = column_labels
      @label = label
      @tone = check_tone!(tone)
      @max = max || @rows.flat_map { |r| r.cells.filter_map(&:value) }.max.to_f
    end

    def columns = rows.first&.cells&.size.to_i

    # Fill opacity: a faint floor so empty-but-measured cells read as "0",
    # rising to full colour at max. nil (no data) is not drawn.
    def opacity(value)
      return nil if value.nil?
      return 0.06 if max.zero?
      (0.06 + (0.94 * (value / max).clamp(0, 1))).round(3)
    end

    def column_percent(index) = 100.0 * (index + 0.5) / columns
  end
end
