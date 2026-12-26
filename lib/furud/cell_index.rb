# frozen_string_literal: true

module Furud
  # References by sheet, row, and column, so reading an area costs its populated
  # cells rather than every cell in the workbook.
  class CellIndex
    def initialize
      @sheets = {}
      # How many cells each column of a sheet has, to pass over empty columns without a look at the rows.
      @columns = Hash.new { |columns, sheet| columns[sheet] = Hash.new(0) }
    end

    def add(reference)
      cells = (@sheets[reference.sheet] ||= {})[reference.row] ||= {}
      @columns[reference.sheet][reference.column] += 1 unless cells.key?(reference.column)
      cells[reference.column] = reference
    end

    def delete(reference)
      rows = @sheets[reference.sheet]
      cells = rows && rows[reference.row] or return
      return unless cells.delete(reference.column)

      columns = @columns[reference.sheet]
      columns.delete(reference.column) if (columns[reference.column] -= 1).zero?
      rows.delete(reference.row) if cells.empty?
    end

    def each_in(area)
      sheets = area.sheet.nil? ? @sheets : @sheets.slice(area.sheet)
      sheets.each do |sheet, rows|
        next unless @columns[sheet].any? { |column, _| column.between?(area.left, area.right) }

        select(rows, area.top, area.bottom) do |cells|
          select(cells, area.left, area.right) { |reference| yield reference }
        end
      end
    end

    # The last populated row and column of the sheet.
    def extent(sheet)
      sheets = sheet.nil? ? @sheets.values : [@sheets[sheet]].compact
      [sheets.filter_map { |rows| rows.each_key.max }.max || 1,
       sheets.filter_map { |rows| rows.each_value.map { |cells| cells.each_key.max }.max }.max || 1]
    end

    private

    def select(entries, first, last)
      if last - first < entries.length
        first.upto(last) { |key| (entry = entries[key]) && yield(entry) }
      else
        entries.each { |key, entry| yield entry if key >= first && key <= last }
      end
    end
  end

  # Finds the areas that contain a cell. Small areas are filed under each grid
  # tile they touch; the few areas too large for that are scanned. Those over
  # the same columns stay together, so that other columns can skip them at once.
  class AreaIndex
    TILE_ROWS = 64
    TILE_COLUMNS = 16
    MAX_TILES = 64

    def initialize
      @owners = {}
      @tiles = {}
      @large = {}
    end

    def add(area, owner)
      owners = @owners[area]
      unless owners
        owners = @owners[area] = {}
        buckets(area).each { |bucket| (bucket[area.left..area.right] ||= {})[area] = owners }
      end
      owners[owner] = true
    end

    def delete(area, owner)
      owners = @owners[area] or return
      owners.delete(owner)
      return unless owners.empty?

      @owners.delete(area)
      columns = area.left..area.right
      buckets(area).each do |bucket|
        bucket[columns].delete(area)
        bucket.delete(columns) if bucket[columns].empty?
      end
    end

    def clear
      [@owners, @tiles, @large].each(&:clear)
    end

    def shared?(area) = (@owners[area]&.length || 0) > 1

    # Yields each area containing the reference with its owners.
    def each_containing(reference)
      return if @owners.empty?

      [reference.sheet, nil].uniq.each do |sheet|
        [@large[sheet], @tiles[[sheet, reference.row / TILE_ROWS, reference.column / TILE_COLUMNS]]].each do |bucket|
          bucket&.each do |columns, areas|
            next unless columns.cover?(reference.column)

            areas.each { |area, owners| yield area, owners.each_key if area.include?(reference) }
          end
        end
      end
    end

    private

    def buckets(area)
      rows = (area.top / TILE_ROWS)..(area.bottom / TILE_ROWS)
      columns = (area.left / TILE_COLUMNS)..(area.right / TILE_COLUMNS)
      return [@large[area.sheet] ||= {}] if rows.size * columns.size > MAX_TILES

      rows.flat_map { |row| columns.map { |column| @tiles[[area.sheet, row, column]] ||= {} } }
    end
  end
end
