# frozen_string_literal: true

module Furud
  # Finds the cells of an array that may match a value without reading all of them, as when
  # every row of a table looks something up in the same range. The caller still compares them.
  class LookupIndex
    # One search reads the cells faster than it builds an index.
    MIN_SEARCHES = 3
    MIN_CELLS = 32
    # A little more than Functions.compare_numbers tolerates.
    TOLERANCE = 4e-15

    def initialize(cells)
      @cells = cells
      @searches = 0
    end

    def worthwhile?
      @cells.length >= MIN_CELLS && (@searches += 1) >= MIN_SEARCHES
    end

    # Ascending positions of the text in any case.
    def text(value)
      @texts ||= @cells.each_with_index.with_object({}) { |(cell, index), texts| (texts[fold(cell)] ||= []) << index if cell.is_a?(String) }
      @texts.fetch(fold(value), [])
    end

    # Ascending positions of cells with about this number, and of text that reads as one if asked.
    def number(value, text: false)
      positions, sorted = (@numbers ||= {})[text] ||= index_numbers(text)
      value = value.to_f
      margin = value.abs * TOLERANCE
      first = sorted.bsearch_index { |number| number >= value - margin } or return []
      found = sorted[first..].take_while { |number| number <= value + margin }
      found.length == 1 ? positions[found.first] : found.flat_map { |number| positions[number] }.sort
    end

    # The last position whose value of this kind is not above another one, or nil. Yields values
    # for the comparison. Returns false if the values do not ascend.
    def last_up_to(kind)
      positions, values, ascending = (@ordered ||= {})[kind] ||= order(kind)
      return false unless ascending

      after = values.bsearch_index { |value| !yield(value) } || values.length
      after.zero? ? nil : positions[after - 1]
    end

    private

    def fold(text) = text.valid_encoding? ? text.downcase(:fold) : text

    def index_numbers(text)
      positions = {}
      @cells.each_with_index do |cell, index|
        number = Functions.numeric?(cell) ? Functions.number!(cell) : (Functions.numeric_text(cell) if text && cell.is_a?(String) && cell.valid_encoding?)
        (positions[number.to_f] ||= []) << index if number
      end
      [positions, positions.keys.sort]
    end

    def order(kind)
      positions = @cells.each_index.select { |index| !@cells[index].nil? && Functions.kind(@cells[index]) == kind }
      values = @cells.values_at(*positions)
      keys = kind == 1 ? values.map(&:downcase) : values.map { |value| Functions.number!(value) }
      [positions, values, keys.each_cons(2).all? { |left, right| (left <=> right) <= 0 }]
    rescue ArgumentError # Text of a broken encoding has no order.
      [positions, values, false]
    end
  end
  private_constant :LookupIndex
end
