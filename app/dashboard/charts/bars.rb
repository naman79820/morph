module Charts
  # Bars in two orientations:
  #   horizontal: ranked rows with a label, a bar and a value
  #   vertical:   time columns, optionally stacked by segment
  class Bars < Base
    Item = Data.define(:label, :value, :display, :tone, :note)
    Column = Data.define(:label, :segments)

    attr_reader :orientation, :label, :x_labels, :legend

    # Horizontal: items: [{ label:, value:, display:, tone:, note: }]
    # Vertical:   columns: [{ label:, segments: [{ value:, tone: }] }],
    #             x_labels: { index => "10:00" }, legend: { "Failed" => :danger }
    def initialize(label:, items: nil, columns: nil, x_labels: {}, legend: {}, max: nil)
      @label = label
      @x_labels = x_labels
      @legend = legend.transform_values { |tone| check_tone!(tone) }
      if items
        @orientation = :horizontal
        @items = items.map do |i|
          Item.new(label: i[:label], value: i[:value], display: i[:display] || i[:value].to_s,
                   tone: check_tone!(i.fetch(:tone, :accent)), note: i[:note])
        end
        @max = max || @items.map(&:value).max
      else
        @orientation = :vertical
        @columns = columns.map do |c|
          Column.new(label: c[:label], segments: c[:segments].map { |s| s.merge(tone: check_tone!(s[:tone])) })
        end
        @max = max || nice_ceiling(@columns.map { |c| c.segments.sum { |s| s[:value] } }.max)
      end
    end

    attr_reader :items, :columns, :max

    # Bar length as a percentage of the largest value.
    def percent(value) = max.to_f.positive? ? (100.0 * value / max).clamp(0, 100) : 0

    # Stacked rectangles for column i: [{ x:, y:, width:, height:, tone: }]
    # in a 100x100 box, bottom-up.
    def stack(index)
      column = columns[index]
      width = 100.0 / columns.size
      base = 100.0
      column.segments.filter_map do |segment|
        next if segment[:value].zero?
        height = 100.0 * segment[:value] / max
        base -= height
        { x: fmt((index * width) + (width * 0.12)), y: fmt(base), width: fmt(width * 0.76),
          height: fmt(height), tone: segment[:tone] }
      end
    end

    def x_percent(index) = 100.0 * (index + 0.5) / columns.size
  end
end
