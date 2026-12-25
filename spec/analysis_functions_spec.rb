# frozen_string_literal: true

# The expected values are those of the examples in Microsoft's documentation, unless they are exact.
RSpec.describe "Analysis functions" do
  def evaluate(formula, cells = {})
    engine = Furud::Engine.new
    { **cells, "Z99" => formula }.each do |name, input|
      engine.set(Furud::Reference.new(row: Integer(name[/\d+/]), column: Furud::Formula.column_number(name[/[A-Z]+/])), input)
    end
    value = engine.value(Furud::Reference.new(row: 99, column: 26))
    value.is_a?(Furud::ErrorValue) ? value.to_s : value
  end

  def table(formula) = Furud::Functions.standard.then { |functions| functions.call(*formula) }.rows

  def array(*rows) = Furud::ArrayValue.new(rows: rows)

  def self.gives(description, cases)
    it description do
      aggregate_failures do
        cases.each do |formula, expected|
          actual = evaluate("=#{formula}")
          matcher = expected.is_a?(Float) ? be_within([expected.abs * 2e-6, 1e-12].max).of(expected) : eq(expected)
          expect(actual).to matcher, "#{formula} gave #{actual.inspect}, expected #{expected.inspect}"
        end
      end
    end
  end

  gives "distributions of continuous values",
        "NORM.DIST(42,40,1.5,TRUE)" => 0.9087888, "NORMDIST(42,40,1.5,FALSE)" => 0.10934, "NORM.INV(0.908789,40,1.5)" => 42.000002, "NORM.S.DIST(1.333333,TRUE)" => 0.908788726,
        "NORM.S.INV(0.908789)" => 1.3333347, "NORMSDIST(-10)" => 7.61985302416e-24, "NORMSINV(0.5)" => 0.0, "NORM.S.INV(1)" => "#NUM!", "GAUSS(2)" => 0.477249868,
        "LOGNORM.DIST(4,3.5,1.2,TRUE)" => 0.0390836, "LOGNORM.INV(0.039084,3.5,1.2)" => 4.0000252, "EXPON.DIST(0.2,10,TRUE)" => 0.86466472, "EXPON.DIST(0.2,10,FALSE)" => 1.35335283,
        "WEIBULL.DIST(105,20,100,TRUE)" => 0.92958139, "WEIBULL.DIST(105,20,100,FALSE)" => 0.035588864, "GAMMA(2.5)" => 1.329340388, "GAMMA(0)" => "#NUM!", "GAMMALN(4)" => 1.791759469,
        "GAMMA.DIST(10.00001131,9,2,FALSE)" => 0.032639130, "GAMMA.DIST(10.00001131,9,2,TRUE)" => 0.068094004, "GAMMA.INV(0.068094,9,2)" => 10.0000112,
        "CHISQ.DIST(0.5,1,TRUE)" => 0.52049988, "CHISQ.DIST(2,3,FALSE)" => 0.20755375, "CHIDIST(18.307,10)" => 0.0500006, "CHISQ.INV(0.93,1)" => 3.283020286, "CHIINV(0.050001,10)" => 18.306973,
        "BETA.DIST(2,8,10,TRUE,1,3)" => 0.6854706, "BETA.DIST(2,8,10,FALSE,1,3)" => 1.4837646, "BETA.INV(0.685470581,8,10,1,3)" => 2.0, "BETADIST(2,8,10,1,3)" => 0.6854706,
        "T.DIST(60,1,TRUE)" => 0.99469533, "T.DIST(8,3,FALSE)" => 0.000736906521, "T.DIST.2T(1.959999998,60)" => 0.054644930, "T.DIST.RT(1.959999998,60)" => 0.027322465, "TDIST(1.959999998,60,2)" => 0.054644930,
        "T.INV(0.75,2)" => 0.8164966, "T.INV.2T(0.546449,60)" => 0.606533076, "TINV(0.054644930,60)" => 1.96, "T.INV(0.5,3)" => 0.0,
        "F.DIST(15.20686486,6,4,TRUE)" => 0.99, "F.DIST(15.20686486,6,4,FALSE)" => 0.0012237996, "FDIST(15.20686486,6,4)" => 0.01, "F.INV(0.01,6,4)" => 0.10930991, "FINV(0.01,6,4)" => 15.20686486,
        "ERF(0.745)" => 0.70792892, "ERF(0,1)" => 0.84270079, "ERFC(1)" => 0.15729921, "FISHER(0.75)" => 0.9729551, "FISHERINV(0.972955)" => 0.75, "STANDARDIZE(42,40,1.5)" => 1.33333333,
        "CONFIDENCE.NORM(0.05,2.5,50)" => 0.692951912, "CONFIDENCE.T(0.05,1,50)" => 0.284196855

  gives "distributions of counts",
        "BINOM.DIST(6,10,0.5,FALSE)" => 0.205078125, "BINOM.DIST(6,10,0.5,TRUE)" => 0.828125, "BINOM.DIST.RANGE(60,0.75,48)" => 0.083974967, "BINOM.DIST.RANGE(60,0.75,45,50)" => 0.523629793,
        "BINOM.INV(6,0.5,0.75)" => 4, "CRITBINOM(100,0.5,0.5)" => 50, "NEGBINOM.DIST(10,5,0.25,TRUE)" => 0.3135141, "NEGBINOMDIST(10,5,0.25)" => 0.0550487, "HYPGEOM.DIST(1,4,8,20,TRUE)" => 0.465428277,
        "HYPGEOMDIST(1,4,8,20)" => 0.363261094, "POISSON.DIST(2,5,TRUE)" => 0.124652019, "POISSON(2,5,FALSE)" => 0.084224337, "PERMUT(100,3)" => 970_200, "PERMUTATIONA(3,2)" => 9, "BINOM.DIST(3,2,0.5,TRUE)" => "#NUM!"

  gives "samples and tests",
        "SKEW(3,4,5,2,3,4,5,6,4,7)" => 0.359543071, "SKEW.P(3,4,5,2,3,4,5,6,4,7)" => 0.303193339, "KURT(3,4,5,2,3,4,5,6,4,7)" => -0.151799637, "SKEW(1,2)" => "#DIV/0!", "KURT(1,1,1,1)" => "#DIV/0!",
        "HARMEAN(4,5,8,7,11,4,3)" => 5.028375962, "AVEDEV(4,5,6,7,5,4,3)" => 1.020408163, "DEVSQ(4,5,8,7,11,4,3)" => 48.0, "TRIMMEAN({4,5,6,7,2,3,4,5,1,2,3},0.2)" => 3.777777778,
        "COVARIANCE.P({3,2,4,5,6},{9,7,12,15,17})" => 5.2, "COVARIANCE.S({2,4,8},{5,11,12})" => 9.666666667, "STEYX({2,3,9,1,8,7,5},{6,5,11,7,5,4,4})" => 3.305718950, "PEARSON({9,7,5,3,1},{10,6,1,5,3})" => 0.699378606,
        "PERCENTRANK.INC({13,12,11,8,4,3,2,1,1,1},2)" => 0.333, "PERCENTRANK({13,12,11,8,4,3,2,1,1,1},5)" => 0.583, "PERCENTRANK.EXC({1,2,3,6,6,6,7,8,9},5.43)" => 0.381, "PERCENTRANK({1,2},3)" => "#N/A",
        "PROB({0,1,2,3},{0.2,0.3,0.1,0.4},2)" => 0.1, "PROB({0,1,2,3},{0.2,0.3,0.1,0.4},1,3)" => 0.8, "SUM(MODE.MULT(1,2,3,4,3,2,1,2,3,5,6,1))" => 6,
        "T.TEST({3,4,5,8,9,1,2,4,5},{6,19,3,2,14,4,5,17,1},2,1)" => 0.196015785, "F.TEST({6,7,9,15,21},{20,28,31,38,40})" => 0.648317847, "Z.TEST({3,6,7,8,6,5,4,2,1,9},4)" => 0.090574197,
        "CHISQ.TEST({58,35;11,25;10,23},{45.35,47.65;17.56,18.44;16.09,16.91})" => 0.000308192,
        "SUMX2MY2({2,3,9,1,8,7,5},{6,5,11,7,5,4,4})" => -55, "SUMX2PY2({2,3,9,1,8,7,5},{6,5,11,7,5,4,4})" => 521, "SUMXMY2({2,3,9,1,8,7,5},{6,5,11,7,5,4,4})" => 79, "SERIESSUM(2,0,1,{1,1,1})" => 7.0

  gives "number bases and bits",
        "BIN2DEC(1100100)" => 100, "BIN2DEC(1111111111)" => -1, "BIN2HEX(11111011,4)" => "00FB", "BIN2DEC(12)" => "#NUM!", "DEC2BIN(9,4)" => "1001", "DEC2BIN(-100)" => "1110011100", "DEC2BIN(512)" => "#NUM!",
        "DEC2HEX(-54)" => "FFFFFFFFCA", "HEX2DEC(\"FFFFFFFF5B\")" => -165, "HEX2BIN(\"F\",8)" => "00001111", "OCT2DEC(\"7777777533\")" => -165, "DEC2OCT(-100)" => "7777777634", "DEC2BIN(9,3)" => "#NUM!",
        "BASE(15,2,10)" => "0000001111", "DECIMAL(\"zap\",36)" => 45_745, "DECIMAL(\"0xFF\",16)" => 255, "DECIMAL(\"9\",8)" => "#NUM!", "BITAND(13,25)" => 9, "BITOR(23,10)" => 31, "BITXOR(5,3)" => 6,
        "BITLSHIFT(4,2)" => 16, "BITRSHIFT(13,2)" => 3, "BITAND(-1,1)" => "#NUM!", "ROMAN(499)" => "CDXCIX", "ROMAN(4000)" => "#VALUE!", "ARABIC(\"mcmxii\")" => 1912, "ARABIC(\"-IV\")" => -4, "DELTA(5,5)" => 1, "GESTEP(5,6)" => 0

  gives "units and money",
        "CONVERT(1,\"lbm\",\"kg\")" => 0.45359237, "CONVERT(68,\"F\",\"C\")" => 20, "CONVERT(2.5,\"ft\",\"sec\")" => "#N/A", "CONVERT(6,\"mi\",\"km\")" => 9.656064, "CONVERT(1,\"Gibyte\",\"Mibyte\")" => 1024,
        "CONVERT(1,\"m3\",\"dm3\")" => 1000, "CONVERT(100,\"km/h\",\"m/s\")" => 27.7777777778, "CONVERT(1,\"kft\",\"m\")" => "#N/A", "CONVERT(1,\"hr\",\"min\")" => 60, "CONVERT(1,\"cup\",\"tbs\")" => 16,
        "ISPMT(0.1/12,1,36,8000000)" => -64_814.8148, "DOLLARDE(1.02,16)" => 1.125, "DOLLARFR(1.125,16)" => 1.02, "FVSCHEDULE(1,{0.09,0.11,0.1})" => 1.3308900, "PDURATION(0.025,2000,2200)" => 3.859866, "RRI(96,10000,11000)" => 0.000993307

  gives "text patterns",
        "ASC(\"ＡＢＣ　ガパー１゛ヴ。漢\")" => "ABC ｶﾞﾊﾟｰ1ﾞｳﾞ｡漢", "JIS(\"ABC ｶﾞﾊﾟｰ1ﾞｱﾞ\")" => "ＡＢＣ　ガパー１゛ア゛", "LENB(\"東京ab ｱ\")" => 8, "YEN(1234.567)" => "¥1,235", "YEN(-1234.567,1)" => "-¥1,234.6",
        "REGEXTEST(\"abc123\",\"\\d+$\")" => true, "REGEXTEST(\"ABC\",\"b\")" => false, "REGEXTEST(\"ABC\",\"b\",1)" => true, "REGEXEXTRACT(\"DylanWilliams\",\"[A-Z][a-z]+\")" => "Dylan",
        "ROWS(REGEXEXTRACT(\"DylanWilliams\",\"[A-Z][a-z]+\",1))" => 2, "COLUMNS(REGEXEXTRACT(\"a-b\",\"(.)-(.)\",2))" => 2, "REGEXEXTRACT(\"a\",\"b\")" => "#N/A", "REGEXTEST(\"a\",\"(\")" => "#VALUE!",
        "REGEXREPLACE(\"378-555-4195\",\"[0-9]+-\",\"***-\")" => "***-***-4195", "REGEXREPLACE(\"Doe, Jo\",\"(\\w+), (\\w+)\",\"$2 $1\")" => "Jo Doe", "REGEXREPLACE(\"aaa\",\"a\",\"b\",-1)" => "aab",
        "REGEXTEST(\"#{"a" * 40}!\",\"^(a|a|aa)+(\\1)$\")" => "#VALUE!"

  it "works with matrices" do
    expect(table(["MMULT", array([1, 3], [7, 2]), array([2, 0], [0, 2])])).to eq([[2, 6], [14, 4]])
    expect(evaluate("=MDETERM({1,3,8,5;1,3,6,1;1,1,1,0;7,3,10,2})")).to eq(88)
    expect(evaluate("=MDETERM({0.1,0.2,0.3;4,5,6;0.2,0.4,0.6})")).to eq(0)
    expect(table(["MINVERSE", array([4, -1], [2, 0])])).to eq([[0, 0.5], [-1, 2]])
    expect(evaluate("=MINVERSE({1,2,3;4,5,6;7,8,9})")).to eq("#NUM!")
    expect(evaluate("=MMULT({1,2},{1,2})")).to eq("#VALUE!")
    expect(evaluate("=MMULT({1,2},{\"a\";2})")).to eq("#VALUE!")
    expect(table(["MUNIT", 2])).to eq([[1, 0], [0, 1]])
  end

  describe "regression" do
    let(:houses) do
      [[2310, 2, 2, 20], [2333, 2, 2, 12], [2356, 3, 1.5, 33], [2379, 3, 2, 43], [2402, 2, 3, 53], [2425, 4, 2, 23],
       [2448, 2, 1.5, 99], [2471, 2, 2, 34], [2494, 3, 3, 23], [2517, 4, 4, 55], [2540, 2, 3, 22]]
    end
    let(:prices) { [142_000, 144_000, 151_000, 150_000, 139_000, 169_000, 126_000, 142_900, 163_000, 169_000, 149_000] }

    it "fits several variables with their statistics" do
      columns = table(["LINEST", array(*prices.map { |price| [price] }), array(*houses), true, true])
      rows = table(["LINEST", array(prices), array(*houses.transpose), true, true])
      expect(columns).to eq(rows)
      expect(columns[0]).to match([-234.2371645, 2553.21066, 12_529.76817, 27.64138737, 52_317.83051].map { |value| be_within(1e-4).of(value) })
      expect(columns[1]).to match([13.26801148, 530.6691519, 400.0668382, 5.429374042, 12_237.3616].map { |value| be_within(1e-4).of(value) })
      expect([columns[2][0], columns[2][1], columns[3][0], columns[3][1], columns[4][1]])
        .to match([be_within(1e-8).of(0.996747993), be_within(1e-5).of(970.5784629), be_within(1e-5).of(459.7536742), 6, be_within(1).of(5_652_135.316)])
      expect(columns[2][2]).to eq(Furud::ErrorValue.new(code: :na))
    end

    it "predicts along a line or a curve" do
      expect(table(["LINEST", array([1, 9, 5, 7]), array([0, 4, 2, 3])])).to eq([[2, 1]])
      expect(table(["LINEST", array([2, 4, 6]), nil, false])).to eq([[2, 0]])
      expect(table(["TREND", array([1], [3], [5]), nil, array([4], [5])])).to eq([[7], [9]])
      expect(table(["TREND", array([1], [3], [5])])).to eq([[1], [3], [5]])
      sales = array([33_100], [47_300], [69_000], [102_000], [150_000], [220_000]); months = array(*(11..16).map { |month| [month] })
      expect(table(["LOGEST", sales, months]).first).to match([be_within(1e-6).of(1.463275628), be_within(1e-4).of(495.3047702)])
      expect(table(["GROWTH", sales, months, array([17], [18])]).flatten).to match([be_within(0.01).of(320_196.7184), be_within(0.01).of(468_536.0542)])
    end

    it "gives a variable that depends on another no share" do
      y = array([1], [2], [4], [5]); x = array([1, 2], [2, 4], [3, 6], [5, 10])
      expect(table(["LINEST", y, x]).first.first).to eq(0)
    end
  end

  it "skips text in ranges and maps single-value functions over arrays" do
    cells = { "A1" => 4, "A2" => "x", "A3" => 6, "A4" => true }
    expect(evaluate("=DEVSQ(A1:A4)", cells)).to eq(2.0)
    expect(evaluate("=DEVSQ(A1,A2,A3)", cells)).to eq(2.0)
    expect(evaluate("=SUM(HEX2DEC({\"A\",\"B\"}))")).to eq(21)
    expect(evaluate("=VARA(A1:A4)", cells)).to be_within(1e-9).of(7.583333333)
    expect(evaluate("=T.TEST(A1:A4,{1;2;3},2,1)", cells)).to eq("#N/A")
  end

  it "bounds large requests" do
    big = "ROW(A1:A3000)"
    expect(evaluate("=MMULT(#{big},TRANSPOSE(#{big}))")).to eq("#NUM!")
    expect(evaluate("=MUNIT(5000)")).to eq("#NUM!")
    expect(evaluate("=RANDARRAY(5000,5000)")).to eq("#NUM!")
    expect(evaluate("=SUM(RANDARRAY(10,10,5,5,TRUE))")).to eq(500)
  end
end
