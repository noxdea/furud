# frozen_string_literal: true

require "date"

RSpec.describe Furud::Format do
  def show(value, pattern, locale: :en) = described_class.apply(value, described_class.parse(pattern, locale: locale)).first
  def grouped(digits, mark = ",") = digits.reverse.scan(/.{1,3}/).join(mark.reverse).reverse

  it "rounds and groups like written decimal numbers" do
    random = Random.new(1)
    aggregate_failures do
      400.times do
        places = random.rand(5)
        number = random.rand(10**random.rand(1..9))
        value = (number / 10r**places).to_f
        kept = random.rand(5)
        scaled = kept >= places ? number * 10**(kept - places) : (number * 2 / 10**(places - kept) + 1) / 2
        digits = scaled.to_s.rjust(kept + 1, "0")
        whole, fraction = digits[0, digits.length - kept], digits[digits.length - kept, kept]
        point = kept.zero? ? "" : "."
        expect(show(value, "0#{point}#{"0" * kept}")).to eq("#{whole}#{point}#{fraction}")
        expect(show(-value, "0#{point}#{"0" * kept}")).to eq("#{"-" unless number.zero?}#{whole}#{point}#{fraction}")
        expect(show(value, "#,##0#{point}#{"0" * kept}")).to eq("#{grouped(whole)}#{point}#{fraction}")
        expect(show(value, "#,##0#{point}#{"0" * kept}", locale: :de)).to eq("#{grouped(whole, ".")}#{"," unless kept.zero?}#{fraction}")
        expect(show(value, "0000000000")).to eq(show(value, "0").rjust(10, "0"))
        expect(show(value, "??????????")).to eq(show(value, "0").sub(/\A0\z/, " ").rjust(10))
        expect(show(value, "0#{point}#{"#" * kept}")).to eq("#{whole}#{point}#{fraction}".sub(/\.?0*\z/) { |zeros| kept.zero? ? zeros : "" })
        expect(show(value, "0#{point}#{"?" * kept}")).to eq("#{whole}#{point}#{fraction}".sub(/\.?0*\z/) { |zeros| kept.zero? ? zeros : (zeros.start_with?(".") ? "" : "") + " " * zeros.count("0") })
      end
    end
  end

  it "finds the closest fraction with few digits" do
    random = Random.new(2)
    aggregate_failures do
      { "?" => 9, "??" => 99 }.each do |digits, limit|
        60.times do
          value = random.rand(4_000) / [7.0, 16.0, 365.0, 1_000.0].sample(random: random)
          part = value.to_r - value.floor
          best = (1..limit).map { |under| Rational((part * under).round, under) }.min_by { |found| [(found - part).abs, found.denominator] }
          shown = show(value, "# #{digits}/#{digits}")
          whole, over, under = shown.match(%r{\A(\d*) +(?:(\d+)/(\d+) *)?\z})&.captures
          expect((Rational(whole.to_i) + (under ? Rational(over.to_i, under.to_i) : 0) - value).abs).to be_within(1e-12).of((best - part).abs), "#{value} became #{shown.inspect}"
          expect(under.to_i).to be <= limit
          expect(shown.length).to eq(value.floor.zero? && under ? digits.length * 2 + 2 : value.round(9).floor.to_s.length + 2 + digits.length * 2) if over || part.zero?
        end
      end
    end
  end

  {
    "fractions" => {
      [0.5, "# ?/?"] => " 1/2", [2, "# ?/?"] => "2    ", [0, "# ?/?"] => "0    ", [1.5, "?/?"] => "3/2", [0, "?/?"] => "0/1", [2, "?/?"] => "2/1", [1.99, "# ?/?"] => "2    ", [1.75, "0 0/0"] => "1 3/4", [2, "0 0/0"] => "2 0/1",
      [1.3, "# ?/8"] => "1 2/8", [1.99, "# ?/8"] => "2    ", [0.5, "# ??/16"] => "  8/16", [1.5, "# #/#"] => "1 1/2", [0.3, "# ??/100"] => " 30/100", [-1.5, "# ?/?"] => "-1 1/2", [1.5, "# ?/? \"cm\""] => "1 1/2 cm",
      [0.25, "00 ?/?"] => "00 1/4", [12.25, "0-0 ?/?"] => "1-2 1/4", [1.0625, "# ??/??"] => "1  1/16", [1.2, "# ??/??"] => "1  1/5 ", [Math::PI, "?/?????"] => "312689/99532", [0.5, "/0"] => "/1", [12.5, "# ##/##"] => "12 1/2", [0.5, "#/#"] => "1/2"
    },
    "powers of ten" => {
      [12_345, "0.00E+00"] => "1.23E+04", [0.00012, "0.0E+0"] => "1.2E-4", [12_345, "0.0E-00"] => "1.2E04", [0.00012, "0.0E-00"] => "1.2E-04", [12_345, "##0.0E+0"] => "12.3E+3", [999_960, "##0.0E+0"] => "1.0E+6",
      [9.99, "0.0E+0"] => "1.0E+1", [0, "0.0E+0"] => "0.0E+0", [1_000, "0E+0"] => "1E+3", [-1_234, "0.0e+0"] => "-1.2e+3", [1e100, "0E+00"] => "1E+100", [123, "0.0E+0\"x\""] => "1.2E+2x", [1_234, ".00E+0"] => "1.23E+3", [0.1, "0E+0"] => "1E-1"
    },
    "scaling" => {
      [0.256, "0%"] => "26%", [0.256, "0.0%"] => "25.6%", [0.5, "0%%"] => "5000%%", [0.0256, "0.0‰"] => "25.6‰", [0.5, "%0"] => "%50", [1_234_567, "0,"] => "1235", [1_234_567, "0.0,,"] => "1.2", [1_234_567, "#,##0,"] => "1,235",
      [1_234_567, "0,\"k\""] => "1235k", [1_234_567, "0.00,,\"M\""] => "1.23M", [5, "0,0"] => "05", [1_234, "0,0"] => "1,234", [1_234, "0,.0"] => "1.2", [500, "#,"] => "1", [400, "#,"] => ""
    },
    "marks and text" => {
      [5, "\"a\"0\"b\""] => "a5b", [5, "a0b"] => "a5b", [5, "0\\d"] => "5d", [5, "_(0_)"] => " 5 ", [5, "*x0"] => "5", [5, "$0"] => "$5", [5, "[$€-407]0"] => "€5", [5, "[$-407]0"] => "5", [5, "\"open"] => "open", [5, "0\"\""] => "5",
      [1_234_567_890, "000-0000-000"] => "123-4567-890", [5, "00-00"] => "00-05", [12, "#-#"] => "1-2", [5, "#-#"] => "-5", [0, "#"] => "", [0.5, "#.0"] => ".5", [0.5, ".0"] => ".5", [12.5, ".0"] => "12.5", [5, "x"] => "x", [-5, "x"] => "-x",
      [5, "@"] => "5", [-5, "General \"m\""] => "-5 m", [5.25, "\"a\"General"] => "a5.25", [1.5, "0.0.0"] => "1.5.0", [-5, "-0"] => "-5", [-5, "(0)"] => "(5)", [-5, "0-"] => "-5-", [1.05, "0.?"] => "1.1", [5, ""] => "5", [5, "general"] => "5"
    },
    "sections" => {
      [5, "0;(0);\"zero\";@!"] => "5", [-5, "0;(0);\"zero\";@!"] => "(5)", [0, "0;(0);\"zero\";@!"] => "zero", ["a", "0;(0);\"zero\";@!"] => "a!", [0, "0;(0)"] => "0", [-5, "0;0"] => "5", [-5, "0;;0"] => "", [5, "0;-0;\"a;b\""] => "5", [0, "0;-0;\"a;b\""] => "a;b",
      [0, "0;-0;a\\;b"] => "a;b", ["a", "0"] => "a", ["a", "0;0;0;"] => "", [5, ";;;"] => "", [-5, ";;;"] => "", [0, ";;;"] => "", ["a", ";;;"] => "", ["a", ";;"] => "a", [0, "0;-0;;@"] => "", [-5, "0;-0;;@"] => "-5", [5, ";0"] => "", ["a", "0;0;0"] => "a", ["a", "@@"] => "aa", ["a", "\"x \"@"] => "x a", [5, "0;0;0;@;0"] => "5",
      [5, "[<10]\"low\";[<20]\"mid\";\"high\""] => "low", [15, "[<10]\"low\";[<20]\"mid\";\"high\""] => "mid", [25, "[<10]\"low\";[<20]\"mid\";\"high\""] => "high", [10, "[<=10]\"a\";\"b\""] => "a", [10, "[<10]\"a\";\"b\""] => "b", [10, "[>=10]\"a\";\"b\""] => "a",
      [10, "[>10]\"a\";\"b\""] => "b", [10, "[=10]\"a\";\"b\""] => "a", [10, "[<>10]\"a\";\"b\""] => "b", [1.5, "[=1.5]\"a\";\"b\""] => "a", [-1.5, "[>-9]0.0;\"b\""] => "-1.5", [-5, "[<0]0;0"] => "-5", [-5, "0;[<0]0"] => "5", [-5, "[>0]0;0"] => "-5", [-5, "[>0]0;[<-9]0;0.0"] => "-5.0", [5, "[>9]0"] => "5"
    },
    "values without a number" => {
      [nil, "0"] => "", [true, "0"] => "TRUE", [false, "@"] => "FALSE", [Furud::ErrorValue.new(code: :na), "0"] => "#N/A"
    }
  }.each do |name, cases|
    it "shows #{name}" do
      aggregate_failures do
        cases.each { |(value, pattern), text| expect(show(value, pattern)).to eq(text), "#{value.inspect} as #{pattern} is #{show(value, pattern).inspect}, not #{text.inspect}" }
      end
    end
  end

  it "names the section and its color" do
    spec = described_class.parse("[Red]0;[COLOR12]-0;[blue]0;[Green]@")
    expect([5, -5, 0, "a"].map { |value| described_class.apply(value, spec).last }).to eq([{ section: 0, color: :red }, { section: 1, color: :color12 }, { section: 2, color: :blue }, { section: 3, color: :green }])
    expect(described_class.apply(5, described_class.parse("0")).last).to eq(section: 0)
    expect(described_class.apply("a", described_class.parse("0;0")).last).to eq(section: 3)
    expect(described_class.apply(nil, described_class.parse("[Red]0"))).to eq(["", {}])
  end

  it "shows dates and times like the calendar" do
    random = Random.new(3)
    aggregate_failures do
      200.times do
        time = DateTime.new(1900, 3, 1) + random.rand(80_000) + Rational(random.rand(86_400), 86_400)
        serial = (time - DateTime.new(1899, 12, 30)).to_f
        {
          "yyyy-mm-dd hh:mm:ss" => "%Y-%m-%d %H:%M:%S", "yy/m/d h:m:s" => "%y/%-m/%-d %-H:%-M:%-S", "ddd, d mmm" => "%a, %-d %b", "dddd mmmm" => "%A %B", "h:mm AM/PM" => "%-I:%M %p", "hh A/P" => "%I %p", "mm:ss" => "%M:%S", "h \"h\" mm" => "%-H h %M", "yyyymmdd" => "%Y%m%d"
        }.each do |pattern, plain|
          expected = time.strftime(plain)
          expected = expected.delete("M") if pattern.end_with?("A/P")
          expect(show(serial, pattern)).to eq(expected), "#{serial} as #{pattern} is #{show(serial, pattern)}, not #{expected}"
        end
        seconds = (serial * 86_400).round
        expect(show(serial, "[h]:mm:ss")).to eq(format("%d:%02d:%02d", seconds / 3_600, seconds / 60 % 60, seconds % 60))
        expect([show(serial, "[mm]:ss"), show(serial, "[s]")]).to eq([format("%02d:%02d", seconds / 60, seconds % 60), seconds.to_s])
      end
    end
  end

  it "shows parts of dates and times" do
    {
      [45_325, "mmmmm"] => "F", [0.5, "h AM/PM"] => "12 PM", [0, "h A/P"] => "12 A", [0.25, "[hhh]"] => "006", [1.5, "[h]"] => "36", [0.000005, "ss.00"] => "00.43", [0.999999, "h:mm:ss"] => "0:00:00", [0.999999, "h:mm:ss.0"] => "23:59:59.9",
      [1.0 / 86_400 * 59.96, "s.0"] => "0.0", [45_325, "d.m.yyyy"] => "3.2.2024", [45_325, "\"day\" d"] => "day 3", [45_325, "[Red]d;@"] => "3", [45_325.5, "s"] => "0", [45_325, "dd mm yyy"] => "03 02 2024", [45_325, "dddddd"] => "Saturday", [45_325, "mmmmmm"] => "February", [0.5, "hhh"] => "12",
      [-1, "yyyy"] => "-1", [2_958_465, "yyyy-mm-dd"] => "9999-12-31", [2_958_467, "yyyy"] => "2958467", ["x", "yyyy"] => "x", ["x", "yyyy;;;@!"] => "x!", [Date.new(2024, 2, 3), "d/m"] => "3/2", [Time.utc(2024, 2, 3, 4, 5, 6), "d h:mm:ss"] => "3 4:05:06"
    }.each { |(value, pattern), text| expect(show(value, pattern)).to eq(text), "#{value} as #{pattern} is #{show(value, pattern).inspect}, not #{text.inspect}" }
  end

  it "shows numbers in the general format" do
    {
      0.1 => "0.1", 1e20 => "100000000000000000000", 1e21 => "1E+21", 10**20 => "1#{"0" * 20}", 10**21 => "1E+21", 1.5e16 => "15000000000000000", 1 / 3.0 => "0.333333333333333", 0.00001 => "0.00001", 1.25e-9 => "0.00000000125", 1.25e-10 => "1.25E-10",
      -1.25e-5 => "-0.0000125", 0.1 + 0.2 => "0.3", 123_456_789.123 => "123456789.123", -0.5 => "-0.5", 2.0 => "2", 1.5e300 => "1.5E+300", 0.0001 => "0.0001"
    }.each { |value, text| expect(described_class.general_number(value)).to eq(text) }
  end

  it "infers a value and its format from what was typed" do
    {
      "" => ["", "@"], " 12 " => [12, "#,##0"], "1,234" => [1_234, "#,##0"], "-1.5" => [-1.5, "0.00"], "+.5" => [0.5, "0.00"], "12%" => [0.12, "0.00%"], "1.5%" => [0.015, "0.00%"], "TRUE" => [true, "General"], "false" => [false, "General"], "2024-02-03" => [Date.new(2024, 2, 3), "yyyy-mm-dd"],
      "2024-02-30" => ["2024-02-30", "@"], "2024-2-3" => ["2024-2-3", "@"], "x 2024-02-03" => ["x 2024-02-03", "@"], "1.2.3" => ["1.2.3", "@"], "5." => ["5.", "@"], "a1" => ["a1", "@"], " a " => [" a ", "@"], "1%%" => ["1%%", "@"], "truex" => ["truex", "@"]
    }.each { |text, result| expect(described_class.infer(text)).to eq(result), "#{text.inspect} gave #{described_class.infer(text).inspect}" }
    expect(described_class.infer("1.234,5", locale: :de)).to eq([1_234.5, "0.00"])
    expect(described_class.infer("1\u202f234,5", locale: "fr")).to eq([1_234.5, "0.00"])
    expect(described_class.infer("1,234", locale: :xx)).to eq([1_234, "#,##0"])
    expect(show(1_234.5, "#,##0.0", locale: :fr)).to eq("1\u202f234,5")
    expect(show(1_234.5, "#,##0.0", locale: :xx)).to eq("1,234.5")
  end
end
