# frozen_string_literal: true

# Checks the general functions against plain models: searches over every cell, balances that are paid off, and
# calendars that are counted day by day.
RSpec.describe "General functions" do
  functions = Furud::Functions.standard
  define_method(:call) do |name, *args|
    value = functions.call(name, *args)
    value.is_a?(Furud::ErrorValue) ? value.to_s : value
  end

  def near(value, share = 1e-12) = be_within([value.abs * share, 1e-14].max).of(value)
  def grid(*rows) = Furud::ArrayValue.new(rows: rows)
  def column(*values) = Furud::ArrayValue.new(rows: values.zip)
  def day(year, month, day) = Date.new(year, month, day)
  def error(code) = Furud::ErrorValue.new(code: code)

  def self.gives(description, &cases)
    it description do
      aggregate_failures do
        instance_exec(&cases).each do |args, expected|
          actual = call(*args)
          actual = actual.rows if expected.is_a?(Array) && actual.is_a?(Furud::ArrayValue)
          expect(actual).to(expected.is_a?(Float) ? near(expected, 1e-10) : eq(expected), "#{args.inspect[0, 200]} gave #{actual.inspect[0, 200]}, expected #{expected.inspect[0, 200]}")
        end
      end
    end
  end

  it "reads an exponent after a number that ends with a point" do
    { "5.e2" => 500, "5.E+2" => 500, "5.e-1" => 0.5, "5." => 5, ".5e1" => 5, "5.25e2" => 525 }.each do |text, value|
      expect(Furud::Formula.parse("=#{text}").value).to eq(value), text
    end
  end

  it "rounds decimal numbers in every direction" do
    random = Random.new(1)
    aggregate_failures do
      200.times do
        units = random.rand(-99_999..99_999); places = random.rand(0..5); digits = random.rand(-3..4)
        exact = Rational(units, 10**places); value = places.zero? ? units : exact.to_f
        scale = 10r**digits; sign = exact <=> 0
        {
          "ROUND" => (exact.abs * scale + 1/2r).floor / scale * sign, "ROUNDDOWN" => (exact * scale).truncate / scale,
          "TRUNC" => (exact * scale).truncate / scale, "ROUNDUP" => (exact.abs * scale).ceil / scale * sign
        }.each { |name, expected| expect(call(name, value, digits)).to near(expected.to_f, 1e-15), "#{name}(#{value}, #{digits})" }

        step = Rational(random.rand(1..40), [1, 2, 10, 100].sample(random: random)); size = step.to_f
        steps = exact / step; toward = exact.negative? ? -1 : 1
        {
          ["FLOOR", value, size] => steps.floor, ["FLOOR.MATH", value, -size] => steps.floor, ["FLOOR.MATH", value, size, 1] => steps.truncate,
          ["CEILING", value, size] => steps.ceil, ["CEILING.MATH", value, -size] => steps.ceil, ["CEILING.MATH", value, size, 1] => steps.abs.ceil * toward,
          ["ISO.CEILING", value, -size] => steps.ceil, ["MROUND", value, size * toward] => (steps.abs + 1/2r).floor * toward
        }.each { |args, count| expect(call(*args)).to near((count * step).to_f, 1e-14), args.inspect }
        { "FLOOR" => :floor, "CEILING" => :ceil }.each do |name, direction|
          expect(call(name, value, -size)).to exact.positive? ? eq("#NUM!") : near((-steps.abs.public_send(direction) * step).to_f, 1e-14)
        end
        expect([call("INT", value), call("EVEN", value)]).to eq([exact.floor, (exact.abs / 2).ceil * 2 * toward])
        expect(call("ODD", value)).to eq([((exact.abs - 1) / 2).ceil * 2 + 1, 1].max * toward)
      end
    end
  end

  gives "numbers at the limits" do
    {
      ["TRUNC", -8.9] => -8, ["ROUND", 2.5] => 3, ["ROUNDUP", 0.1] => 1, ["MROUND", 5, 0] => 0, ["MROUND", 5, -1] => "#NUM!", ["MROUND", -5, 1] => "#NUM!", ["MROUND", 0, -3] => 0,
      ["CEILING", 5, 0] => 0, ["FLOOR", 5, 0] => "#DIV/0!", ["FLOOR", 0, 0] => 0, ["CEILING", 0, -2] => 0, ["FLOOR", 2.5] => 2, ["CEILING", 2.5] => 3,
      ["FACT", 0] => 1, ["FACT", 170] => (1..170).reduce(:*), ["FACT", 171] => "#NUM!", ["FACT", -1] => "#NUM!", ["FACT", 5.9] => 120, ["FACTDOUBLE", 7] => 105, ["FACTDOUBLE", 8] => 384, ["FACTDOUBLE", 0] => 1, ["FACTDOUBLE", -1] => "#NUM!", ["FACTDOUBLE", 301] => "#NUM!",
      ["COMBIN", 5, 0] => 1, ["COMBIN", 5, 5] => 1, ["COMBIN", 5, 6] => "#NUM!", ["COMBIN", 5, -1] => "#NUM!", ["COMBIN", 60, 30] => 118_264_581_564_861_424, ["COMBIN", 30_000, 10_001] => "#NUM!", ["COMBINA", 0, 0] => 1, ["COMBINA", 4, 3] => 20, ["COMBINA", 1, 9] => 1,
      ["MULTINOMIAL", 2, 3, 4] => 1_260, ["MULTINOMIAL", column(2, nil, 3)] => 10, ["GCD", 24, 36, 60] => 12, ["GCD", 0, 5] => 5, ["GCD", 0] => 0, ["GCD", -4, 6] => 2, ["LCM", 4, 6, 10] => 60, ["LCM", 4, 0, 6] => 0, ["LCM", 0, 4] => 0, ["LCM", -4, 6] => 12,
      ["PRODUCT", 2, column(3, "x", 4)] => 24, ["PRODUCT", column("x")] => 0, ["SUMSQ", 3, 4] => 25, ["SUM"] => 0, ["POWER", 2, 0.5] => Math.sqrt(2), ["POWER", 0, 0] => "#NUM!", ["POWER", 0, -1] => "#DIV/0!", ["POWER", 0, 2] => 0, ["POWER", 2, -2] => 0.25, ["POWER", -8, 1 / 3.0] => "#NUM!",
      ["POWER", 2, 1_023] => 2**1_023, ["POWER", 2, 1_024] => "#NUM!", ["POWER", 2, 1_025] => "#NUM!", ["POWER", -3, 3] => -27, ["POWER", 1, 10**9] => 1, ["MOD", -3, 2] => 1, ["MOD", 3, -2] => -1, ["MOD", 3, 0] => "#DIV/0!", ["QUOTIENT", -10, 3] => -3, ["QUOTIENT", 1, 0] => "#DIV/0!",
      ["LOG", 1_000] => 3.0, ["LOG", 8, 2] => 3.0, ["LOG", 81, 3] => 4.0, ["LOG", 5, 1] => "#DIV/0!", ["LOG", 0] => "#NUM!", ["LOG", -5, 3] => "#NUM!", ["ATAN2", -1, 0] => Math::PI, ["ATAN2", 1, 2] => Math.atan(2), ["DEGREES", Math::PI] => 180.0, ["RADIANS", 90] => Math::PI / 2,
      ["COT", 0] => "#DIV/0!", ["CSC", 0] => "#DIV/0!", ["COTH", 0] => "#DIV/0!", ["CSCH", 0] => "#DIV/0!", ["COT", 1] => 1 / Math.tan(1), ["CSC", 1] => 1 / Math.sin(1), ["SEC", 1] => 1 / Math.cos(1), ["SECH", 1] => 1 / Math.cosh(1), ["CSCH", 1] => 1 / Math.sinh(1), ["COTH", 1] => 1 / Math.tanh(1),
      ["SQRTPI", 2] => Math.sqrt(2 * Math::PI), ["SQRT", -1] => "#NUM!", ["SIGN", -2] => -1, ["SIGN", 0] => 0, ["EXP", 1_000] => "#NUM!",
      ["SUMPRODUCT", grid([1, 2], [3, "x"]), grid([5, 6], [7, 8])] => 38, ["SUMPRODUCT", grid([1, 2]), column(1, 2)] => "#VALUE!", ["SUMPRODUCT", 3, 4] => 12
    }
  end

  gives "functions chosen by their number" do
    data = [3, 7, 1, 7, 5]; cells = column(*data); mean = 4.6; spread = data.sum { |x| (x - mean)**2 }
    chosen = [mean, 5, 5, 7, 1, 735, Math.sqrt(spread / 4), Math.sqrt(spread / 5), 23, spread / 4, spread / 5, 5, 7]
    {
      **(1..11).to_h { |number| [["SUBTOTAL", number, cells], chosen[number - 1]] }, **(1..11).to_h { |number| [["SUBTOTAL", number + 100, cells], chosen[number - 1]] },
      **[0, 12, 100, 112, -1].to_h { |number| [["SUBTOTAL", number, cells], "#VALUE!"] }, **(1..13).to_h { |number| [["AGGREGATE", number, 4, cells], chosen[number - 1]] },
      ["AGGREGATE", 14, 4, cells, 2] => 7, ["AGGREGATE", 15, 4, cells, 2] => 3, ["AGGREGATE", 16, 4, cells, 0.375] => 4.0, ["AGGREGATE", 17, 4, cells, 1] => 3.0, ["AGGREGATE", 18, 4, cells, 0.25] => 2.0, ["AGGREGATE", 19, 4, cells, 1] => 2.0,
      **[0, 20].to_h { |number| [["AGGREGATE", number, 4, cells], "#VALUE!"] }, **[-1, 8].to_h { |option| [["AGGREGATE", 9, option, cells], "#VALUE!"] },
      **(0..7).to_h { |option| [["AGGREGATE", 9, option, column(1, error(:div0), 2)], [2, 3, 6, 7].include?(option) ? 3 : "#DIV/0!"] },
      ["AGGREGATE", column(9), column(4), cells, 2] => 25, ["AGGREGATE", 14, 6, column(1, error(:na), 5), column(2)] => 1, ["AGGREGATE", 14, 4, error(:ref), 1] => "#REF!"
    }
  end

  gives "samples" do
    {
      ["MEDIAN", 5, 1, 3] => 3, ["MEDIAN", 5, 1, 3, 4] => 3.5, ["MEDIAN", column("x")] => "#NUM!", ["AVERAGE", column("x")] => "#DIV/0!", ["AVERAGE", 1, true, "3"] => 5 / 3.0, ["AVERAGEA", column(1, true, "3", nil, false)] => 0.5, ["MAXA", column(-1, "x")] => 0, ["MINA", column(1, true)] => 1,
      ["MAXA", column(nil)] => 0, ["MAX", column("x")] => 0, ["MIN", column(4, 2)] => 2, ["COUNT", 1, "2", "x", true, column("2", 3, day(2024, 1, 1), true)] => 5, ["COUNTA", column("", nil, 0, error(:na), false)] => 3, ["COUNTBLANK", column("", nil, 0, " ")] => 2,
      ["MODE.SNGL", 1, 2, 2, 3, 3] => 2, ["MODE.SNGL", 1, 2] => "#N/A", ["MODE.SNGL", column("x")] => "#N/A", ["LARGE", column(1, 5, 3), 3] => 1, ["LARGE", column(1, 5, 3), 4] => "#NUM!", ["LARGE", column(1, 5, 3), 0] => "#NUM!", ["SMALL", column(1, 5, 3), 2] => 3, ["SMALL", column(1, 5, 3), 4] => "#NUM!",
      ["VAR.S", 5] => "#DIV/0!", ["VAR.S", column("x")] => "#DIV/0!", ["VAR.P", 5] => 0.0, ["VAR.P", column("x")] => "#NUM!", ["STDEV.S", 2, 4] => Math.sqrt(2), ["STDEV.P", 2, 4] => 1.0,
      ["RANK", 7, column(7, 5, 7, 9)] => 2, ["RANK.AVG", 7, column(7, 5, 7, 9)] => 2.5, ["RANK.EQ", 7, column(7, 5, 7, 9), 1] => 2, ["RANK.EQ", 9, column(7, 5, 7, 9), 1] => 4, ["RANK.EQ", 1, column(7, 5)] => "#N/A",
      ["PERCENTILE", column(1, 2, 3, 4), 0.3] => 1.9, ["PERCENTILE", column(1, 2, 3, 4), 0] => 1, ["PERCENTILE", column(1, 2, 3, 4), 1] => 4, ["PERCENTILE", column(1, 2, 3, 4), 1.1] => "#NUM!", ["PERCENTILE", column(1, 2), -0.1] => "#NUM!", ["PERCENTILE.EXC", column(1, 2, 3, 4), 0.2] => 1.0, ["PERCENTILE.EXC", column(1, 2, 3, 4), 0.19] => "#NUM!",
      ["PERCENTILE.EXC", column(1, 2, 3, 4), 0.81] => "#NUM!", ["PERCENTILE", column("x"), 0.5] => "#NUM!", ["QUARTILE", column(1, 2, 4, 7, 8, 9, 10, 12), 1] => 3.5, ["QUARTILE.EXC", column(6, 7, 15, 36, 39, 40, 41, 42, 43, 47, 49), 3] => 43.0,
      ["GEOMEAN", 4, 9] => 6.0, ["GEOMEAN", 4, 0] => "#NUM!", ["GEOMEAN", column("x")] => "#NUM!", ["CORREL", column(1, 2, 3), column(2, 4, 7)] => 5 / Math.sqrt(2 * 38 / 3.0), ["CORREL", column(1, 1), column(2, 4)] => "#DIV/0!", ["CORREL", column(1, 2), column(1)] => "#VALUE!", ["CORREL", column("x", 1), column(1, "x")] => "#DIV/0!",
      ["SLOPE", column(3, 5, 100), column(1, 2, "x")] => 2.0, ["INTERCEPT", column(3, 5), column(1, 2)] => 1.0, ["FORECAST", 10, column(3, 5), column(1, 2)] => 21.0, ["RSQ", column(3, 5, 7), column(1, 2, 3)] => 1.0, ["SLOPE", column(3, 5), column(1, 1)] => "#DIV/0!",
      ["FREQUENCY", column(1, 2, 2, 3, 9, "x"), column(2, 1, 2, 5)] => [[2], [1], [0], [1], [1]], ["FREQUENCY", column(1, 2), column(5)] => [[2], [0]]
    }
  end

  gives "logic" do
    na = error(:na); ref = error(:ref)
    {
      ["AND", 1, column("x", nil, 0)] => false, ["AND", column("x")] => "#VALUE!", ["AND", "true", 5] => true, ["OR", "FALSE", 0] => false, ["OR", nil, true] => true, ["XOR", true, true, true] => true, ["XOR", true, true] => false, ["AND", "yes"] => "#VALUE!", ["NOT", day(2024, 1, 1)] => false, ["NOT", nil] => true,
      ["IF", 0, 1] => false, ["IF", "x", 1] => "#VALUE!", ["IFERROR", ref, 3] => 3, ["IFNA", ref, 3] => "#REF!", ["IFNA", na, 3] => 3, ["IFNA", 4, 3] => 4, ["IFS", false, 1, true, 2] => 2, ["IFS", false, 1] => "#N/A", ["IFS", ref, 1, true, 2] => "#REF!", ["IFS", true, 1, ref, 2] => 1,
      ["SWITCH", 2, 1, "a", 2, "b"] => "b", ["SWITCH", 3, 1, "a", 2, "b"] => "#N/A", ["SWITCH", 3, 1, "a", "z"] => "z", ["SWITCH", ref, 1, "a"] => "#REF!", ["SWITCH", 2, na, "a", 2, "b"] => "#N/A", ["SWITCH", 2, 2, "b", na, "a"] => "b", ["SWITCH", "A", "a", 1] => 1, ["CHOOSE", 2, "a", "b"] => "b", ["CHOOSE", 3, "a", "b"] => "#VALUE!", ["CHOOSE", 0, "a"] => "#VALUE!",
      ["CHOOSE", ref, 1] => "#REF!", ["CHOOSE", 1, 5, ref] => 5, ["TYPE", nil] => 1, ["TYPE", "x"] => 2, ["TYPE", false] => 4, ["TYPE", ref] => 16, ["TYPE", column(1, 2)] => 64, ["N", "5"] => 0, ["N", true] => 1, ["N", day(1900, 1, 1)] => 2,
      **{ null: 1, div0: 2, value: 3, ref: 4, name: 5, num: 6, na: 7, spill: 9, calc: 14 }.to_h { |code, number| [["ERROR.TYPE", error(code)], number] }, ["ERROR.TYPE", 5] => "#N/A", ["ISERR", na] => false, ["ISERR", ref] => true, ["ISERROR", na] => true, ["ISNA", ref] => false,
      ["ISEVEN", 2.9] => true, ["ISODD", -3] => true, ["ISNONTEXT", nil] => true, ["ISLOGICAL", 0] => false, ["ISLOGICAL", false] => true, ["ISBLANK", ""] => false, ["AREAS", 5] => "#VALUE!", ["AREAS", column(1)] => 1, ["FORMULATEXT", "=A1"] => "=A1", ["FORMULATEXT", "A1"] => "#N/A", ["FORMULATEXT", 5] => "#N/A"
    }
  end

  gives "text" do
    long = "x" * 32_767
    {
      ["LEFT", "abc"] => "a", ["LEFT", "abc", 9] => "abc", ["LEFT", "abc", 0] => "", ["LEFT", "abc", -1] => "#VALUE!", ["RIGHT", "abc"] => "c", ["RIGHT", "abc", 9] => "abc", ["RIGHT", "abc", 0] => "", ["RIGHT", "abc", 2] => "bc", ["MID", "abc", 2, 9] => "bc", ["MID", "abc", 9, 1] => "", ["MID", "abc", 0, 1] => "#VALUE!", ["MID", "abc", 1, -1] => "#VALUE!",
      ["PROPER", "it's 2nd-hand ÉA"] => "It'S 2Nd-Hand Éa", ["TRIM", "  a   b  "] => "a b", ["TRIM", "\ta "] => "\ta", ["CLEAN", "a\x00\x1Fb\x7F"] => "ab\x7F", ["REPT", "ab", 3] => "ababab", ["REPT", "ab", 0] => "", ["REPT", "ab", -1] => "#VALUE!", ["REPT", "x", 32_767] => long, ["REPT", "x", 32_768] => "#VALUE!",
      ["CONCAT", long, "x"] => "#VALUE!", ["CONCATENATE", long, ""] => long, ["CONCATENATE", "a", 1.5, true, nil, false] => "a1.5TRUEFALSE", ["CONCATENATE", "a", column("b", "c")] => [["ab"], ["ac"]], ["TEXTJOIN", "-", true, "a", nil, column("b", "")] => "a-b", ["TEXTJOIN", "-", false, "a", nil, "b"] => "a--b",
      ["FIND", "b", "abcb"] => 2, ["FIND", "b", "abcb", 3] => 4, ["FIND", "B", "abc"] => "#VALUE!", ["FIND", "", "abc"] => 1, ["FIND", "a", "abc", 0] => "#VALUE!", ["SEARCH", "B?B", "abcb"] => 2, ["SEARCH", "c", "abcc", 4] => 4, ["SEARCH", "~?", "a?"] => 2, ["SEARCH", "~~", "a~"] => 2, ["SEARCH", "a*c", "xabcc"] => 2, ["SEARCH", "z", "a"] => "#VALUE!", ["SEARCH", "a~", "xa~"] => 2,
      ["REPLACE", "abcdef", 2, 3, "-"] => "a-ef", ["REPLACE", "abc", 9, 1, "d"] => "abcd", ["REPLACE", "abc", 1, 0, "d"] => "dabc", ["REPLACE", "abc", 0, 1, "d"] => "#VALUE!", ["REPLACE", long, 1, 0, "d"] => "#VALUE!",
      ["SUBSTITUTE", "aXbXc", "X", "-"] => "a-b-c", ["SUBSTITUTE", "aXbXc", "X", "-", 2] => "aXb-c", ["SUBSTITUTE", "aXbXc", "X", "-", 3] => "aXbXc", ["SUBSTITUTE", "aXb", "X", "-", 0] => "#VALUE!", ["SUBSTITUTE", "abc", "", "-"] => "abc", ["SUBSTITUTE", "a.b", ".", "\\0"] => "a\\0b",
      ["TEXTBEFORE", "a-b-c", "-", 2] => "a-b", ["TEXTBEFORE", "a-b-c", "-", -1] => "a-b", ["TEXTBEFORE", "a-b-c", "-", 3] => "#N/A", ["TEXTBEFORE", "a-b-c", "-", -3] => "#N/A", ["TEXTBEFORE", "a-b-c", "-", 3, 0, 1] => "a-b-c", ["TEXTBEFORE", "a-b-c", "-", -3, 0, 1] => "",
      ["TEXTBEFORE", "aXb", "x"] => "#N/A", ["TEXTBEFORE", "aXb", "x", 1, 1] => "a", ["TEXTBEFORE", "ab", "x", 1, 0, "none"] => "#VALUE!", ["TEXTBEFORE", "ab", "a", 0] => "#VALUE!", ["TEXTAFTER", "a-b-c", "-"] => "b-c", ["TEXTAFTER", "a-b-c", "-", -1] => "c", ["TEXTAFTER", "a-b-c", "-", -3, 0, 1] => "a-b-c", ["TEXTAFTER", "a-b-c", "-", 3, 0, 1] => "", ["TEXTAFTER", "a.b", "."] => "b",
      ["NUMBERVALUE", "2.500,27", ",", "."] => 2_500.27, ["NUMBERVALUE", " 3 50 "] => 350, ["NUMBERVALUE", "9%%"] => 0.0009, ["NUMBERVALUE", "5.E2"] => 500, ["NUMBERVALUE", ""] => 0, ["NUMBERVALUE", "1.2.3"] => "#VALUE!", ["NUMBERVALUE", "1.2,3"] => "#VALUE!", ["NUMBERVALUE", "x"] => "#VALUE!", ["NUMBERVALUE", "1", ".", "."] => "#VALUE!", ["NUMBERVALUE", "1", "", ","] => "#VALUE!", ["NUMBERVALUE", "1,5", ",x", "."] => 1.5,
      ["FIXED", 1_234.567] => "1,234.57", ["FIXED", -1_234.567, 1] => "-1,234.6", ["FIXED", 1_234.567, -2, true] => "1200", ["FIXED", 44.332, nil] => "44.33", ["FIXED", 1, 128] => "#VALUE!", ["FIXED", 0.5, 0] => "1", ["DOLLAR", -1_234.567, -2] => "($1,200)", ["DOLLAR", 0.5] => "$0.50",
      ["VALUE", "1,234.5"] => 1_234.5, ["VALUE", "12,34"] => "#VALUE!", ["VALUE", "50%"] => 0.5, ["VALUE", ".5e1"] => 5.0, ["VALUE", "5.e2"] => 500.0, ["VALUE", "2024-01-02"] => 45_293, ["VALUE", "2024-02-30"] => "#VALUE!", ["VALUE", "1/2/2024 6:00 PM"] => 45_293.75, ["VALUE", "1/2/2024 6:99"] => "#VALUE!", ["VALUE", "12:30 AM"] => 1 / 48.0, ["VALUE", "12:30 pm"] => 25 / 48.0, ["VALUE", "6:00:60"] => "#VALUE!", ["VALUE", "6:60"] => "#VALUE!",
      ["VALUE", "6:00:36"] => 21_636 / 86_400.0, ["VALUE", "2024/1-2"] => "#VALUE!", ["VALUE", "2024-01-02T12:00"] => 45_293.5, ["VALUE", ""] => "#VALUE!", ["CHAR", 65] => "A", ["CHAR", 0] => "#VALUE!", ["CHAR", 256] => "#VALUE!", ["CHAR", 255] => "ÿ", ["CODE", ""] => "#VALUE!", ["UNICHAR", 0] => "#VALUE!", ["UNICHAR", 128_512] => "😀", ["UNICODE", "😀a"] => 128_512, ["T", 5] => "",
      ["EXACT", "a", "A"] => false, ["EXACT", 1, "1"] => true, ["TEXTSPLIT", "a,b;c", ",", ";"] => [["a", "b"], ["c", error(:na)]], ["TEXTSPLIT", "a,b;c", ",", ";", false, 0, "-"] => [["a", "b"], ["c", "-"]], ["TEXTSPLIT", "a,,b", ","] => [["a", "", "b"]], ["TEXTSPLIT", "a,,b", ",", nil, true] => [%w[a b]], ["TEXTSPLIT", "aXbxc", "x", nil, false, 1] => [%w[a b c]],
      ["TEXTSPLIT", "aXbxc", "x"] => [%w[aXb c]], ["TEXTSPLIT", "a.b-c", column(".", "-")] => [%w[a b c]], ["TEXTSPLIT", "a;b", nil, ";"] => [["a"], ["b"]], ["TEXTSPLIT", "a", ""] => "#VALUE!", ["TEXTSPLIT", "a", nil] => "#VALUE!", ["TEXTSPLIT", ",,", ",", nil, true] => "#CALC!", ["TEXTSPLIT", "", ","] => [[""]], ["HYPERLINK", "https://example.test"] => "https://example.test", ["HYPERLINK", "u", 5] => "5"
    }
  end

  it "counts days as a calendar does" do
    random = Random.new(2)
    first = day(1999, 1, 1)
    last_of_month = ->(date) { day(date.year, date.month, -1) }
    thirty = lambda do |from, to, european|
      a, b = from.day, to.day
      b = 30 if b == 31 && (european || a >= 30)
      (to.year - from.year) * 360 + (to.month - from.month) * 30 + b - [a, 30].min
    end
    year_length = lambda do |a, b|
      years = a.year..b.year
      next years.sum { |year| Date.leap?(year) ? 366 : 365 } / years.count.to_f if b > a >> 12

      a.year == b.year ? (Date.leap?(a.year) ? 366 : 365) : (a..b).any? { |date| date.month == 2 && date.day == 29 } ? 366 : 365
    end
    aggregate_failures do
      60.times do
        a, b = Array.new(2) { first + random.rand(random.rand(2).zero? ? 400 : 4_000) }.map { |date| random.rand(3).zero? ? last_of_month.call(date) : date }.sort
        days = (b - a).to_i
        expect([call("DAYS", b, a), call("DAYS", a, b)]).to eq([days, -days])
        [false, true].each { |european| expect(call("DAYS360", a, b, european)).to eq(thirty.call(a, b, european)) }
        months = (1..).find { |count| day(a.year, a.month, 1) >> count > day(b.year, b.month, 1) || ((day(a.year, a.month, 1) >> count) == day(b.year, b.month, 1) && b.day < a.day) } - 1
        years = months / 12
        expect(%w[Y M D ym].map { |unit| call("DATEDIF", a, b, unit) }).to eq([years, months, days, months % 12]), "#{a} to #{b}"
        expect([call("DATEDIF", a, b, "MD"), call("DATEDIF", a, b, "YD")]).to eq([(b - (a >> months)).to_i, (b - (a >> years * 12)).to_i]), "#{a} to #{b}"

        holidays = Array.new(3) { a + random.rand(0..days) }
        { nil => [0, 6], 1 => [6, 0], 2 => [0, 1], 7 => [5, 6], 11 => [0], 12 => [1], 17 => [6], "0000011" => [6, 0], "1000001" => [1, 0], "0010000" => [3] }.each do |code, weekend|
          open = ->(date) { !weekend.include?(date.wday) && !holidays.include?(date) }
          count = (a..b).count(&open)
          expect(call("NETWORKDAYS.INTL", a, b, code, column(*holidays, nil))).to eq(count), "#{a} to #{b}, #{code}"
          expect(call("NETWORKDAYS.INTL", b, a, code, column(*holidays))).to eq(a == b ? count : -count)
          steps = random.rand(1..30)
          expect(call("WORKDAY.INTL", a, steps, code, column(*holidays))).to eq((1..).lazy.map { |ahead| a + ahead }.select(&open).first(steps).last)
          expect(call("WORKDAY.INTL", b, -steps, code, column(*holidays))).to eq((1..).lazy.map { |back| b - back }.select(&open).first(steps).last)
        end
        { 1 => 0, 17 => 0, 2 => 1, 11 => 1, 12 => 2, 13 => 3, 14 => 4, 15 => 5, 16 => 6 }.each do |type, start|
          expect(call("WEEKNUM", b, type)).to eq(1 + (day(b.year, 1, 2)..b).count { |date| date.wday == start }), "#{b}, #{type}"
        end
        expect([call("WEEKNUM", b, 21), call("ISOWEEKNUM", b)]).to eq([b.cweek] * 2)
        expect([1, 2, 3, *11..17].map { |type| call("WEEKDAY", b, type) }).to eq([b.wday + 1, b.cwday, b.cwday - 1, *(1..7).map { |start| (b.wday - start) % 7 + 1 }])
        [thirty.call(a, b, false) / 360.0, days / year_length.call(a, b).to_f, days / 360.0, days / 365.0, thirty.call(a, b, true) / 360.0].each_with_index do |share, basis|
          expect(call("YEARFRAC", b, a, basis)).to near(share), "#{a} to #{b}, #{basis}"
        end
      end
    end
  end

  gives "dates and times" do
    morning = Time.new(2024, 3, 5, 9, 8, 7)
    {
      ["DATE", 2024, 14, -1] => day(2025, 1, 30), ["DATE", 0, 1, 1] => day(1900, 1, 1), ["DATE", 1899, 1, 1] => day(3799, 1, 1), ["DATE", 1900, 0, 1] => day(1899, 12, 1), ["DATE", 2024, -11, 1] => day(2023, 1, 1), ["DATEVALUE", "1/2/2024 13:00"] => 45_293, ["DATEVALUE", "3 Feb 2024"] => 45_325, ["DATEVALUE", "x"] => "#VALUE!",
      ["EDATE", day(2024, 1, 31), 1] => day(2024, 2, 29), ["EDATE", day(2024, 1, 31), -2] => day(2023, 11, 30), ["EOMONTH", day(2024, 1, 31), 1] => day(2024, 2, 29), ["EOMONTH", day(2024, 12, 5), 0] => day(2024, 12, 31), ["YEAR", 0] => 1899, ["YEAR", -1] => "#NUM!", ["YEAR", 2_958_465] => 9999, ["YEAR", 2_958_466] => "#NUM!", ["MONTH", 45_293.9] => 1, ["DAY", "2024-05-06"] => 6,
      ["HOUR", morning] => 9, ["MINUTE", morning] => 8, ["SECOND", morning] => 7, ["HOUR", 0.99999999] => 0, ["MINUTE", 0.5 + 59.6 / 86_400] => 1, ["HOUR", DateTime.new(2024, 1, 1, 18)] => 18, ["HOUR", day(2024, 1, 1)] => 0, ["TIME", 27, 0, 0] => 0.125, ["TIME", 0, -1, 0] => 1_439 / 1_440.0, ["TIME", 1, 2, 3] => 3_723 / 86_400.0, ["TIMEVALUE", "6:35 PM"] => 1_115 / 1_440.0, ["TIMEVALUE", "6:35:30"] => 23_730 / 86_400.0,
      ["SUM", column(DateTime.new(2024, 1, 1, 6), Time.new(2024, 1, 1, 12), day(1900, 1, 1))] => 2 * 45_292 + 2.75, ["WEEKDAY", 5, 4] => "#NUM!", ["WEEKDAY", 5, 18] => "#NUM!", ["WEEKNUM", 5, 3] => "#NUM!", ["YEARFRAC", 5, 6, 5] => "#NUM!", ["YEARFRAC", 5, 6, -1] => "#NUM!", ["DATEDIF", 6, 5, "d"] => "#NUM!", ["DATEDIF", 5, 6, "x"] => "#NUM!",
      **[0, 8, 10, 18].to_h { |code| [["NETWORKDAYS.INTL", 5, 6, code], "#NUM!"] }, ["NETWORKDAYS.INTL", 5, 6, "000002x"] => "#VALUE!", ["NETWORKDAYS.INTL", 5, 6, "1111111"] => 0, ["WORKDAY.INTL", 5, 6, "1111111"] => "#VALUE!", ["WORKDAY", 1, -5] => "#NUM!", ["WORKDAY", 2_958_465, 5] => "#NUM!", ["WORKDAY", 45_293, 0] => day(2024, 1, 2), ["NETWORKDAYS", 45_293, 45_299, 45_294] => 4
    }
  end

  it "finds cells as a search over all of them does" do
    random = Random.new(4)
    kind = ->(v) { v.is_a?(Numeric) ? 0 : v.is_a?(String) ? 1 : 2 }
    plain = ->(v) { v.is_a?(String) ? v.downcase : v == true ? 1 : v == false ? 0 : v }
    order = ->(a, b) { plain.call(a) <=> plain.call(b) if !a.nil? && kind.call(a) == kind.call(b) }
    pool = [1, 2, 3, 2.5, -1, "a", "B", "b", "ab", "É", "é", true, false, nil]
    aggregate_failures do
      120.times do |round|
        cells = Array.new(round.odd? ? 5 : 40) { pool.sample(random: random) }
        cells = cells.compact.sort_by { |v| [kind.call(v), plain.call(v)] } if round % 4 < 2
        next if cells.length < 4

        values = column(*cells); across = grid(cells); numbers = cells.each_index.to_a
        table = cells.zip(numbers).map { |cell, i| [cell, i, -i] }
        2.times do
          wanted = pool.compact.sample(random: random)
          equal, up_to, from = [[0], [-1, 0], [0, 1]].map { |signs| numbers.select { |i| signs.include?(order.call(cells[i], wanted)) } }
          found = ->(index) { index ? index + 1 : "#N/A" }
          about = "#{wanted.inspect} in #{cells}"
          expect(call("MATCH", wanted, values, 0)).to eq(found.call(equal.first)), about
          expect(call("MATCH", wanted, across)).to eq(found.call(up_to.last)), about
          expect(call("MATCH", wanted, values, -1)).to eq(found.call(from.last)), about
          expect(call("XMATCH", wanted, values, 0, -1)).to eq(found.call(equal.last)), about
          above = from.map { |i| plain.call(cells[i]) }.min; below = up_to.map { |i| plain.call(cells[i]) }.max
          expect(call("XMATCH", wanted, values, 1)).to eq(found.call(from.find { |i| plain.call(cells[i]) == above })), about
          expect(call("XMATCH", wanted, values, -1, -1)).to eq(found.call(up_to.reverse.find { |i| plain.call(cells[i]) == below })), about

          rows = grid(*table); columns = grid(*table.transpose)
          expect([call("VLOOKUP", wanted, rows, 2, false), call("HLOOKUP", wanted, columns, 3, false)]).to eq(equal.empty? ? ["#N/A"] * 2 : [equal.first, -equal.first]), about
          close = equal.first || up_to.last
          expect([call("VLOOKUP", wanted, rows, 3), call("HLOOKUP", wanted, columns, 2)]).to eq(close ? [-close, close] : ["#N/A"] * 2), about
          expect([call("LOOKUP", wanted, values, column(*numbers)), call("LOOKUP", wanted, columns)]).to eq(up_to.empty? ? ["#N/A"] * 2 : [up_to.last, -up_to.last]), about
          expect(call("XLOOKUP", wanted, values, rows, "none")).to eq(equal.empty? ? "none" : grid(table[equal.first])), about
          expect(call("XLOOKUP", wanted, across, columns)).to eq(equal.empty? ? "#N/A" : column(*table[equal.first])), about

          expect(call("COUNTIF", values, wanted)).to eq(equal.length), about
          expect(call("COUNTIF", values, "<>#{wanted}")).to eq(cells.length - equal.length), about
          next if kind.call(wanted) == 2

          { "<" => up_to - equal, "<=" => up_to, ">" => from - equal, ">=" => from, "=" => equal }.each do |operator, list|
            expect(call("SUMIF", values, "#{operator}#{wanted}", column(*numbers))).to eq(list.sum), "#{operator}#{about}"
          end
          later = equal.select { |i| i > 2 }
          expect(call("MAXIFS", column(*numbers), values, wanted, column(*numbers), ">2")).to eq(later.max || 0), about
          expect(call("AVERAGEIFS", column(*numbers), column(*numbers), ">2", values, wanted)).to eq(later.empty? ? "#DIV/0!" : later.sum.to_f / later.length), about
        end
      end
    end
  end

  gives "criteria at the limits" do
    many = column(*Array.new(40) { |i| i.odd? ? i.to_s : i }); words = column("", nil, "a*c", "abc", "~", "TRUE", true, 0, "0")
    {
      ["COUNTIF", many, 3] => 1, ["COUNTIF", many, "=4"] => 1, ["COUNTIF", words, ""] => 2, ["COUNTIF", words, "="] => 2, ["COUNTIF", words, "<>"] => 7, ["COUNTIF", words, "a~*c"] => 1, ["COUNTIF", words, "A*C"] => 2, ["COUNTIF", words, "~~"] => 1, ["COUNTIF", words, "true"] => 2, ["COUNTIF", words, nil] => 2, ["COUNTIF", words, "?"] => 2,
      ["COUNTIF", column(error(:na), 1), "<>5"] => 1, ["COUNTIF", column(error(:na), "#N/A"), "#N/A"] => 1, ["SUMIF", column(1, 2), 2, column(5, error(:ref))] => "#REF!", ["SUMIF", column(1, 2), 1, column(5, error(:ref))] => 5, ["COUNTIFS", column(1, 2), 1, column(1), 1] => "#VALUE!", ["COUNTIFS", column(1, 2), 1, column(1, 2)] => "#VALUE!", ["MINIFS", column(4, 3), column(1, 1), 2] => 0,
      ["MINIFS", column(4, 3), column(1, 1), 1] => 3, ["AVERAGEIF", column(1, 2, 3), ">1"] => 2.5, ["AVERAGEIF", column(1), 2] => "#DIV/0!", ["SUMIF", column(day(2024, 1, 1), 5), day(2024, 1, 1)] => 45_292
    }
  end

  gives "lookups at the limits" do
    square = grid([1, 2], [3, 4])
    {
      ["MATCH", nil, column(1, nil, 0), 0] => 3, ["MATCH", nil, column(nil, -1, 1)] => 2, ["MATCH", "a?", column("b", "AX"), 0] => 2, ["MATCH", 0.1 + 0.2, column(1, 0.3), 0] => 2, ["XMATCH", "a?", column("ax", "a?"), 0] => 2, ["XMATCH", "a?", column("ab", "a?"), 2] => 1, ["XMATCH", "a?", column("ab", "a?"), 2, -1] => 2, ["XMATCH", 1, column(1), 3] => "#VALUE!", ["XMATCH", 1, column(1), 0, 0] => "#VALUE!",
      ["XMATCH", 1, column(1, 1), 0, 2] => 1, ["XMATCH", 1, column(1, 1), 0, -2] => 1, ["XMATCH", 5, column("x"), 1] => "#N/A", ["VLOOKUP", 1, grid([1, 2]), 0] => "#VALUE!", ["VLOOKUP", 1, grid([1, 2]), 3] => "#REF!", ["VLOOKUP", "a*", grid(["abc", 2]), 2, false] => 2, ["VLOOKUP", "a*", grid(["abc", 2]), 2, true] => "#N/A",
      ["XLOOKUP", 1, square, column(1, 2)] => "#VALUE!", ["XLOOKUP", 1, column(1, 2), column(1)] => "#VALUE!", ["XLOOKUP", 1, error(:ref), column(1)] => "#REF!", ["XLOOKUP", 1, column(1), column(1), error(:ref)] => 1, ["XLOOKUP", 2, column(1), column(1), error(:ref)] => "#REF!", ["LOOKUP", 5, grid([1, 2, 9], [7, 8, 9])] => 8, ["LOOKUP", 0, column(1)] => "#N/A",
      ["INDEX", square, 2, 1] => 3, ["INDEX", square, 0, 2] => [[2], [4]], ["INDEX", square, 2, 0] => [[3, 4]], ["INDEX", grid([1, 2, 3]), 2] => 2, ["INDEX", square, 2] => 3, ["INDEX", square, 1, 3] => "#REF!", ["INDEX", square, 3, 1] => "#REF!", ["INDEX", square, -1, 1] => "#VALUE!", ["INDEX", square, 1, -1] => "#VALUE!",
      ["ADDRESS", 2, 3] => "$C$2", ["ADDRESS", 2, 3, 2] => "C$2", ["ADDRESS", 2, 3, 3] => "$C2", ["ADDRESS", 2, 3, 4] => "C2", ["ADDRESS", 2, 3, 1, false] => "R2C3", ["ADDRESS", 2, 3, 2, false] => "R2C[3]", ["ADDRESS", 2, 3, 3, false] => "R[2]C3", ["ADDRESS", 2, 3, 4, false] => "R[2]C[3]", ["ADDRESS", 2, 3, 5] => "#VALUE!", ["ADDRESS", 2, 3, 0] => "#VALUE!",
      ["ADDRESS", 0, 3] => "#VALUE!", ["ADDRESS", 2, 0] => "#VALUE!", ["ADDRESS", 2, 16_384] => "$XFD$2", ["ADDRESS", 2, 16_385] => "#VALUE!", ["ADDRESS", 2, 3, 1, true, "My Sheet"] => "'My Sheet'!$C$2", ["ADDRESS", 2, 3, 1, true, "Data"] => "Data!$C$2"
    }
  end

  it "arranges arrays as their rows are arranged" do
    random = Random.new(6)
    na = error(:na)
    slices = { "TAKE" => ->(list, count) { count.negative? ? list.last(-count) : list.first(count) }, "DROP" => ->(list, count) { count.negative? ? list.reverse.drop(-count).reverse : list.drop(count) } }
    fill = ->(lines, size) { lines.map { |line| line + [na] * (size - line.length) } }
    fold = ->(row) { row.map { |cell| cell.is_a?(String) ? cell.downcase : cell } }
    rank = ->(cell) { cell == true ? [2, 1] : cell.is_a?(String) ? [1, cell.downcase] : [0, cell] }
    # Blanks come last in either direction.
    sorted = lambda do |items, *keys|
      items.each_index.sort do |a, b|
        keys.map { |list, way| list[a].nil? || list[b].nil? ? (list[a].nil? ? 1 : 0) <=> (list[b].nil? ? 1 : 0) : (rank.call(list[a]) <=> rank.call(list[b])) * way }.find(&:nonzero?) || a <=> b
      end.map { |i| items[i] }
    end
    aggregate_failures do
      60.times do
        height, width = random.rand(2..5), random.rand(1..4)
        rows = Array.new(height) { Array.new(width) { [1, 2, 3, "a", "A", "b", true, nil].sample(random: random) } }
        array, turned = grid(*rows), grid(*rows.transpose)
        result = ->(lines) { lines.empty? || lines.first.empty? ? "#CALC!" : grid(*lines) }
        r, c = random.rand(-6..6), random.rand(-5..5)
        slices.each do |name, slice|
          kept = slice.call(rows, r)
          expect(call(name, array, r)).to eq(result.call(kept)), "#{name} #{r} of #{rows}"
          expect(call(name, array, r, c)).to eq(result.call(kept.map { |row| slice.call(row, c) })), "#{name} #{r}, #{c} of #{rows}"
          expect(call(name, array, nil, c)).to eq(result.call(rows.map { |row| slice.call(row, c) }))
        end
        other = Array.new(random.rand(1..4)) { [9, 8] }
        expect(call("VSTACK", array, grid(*other), 5)).to eq(grid(*fill.call(rows + other + [[5]], [width, 2].max)))
        expect(call("HSTACK", turned, grid(*other.transpose), 5)).to eq(grid(*fill.call(rows + other + [[5]], [width, 2].max).transpose))
        chosen = Array.new(3) { random.rand(1..height) * [1, -1].sample(random: random) }
        picked = chosen.map { |i| rows[i.positive? ? i - 1 : i] }
        expect(call("CHOOSEROWS", array, chosen[0], column(*chosen.drop(1)))).to eq(grid(*picked))
        expect(call("CHOOSECOLS", turned, *chosen)).to eq(grid(*picked.transpose))
        flat = rows.flatten(1); count = random.rand(1..6)
        expect(call("TOCOL", array, 1)).to eq(result.call(flat.compact.zip))
        expect(call("TOROW", array, 0, true)).to eq(grid(rows.transpose.flatten(1)))
        lines = flat.each_slice(count).to_a.then { |list| list.map { |line| line + ["-"] * (list.first.length - line.length) } }
        expect(call("WRAPROWS", column(*flat), count, "-")).to eq(grid(*lines))
        expect(call("WRAPCOLS", grid(flat), count, "-")).to eq(grid(*lines.transpose))
        expect(call("EXPAND", array, height + 1, width + 2, 0)).to eq(grid(*rows.map { |row| row + [0, 0] }, [0] * (width + 2)))
        expect(call("EXPAND", array, nil, width + 1)).to eq(grid(*rows.map { |row| row + [na] }))
        expect(call("TRANSPOSE", array)).to eq(turned)

        groups = rows.group_by(&fold).values; once = groups.select(&:one?).map(&:first)
        expect(call("UNIQUE", array)).to eq(grid(*groups.map(&:first)))
        expect(call("UNIQUE", array, false, true)).to eq(result.call(once))
        expect(call("UNIQUE", turned, true)).to eq(grid(*groups.map(&:first).transpose))

        index = random.rand(1..width); way = [1, -1].sample(random: random)
        values = rows.map { |row| row[index - 1] }; second = Array.new(height) { random.rand(3) }
        expect(call("SORT", array, index, way)).to eq(grid(*sorted.call(rows, [values, way]))), "column #{index}, #{way} of #{rows}"
        expect(call("SORT", turned, index, way, true)).to eq(grid(*sorted.call(rows, [values, way]).transpose))
        expect(call("SORTBY", array, column(*second), way, column(*values))).to eq(grid(*sorted.call(rows, [second, way], [values, 1]))), "#{second}, #{way}, then #{values} of #{rows}"
        expect(call("SORTBY", turned, grid(second), -1, grid(values), way)).to eq(grid(*sorted.call(rows, [second, -1], [values, way]).transpose))
        mask = second.map(&:positive?); kept = rows.select.with_index { |_, i| mask[i] }
        expect(call("FILTER", array, column(*mask), "none")).to eq(kept.empty? ? "none" : grid(*kept))
        expect(call("FILTER", turned, grid(mask))).to eq(kept.empty? ? "#CALC!" : grid(*kept.transpose))
      end
    end
  end

  gives "arrays at the limits" do
    blank = grid([nil, nil, nil], [nil, 1, nil], [nil, nil, nil])
    {
      ["TRIMRANGE", blank] => [[1]], ["TRIMRANGE", blank, 0, 0] => blank.rows, ["TRIMRANGE", blank, 1, 2] => [[nil, 1], [nil, nil]], ["TRIMRANGE", blank, 2, 1] => [[nil, nil], [1, nil]], ["TRIMRANGE", column(nil, nil)] => "#REF!", ["TRIMRANGE", blank, 4] => "#VALUE!", ["TRIMRANGE", blank, 0, -1] => "#VALUE!",
      ["SEQUENCE", 2, 3] => [[1, 2, 3], [4, 5, 6]], ["SEQUENCE", 2, 2, 10, -5] => [[10, 5], [0, -5]], ["SEQUENCE", 0] => "#NUM!", ["SEQUENCE", 1, 0] => "#NUM!", ["SEQUENCE", 1_001, 1_000] => "#NUM!", ["SORT", column(1), 0] => "#VALUE!", ["SORT", column(1), 2] => "#VALUE!", ["SORT", column(1, 2), 1, 0] => "#VALUE!", ["SORT", column(1, 2), 1, 2] => "#VALUE!", ["SORTBY", column(1, 2, 3), column(1, 2)] => "#VALUE!",
      ["CHOOSEROWS", column(1), 0] => "#VALUE!", ["CHOOSEROWS", column(1), 2] => "#VALUE!", ["CHOOSEROWS", column(1), -2] => "#VALUE!", ["TOCOL", column(1), 4] => "#VALUE!", ["TOCOL", column(1), -1] => "#VALUE!", ["TOCOL", column(1, nil, error(:na)), 2] => [[1], [nil]], ["TOCOL", column(1, nil, error(:na)), 3] => [[1]], ["TOROW", column(nil), 1] => "#CALC!",
      ["WRAPROWS", grid([1, 2], [3, 4]), 2] => "#VALUE!", ["WRAPROWS", column(1), 0] => "#NUM!", ["WRAPROWS", column(1, 2, 3), 2] => [[1, 2], [3, error(:na)]], ["EXPAND", grid([1, 2]), 1, 1] => "#VALUE!", ["EXPAND", column(1, 2), 1] => "#VALUE!", ["EXPAND", column(1), 1_001, 1_000] => "#NUM!", ["FILTER", column(1, 2), column(1, 0, 1)] => "#VALUE!", ["FILTER", column(1, 2), column(error(:ref), 1)] => "#REF!", ["FILTER", column(1, 2), column("x", 1)] => "#VALUE!",
      ["UNIQUE", column(1), 2] => "#VALUE!", ["UNIQUE", column(1, 1.0, true)] => [[1], [true]], ["UNIQUE", column(1, 1), 0, 1] => "#CALC!", ["ROWS", 5] => 1, ["COLUMNS", grid([1, 2])] => 2, ["ROWS", column(1, 2)] => 2, ["SUM", column(error(:ref))] => "#REF!", ["ABS", column(-1, "x", error(:na))] => [[1], [error(:value)], [error(:na)]], ["MOD", column(5, 6), grid([2, 4])] => [[1, 1], [0, 2]], ["PI", 1] => "#VALUE!", ["NOPE"] => "#NAME?"
    }
  end

  it "pays off a loan step by step" do
    aggregate_failures do
      [[0.01, 24, 5_000.0, 0.0], [0.015, 10, -300.0, 800.0], [0.0, 8, 400.0, 100.0], [-0.02, 6, 900.0, 0.0]].product([0, 1]).each do |(rate, periods, present, future), timing|
        payment = call("PMT", rate, periods, present, future, timing)
        # What is owed grows by the interest; each payment is made after that, or before it.
        balance = present; grown = 0.0; interests = []
        periods.times do
          # A payment in advance covers the interest that the period before added.
          interests << (timing == 1 ? -grown : -balance * rate)
          balance += payment if timing == 1
          grown = balance * rate
          balance += grown
          balance += payment if timing.zero?
        end
        about = "#{rate}, #{present}, #{timing}"
        expect(balance).to be_within(1e-8).of(-future), about
        expect(call("FV", rate, periods, payment, present, timing)).to be_within(1e-8).of(future), about
        expect(call("PV", rate, periods, payment, future, timing)).to near(present, 1e-10), about
        expect(call("NPER", rate, payment, present, future, timing)).to near(periods.to_f, 1e-9), about
        expect(call("RATE", periods, payment, present, future, timing, 0.02)).to be_within(1e-8).of(rate), about
        interests.each_with_index do |interest, index|
          expect(call("IPMT", rate, index + 1, periods, present, future, timing)).to be_within(1e-9).of(interest), "interest #{index + 1} of #{about}"
          expect(call("PPMT", rate, index + 1, periods, present, future, timing)).to be_within(1e-9).of(payment - interest), "principal #{index + 1} of #{about}"
        end
        next unless rate.positive? && future.zero?

        expect(call("CUMIPMT", rate, periods, present, 2, 5, timing)).to be_within(1e-9).of(interests[1..4].sum)
        expect(call("CUMPRINC", rate, periods, present, 1, periods, timing)).to be_within(1e-8).of(-present)
      end
    end
  end

  gives "money at the limits" do
    flows = [-1_000, 300, 400, 500]; dates = column(45_000, 45_100, 45_400, 45_800); year = column(45_000, 45_365)
    # The first year has 7 months, and the rate is 1 - (100_000 / 1_000_000) ** (1 / 6).
    first = 1_000_000 * 0.319 * 7 / 12
    {
      ["NPV", 0.1, column(*flows)] => flows.each_with_index.sum { |x, i| x / 1.1**(i + 1) }, ["SLN", 10_000, 1_000, 5] => 1_800.0, ["SLN", 1, 0, 0] => "#DIV/0!", ["SYD", 10_000, 1_000, 5, 1] => 3_000.0, ["SYD", 10_000, 1_000, 5, 5] => 600.0,
      ["DDB", 2_400, 300, 10, 1] => 480.0, ["DDB", 2_400, 300, 10, 10] => 22.1225472, ["DDB", 2_400, 300, 10, 2, 1.5] => 306.0, ["DDB", 100, 90, 5, 1] => 10.0, ["DDB", 100, 90, 5, 2] => 0.0, ["DDB", 100, 90, 5, 6] => "#NUM!", ["DDB", 100, 90, 5, 0] => "#NUM!", ["DDB", -1, 0, 5, 1] => "#NUM!", ["DDB", 1, -1, 5, 1] => "#NUM!", ["DDB", 1, 0, 0, 1] => "#NUM!", ["DDB", 1, 0, 5, 1, 0] => "#NUM!", ["DDB", 0, 0, 5, 1] => 0.0,
      ["DB", 1_000_000, 100_000, 6, 1, 7] => first, ["DB", 1_000_000, 100_000, 6, 2, 7] => (1_000_000 - first) * 0.319, ["DB", 1_000_000, 100_000, 6, 7, 7] => (1_000_000 - first) * 0.681**5 * 0.319 * 5 / 12, ["DB", 1_000_000, 100_000, 6, 8, 7] => "#NUM!", ["DB", 1_000_000, 100_000, 6, 7] => "#NUM!", ["DB", 1_000_000, 100_000, 6, 6] => 1_000_000 * 0.681**5 * 0.319, ["DB", 100, 0, 5, 1] => 100.0,
      ["DB", 100, 100, 5, 1] => "#NUM!", ["DB", 0, 0, 5, 1] => "#NUM!", ["DB", 100, -1, 5, 1] => "#NUM!", ["DB", 100, 1, 0, 1] => "#NUM!", ["DB", 100, 1, 5, 0] => "#NUM!", ["DB", 100, 1, 5, 1, 0] => "#NUM!", ["DB", 100, 1, 5, 1, 13] => "#NUM!", ["EFFECT", 0.0525, 4] => (1 + 0.0525 / 4)**4 - 1, ["NOMINAL", (1 + 0.0525 / 4)**4 - 1, 4] => 0.0525,
      ["IRR", column(-100, 110)] => 0.1, ["IRR", column(100, 110)] => "#NUM!", ["IRR", column(5)] => "#NUM!", ["IRR", column(-100, 60, 60), 0.5] => (0.6 + Math.sqrt(0.36 + 2.4)) / 2 - 1, ["MIRR", column(-100, 50, 80), 0.1, 0.2] => Math.sqrt((50 * 1.2 + 80) / 100) - 1, ["MIRR", column(-100, -50, 200), 0.1, 0.2] => Math.sqrt(200 / (100 + 50 / 1.1)) - 1,
      ["XNPV", 0.1, column(*flows), dates] => [0, 100, 400, 800].zip(flows).sum { |days, x| x / 1.1**(days / 365.0) }, ["XNPV", -1, column(*flows), dates] => "#NUM!", ["XNPV", 0.1, column(1), dates] => "#NUM!", ["XNPV", 0.1, column(1, 2), column(5, 4)] => "#NUM!", ["XIRR", column(-100, 110), year] => 0.1, ["XIRR", column(-100, 110), year, nil] => 0.1, ["XIRR", column(-100, 10), year] => -0.9,
      ["XIRR", column(100, 110), year] => "#NUM!", ["XIRR", column(-100, -110), year] => "#NUM!", ["XIRR", column(-100, 110), year, -1] => "#NUM!", ["RATE", 1, -110, 100] => 0.1, ["RATE", 4, 0, 0] => 0.1, ["RATE", 4, 100, 100] => "#NUM!", ["NPER", 0, -100, 1_000] => 10.0, ["NPER", 0, 0, 1_000] => "#DIV/0!", ["PMT", 0, 0, 5] => "#DIV/0!", ["IPMT", 0.1, 0, 5, 100] => "#NUM!", ["IPMT", 0.1, 6, 5, 100] => "#NUM!",
      ["CUMIPMT", 0, 5, 100, 1, 2, 0] => "#NUM!", ["CUMIPMT", 0.1, 5, 0, 1, 2, 0] => "#NUM!", ["CUMIPMT", 0.1, 5, 100, 0, 2, 0] => "#NUM!", ["CUMIPMT", 0.1, 5, 100, 3, 2, 0] => "#NUM!", ["CUMIPMT", 0.1, 5, 100, 1, 6, 0] => "#NUM!", ["CUMIPMT", 0.1, 5, 100, 1, 2, 2] => "#NUM!", ["CUMIPMT", 0.1, 200_000, 100, 1, 100_001, 0] => "#NUM!"
    }
  end

  it "registers functions" do
    registry = functions.dup
    registry.register("twice", arity: [1, 3]) { |x, *| x * 2 }
    registry.register("many", arity: nil, volatile: 1) { |*xs| xs.length }
    bodies = {
      "#VALUE!" => [-> { Integer("x") }, -> { [].fetch(1) }, -> { 1 + nil }, -> { "é".encode("US-ASCII") }], "#DIV/0!" => [-> { 1 / 0 }],
      "#NUM!" => [-> { Math.sqrt(-1) }, -> { raise RangeError }, -> { Float::NAN }, -> { 2**1_024 }, -> { Complex(1, 1) }]
    }
    aggregate_failures do
      expect([registry.call("TWICE", 4), registry.call("Twice", 4, 5), registry.call(:twice, 4, 5, 6)]).to eq([8, error(:value), 8])
      expect((0..3).map { |count| registry["twice"].accepts?(count) }).to eq([false, true, false, true])
      expect(registry.call("MANY", *1..300)).to eq(300)
      expect([registry["many"].volatile, registry["twice"].volatile, registry["TWICE"].name]).to eq([true, false, "TWICE"])
      expect([functions["TWICE"], registry.size - functions.size]).to eq([nil, 2])
      expect(registry.names).to eq(registry.map(&:name).sort).and be_frozen
      expect { registry.register("X", arity: 1) }.to raise_error(ArgumentError, /block/)
      ["1A", "A B", "", "a-b"].each { |name| expect { registry.register(name, arity: 1) { 1 } }.to raise_error(ArgumentError, /invalid/) }
      expect { registry.register("sum", arity: 1) { 1 } }.to raise_error(ArgumentError, /already registered: SUM/)
      bodies.flat_map { |expected, list| list.map { |body| [expected, body] } }.each_with_index do |(expected, body), index|
        registry.register("FAILS#{index}", arity: 0) { body.call }
        expect(registry.call("FAILS#{index}").to_s).to eq(expected), "body #{index}"
      end
    end
  end
end
