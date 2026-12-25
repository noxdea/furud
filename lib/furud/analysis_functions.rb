# frozen_string_literal: true

require_relative "distributions"

module Furud
  # The functions for statistical analysis, matrices, number bases, units, and text patterns.
  module Functions
    MAX_PRODUCTS = 20_000_000
    MAX_BITS = 2**48
    # The digits of each base and the bits of the ten that hold negative numbers.
    BASES = { "BIN" => [2, 10], "OCT" => [8, 30], "DEC" => [10, nil], "HEX" => [16, 40] }.freeze
    ROMAN = { 1000 => "M", 900 => "CM", 500 => "D", 400 => "CD", 100 => "C", 90 => "XC", 50 => "L", 40 => "XL",
              10 => "X", 9 => "IX", 5 => "V", 4 => "IV", 1 => "I" }.freeze
    UNITS = {
      mass: { "g" => 1, "sg" => 14_593.902937206365, "lbm" => 453.59237, "u" => 1.66053906660e-24, "ozm" => 28.349523125,
              "grain" => 0.06479891, "cwt" => 45_359.237, "shweight" => 45_359.237, "uk_cwt" => 50_802.34544,
              "lcwt" => 50_802.34544, "stone" => 6_350.29318, "ton" => 907_184.74, "uk_ton" => 1_016_046.9088, "LTON" => 1_016_046.9088 },
      distance: { "m" => 1, "mi" => 1_609.344, "Nmi" => 1_852, "in" => 0.0254, "ft" => 0.3048, "yd" => 0.9144, "ang" => 1e-10,
                  "ell" => 1.143, "ly" => 9.4607304725808e15, "parsec" => 3.0856775814913674e16, "pc" => 3.0856775814913674e16,
                  "Picapt" => 0.0254 / 72, "Pica" => 0.0254 / 72, "pica" => 0.0254 / 6, "survey_mi" => 1_609.3472186944375 },
      time: { "yr" => 31_557_600, "day" => 86_400, "d" => 86_400, "hr" => 3_600, "mn" => 60, "min" => 60, "sec" => 1, "s" => 1 },
      pressure: { "Pa" => 1, "p" => 1, "atm" => 101_325, "at" => 101_325, "mmHg" => 133.322, "psi" => 6_894.757293168362, "Torr" => 101_325 / 760.0 },
      force: { "N" => 1, "dyn" => 1e-5, "dy" => 1e-5, "lbf" => 4.4482216152605, "pond" => 9.80665e-3 },
      energy: { "J" => 1, "e" => 1e-7, "c" => 4.184, "cal" => 4.1868, "eV" => 1.602176634e-19, "ev" => 1.602176634e-19,
                "HPh" => 2_684_519.537696173, "hh" => 2_684_519.537696173, "Wh" => 3_600, "wh" => 3_600,
                "flb" => 1.3558179483314004, "BTU" => 1_055.05585262, "btu" => 1_055.05585262 },
      power: { "HP" => 745.6998715822702, "h" => 745.6998715822702, "PS" => 735.49875, "W" => 1, "w" => 1 },
      magnetism: { "T" => 1, "ga" => 1e-4 },
      temperature: { "C" => [1, 273.15], "cel" => [1, 273.15], "F" => [5 / 9r, 459.67], "fah" => [5 / 9r, 459.67], "K" => [1, 0], "kel" => [1, 0],
                     "Rank" => [5 / 9r, 0], "Reau" => [5 / 4r, 218.52] },
      volume: { "tsp" => 4.92892159375e-3, "tspm" => 5e-3, "tbs" => 14.78676478125e-3, "oz" => 29.5735295625e-3, "cup" => 0.2365882365,
                "pt" => 0.473176473, "us_pt" => 0.473176473, "uk_pt" => 0.56826125, "qt" => 0.946352946, "uk_qt" => 1.1365225,
                "gal" => 3.785411784, "uk_gal" => 4.54609, "l" => 1, "L" => 1, "lt" => 1, "m3" => 1_000, "m^3" => 1_000,
                "in3" => 0.016387064, "in^3" => 0.016387064, "ft3" => 28.316846592, "ft^3" => 28.316846592,
                "yd3" => 764.554857984, "yd^3" => 764.554857984, "barrel" => 158.987294928, "bushel" => 35.23907016688 },
      area: { "m2" => 1, "m^2" => 1, "ha" => 10_000, "ar" => 100, "in2" => 0.00064516, "in^2" => 0.00064516, "ft2" => 0.09290304,
              "ft^2" => 0.09290304, "yd2" => 0.83612736, "yd^2" => 0.83612736, "mi2" => 2_589_988.110336, "mi^2" => 2_589_988.110336,
              "uk_acre" => 4_046.8564224, "us_acre" => 4_046.872609874252 },
      information: { "bit" => 1, "byte" => 8 },
      speed: { "m/s" => 1, "m/sec" => 1, "m/h" => 1 / 3_600.0, "m/hr" => 1 / 3_600.0, "mph" => 0.44704, "kn" => 1_852 / 3_600.0, "admkn" => 0.514773333333333 }
    }.freeze
    PREFIXES = { "Y" => 1e24, "Z" => 1e21, "E" => 1e18, "P" => 1e15, "T" => 1e12, "G" => 1e9, "M" => 1e6, "k" => 1e3, "h" => 100, "da" => 10,
                 "e" => 10, "d" => 0.1, "c" => 0.01, "m" => 1e-3, "u" => 1e-6, "n" => 1e-9, "p" => 1e-12, "f" => 1e-15, "a" => 1e-18, "z" => 1e-21, "y" => 1e-24 }.freeze
    BINARY_PREFIXES = %w[ki Mi Gi Ti Pi Ei Zi Yi].each_with_index.to_h { |prefix, index| [prefix, 1024**(index + 1)] }.freeze
    PREFIXED = %w[g u m ang ly parsec pc s sec Pa p atm at mmHg N dyn dy J e c cal eV ev Wh wh W w T ga K kel l L lt m2 m^2 m3 m^3 ar bit byte
                  m/s m/sec m/h m/hr].freeze
    private_constant :MAX_PRODUCTS, :MAX_BITS, :BASES, :ROMAN, :UNITS, :PREFIXES, :BINARY_PREFIXES, :PREFIXED

    module_function

    def register_distributions(registry)
      stats = Distributions
      # Each function under its current and its old name.
      add = lambda do |names, arity, &implementation|
        names.split.each { |name| register(registry, name, arity, &implementation) }
      end

      add.call("PHI", 1) { |x| stats.normal_density(float!(x)) }
      add.call("GAUSS", 1) { |x| Math.erf(float!(x) / Math.sqrt(2)) / 2 }
      add.call("STANDARDIZE", 3) { |x, mean, deviation| (float!(x) - number!(mean)) / positive!(deviation) }
      add.call("NORM.DIST NORMDIST", 4) do |x, mean, deviation, cumulative|
        sigma = positive!(deviation); z = (float!(x) - number!(mean)) / sigma
        truthy?(cumulative) ? stats.normal(z) : stats.normal_density(z) / sigma
      end
      add.call("NORM.S.DIST", 2) { |z, cumulative| truthy?(cumulative) ? stats.normal(float!(z)) : stats.normal_density(float!(z)) }
      add.call("NORMSDIST", 1) { |z| stats.normal(float!(z)) }
      add.call("NORM.INV NORMINV", 3) { |p, mean, deviation| number!(mean) + positive!(deviation) * stats.normal_quantile(float!(p)) }
      add.call("NORM.S.INV NORMSINV", 1) { |p| stats.normal_quantile(float!(p)) }
      add.call("LOGNORM.DIST", 4) do |x, mean, deviation, cumulative|
        value = positive!(x); sigma = positive!(deviation); z = (Math.log(value) - number!(mean)) / sigma
        truthy?(cumulative) ? stats.normal(z) : stats.normal_density(z) / (value * sigma)
      end
      add.call("LOGNORMDIST", 3) { |x, mean, deviation| stats.normal((Math.log(positive!(x)) - number!(mean)) / positive!(deviation)) }
      add.call("LOGNORM.INV LOGINV", 3) { |p, mean, deviation| Math.exp(number!(mean) + positive!(deviation) * stats.normal_quantile(float!(p))) }
      add.call("CONFIDENCE.NORM CONFIDENCE", 3) do |alpha, deviation, size|
        -stats.normal_quantile(stats.probability!(float!(alpha)) / 2) * positive!(deviation) / Math.sqrt(size!(size))
      end
      add.call("CONFIDENCE.T", 3) do |alpha, deviation, size|
        raise ZeroDivisionError if integer!(size) == 1

        stats.t_quantile(stats.probability!(float!(alpha)) / 2, size!(size) - 1) * positive!(deviation) / Math.sqrt(size!(size))
      end
      add.call("ERF", 1..2) { |from, to = nil| to.nil? ? Math.erf(float!(from)) : Math.erf(float!(to)) - Math.erf(float!(from)) }
      add.call("ERF.PRECISE", 1) { |x| Math.erf(float!(x)) }
      add.call("ERFC ERFC.PRECISE", 1) { |x| Math.erfc(float!(x)) }
      add.call("FISHER", 1) { |x| Math.atanh(float!(x)) }
      add.call("FISHERINV", 1) { |x| Math.tanh(float!(x)) }

      add.call("EXPON.DIST EXPONDIST", 3) do |x, rate, cumulative|
        value = not_negative!(x); lambda = positive!(rate)
        truthy?(cumulative) ? stats.exponential(lambda * value) : lambda * Math.exp(-lambda * value)
      end
      add.call("WEIBULL.DIST WEIBULL", 4) do |x, shape, scale, cumulative|
        value = not_negative!(x); a = positive!(shape); b = positive!(scale); power = (value / b)**a
        next stats.exponential(power) if truthy?(cumulative)
        next a < 1 ? ErrorValue.new(code: :num) : a == 1 ? 1 / b : 0 if value.zero?

        a / b * Math.exp((a - 1) * Math.log(value / b) - power)
      end
      add.call("GAMMA", 1) do |x|
        value = float!(x)
        raise RangeError if value <= 0 && value == value.floor

        Math.gamma(value)
      end
      add.call("GAMMALN GAMMALN.PRECISE", 1) { |x| stats.log_gamma(positive!(x)) }
      add.call("GAMMA.DIST GAMMADIST", 4) do |x, shape, scale, cumulative|
        value = not_negative!(x) / positive!(scale)
        truthy?(cumulative) ? stats.gamma(positive!(shape), value).first : stats.gamma_density(positive!(shape), value) / float!(scale)
      end
      add.call("GAMMA.INV GAMMAINV", 3) { |p, shape, scale| gamma_quantile(float!(p), positive!(shape)) * positive!(scale) }
      add.call("CHISQ.DIST", 3) do |x, freedom, cumulative|
        half = freedom!(freedom) / 2.0; value = not_negative!(x) / 2
        truthy?(cumulative) ? stats.gamma(half, value).first : stats.gamma_density(half, value) / 2
      end
      add.call("CHISQ.DIST.RT CHIDIST", 2) { |x, freedom| stats.gamma(freedom!(freedom) / 2.0, not_negative!(x) / 2).last }
      add.call("CHISQ.INV", 2) { |p, freedom| gamma_quantile(float!(p), freedom!(freedom) / 2.0) * 2 }
      add.call("CHISQ.INV.RT CHIINV", 2) { |p, freedom| gamma_quantile(float!(p), freedom!(freedom) / 2.0, tail: true) * 2 }

      add.call("BETA.DIST", 4..6) do |x, a, b, cumulative, low = 0, high = 1|
        width = float!(high) - float!(low); share = (float!(x) - float!(low)) / width
        raise RangeError unless width.positive? && share.between?(0, 1)

        truthy?(cumulative) ? stats.beta(positive!(a), positive!(b), share).first : stats.beta_density(positive!(a), positive!(b), share) / width
      end
      add.call("BETADIST", 3..5) { |x, a, b, low = 0, high = 1| registry.call("BETA.DIST", x, a, b, true, low, high) }
      add.call("BETA.INV BETAINV", 3..5) do |p, a, b, low = 0, high = 1|
        raise RangeError unless float!(high) > float!(low)

        probability = stats.probability!(float!(p)); a = positive!(a); b = positive!(b)
        share = 1 - stats.solve(probability, upper: 1.0) { |rest| stats.beta(a, b, 1 - rest, rest).first } if probability > 0.5
        share ||= stats.solve(-probability, upper: 1.0) { |value| -stats.beta(a, b, value).first }
        float!(low) + share * (float!(high) - float!(low))
      end
      add.call("T.DIST", 3) { |x, freedom, cumulative| truthy?(cumulative) ? stats.t(float!(x), freedom!(freedom)) : stats.t_density(float!(x), freedom!(freedom)) }
      add.call("T.DIST.RT", 2) { |x, freedom| stats.t(-float!(x), freedom!(freedom)) }
      add.call("T.DIST.2T", 2) { |x, freedom| 2 * stats.t_tail(not_negative!(x), freedom!(freedom)) }
      add.call("TDIST", 3) do |x, freedom, tails|
        raise RangeError unless [1, 2].include?(integer!(tails))

        integer!(tails) * stats.t_tail(not_negative!(x), freedom!(freedom))
      end
      add.call("T.INV", 2) do |p, freedom|
        probability = stats.probability!(float!(p))
        probability > 0.5 ? stats.t_quantile(1 - probability, freedom!(freedom)) : -stats.t_quantile(probability, freedom!(freedom))
      end
      add.call("T.INV.2T TINV", 2) do |p, freedom|
        float!(p) == 1 ? 0 : stats.t_quantile(stats.probability!(float!(p)) / 2, freedom!(freedom))
      end
      add.call("F.DIST", 4) do |x, first, second, cumulative|
        arguments = [not_negative!(x), freedom!(first), freedom!(second)]
        truthy?(cumulative) ? stats.f(*arguments).first : stats.f_density(*arguments)
      end
      add.call("F.DIST.RT FDIST", 3) { |x, first, second| stats.f(not_negative!(x), freedom!(first), freedom!(second)).last }
      add.call("F.INV", 3) do |p, first, second|
        1 / stats.solve(stats.probability!(float!(p))) { |x| x.zero? ? 1.0 : stats.f(x, freedom!(second), freedom!(first)).last }
      end
      add.call("F.INV.RT FINV", 3) { |p, first, second| stats.solve(stats.probability!(float!(p))) { |x| stats.f(x, freedom!(first), freedom!(second)).last } }

      add.call("BINOM.DIST BINOMDIST", 4) do |successes, trials, probability, cumulative|
        binomial(integer!(successes), integer!(trials), share!(probability), cumulative: truthy?(cumulative))
      end
      add.call("BINOM.DIST.RANGE", 3..4) do |trials, probability, from, to = from|
        n = integer!(trials); p = share!(probability); low = integer!(from); high = integer!(to)
        raise RangeError unless low.between?(0, high) && high <= n

        low == high ? binomial(low, n, p) : binomial(high, n, p, cumulative: true) - (low.zero? ? 0 : binomial(low - 1, n, p, cumulative: true))
      end
      add.call("BINOM.INV CRITBINOM", 3) do |trials, probability, alpha|
        n = integer!(trials); p = share!(probability); target = stats.probability!(float!(alpha))
        raise RangeError if n.negative?

        # The sums of the terms meet a probability such as 0.5 only up to rounding.
        (0..n).bsearch { |k| binomial(k, n, p, cumulative: true) >= target * (1 - 1e-14) }
      end
      add.call("NEGBINOM.DIST", 4) { |failures, successes, probability, cumulative| negative_binomial(failures, successes, probability, truthy?(cumulative)) }
      add.call("NEGBINOMDIST", 3) { |failures, successes, probability| negative_binomial(failures, successes, probability, false) }
      add.call("POISSON.DIST POISSON", 3) do |events, mean, cumulative|
        k = integer!(events); average = not_negative!(mean)
        raise RangeError if k.negative?
        next k.zero? || truthy?(cumulative) ? 1 : 0 if average.zero?

        truthy?(cumulative) ? stats.gamma(k + 1.0, average).last : Math.exp(k * Math.log(average) - average - stats.log_gamma(k + 1))
      end
      add.call("HYPGEOM.DIST", 5) { |*xs, cumulative| hypergeometric(*xs.map { |x| integer!(x) }, truthy?(cumulative)) }
      add.call("HYPGEOMDIST", 4) { |*xs| hypergeometric(*xs.map { |x| integer!(x) }, false) }
      add.call("PERMUT", 2) do |n, k|
        n = integer!(n); k = integer!(k)
        raise RangeError unless k.between?(0, n) && k <= 10_000

        (n - k + 1..n).reduce(1, :*)
      end
      add.call("PERMUTATIONA", 2) do |n, k|
        raise RangeError if integer!(n).negative? || integer!(k).negative?

        integer!(k).zero? ? 1 : power(integer!(n), integer!(k))
      end
    end

    def register_samples(registry)
      register(registry, "DEVSQ", 1..255) { |*xs| squares(numeric_values(xs)) }
      register(registry, "AVEDEV", 1..255) do |*xs|
        values = numeric_values(xs)
        raise RangeError if values.empty?

        mean = values.sum.to_f / values.length
        values.sum { |value| (value - mean).abs } / values.length
      end
      register(registry, "HARMEAN", 1..255) do |*xs|
        values = numeric_values(xs)
        raise RangeError if values.empty? || !values.all?(&:positive?)

        values.length / values.sum { |value| 1.0 / value }
      end
      register(registry, "SKEW", 1..255) do |*xs|
        n, cubes = moment(numeric_values(xs), 3, sample: true)
        n < 3 ? ErrorValue.new(code: :div0) : cubes * n / ((n - 1.0) * (n - 2))
      end
      register(registry, "SKEW.P", 1..255) { |*xs| moment(numeric_values(xs), 3, sample: false).then { |n, cubes| cubes / n } }
      register(registry, "KURT", 1..255) do |*xs|
        n, fourths = moment(numeric_values(xs), 4, sample: true)
        next ErrorValue.new(code: :div0) if n < 4

        fourths * n * (n + 1) / ((n - 1.0) * (n - 2) * (n - 3)) - 3.0 * (n - 1)**2 / ((n - 2) * (n - 3))
      end
      %w[VARA VARPA STDEVA STDEVPA].each do |name|
        register(registry, name, 1..255) do |*xs|
          result = variance(comparable_values(xs), sample: !name.end_with?("PA"))
          name.start_with?("VAR") || result.is_a?(ErrorValue) ? result : Math.sqrt(result)
        end
      end
      register(registry, "TRIMMEAN", 2) do |array, percent|
        values = numeric_values([array]).sort; share = float!(percent)
        raise RangeError unless share >= 0 && share < 1 && values.any?

        cut = (decimal(values.length * share) / 2).floor
        average(values[cut...values.length - cut])
      end
      register(registry, "MODE.MULT", 1..255) do |*xs|
        frequencies = numeric_values(xs).tally; most = frequencies.values.max
        most.to_i > 1 ? ArrayValue.new(rows: frequencies.select { |_, count| count == most }.keys.map { |value| [value] }) : ErrorValue.new(code: :na)
      end
      %w[PERCENTRANK PERCENTRANK.INC PERCENTRANK.EXC].each do |name|
        register(registry, name, 2..3) { |array, x, digits = 3| percent_rank(numeric_values([array]).sort, number!(x), integer!(digits), name.end_with?("EXC") ? 1 : 0) }
      end
      register(registry, "PROB", 3..4) do |values, shares, low, high = low|
        cells = flatten([values]).map { |value| number!(value) }; weights = flatten([shares]).map { |value| number!(value) }
        next ErrorValue.new(code: :na) unless cells.length == weights.length
        raise RangeError unless weights.all? { |weight| weight.between?(0, 1) } && (weights.sum - 1).abs < 1e-9

        cells.zip(weights).sum { |value, weight| value.between?(number!(low), number!(high)) ? weight : 0 }
      end
      { "SUMX2MY2" => ->(x, y) { x * x - y * y }, "SUMX2PY2" => ->(x, y) { x * x + y * y }, "SUMXMY2" => ->(x, y) { (x - y)**2 } }.each do |name, term|
        register(registry, name, 2) do |xs, ys|
          left = flatten([xs]); right = flatten([ys])
          left.length == right.length ? left.zip(right).sum { |x, y| numeric?(x) && numeric?(y) ? term.call(number!(x), number!(y)) : 0 } : ErrorValue.new(code: :na)
        end
      end
      register(registry, "SERIESSUM", 4) do |x, first, step, coefficients|
        flatten([coefficients]).each_with_index.sum { |factor, index| number!(factor) * float!(x)**(number!(first) + index * number!(step)) }
      end
      register(registry, "PEARSON", 2, &registry["CORREL"].implementation)
      { "COVARIANCE.P" => 0, "COVAR" => 0, "COVARIANCE.S" => 1 }.each do |name, lost|
        register(registry, name, 2) do |xs, ys|
          count = flatten([xs]).zip(flatten([ys])).count { |pair| pair.all? { |value| numeric?(value) } }
          divide(deviations(xs, ys)[2], count - lost)
        end
      end
      register(registry, "STEYX", 2) do |ys, xs|
        xx, yy, xy, = deviations(xs, ys)
        count = flatten([xs]).zip(flatten([ys])).count { |pair| pair.all? { |value| numeric?(value) } }
        raise ZeroDivisionError if count < 3

        Math.sqrt([(yy - divide(xy * xy, xx)) / (count - 2), 0].max)
      end
      %w[T.TEST TTEST].each do |name|
        register(registry, name, 4) do |first, second, tails, type|
          raise RangeError unless [1, 2].include?(integer!(tails)) && [1, 2, 3].include?(integer!(type))
          next ErrorValue.new(code: :na) if integer!(type) == 1 && flatten([first]).length != flatten([second]).length

          statistic, freedom = t_statistic(first, second, integer!(type))
          integer!(tails) * Distributions.t_tail(statistic.abs, freedom)
        end
      end
      %w[F.TEST FTEST].each do |name|
        register(registry, name, 2) do |*xs|
          samples = xs.map { |x| numeric_values([x]) }
          raise ZeroDivisionError if samples.any? { |values| values.length < 2 }

          ratio = divide(*samples.map { |values| variance(values, sample: true) })
          raise ZeroDivisionError if ratio.zero?

          2 * Distributions.f(ratio, *samples.map { |values| values.length - 1 }).min
        end
      end
      %w[CHISQ.TEST CHITEST].each do |name|
        register(registry, name, 2) do |actual, expected|
          left = row_matrix(actual); right = row_matrix(expected)
          rows = left.length; columns = left.first.length
          next ErrorValue.new(code: :na) if [rows, columns] != [right.length, right.first.length] || rows * columns == 1

          statistic = left.flatten(1).zip(right.flatten(1)).sum { |x, y| divide((number!(x) - number!(y))**2, number!(y)) }
          Distributions.gamma((rows == 1 || columns == 1 ? rows * columns - 1 : (rows - 1) * (columns - 1)) / 2.0, statistic / 2).last
        end
      end
      %w[Z.TEST ZTEST].each do |name|
        register(registry, name, 2..3) do |array, x, deviation = nil|
          values = numeric_values([array])
          next ErrorValue.new(code: :na) if values.empty?

          sigma = deviation.nil? ? Math.sqrt(values.length < 2 ? raise(ZeroDivisionError) : variance(values, sample: true)) : positive!(deviation)
          Distributions.normal(-divide(average(values) - number!(x), sigma / Math.sqrt(values.length)))
        end
      end
    end

    def register_matrices(registry)
      register(registry, "MMULT", 2) do |left, right|
        a = numeric_matrix(left); b = numeric_matrix(right).transpose
        raise ArgumentError, "matrix shapes differ" unless a.first.length == b.first.length
        raise RangeError, "matrix is too large" if a.length * b.length * b.first.length > MAX_PRODUCTS || a.length * b.length > MAX_CELLS

        ArrayValue.new(rows: a.map { |row| b.map { |column| row.zip(column).sum { |x, y| x * y } } })
      end
      register(registry, "MDETERM", 1) { |x| plain(eliminate(square_matrix(x)).last) }
      register(registry, "MINVERSE", 1) do |x|
        inverse, determinant = eliminate(square_matrix(x))
        raise RangeError, "matrix is singular" if determinant.zero?

        ArrayValue.new(rows: inverse.map { |row| row.map { |value| plain(value) } })
      end
      register(registry, "MUNIT", 1) do |size|
        n = integer!(size)
        raise ArgumentError, "size must be positive" unless n.positive?
        raise RangeError if n * n > MAX_CELLS

        ArrayValue.new(rows: Array.new(n) { |row| Array.new(n) { |column| row == column ? 1 : 0 } })
      end
      register(registry, "LINEST", 1..4) { |ys, xs = nil, constant = nil, statistics = false| regression_table(regression(ys, xs, constant), truthy?(statistics)) { |x| x } }
      register(registry, "LOGEST", 1..4) { |ys, xs = nil, constant = nil, statistics = false| regression_table(regression(ys, xs, constant, logarithmic: true), truthy?(statistics)) { |x| Math.exp(x) } }
      { "TREND" => false, "GROWTH" => true }.each do |name, logarithmic|
        register(registry, name, 1..4) do |ys, xs = nil, targets = nil, constant = nil|
          fit = regression(ys, xs, constant, logarithmic: logarithmic)
          given = targets || xs
          rows = given.nil? ? row_matrix(ys).each_with_index.map { |row, i| row.each_index.map { |j| i * row.length + j + 1 } } : numeric_matrix(given)
          predict = lambda do |values|
            value = values.zip(fit[:slopes]).sum(fit[:intercept]) { |x, slope| x.to_r * slope }.to_f
            logarithmic ? Math.exp(value) : value
          end
          single = fit[:slopes].length == 1
          raise ArgumentError, "matrix shapes differ" unless single || fit[:slopes].length == (fit[:across] ? rows.length : rows.first.length)
          next ArrayValue.new(rows: rows.map { |row| row.map { |x| predict.call([x]) } }) if single

          ArrayValue.new(rows: fit[:across] ? [rows.transpose.map(&predict)] : rows.map { |row| [predict.call(row)] })
        end
      end
    end

    def register_conversions(registry)
      BASES.to_a.permutation(2) do |(from, (radix, bits)), (to, (target, target_bits))|
        register(registry, "#{from}2#{to}", to == "DEC" ? 1 : 1..2) do |value, places = nil|
          number = bits ? signed_digits(text(value), radix, bits) : integer!(value)
          target_bits ? digits_of(number, target, target_bits, places && integer!(places)) : number
        end
      end
      register(registry, "BASE", 2..3) do |number, radix, length = 0|
        value = integer!(number)
        raise RangeError unless value.between?(0, 2**53 - 1) && integer!(radix).between?(2, 36) && integer!(length).between?(0, 255)

        value.to_s(integer!(radix)).upcase.rjust(integer!(length), "0")
      end
      register(registry, "DECIMAL", 2) do |digits, radix|
        raise RangeError unless integer!(radix).between?(2, 36)

        value = text(digits).strip
        value = value.sub(/\A0?x/i, "") if integer!(radix) == 16
        Integer(value.include?("_") ? "" : value, integer!(radix))
      rescue ArgumentError
        ErrorValue.new(code: :num)
      end
      { "BITAND" => :&, "BITOR" => :|, "BITXOR" => :^ }.each do |name, operator|
        register(registry, name, 2) { |a, b| bits!(a).public_send(operator, bits!(b)) }
      end
      { "BITLSHIFT" => 1, "BITRSHIFT" => -1 }.each do |name, sign|
        register(registry, name, 2) do |number, amount|
          raise RangeError if integer!(amount).abs > 53

          bits!(bits!(number) << sign * integer!(amount))
        end
      end
      register(registry, "DELTA", 1..2) { |a, b = 0| number!(a) == number!(b) ? 1 : 0 }
      register(registry, "GESTEP", 1..2) { |a, step = 0| number!(a) >= number!(step) ? 1 : 0 }
      register(registry, "ROMAN", 1..2) do |number, form = 0|
        value = integer!(number)
        raise ArgumentError, "unsupported number or form" unless value.between?(0, 3_999) && [0, true].include?(form)

        ROMAN.map { |step, letters| (value / step).tap { value %= step }.then { |times| letters * times } }.join
      end
      register(registry, "ARABIC", 1) do |roman|
        letters = text(roman).strip.upcase
        raise ArgumentError, "not a Roman numeral" unless letters.length <= 255 && letters.match?(/\A-?[MDCLXVI]*\z/)

        values = letters.delete("-").each_char.map { |letter| ROMAN.key(letter) }
        total = values.each_with_index.sum { |value, index| value < (values[index + 1] || 0) ? -value : value }
        letters.start_with?("-") ? -total : total
      end
      register(registry, "CONVERT", 3) do |number, from, to|
        source, target = [from, to].map { |unit| unit_scale(text(unit)) }
        next ErrorValue.new(code: :na) unless source && target && source.first == target.first

        simplify(((number!(number).to_r + source[2]) * source[1] / target[1] - target[2]).then { |value| Rational(Kernel.format("%.15g", value)) })
      end
      { "ISPMT" => 4, "DOLLARDE" => 2, "DOLLARFR" => 2, "FVSCHEDULE" => 2, "PDURATION" => 3, "RRI" => 3 }.each do |name, arity|
        register(registry, name, arity) { |*xs| public_send(:"financial_#{name.downcase}", *xs) }
      end
      register(registry, "RANDARRAY", 0..5, volatile: true) do |rows = 1, columns = 1, low = 0, high = 1, whole = false|
        height, width = [rows, columns].map { |size| size.nil? ? 1 : integer!(size) }
        bounds = [low || 0, high.nil? ? 1 : high].map { |value| truthy?(whole) ? integer!(value) : float!(value) }
        raise ArgumentError, "invalid size or bounds" unless height.positive? && width.positive? && bounds.first <= bounds.last
        raise RangeError if height * width > MAX_CELLS

        ArrayValue.new(rows: Array.new(height) { Array.new(width) { rand(Range.new(*bounds)) } })
      end
    end

    def register_patterns(registry)
      register(registry, "ASC", 1) { |s| text(s).tr("！-～　", "!-~ ").gsub(/[\u3001-\u30FC]/) { |character| half_width.fetch(character, character) } }
      %w[JIS DBCS].each do |name|
        register(registry, name, 1) { |s| text(s).tr("!-~ ", "！-～　").gsub(/[\uFF61-\uFF9F][\uFF9E\uFF9F]?/) { |kana| full_width[kana] || kana.each_char.map { |part| full_width[part] }.join } }
      end
      # Counts as a Japanese Excel does, where characters outside of half-width text take two bytes.
      register(registry, "LENB", 1) { |s| text(s).each_char.sum { |character| character.match?(/[\u0000-\u007F\uFF61-\uFF9F]/) ? 1 : 2 } }
      register(registry, "YEN", 1..2) do |x, digits = 0|
        value = registry.call("FIXED", x, digits)
        value.is_a?(String) ? value.sub(/\A-?/) { |sign| "#{sign}¥" } : value
      end
      register(registry, "REGEXTEST", 2..3) { |s, pattern, ignore_case = 0| matching(pattern, ignore_case) { |regexp| text(s).match?(regexp) } }
      register(registry, "REGEXEXTRACT", 2..4) do |s, pattern, mode = 0, ignore_case = 0|
        raise ArgumentError, "unknown mode" unless integer!(mode).between?(0, 2)

        matching(pattern, ignore_case) do |regexp|
          found = regexp.match(text(s)) or next ErrorValue.new(code: :na)
          next found[0] if integer!(mode).zero?
          next ArrayValue.new(rows: text(s).to_enum(:scan, regexp).map { [Regexp.last_match[0]] }) if integer!(mode) == 1

          found.captures.empty? ? raise(ArgumentError, "no groups") : ArrayValue.new(rows: [found.captures.map(&:to_s)])
        end
      end
      register(registry, "REGEXREPLACE", 3..5) do |s, pattern, replacement, occurrence = 0, ignore_case = 0|
        matching(pattern, ignore_case) do |regexp|
          value = text(s); wanted = integer!(occurrence); count = 0
          wanted += value.scan(regexp).length + 1 if wanted.negative?
          joined(value.gsub(regexp) do |match|
            count += 1
            found = Regexp.last_match
            next match unless integer!(occurrence).zero? || count == wanted

            text(replacement).gsub(/\$(?:(\d{1,2})|\$)/) { Regexp.last_match(1) ? found[Regexp.last_match(1).to_i].to_s : "$" }
          end)
        end
      end
    end

    # Half-width katakana by the full-width form, such as "ガ" => "ｶﾞ". Built on first use, since normalization loads large tables.
    def half_width
      @half_width ||= [*"\uFF61".."\uFF9F"].flat_map { |kana| [kana, "#{kana}\uFF9E", "#{kana}\uFF9F"] }
        .to_h { |half| [half.unicode_normalize(:nfkc), half] }.select { |full, _| full.length == 1 }
        .merge("\u309B" => "\uFF9E", "\u309C" => "\uFF9F").freeze
    end

    def full_width = @full_width ||= half_width.invert.freeze

    def positive!(value) = float!(value).tap { |number| raise RangeError, "must be positive" unless number.positive? }
    def not_negative!(value) = float!(value).tap { |number| raise RangeError, "must not be negative" if number.negative? }
    def share!(value) = float!(value).tap { |number| raise RangeError, "not a probability" unless number.between?(0, 1) }
    def size!(value) = integer!(value).tap { |number| raise RangeError, "must be positive" unless number.positive? }
    def freedom!(value) = size!(value).tap { |number| raise RangeError, "too many degrees of freedom" if number > 10**10 }
    def bits!(value) = integer!(value).tap { |number| raise RangeError unless number.between?(0, MAX_BITS - 1) && number == number!(value) }

    def gamma_quantile(probability, shape, tail: false)
      Distributions.probability!(probability)
      above = tail ? probability : 1 - probability
      return Distributions.solve(above) { |x| Distributions.gamma(shape, x).last } if tail || above < 0.5

      # The lower share rises, so its negative falls.
      Distributions.solve(-probability) { |x| -Distributions.gamma(shape, x).first }
    end

    def binomial(successes, trials, probability, cumulative: false)
      raise RangeError unless successes.between?(0, trials)
      return (successes == trials ? 1.0 : Distributions.beta(successes + 1.0, (trials - successes).to_f, probability).last) if cumulative && trials > 50
      return (0..successes).sum { |k| binomial(k, trials, probability) }.clamp(0, 1) if cumulative
      return choose(trials, successes) * probability**successes * (1 - probability)**(trials - successes) if trials <= 1_000
      return successes == (probability.zero? ? 0 : trials) ? 1.0 : 0.0 if [0, 1].include?(probability)

      ways = Distributions.log_gamma(trials + 1) - Distributions.log_gamma(successes + 1) - Distributions.log_gamma(trials - successes + 1)
      Math.exp(ways + successes * Math.log(probability) + (trials - successes) * Math.log(1 - probability))
    end

    def negative_binomial(failures, successes, probability, cumulative)
      f = integer!(failures); s = integer!(successes); p = share!(probability)
      raise RangeError if f.negative? || s < 1
      return Distributions.beta(s.to_f, f + 1.0, p).first if cumulative

      s / (f + s).to_f * binomial(s, f + s, p)
    end

    def hypergeometric(successes, draws, marked, total, cumulative)
      least = [0, draws + marked - total].max
      raise RangeError unless draws.between?(1, total) && marked.between?(1, total) && successes.between?(0, [draws, marked].min)
      return 0 if successes < least

      ways = (cumulative ? least..successes : successes..successes).sum { |k| choose(marked, k) * choose(total - marked, draws - k) }
      Rational(ways, choose(total, draws)).to_f
    end

    def squares(values)
      raise RangeError if values.empty?

      mean = values.sum.to_f / values.length
      values.sum { |value| (value - mean)**2 }
    end

    # The number of values, and the sum of a power of their standardized distances from the mean.
    def moment(values, exponent, sample:)
      raise ZeroDivisionError if values.length < 2

      mean = values.sum.to_f / values.length
      deviation = Math.sqrt(variance(values, sample: sample))
      [values.length, values.sum { |value| divide(value - mean, deviation)**exponent }]
    end

    def percent_rank(sorted, value, digits, margin)
      raise RangeError if sorted.empty? || digits < 1
      return ErrorValue.new(code: :na) unless value.between?(sorted.first, sorted.last)
      return 1 if sorted.length == 1 && margin.zero?

      position = sorted.index { |item| item >= value }
      position -= (sorted[position] - value) / (sorted[position] - sorted[position - 1]).to_f if sorted[position] != value
      round_toward((position + margin) / (sorted.length - 1.0 + 2 * margin), digits, :floor)
    end

    # The t statistic of two samples and its degrees of freedom.
    def t_statistic(first, second, type)
      if type == 1
        differences = flatten([first]).zip(flatten([second])).filter_map { |x, y| number!(x) - number!(y) if numeric?(x) && numeric?(y) }
        raise ZeroDivisionError if differences.length < 2

        return [divide(average(differences), Math.sqrt(variance(differences, sample: true) / differences.length)), differences.length - 1]
      end

      samples = [first, second].map { |sample| numeric_values([sample]) }
      raise ZeroDivisionError if samples.any? { |values| values.length < 2 }

      sizes = samples.map(&:length); variances = samples.map { |values| variance(values, sample: true) }
      difference = average(samples.first) - average(samples.last)
      if type == 2
        freedom = sizes.sum - 2
        pooled = variances.zip(sizes).sum { |value, size| value * (size - 1) } / freedom
        [divide(difference, Math.sqrt(pooled * sizes.sum { |size| 1.0 / size })), freedom]
      else
        errors = variances.zip(sizes).map { |value, size| value / size }
        [divide(difference, Math.sqrt(errors.sum)), divide(errors.sum**2, errors.zip(sizes).sum { |error, size| error**2 / (size - 1) })]
      end
    end

    def numeric_matrix(value)
      row_matrix(value).map { |row| row.map { |cell| numeric?(cell) ? number!(cell) : raise(ArgumentError, "matrix holds no number") } }
    end

    # Small matrices are solved exactly, so that a singular one is found.
    def square_matrix(value)
      rows = numeric_matrix(value)
      raise ArgumentError, "matrix is not square" unless rows.length == rows.first.length
      raise RangeError, "matrix is too large" if rows.length**3 > MAX_PRODUCTS

      rows.map { |row| row.map { |cell| rows.length <= 16 ? cell.to_r : cell.to_f } }
    end

    # The inverse and the determinant. Columns that depend on earlier ones are left out if they may be.
    def eliminate(rows, dependent: nil)
      size = rows.length; determinant = 1
      work = rows.each_with_index.map { |row, index| row + Array.new(size) { |column| column == index ? 1 : 0 } }
      size.times do |column|
        pivot = dependent ? column : (column...size).max_by { |row| work[row][column].abs }
        if work[pivot][column].zero?
          return [nil, 0] unless dependent

          dependent << column
          next
        end
        unless pivot == column
          work[pivot], work[column] = work[column], work[pivot]
          determinant = -determinant
        end
        divisor = work[column][column]; determinant *= divisor
        line = work[column] = work[column].map { |value| value / divisor }
        size.times do |row|
          factor = work[row][column]
          work[row] = work[row].zip(line).map { |value, other| value - factor * other } unless row == column || factor.zero?
        end
      end
      [work.map { |row| row.drop(size) }, determinant]
    end

    def plain(value) = value.is_a?(Rational) ? simplify(value) : value

    # Least squares with exact arithmetic, which tells columns that depend on each other for certain.
    def regression(ys, xs, constant, logarithmic: false)
      targets = numeric_matrix(ys); y = targets.flatten(1)
      raise RangeError if logarithmic && !y.all?(&:positive?)

      y = y.map { |value| (logarithmic ? Math.log(value) : value).to_r }
      table = xs.nil? ? targets.each_with_index.map { |row, i| row.each_index.map { |j| i * row.length + j + 1 } } : numeric_matrix(xs)
      across = targets.length == 1 && targets.first.length > 1
      columns = if table.length == targets.length && table.first.length == targets.first.length then [table.flatten(1)]
                elsif across && table.first.length == y.length then table
                elsif targets.first.length == 1 && table.length == y.length then table.transpose
                else raise ArgumentError, "matrix shapes differ"
                end
      raise RangeError, "too many variables" if columns.length > 64 || columns.length**2 * y.length > MAX_PRODUCTS / 10

      columns = columns.map { |column| column.map(&:to_r) }
      free = constant.nil? || truthy?(constant)
      design = free ? [Array.new(y.length, 1r), *columns] : columns
      dependent = []
      normal = design.map { |a| design.map { |b| a.zip(b).sum { |p, q| p * q } } }
      inverse, = eliminate(normal, dependent: dependent)
      products = design.map { |column| column.zip(y).sum { |p, q| p * q } }
      kept = design.each_index.to_a - dependent
      factors = design.each_index.map { |i| kept.include?(i) ? kept.sum { |j| inverse[i][j] * products[j] } : 0r }
      { y: y, design: design, factors: factors, inverse: inverse, kept: kept, free: free, across: across,
        intercept: free ? factors.first : 0r, slopes: free ? factors.drop(1) : factors }
    end

    def regression_table(fit, statistics)
      missing = ErrorValue.new(code: :na)
      first = [*fit[:slopes].reverse, fit[:intercept]].map { |value| yield(value.to_f) }
      return ArrayValue.new(rows: [first]) unless statistics

      y = fit[:y]; estimates = fit[:design].transpose.map { |row| row.zip(fit[:factors]).sum { |x, factor| x * factor } }
      mean = fit[:free] ? y.sum / y.length : 0
      residual = y.zip(estimates).sum { |actual, estimate| (actual - estimate)**2 }
      explained = estimates.sum { |estimate| (estimate - mean)**2 }
      freedom = y.length - fit[:kept].length
      variables = fit[:kept].length - (fit[:free] ? 1 : 0)
      spread = freedom.positive? ? residual / freedom : 0r
      errors = fit[:factors].each_index.map { |i| fit[:kept].include?(i) ? Math.sqrt(spread * fit[:inverse][i][i]) : 0 }
      errors = fit[:free] ? [*errors.drop(1).reverse, errors.first] : [*errors.reverse, missing]
      ratio = residual.zero? || variables.zero? || freedom.zero? ? ErrorValue.new(code: :num) : (explained / variables / spread).to_f
      rows = [[(explained + residual).zero? ? 1 : (explained / (explained + residual)).to_f, Math.sqrt(spread)], [ratio, freedom], [explained.to_f, residual.to_f]]
      ArrayValue.new(rows: [first, errors, *rows.map { |row| row + [missing] * (first.length - 2) }])
    end

    def signed_digits(text, radix, bits)
      text = "0" if text.empty?
      raise RangeError unless text.length <= 10 && text.match?(/\A\h+\z/) && text.each_char.all? { |digit| digit.hex < radix }

      value = text.to_i(radix)
      value >= 2**(bits - 1) ? value - 2**bits : value
    end

    def digits_of(number, radix, bits, places)
      raise RangeError unless number.between?(-2**(bits - 1), 2**(bits - 1) - 1)
      return (number + 2**bits).to_s(radix).upcase if number.negative?

      digits = number.to_s(radix).upcase
      raise RangeError if places && !places.between?(digits.length, 10)

      digits.rjust(places || 0, "0")
    end

    # The kind of a unit, its size, and the offset of its zero point.
    def unit_scale(unit)
      UNITS.each do |kind, units|
        return [kind, *(units[unit].is_a?(Array) ? units[unit].map(&:to_r) : [units[unit].to_r, 0r])] if units.key?(unit)
      end
      base = PREFIXED.find { |name| unit.end_with?(name) && (PREFIXES[unit.delete_suffix(name)] || BINARY_PREFIXES[unit.delete_suffix(name)]) } or return
      prefix = unit.delete_suffix(base); kind, size, = unit_scale(base)
      return if BINARY_PREFIXES.key?(prefix) && kind != :information

      exponent = base[/[23]\z/].to_i.clamp(1..)
      [kind, size * Rational((PREFIXES[prefix] || BINARY_PREFIXES[prefix]).to_s)**exponent, 0r]
    end

    def matching(pattern, ignore_case)
      yield Regexp.new(text(pattern), truthy?(ignore_case) ? Regexp::IGNORECASE : 0, timeout: 1.0)
    rescue RegexpError => error
      raise ArgumentError, error.message
    end

    def financial_ispmt(rate, period, periods, present) = -number!(present) * float!(rate) * (1 - divide(number!(period), number!(periods)))
    def financial_fvschedule(principal, rates) = flatten([rates]).reduce(number!(principal)) { |value, rate| value * (1 + number!(rate)) }
    def financial_rri(periods, present, future) = divide(number!(future), positive!(present))**(1 / positive!(periods)) - 1

    def financial_pduration(rate, present, future)
      (Math.log(positive!(future)) - Math.log(positive!(present))) / Math.log(1 + positive!(rate))
    end

    # Between a decimal price and one such as 1.02, which stands for 1 and 2/16.
    def fractional_price(price, fraction, to_decimal)
      parts = integer!(fraction)
      raise RangeError if parts.negative?
      raise ZeroDivisionError if parts.zero?

      value = decimal(number!(price)); whole = value.truncate; scale = 10**Math.log10(parts).ceil
      simplify(whole + (value - whole) * (to_decimal ? Rational(scale, parts) : Rational(parts, scale)))
    end

    def financial_dollarde(price, fraction) = fractional_price(price, fraction, true)
    def financial_dollarfr(price, fraction) = fractional_price(price, fraction, false)
  end
end
