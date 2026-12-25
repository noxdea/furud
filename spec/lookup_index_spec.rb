# frozen_string_literal: true

# The first searches of a range read its cells and later ones use an index, so every search is repeated.
RSpec.describe "Repeated searches of one range" do
  let(:functions) { Furud::Functions.standard }

  def column(values) = Furud::ArrayValue.new(rows: values.map { |value| [value] })

  def repeated(name, *arguments)
    results = Array.new(5) { functions.call(name, *arguments) }
    expect(results.uniq.length).to eq(1), "#{name} gave #{results.inspect}"
    results.first.is_a?(Furud::ErrorValue) ? results.first.to_s : results.first
  end

  it "finds text in any case, numbers within the tolerance, and wildcards" do
    cells = column([*1..40, "Straße", "a1", "A1", 0.1 + 0.2, "7", "a*", nil, true])
    expect(repeated("MATCH", "A1", cells, 0)).to eq(42)
    expect(repeated("XMATCH", "A1", cells, 0, -1)).to eq(43)
    expect(repeated("MATCH", 0.3, cells, 0)).to eq(44)
    expect(repeated("MATCH", "7", cells, 0)).to eq(45)
    expect(repeated("MATCH", "s*", cells, 0)).to eq(41)
    expect(repeated("MATCH", "a~*", cells, 0)).to eq(46)
    expect(repeated("MATCH", "absent", cells, 0)).to eq("#N/A")
    expect(repeated("COUNTIF", cells, 7)).to eq(2)
    expect(repeated("COUNTIF", cells, "=a1")).to eq(2)
    expect(repeated("COUNTIF", cells, "<>a1")).to eq(46)
    expect(repeated("COUNTIF", cells, true)).to eq(1)
  end

  it "finds the last value up to another one, sorted or not" do
    sorted = column(["head", *(1..40).map { |value| value * 10 }, nil])
    expect(repeated("MATCH", 155, sorted, 1)).to eq(16)
    expect(repeated("MATCH", 5, sorted, 1)).to eq("#N/A")
    expect(repeated("LOOKUP", 9999, sorted)).to eq(400)
    expect(repeated("MATCH", 25, column([*1..40, 3, 50]), 1)).to eq(41)
  end

  it "sees edits of the range" do
    engine = Furud::Engine.new
    cell = ->(row, column) { Furud::Reference.new(row: row, column: column) }
    (1..40).each do |row|
      engine.set(cell[row, 1], row)
      engine.set(cell[row, 2], "=MATCH(#{row},A$1:A$40,0)")
    end
    expect(engine.value(cell[40, 2])).to eq(40)
    engine.set(cell[3, 1], 40)
    expect(engine.value(cell[40, 2])).to eq(3)
    expect(engine.value(cell[3, 2]).to_s).to eq("#N/A")
  end
end
