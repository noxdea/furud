# frozen_string_literal: true

# Checks units, number bases, matrices, complex numbers, and Bessel functions against their definitions.
RSpec.describe "Definitions" do
  functions = Furud::Functions.standard
  define_method(:call) do |name, *args|
    value = functions.call(name, *args)
    value.is_a?(Furud::ErrorValue) ? value.to_s : value
  end

  def near(value, share = 1e-12) = be_within([value.abs * share, 1e-14].max).of(value)
  def grid(*rows) = Furud::ArrayValue.new(rows: rows)

  def self.gives(description, cases)
    it description do
      aggregate_failures do
        cases.each do |args, expected|
          actual = call(*args)
          actual = actual.rows if expected.is_a?(Array)
          expect(actual).to(expected.is_a?(Float) ? near(expected, 1e-11) : eq(expected), "#{args.inspect} gave #{actual.inspect}, expected #{expected.inspect}")
        end
      end
    end
  end

  it "converts units by how they are defined" do
    pound = 0.45359237; foot = 0.3048; gravity = 9.80665; gallon = 231 * 0.0254**3 * 1_000; survey = 1_200 / 3_937.0
    {
      ["sg", "kg"] => pound * gravity / foot, ["lbm", "kg"] => pound, ["u", "g"] => 1.6605390666e-24, ["lbm", "ozm"] => 16, ["lbm", "grain"] => 7_000, ["cwt", "lbm"] => 100, ["shweight", "lbm"] => 100,
      ["uk_cwt", "lbm"] => 112, ["lcwt", "lbm"] => 112, ["stone", "lbm"] => 14, ["ton", "lbm"] => 2_000, ["uk_ton", "lbm"] => 2_240, ["LTON", "lbm"] => 2_240,
      ["mi", "ft"] => 5_280, ["Nmi", "m"] => 1_852, ["ft", "in"] => 12, ["yd", "ft"] => 3, ["ft", "m"] => foot, ["m", "ang"] => 10_000_000_000, ["ell", "in"] => 45, ["ly", "m"] => 299_792_458 * 365.25 * 86_400,
      ["parsec", "m"] => 648_000 / Math::PI * 149_597_870_700, ["pc", "parsec"] => 1, ["in", "Picapt"] => 72, ["in", "Pica"] => 72, ["in", "pica"] => 6, ["survey_mi", "m"] => 5_280 * survey,
      ["yr", "day"] => 365.25, ["d", "hr"] => 24, ["day", "d"] => 1, ["hr", "mn"] => 60, ["min", "mn"] => 1, ["mn", "sec"] => 60, ["sec", "s"] => 1,
      ["atm", "Pa"] => 101_325, ["at", "atm"] => 1, ["p", "Pa"] => 1, ["mmHg", "Pa"] => 133.322, ["psi", "Pa"] => pound * gravity / 0.0254**2, ["atm", "Torr"] => 760,
      ["N", "dyn"] => 100_000, ["dy", "dyn"] => 1, ["lbf", "N"] => pound * gravity, ["pond", "N"] => gravity / 1_000,
      ["J", "e"] => 10_000_000, ["c", "J"] => 4.184, ["cal", "J"] => 4.1868, ["eV", "J"] => 1.602176634e-19, ["ev", "eV"] => 1, ["HPh", "J"] => 550 * foot * pound * gravity * 3_600, ["hh", "HPh"] => 1, ["Wh", "J"] => 3_600,
      ["wh", "Wh"] => 1, ["flb", "J"] => foot * pound * gravity, ["BTU", "J"] => 1_055.05585262, ["btu", "BTU"] => 1,
      ["HP", "W"] => 550 * foot * pound * gravity, ["h", "HP"] => 1, ["PS", "W"] => 75 * gravity, ["w", "W"] => 1, ["T", "ga"] => 10_000,
      ["gal", "l"] => gallon, ["gal", "qt"] => 4, ["gal", "pt"] => 8, ["us_pt", "pt"] => 1, ["gal", "cup"] => 16, ["gal", "oz"] => 128, ["gal", "tbs"] => 256, ["gal", "tsp"] => 768, ["l", "tspm"] => 200, ["uk_gal", "l"] => 4.54609,
      ["uk_gal", "uk_qt"] => 4, ["uk_gal", "uk_pt"] => 8, ["L", "l"] => 1, ["lt", "l"] => 1, ["m3", "l"] => 1_000, ["m^3", "m3"] => 1, ["ft3", "in3"] => 1_728, ["ft^3", "ft3"] => 1, ["in^3", "in3"] => 1, ["gal", "in3"] => 231,
      ["yd3", "ft3"] => 27, ["yd^3", "yd3"] => 1, ["barrel", "gal"] => 42, ["bushel", "in3"] => 2_150.42,
      ["ha", "m2"] => 10_000, ["m^2", "m2"] => 1, ["ar", "m2"] => 100, ["ft2", "in2"] => 144, ["ft^2", "ft2"] => 1, ["in^2", "in2"] => 1, ["ft2", "m2"] => foot**2, ["yd2", "ft2"] => 9, ["yd^2", "yd2"] => 1, ["mi2", "uk_acre"] => 640, ["mi^2", "mi2"] => 1,
      ["uk_acre", "yd2"] => 4_840, ["us_acre", "m2"] => 43_560 * survey**2, ["byte", "bit"] => 8,
      ["m/s", "m/h"] => 3_600, ["m/sec", "m/s"] => 1, ["m/hr", "m/h"] => 1, ["mph", "m/h"] => 1_609.344, ["kn", "m/h"] => 1_852, ["admkn", "m/h"] => 6_080 * foot
    }.each do |(from, to), size|
      aggregate_failures("#{from} to #{to}") do
        expect(call("CONVERT", 1, from, to)).to near(size.to_f, 1e-11)
        expect(call("CONVERT", 3, to, from)).to near(3.0 / size, 1e-11)
      end
    end
  end

  it "takes the prefixes of the units that have them" do
    sizes = { "Y" => 24, "Z" => 21, "E" => 18, "P" => 15, "T" => 12, "G" => 9, "M" => 6, "k" => 3, "h" => 2, "da" => 1, "e" => 1, "d" => -1, "c" => -2, "m" => -3, "u" => -6, "n" => -9, "p" => -12, "f" => -15, "a" => -18, "z" => -21, "y" => -24 }
    aggregate_failures do
      sizes.each do |prefix, power|
        expect(call("CONVERT", 1, "#{prefix}g", "g")).to near(10.0**power), prefix
        expect(call("CONVERT", 1, "#{prefix}m3", "m3")).to near(1e3**power), prefix
        expect(call("CONVERT", 1, "#{prefix}m^2", "m2")).to near(1e2**power), prefix
      end
      %w[ki Mi Gi Ti Pi Ei Zi Yi].each_with_index { |prefix, index| expect(call("CONVERT", 1, "#{prefix}bit", "bit")).to near(1024.0**(index + 1), 1e-14) }
      %w[g u m ang ly parsec pc s sec Pa p atm at mmHg N dyn dy J e c cal eV ev Wh wh W w T ga K kel l L lt ar bit byte m/s m/sec m/h m/hr].each { |unit| expect(call("CONVERT", 1, "k#{unit}", unit)).to eq(1_000), unit }
      %w[sg lbm ozm mi in ft yd yr day hr mn min psi Torr lbf pond BTU flb HPh HP PS C F Rank tsp cup gal ft3 in2 ha acre mph kn].each { |unit| expect(call("CONVERT", 1, "k#{unit}", "k#{unit}")).to eq("#N/A"), unit }
      ["kig", "x", "", "kkm", "xm"].each { |unit| expect(call("CONVERT", 1, unit, "m")).to eq("#N/A"), unit }
      expect(call("CONVERT", 1, "kig", "g")).to eq("#N/A")
      [["C", "F", 100, 212], ["cel", "fah", -40, -40], ["C", "K", 0, 273.15], ["K", "C", 0, -273.15], ["F", "Rank", 0, 459.67], ["C", "Reau", 100, 80], ["Reau", "C", 80, 100], ["kel", "Rank", 5, 9], ["Rank", "fah", 459.67, 0]].each do |from, to, value, expected|
        expect(call("CONVERT", value, from, to)).to near(expected.to_f), "#{value} #{from} in #{to}"
      end
    end
  end

  it "writes whole numbers in each base" do
    limits = { "BIN" => [2, 10], "OCT" => [8, 30], "HEX" => [16, 40] }
    text = ->(number, radix, bits) { (number.negative? ? number + 2**bits : number).to_s(radix).upcase }
    aggregate_failures do
      [0, 1, -1, 7, 100, 511, -512].each do |number|
        limits.each do |from, (radix, bits)|
          shown = text.call(number, radix, bits)
          expect(call("DEC2#{from}", number)).to eq(shown)
          expect(call("#{from}2DEC", shown)).to eq(number)
          limits.each { |to, (other, size)| expect(call("#{from}2#{to}", shown)).to eq(text.call(number, other, size)) unless from == to }
          expect(call("DEC2#{from}", number, 10)).to eq(number.negative? ? shown : shown.rjust(10, "0"))
        end
      end
      limits.each do |name, (radix, bits)|
        [2**(bits - 1) - 1, -2**(bits - 1)].each { |number| expect(call("#{name}2DEC", call("DEC2#{name}", number))).to eq(number) }
        [2**(bits - 1), -2**(bits - 1) - 1].each { |number| expect(call("DEC2#{name}", number)).to eq("#NUM!") }
        expect([call("DEC2#{name}", 5, 11), call("DEC2#{name}", 5, 0), call("DEC2#{name}", radix, 1), call("DEC2#{name}", 1, 1)]).to eq(["#NUM!", "#NUM!", "#NUM!", "1"])
        expect(call("#{name}2DEC", "")).to eq(0)
        expect(call("#{name}2DEC", "1" * 11)).to eq("#NUM!")
        expect(call("#{name}2DEC", "1 ")).to eq("#NUM!")
        expect(call("#{name}2DEC", radix == 16 ? "G" : radix.to_s)).to eq("#NUM!")
      end
    end
  end

  numbers = 2**53
  gives "counts, bits, and Roman numerals",
        ["BASE", 255, 16] => "FF", ["BASE", 0, 2] => "0", ["BASE", numbers - 1, 36] => (numbers - 1).to_s(36).upcase, ["BASE", numbers, 2] => "#NUM!", ["BASE", -1, 2] => "#NUM!", ["BASE", 5, 1] => "#NUM!", ["BASE", 5, 37] => "#NUM!",
        ["BASE", 5, 2, 255] => "101".rjust(255, "0"), ["BASE", 5, 2, 256] => "#NUM!", ["BASE", 5, 2, -1] => "#NUM!", ["BASE", 5, 2, 1] => "101",
        ["DECIMAL", " FF ", 16] => 255, ["DECIMAL", "xFF", 16] => 255, ["DECIMAL", "0xFF", 36] => 33 * 36**2 + 15 * 36 + 15, ["DECIMAL", "1_0", 10] => "#NUM!", ["DECIMAL", "", 10] => "#NUM!", ["DECIMAL", "1", 1] => "#NUM!", ["DECIMAL", "1", 37] => "#NUM!", ["DECIMAL", "Z", 36] => 35, ["DECIMAL", "11", 2] => 3,
        ["BITAND", 2**48 - 1, 2**47] => 2**47, ["BITAND", 2**48, 1] => "#NUM!", ["BITOR", 1.5, 1] => "#NUM!", ["BITXOR", 0, 0] => 0, ["BITLSHIFT", 1, 47] => 2**47, ["BITLSHIFT", 1, 48] => "#NUM!", ["BITLSHIFT", 8, -2] => 2, ["BITRSHIFT", 1, -3] => 8,
        ["BITRSHIFT", 1, 53] => 0, ["BITRSHIFT", 1, 54] => "#NUM!", ["BITRSHIFT", 1, -54] => "#NUM!", ["DELTA", 0] => 1, ["DELTA", 1] => 0, ["GESTEP", 0] => 1, ["GESTEP", -1] => 0, ["GESTEP", 2, 2] => 1,
        ["ROMAN", 0] => "", ["ROMAN", 3999] => "MMMCMXCIX", ["ROMAN", 1444, 0] => "MCDXLIV", ["ROMAN", 1, true] => "I", ["ROMAN", 1, 4] => "#VALUE!", ["ROMAN", -1] => "#VALUE!",
        ["ARABIC", ""] => 0, ["ARABIC", " mmmcmxcix "] => 3999, ["ARABIC", "-X"] => -10, ["ARABIC", "IC"] => 99, ["ARABIC", "A"] => "#VALUE!", ["ARABIC", "I-"] => "#VALUE!", ["ARABIC", "M" * 255] => 255_000, ["ARABIC", "M" * 256] => "#VALUE!"

  gives "money over time",
        ["ISPMT", 0.1, 0, 4, 1_000] => -100.0, ["ISPMT", 0.1, 3, 4, 1_000] => -25.0, ["ISPMT", 0.1, 3, 0, 1_000] => "#DIV/0!", ["DOLLARDE", 1.1, 32] => 1.3125, ["DOLLARDE", -1.1, 32] => -1.3125, ["DOLLARFR", 1.3125, 32] => 1.1, ["DOLLARDE", 1.5, 1] => 1.5,
        ["DOLLARDE", 1.1, 0] => "#DIV/0!", ["DOLLARDE", 1.1, 0.9] => "#DIV/0!", ["DOLLARDE", 1.1, -1] => "#NUM!", ["DOLLARDE", 1.5, 10] => 1.5, ["DOLLARFR", 1.5, 4] => 1.2, ["FVSCHEDULE", 100, 0.1] => 110.0, ["FVSCHEDULE", 100, 0] => 100,
        ["PDURATION", 1, 1, 8] => 3.0, ["PDURATION", 0, 1, 8] => "#NUM!", ["PDURATION", 1, 0, 8] => "#NUM!", ["PDURATION", 1, 1, 0] => "#NUM!", ["RRI", 3, 1, 8] => 1.0, ["RRI", 0, 1, 8] => "#NUM!", ["RRI", 3, 0, 8] => "#NUM!"

  gives "text patterns",
        ["REGEXEXTRACT", "ab", "(x)?(b)", 2] => [["", "b"]], ["REGEXEXTRACT", "ab", "b", 2] => "#VALUE!", ["REGEXEXTRACT", "ab", "b", 3] => "#VALUE!", ["REGEXEXTRACT", "ab", "b", -1] => "#VALUE!", ["REGEXEXTRACT", "ab ac", "a(.)", 1] => [["ab"], ["ac"]],
        ["REGEXEXTRACT", "ab", "B"] => "#N/A", ["REGEXEXTRACT", "ab", "B", 0, 1] => "b", ["REGEXEXTRACT", "ab", "x", 1] => "#N/A", ["REGEXREPLACE", "a1b2c3", "\\d", "-", 2] => "a1b-c3", ["REGEXREPLACE", "a1b2c3", "\\d", "-", -3] => "a-b2c3", ["REGEXREPLACE", "a1", "\\d", "-", 5] => "a1",
        ["REGEXREPLACE", "a1", "(\\d)", "$$1$1$2$0"] => "a$111", ["REGEXREPLACE", "aA", "a", "b"] => "bA", ["REGEXREPLACE", "aA", "a", "b", 0, 1] => "bb", ["REGEXTEST", "a", "A", 0] => false,
        ["ASC", "！～　アﾟ漢"] => "!~ ｱﾟ漢", ["JIS", "!~ ｶﾟｱ"] => "！～　カ゜ア", ["DBCS", "a"] => "ａ", ["LENB", "aｱア"] => 4, ["YEN", 0] => "¥0", ["YEN", -5, 0] => "-¥5", ["YEN", "x"] => "#VALUE!"

  it "multiplies and inverts matrices" do
    random = Random.new(3)
    multiply = ->(a, b) { a.map { |row| b.transpose.map { |other| row.zip(other).sum { |x, y| x * y } } } }
    unit = ->(size) { Array.new(size) { |i| Array.new(size) { |j| i == j ? 1 : 0 } } }
    aggregate_failures do
      [1, 2, 3, 5].each do |size|
        rows = Array.new(size) { Array.new(size) { random.rand(-9..9) } }
        determinant = [*0...size].permutation.sum do |order|
          sign = order.combination(2).count { |a, b| a > b }.even? ? 1 : -1
          sign * order.each_with_index.reduce(1) { |product, (column, row)| product * rows[row][column] }
        end
        expect(determinant).not_to eq(0)
        expect(call("MDETERM", grid(*rows))).to eq(determinant)
        inverse = call("MINVERSE", grid(*rows)).rows
        multiply.call(rows, inverse).flatten.zip(unit.call(size).flatten).each { |actual, expected| expect(actual).to be_within(1e-12).of(expected) }
        expect(call("MUNIT", size).rows).to eq(unit.call(size))
      end
      wide = [[1, 2, 3], [4, 5, 6]]; tall = [[1, 0], [2, 1], [0, 3]]
      expect(call("MMULT", grid(*wide), grid(*tall)).rows).to eq(multiply.call(wide, tall))
      expect(call("MMULT", grid(*tall), grid(*wide)).rows).to eq(multiply.call(tall, wide))
      # From 17 rows on, the numbers are no longer exact.
      swapped = unit.call(20).tap { |rows| rows[0], rows[19] = rows[19], rows[0] }.map { |row| row.map { |value| value * 2 } }
      expect(call("MDETERM", grid(*swapped))).to eq(-2.0**20)
      expect(call("MINVERSE", grid(*swapped)).rows).to eq(swapped.map { |row| row.map { |value| value / 4.0 } })
      expect(call("MDETERM", grid(*Array.new(17) { [1] * 17 }))).to eq(0)
      [["MDETERM", grid([1, 2])], ["MINVERSE", grid([1, 2])], ["MMULT", grid([1, 2]), grid([1, 2])], ["MUNIT", 0], ["MDETERM", grid([1, nil], [2, 3])], ["MMULT", grid([true]), grid([1])]].each { |args| expect(call(*args)).to eq("#VALUE!"), args.inspect }
      expect(call("MINVERSE", grid([1, 2], [2, 4]))).to eq("#NUM!")
      expect(call("MUNIT", 1_001)).to eq("#NUM!")
      expect(call("MDETERM", grid(*Array.new(272) { [1] * 272 }))).to eq("#NUM!")
    end
  end

  it "fits a line so that what remains has no part of the variables" do
    random = Random.new(5)
    xs = Array.new(12) { [random.rand(1..50), random.rand(1..9) / 4.0] }; ys = xs.map { |a, b| 3 + 2 * a - 5 * b + random.rand - 0.5 }
    [nil, true, false].each do |constant|
      rows = call("LINEST", grid(*ys.map { |y| [y] }), grid(*xs), constant, true).rows
      second, first, intercept = rows[0]
      remains = xs.zip(ys).map { |(a, b), y| y - first * a - second * b - intercept }
      free = constant != false
      aggregate_failures("constant #{constant.inspect}") do
        xs.transpose.each { |x| expect(x.zip(remains).sum { |a, b| a * b }).to be_within(1e-9).of(0) }
        expect(free ? remains.sum : intercept).to be_within(1e-9).of(0)
        freedom = free ? 9 : 10
        center = free ? ys.sum / 12 : 0
        residual = remains.sum { |value| value**2 }; whole = ys.sum { |y| (y - center)**2 }
        expect(rows[2..4].map { |row| row.first(2) }.flatten).to match([1 - residual / whole, Math.sqrt(residual / freedom), (whole - residual) / 2 / (residual / freedom), freedom, whole - residual, residual].map { |value| near(value, 1e-9) })
        expect(rows[2..4].map(&:last)).to all(eq(Furud::ErrorValue.new(code: :na)))
        # The error of a slope follows from what the other variables leave of its own.
        others = [xs.map(&:last), xs.map(&:first)]
        [xs.map(&:first), xs.map(&:last)].each_with_index do |x, index|
          spread = call("LINEST", grid(*x.map { |value| [value] }), grid(*others[index].map { |value| [value] }), constant, true).rows[4][1]
          expect(rows[1][1 - index]).to near(Math.sqrt(residual / freedom / spread), 1e-9)
        end
        expect(rows[1][2]).to eq(Furud::ErrorValue.new(code: :na)) unless free

        plain = call("LINEST", grid(*ys.map { |y| [y] }), grid(*xs), constant).rows
        expect(plain).to eq([rows[0]])
        expect(call("TREND", grid(*ys.map { |y| [y] }), grid(*xs), grid([1, 2], [7, 0]), constant).rows.flatten).to match([first + 2 * second + intercept, 7 * first + intercept].map { |value| near(value, 1e-9) })
        across = call("TREND", grid(ys), grid(*xs.transpose), grid([1, 7], [2, 0]), constant).rows
        expect(across).to match([[near(first + 2 * second + intercept, 1e-9), near(7 * first + intercept, 1e-9)]])
        curve = call("LOGEST", grid(*ys.map { |y| [Math.exp(y / 50)] }), grid(*xs), constant).rows
        expect(curve[0]).to match(rows[0].map { |value| near(Math.exp(value / 50), 1e-9) })
        expect(call("GROWTH", grid(*ys.map { |y| [Math.exp(y / 50)] }), grid(*xs), grid([1, 2]), constant).rows).to match([[near(Math.exp((first + 2 * second + intercept) / 50), 1e-9)]])
      end
    end
  end

  it "fits samples at the limits" do
    missing = Furud::ErrorValue.new(code: :na); number = Furud::ErrorValue.new(code: :num)
    aggregate_failures do
      expect(call("LINEST", grid([1], [3], [5]), nil, nil, true).rows).to eq([[2, -1], [0, 0], [1, 0], [number, 1], [8, 0]])
      expect(call("LINEST", grid([2, 2], [2, 2]), nil, nil, true).rows).to eq([[0, 2], [0, 0], [1, 0], [number, 2], [0, 0]])
      expect(call("LINEST", grid([1], [2]), grid([1], [2]), nil, true).rows[2..3]).to eq([[1, 0], [number, 0]])
      expect(call("LINEST", grid([1, 2], [3, 4])).rows).to eq([[1, 0]])
      expect(call("TREND", grid([1, 2], [3, 4])).rows).to eq([[1, 2], [3, 4]])
      expect(call("TREND", grid([2, 4]), nil, grid([5, 6], [7, 8])).rows).to eq([[10, 12], [14, 16]])
      expect(call("LINEST", grid([1], [2], [4], [5]), grid([1, 2], [2, 4], [3, 6], [5, 10]), nil, true).rows[1][0]).to eq(0)
      [["LINEST", grid([1, 2], [3, 4]), grid([1, 2])], ["LINEST", grid([1], [2]), grid([1], [2], [3])], ["LINEST", grid([1, 2, 3]), grid([1], [2], [3])], ["TREND", grid([1], [2], [4]), grid([1, 2], [3, 5], [4, 4]), grid([1, 2, 3])],
        ["TREND", grid([1, 2, 4]), grid([1, 3, 4], [2, 5, 4]), grid([1, 2, 3])], ["LINEST", grid(["a"], [1])]].each { |args| expect(call(*args)).to eq("#VALUE!"), args.inspect }
      [["LOGEST", grid([1], [0])], ["GROWTH", grid([1], [-1])]].each { |args| expect(call(*args)).to eq("#NUM!") }
      wide = ->(count) { call("LINEST", grid(*Array.new(3) { |row| [row] }), grid(*Array.new(3) { |row| Array.new(count) { |column| row * column + 1 } })) }
      expect(wide.call(64).rows.first.length).to eq(65)
      expect(wide.call(65)).to eq("#NUM!")
    end
    expect(missing.to_s).to eq("#N/A")
  end

  it "draws random numbers between the bounds" do
    aggregate_failures do
      expect(call("RANDARRAY")).to have_attributes(height: 1, width: 1)
      expect(call("RANDARRAY", 30, 20).rows.flatten).to all(be_between(0, 1).and(be_a(Float)))
      expect(call("RANDARRAY", 3, 40)).to have_attributes(height: 3, width: 40)
      whole = call("RANDARRAY", 20, 20, -2, 3, true).rows.flatten
      expect(whole.uniq.sort).to eq([-2, -1, 0, 1, 2, 3])
      expect(call("RANDARRAY", 20, 20, 5, 6).rows.flatten).to all(be_between(5, 6)).and(satisfy { |values| values.uniq.length > 300 })
      expect(call("RANDARRAY", nil, nil, nil, nil).rows.flatten).to all(be_between(0, 1))
      [[0], [1, 0], [1, 1, 2, 1], [-1]].each { |args| expect(call("RANDARRAY", *args)).to eq("#VALUE!"), args.inspect }
      expect(call("RANDARRAY", 1_000, 1_001)).to eq("#NUM!")
    end
  end

  it "calculates with complex numbers by their exponential forms" do
    i = Complex(0, 1)
    exp = ->(z) { Math.exp(z.real) * Complex(Math.cos(z.imaginary), Math.sin(z.imaginary)) }
    log = ->(z) { Complex(Math.log(z.abs), Math.atan2(z.imaginary, z.real)) }
    cosh = ->(z) { (exp.call(z) + exp.call(-z)) / 2 }
    sinh = ->(z) { (exp.call(z) - exp.call(-z)) / 2 }
    cos = ->(z) { cosh.call(i * z) }
    sin = ->(z) { sinh.call(i * z) / i }
    forms = {
      "IMCONJUGATE" => ->(z) { Complex(z.real, -z.imaginary) }, "IMEXP" => exp, "IMLN" => log, "IMLOG10" => ->(z) { log.call(z) / Math.log(10) }, "IMLOG2" => ->(z) { log.call(z) / Math.log(2) }, "IMSQRT" => ->(z) { exp.call(log.call(z) / 2) },
      "IMCOS" => cos, "IMSIN" => sin, "IMCOSH" => cosh, "IMSINH" => sinh, "IMTAN" => ->(z) { sin.call(z) / cos.call(z) }, "IMCOT" => ->(z) { cos.call(z) / sin.call(z) },
      "IMSEC" => ->(z) { 1 / cos.call(z) }, "IMCSC" => ->(z) { 1 / sin.call(z) }, "IMSECH" => ->(z) { 1 / cosh.call(z) }, "IMCSCH" => ->(z) { 1 / sinh.call(z) }
    }
    parts = ->(text) { Complex(call("IMREAL", text), call("IMAGINARY", text)) }
    aggregate_failures do
      [Complex(1.5, 0.75), Complex(-0.5, 2), Complex(0.25, -1.25), Complex(-2, -0.5)].each do |z|
        text = "#{z.real}#{"+" if z.imaginary.positive?}#{z.imaginary}j"
        forms.each do |name, form|
          result = call(name, text)
          expect(result).to end_with("j")
          expect((parts.call(result) - form.call(z)).abs).to be < 1e-12 * [1, form.call(z).abs].max, "#{name}(#{text}) gave #{result}, expected #{form.call(z)}"
        end
        [3, -2, 0.5, 0].each { |power| expect((parts.call(call("IMPOWER", text, power)) - exp.call(log.call(z) * power)).abs).to be < 1e-11, "#{text} to the power #{power}" }
        expect(call("IMARGUMENT", text)).to near(Math.atan2(z.imaginary, z.real))
        expect(call("IMABS", text)).to near(Math.hypot(z.real, z.imaginary))
        other = Complex(2, -3)
        { "IMSUM" => :+, "IMSUB" => :-, "IMPRODUCT" => :*, "IMDIV" => :/ }.each { |name, operator| expect((parts.call(call(name, text, "2-3j")) - z.public_send(operator, other)).abs).to be < 1e-13 }
      end
    end
  end

  gives "reads and writes complex numbers",
        ["COMPLEX", 0, 0] => "0", ["COMPLEX", 1.5, -2.25] => "1.5-2.25i", ["COMPLEX", -1, 1] => "-1+i", ["COMPLEX", 0, 10] => "10i", ["COMPLEX", 1, 1, nil] => "1+i", ["COMPLEX", 1, 1, "I"] => "#VALUE!", ["COMPLEX", 1e300, 1] => "1E+300+i",
        ["IMREAL", ".5"] => 0.5, ["IMREAL", "-5.e2"] => -500.0, ["IMAGINARY", "+i"] => 1.0, ["IMAGINARY", "2-i"] => -1.0, ["IMAGINARY", "3e2j"] => 300.0, ["IMREAL", "3i"] => 0.0, ["IMAGINARY", "5"] => 0.0, ["IMAGINARY", 5] => 0.0,
        ["IMREAL", "1+2"] => "#NUM!", ["IMREAL", "1+2k"] => "#NUM!", ["IMREAL", "i1"] => "#NUM!", ["IMREAL", "1 2i"] => "#NUM!", ["IMREAL", "+"] => "#NUM!", ["IMREAL", false] => "#VALUE!", ["IMREAL", "1.5.2i"] => "#NUM!",
        ["IMPOWER", "0", 2] => "0", ["IMPOWER", "0", 0] => "#NUM!", ["IMPOWER", "0", -1] => "#NUM!", ["IMCOT", "0"] => "#NUM!", ["IMCSCH", "0"] => "#NUM!", ["IMLOG2", "0"] => "#NUM!", ["IMEXP", "800"] => "#NUM!", ["IMSUM", "1", "2"] => "3", ["IMSUM", "1", "i"] => "1+i",
        ["IMSUM", "j", 1, nil] => "1+j", ["IMDIV", "1", "2i"] => "-0.5i", ["IMDIV", "1", 0] => "#NUM!", ["ACOT", 0] => Math::PI / 2, ["ACOT", -1] => 3 * Math::PI / 4, ["ACOTH", -2] => -0.5 * Math.log(3), ["ACOTH", 1] => "#NUM!", ["ACOTH", 0.5] => "#NUM!",
        ["PERCENTOF", 1, 4] => 0.25, ["VALUETOTEXT", nil] => "", ["VALUETOTEXT", true, 1] => "TRUE", ["VALUETOTEXT", Date.new(2024, 1, 1)] => "45292", ["VALUETOTEXT", 1.5, 1] => "1.5", ["VALUETOTEXT", "x", -1] => "#VALUE!", ["ARRAYTOTEXT", 5, 1] => "{5}", ["ARRAYTOTEXT", 5] => "5"

  it "evaluates Bessel functions as their integrals" do
    # The trapezoidal rule converges at once for a function that repeats.
    mean = ->(steps = 4_000, &function) { (0...steps).sum { |k| function.call(2 * Math::PI * k / steps) } / steps }
    aggregate_failures do
      [0.001, 0.4, 1.9, 2, 2.1, 6, 11.5, 24.9, 25, 25.1, 30, 57, 90].product([0, 1, 2, 3, 8, 30]).each do |x, n|
        j = mean.call { |t| Math.cos(n * t - x * Math.sin(t)) }
        expect(call("BESSELJ", x, n)).to be_within(3e-14 * [1, x / 5].max).of(j), "J#{n}(#{x})"
        expect(call("BESSELJ", -x, n)).to eq(n.odd? ? -call("BESSELJ", x, n) : call("BESSELJ", x, n))
        i = mean.call { |t| Math.exp(x * Math.cos(t)) * Math.cos(n * t) }
        expect(call("BESSELI", x, n)).to be_within(1e-13 * call("BESSELI", x, 0)).of(i), "I#{n}(#{x})"
        expect(call("BESSELI", -x, n)).to eq(n.odd? ? -call("BESSELI", x, n) : call("BESSELI", x, n))
        # Each pair of solutions keeps its Wronskian.
        next_y, next_k = call("BESSELY", x, n + 1), call("BESSELK", x, n + 1)
        expect(call("BESSELJ", x, n + 1) * call("BESSELY", x, n) - call("BESSELJ", x, n) * next_y).to near(2 / Math::PI / x, 1e-9), "Y#{n}(#{x})"
        expect(call("BESSELI", x, n) * next_k + call("BESSELI", x, n + 1) * call("BESSELK", x, n)).to near(1 / x.to_f, 1e-11), "K#{n}(#{x})"
      end
      { 0.1 => -1.534238651350367, 1 => 0.08825696421567698, 2 => 0.5103756726497451, 5 => -0.3085176252490338, 10 => 0.05567116728359939 }.each { |x, y| expect(call("BESSELY", x, 0)).to near(y, 1e-12) }
      { 0.1 => 2.427069024702017, 1 => 0.42102443824070834, 5 => 0.003691098334042594 }.each { |x, k| expect(call("BESSELK", x, 0)).to near(k, 1e-12) }
      expect([0, 1].map { |n| [call("BESSELJ", 0, n), call("BESSELI", 0, n)] }).to eq([[1.0, 1.0], [0.0, 0.0]])
      expect(call("BESSELJ", 1, 100_000)).to eq(0.0)
      [["BESSELJ", 1, 100_001], ["BESSELI", 1, -1], ["BESSELI", 1_501, 1], ["BESSELY", 0, 0], ["BESSELY", -1, 0], ["BESSELK", 0, 0], ["BESSELK", 1, -1]].each { |args| expect(call(*args)).to eq("#NUM!"), args.inspect }
    end
  end
end
