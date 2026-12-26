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

RSpec.describe "Ranges that share their cells" do
  def cell(row, column) = Furud::Reference.new(row: row, column: column)

  # What the formulas of column B give when each is the only one of a new engine.
  def expect_same_alone(engine, formulas, inputs)
    aggregate_failures do
      formulas.each do |row, formula|
        alone = Furud::Engine.new
        inputs.each { |line, input| alone.set(cell(line, 1), input) }
        alone.set(cell(row, 2), formula)
        expect(engine.value(cell(row, 2))).to eq(alone.value(cell(row, 2))), "#{formula} gave #{engine.value(cell(row, 2)).inspect}"
      end
    end
  end

  %w[SUM AVERAGE COUNT MAX MEDIAN STDEV.S AND COUNTA MAXA].each do |name|
    it "keeps #{name} of growing and equal ranges right after edits" do
      inputs = { 1 => 0.1, 2 => 0.2, 3 => "text", 4 => 0.3, 5 => 1e15, 6 => true, 7 => -1e15, 8 => nil, 9 => 0.7, 10 => "=1/0", 11 => 5 }
      formulas = (1..11).to_h { |row| [row, "=#{name}(A$1:A#{row})"] }.merge(12 => "=#{name}(A1:A9)", 13 => "=#{name}(A1:A9)")
      engine = Furud::Engine.new
      inputs.each { |row, input| engine.set(cell(row, 1), input) }
      formulas.each { |row, formula| engine.set(cell(row, 2), formula) }
      expect_same_alone(engine, formulas, inputs)

      changed = inputs.merge(2 => "=1/0", 10 => 4)
      [2, 10].each { |row| engine.set(cell(row, 1), changed[row]) }
      expect_same_alone(engine, formulas, changed)
    end
  end

  it "sees what a formula further down spills into the rows already read" do
    engine = Furud::Engine.new
    engine.set(cell(1, 1), 1)
    engine.set(cell(1, 2), "=SUM(A$1:C2)")
    engine.set(cell(2, 2), "=SUM(A$1:A3)")
    engine.set(cell(3, 1), "=SEQUENCE(1,1,5)")
    engine.set(cell(1, 3), "=SEQUENCE(4,1,A3)")
    expect([engine.value(cell(2, 2)), engine.value(cell(4, 3))]).to eq([6, 8])
  end

  it "reads a loop that did not settle as an error" do
    engine = Furud::Engine.new(iterative: true, max_iterations: 5)
    engine.set(cell(1, 1), 1)
    engine.set(cell(2, 1), "=SUM(A1:A2)+1")
    engine.set(cell(3, 2), "=SUM(A1:A2)")
    expect(engine.value(cell(3, 2)).to_s).to eq(engine.value(cell(2, 1)).to_s)
  end

  it "survives the deletion of a counted range" do
    engine = Furud::Engine.new
    engine.set(cell(1, 3), "=COUNTBLANK(A1:A5)")
    expect(engine.value(cell(1, 3))).to eq(5)
    engine.delete_columns(nil, 1)
    expect(engine.value(cell(1, 2)).to_s).to eq("#REF!")
  end
end
