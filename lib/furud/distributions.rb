# frozen_string_literal: true

module Furud
  # Probability distributions, built on the regularized incomplete gamma and beta functions.
  # Tails are computed directly, because 1 - p loses the digits of a small one.
  module Distributions
    MAX_STEPS = 100_000
    TINY = 1e-300

    module_function

    def normal(x) = Math.erfc(-x / Math.sqrt(2)) / 2
    def normal_density(x) = Math.exp(-x * x / 2.0) / Math.sqrt(2 * Math::PI)

    def normal_quantile(p)
      probability!(p)
      return 0.0 if p == 0.5
      return -normal_quantile(1 - p) if p > 0.5

      -solve(p, lower: 0.0) { |x| normal(-x) }
    end

    # 1 - e**-x, which keeps the digits of a small x.
    def exponential(x) = Math.tanh(x / 2).then { |half| 2 * half / (1 + half) }

    # The shares of a gamma distribution below and above x.
    def gamma(shape, x)
      return [0.0, 1.0] unless x.positive?

      scale = Math.exp(shape * Math.log(x) - x - log_gamma(shape))
      if x < shape + 1
        term = sum = 1.0 / shape
        steps { |n| sum += term *= x / (shape + n); term < sum * Float::EPSILON }
        lower = sum * scale
        [lower, 1 - lower]
      else
        upper = scale * fraction(x + 1 - shape) { |n| [n * (shape - n), x + 1 - shape + 2 * n] }
        [1 - upper, upper]
      end
    end

    def gamma_density(shape, x)
      return shape < 1 ? Float::INFINITY : shape == 1 ? 1.0 : 0.0 if x.zero?

      Math.exp((shape - 1) * Math.log(x) - x - log_gamma(shape))
    end

    # The shares of a beta distribution below and above x. The caller passes 1 - x, which it may know better.
    def beta(a, b, x, rest = 1 - x)
      return [0.0, 1.0] unless x.positive?
      return [1.0, 0.0] unless rest.positive?
      return beta(b, a, rest, x).reverse if x > (a + 1) / (a + b + 2)

      scale = Math.exp(a * Math.log(x) + b * Math.log(rest) - log_beta(a, b)) / a
      lower = scale * fraction(1.0) do |n|
        half = n / 2
        [n.even? ? half * (b - half) * x / ((a + n - 1) * (a + n)) : -(a + half) * (a + b + half) * x / ((a + n - 1) * (a + n)), 1.0]
      end
      [lower, 1 - lower]
    end

    def beta_density(a, b, x)
      return 0.0 if x.zero? && a > 1 || x == 1 && b > 1

      Math.exp((a == 1 ? 0 : (a - 1) * Math.log(x)) + (b == 1 ? 0 : (b - 1) * Math.log(1 - x)) - log_beta(a, b))
    end

    # The share of a t distribution above a positive x.
    def t_tail(x, freedom) = beta(freedom / 2.0, 0.5, freedom / (freedom + x * x), x * x / (freedom + x * x)).first / 2

    def t(x, freedom) = x.negative? ? t_tail(-x, freedom) : 1 - t_tail(x, freedom)

    def t_density(x, freedom)
      Math.exp(-log_beta(freedom / 2.0, 0.5) - (freedom + 1) / 2.0 * Math.log(1 + x * x / freedom)) / Math.sqrt(freedom)
    end

    # The x that leaves this share above it.
    def t_quantile(tail, freedom)
      tail == 0.5 ? 0.0 : solve(tail, lower: 0.0) { |x| t_tail(x, freedom) }
    end

    def f(x, first, second)
      total = first * x + second
      beta(first / 2.0, second / 2.0, first * x / total, second / total)
    end

    def f_density(x, first, second)
      return first < 2 ? Float::INFINITY : first == 2 ? 1.0 : 0.0 if x.zero?

      a = first / 2.0; b = second / 2.0
      Math.exp(a * Math.log(first / second.to_f) + (a - 1) * Math.log(x) - (a + b) * Math.log(1 + first * x / second.to_f) - log_beta(a, b))
    end

    # Finds where a falling function takes a value. Halves the interval until its ends are neighbors.
    def solve(value, lower: 0.0, upper: nil)
      unless upper
        upper = 1.0
        while yield(upper) > value
          lower = upper
          upper *= 2
          raise RangeError, "no solution" if upper > 1e300
        end
      end
      # Enough to reach the smallest Float, although a usual one takes about 60.
      1_100.times do
        middle = (lower + upper) / 2
        break if middle <= lower || middle >= upper

        yield(middle) > value ? lower = middle : upper = middle
      end
      (lower + upper) / 2
    end

    def probability!(p)
      raise RangeError, "not a probability" unless p.positive? && p < 1

      p
    end

    def log_gamma(x) = Math.lgamma(x).first
    def log_beta(a, b) = log_gamma(a) + log_gamma(b) - log_gamma(a + b)

    # Lentz's method for 1 / (first + a1 / (b1 + a2 / (b2 + ...))).
    def fraction(first)
      c = 1 / TINY
      d = 1 / (first.zero? ? TINY : first)
      result = d
      steps do |n|
        a, b = yield(n)
        d = a * d + b
        d = 1 / (d.zero? ? TINY : d)
        c = b + a / c
        c = TINY if c.zero?
        result *= c * d
        (c * d - 1).abs < Float::EPSILON
      end
      result
    end

    def steps
      1.upto(MAX_STEPS) { |n| return if yield(n) }
      raise RangeError, "no convergence"
    end
    private_class_method :log_beta, :fraction, :steps
  end
  private_constant :Distributions
end
