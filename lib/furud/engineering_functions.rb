# frozen_string_literal: true

module Furud
  # The functions for complex numbers, Bessel functions, and depreciation over parts of periods.
  module Functions
    MAX_BESSEL_ORDER = 100_000
    EULER_GAMMA = 0.5772156649015329
    COMPLEX_NUMBER = /\A(?<real>[+-]?(?:\d+\.?\d*|\.\d+)(?:E[+-]?\d+)?(?![\d.ij]))?(?:(?<imaginary>[+-]?(?:(?:\d+\.?\d*|\.\d+)(?:E[+-]?\d+)?)?)(?<unit>[ij]))?\z/i.freeze
    private_constant :MAX_BESSEL_ORDER, :EULER_GAMMA, :COMPLEX_NUMBER

    module_function

    def register_engineering(registry)
      register(registry, "COMPLEX", 2..3) do |real, imaginary, unit = "i"|
        raise ArgumentError unless %w[i j].include?(unit = unit.nil? ? "i" : text(unit))

        complex_text(Complex(float!(real), float!(imaginary)), unit)
      end
      { "IMREAL" => :real, "IMAGINARY" => :imaginary, "IMABS" => :abs }.each do |name, part|
        register(registry, name, 1) { |x| complex!(x).first.public_send(part) }
      end
      register(registry, "IMARGUMENT", 1) { |x| (z = complex!(x).first).zero? ? ErrorValue.new(code: :div0) : z.arg }
      complex_functions.each do |name, function|
        register(registry, name, 1) do |x|
          z, unit = complex!(x)
          complex_text(function.call(z), unit)
        end
      end
      register(registry, "IMPOWER", 2) do |x, power|
        z, unit = complex!(x); n = float!(power)
        raise RangeError if z.zero? && !n.positive?

        complex_text(z.zero? ? z : Complex.polar(z.abs**n, z.arg * n), unit)
      end
      register(registry, "IMSUB", 2) { |a, b| combine_complex([a, b], :-) }
      register(registry, "IMDIV", 2) { |a, b| complex!(b).first.zero? ? ErrorValue.new(code: :num) : combine_complex([a, b], :/) }
      register(registry, "IMSUM", 1..255) { |*xs| combine_complex(flatten(xs).compact, :+) }
      register(registry, "IMPRODUCT", 1..255) { |*xs| combine_complex(flatten(xs).compact, :*) }

      register(registry, "BESSELJ", 2) { |x, n| signed_bessel(float!(x), order!(n)) { |a, order| bessel_j(order, a) } }
      register(registry, "BESSELI", 2) { |x, n| signed_bessel(float!(x), order!(n)) { |a, order| bessel_i(order, a) } }
      register(registry, "BESSELY", 2) { |x, n| bessel_y(order!(n), positive!(x)) }
      register(registry, "BESSELK", 2) { |x, n| bessel_k(order!(n), positive!(x)) }

      register(registry, "ACOT", 1) { |x| Math::PI / 2 - Math.atan(float!(x)) }
      register(registry, "ACOTH", 1) { |x| Math.atanh(1 / float!(x)) }
      register(registry, "PERCENTOF", 2) { |subset, all| divide(numeric_values([subset]).sum, numeric_values([all]).sum) }
      %w[ARRAYTOTEXT VALUETOTEXT].each do |name|
        register(registry, name, 1..2) do |value, format = 0|
          raise ArgumentError unless [0, 1].include?(strict = integer!(format))

          joined(strict == 1 ? strict_text(value, name == "ARRAYTOTEXT") : row_matrix(value).flatten.map { |cell| shown_text(cell) }.join(", "))
        end
      end
      register(registry, "VDB", 5..7) do |cost, salvage, life, first, last, factor = 2, no_switch = false|
        vdb(float!(cost), float!(salvage), float!(life), float!(first), float!(last), factor.nil? ? 2.0 : float!(factor), truthy?(no_switch))
      end
      register(registry, "AMORLINC", 6..7) do |cost, purchased, first_period, salvage, period, rate, basis = 0|
        amorlinc(float!(cost), float!(salvage), integer!(period), positive!(rate), year_fraction(date_value(purchased), date_value(first_period), integer!(basis)))
      end
      register(registry, "AMORDEGRC", 6..7) do |cost, purchased, first_period, salvage, period, rate, basis = 0|
        amordegrc(float!(cost), float!(salvage), integer!(period), positive!(rate), year_fraction(date_value(purchased), date_value(first_period), integer!(basis)))
      end
    end

    # The number and the letter of its imaginary part, which is nil for a real number.
    def complex!(value)
      raise ArgumentError, "a logical is not a complex number" if value == true || value == false
      return [Complex(float!(value), 0.0), nil] unless value.is_a?(String)

      match = COMPLEX_NUMBER.match(value)
      raise RangeError, "not a complex number" if match.nil? || value.empty? || (match[:real] && match[:unit] && !match[:imaginary].match?(/\A[+-]/))

      imaginary = match[:imaginary].to_s
      imaginary += "1" if match[:unit] && !imaginary.match?(/\d/)
      [Complex(Functions.float_text(match[:real].to_s), Functions.float_text(imaginary)), match[:unit]]
    end

    def combine_complex(values, operator)
      numbers, units = values.map { |value| complex!(value) }.transpose
      raise ArgumentError, "i and j are mixed" if units.compact.uniq.length > 1

      complex_text(numbers.reduce(operator), units.compact.first)
    end

    def complex_text(number, unit)
      real, imaginary = number.rectangular.map { |part| part.to_f }
      raise RangeError unless real.finite? && imaginary.finite?

      shown = Format.general_number(imaginary)
      return Format.general_number(real) if shown.to_f.zero?

      shown = shown.delete_suffix("1") if %w[1 -1].include?(shown)
      return "#{shown}#{unit || "i"}" if real.zero?

      "#{Format.general_number(real)}#{"+" unless imaginary.negative?}#{shown}#{unit || "i"}"
    end

    def complex_functions
      cos = ->(z) { Complex(Math.cos(z.real) * Math.cosh(z.imaginary), -Math.sin(z.real) * Math.sinh(z.imaginary)) }
      sin = ->(z) { Complex(Math.sin(z.real) * Math.cosh(z.imaginary), Math.cos(z.real) * Math.sinh(z.imaginary)) }
      cosh = ->(z) { cos.call(Complex(-z.imaginary, z.real)) }
      sinh = ->(z) { Complex(Math.sinh(z.real) * Math.cos(z.imaginary), Math.cosh(z.real) * Math.sin(z.imaginary)) }
      over = ->(a, b) { b.zero? ? raise(RangeError) : a / b }
      tan = lambda do |z|
        real = Math.tan(z.real); imaginary = Math.tanh(z.imaginary)
        Complex(real, imaginary) / Complex(1.0, -real * imaginary)
      end
      log = lambda do |z, base = nil|
        raise RangeError if z.zero?

        Complex(Math.log(z.abs), z.arg) / (base ? Math.log(base) : 1.0)
      end
      { "IMCONJUGATE" => :conjugate.to_proc, "IMEXP" => ->(z) { Complex.polar(Math.exp(z.real), z.imaginary) },
        "IMLN" => log, "IMLOG10" => ->(z) { log.call(z, 10) }, "IMLOG2" => ->(z) { log.call(z, 2) },
        "IMSQRT" => ->(z) { Complex.polar(Math.sqrt(z.abs), z.arg / 2) },
        "IMCOS" => cos, "IMSIN" => sin, "IMCOSH" => cosh, "IMSINH" => sinh,
        "IMTAN" => tan, "IMCOT" => ->(z) { over.call(1.0, tan.call(z)) },
        "IMSEC" => ->(z) { over.call(1.0, cos.call(z)) }, "IMCSC" => ->(z) { over.call(1.0, sin.call(z)) },
        "IMSECH" => ->(z) { over.call(1.0, cosh.call(z)) }, "IMCSCH" => ->(z) { over.call(1.0, sinh.call(z)) } }
    end

    def order!(value) = integer!(value).tap { |order| raise RangeError unless order.between?(0, MAX_BESSEL_ORDER) }

    def signed_bessel(x, order)
      value = yield(x.abs, order)
      x.negative? && order.odd? ? -value : value
    end

    def bessel_j(order, x)
      return order.zero? ? 1.0 : 0.0 if x.zero?
      return hankel(order, x).first if x > 25 + order * order / 2
      return bessel_series(order, x, -1) if x * x / 4 < order + 1

      bessel_orders(order, x)[order]
    end

    # J for the orders from 0 by Miller's recurrence, which runs down from an order where J vanishes.
    def bessel_orders(order, x)
      top = [order, x.ceil].max
      top += 20 + Math.sqrt(40 * top).ceil
      values = Array.new(top + 2, 0.0)
      values[top] = 1e-250
      top.downto(1) do |n|
        values[n - 1] = 2 * n / x * values[n] - values[n + 1]
        (n - 1..top).each { |index| values[index] *= 1e-250 } if values[n - 1].abs > 1e250
      end
      whole = values[0] + 2 * (2..top).step(2).sum { |n| values[n] }
      values.map { |value| value / whole }
    end

    def bessel_i(order, x)
      return order.zero? ? 1.0 : 0.0 if x.zero?
      raise RangeError if x > 1_500

      bessel_series(order, x, 1)
    end

    def bessel_series(order, x, sign)
      scale = order * Math.log(x / 2) - Math.lgamma(order + 1).first
      term = sum = 1.0
      1.step do |k|
        term *= sign * x * x / 4 / k / (order + k)
        sum += term
        break if term.abs <= sum.abs * 1e-17
      end
      Math.exp(scale + Math.log(sum))
    end

    # J and Y for an argument that is large compared with the order.
    def hankel(order, x)
      cosine = sine = 0.0
      term = 1.0
      0.step do |k|
        k.even? ? cosine += (k % 4).zero? ? term : -term : sine += k % 4 == 1 ? term : -term
        following = term * (4.0 * order * order - (2 * k + 1)**2) / ((k + 1) * 8 * x)
        break if following.abs >= term.abs || following.abs < 1e-17

        term = following
      end
      angle = x - (order / 2.0 + 0.25) * Math::PI
      scale = Math.sqrt(2 / (Math::PI * x))
      [scale * (cosine * Math.cos(angle) - sine * Math.sin(angle)), scale * (cosine * Math.sin(angle) + sine * Math.cos(angle))]
    end

    def bessel_y(order, x)
      below, value = x > 25 ? [hankel(0, x).last, hankel(1, x).last] : first_bessel_y(x)
      return below if order.zero?

      (1...order).each { |n| below, value = value, 2 * n / x * value - below }
      value
    end

    # Neumann's series for the orders 0 and 1.
    def first_bessel_y(x)
      size = 2 * (x.ceil + 12) + 2
      j = x < 2 ? Array.new(size) { |order| bessel_j(order, x) } : bessel_orders(size, x).first(size)
      log = Math.log(x / 2) + EULER_GAMMA
      terms = 1..(j.length - 2) / 2
      zero = log * j[0] - 2 * terms.sum { |k| (k.odd? ? -1.0 : 1.0) * j[2 * k] / k }
      one = log * j[1] - j[0] / x + terms.sum { |k| (k.odd? ? -1.0 : 1.0) * (j[2 * k - 1] - j[2 * k + 1]) / k }
      [zero, one].map { |value| value * 2 / Math::PI }
    end

    # The integral of exp(-x cosh t) cosh(nt), whose ends vanish so fast that the trapezoidal rule converges at once.
    def bessel_k(order, x)
      peak = Math.asinh(order / x)
      exponent = ->(t) { order * t - x * Math.cosh(t) }
      top = exponent.call(peak)
      step = 1.0 / 32 / [1.0, Math.sqrt(Math.hypot(x, order) / 32)].max
      sum = 0.0
      0.step do |index|
        t = index * step
        size = exponent.call(t) - top
        sum += Math.exp(size) * (1 + Math.exp(-2 * order * t)) / (index.zero? ? 4 : 2)
        break if t > peak && size < -40
      end
      Math.exp(top + Math.log(sum * step))
    end

    def shown_text(value) = value.is_a?(ErrorValue) ? value.to_s : text(value.is_a?(Date) || value.is_a?(Time) ? number!(value) : value)

    def strict_text(value, braces)
      return row_matrix(value).map { |row| row.map { |cell| strict_text(cell, false) }.join(",") }.join(";").then { |rows| "{#{rows}}" } if braces || array?(value)

      value.is_a?(String) ? "\"#{value.gsub('"', '""')}\"" : shown_text(value)
    end

    def vdb(cost, salvage, life, first, last, factor, no_switch)
      raise RangeError unless cost >= 0 && salvage >= 0 && life.positive? && first >= 0 && last.between?(first, life) && factor.positive? && life <= MAX_PERIODS

      book = cost
      total = 0.0
      (0...last.ceil).each do |period|
        declining = [book * [factor / life, 1.0].min, [book - salvage, 0.0].max].min
        straight = no_switch ? 0.0 : [(book - salvage) / (life - period), 0.0].max
        depreciation = [declining, straight].max
        total += depreciation * [[last, period + 1].min - [first, period].max, 0].max
        book -= depreciation
      end
      total
    end

    def amorlinc(cost, salvage, period, rate, years)
      raise RangeError if cost.negative? || salvage.negative? || period.negative? || salvage > cost

      first = cost * rate * years
      done = period.zero? ? 0.0 : first + cost * rate * (period - 1)
      [period.zero? ? first : cost * rate, cost - salvage - done].min.clamp(0.0, cost)
    end

    def amordegrc(cost, salvage, period, rate, years)
      life = 1 / rate
      raise RangeError if cost.negative? || salvage.negative? || period.negative? || period > MAX_PERIODS || salvage > cost

      rate *= life < 3 ? 1.0 : life < 5 ? 1.5 : life <= 6 ? 2.0 : 2.5
      depreciation = (cost * rate * years).round
      book = cost - depreciation
      rest = book - salvage
      period.times do |index|
        depreciation = (rate * book).round
        rest -= depreciation
        # The last two periods share what is left.
        return period - index <= 2 ? (book * 0.5).round : 0 if rest.negative?

        book -= depreciation
      end
      depreciation
    end
  end
end
