# frozen_string_literal: true

# Expected values come from the Excel function reference unless a label says otherwise.
RSpec.describe "spreadsheet compatibility" do
  def address(name)
    column, row = name.match(/\A([A-Z]+)(\d+)\z/).captures
    Furud::Reference.new(row: Integer(row), column: Furud::Formula.column_number(column))
  end

  def engine_with(cells, options = {})
    engine = Furud::Engine.new(nil, **options)
    cells.each { |name, input| engine.set(address(name), input) }
    engine
  end

  def evaluate(formula, cells = {})
    engine = engine_with(cells)
    engine.set(address("Z99"), formula)
    result = engine.value(address("Z99"))
    result.is_a?(Furud::ErrorValue) ? result.to_s : result
  end

  def self.evaluates(description, cases)
    it description do
      aggregate_failures do
        cases.each do |formula, (expected, cells)|
          actual = evaluate(formula, cells || {})
          matcher = expected.is_a?(Float) ? be_within([expected.abs * 1e-6, 1e-12].max).of(expected) : eq(expected)
          expect(actual).to matcher, "#{formula} gave #{actual.inspect}, expected #{expected.inspect}"
        end
      end
    end
  end

  describe "LET and LAMBDA" do
    grid = { "A1" => 1, "B1" => 2, "C1" => 3, "A2" => 4, "B2" => 5, "C2" => 6 }
    evaluates "names, functions, and the functions that take them", {
      "=LET(x,5,SUM(x,1))" => [6], "=LET(x,2,y,x*3,x+y)" => [8], "=LET(x,1,LET(x,x+1,x*10)+x)" => [21], "=LET(x,1/0,7)" => [7], "=LET(x,1/0,x)" => ["#DIV/0!"],
      "=_xlfn.LET(_xlpm.x,5,_xlpm.x*2)" => [10], "=LET(x,A1:C2,ROWS(x)&COLUMNS(x)&SUM(x))" => ["2321", grid], "=LET(x,B2,ROW(x))" => [2, grid],
      "=LET(name,\"Fred\",sales,FILTER(B1:B3,A1:A3=name),SUM(sales))" => [40, { "A1" => "Fred", "A2" => "Amy", "A3" => "Fred", "B1" => 10, "B2" => 20, "B3" => 30 }],
      "=LET(x,1)" => ["#VALUE!"], "=LET(x,1,y,2)" => ["#VALUE!"], "=LET(1,2,3)" => ["#VALUE!"], "=LET(x,1,y)" => ["#NAME?"], "=LET(x,5,INDIRECT(\"x\"))" => ["#NAME?"],
      "=LAMBDA(x,y,x+y)(1,2)" => [3], "=LAMBDA(7)()" => [7], "=LET(add,LAMBDA(x,LAMBDA(y,x+y)),add(1)(2))" => [3],
      "=LET(k,10,scale,LAMBDA(x,x*k),k,1,scale(2)+scale(3))" => [50], "=LET(sum,1,SUM(sum,2))" => [3],
      "=LAMBDA(x,x)" => ["#CALC!"], "=LAMBDA(x,x)+1" => ["#VALUE!"], "=LAMBDA(x,x)&1" => ["#VALUE!"], "=LAMBDA(x,x)(1,2)" => ["#VALUE!"], "=SUM(1)(2)" => ["#VALUE!"],
      "=SUM(MAP(A1:C2,LAMBDA(a,IF(a>4,a*a,a))))" => [71, grid], "=TEXTJOIN(\",\",FALSE,MAP(A1:C2,LAMBDA(a,IF(a>4,a*a,a))))" => ["1,2,3,4,25,36", grid],
      "=SUM(MAP(A1:C1,A2:C2,LAMBDA(a,b,a*b)))" => [32, grid], "=MAP(A1:C1,A1:A2,LAMBDA(a,b,a*b))" => ["#VALUE!", grid], "=MAP(A1:B1,LAMBDA(a,A1:C2))" => ["#CALC!", grid],
      "=REDUCE(,A1:C2,LAMBDA(a,b,a+b^2))" => [91, grid], "=REDUCE(0,A1:C2,LAMBDA(a,b,a+b^2))" => [91, grid], "=REDUCE(,{3,4},LAMBDA(a,b,a*10+b))" => [34],
      "=ROWS(REDUCE(A1:C1,{1,2},LAMBDA(a,b,VSTACK(a,a))))" => [4, grid],
      "=TEXTJOIN(\",\",FALSE,SCAN(1,A1:C2,LAMBDA(a,b,a*b)))" => ["1,2,6,24,120,720", grid], "=TEXTJOIN(\",\",FALSE,SCAN(\"\",{\"a\",\"b\",\"c\"},LAMBDA(a,b,a&b)))" => ["a,ab,abc"],
      "=TEXTJOIN(\",\",FALSE,SCAN(,{1,2;3,4},LAMBDA(a,b,a+b)))" => ["1,3,6,10"],
      "=TEXTJOIN(\",\",FALSE,BYROW(A1:C2,LAMBDA(r,MAX(r))))" => ["3,6", grid], "=ROWS(BYROW(A1:C2,LAMBDA(r,MAX(r))))" => [2, grid],
      "=TEXTJOIN(\",\",FALSE,BYCOL(A1:C2,LAMBDA(c,SUM(c))))" => ["5,7,9", grid], "=COLUMNS(BYCOL(A1:C2,LAMBDA(c,SUM(c))))" => [3, grid],
      "=TEXTJOIN(\",\",FALSE,BYROW(A1:C2,SUM))" => ["6,15", grid], "=TEXTJOIN(\",\",FALSE,BYCOL(A1:C2,_xleta.MAX))" => ["4,5,6", grid], "=REDUCE(\"x\",A1:C2,SUM)" => [21, grid],
      "=TEXTJOIN(\",\",FALSE,MAP(A1:C1,A2:C2,power))" => ["1,32,729", grid], "=LET(max,LAMBDA(x,7),SUM(BYROW(A1:C2,max)))" => [14, grid], "=BYROW(A1:C2,UNKNOWN)" => ["#NAME?", grid], "=SUM" => ["#NAME?"],
      "=TEXTJOIN(\",\",FALSE,MAKEARRAY(2,3,LAMBDA(r,c,r*c)))" => ["1,2,3,2,4,6"], "=MAKEARRAY(0,3,LAMBDA(r,c,r))" => ["#NUM!"]
    }

    it "stops a function that calls itself or works without limit" do
      expect(evaluate("=LET(f,LAMBDA(f,f(f)),f(f))")).to eq("#NUM!")
      expect(evaluate("=IFERROR(LAMBDA(f,f(f))(LAMBDA(f,f(f))),\"stopped\")")).to eq("stopped")
      expect(evaluate("=SUM(MAKEARRAY(1000,1000,LAMBDA(r,c,SUM(SEQUENCE(1000)*SEQUENCE(1,1000)))))")).to eq("#NUM!")
    end

    it "recalculates through names and keeps defined names apart from local ones" do
      engine = engine_with("A1" => 2, "B1" => "=LET(x,A1,f,LAMBDA(n,n*x),f(10))", "C1" => "=MAP(A1:A2,LAMBDA(x,x+1))")
      engine.define_name("n", address("B1"))
      expect(%w[B1 C1 C2].map { |name| engine.value(address(name)) }).to eq([20, 3, 1])
      engine.set(address("A1"), 3)
      expect(%w[B1 C1].map { |name| engine.value(address(name)) }).to eq([30, 4])
      expect(engine.precedents(address("B1"))).to eq([address("A1")])
      engine.insert_rows(nil, 1)
      expect(engine.formula(address("B2"))).to eq("=LET(x,A2,f,LAMBDA(n,n*x),F(10))")
      expect(engine.value(address("B2"))).to eq(30)
    end

    it "evaluates defined names that hold formulas and functions" do
      engine = engine_with("A1" => 100, "A2" => 0.5, "B1" => "=TAX(A1)", "B2" => "=total", "B3" => "=SUM(MAP(A1:A2,tax))",
        "B4" => "=ROWS(inputs)", "B5" => "=TOTAL(1)", "B6" => "=NOPE(1)", "B7" => "=tax")
      { "rate" => "=$A$2", "tax" => "=LAMBDA(x,x*(1+rate))", "total" => "=SUM(A1:A2)*2", "inputs" => "=A1:A2" }
        .each { |name, target| engine.define_name(name, target) }
      values = ->(row = 1) { (row..row + 6).map { |number| engine.value(address("B#{number}")) } }
      expect(values.call.map { |value| value.is_a?(Furud::ErrorValue) ? value.to_s : value })
        .to eq([150, 201, 150.75, 2, "#VALUE!", "#NAME?", "#CALC!"])
      expect(engine.precedents(address("B1"))).to contain_exactly(address("A1"), address("A2"))

      engine.set(address("A2"), 1)
      expect(values.call.first(3)).to eq([200, 202, 202])
      engine.insert_rows(nil, 1)
      engine.set(address("A3"), 2)
      expect(values.call(2).first(3)).to eq([300, 204, 306])
      engine.define_name("total", "=1+1")
      expect(engine.value(address("B3"))).to eq(2)
      expect { engine.define_name("total", "1") }.to raise_error(ArgumentError)
    end

    it "uses the sheet of the calling cell in a named formula" do
      cell = ->(sheet, column) { Furud::Reference.new(sheet: sheet, row: 1, column: column) }
      engine = Furud::Engine.new
      engine.define_name("double", "=A1*2")
      %w[one two].each_with_index do |sheet, index|
        engine.set(cell[sheet, 1], index + 1)
        engine.set(cell[sheet, 2], "=double")
      end
      expect(%w[one two].map { |sheet| engine.value(cell[sheet, 2]) }).to eq([2, 4])
    end

    it "lets a named function call itself up to a limit and stops names that depend on themselves" do
      engine = engine_with("B1" => "=FACT(5)", "B2" => "=COUNT_DOWN(150)", "B3" => "=COUNT_DOWN(5000)", "B4" => "=first", "B5" => "=SELF(1)")
      { "fact" => "=LAMBDA(n,IF(n<2,1,n*FACT(n-1)))", "count_down" => "=LAMBDA(n,IF(n=0,0,1+COUNT_DOWN(n-1)))",
        "first" => "=second+1", "second" => "=first+1", "self" => "=LAMBDA(n,n+B5)" }.each { |name, target| engine.define_name(name, target) }
      values = -> { (1..5).map { |row| engine.value(address("B#{row}")) }.map { |value| value.is_a?(Furud::ErrorValue) ? value.to_s : value } }
      expect(values.call).to eq([120, 150, "#NUM!", "#CYCLE!", "#CYCLE!"])
      engine.set(address("B1"), "=COUNT_DOWN(60)")
      expect(Fiber.new { values.call }.resume.first).to eq(60).or eq("#NUM!")
    end

    it "renders a function that is called where it is written" do
      source = "=LAMBDA(x,LAMBDA(y,x+y))(1)(A1:B2)"
      expect(Furud::Formula.render(Furud::Formula.parse(source))).to eq(source)
    end
  end

  describe "functions of real workbooks" do
    list = ->(formula) { "=TEXTJOIN(\",\",FALSE,#{formula})" }
    shape = ->(formula) { "=ROWS(#{formula})&\"x\"&COLUMNS(#{formula})" }
    grid = { "A1" => 1, "B1" => 2, "C1" => 3, "A2" => 4, "B2" => 5, "C2" => 6 }

    evaluates "splits text and reshapes arrays", {
      list["TEXTSPLIT(\"To be or not\",\" \")"] => ["To,be,or,not"], list["IFNA(TEXTSPLIT(\"1,2;3\",\",\",\";\"),\"-\")"] => ["1,2,3,-"], shape["TEXTSPLIT(\"1,2;3\",\",\",\";\")"] => ["2x2"],
      list["TEXTSPLIT(\"1,2;3\",\",\",\";\",FALSE,0,\"none\")"] => ["1,2,3,none"], shape["TEXTSPLIT(\"a;b\",,\";\")"] => ["2x1"], list["TEXTSPLIT(\"a.b,c\",{\".\",\",\"})"] => ["a,b,c"],
      list["TEXTSPLIT(\"a,,b\",\",\")"] => ["a,,b"], list["TEXTSPLIT(\"a,,b\",\",\",,TRUE)"] => ["a,b"], list["TEXTSPLIT(\"1x2X3\",\"x\",,,1)"] => ["1,2,3"], "=TEXTSPLIT(\"a\",\"\")" => ["#VALUE!"],
      list["CHOOSECOLS(A1:C2,1,-1,1)"] => ["1,3,1,4,6,4", grid], list["CHOOSECOLS(A1:C2,{3,1})"] => ["3,1,6,4", grid], "=CHOOSECOLS(A1:C2,4)" => ["#VALUE!", grid], "=CHOOSECOLS(A1:C2,0)" => ["#VALUE!", grid],
      list["CHOOSEROWS(A1:C2,-1)"] => ["4,5,6", grid], shape["CHOOSEROWS(A1:C2,2,1,2)"] => ["3x3", grid],
      list["TOCOL(A1:C2)"] => ["1,2,3,4,5,6", grid], list["TOCOL(A1:C2,0,TRUE)"] => ["1,4,2,5,3,6", grid], shape["TOROW(A1:C2)"] => ["1x6", grid], list["TOROW(A1:C3,1)"] => ["1,2,3,4,5,6", grid],
      shape["TRIMRANGE(A1:F9)"] => ["2x3", grid], shape["TRIMRANGE(A1:F9,1,2)"] => ["9x3", grid], shape["TRIMRANGE(A1:F9,2,0)"] => ["2x6", grid], "=TRIMRANGE(E1:F9)" => ["#REF!", grid], "=TRIMRANGE(A1:F9,4)" => ["#VALUE!", grid],
      list["TOCOL({1,#N/A,3},3)"] => ["1,3"], "=TOCOL(A5:A6,1)" => ["#CALC!"],
      list["IFNA(WRAPROWS({1,2,3,4,5},2),0)"] => ["1,2,3,4,5,0"], list["WRAPROWS({1,2,3},2,\"x\")"] => ["1,2,3,x"], list["WRAPCOLS({1,2,3},2,\"x\")"] => ["1,3,2,x"], "=WRAPROWS({1,2;3,4},2)" => ["#VALUE!"], "=WRAPROWS({1,2},0)" => ["#NUM!"],
      list["EXPAND({1,2;3,4},3,3,\"-\")"] => ["1,2,-,3,4,-,-,-,-"], shape["EXPAND({1,2},,4)"] => ["1x4"], "=EXPAND({1,2;3,4},1,2)" => ["#VALUE!"], "=EXPAND(1,2000,2000)" => ["#NUM!"]
    }

    scores = { "A1" => 79, "A2" => 85, "A3" => 78, "A4" => 85, "A5" => 50, "A6" => 81, "A7" => 95, "A8" => 88, "A9" => 97 }
    broken = { "A1" => "=1/0", "A2" => 72, "A3" => 30, "A4" => "=SQRT(-1)", "A5" => 31, "A6" => 96, "B1" => 9 }
    evaluates "summarizes past errors and fits a line", {
      "=AGGREGATE(4,6,A1:A6)" => [96, broken], "=AGGREGATE(9,6,A1:A6)" => [229, broken], "=AGGREGATE(14,6,A1:A6,3)" => [31, broken], "=AGGREGATE(15,6,A1:A6,1)" => [30, broken], "=AGGREGATE(12,6,A1:A6)" => [51.5, broken],
      "=AGGREGATE(9,4,A1:A6)" => ["#DIV/0!", broken], "=AGGREGATE(15,6,A1:A6)" => ["#VALUE!", broken], "=AGGREGATE(15,6,ROW(1:3)/{0;1;1},1)" => [2], "=AGGREGATE(20,6,A1:A6)" => ["#VALUE!", broken], "=AGGREGATE(9,8,A1:A6)" => ["#VALUE!", broken],
      "=AGGREGATE(14,6,A2:A6/(A2:A6<90),1)" => [72, broken], "=AGGREGATE(B1,6,A1:A6)" => [229, broken], "=SUBTOTAL(B1,A2:A3)" => [102, broken], "=SUBTOTAL(12,A2:A3)" => ["#VALUE!", broken],
      list["FREQUENCY(A1:A9,{70,79,89})"] => ["1,2,4,2", scores], list["FREQUENCY(A1:A9,{89,70,70})"] => ["6,1,0,2", scores], shape["FREQUENCY(A1:A9,{70,79,89})"] => ["4x1", scores],
      "=FORECAST(30,{6,7,9,15,21},{20,28,31,38,40})" => [10.607253], "=FORECAST.LINEAR(30,{6,7,9,15,21},{20,28,31,38,40})" => [10.607253], "=RSQ({2,3,9,1,8,7,5},{6,5,11,7,5,4,4})" => [0.0579502]
    }

    evaluates "counts working days with any weekend", {
      "=NETWORKDAYS.INTL(DATE(2006,1,1),DATE(2006,1,31))" => [22], "=NETWORKDAYS.INTL(DATE(2006,2,28),DATE(2006,1,31))" => [-21],
      "=NETWORKDAYS.INTL(DATE(2006,1,1),DATE(2006,2,1),7,{\"2006/1/2\",\"2006/1/16\"})" => [22], "=NETWORKDAYS.INTL(DATE(2006,1,1),DATE(2006,2,1),\"0010001\",{\"2006/1/2\",\"2006/1/16\"})" => [20],
      "=NETWORKDAYS.INTL(DATE(2006,1,1),DATE(2006,2,1),\"1111111\")" => [0], "=NETWORKDAYS.INTL(1,2,8)" => ["#NUM!"], "=NETWORKDAYS.INTL(1,2,\"00\")" => ["#VALUE!"],
      "=WORKDAY.INTL(DATE(2012,1,1),30,0)" => ["#NUM!"], "=N(WORKDAY.INTL(DATE(2012,1,1),90,11))" => [41_013], "=TEXT(WORKDAY.INTL(DATE(2012,1,1),30,17),\"m/d/yyyy\")" => ["2/5/2012"],
      "=WORKDAY.INTL(1,1,\"1111111\")" => ["#VALUE!"]
    }

    cash = { "A1" => -10_000, "A2" => 2_750, "A3" => 4_250, "A4" => 3_250, "A5" => 2_750, "B1" => Date.new(2008, 1, 1), "B2" => Date.new(2008, 3, 1),
             "B3" => Date.new(2008, 10, 30), "B4" => Date.new(2009, 2, 15), "B5" => Date.new(2009, 4, 1) }
    evaluates "values dated cash flows and loan payments", {
      "=XNPV(0.09,A1:A5,B1:B5)" => [2_086.647602, cash], "=XIRR(A1:A5,B1:B5,0.1)" => [0.373362535, cash], "=XIRR(A1:A5,B1:B5)" => [0.373362535, cash], "=XIRR(A1:A5,B1:B5,-0.9)" => [0.373362535, cash],
      "=XIRR(A2:A5,B2:B5)" => ["#NUM!", cash], "=XNPV(0.09,A1:A5,B1:B4)" => ["#NUM!", cash], "=XNPV(0.09,A1:A2,{39448,39447})" => ["#NUM!", cash], "=XNPV(-1,A1:A5,B1:B5)" => ["#NUM!", cash],
      "=CUMIPMT(0.09/12,30*12,125000,13,24,0)" => [-11_135.23213], "=CUMIPMT(0.09/12,30*12,125000,1,1,0)" => [-937.5],
      "=CUMPRINC(0.09/12,30*12,125000,13,24,0)" => [-934.1071234], "=CUMPRINC(0.09/12,30*12,125000,1,1,0)" => [-68.27827118], "=CUMIPMT(0.01,12,1000,0,3,0)" => ["#NUM!"], "=CUMIPMT(0.01,1E9,1000,1,9E8,0)" => ["#NUM!"]
    }

    evaluates "reads and writes localized number text", {
      "=NUMBERVALUE(\"2.500,27\",\",\",\".\")" => [2_500.27], "=NUMBERVALUE(\"3.5%\")" => [0.035], "=NUMBERVALUE(\" 1 234 \")" => [1_234], "=NUMBERVALUE(\"\")" => [0], "=NUMBERVALUE(\"9%%\")" => [0.0009],
      "=NUMBERVALUE(\"1.2,3\")" => ["#VALUE!"], "=NUMBERVALUE(\"x\")" => ["#VALUE!"],
      "=FIXED(1234.567,1)" => ["1,234.6"], "=FIXED(1234.567,-1)" => ["1,230"], "=FIXED(-1234.567,-1,TRUE)" => ["-1230"], "=FIXED(44.332)" => ["44.33"],
      "=DOLLAR(1234.567,2)" => ["$1,234.57"], "=DOLLAR(1234.567,-2)" => ["$1,200"], "=DOLLAR(-1234.567,-2)" => ["($1,200)"], "=DOLLAR(-0.123,4)" => ["($0.1230)"], "=DOLLAR(99.888)" => ["$99.89"]
    }
  end

  describe "references" do
    it "reads and tracks cells through absolute references" do
      engine = engine_with("A1" => 1, "B1" => "=$A$1+1", "C1" => "=A$1+$A1", "D1" => "=$B$1*10")
      expect(%w[B1 C1 D1].map { |name| engine.value(address(name)) }).to eq([2, 2, 20])
      engine.set(address("A1"), 5)
      expect(%w[B1 C1 D1].map { |name| engine.value(address(name)) }).to eq([6, 10, 60])
      expect(engine.precedents(address("B1"))).to eq([address("A1")])
    end

    it "reads ranges from a Hash source" do
      engine = Furud::Engine.new({ ["Sales", 1, 1] => 12, Furud::Reference.new(sheet: "Sales", row: 2, column: 1) => 30 })
      totals = %w[=SUM(A1:A2) =SUM(A1:C9) =SUM(A:A)].each_with_index.map do |formula, index|
        total = Furud::Reference.new(sheet: "Sales", row: index + 1, column: 5)
        engine.set(total, formula)
        engine.value(total)
      end
      expect(totals).to eq([42, 42, 42])
    end

    it "evaluates whole columns and rows and keeps them through edits" do
      engine = engine_with("A1" => 1, "A900" => 2, "B1" => 10, "D1" => "=SUM(A:A)", "D2" => "=SUM($A:B)", "D3" => "=SUM(1:1)",
                           "D4" => "=VLOOKUP(2,A:B,1,FALSE)", "D5" => "=COUNTBLANK(A:A)", "D6" => "=ROWS(A:A)")
      expect((1..6).map { |row| engine.value(address("D#{row}")) }).to eq([3, 13, 14, 2, 1_048_574, 1_048_576])
      engine.set(address("A5000"), 4)
      expect(engine.value(address("D1"))).to eq(7)
      engine.insert_rows(nil, 1, 1)
      expect(engine.formula(address("D2"))).to eq("=SUM(A:A)")
      expect(engine.formula(address("D4"))).to eq("=SUM(2:2)")
      expect(engine.value(address("D2"))).to eq(7)
    end

    it "round-trips references that A1 and R1C1 notation both claim" do
      origin = address("C3")
      { "=RC5" => "=RC5", "=RC[2]" => "=E3", "=R1C2" => "=$B$1", "=SUM(A:$C)" => "=SUM(A:$C)", "=SUM(2:$3)" => "=SUM(2:$3)",
        "='My Sheet'!A:B" => "='My Sheet'!A:B", "=売上!A1" => "='売上'!A1", "=tax2024rate+Q1_sales" => "=tax2024rate+Q1_sales",
        "=010+A08" => "=10+A8", "=IF(A1,,2)" => "=IF(A1,,2)", "=_xlfn._xlws.SORT(A1:A2)" => "=SORT(A1:A2)" }.each do |source, rendered|
        expect(Furud::Formula.render(Furud::Formula.parse(source, origin: origin), origin: origin)).to eq(rendered)
      end
    end

    it "raises ParseError for malformed or unreasonably nested formulas" do
      ["=5:A1", "=SUM(1):A1", "=A:B2", "=1e999", "=Sheet!", "=#{"(" * 50_000}1"].each do |source|
        expect { Furud::Formula.parse(source) }.to raise_error(Furud::ParseError)
      end
    end

    it "takes a range up to the cell that a function gives" do
      engine = Furud::Engine.new
      10.times { |row| engine.set(address("A#{row + 1}"), row + 1) }
      { "=SUM(A2:INDEX(A:A,4))" => 9, "=SUM(INDEX(A1:A9,2):A4)" => 9, "=SUM(OFFSET(A1,1,0):INDIRECT(\"A4\"))" => 9,
        "=SUM(XLOOKUP(3,A1:A9,A1:A9):XLOOKUP(5,A1:A9,A1:A9))" => 12, "=SUM(A2:INDEX(A:A,4))%" => 0.09,
        "=SUM(A1:INDEX(A1:A3,4))" => Furud::ErrorValue.new(code: :ref),
        "=SUM(A1:INDIRECT(\"Other!A3\"))" => Furud::ErrorValue.new(code: :ref) }.each do |formula, expected|
        engine.set(address("C1"), formula)
        expect(engine.value(address("C1"))).to eq(expected), formula
        expect(Furud::Formula.render(Furud::Formula.parse(formula))).to eq(formula)
      end

      engine.set(address("C1"), "=SUM(A2:INDEX(A:A,B1))")
      engine.set(address("B1"), 3)
      expect(engine.value(address("C1"))).to eq(5)
      engine.set(address("A3"), 30)
      expect(engine.value(address("C1"))).to eq(32)
      engine.insert_rows(nil, 1)
      expect(engine.formula(address("C2"))).to eq("=SUM(A3:INDEX(A:A,B2))")

      ["=SUM(A5:INDEX(B:B,4))", "=OFFSET(A5,1,0)", "=CELL(\"contents\",A5)", "=ROW(A5)"].each.with_index(20) { |formula, row| engine.set(address("D#{row}"), formula) }
      engine.delete_rows(nil, 5)
      expect((19..22).map { |row| engine.value(address("D#{row}")) }).to all(eq(Furud::ErrorValue.new(code: :ref)))
    end

    it "joins, intersects, and narrows references" do
      engine = Furud::Engine.new
      (1..6).each { |row| engine.set(address("B#{row}"), row); engine.set(address("C#{row}"), row * 10) }
      engine.set(address("E1"), "=SEQUENCE(B4)")
      engine.define_name("total", Furud::Area.new(top: 1, left: 2, bottom: 6, right: 2))
      { "=SUM(E1#)" => 10, "=ROWS(E1#)" => 4, "=SUM(B1#)" => :ref, "=SUM(B1:B4 A2:C2)" => 2, "=SUM(total A2:C3)" => 5, "=SUM(B1:B2 C1:C2)" => :null,
        "=SUM((A1:B2,C1:C2))" => 33, "=LARGE((B1:B2,C1:C2),2)" => 10, "=RANK(B1,(B1,B3,B5))" => 3, "=AREAS((A1,B1:B2,C1))" => 3, "=(A1,B1)" => :value,
        "=@B1:B12" => 5, "=@A2:C2" => :value, "=@SEQUENCE(3)" => 1, "=SUM((B1:B4 A2:C2,C1))%" => 0.12 }.each do |formula, expected|
        engine.set(address("H5"), formula)
        expect(engine.value(address("H5"))).to eq(expected.is_a?(Symbol) ? Furud::ErrorValue.new(code: expected) : expected), formula
        expect(Furud::Formula.render(Furud::Formula.parse(formula))).to eq(formula)
      end

      engine.set(address("H5"), "=SUM(E1#)")
      engine.set(address("B4"), 5)
      expect(engine.value(address("H5"))).to eq(15)
      engine.set(address("E3"), 1)
      expect(engine.value(address("H5"))).to eq(Furud::ErrorValue.new(code: :spill))
      ["=A1 1", "=Sheet2!A1$B$1", "=1#", "=SUM(1,(A1,2))", "=@", "=(1,2)"].each { |source| expect { Furud::Formula.parse(source) }.to raise_error(Furud::ParseError), source }
    end

    it "uses the position of a reference without reading its cells" do
      engine = Furud::Engine.new
      { "A1" => "=ROW(A1)", "A2" => "=ROWS(A$1:A2)", "A3" => "=INDEX(A:A,ROW()-1)+10", "A4" => "=SUM(A$1:INDEX(A:A,ROW()-1))",
        "B1" => "=ROW(INDIRECT(\"A7\"))", "B2" => "=SUMPRODUCT(ROW(INDIRECT(\"1:5\")))", "B3" => "=COLUMN(OFFSET(A1,0,3))",
        "B4" => "=ROW(INDEX(A1:A9,4))", "B5" => "=ISREF(INDIRECT(\"A1\"))", "B6" => "=ISREF(INDEX({1,2},1))",
        "B7" => "=SUM(INDEX(C1:C2,1))", "C1" => "5", "B8" => "=INDEX(A:A,ROW()-8)" }.each { |cell, input| engine.set(address(cell), input) }
      expect(%w[A1 A2 A3 A4 B1 B2 B3 B4 B5 B6 B7].map { |cell| engine.value(address(cell)) }).to eq([1, 2, 12, 15, 7, 15, 4, 4, true, false, 0])
      engine.set(address("A1"), 100)
      expect(engine.value(address("A4"))).to eq(114)
      engine.set(address("A4"), "=SUM(A$1:INDEX(A:A,ROW()))")
      expect(engine.value(address("A4"))).to eq(Furud::ErrorValue.new(code: :cycle))
    end

    it "knows the order of the sheets and what CELL can tell" do
      engine = Furud::Engine.new
      cell = ->(row, sheet = "Sales") { Furud::Reference.new(sheet: sheet, row: row, column: 1) }
      na, ref, value = %i[na ref value].map { |code| Furud::ErrorValue.new(code: code) }
      formulas = ["=SHEET()", "=SHEET(Costs!A1)", "=SHEET(\"costs\")", "=SHEET(\"None\")", "=SHEETS()", "=SHEETS(A1:B2)", "=ISREF(INDIRECT(\"None!A1\"))", "=INDIRECT(\"None!A1\")"]
      formulas.each.with_index(1) { |formula, row| engine.set(cell.call(row), formula) }
      read = -> { formulas.each_index.map { |index| engine.value(cell.call(index + 1)) } }
      expect(read.call).to eq([na, na, na, na, na, 1, true, nil])
      engine.sheet_names = %w[Costs Sales]
      expect(read.call).to eq([2, 1, 1, na, 2, 1, false, ref])

      engine.set(cell.call(20), "x")
      { "\"address\",B3" => "$B$3", "\"address\",Costs!B3:C4" => "Costs!$B$3", "\"ROW\",B3" => 3, "\"col\",B3" => 2, "\"row\"" => 30,
        "\"contents\",A20" => "x", "\"type\",A20" => "l", "\"type\",A21" => "b", "\"type\",A5" => "v", "\"width\",A5" => value, "\"row\",5" => value }.each do |arguments, expected|
        engine.set(cell.call(30), "=CELL(#{arguments})")
        expect(engine.value(cell.call(30))).to eq(expected), arguments
      end
    end

    it "shrinks a range whose first rows are deleted" do
      render = lambda do |formula, type, at, count|
        Furud::Formula.render(Furud::Formula.adjust(Furud::Formula.parse(formula), { type: type, at: at, count: count }))
      end
      expect(render.call("=SUM(A5:A10)", :delete_rows, 3, 4)).to eq("=SUM(A3:A6)")
      expect(render.call("=SUM(A10:A5)", :delete_rows, 3, 4)).to eq("=SUM(A6:A3)")
      expect(render.call("=SUM(A5:A10)", :delete_rows, 8, 9)).to eq("=SUM(A5:A7)")
      expect(render.call("=SUM(A:C)", :delete_columns, 1, 2)).to eq("=SUM(A:A)")
      expect(render.call("=SUM(A:C)", :delete_rows, 1, 9)).to eq("=SUM(A:C)")
    end

    it "keeps both ends of a sheet-qualified range on that sheet when copying" do
      from = Furud::Reference.new(sheet: "Source", row: 1, column: 1)
      to = Furud::Reference.new(sheet: "Target", row: 2, column: 1)
      ast = Furud::Formula.translate(Furud::Formula.parse("=SUM(Source!A1:B2)", origin: from), from: from, to: to)
      expect(Furud::Formula.render(ast, origin: to)).to eq("=SUM(Source!A2:B3)")
    end

    it "moves defined names with structural edits" do
      engine = engine_with("A1" => 1, "A2" => 2)
      engine.define_name("inputs", Furud::Area.new(top: 1, left: 1, bottom: 2, right: 1))
      engine.set(address("B5"), "=SUM(inputs)")
      engine.insert_rows(nil, 1, 1)
      expect(engine.value(address("B6"))).to eq(3)
      engine.delete_rows(nil, 2, 2)
      expect(engine.value(address("B4"))).to eq(Furud::ErrorValue.new(code: :ref))
    end
  end

  describe "operators and coercion" do
    evaluates "applies Excel precedence and keeps powers real and bounded",
              "=2^3^2" => 64, "=-2^2" => 4, "=0-2^2" => -4, "=2^(3^2)" => 512, "=2^-1" => 0.5, "=2^3%" => 2**0.03,
              "=(-8)^0.5" => "#NUM!", "=0^0" => "#NUM!", "=0^-1" => "#DIV/0!", "=9^99999999" => "#NUM!", "=1E308*10" => "#NUM!"
    evaluates "compares by type, then by value",
              "=1=\"1\"" => false, "=A1>5" => [true, { "A1" => "10" }], "=A1=0" => true, "=A1=\"\"" => true, "=A1=FALSE" => true,
              "=TRUE>\"z\"" => true, "=0.1+0.2=0.3" => true, "=\"a\"=\"A\"" => true,
              "=DATE(2024,1,1)=45292" => true, "=DATE(2024,1,1)>45000" => true
    evaluates "coerces numbers, dates, and logicals from text",
              "=\"1,234.5\"+1" => 1235.5, "=\"50%\"+0" => 0.5, "=\"2024-01-01\"+0" => 45_292, "=\"6:00 PM\"+0" => 0.75,
              "=\"x\"+1" => "#VALUE!", "=IF(\"FALSE\",1,2)" => 2, "=IF(\"abc\",1,2)" => "#VALUE!", "=6/2&\" items\"" => "3 items",
              "=0.1+0.2&\"\"" => "0.3", "=+\"abc\"" => "abc"
    evaluates "treats text and logicals inside ranges as absent",
              "=SUM(A1:A3)" => [2, { "A1" => true, "A2" => 2, "A3" => "5" }], "=SUM(A1,1)" => [1, { "A1" => "text" }],
              "=SUM(\"5\",15,TRUE)" => 21, "=SUM(\"x\")" => "#VALUE!", "=AND(A1:A3)" => [true, { "A1" => true, "A3" => "x" }],
              "=OR(A1:A2)" => [false, { "A1" => 0, "A2" => "x" }], "=AND(A1:A2)" => "#VALUE!", "=MAXA(A1:A3)" => [-1, { "A1" => -1 }]
    evaluates "accepts timestamps where a number is expected",
              "=YEAR(NOW())" => Time.now.year, "=NOW()+1>NOW()" => true, "=MOD(NOW(),1)<1" => true
    evaluates "maps scalar functions and operators over arrays",
              "=SUMPRODUCT(--ISNUMBER(SEARCH(\"a\",A1:A3)))" => [2, { "A1" => "cat", "A2" => "dog", "A3" => "Ann" }],
              "=SUM(IF(A1:A3>1,A1:A3,0))" => [5, { "A1" => 1, "A2" => 2, "A3" => 3 }], "=SUM(IFERROR({6,2}/{0,1},9))" => 11,
              "=SUM(LEN(A1:A2))" => [5, { "A1" => "ab", "A2" => "cde" }], "=SUM(IFERROR({1,\"x\"}+1,0))" => 2,
              "=SEQUENCE(1000000)+SEQUENCE(1,1000)" => "#NUM!"
    evaluates "leaves unselected branches unevaluated",
              "=SWITCH(1,1,\"a\",2,1/0)" => "a", "=CHOOSE(1,5,1/0)" => 5, "=SWITCH(\"b\",\"a\",1,\"b\",2)" => 2, "=SWITCH(3,1,2)" => "#N/A",
              "=IF(TRUE,A1,)" => [7, { "A1" => 7 }]
    cells = { "A1" => 1, "A2" => 2, "A3" => 3, "A4" => 4, "B1" => 10, "B2" => 20, "B3" => 30, "B4" => 40, "C1" => true, "C2" => "5" }
    evaluates "gives the reference that IF, IFS, SWITCH, and CHOOSE pick",
              "=ROW(CHOOSE(2,A1,A3))" => [3, cells], "=COLUMN(IF(FALSE,A1,B4))" => [2, cells], "=ISREF(IFS(FALSE,1,TRUE,A1))" => [true, cells],
              "=ISREF(IF(TRUE,1,A1))" => [false, cells], "=SUM(OFFSET(SWITCH(1,1,A1,B1),1,0,2))" => [5, cells], "=SUM(A1:IF(TRUE,A3,A4))" => [6, cells],
              "=SUM(CHOOSE(2,A1,A4):A3)" => [7, cells], "=SUM(IF(TRUE,C1,A1))" => [0, cells], "=MAX(CHOOSE(1,C2),-1)" => [-1, cells],
              "=ROW(IF({TRUE,FALSE},A1,A2))" => ["#VALUE!", cells], "=ROWS(XLOOKUP(9,A1:A4,B1:B4,\"none\"))" => [1, cells]
    evaluates "reads a range for each position in OFFSET and INDIRECT",
              "=SUM(SUBTOTAL({9,1},A1:A4))" => [12.5, cells], "=SUM(SUBTOTAL(9,OFFSET(A1,{0,1,2},0)))" => [6, cells],
              "=SUMPRODUCT(SUBTOTAL(9,OFFSET(A1,ROW(A1:A4)-1,0)),B1:B4)" => [300, cells], "=SUM(SUMIF(OFFSET(A1,0,{0,1},4),\">2\"))" => [107, cells],
              "=SUM(N(OFFSET(A1,{0,2},0)))" => [4, cells], "=SUM(COUNTIF(INDIRECT({\"A1:A4\",\"B1:B2\"}),\">1\"))" => [5, cells],
              "=COUNTBLANK(OFFSET(A1,0,0))&COUNTBLANK(OFFSET(D1,0,0))" => ["01", cells]
    evaluates "leaves optional parameters of a LAMBDA out",
              "=LAMBDA(x,[y],IF(ISOMITTED(y),x,x+y))(5)" => 5, "=LAMBDA(x,[y],IF(ISOMITTED(y),x,x+y))(5,2)" => 7, "=LAMBDA(x,[y],ISOMITTED(y))(5,)" => true,
              "=LAMBDA(x,[y],x+y)(5)" => 5, "=LAMBDA(x,[y],x)()" => "#VALUE!", "=LAMBDA([x],y,x)(1,2)" => "#VALUE!", "=LAMBDA(x,[y],x)(1,2,3)" => "#VALUE!",
              "=_xlfn.LAMBDA(_xlpm.x,_xlop.y,IF(_xlfn.ISOMITTED(_xlpm.y),_xlpm.x,0))(5)" => 5
    evaluates "bounds text growth", "=REPT(\"ab\",20000)" => "#VALUE!", "=LEN(REPT(\"a\",32767))" => 32_767, "=REPT(\"a\",32767)&\"b\"" => "#VALUE!"
  end

  describe "functions" do
    evaluates "rounds decimal numbers rather than their binary neighbours",
              "=ROUNDDOWN(4.35,2)" => 4.35, "=ROUNDUP(2.2,2)" => 2.2, "=ROUNDUP(-3.14159,1)" => -3.2, "=ROUNDDOWN(31415.92654,-2)" => 31_400,
              "=TRUNC(-8.9)" => -8, "=FLOOR(0.6,0.2)" => 0.6, "=CEILING(4.42,0.05)" => 4.45, "=CEILING(-2.5,2)" => -2,
              "=FLOOR(2.5,-2)" => "#NUM!", "=CEILING.MATH(-5.5,2,-1)" => -6, "=FLOOR.MATH(-5.5,2,-1)" => -4, "=MROUND(5,0)" => 0,
              "=QUOTIENT(-7,2)" => -3, "=MOD(5.5,0)" => "#DIV/0!", "=LOG(1000)" => 3, "=LN(0)" => "#NUM!", "=COT(0)" => "#DIV/0!",
              "=COMBIN(20000,2)" => 199_990_000, "=COMBIN(2,3)" => "#NUM!", "=PRODUCT(A1:A2)" => 0
    evaluates "ranks and summarizes",
              "=SUBTOTAL(2,A1:A3)" => [2, { "A1" => 1, "A2" => 2 }], "=SUBTOTAL(103,A1:A3)" => [2, { "A1" => 1, "A2" => "x" }], "=SUBTOTAL(12,1)" => "#VALUE!",
              "=RANK.EQ(3.5,{7,3.5,3.5,1,2},1)" => 3, "=RANK.AVG(94,{89,88,92,101,94,97,95})" => 4, "=RANK(9,{1,2})" => "#N/A",
              "=PERCENTILE.INC({1,2,3,4},0.3)" => 1.9, "=PERCENTILE.EXC({1,2,3,6,6,6,7,8,9},0.25)" => 2.5, "=PERCENTILE.EXC({1,2,3},0.01)" => "#NUM!",
              "=QUARTILE({1,2,4,7,8,9,10,12},1)" => 3.5, "=QUARTILE.EXC({6,7,15,36,39,40,41,42,43,47,49},1)" => 15,
              "=GEOMEAN(4,5,8,7,11,4,3)" => 5.476986970, "=CORREL({3,2,4,5,6},{9,7,12,15,17})" => 0.997054486,
              "=SLOPE({2,3,9,1,8,7,5},{6,5,11,7,5,4,4})" => 0.305555556, "=INTERCEPT({2,3,9,1,8},{6,5,11,7,5})" => 0.0483870968,
              "=MODE(3,3,1,1)" => 3, "=STDEV(1,2,3)" => 1, "=VARP(1,2,3)" => 2 / 3.0, "=LARGE({1,2,3},0)" => "#NUM!", "=COUNT(TRUE,\"5\",\"x\")" => 2,
              "=COUNT(A1:A2)" => [1, { "A1" => "=1/0", "A2" => 1 }], "=AVERAGEA(A1:A3)" => [2, { "A1" => 2 }],
              "=SUMPRODUCT({3,4;8,6;1,9},{2,7;6,7;5,3})" => 156, "=SUMPRODUCT({1,2},{1;2})" => "#VALUE!"
    evaluates "matches criteria by type, wildcard, and blankness",
              "=COUNTIF(A1:A4,\"<>\")" => [3, { "A1" => 1, "A2" => 2, "A3" => "x" }], "=COUNTIF(A1:A4,\"<>1\")" => [3, { "A1" => 1, "A2" => "x" }],
              "=COUNTIF(A1:A2,5)" => [2, { "A1" => 5.0, "A2" => "5" }], "=COUNTIF(A1:A2,\"a~*\")" => [1, { "A1" => "a*", "A2" => "ab" }],
              "=COUNTIF(A1:A2,\">2024-01-31\")" => [1, { "A1" => Date.new(2024, 2, 1), "A2" => Date.new(2024, 1, 1) }],
              "=COUNTIF(A1:A3,\">0\")" => [1, { "A1" => 1, "A2" => "=1/0", "A3" => "x" }],
              "=SUMIF(A1:A3,\"x\",B1:B3)" => [4, { "A1" => "x", "A2" => "x", "B1" => 4, "B2" => "n/a" }],
              "=SUMIF(A1:A2,\"x\",B1:B2)" => ["#DIV/0!", { "A1" => "x", "B1" => "=1/0" }],
              "=AVERAGEIF(A1:A2,\"x\",B1:B2)" => [4, { "A1" => "x", "A2" => "x", "B1" => 4 }],
              "=SUMIFS(B1:B2,A1:A2,\"\")" => [6, { "A1" => "x", "B1" => 4, "B2" => 6 }], "=AVERAGEIFS({1,2},{1,2,3},1)" => "#VALUE!",
              "=MAXIFS(B1:B3,A1:A3,\"x\")" => [4, { "A1" => "x", "A2" => "y", "A3" => "x", "B1" => 4, "B2" => 9, "B3" => 1 }], "=MINIFS({1,2},{1,2},\">1\")" => 2
    evaluates "looks up values without matching blanks or other types",
              "=MATCH(5,A1:A9)" => [3, { "A1" => 1, "A2" => 2, "A3" => 3 }], "=MATCH(0,A1:A3,0)" => [3, { "A3" => 0 }],
              "=MATCH(\"b*\",{\"abc\",\"bcd\"},0)" => 2, "=MATCH(2,{3,2,1},-1)" => 2, "=MATCH(1,{\"1\"},0)" => "#N/A",
              "=VLOOKUP(1,A1:B2,3,FALSE)" => ["#REF!", { "A1" => 1 }], "=VLOOKUP(2.5,{1,\"a\";2,\"b\";3,\"c\"},2)" => "b",
              "=VLOOKUP(2,A1:B2,2,FALSE)" => ["ok", { "A1" => "=NA()", "A2" => 2, "B2" => "ok" }], "=HLOOKUP(2,{1,2;3,4},2,FALSE)" => 4,
              "=LOOKUP(4.2,{4.14;4.19;5.17},{\"red\";\"orange\";\"yellow\"})" => "orange", "=LOOKUP(\"C\",{\"a\",\"b\",\"c\";1,2,3})" => 3,
              "=INDEX({1,2;3,4},0,2)" => 2, "=SUM(INDEX({1,2;3,4},0,2))" => 6, "=SUM(INDEX({1,2;3,4},2,))" => 7, "=INDEX({1,2,3},2)" => 2,
              "=INDEX({1,2},1,3)" => "#REF!", "=INDEX({1,2},-1)" => "#VALUE!", "=CHOOSE(0,1,2)" => "#VALUE!",
              "=SUM(ROW(A5:A7))" => 18, "=SUM(COLUMN(B1:D1))" => 9, "=INDIRECT(\"nope(\")" => "#REF!", "=OFFSET(5,1,1)" => "#VALUE!"
    evaluates "finds the nearest, wildcard, and last matches with XLOOKUP and XMATCH",
              "=XLOOKUP(25,{10,20,30},{\"a\",\"b\",\"c\"},,-1)" => "b", "=XLOOKUP(25,{30,10,20},{\"c\",\"a\",\"b\"},,1)" => "c",
              "=XLOOKUP(\"b*\",{\"abc\",\"bcd\"},{1,2},,2)" => 2, "=XLOOKUP(\"b*\",{\"abc\",\"bcd\"},{1,2},\"none\")" => "none",
              "=XLOOKUP(1,{1,2,1},{\"first\",\"x\",\"last\"},,0,-1)" => "last", "=XLOOKUP(5,{1,2},{1,2},,-1)" => 2, "=XLOOKUP(5,{1,2},{1,2},,1)" => "#N/A",
              "=XLOOKUP(1,{1,2},{1,2},,3)" => "#VALUE!", "=XMATCH(2,{1,2,2},0,-1)" => 3, "=XMATCH(\"Gra?\",{\"Apple\",\"Grab\"},2)" => 2
    evaluates "edits text by character position",
              "=RIGHT(\"abc\",5)" => "abc", "=LEFT(\"abc\",-1)" => "#VALUE!", "=MID(\"abc\",0,1)" => "#VALUE!", "=MID(\"abc\",9,1)" => "",
              "=REPLACE(\"abc\",10,1,\"x\")" => "abcx", "=SUBSTITUTE(\"abc\",\"\",\"x\")" => "abc", "=SUBSTITUTE(\"a.a\",\"a\",\"\\0\")" => "\\0.\\0",
              "=PROPER(\"76BudGet élan\")" => "76Budget Élan", "=SEARCH(\"~?\",\"why?\")" => 4, "=FIND(\"a\",\"abc\",0)" => "#VALUE!",
              "=TEXTBEFORE(\"a-b-c\",\"-\",2)" => "a-b", "=TEXTAFTER(\"a-b-c\",\"-\",-1)" => "c", "=TEXTAFTER(\"abc\",\"-\")" => "#N/A",
              "=TEXTBEFORE(\"abc\",\"-\",1,0,1)" => "abc", "=T(5)&T(\"x\")" => "x", "=CHAR(0)" => "#VALUE!", "=UNICHAR(55296)" => "#NUM!"
    evaluates "computes dates and times",
              "=DATEVALUE(\"8/22/2011\")" => 40_777, "=DATEVALUE(\"2011/02/23\")" => 40_597, "=HOUR(\"3:30:30 PM\")" => 15, "=MINUTE(TIME(12,45,0))" => 45,
              "=SECOND(TIME(1,2,3))" => 3, "=WEEKDAY(DATE(2024,1,1),11)" => 1, "=WEEKDAY(DATE(2024,1,1),17)" => 2, "=WEEKDAY(1,9)" => "#NUM!",
              "=WEEKNUM(DATE(2012,3,9),21)" => 10, "=YEAR(1E10)" => "#NUM!",
              "=YEARFRAC(DATE(2012,1,1),DATE(2012,7,30))" => 0.580555556, "=YEARFRAC(DATE(2012,1,1),DATE(2012,7,30),1)" => 0.576502732,
              "=YEARFRAC(DATE(2012,7,30),DATE(2012,1,1),3)" => 0.578082192, "=DATEDIF(DATE(2001,1,1),DATE(2003,1,1),\"Y\")" => 2,
              "=DATEDIF(\"6/1/2001\",\"8/15/2002\",\"D\")" => 440, "=DATEDIF(\"6/1/2001\",\"8/15/2002\",\"YD\")" => 75, "=DATEDIF(\"1/31/2024\",\"3/1/2024\",\"M\")" => 1,
              "=WORKDAY(1,1E12)" => "#NUM!"
    evaluates "keeps financial results fractional",
              "=SLN(100,10,4)" => 22.5, "=SYD(30000,7500,10,1)" => 4090.909091, "=PMT(0,3,1000)" => -1000 / 3.0, "=EFFECT(0.0525,4)" => 0.0535426674,
              "=NOMINAL(0.053543,4)" => 0.05250032, "=NPER(0,3,-10)" => 10 / 3.0, "=IPMT(0.1/12,1,36,8000)" => -66.6666667, "=IPMT(0.1,3,3,8000)" => -292.4471299,
              "=PPMT(0.1/12,1,24,2000)" => -75.62318601, "=PPMT(0.1,5,3,8000)" => "#NUM!", "=RATE(48,-200,8000)" => 0.00770147249,
              "=ROUND(PMT(RATE(360,-6000,1000000),360,1000000),4)" => -6000, "=ROUND(IRR({-9000000,4000000,4000000,4000000}),6)" => 0.158885,
              "=DDB(100,10,5,1E12)" => "#NUM!"
    evaluates "sorts, slices, and stacks arrays",
              "=TEXTJOIN(\",\",FALSE,SORT({3;1;\"b\";2;\"a\"}))" => "1,2,3,a,b", "=TEXTJOIN(\",\",TRUE,SORTBY({\"a\";\"b\";\"c\"},{2;3;1},-1))" => "b,a,c",
              "=TEXTJOIN(\",\",TRUE,TAKE({1,2,3;4,5,6},1,-2))" => "2,3", "=TEXTJOIN(\",\",TRUE,DROP({1,2,3;4,5,6},1,1))" => "5,6", "=DROP({1,2},1)" => "#CALC!",
              "=TEXTJOIN(\",\",TRUE,VSTACK({1,2},{3,4}))" => "1,2,3,4", "=COLUMNS(HSTACK({1,2},3))" => 3, "=ISNA(INDEX(VSTACK({1,2},3),2,2))" => true,
              "=COLUMNS(UNIQUE({\"a\",\"A\",1,1},TRUE))" => 2
  end

  describe "arrays and omitted arguments" do
    it "gives what other spreadsheets give" do
      engine = Furud::Engine.new
      %w[x y x y x z].each.with_index(1) { |text, row| [text, row, row * 10].each.with_index(1) { |value, column| engine.set(Furud::Reference.new(row: row, column: column), value) } }
      { "=SUMPRODUCT(1/COUNTIF(A1:A6,A1:A6))" => 3, '=SUM(SUMIFS(C1:C6,A1:A6,{"x","y"},B1:B6,{">2";"<=2"}))' => 150, "=SUM(LARGE(C1:C6,{1,2,3}))" => 150,
        "=SUM(RANK(C1:C6,C1:C6))" => 21, '=COUNT(MATCH(A1:A6,{"x","z"},0))' => 4, '=SUM(VLOOKUP({"x","y"},A1:C6,{2;3},FALSE))' => 33, '=SUM(XLOOKUP({"x","y"},A1:A6,C1:C6))' => 30,
        "=SUM(INDEX(C1:C6,{1,3}))" => 40, "=VLOOKUP(20,CHOOSE({1,2},C1:C6,A1:A6),2,FALSE)" => "y", "=SUM(IFS(B1:B6>4,1,B1:B6>2,10,TRUE,0))" => 22,
        '=SUM(SWITCH(A1:A6,"x",1,"y",10,0))' => 23, "=SUM(IFERROR(IFS(B1:B6>3,1/0,TRUE,1),0))" => 3, "=GCD(C1:C6)" => 10, "=LCM(B1:B9)" => 60,
        "=INDEX(SORT(A1:C6,,-1),1,1)" => "z", "=SUM(SEQUENCE(3,,,2))" => 9, "=ROWS(UNIQUE(A1:A6,,TRUE))" => 1, '=TEXTAFTER("a-b-c","-",,1)' => "b-c",
        '=ADDRESS(1,1,,,"S")' => "S!$A$1", '=MATCH("y",A1:A6,)' => 2, "=COUNT(1,,2)" => 3, "=MAX(-1,)" => 0, "=AND(TRUE,)" => false }.each do |formula, expected|
        engine.set(Furud::Reference.new(row: 10, column: 8), formula)
        value = engine.value(Furud::Reference.new(row: 10, column: 8))
        expect(value).to(expected.is_a?(Integer) ? be_within(1e-9).of(expected) : eq(expected), formula)
      end
    end
  end

  describe "recalculation" do
    it "evaluates a long dependency chain regardless of its direction" do
      engine = Furud::Engine.new
      engine.set(address("A20000"), 1)
      19_999.downto(1) { |row| engine.set(address("A#{row}"), "=A#{row + 1}+1") }
      expect(engine.value(address("A1"))).to eq(20_000)
    end

    it "orders cells found through dynamic references" do
      engine = engine_with("A1" => "=INDIRECT(D2)", "A2" => "=OFFSET(C4,D3,0)", "C5" => "=D1*2", "D1" => 1, "D2" => "C5", "D3" => 1)
      expect([engine.value(address("A1")), engine.value(address("A2"))]).to eq([2, 2])
      engine.set(address("D1"), 7)
      expect([engine.value(address("A1")), engine.value(address("A2"))]).to eq([14, 14])
    end

    it "updates formulas that read spilled cells" do
      engine = engine_with("A1" => "=C3*10", "A2" => "=SUM(C2:C4)", "A3" => "=INDIRECT(\"C\"&3)", "C1" => "=SEQUENCE(E1)", "E1" => 3)
      expect(%w[A1 A2 A3].map { |name| engine.value(address(name)) }).to eq([30, 5, 3])
      engine.set(address("E1"), 2)
      expect(%w[A1 A2].map { |name| engine.value(address(name)) }).to eq([0, 2])
    end

    it "tells which formulas calculate with arrays and the cells they fill" do
      engine = engine_with("A1" => 1, "A2" => 2, "A3" => 3)
      engine.define_name("Data", Furud::Area.new(sheet: "S", top: 1, left: 1, bottom: 3, right: 1))
      engine.define_name("Twice", "=Data*2")
      area = lambda do |formula|
        engine.set(address("C1"), formula)
        engine.array_area(address("C1"))&.then { |found| [found.top, found.left, found.bottom, found.right] }
      end
      spilled = ["=SORT(A1:A3)", "=A1:A3", "=Twice", "=A1:A3+1", "=ROW(A1:A3)"]
      expect(spilled.map(&area)).to all(eq([1, 3, 3, 3]))
      single = ["=SUM(A1:A3*2)", "=SUM(LEN(A1:A3))", "=SUM(-Data)", "=SUM(Twice)", "=SUM(ROW(A1:A3))", "=SUM(COUNTIF(A1:A3,A1:A3))", "=SUM(UNIQUE(A1:A3)%)", "=SUMPRODUCT(--(A1:A3>1))"]
      expect(single.map(&area)).to all(eq([1, 3, 1, 3]))
      plain = ["=A1+A2*2", "=SUM(A1:A3)*2", "=IF(SUM(A1:A3)>1,LEN(A1),ROW())", "=COUNTIF(A1:A3,A1)", "=VLOOKUP(A1,A1:A3,1,FALSE)&\"x\"", "=ROWS(SORT(A1:A3))", 5]
      expect(plain.map(&area)).to all(be_nil)

      engine.set(address("C2"), "taken")
      expect(area.call("=SORT(A1:A3)")).to eq([1, 3, 1, 3])
      expect(engine.array_area(address("Z9"))).to be_nil
    end

    it "retries a blocked spill once its cells are free and reports feedback as a cycle" do
      engine = engine_with("A1" => "=SEQUENCE(1,3)", "B1" => 5)
      expect(engine.value(address("A1"))).to eq(Furud::ErrorValue.new(code: :spill))
      engine.clear(address("B1"))
      expect(%w[A1 B1 C1].map { |name| engine.value(address(name)) }).to eq([1, 2, 3])

      engine.set(address("E1"), "=SEQUENCE(1,2,F1+1)")
      expect(engine.value(address("E1"))).to eq(Furud::ErrorValue.new(code: :cycle))
    end

    it "reports a loop through a dynamic reference even inside IFERROR" do
      engine = engine_with("A1" => "=IFERROR(INDIRECT(\"A\"&B1),5)", "B1" => 1)
      expect(engine.value(address("A1"))).to eq(Furud::ErrorValue.new(code: :cycle))
    end

    it "finds the same dynamic loop whatever order the cells were set in" do
      cells = { "E3" => "=COUNT(INDIRECT(\"A4:A4\"&\"\"))", "A4" => "=SUM(A1:E1)", "B1" => "=IFERROR(INDIRECT(\"B\"&1),-1)+E3",
                "E1" => "=IFERROR(MAX(B1:A1),-1)" }
      results = cells.to_a.permutation.map do |order|
        engine = engine_with(order.to_h)
        cells.keys.map { |name| engine.value(address(name)).to_s }
      end
      expect(results.uniq).to eq([["0", "#CYCLE!", "#CYCLE!", "-1"]])
    end

    it "reads the error of a loop that a dynamic reference reaches first" do
      engine = engine_with("A1" => "=IFERROR(INDIRECT(\"B\"&1),\"loop\")", "B1" => "=IF(TRUE,1,B1)")
      expect(engine.value(address("A1"))).to eq("loop")
    end

    it "refreshes dynamic references that read a volatile cell" do
      ticks = 0
      functions = Furud::Functions.standard
      functions.register("TICK", arity: 0, volatile: true) { ticks += 1 }
      engine = engine_with({ "A1" => "=TICK()", "B1" => "=INDIRECT(\"A\"&1)" }, functions: functions)
      2.times { engine.recalculate }
      expect(engine.value(address("B1"))).to eq(engine.value(address("A1")))
    end

    it "feeds evaluated precedents into an iterative cycle and recovers from divergence" do
      engine = engine_with({ "A1" => "=B1/2+C1", "B1" => "=A1", "C1" => "=D1*2", "D1" => 1 }, iterative: true)
      expect(engine.value(address("A1"))).to be_within(0.01).of(4)
      engine.set(address("B1"), "=A1*4")
      expect(engine.value(address("A1"))).to eq(Furud::ErrorValue.new(code: :cycle))
      engine.set(address("B1"), "=A1")
      expect(engine.value(address("A1"))).to be_within(0.01).of(4)
    end

    it "forgets a loop through a spill once an edit ends it" do
      engine = engine_with("A3" => "=SEQUENCE(3,2,B5)", "D1" => "=A3+1")
      expect(engine.value(address("A3"))).to eq(Furud::ErrorValue.new(code: :cycle))
      engine.set(address("B4"), 5)
      expect(%w[A3 D1].map { |name| engine.value(address(name)) }).to all(eq(Furud::ErrorValue.new(code: :spill)))
      engine.clear(address("B4"))
      expect(engine.value(address("A3"))).to eq(Furud::ErrorValue.new(code: :cycle))
      engine.set(address("B5"), 7)
      engine.set(address("A3"), "=SEQUENCE(2,2,B5)")
      expect(%w[A3 B4 D1].map { |name| engine.value(address(name)) }).to eq([7, 10, 8])
    end

    it "lets a formula read the cells its previous array filled" do
      engine = engine_with("A1" => "=SEQUENCE(3)", "C1" => "=SUM(A1:A3)")
      expect(engine.value(address("C1"))).to eq(6)
      engine.set(address("A1"), "=A2+1")
      expect(engine.recalculate).to eq(%w[C1 A2 A3].map { |name| address(name) })
      expect(%w[A1 A2 C1].map { |name| engine.value(address(name)) }).to eq([1, nil, 1])
    end

    it "matches a fresh engine after random edits" do
      150.times do |seed|
        random = Random.new(seed)
        cell = -> { "#{["", "$"].sample(random: random)}#{%w[A B C D E].sample(random: random)}#{["", "$"].sample(random: random)}#{random.rand(1..5)}" }
        formulas = [-> { "=#{cell.call}+#{cell.call}*2" }, -> { "=SUM(#{cell.call}:#{cell.call})" }, -> { "=SUM(#{cell.call[/[A-E]/]}:E)" },
                    -> { "=IF(#{cell.call}>3,#{cell.call},#{cell.call})" }, -> { "=OFFSET(#{cell.call},1,0)" }]
        engine = Furud::Engine.new
        20.times do
          target = address("#{%w[A B C D E].sample(random: random)}#{random.rand(1..5)}")
          case random.rand(6)
          when 0 then engine.clear(target)
          when 1..3 then engine.set(target, random.rand(1..9))
          else engine.set(target, formulas.sample(random: random).call)
          end
          engine.recalculate if random.rand(2).zero?
        end
        cells = (1..5).flat_map { |row| (1..5).map { |column| Furud::Reference.new(row: row, column: column) } }
        fresh = Furud::Engine.new
        cells.each { |reference| fresh.set(reference, engine.formula(reference) || engine.value(reference)) unless engine.value(reference).nil? && engine.formula(reference).nil? }
        expect(cells.map { |reference| engine.value(reference) }).to eq(cells.map { |reference| fresh.value(reference) }), "seed=#{seed}"
      end
    end
  end

  it "reports a cleared cell even while the source still holds its value" do
    reference = Furud::Reference.new(row: 1, column: 1)
    engine = Furud::Engine.new({reference => 5})
    engine.set(reference, 5)
    engine.recalculate
    engine.clear(reference)
    expect(engine.recalculate).to eq([reference])
  end

  describe Furud::Format do
    it "renders fractions" do
      { [1.5, "# ?/?"] => "1 1/2", [0.25, "# ?/?"] => " 1/4", [1.25, "# ??/??"] => "1  1/4 ", [2, "# ?/?"] => "2    ", [0.999, "# ?/?"] => "1    ",
        [1.5, "?/?"] => "3/2", [0, "?/?"] => "0/1", [1.3, "# ?/10"] => "1 3/10", [Math::PI, "# ???/???"] => "3  16/113", [-1.5, "# ?/?;(# ?/?)"] => "(1 1/2)" }.each do |(value, pattern), text|
        expect(described_class.apply(value, described_class.parse(pattern)).first).to eq(text), "#{value} as #{pattern}"
      end
    end

    it "renders numbers, dates, durations, and text the way Excel displays them" do
      cases = [
        [5, "000", "005"], [5551234, "000-0000", "555-1234"], [12_345_678_901, "(000) 000-0000", "(1234) 567-8901"], [5, '0 "items"', "5 items"],
        [2.5, "0", "3"], [0.125, "0.00", "0.13"], [1.005, "0.00", "1.01"], [0.285, "0%", "29%"], [0, "0.0;(0.0)", "0.0"], [-3, "0;(0)", "(3)"],
        [0.5, "#.##", ".5"], [0, "#", ""], [3, "?0", " 3"], [1234.5, "0.00E+00", "1.23E+03"], [0.00012, "0.0E+0", "1.2E-4"], [12_345, "##0.0E+0", "12.3E+3"],
        [1_234_567, "#,##0,", "1,235"], [1_234_567, '#,##0.0,,"M"', "1.2M"], [1234.5, "[$€-407]#,##0.00", "€1,234.50"], [12.5, "_(* #,##0.00_)", " 12.50 "],
        [-5, "[>100]0.0;0", "-5"], [-1234.5, "$#,##0.00", "-$1,234.50"], [true, "0", "TRUE"], [0.1 + 0.2, "General", "0.3"], [1e21, "General", "1E+21"],
        ["x", '"Name: "@', "Name: x"], ["x", "[<5]0;0.0", "x"],
        [Date.new(2024, 2, 3), "m/d/yyyy", "2/3/2024"], [Date.new(2024, 2, 3), 'yyyy"年"m"月"d"日"', "2024年2月3日"], [Date.new(2024, 3, 4), "[$-409]ddd, mmmm d", "Mon, March 4"],
        [0.625, "h:mm AM/PM", "3:00 PM"], [0, "hh:mm AM/PM", "12:00 AM"], [1.5, "[h]:mm", "36:00"], [0.0423726851851852, "h:mm:ss.0", "1:01:01.0"],
        [Time.utc(2024, 1, 2, 15, 4, 5), "yyyy-mm-dd hh:mm:ss", "2024-01-02 15:04:05"]
      ]
      aggregate_failures do
        cases.each { |value, pattern, expected| expect(described_class.apply(value, described_class.parse(pattern)).first).to eq(expected), "#{value.inspect} as #{pattern}" }
      end
    end
  end
end
