# frozen_string_literal: true

RSpec.describe Furud::Formula do
  def ref(row, column, **rest) = Furud::Reference.new(row: row, column: column, **rest)
  def node(type, value = nil, *children) = Furud::Node.new(type: type, value: value, children: children)
  def rendered(source, origin: nil) = described_class.render(described_class.parse(source, origin: origin), origin: origin)
  def adjusted(source, type, at, count = 1, **rest) = described_class.render(described_class.adjust(described_class.parse(source), { type: type, at: at, count: count, **rest }))

  # A random formula as the parser would build it.
  def tree(random, depth, reference: false)
    cell = -> { ref(random.rand(1..99), random.rand(1..99), absolute_row: random.rand < 0.3, absolute_column: random.rand < 0.3, sheet: [nil, "Other", "It's"].sample(random: random)) }
    pick = lambda do
      found = cell.call
      node(found.sheet ? :qualified_reference : :reference, found)
    end
    area = -> { cell.call.then { |first| node(:range, nil, node(first.sheet ? :qualified_reference : :reference, first), node(:reference, cell.call.with(sheet: first.sheet))) } }
    return [pick, area, -> { node(:name, "total") }, -> { node(:intersection, nil, area.call, pick.call) }, -> { node(:union, nil, pick.call, area.call, pick.call) }, -> { node(:span, nil, pick.call, node(:call, "INDEX", area.call, node(:literal, 2))) }].sample(random: random).call if reference
    if depth.zero?
      return [-> { node(:literal, random.rand(100)) }, -> { node(:literal, 0.5) }, -> { node(:literal, "a\"b") }, -> { node(:literal, true) }, -> { node(:error, Furud::ErrorValue.new(code: :na)) }, -> { tree(random, 0, reference: true) }].sample(random: random).call
    end

    child = -> { tree(random, depth - 1) }
    [
      -> { node(:binary, %w[= <> < > <= >= & + - * / ^].sample(random: random), child.call, child.call) }, -> { node(:binary, %w[- ^ &].sample(random: random), child.call, child.call) }, -> { node(:unary, %w[+ -].sample(random: random), child.call) }, -> { node(:postfix, "%", child.call) },
      -> { node(:call, "SUM", *Array.new(random.rand(4)) { child.call }) }, -> { node(:call, "IF", child.call, node(:literal), child.call) }, -> { node(:call, "SINGLE", tree(random, 0, reference: true)) }, -> { node(:call, "ANCHORARRAY", pick.call) },
      -> { node(:array, nil, *Array.new(2) { node(:row, nil, child.call, child.call) }) }, -> { node(:invoke, nil, node(:call, "LAMBDA", node(:name, "x"), node(:optional, "y"), child.call), child.call) }
    ].sample(random: random).call
  end

  it "reads back every formula that it writes" do
    random = Random.new(1)
    aggregate_failures do
      600.times do
        written = tree(random, random.rand(4))
        source = described_class.render(written)
        expect(described_class.parse(source)).to eq(written), source
      end
    end
  end

  it "writes only the parentheses that change the result" do
    {
      "=(1+2)*3" => "=(1+2)*3", "=1+(2*3)" => "=1+2*3", "=(1-2)-3" => "=1-2-3", "=1-(2-3)" => "=1-(2-3)", "=2^(3^2)" => "=2^(3^2)", "=(2^3)^2" => "=2^3^2", "=(-2)^2" => "=-2^2", "=-(2^2)" => "=-(2^2)", "=(1%)%" => "=1%%", "=(1+2)%" => "=(1+2)%", "=(-1)%" => "=(-1)%",
      "=(1=2)=3" => "=1=2=3", "=1=(2=3)" => "=1=(2=3)", "=-(-1)" => "=--1", "=1&(2+3)" => "=1&2+3", "=(1&2)+3" => "=(1&2)+3", "=(((A1)))" => "=A1", "=(1*2)/3" => "=1*2/3", "=1*(2/3)" => "=1*(2/3)", "=@(A1:B2)" => "=@A1:B2", "=@(A1:B2 B1:C2)" => "=@(A1:B2 B1:C2)", " = 1 + 2 " => "=1+2", "1+2" => "=1+2"
    }.each { |source, text| expect(rendered(source)).to eq(text), source }
  end

  it "writes names, texts, and sheets as Excel reads them" do
    {
      "=\"a\"\"b\"&\"\"" => "=\"a\"\"b\"&\"\"", "={1,-2;\"x\",true}" => "={1,-2;\"x\",TRUE}", "=#n/a+#NULL!" => "=#N/A+#NULL!", "=_xlfn.LAMBDA(_xlpm.x,_xlop.y,1)(2)" => "=LAMBDA(_xlpm.x,[_xlpm.y],1)(2)", "=sum( 1 , 2 )" => "=SUM(1,2)", "=Tax\\Rate_1.é" => "=Tax\\Rate_1.é",
      "='It''s'!A1" => "='It''s'!A1", "=Sales!A1" => "=Sales!A1", "=売上!A1" => "='売上'!A1", "='2024'!A1" => "='2024'!A1", "='a b'!A:B" => "='a b'!A:B", "='a b'!$2:3" => "='a b'!$2:3", "=Q1!A1" => "='Q1'!A1", "=q1!A1" => "='q1'!A1", "='R1C1'!A1" => "='R1C1'!A1", "=RC!A1" => "='RC'!A1", "=R!A1" => "='R'!A1", "=c!A1" => "='c'!A1",
      "=Cost!A1" => "=Cost!A1", "=AAAA1!A1" => "=AAAA1!A1", "=_x.1!A1" => "=_x.1!A1", "=A1#" => "=A1#", "='a b'!A1#" => "='a b'!A1#", "=total#" => "=total#", "=ANCHORARRAY(1)" => "=ANCHORARRAY(1)", "=SINGLE(1,2)" => "=SINGLE(1,2)", "=LAMBDA([ a ],a)" => "=LAMBDA([a],a)", "=f()" => "=F()"
    }.each { |source, text| expect(rendered(source)).to eq(text), source }
  end

  it "reads both notations from the cell that holds the formula" do
    origin = ref(10, 5, sheet: "Main")
    {
      "=RC" => "=RC", "=R[-1]C[1]" => "=F9", "=R3C[2]" => "=G$3", "=R[2]C4" => "=$D12", "=r3c4" => "=$D$3", "=R[0]C[0]" => "=E10", "=Main!A1" => "=Main!A1", "=Main!A:A" => "=Main!A:A", "=Other!RC[1]" => "=Other!F10", "=a1" => "=A1", "=$xfd$1048576" => "=$XFD$1048576"
    }.each { |source, text| expect(rendered(source, origin: origin)).to eq(text == "=RC" ? "=E10" : text), source }
    expect(described_class.render(described_class.parse("=Main!A1", origin: origin), origin: nil)).to eq("=Main!A1")
    expect(described_class.render(described_class.parse("=A1", origin: origin), origin: ref(1, 1, sheet: "Else"))).to eq("=Main!A1")
    [{ sheet: "Main", row: 10, column: 5 }, { "sheet" => "Main", "row" => 10, "column" => 5 }].each { |hash| expect(rendered("=R[1]C", origin: hash)).to eq("=E11") }
    expect(described_class.coerce_reference({ "row" => 2, "absolute_row" => true, absolute_column: true })).to eq(ref(2, 1, absolute_row: true, absolute_column: true))
    expect { described_class.parse("=A1", origin: "A1") }.to raise_error(ArgumentError, /origin/)
  end

  it "says where a formula is wrong" do
    {
      "=" => "formula is empty", "  " => "formula is empty", "=1+\"ab" => "unterminated string at 2", "=\"a\"\"" => "unterminated string at 0", "=1+1e999" => "number out of range at 2", "=1 2" => "unexpected token 2 at 2", "=1+" => "expected a value at 2", "=(1" => "expected rparen, got eof at 2", "=SUM(1 2)" => "expected rparen, got number at 6",
      "=1+!" => "unexpected character \"!\" at 2", "=ABC:XYZ" => "cell reference outside A1:XFD1048576: XYZ$1", "=A1048577" => "cell reference outside A1:XFD1048576: A1048577", "=XFE1" => "cell reference outside A1:XFD1048576: XFE1", "=A0" => "cell reference outside A1:XFD1048576: A0", "=R0C1" => "cell reference outside A1:XFD1048576: R0C1",
      "=RC[-1]" => "cell reference outside A1:XFD1048576: RC[-1]", "=R1C16385" => "cell reference outside A1:XFD1048576: R1C16385", "=R[1048576]C" => "cell reference outside A1:XFD1048576: R[1048576]C", "=Sheet!x" => "expected a cell reference after sheet name at 6", "=5#" => "expected a cell reference before # at 1", "=5:A1" => "range endpoint must be a cell reference at 1",
      "=A1:5" => "range endpoint must be a cell reference at 3", "=(A1,2)" => "expected a reference after 3", "=A1:B2 SUM(1)" => "expected a reference at 6", "={}" => "empty array", "={1;}" => "empty array", "={1,2;3}" => "array rows must have equal length", "={1 2}" => "expected array separator at 3", "={1,2" => "expected array separator at 4", "=[a]" => "expected a value at 0"
    }.each { |source, message| expect { described_class.parse(source) }.to raise_error(Furud::ParseError, message), source }
    expect { described_class.column_name(16_385) }.to raise_error(Furud::ParseError, "column outside A:XFD")
    expect([described_class.column_number("xfd"), described_class.column_number("XFE"), described_class.column_name(703)]).to eq([16_384, nil, "AAA"])
  end

  it "moves cells and ranges like the rows and columns that they name" do
    size = 14
    aggregate_failures do
      (1..6).to_a.product((1..6).to_a, (1..8).to_a, (1..4).to_a) do |first, last, at, count|
        low, high = [first, last].minmax
        inserted = (1..size).map { |line| line >= at ? line + count : line }
        kept = (1..size).to_a - (at...at + count).to_a
        deleted = (1..size).map { |line| kept.index(line)&.succ }
        { insert: inserted, delete: deleted }.each do |kind, places|
          found = places[low - 1..high - 1].compact
          ends = found.empty? ? nil : (first <= last ? found.minmax : found.minmax.reverse)
          expect(adjusted("=SUM(B#{first}:C#{last})", :"#{kind}_rows", at, count)).to eq(ends ? "=SUM(B#{ends[0]}:C#{ends[1]})" : "=SUM(#REF!)"), [kind, first, last, at, count].inspect
          names = ends&.map { |number| described_class.column_name(number) }
          expect(adjusted("=SUM(#{described_class.column_name(first)}$2:#{described_class.column_name(last)}$5)", :"#{kind}_columns", at, count)).to eq(ends ? "=SUM(#{names[0]}$2:#{names[1]}$5)" : "=SUM(#REF!)")
          expect(adjusted("=C$#{first}", :"#{kind}_rows", at, count)).to eq(places[first - 1] ? "=C$#{places[first - 1]}" : "=#REF!")
          expect(adjusted("=C$#{first}", :"#{kind}_columns", 9, count)).to eq("=C$#{first}")
        end
      end
    end
  end

  it "keeps formulas on other sheets and at the edges of a sheet" do
    {
      ["=A5+Other!A5+Other!A5:A6", :insert_rows, 2, 1, { sheet: "Other" }] => "=A5+Other!A6+Other!A6:A7", ["=Other!A5:A6", :insert_rows, 2, 1, { sheet: "Else" }] => "=Other!A5:A6", ["=Other!A5+A5", :delete_rows, 2, 1, {}] => "=Other!A4+A4", ["=Other!A5", :delete_rows, 5, 1, { sheet: "Other" }] => "=#REF!",
      ["=SUM(A:C)+A1", :insert_rows, 1, 2, {}] => "=SUM(A:C)+A3", ["=SUM(1:3)+A1", :insert_columns, 1, 2, {}] => "=SUM(1:3)+C1", ["=SUM(A:C)", :insert_columns, 2, 1, {}] => "=SUM(A:D)", ["=SUM(2:4)", :delete_rows, 3, 1, {}] => "=SUM(2:3)",
      ["=SUM(A1:A1048576)", :insert_rows, 5, 1, {}] => "=SUM(A1:A1048576)", ["=SUM(A1048570:A1048576)", :insert_rows, 5, 2, {}] => "=SUM(A1048572:A1048576)", ["=SUM(A1048570:A1048576)", :insert_rows, 5, 7, {}] => "=SUM(#REF!)", ["=SUM(A1:XFD1)", :insert_columns, 5, 1, {}] => "=SUM(A1:XFD1)",
      ["=A1048576", :insert_rows, 5, 1, {}] => "=#REF!", ["=XFD1", :insert_columns, 5, 1, {}] => "=#REF!", ["=XFD1", :insert_rows, 1, 1, {}] => "=XFD2"
    }.each { |(source, type, at, count, rest), text| expect(adjusted(source, type, at, count, **rest)).to eq(text), source }
    expect(described_class.render(described_class.adjust(described_class.parse("=A5"), { "type" => "insert_rows", "at" => 2 }))).to eq("=A6")
    expect(described_class.render(described_class.adjust(described_class.parse("=A5"), Furud::Adjustment.new(type: :insert_rows, at: 2, count: 3)))).to eq("=A8")

    engine = Furud::Engine.new
    engine.set(ref(1, 3), "=SUM(A1:A1048576)")
    engine.set(ref(7, 1), 4)
    engine.insert_rows(nil, 5)
    expect([engine.formula(ref(1, 3)), engine.value(ref(1, 3))]).to eq(["=SUM(A1:A1048576)", 4])
  end

  it "copies relative parts and keeps the rest" do
    copy = ->(source, from, to) { described_class.render(described_class.translate(described_class.parse(source, origin: from), from: from, to: to), origin: to) }
    expect(copy.call("=B2+$B2+B$2+$B$2+SUM(B2:$C$3)", ref(5, 5), ref(7, 6))).to eq("=C4+$B4+C$2+$B$2+SUM(C4:$C$3)")
    expect(copy.call("=XFD1", ref(1, 1), ref(1, 2))).to eq("=#REF!")
    expect(copy.call("=A1048576", ref(1, 1), ref(2, 1))).to eq("=#REF!")
    expect(copy.call("=A1", ref(1, 2), ref(1, 1))).to eq("=#REF!")
    expect(copy.call("=A:A+1:1", ref(1, 1), ref(3, 2))).to eq("=B:B+3:3")
    expect(copy.call("=A1+Main!A1", ref(1, 1, sheet: "Main"), ref(2, 1, sheet: "Other"))).to eq("=A2+Main!A2")
    expect(described_class.render(described_class.translate(described_class.parse("=A1"), from: { row: 1, column: 1 }, to: { row: 2, column: 3 }))).to eq("=C2")
  end

  it "lists the cells, areas, and names that a formula uses" do
    found = described_class.references(described_class.parse("=A1+SUM(Other!B2:A1,A1)+(C3,D4)"))
    expect(found).to eq([ref(1, 1), Furud::Area.new(sheet: "Other", top: 1, left: 1, bottom: 2, right: 2), ref(3, 3), ref(4, 4)])
    { "=x+LET(x,y,z,x+w,x+z)" => %w[x y w], "=LET(a,a,A+b)" => %w[a b], "=LAMBDA(x,[y],x+Y+z)(x)" => %w[z x], "=LAMBDA(1)" => [], "=SUM(rate,LAMBDA(rate,rate)(rate))" => %w[rate rate] }.each do |source, names|
      expect(described_class.free_names(described_class.parse(source))).to eq(names), source
    end
    types = []
    described_class.visit(described_class.parse("=1+A1%")) { |item| types << item.type }
    expect(types).to eq(%i[binary literal postfix reference])
  end
end
