# frozen_string_literal: true

# Expected values come from the Excel function reference unless a label says otherwise.
RSpec.describe "spreadsheet compatibility" do
  def address(name)
    column, row = name.match(/\A([A-Z]+)(\d+)\z/).captures
    Furud::Reference.new(row: Integer(row), column: Furud::Formula.column_number(column))
  end

  describe "references" do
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
  end
end
