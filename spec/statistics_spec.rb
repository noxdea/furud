# frozen_string_literal: true

# Checks the statistical functions against their definitions: densities that are integrated here, sums over whole
# numbers, and the plain formulas of the samples.
RSpec.describe "Statistics" do
  functions = Furud::Functions.standard
  define_method(:call) do |name, *args|
    value = functions.call(name, *args)
    value.is_a?(Furud::ErrorValue) ? value.to_s : value
  end

  def near(value, share = 1e-9) = be_within([value.abs * share, 1e-13].max).of(value)
  def column(*values) = Furud::ArrayValue.new(rows: values.map { |value| [value] })

  # Simpson's rule, after a substitution that flattens both ends.
  def integral(from, to, steps = 4_000)
    width = to - from
    (0..steps).sum do |index|
      t = index / steps.to_f
      weight = [0, steps].include?(index) ? 1 : index.odd? ? 4 : 2
      weight * yield(from + width * t**4 * (35 - 84 * t + 70 * t * t - 20 * t**3)) * 140 * (t * (1 - t))**3
    end * width / steps / 3
  end

  def log_beta(a, b) = Math.lgamma(a).first + Math.lgamma(b).first - Math.lgamma(a + b).first

  densities = {
    ["NORM.DIST", [40, 1.5]] => ->(x) { Math.exp(-((x - 40) / 1.5)**2 / 2) / 1.5 / Math.sqrt(2 * Math::PI) },
    ["LOGNORM.DIST", [0.5, 1.2]] => ->(x) { Math.exp(-((Math.log(x) - 0.5) / 1.2)**2 / 2) / 1.2 / x / Math.sqrt(2 * Math::PI) },
    ["EXPON.DIST", [0.7]] => ->(x) { 0.7 * Math.exp(-0.7 * x) },
    ["WEIBULL.DIST", [2.5, 3]] => ->(x) { 2.5 / 3 * (x / 3.0)**1.5 * Math.exp(-(x / 3.0)**2.5) },
    ["WEIBULL.DIST", [1, 3]] => ->(x) { Math.exp(-x / 3.0) / 3 },
    ["GAMMA.DIST", [1.6, 3]] => ->(x) { x**0.6 * Math.exp(-x / 3.0) / 3**1.6 / Math.gamma(1.6) },
    ["GAMMA.DIST", [1, 2]] => ->(x) { Math.exp(-x / 2.0) / 2 },
    ["GAMMA.DIST", [6.5, 2]] => ->(x) { x**5.5 * Math.exp(-x / 2.0) / 2**6.5 / Math.gamma(6.5) },
    ["CHISQ.DIST", [5]] => ->(x) { x**1.5 * Math.exp(-x / 2.0) / 2**2.5 / Math.gamma(2.5) },
    ["T.DIST", [4]] => ->(x) { Math.gamma(2.5) / Math.sqrt(4 * Math::PI) / Math.gamma(2) * (1 + x * x / 4.0)**-2.5 },
    ["F.DIST", [5, 7]] => ->(x) { (5 / 7.0)**2.5 * x**1.5 * (1 + 5 * x / 7.0)**-6 / Math.exp(log_beta(2.5, 3.5)) },
    ["BETA.DIST", [2.5, 0.8, 1, 5]] => ->(x) { ((x - 1) / 4.0)**1.5 * ((5 - x) / 4.0)**-0.2 / Math.exp(log_beta(2.5, 0.8)) / 4 },
    ["BETA.DIST", [1, 3, 1, 5]] => ->(x) { 3 * ((5 - x) / 4.0)**2 / 4 }
  }
  low = { "NORM.DIST" => 20, "T.DIST" => -4_000, "BETA.DIST" => 1 }
  low.default = 0
  points = { "NORM.DIST" => [33, 39.5, 40, 44], "T.DIST" => [-6, -0.3, 0, 0.5, 3], "BETA.DIST" => [1.1, 2, 3.9, 4.9] }
  points.default = [0.05, 0.9, 2.5, 7, 21]

  it "integrates each density" do
    aggregate_failures do
      densities.each do |(name, parameters), density|
        shape, rest = name == "BETA.DIST" ? [parameters.first(2), parameters.drop(2)] : [parameters, []]
        points[name].each do |x|
          expect(call(name, x, *shape, false, *rest)).to near(instance_exec(x.to_f, &density)), "density of #{name}(#{x}, #{parameters})"
          total = integral(low[name].to_f, x.to_f) { |value| value == low[name] ? 0.0 : instance_exec(value, &density) }
          expect(call(name, x, *shape, true, *rest)).to be_within(2e-7).of(total), "share of #{name}(#{x}, #{parameters}), expected #{total}"
        end
      end
    end
  end

  it "steps from one shape of a gamma distribution to the next" do
    [0.2, 0.4, 1, 3.5, 40].product([0.01, 0.9, 1.5, 4.4, 39, 60]).each do |shape, x|
      step = Math.exp(shape * Math.log(x) - x - Math.lgamma(shape + 1).first)
      expect(call("GAMMA.DIST", x, shape, 1, true)).to be_within(1e-14).of(call("GAMMA.DIST", x, shape + 1, 1, true) + step)
      expect(call("GAMMA.DIST", x, shape, 1, false)).to near(step * shape / x)
    end
  end

  it "inverts each share" do
    quantiles = {
      "NORM.INV" => ["NORM.DIST", [40, 1.5], [true]], "LOGNORM.INV" => ["LOGNORM.DIST", [0.5, 1.2], [true]], "GAMMA.INV" => ["GAMMA.DIST", [2.5, 3], [true]],
      "CHISQ.INV" => ["CHISQ.DIST", [5], [true]], "CHISQ.INV.RT" => ["CHISQ.DIST.RT", [5], []], "T.INV" => ["T.DIST", [4], [true]],
      "T.INV.2T" => ["T.DIST.2T", [4], []], "F.INV" => ["F.DIST", [5, 7], [true]], "F.INV.RT" => ["F.DIST.RT", [5, 7], []],
      "NORM.S.INV" => ["NORM.S.DIST", [], [true]]
    }
    aggregate_failures do
      [1e-6, 0.02, 0.3, 0.499, 0.5, 0.501, 0.8, 0.999].each do |p|
        quantiles.each { |name, (share, parameters, last)| expect(call(share, call(name, p, *parameters), *parameters, *last)).to near(p, 1e-8), "#{name} at #{p}" }
        expect(call("BETA.DIST", call("BETA.INV", p, 2.5, 0.8, 1, 5), 2.5, 0.8, true, 1, 5)).to near(p, 1e-7)
        expect(call("BETA.INV", p, 1, 1)).to near(p, 1e-12)
        expect(call("T.INV", p, 4)).to near(-call("T.INV", 1 - p, 4), 1e-6)
      end
      expect(call("CHIINV", 0.2, 5)).to near(call("CHISQ.INV", 0.8, 5), 1e-8)
      expect(call("FINV", 0.2, 5, 7)).to near(call("F.INV", 0.8, 5, 7), 1e-8)
      expect(call("T.INV.2T", 1, 4)).to eq(0)
      # The far tails keep their digits.
      expect(call("NORM.S.INV", 1e-300)).to near(-37.0470964, 1e-7)
      expect(call("T.DIST.RT", 1e6, 1)).to near(1 / Math::PI / 1e6, 1e-9)
      expect(call("CHISQ.DIST.RT", 1400, 2)).to near(Math.exp(-700), 1e-9)
      expect(call("F.DIST.RT", 1e9, 2, 2)).to near(1 / (1 + 1e9), 1e-9)
      expect(call("GAMMA.DIST", 1e-9, 1, 1, true)).to near(1e-9 - 5e-19, 1e-12)
      expect(call("EXPON.DIST", 1e-12, 1, true)).to near(1e-12, 1e-11)
      expect(call("WEIBULL.DIST", 1e-6, 2, 1, true)).to near(1e-12, 1e-11)
    end
  end

  it "gives the old names the same results" do
    aggregate_failures do
      {
        ["NORMDIST", 42, 40, 1.5, true] => "NORM.DIST", ["NORMINV", 0.3, 40, 1.5] => "NORM.INV", ["NORMSINV", 0.3] => "NORM.S.INV", ["LOGINV", 0.3, 1, 2] => "LOGNORM.INV",
        ["CONFIDENCE", 0.05, 2, 9] => "CONFIDENCE.NORM", ["EXPONDIST", 2, 3, true] => "EXPON.DIST", ["WEIBULL", 2, 3, 4, true] => "WEIBULL.DIST", ["GAMMALN.PRECISE", 3.5] => "GAMMALN",
        ["GAMMADIST", 2, 3, 4, true] => "GAMMA.DIST", ["GAMMAINV", 0.2, 3, 4] => "GAMMA.INV", ["CHIDIST", 3, 4] => "CHISQ.DIST.RT", ["CHIINV", 0.2, 4] => "CHISQ.INV.RT",
        ["BETAINV", 0.2, 3, 4] => "BETA.INV", ["TINV", 0.2, 4] => "T.INV.2T", ["FDIST", 2, 3, 4] => "F.DIST.RT", ["FINV", 0.2, 3, 4] => "F.INV.RT",
        ["BINOMDIST", 3, 9, 0.4, true] => "BINOM.DIST", ["CRITBINOM", 9, 0.4, 0.7] => "BINOM.INV", ["POISSON", 3, 2.5, true] => "POISSON.DIST", ["ERFC.PRECISE", 0.4] => "ERFC",
        ["PEARSON", column(1, 2, 4), column(3, 1, 2)] => "CORREL", ["COVAR", column(1, 2, 4), column(3, 1, 2)] => "COVARIANCE.P", ["TTEST", column(1, 2, 4), column(3, 1, 2), 2, 3] => "T.TEST",
        ["FTEST", column(1, 2, 4), column(3, 1, 5)] => "F.TEST", ["CHITEST", column(1, 2, 4), column(3, 1, 3)] => "CHISQ.TEST", ["ZTEST", column(1, 2, 4), 2] => "Z.TEST"
      }.each { |(old, *args), name| expect(call(old, *args)).to eq(call(name, *args)).and(be_a(Numeric)), old }
      expect(call("LOGNORMDIST", 4, 3.5, 1.2)).to eq(call("LOGNORM.DIST", 4, 3.5, 1.2, true))
      expect(call("NORMSDIST", 1.3)).to eq(call("NORM.S.DIST", 1.3, true))
      expect(call("PHI", 1.3)).to eq(call("NORM.S.DIST", 1.3, false)).and near(Math.exp(-0.845) / Math.sqrt(2 * Math::PI))
      expect(call("GAUSS", 1.3)).to near(call("NORM.S.DIST", 1.3, true) - 0.5)
      expect(call("ERF.PRECISE", 0.4)).to eq(call("ERF", 0.4)).and eq(Math.erf(0.4))
      expect(call("ERF", 0.4, 1)).to near(Math.erf(1) - Math.erf(0.4))
      expect(call("BETADIST", 0.3, 2, 3)).to eq(call("BETA.DIST", 0.3, 2, 3, true, 0, 1)).and near(0.3483)
      expect(call("BETADIST", 2, 2, 3, 1, 5)).to eq(call("BETA.DIST", 2, 2, 3, true, 1, 5))
      expect(call("TDIST", 1.3, 4, 1)).to eq(call("T.DIST.RT", 1.3, 4))
      expect(call("TDIST", 1.3, 4, 2)).to eq(call("T.DIST.2T", 1.3, 4))
      expect(call("CONFIDENCE.T", 0.05, 2, 9)).to near(call("T.INV.2T", 0.05, 8) * 2 / 3)
      expect(call("CONFIDENCE.NORM", 0.05, 2, 9)).to near(-call("NORM.S.INV", 0.025) * 2 / 3)
      %w[PERCENTRANK PERCENTRANK.INC].each { |name| expect(call(name, column(1, 2, 4), 3)).to eq(0.75) }
    end
  end

  it "sums the terms of the counting distributions" do
    choose = ->(n, k) { k.between?(0, n) ? (1..k).reduce(1) { |ways, i| ways * (n - i + 1) / i } : 0 }
    binomial = ->(k, n, p) { choose.call(n, k) * p.to_r**k * (1 - p.to_r)**(n - k) }
    aggregate_failures do
      [[7, 0.3], [50, 0.9], [51, 0.25], [120, 0.5]].each do |n, p|
        shares = (0..n).map { |k| binomial.call(k, n, p) }
        [0, 1, 3, n - 1, n].each do |k|
          expect(call("BINOM.DIST", k, n, p, false)).to near(shares[k].to_f)
          expect(call("BINOM.DIST", k, n, p, true)).to near(shares[0..k].sum.to_f)
          [k, n].each { |to| expect(call("BINOM.DIST.RANGE", n, p, k, to)).to near(shares[k..to].sum.to_f, 1e-7) }
        end
        [0.01, 0.4, 0.95].each { |alpha| expect(call("BINOM.INV", n, p, alpha)).to eq((0..n).find { |k| shares[0..k].sum >= alpha }) }
      end
      [[2_000, 700, 0.35], [1_001, 0, 0.001], [1_001, 1_001, 0.999]].each { |n, k, p| expect(call("BINOM.DIST", k, n, p, false)).to near(binomial.call(k, n, p).to_f, 1e-9) }
      expect([0, 5, 2_000].map { |k| call("BINOM.DIST", k, 2_000, 0, false) }).to eq([1.0, 0.0, 0.0])
      expect([0, 5, 2_000].map { |k| call("BINOM.DIST", k, 2_000, 1, false) }).to eq([0.0, 0.0, 1.0])
      expect([0, 5].map { |k| call("BINOM.DIST", k, 5, 1, true) }).to eq([0, 1])

      negative = ->(f) { choose.call(f + 4, f) * 0.25r**5 * 0.75r**f }
      [0, 1, 10].each do |failures|
        expect(call("NEGBINOM.DIST", failures, 5, 0.25, false)).to near(negative.call(failures).to_f)
        expect(call("NEGBINOMDIST", failures, 5, 0.25)).to near(negative.call(failures).to_f)
        expect(call("NEGBINOM.DIST", failures, 5, 0.25, true)).to near((0..failures).sum(&negative).to_f)
      end
      poisson = ->(k) { 2.5**k * Math.exp(-2.5) / Math.gamma(k + 1) }
      [0, 1, 4, 12].each do |k|
        expect(call("POISSON.DIST", k, 2.5, false)).to near(poisson.call(k))
        expect(call("POISSON.DIST", k, 2.5, true)).to near((0..k).sum(&poisson))
      end
      expect([[0, false], [0, true], [3, true], [3, false]].map { |k, cumulative| call("POISSON.DIST", k, 0, cumulative) }).to eq([1, 1, 1, 0])
      # Of 20 balls 8 are red, or 17, where 4 draws take at least one of them.
      [8, 17].each do |red|
        shares = (0..4).map { |k| Rational(choose.call(red, k) * choose.call(20 - red, 4 - k), choose.call(20, 4)) }
        (0..4).each do |k|
          expect(call("HYPGEOM.DIST", k, 4, red, 20, false)).to near(shares[k].to_f)
          expect(call("HYPGEOMDIST", k, 4, red, 20)).to near(shares[k].to_f)
          expect(call("HYPGEOM.DIST", k, 4, red, 20, true)).to near(shares[0..k].sum.to_f)
        end
      end
      expect([call("PERMUT", 7, 0), call("PERMUT", 7, 3), call("PERMUT", 7, 7)]).to eq([1, 210, 5_040])
      expect([call("PERMUTATIONA", 0, 0), call("PERMUTATIONA", 5, 0), call("PERMUTATIONA", 5, 3), call("PERMUTATIONA", 0, 2)]).to eq([1, 1, 125, 0])
    end
  end

  it "takes values at the edge of a range" do
    aggregate_failures do
      {
        ["WEIBULL.DIST", 0, 1, 4, false] => 0.25, ["WEIBULL.DIST", 0, 2, 4, false] => 0, ["WEIBULL.DIST", 0, 0.5, 4, false] => "#NUM!", ["WEIBULL.DIST", 0, 0.5, 4, true] => 0.0,
        ["GAMMA.DIST", 0, 1, 4, false] => 0.25, ["GAMMA.DIST", 0, 2, 4, false] => 0.0, ["GAMMA.DIST", 0, 0.5, 4, false] => "#NUM!", ["GAMMA.DIST", 0, 2, 4, true] => 0.0,
        ["CHISQ.DIST", 0, 2, false] => 0.5, ["CHISQ.DIST", 0, 3, false] => 0.0, ["CHISQ.DIST", 0, 1, false] => "#NUM!", ["CHISQ.DIST.RT", 0, 3] => 1.0,
        ["F.DIST", 0, 2, 5, false] => 1.0, ["F.DIST", 0, 3, 5, false] => 0.0, ["F.DIST", 0, 1, 5, false] => "#NUM!", ["F.DIST", 0, 3, 5, true] => 0.0,
        ["BETA.DIST", 0, 1, 3, false] => 3.0, ["BETA.DIST", 1, 3, 1, false] => 3.0, ["BETA.DIST", 0, 2, 3, false] => 0.0, ["BETA.DIST", 1, 3, 2, false] => 0.0,
        ["BETA.DIST", 0, 2, 3, true] => 0.0, ["BETA.DIST", 1, 2, 3, true] => 1.0, ["EXPON.DIST", 0, 2, false] => 2.0, ["EXPON.DIST", 0, 2, true] => 0.0,
        ["GAMMA", 5] => 24.0, ["GAMMA", -0.5] => -2 * Math.sqrt(Math::PI), ["GAMMA", -1] => "#NUM!", ["GAMMA", 0.5] => Math.sqrt(Math::PI), ["T.DIST.2T", 0, 3] => 1.0, ["ERF", 0.5, nil] => Math.erf(0.5)
      }.each { |args, expected| expect(call(*args)).to expected.is_a?(Float) ? near(expected, 1e-12) : eq(expected), args.inspect }
    end
  end

  it "rejects what lies outside of a range" do
    number = [
      ["NORM.DIST", 1, 0, 0, true], ["NORM.DIST", 1, 0, -1, false], ["NORM.INV", 0, 0, 1], ["NORM.INV", 1, 0, 1], ["NORM.INV", 0.5, 0, 0], ["STANDARDIZE", 1, 0, 0], ["LOGNORM.DIST", 0, 0, 1, true],
      ["LOGNORM.DIST", 1, 0, 0, true], ["LOGNORMDIST", 0, 0, 1], ["LOGNORMDIST", 1, 0, 0], ["LOGNORM.INV", 0.5, 0, 0], ["CONFIDENCE.NORM", 0, 1, 5], ["CONFIDENCE.NORM", 1, 1, 5], ["CONFIDENCE.NORM", 0.5, 0, 5],
      ["CONFIDENCE.NORM", 0.5, 1, 0], ["CONFIDENCE.T", 0.5, 1, 0], ["CONFIDENCE.T", 1, 1, 5], ["FISHER", 1], ["FISHER", -1], ["EXPON.DIST", -1, 1, true], ["EXPON.DIST", 1, 0, true], ["WEIBULL.DIST", -1, 1, 1, true],
      ["WEIBULL.DIST", 1, 0, 1, true], ["WEIBULL.DIST", 1, 1, 0, true], ["GAMMALN", 0], ["GAMMA.DIST", -1, 1, 1, true], ["GAMMA.DIST", 1, 0, 1, true], ["GAMMA.DIST", 1, 1, 0, true], ["GAMMA.INV", 1, 1, 1],
      ["GAMMA.INV", 0.5, 0, 1], ["GAMMA.INV", 0.5, 1, 0], ["CHISQ.DIST", 1, 0, true], ["CHISQ.DIST", -1, 1, true], ["CHISQ.DIST", 1, 10**10 + 1, true], ["CHISQ.DIST.RT", -1, 1], ["CHISQ.INV", 0, 1], ["CHISQ.INV.RT", 1, 1],
      ["BETA.DIST", 0.5, 0, 1, true], ["BETA.DIST", 0.5, 1, 0, true], ["BETA.DIST", 1.1, 1, 1, true], ["BETA.DIST", -0.1, 1, 1, true], ["BETA.DIST", 1, 1, 1, true, 1, 1], ["BETA.DIST", 1, 1, 1, true, 2, 0], ["BETA.INV", 0.5, 1, 1, 2, 2],
      ["BETA.INV", 1, 1, 1], ["BETA.INV", 0.5, 0, 1], ["BETA.INV", 0.5, 1, 0], ["T.DIST", 1, 0, true], ["T.DIST.2T", -1, 3], ["TDIST", 1, 3, 3], ["TDIST", 1, 3, 0], ["TDIST", -1, 3, 1], ["T.INV", 0, 3], ["T.INV", 1, 3], ["T.INV.2T", 0, 3],
      ["T.INV.2T", 1.1, 3], ["F.DIST", -1, 1, 1, true], ["F.DIST", 1, 0, 1, true], ["F.DIST", 1, 1, 0, true], ["F.INV", 1, 1, 1], ["F.INV.RT", 0, 1, 1], ["BINOM.DIST", -1, 2, 0.5, true], ["BINOM.DIST", 1, 2, 1.1, true],
      ["BINOM.DIST", 1, 2, -0.1, true], ["BINOM.DIST.RANGE", 5, 0.5, -1], ["BINOM.DIST.RANGE", 5, 0.5, 3, 2], ["BINOM.DIST.RANGE", 5, 0.5, 3, 6], ["BINOM.INV", -1, 0.5, 0.5], ["BINOM.INV", 5, 0.5, 0], ["BINOM.INV", 5, 0.5, 1],
      ["NEGBINOM.DIST", -1, 2, 0.5, true], ["NEGBINOM.DIST", 1, 0, 0.5, true], ["NEGBINOM.DIST", 1, 1, 2, true], ["POISSON.DIST", -1, 2, true], ["POISSON.DIST", 1, -2, true], ["HYPGEOM.DIST", 5, 4, 8, 20, true],
      ["HYPGEOM.DIST", -1, 4, 8, 20, true], ["HYPGEOM.DIST", 1, 0, 8, 20, true], ["HYPGEOM.DIST", 1, 21, 8, 20, true], ["HYPGEOM.DIST", 1, 4, 0, 20, true], ["HYPGEOM.DIST", 1, 4, 21, 20, true], ["PERMUT", 3, 4],
      ["PERMUT", 3, -1], ["PERMUT", 20_000, 10_001], ["PERMUTATIONA", -1, 2], ["PERMUTATIONA", 1, -2], ["DEVSQ", column("x")], ["AVEDEV", column("x")], ["HARMEAN", column("x")], ["HARMEAN", 1, 0], ["HARMEAN", 1, -1],
      ["TRIMMEAN", column(1, 2), 1], ["TRIMMEAN", column(1, 2), -0.1], ["TRIMMEAN", column("x"), 0.1], ["PERCENTRANK", column("x"), 1], ["PERCENTRANK", column(1, 2), 1, 0], ["PROB", column(1, 2), column(0.5, 0.6), 1],
      ["PROB", column(1, 2), column(-0.5, 1.5), 1], ["T.TEST", column(1, 2), column(1, 3), 3, 1], ["T.TEST", column(1, 2), column(1, 3), 0, 1], ["T.TEST", column(1, 2), column(1, 3), 1, 0], ["T.TEST", column(1, 2), column(1, 3), 1, 4]
    ]
    division = [
      ["CONFIDENCE.T", 0.5, 1, 1], ["SKEW", 1, 1, 1], ["SKEW", 1, 2], ["SKEW.P", 1], ["KURT", 1, 2, 3], ["KURT", 1], ["STEYX", column(1, 2), column(1, 2)], ["STEYX", column(1, 2, 3), column(1, 1, 1)], ["COVARIANCE.S", column(1), column(2)],
      ["COVARIANCE.P", column("x"), column(2)], ["T.TEST", column(1), column(3), 1, 1], ["T.TEST", column(1), column(3, 4), 1, 2], ["T.TEST", column(1, 2), column(3), 1, 3], ["T.TEST", column(1, 2), column(3, 4), 1, 1], ["F.TEST", column(1), column(3, 4)], ["F.TEST", column(1, 2), column(3)],
      ["F.TEST", column(1, 1), column(3, 4)], ["F.TEST", column(1, 2), column(3, 3)], ["Z.TEST", column(1), 1], ["Z.TEST", column(1, 1), 1]
    ]
    missing = [
      ["MODE.MULT", 1, 2, 3], ["PROB", column(1, 2), column(1), 1], ["SUMX2MY2", column(1, 2), column(1)], ["T.TEST", column(1, 2), column(1), 1, 1], ["CHISQ.TEST", column(1, 2), column(1)], ["CHISQ.TEST", 1, 1], ["Z.TEST", column("x"), 1],
      ["PERCENTRANK", column(1, 2), 0.9], ["PERCENTRANK.EXC", column(1, 2), 2.1], ["CHISQ.TEST", column(1, 2), Furud::ArrayValue.new(rows: [[1, 2]])]
    ]
    aggregate_failures do
      { "#NUM!" => number, "#DIV/0!" => division, "#N/A" => missing }.each { |code, calls| calls.each { |args| expect(call(*args)).to eq(code), args.inspect } }
    end
  end

  it "follows the plain formulas for samples" do
    xs = [3, 4.5, 5, 2, 3, 4, 5, 6, 4, 7]; ys = [1, 9, 4, 4, 2, 8, 5, 7, 6, 3]
    n = xs.length; mean = xs.sum / n.to_f; other = ys.sum / n.to_f
    power = ->(exponent) { xs.sum { |x| (x - mean)**exponent } }
    sample = Math.sqrt(power.call(2) / (n - 1)); whole = Math.sqrt(power.call(2) / n)
    products = xs.zip(ys).sum { |x, y| (x - mean) * (y - other) }
    squares = ys.sum { |y| (y - other)**2 }
    aggregate_failures do
      {
        ["DEVSQ", *xs] => power.call(2), ["AVEDEV", *xs] => xs.sum { |x| (x - mean).abs } / n, ["HARMEAN", *xs] => n / xs.sum { |x| 1.0 / x },
        ["SKEW", *xs] => power.call(3) / sample**3 * n / (n - 1) / (n - 2), ["SKEW.P", *xs] => power.call(3) / whole**3 / n, ["SKEW", 1, 2, 9] => 1.6300592,
        ["KURT", *xs] => power.call(4) / sample**4 * n * (n + 1) / ((n - 1.0) * (n - 2) * (n - 3)) - 3.0 * (n - 1)**2 / ((n - 2) * (n - 3)), ["KURT", 1, 2, 3, 9] => 3.0143600,
        ["COVARIANCE.P", column(*xs), column(*ys)] => products / n, ["COVARIANCE.S", column(*xs), column(*ys)] => products / (n - 1),
        ["STEYX", column(*ys), column(*xs)] => Math.sqrt((squares - products**2 / power.call(2)) / (n - 2)),
        ["VARA", column(1, true, "x")] => 1 / 3.0, ["VARPA", column(1, true, "x")] => 2 / 9.0, ["STDEVA", column(1, true, "x")] => Math.sqrt(1 / 3.0), ["STDEVPA", column(1, true, "x")] => Math.sqrt(2) / 3,
        ["TRIMMEAN", column(1, 2, 3, 4, 100), 0.39] => 22.0, ["TRIMMEAN", column(1, 2, 3, 4, 100), 0.4] => 3.0, ["TRIMMEAN", column(1, 5), 0] => 3.0,
        ["PROB", column(1, 2, 3), column(0.2, 0.3, 0.5), 2] => 0.3, ["PROB", column(1, 2, 3), column(0.2, 0.3, 0.5), 2, 9] => 0.8, ["PROB", column(1, 2, 3), column(0.2, 0.3, 0.5), 9] => 0,
        ["SUMX2MY2", column(1, "x", 3), column(2, 5, 4)] => -10, ["SUMX2PY2", column(1, 3, 3), column(2, "x", 4)] => 30, ["SUMXMY2", column(1, 3, 3), column(2, 7, 4)] => 18,
        ["SERIESSUM", 2, 3, 2, column(5, 7)] => 5 * 8 + 7 * 32.0, ["PERCENTRANK", column(5), 5] => 1, ["PERCENTRANK.EXC", column(5), 5] => 0.5, ["PERCENTRANK", column(1, 2, 4), 1] => 0.0, ["PERCENTRANK", column(1, 2, 4), 4] => 1.0,
        ["PERCENTRANK", column(1, 4), 2, 1] => 0.3, ["PERCENTRANK", column(1, 4), 2, 5] => 0.33333, ["PERCENTRANK.EXC", column(1, 2, 4), 3] => 0.625
      }.each { |args, expected| expect(call(*args)).to expected.is_a?(Float) ? near(expected, 1e-7) : eq(expected), "#{args.inspect} gave #{call(*args)}" }
      expect(call("MODE.MULT", 3, 1, 3, 1, 2).rows).to eq([[3], [1]])
    end
  end

  it "tests samples by the distributions" do
    a = [3, 4, 5, 8, 9, 1, 2, 4, 5]; b = [6, 19, 3, 2, 14, 4, 5, 17, 1]; short = b.first(6)
    mean = ->(values) { values.sum / values.length.to_f }
    variance = ->(values) { values.sum { |value| (value - mean.call(values))**2 } / (values.length - 1) }
    differences = a.zip(b).map { |x, y| x - y }
    paired = mean.call(differences) / Math.sqrt(variance.call(differences) / 9)
    pooled = (8 * variance.call(a) + 5 * variance.call(short)) / 13
    equal = (mean.call(a) - mean.call(short)) / Math.sqrt(pooled * (1 / 9.0 + 1 / 6.0))
    errors = [variance.call(a) / 9, variance.call(short) / 6]
    unequal = (mean.call(a) - mean.call(short)) / Math.sqrt(errors.sum)
    freedom = errors.sum**2 / (errors[0]**2 / 8 + errors[1]**2 / 5)
    tail = ->(t, degrees) { integral(0.0, t.abs) { |x| Math.exp(-log_beta(degrees / 2.0, 0.5)) / Math.sqrt(degrees) * (1 + x * x / degrees)**(-(degrees + 1) / 2.0) }.then { |share| 0.5 - share } }
    aggregate_failures do
      [1, 2].each do |tails|
        expect(call("T.TEST", column(*a), column(*b), tails, 1)).to be_within(1e-8).of(tails * tail.call(paired, 8))
        expect(call("T.TEST", column(*a), column(*short), tails, 2)).to be_within(1e-8).of(tails * tail.call(equal, 13))
        expect(call("T.TEST", column(*short), column(*a), tails, 3)).to be_within(1e-8).of(tails * tail.call(unequal, freedom))
      end
      expect(call("F.TEST", column(*a), column(*short))).to near(2 * call("F.DIST", variance.call(a) / variance.call(short), 8, 5, true))
      expect(call("F.TEST", column(*short), column(*a))).to near(call("F.TEST", column(*a), column(*short)))
      expect(call("Z.TEST", column(*a), 4)).to near(1 - call("NORM.S.DIST", (mean.call(a) - 4) / Math.sqrt(variance.call(a) / 9), true))
      expect(call("Z.TEST", column(*a), 4, 2)).to near(1 - call("NORM.S.DIST", (mean.call(a) - 4) / (2 / 3.0), true))
      expect(call("Z.TEST", column(5), 4, 2)).to near(1 - call("NORM.S.DIST", 0.5, true))
      actual = [[58, 35], [11, 25], [10, 23]]; expected = [[45.35, 47.65], [17.56, 18.44], [16.09, 16.91]]
      statistic = ->(left, right) { left.flatten.zip(right.flatten).sum { |x, y| (x - y)**2 / y.to_f } }
      grid = ->(rows) { Furud::ArrayValue.new(rows: rows) }
      expect(call("CHISQ.TEST", grid.call(actual), grid.call(expected))).to near(call("CHISQ.DIST.RT", statistic.call(actual, expected), 2))
      expect(call("CHISQ.TEST", column(*actual.flatten), column(*expected.flatten))).to near(call("CHISQ.DIST.RT", statistic.call(actual, expected), 5))
      expect(call("CHISQ.TEST", grid.call([actual.flatten]), grid.call([expected.flatten]))).to near(call("CHISQ.DIST.RT", statistic.call(actual, expected), 5))
    end
  end
end
