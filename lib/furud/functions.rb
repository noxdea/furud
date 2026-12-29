# frozen_string_literal: true

require "date"
require "time"
require "set"

module Furud
  module Functions
    MAX_CELLS = 1_000_000
    MAX_TEXT = 32_767
    MAX_PERIODS = 100_000

    SUBTOTALS = %w[_ AVERAGE COUNT COUNTA MAX MIN PRODUCT STDEV.S STDEV.P SUM VAR.S VAR.P MEDIAN MODE.SNGL
                   LARGE SMALL PERCENTILE.INC QUARTILE.INC PERCENTILE.EXC QUARTILE.EXC].freeze

    # Receive every error argument and decide themselves what to do with it.
    ERROR_HANDLERS = %w[CHOOSE IF IFS SWITCH IFERROR IFNA FILTER ISBLANK ISERR ISERROR ISNA ISNUMBER ISTEXT ISNONTEXT ISLOGICAL
                        ISREF ISFORMULA ERROR.TYPE TYPE COUNT COUNTA XLOOKUP].freeze
    # Propagate an error passed directly, but look past errors inside an array.
    ARRAY_ERROR_HANDLERS = %w[COUNTIF COUNTIFS SUMIF SUMIFS AVERAGEIF AVERAGEIFS MAXIFS MINIFS COUNTBLANK
                              ROWS COLUMNS INDEX MATCH XMATCH VLOOKUP HLOOKUP LOOKUP TRANSPOSE
                              TAKE DROP HSTACK VSTACK CHOOSECOLS CHOOSEROWS TOCOL TOROW WRAPCOLS WRAPROWS EXPAND
                              AGGREGATE].freeze
    # Skip text and logicals in a referenced cell, as they do inside a range.
    AGGREGATES = %w[AGGREGATE AND AVEDEV AVERAGE AVERAGEA COUNT DEVSQ GEOMEAN HARMEAN KURT MAX MAXA MEDIAN MIN MINA MODE MODE.MULT MODE.SNGL OR PRODUCT SKEW SKEW.P STDEV STDEV.P
                    STDEV.S STDEVA STDEVP STDEVPA SUBTOTAL SUM SUMSQ VAR VAR.P VAR.S VARA VARP VARPA XOR].to_h { |name| [name, true] }.freeze
    # Take scalars only, so an array argument maps the function over its cells.
    ELEMENTWISE = %w[
      ABS ACOS ACOSH ASIN ASINH ATAN ATAN2 ATANH CEILING CEILING.MATH COMBIN COMBINA COS COSH COT COTH CSC CSCH
      DEGREES EVEN EXP FACT FACTDOUBLE FLOOR FLOOR.MATH INT ISO.CEILING LN LOG LOG10 MOD MROUND ODD POWER QUOTIENT
      RADIANS ROUND ROUNDDOWN ROUNDUP SEC SECH SIGN SIN SINH SQRT SQRTPI TAN TANH TRUNC
      IF IFERROR IFNA NOT CHAR CLEAN CODE CONCATENATE DOLLAR EXACT FIND FIXED LEFT LEN LOWER MID NUMBERVALUE PROPER REPLACE REPT RIGHT SEARCH
      SUBSTITUTE T TEXT TEXTAFTER TEXTBEFORE TRIM UNICHAR UNICODE UPPER VALUE
      DATE DATEDIF DATEVALUE DAY DAYS DAYS360 EDATE EOMONTH HOUR ISOWEEKNUM MINUTE MONTH SECOND TIME TIMEVALUE
      WEEKDAY WEEKNUM YEAR YEARFRAC
      ARABIC ASC BASE BIN2DEC BIN2HEX BIN2OCT BITAND BITLSHIFT BITOR BITRSHIFT BITXOR CONVERT DBCS DEC2BIN DEC2HEX DEC2OCT
      DECIMAL DELTA DOLLARDE DOLLARFR GESTEP HEX2BIN HEX2DEC HEX2OCT JIS LENB OCT2BIN OCT2DEC OCT2HEX REGEXREPLACE REGEXTEST
      ROMAN YEN
      BETA.DIST BETA.INV BETADIST BETAINV BINOM.DIST BINOM.DIST.RANGE BINOM.INV BINOMDIST CHIDIST CHIINV CHISQ.DIST CHISQ.DIST.RT
      CHISQ.INV CHISQ.INV.RT CONFIDENCE CONFIDENCE.NORM CONFIDENCE.T CRITBINOM ERF ERF.PRECISE ERFC ERFC.PRECISE EXPON.DIST
      EXPONDIST F.DIST F.DIST.RT F.INV F.INV.RT FDIST FINV FISHER FISHERINV GAMMA GAMMA.DIST GAMMA.INV GAMMADIST GAMMAINV GAMMALN
      GAMMALN.PRECISE GAUSS HYPGEOM.DIST HYPGEOMDIST LOGINV LOGNORM.DIST LOGNORM.INV LOGNORMDIST NEGBINOM.DIST NEGBINOMDIST
      NORM.DIST NORM.INV NORM.S.DIST NORM.S.INV NORMDIST NORMINV NORMSDIST NORMSINV PERMUT PERMUTATIONA PHI POISSON POISSON.DIST
      STANDARDIZE T.DIST T.DIST.2T T.DIST.RT T.INV T.INV.2T TDIST TINV WEIBULL WEIBULL.DIST
      ACCRINT ACCRINTM ACOT ACOTH AMORDEGRC AMORLINC BESSELI BESSELJ BESSELK BESSELY COMPLEX COUPDAYBS COUPDAYS COUPDAYSNC COUPNCD
      COUPNUM COUPPCD DISC DURATION IMABS IMAGINARY IMARGUMENT IMCONJUGATE IMCOS IMCOSH IMCOT IMCSC IMCSCH IMDIV IMEXP IMLN IMLOG10
      IMLOG2 IMPOWER IMREAL IMSEC IMSECH IMSIN IMSINH IMSQRT IMSUB IMTAN INTRATE MDURATION ODDFPRICE ODDFYIELD ODDLPRICE ODDLYIELD PRICE PRICEDISC PRICEMAT
      RECEIVED TBILLEQ TBILLPRICE TBILLYIELD VALUETOTEXT VDB YIELD YIELDDISC YIELDMAT
      ERROR.TYPE ISBLANK ISERR ISERROR ISEVEN ISLOGICAL ISNA ISNONTEXT ISNUMBER ISODD ISTEXT N
      ADDRESS DB DDB EFFECT FV HYPERLINK IPMT NOMINAL NPER PDURATION PMT PPMT PV RANDBETWEEN RATE RRI SLN SYD
    ].to_h { |name| [name, true] }.freeze
    # Which arguments of a function that also takes a range are scalars, so that an array maps over them.
    SCALAR_POSITIONS = {
      %w[COUNTIF SUMIF AVERAGEIF LARGE SMALL PERCENTILE PERCENTILE.INC PERCENTILE.EXC QUARTILE QUARTILE.INC QUARTILE.EXC TRIMMEAN] => [1],
      %w[COUNTIFS] => 1.step(254, 2), %w[SUMIFS AVERAGEIFS MAXIFS MINIFS] => 2.step(254, 2),
      %w[PERCENTRANK PERCENTRANK.INC PERCENTRANK.EXC Z.TEST ZTEST INDEX] => [1, 2], %w[PROB] => [2, 3],
      %w[RANK RANK.EQ RANK.AVG MATCH] => [0, 2], %w[XMATCH VLOOKUP HLOOKUP] => [0, 2, 3], %w[XLOOKUP] => [0, 4, 5],
      %w[LOOKUP FORECAST FORECAST.LINEAR CHOOSE SUBTOTAL] => [0], %w[WORKDAY WORKDAY.INTL NETWORKDAYS NETWORKDAYS.INTL] => [0, 1],
      %w[IFS] => 0.step(254, 2), %w[SWITCH] => [0, *1.step(253, 2)]
    }.flat_map { |names, positions| names.map { |name| [name, positions.to_a.freeze] } }.to_h.freeze
    # Give several cells whatever their arguments are. Others do for the ranges they get.
    ARRAY_RESULTS = %w[
      ANCHORARRAY BYCOL BYROW CHOOSECOLS CHOOSEROWS DROP EXPAND FILTER FREQUENCY GROWTH HSTACK LINEST LOGEST MAKEARRAY MAP MINVERSE MMULT
      MODE.MULT MUNIT RANDARRAY REGEXEXTRACT SCAN SEQUENCE SORT SORTBY TAKE TEXTSPLIT TOCOL TOROW TRANSPOSE TREND TRIMRANGE UNIQUE VSTACK WRAPCOLS WRAPROWS
    ].to_h { |name| [name, true] }.freeze
    # Pick one of their arguments for each cell, so all of them map together.
    CHOICES = %w[CHOOSE IFS SWITCH].freeze
    # What an argument stands for when it is left out between two commas, where that is not a blank.
    OMITTED = {
      "SORT" => { 1 => 1, 2 => 1 }, "SORTBY" => 2.step(254, 2).to_h { |position| [position, 1] },
      "SEQUENCE" => { 0 => 1, 1 => 1, 2 => 1, 3 => 1 }, "RANDARRAY" => { 0 => 1, 1 => 1, 2 => 0, 3 => 1 },
      "TEXTBEFORE" => { 2 => 1 }, "TEXTAFTER" => { 2 => 1 }, "XMATCH" => { 3 => 1 }, "XLOOKUP" => { 5 => 1 },
      "ADDRESS" => { 2 => 1, 3 => true },
      **%w[AND AVERAGE AVERAGEA COUNT COUNTA MAX MAXA MIN MINA].to_h { |name| [name, Hash.new(0).freeze] }
    }.freeze

    Entry = Struct.new(:name, :arity, :volatile, :implementation, keyword_init: true) do
      def call(*args)
        return ErrorValue.new(code: :value) unless arity_match?(args.length)
        if args.any?(ArrayValue)
          return Functions.broadcast(args) { |*cells| call(*cells) } if ELEMENTWISE[name]

          positions = SCALAR_POSITIONS[name]&.select { |position| args[position].is_a?(ArrayValue) }
          return map_over(CHOICES.include?(name) ? args.each_index.to_a : positions, args) if positions&.any?
        end
        # Every row of a table may summarize the same range.
        return args.first.result_of(self) { calculate(args) } if args.length == 1 && AGGREGATES[name] && !volatile && args.first.is_a?(ArrayValue)

        calculate(args)
      end

      def accepts?(count) = arity_match?(count)

      private

      def map_over(positions, args)
        Functions.broadcast(args.values_at(*positions)) do |*cells|
          replaced = positions.zip(cells).to_h
          Functions.first_cell(call(*args.each_with_index.map { |value, index| replaced.fetch(index, value) }))
        end
      end

      def calculate(args)
        unless ERROR_HANDLERS.include?(name)
          error = ARRAY_ERROR_HANDLERS.include?(name) ? args.find { |value| value.is_a?(ErrorValue) } : Functions.first_error(args)
          return error if error
        end

        Functions.finite(implementation.call(*args))
      rescue ZeroDivisionError
        ErrorValue.new(code: :div0)
      rescue Math::DomainError, RangeError
        ErrorValue.new(code: :num)
      rescue ArgumentError, TypeError, IndexError, EncodingError
        ErrorValue.new(code: :value)
      end

      def arity_match?(count)
        case arity
        when Integer then count == arity
        when Range then arity.cover?(count)
        when Array then arity.include?(count)
        else true
        end
      end
    end

    class Registry
      include Enumerable

      def initialize
        @entries = {}
      end

      def initialize_copy(other)
        super
        @entries = other.instance_variable_get(:@entries).dup
      end

      def register(name, arity:, volatile: false, &implementation)
        raise ArgumentError, "implementation block is required" unless implementation

        name = name.to_s.upcase
        raise ArgumentError, "invalid function name: #{name}" unless name.match?(/\A[A-Z][A-Z0-9_.]*\z/)
        raise ArgumentError, "function already registered: #{name}" if @entries.key?(name)

        @entries[name] = Entry.new(name: name, arity: arity, volatile: !!volatile,
                                   implementation: implementation)
        self
      end

      def [](name) = @entries[name.to_s.upcase]
      def names = @entries.keys.sort.freeze
      def each(&block) = @entries.values.each(&block)
      def size = @entries.size

      def call(name, *args)
        entry = self[name]
        return ErrorValue.new(code: :name) unless entry

        entry.call(*args)
      end
    end

    module_function

    def first_error(values)
      values.each do |value|
        case value
        when ErrorValue then return value
        when ArrayValue then return value.error if value.error
        when Array
          error = first_error(value)
          return error if error
        end
      end
      nil
    end

    def finite(value)
      case value
      when Float then value.finite? ? value : ErrorValue.new(code: :num)
      when Integer then value.bit_length > 1_024 ? ErrorValue.new(code: :num) : value
      when Complex then ErrorValue.new(code: :num)
      else value
      end
    end

    def broadcast(values)
      matrices = values.map { |value| row_matrix(value) }
      height = matrices.map(&:length).max
      width = matrices.map { |rows| rows.first.length }.max
      raise ArgumentError, "array shapes differ" unless matrices.all? do |rows|
        [1, height].include?(rows.length) && [1, width].include?(rows.first.length)
      end
      raise RangeError, "array is too large" if height * width > MAX_CELLS

      ArrayValue.new(rows: Array.new(height) do |row|
        lines = matrices.map { |rows| rows[rows.length == 1 ? 0 : row] }
        Array.new(width) { |column| yield(*lines.map { |line| line[line.length == 1 ? 0 : column] }) }
      end)
    end

    def standard
      (@standard ||= build_standard).dup
    end

    def build_standard
      registry = Registry.new
      register_math(registry)
      register_statistics(registry)
      register_logic_and_text(registry)
      register_dates(registry)
      register_lookup_and_info(registry)
      register_finance(registry)
      register_distributions(registry)
      register_samples(registry)
      register_matrices(registry)
      register_conversions(registry)
      register_patterns(registry)
      register_engineering(registry)
      register_securities(registry)
      registry
    end

    def register_math(registry)
      unary = {
        "ABS" => ->(x) { x.abs }, "ACOS" => Math.method(:acos), "ACOSH" => Math.method(:acosh),
        "ASIN" => Math.method(:asin), "ASINH" => Math.method(:asinh), "ATAN" => Math.method(:atan),
        "ATANH" => Math.method(:atanh), "COS" => Math.method(:cos), "COSH" => Math.method(:cosh),
        "DEGREES" => ->(x) { x * 180 / Math::PI }, "EXP" => Math.method(:exp), "INT" => ->(x) { x.floor },
        "LN" => Math.method(:log), "LOG10" => Math.method(:log10), "RADIANS" => ->(x) { x * Math::PI / 180 },
        "SIGN" => ->(x) { x <=> 0 }, "SIN" => Math.method(:sin), "SINH" => Math.method(:sinh),
        "SQRT" => Math.method(:sqrt), "TAN" => Math.method(:tan), "TANH" => Math.method(:tanh),
        "EVEN" => ->(x) { round_multiple(x.abs.ceil, 2) * (x.negative? ? -1 : 1) },
        "ODD" => ->(x) { n = x.abs.ceil; n.even? ? (n + 1) * (x.negative? ? -1 : 1) : n * (x.negative? ? -1 : 1) },
        "FACT" => ->(x) { factorial(x) }, "FACTDOUBLE" => ->(x) { double_factorial(x) },
        "SQRTPI" => ->(x) { Math.sqrt(Math::PI * x) }, "SEC" => ->(x) { 1 / Math.cos(x) },
        "SECH" => ->(x) { 1 / Math.cosh(x) }, "CSC" => ->(x) { divide(1, Math.sin(x)) },
        "CSCH" => ->(x) { divide(1, Math.sinh(x)) }, "COT" => ->(x) { divide(1, Math.tan(x)) },
        "COTH" => ->(x) { divide(1, Math.tanh(x)) }
      }
      unary.each do |name, fn|
        register(registry, name, 1) { |x| fn.call(number!(x)) }
      end
      register(registry, "TRUNC", 1..2) { |x, digits = 0| round_toward(number!(x), integer!(digits), :truncate) }
      register(registry, "PI", 0) { Math::PI }
      register(registry, "RAND", 0, volatile: true) { rand }
      register(registry, "RANDBETWEEN", 2, volatile: true) { |a, b| rand(integer!(a)..integer!(b)) }
      register(registry, "POWER", 2) { |a, b| power(number!(a), number!(b)) }
      register(registry, "MOD", 2) { |a, b| modulo(number!(a), number!(b)) }
      register(registry, "QUOTIENT", 2) { |a, b| (number!(a).to_r / number!(b).to_r).truncate }
      register(registry, "ATAN2", 2) { |x, y| Math.atan2(number!(y), number!(x)) }
      register(registry, "LOG", 1..2) { |x, base = 10| logarithm(number!(x), number!(base)) }
      register(registry, "ROUND", 1..2) { |x, n = 0| number!(x).round(integer!(n)) }
      register(registry, "ROUNDDOWN", 1..2) { |x, n = 0| round_toward(number!(x), integer!(n), :truncate) }
      register(registry, "ROUNDUP", 1..2) { |x, n = 0| number!(x).then { |value| round_toward(value, integer!(n), value.negative? ? :floor : :ceil) } }
      %w[FLOOR CEILING FLOOR.MATH CEILING.MATH ISO.CEILING].each do |name|
        register(registry, name, 1..3) do |number, significance = 1, mode = 0|
          value = number!(number); step = number!(significance)
          step = step.abs if name.end_with?(".MATH") || name == "ISO.CEILING"
          floor_ceiling(value, step, name.start_with?("CEILING", "ISO"), number!(mode))
        end
      end
      register(registry, "MROUND", 2) do |x, multiple|
        number = number!(x); step = number!(multiple)
        if (number.negative? && step.positive?) || (number.positive? && step.negative?)
          ErrorValue.new(code: :num)
        else
          round_multiple(number, step)
        end
      end
      register(registry, "COMBIN", 2) { |n, k| choose(integer!(n), integer!(k)) }
      register(registry, "COMBINA", 2) { |n, k| choose(integer!(n) + integer!(k) - 1, integer!(k)) }
      register(registry, "MULTINOMIAL", 1..100) { |*xs| xs = flatten(xs).compact; factorial(xs.sum { |x| integer!(x) }) / xs.reduce(1) { |p, x| p * factorial(integer!(x)) } }
      register(registry, "GCD", 1..255) { |*xs| flatten(xs).compact.map { |x| integer!(x).abs }.reduce(0, :gcd) }
      register(registry, "LCM", 1..255) { |*xs| flatten(xs).compact.map { |x| integer!(x).abs }.reduce(1) { |a, b| a.zero? || b.zero? ? 0 : a.lcm(b) } }
      register(registry, "PRODUCT", 1..255) { |*xs| numeric_values(xs).then { |values| values.empty? ? 0 : values.reduce(:*) } }
      register(registry, "SUM", 0..255) { |*xs| numeric_values(xs).sum }
      register(registry, "SUMSQ", 1..255) { |*xs| numeric_values(xs).sum { |x| x * x } }
      register(registry, "SUBTOTAL", 2..255) do |function, *xs|
        number = integer!(first_cell(function))
        next ErrorValue.new(code: :value) unless number.between?(1, 11) || number.between?(101, 111)

        registry.call(SUBTOTALS[number % 100], *xs)
      end
      register(registry, "AGGREGATE", 3..255) do |function, option, *xs|
        number = integer!(first_cell(function)); options = integer!(first_cell(option))
        raise ArgumentError, "unknown function or option" unless number.between?(1, 19) && options.between?(0, 7)

        # From LARGE on, a function takes one array and a scalar.
        xs = [xs.first, *xs.drop(1).map { |x| first_cell(x) }] if number >= 14
        xs = xs.map { |x| array?(x) ? flatten([x]).grep_v(ErrorValue) : x } if [2, 3, 6, 7].include?(options)
        registry.call(SUBTOTALS[number], *xs)
      end
      register(registry, "SUMPRODUCT", 1..255) do |*xs|
        arrays = xs.map { |x| row_matrix(x) }
        raise ArgumentError, "array shapes differ" unless arrays.map { |rows| [rows.length, rows.first.length] }.uniq.one?

        columns = arrays.map { |rows| rows.flatten(1).map { |value| numeric?(value) ? number!(value) : 0 } }
        columns.first.zip(*columns.drop(1)).sum { |values| values.reduce(:*) }
      end
    end

    def register_statistics(registry)
      register(registry, "AVERAGE", 1..255) { |*xs| average(numeric_values(xs)) }
      register(registry, "AVERAGEA", 1..255) { |*xs| average(comparable_values(xs)) }
      register(registry, "COUNT", 1..255) { |*xs| xs.sum { |x| array?(x) ? flatten([x]).count { |cell| numeric?(cell) } : countable?(x) ? 1 : 0 } }
      register(registry, "COUNTA", 1..255) { |*xs| flatten(xs).count { |x| !x.nil? && x != "" } }
      register(registry, "COUNTBLANK", 1) { |x| flatten([x]).count { |v| v.nil? || v == "" } }
      register(registry, "MAX", 1..255) { |*xs| numeric_values(xs).max || 0 }
      register(registry, "MIN", 1..255) { |*xs| numeric_values(xs).min || 0 }
      register(registry, "MAXA", 1..255) { |*xs| comparable_values(xs).max || 0 }
      register(registry, "MINA", 1..255) { |*xs| comparable_values(xs).min || 0 }
      register(registry, "MEDIAN", 1..255) { |*xs| median(numeric_values(xs)) }
      register(registry, "MODE.SNGL", 1..255) do |*xs|
        values = numeric_values(xs)
        frequencies = values.tally
        max = frequencies.values.max
        max && max > 1 ? frequencies.key(max) : ErrorValue.new(code: :na)
      end
      register(registry, "LARGE", 2) { |array, k| numeric_values([array]).sort.reverse.fetch(position!(k)) { ErrorValue.new(code: :num) } }
      register(registry, "SMALL", 2) { |array, k| numeric_values([array]).sort.fetch(position!(k)) { ErrorValue.new(code: :num) } }
      register(registry, "VAR.S", 1..255) { |*xs| variance(numeric_values(xs), sample: true) }
      register(registry, "VAR.P", 1..255) { |*xs| variance(numeric_values(xs), sample: false) }
      %w[S P].each do |kind|
        register(registry, "STDEV.#{kind}", 1..255) do |*xs|
          result = variance(numeric_values(xs), sample: kind == "S")
          result.is_a?(ErrorValue) ? result : Math.sqrt(result)
        end
      end
      register(registry, "COUNTIF", 2) { |range, criteria| matching_indices(range, [range, criteria]).length }
      register(registry, "COUNTIFS", 2..255) { |*xs| matching_indices(xs.first, xs).length }
      { "SUM" => :sum.to_proc, "AVERAGE" => method(:average) }.each do |name, summary|
        register(registry, "#{name}IF", 2..3) do |range, criteria, values = range|
          summarize(values, matching_indices(range, [range, criteria]), &summary)
        end
      end
      { "SUM" => :sum.to_proc, "AVERAGE" => method(:average), "MAX" => ->(numbers) { numbers.max || 0 },
        "MIN" => ->(numbers) { numbers.min || 0 } }.each do |name, summary|
        register(registry, "#{name}IFS", 3..255) { |values, *xs| summarize(values, matching_indices(values, xs), &summary) }
      end
      %w[RANK.EQ RANK.AVG].each do |name|
        register(registry, name, 2..3) do |number, array, order = 0|
          target = number!(number); numbers = numeric_values([array])
          ties = numbers.count(target)
          next ErrorValue.new(code: :na) if ties.zero?

          rank = 1 + numbers.count { |value| truthy?(order) ? value < target : value > target }
          name == "RANK.AVG" ? rank + (ties - 1) / 2.0 : rank
        end
      end
      register(registry, "PERCENTILE.INC", 2) { |array, k| percentile(numeric_values([array]), number!(k), inclusive: true) }
      register(registry, "PERCENTILE.EXC", 2) { |array, k| percentile(numeric_values([array]), number!(k), inclusive: false) }
      register(registry, "QUARTILE.INC", 2) { |array, quarter| percentile(numeric_values([array]), integer!(quarter) / 4.0, inclusive: true) }
      register(registry, "QUARTILE.EXC", 2) { |array, quarter| percentile(numeric_values([array]), integer!(quarter) / 4.0, inclusive: false) }
      register(registry, "GEOMEAN", 1..255) do |*xs|
        values = numeric_values(xs)
        raise RangeError if values.empty? || !values.all?(&:positive?)

        Math.exp(values.sum { |value| Math.log(value) } / values.length)
      end
      register(registry, "CORREL", 2) do |a, b|
        xx, yy, xy, = deviations(a, b)
        divide(xy, Math.sqrt(xx * yy))
      end
      register(registry, "SLOPE", 2) do |ys, xs|
        xx, _, xy, = deviations(xs, ys)
        divide(xy, xx)
      end
      register(registry, "INTERCEPT", 2) { |ys, xs| forecast(0, ys, xs) }
      %w[FORECAST FORECAST.LINEAR].each { |name| register(registry, name, 3) { |x, ys, xs| forecast(float!(x), ys, xs) } }
      register(registry, "RSQ", 2) do |ys, xs|
        xx, yy, xy, = deviations(xs, ys)
        divide(xy * xy, xx * yy)
      end
      register(registry, "FREQUENCY", 2) do |data, bins|
        limits = numeric_values([bins]); sorted = limits.sort
        counts = numeric_values([data]).map { |value| sorted.bsearch { |limit| limit >= value } }.tally
        ArrayValue.new(rows: [*limits.map { |limit| [counts.delete(limit) || 0] }, [counts[nil] || 0]])
      end
      { "STDEV" => "STDEV.S", "STDEVP" => "STDEV.P", "VAR" => "VAR.S", "VARP" => "VAR.P", "MODE" => "MODE.SNGL",
        "RANK" => "RANK.EQ", "PERCENTILE" => "PERCENTILE.INC", "QUARTILE" => "QUARTILE.INC" }.each do |legacy, current|
        register(registry, legacy, registry[current].arity, &registry[current].implementation)
      end
    end

    def register_logic_and_text(registry)
      register(registry, "TRUE", 0) { true }
      register(registry, "FALSE", 0) { false }
      register(registry, "AND", 1..255) { |*xs| logicals(xs).all? }
      register(registry, "OR", 1..255) { |*xs| logicals(xs).any? }
      register(registry, "XOR", 1..255) { |*xs| logicals(xs).count(true).odd? }
      register(registry, "NOT", 1) { |x| !truthy?(x) }
      register(registry, "IF", 2..3) { |test, yes, no = false| truthy?(test) ? yes : no }
      register(registry, "IFERROR", 2) { |x, fallback| x.is_a?(ErrorValue) ? fallback : x }
      register(registry, "IFNA", 2) { |x, fallback| x.is_a?(ErrorValue) && x.code == :na ? fallback : x }
      register(registry, "IFS", 2..255) do |*xs|
        test, result = xs.each_slice(2).find { |test, _| test.is_a?(ErrorValue) || truthy?(test) }
        test.is_a?(ErrorValue) ? test : test.nil? ? ErrorValue.new(code: :na) : result
      end
      register(registry, "SWITCH", 3..255) do |value, *xs|
        next value if value.is_a?(ErrorValue)

        match = xs.each_slice(2).find { |pair| pair.length == 2 && (pair.first.is_a?(ErrorValue) || compare(value, pair.first).zero?) }
        next match.first if match&.first.is_a?(ErrorValue)

        match ? match.last : xs.length.odd? ? xs.last : ErrorValue.new(code: :na)
      end
      register(registry, "CONCAT", 1..255) { |*xs| joined(flatten(xs).map { |x| text(x) }.join) }
      register(registry, "CONCATENATE", 1..255) { |*xs| joined(xs.map { |x| text(x) }.join) }
      register(registry, "TEXTJOIN", 3..255) do |delimiter, ignore_empty, *xs|
        skip_empty = truthy?(ignore_empty)
        joined(flatten(xs).map { |x| text(x) }.reject { |x| skip_empty && x.empty? }.join(text(delimiter)))
      end
      register(registry, "EXACT", 2) { |a, b| text(a) == text(b) }
      register(registry, "LEFT", 1..2) { |s, n = 1| text(s)[0, count!(n)] }
      register(registry, "RIGHT", 1..2) { |s, n = 1| text(s).then { |value| value[[value.length - count!(n), 0].max..] } }
      register(registry, "MID", 3) { |s, start, count| text(s)[position!(start, :value), count!(count)] || "" }
      register(registry, "LEN", 1) { |s| text(s).length }
      register(registry, "LOWER", 1) { |s| text(s).downcase }
      register(registry, "UPPER", 1) { |s| text(s).upcase }
      register(registry, "PROPER", 1) { |s| text(s).gsub(/\p{L}+/, &:capitalize) }
      register(registry, "TRIM", 1) { |s| text(s).gsub(/ +/, " ").delete_prefix(" ").delete_suffix(" ") }
      register(registry, "CLEAN", 1) { |s| text(s).delete("\x00-\x1F") }
      register(registry, "REPT", 2) do |s, n|
        value = text(s); times = count!(n)
        raise ArgumentError, "text is too long" if value.length * times > MAX_TEXT

        value * times
      end
      register(registry, "FIND", 2..3) { |find, within, start = 1| (text(within).index(text(find), position!(start, :value)) || raise(ArgumentError, "not found")) + 1 }
      register(registry, "SEARCH", 2..3) do |find, within, start = 1|
        (text(within).index(/#{wildcard_source(text(find))}/im, position!(start, :value)) || raise(ArgumentError, "not found")) + 1
      end
      register(registry, "REPLACE", 4) do |old, start, count, new_text|
        value = text(old); offset = position!(start, :value)
        joined("#{value[0, offset]}#{text(new_text)}#{value[(offset + count!(count))..]}")
      end
      register(registry, "SUBSTITUTE", 3..4) do |old, find, replacement, instance = nil|
        s = text(old); from = text(find); to = text(replacement)
        wanted = position!(instance, :value) + 1 if instance
        next s if from.empty?

        count = 0
        joined(s.gsub(from) { |match| count += 1; wanted.nil? || count == wanted ? to : match })
      end
      %w[TEXTBEFORE TEXTAFTER].each do |name|
        register(registry, name, 2..6) do |s, delimiter, instance = 1, ignore_case = 0, match_end = 0, missing = ErrorValue.new(code: :na)|
          value = text(s); pattern = Regexp.new(Regexp.escape(text(delimiter)), truthy?(ignore_case) ? Regexp::IGNORECASE : 0)
          nth = integer!(instance)
          raise ArgumentError, "instance must not be zero" if nth.zero?

          spans = []
          value.scan(pattern) { spans << Regexp.last_match.offset(0) }
          spans = nth.positive? ? [*spans, [value.length] * 2] : [[0, 0], *spans] if truthy?(match_end)
          span = nth.positive? ? spans[nth - 1] : spans[nth]
          span ? (name == "TEXTBEFORE" ? value[0, span.first] : value[span.last..]) : missing
        end
      end
      register(registry, "T", 1) { |x| x.is_a?(String) ? x : "" }
      register(registry, "TEXT", 2) { |x, pattern| Format.apply(x, Format.parse(text(pattern))).first }
      register(registry, "VALUE", 1) { |s| number!(s) }
      register(registry, "NUMBERVALUE", 1..3) do |s, decimal = ".", group = ","|
        separators = [text(decimal)[0], text(group)[0]]
        raise ArgumentError, "invalid separators" if separators.any?(&:nil?) || separators.uniq.one?

        whole, fraction, extra = text(s).gsub(/\s/, "").split(separators.first, -1)
        next 0 if whole.nil?
        raise ArgumentError, "not numeric" if extra || fraction&.include?(separators.last)

        digits = [whole.delete(separators.last), fraction].compact.join(".")
        percents = digits[/%*\z/].length
        raise ArgumentError, "not numeric" unless (match = NUMBER_TEXT.match(digits.delete_suffix("%" * percents))) && match[1].empty?

        simplify(decimal(float_text(match[0])) / 100**percents)
      end
      { "FIXED" => ["%s", "-%s"], "DOLLAR" => ["$%s", "($%s)"] }.each do |name, signs|
        register(registry, name, name == "FIXED" ? 1..3 : 1..2) do |x, digits = 2, no_commas = false|
          places = digits.nil? ? 2 : integer!(digits)
          raise ArgumentError, "too many decimals" if places > 127

          number = number!(x).round(places)
          pattern = "#{truthy?(no_commas) ? "0" : "#,##0"}#{".#{"0" * places}" if places.positive?}"
          signs[number.negative? ? 1 : 0] % Format.apply(number.abs, Format.parse(pattern)).first
        end
      end
      register(registry, "TEXTSPLIT", 2..6) do |s, columns, rows = nil, ignore_empty = false, match_mode = 0, pad = ErrorValue.new(code: :na)|
        by_row, by_column = [rows, columns].map do |delimiters|
          next if delimiters.nil?

          delimiters = flatten([delimiters]).map { |delimiter| text(delimiter) }
          raise ArgumentError, "empty delimiter" if delimiters.any?(&:empty?)

          Regexp.new(Regexp.union(delimiters).source, truthy?(match_mode) ? Regexp::IGNORECASE : 0)
        end
        raise ArgumentError, "no delimiter" unless by_row || by_column

        split = lambda do |value, pattern|
          parts = pattern && !value.empty? ? value.split(pattern, -1) : [value]
          truthy?(ignore_empty) ? parts.reject(&:empty?) : parts
        end
        parts = split.call(text(s), by_row).map { |row| split.call(row, by_column) }.reject(&:empty?)
        parts.empty? ? ErrorValue.new(code: :calc) : rectangle(parts, pad)
      end
      register(registry, "CHAR", 1) { |x| integer!(x).between?(1, 255) ? integer!(x).chr(Encoding::UTF_8) : ErrorValue.new(code: :value) }
      register(registry, "CODE", 1) { |x| text(x).ord }
      register(registry, "UNICHAR", 1) { |x| integer!(x).positive? ? integer!(x).chr(Encoding::UTF_8) : ErrorValue.new(code: :value) }
      register(registry, "UNICODE", 1) { |x| text(x).ord }
    end

    def register_dates(registry)
      register(registry, "DATE", 3) do |year, month, day|
        y = integer!(year); y += 1900 if y.between?(0, 1899)
        month_index = y * 12 + integer!(month) - 1
        normalized_year, normalized_month = month_index.divmod(12)
        Date.new(normalized_year, normalized_month + 1, 1) + integer!(day) - 1
      end
      register(registry, "DATEVALUE", 1) { |s| (date_text(text(s)) || date_serial(Date.parse(text(s)))).floor }
      register(registry, "DAY", 1) { |x| date_value(x).day }
      register(registry, "MONTH", 1) { |x| date_value(x).month }
      register(registry, "YEAR", 1) { |x| date_value(x).year }
      register(registry, "DAYS", 2) { |end_date, start_date| (date_value(end_date) - date_value(start_date)).to_i }
      register(registry, "DAYS360", 2..3) { |start_date, end_date, european = false| days360(date_value(start_date), date_value(end_date), truthy?(european)) }
      register(registry, "DATEDIF", 3) { |start_date, end_date, unit| date_difference(date_value(start_date), date_value(end_date), text(unit).upcase) }
      register(registry, "EDATE", 2) { |d, months| date_value(d) >> integer!(months) }
      register(registry, "EOMONTH", 2) do |d, months|
        target = date_value(d) >> integer!(months)
        target.next_month - target.next_month.day
      end
      register(registry, "HOUR", 1) { |x| day_seconds(x) / 3600 }
      register(registry, "MINUTE", 1) { |x| day_seconds(x) / 60 % 60 }
      register(registry, "SECOND", 1) { |x| day_seconds(x) % 60 }
      register(registry, "TIME", 3) { |h, m, s| ((integer!(h) * 3600 + integer!(m) * 60 + integer!(s)) % 86_400) / 86_400.0 }
      register(registry, "TIMEVALUE", 1) { |s| t = Time.parse(text(s)); (t.hour * 3600 + t.min * 60 + t.sec) / 86_400.0 }
      register(registry, "TODAY", 0, volatile: true) { Date.today }
      register(registry, "NOW", 0, volatile: true) { Time.now }
      register(registry, "WEEKDAY", 1..2) { |d, type = 1| weekday(date_value(d), integer!(type)) }
      register(registry, "WEEKNUM", 1..2) do |d, type = 1|
        next date_value(d).cweek if integer!(type) == 21

        week_start = { 1 => 0, 2 => 1, 11 => 1, 12 => 2, 13 => 3, 14 => 4, 15 => 5, 16 => 6, 17 => 0 }[integer!(type)]
        next ErrorValue.new(code: :num) unless week_start

        week_number(date_value(d), week_start)
      end
      register(registry, "ISOWEEKNUM", 1) { |d| date_value(d).cweek }
      workday_count = lambda do |start, finish, weekend = nil, holidays = []|
        weekend = weekend_days(weekend)
        holidays = flatten([holidays]).compact.to_set { |d| date_value(d) }
        a = date_value(start); b = date_value(finish); sign = a <= b ? 1 : -1
        (([a, b].min)..([a, b].max)).count { |d| !weekend.include?(d.wday) && !holidays.include?(d) } * sign
      end
      workday_after = lambda do |start, days, weekend = nil, holidays = []|
        weekend = weekend_days(weekend)
        raise ArgumentError, "every day is a weekend" if weekend.length == 7

        holidays = flatten([holidays]).compact.to_set { |d| date_value(d) }
        date = date_value(start); remaining = integer!(days).abs; direction = integer!(days).negative? ? -1 : 1
        while remaining.positive?
          date += direction
          raise RangeError if date.year > 9999 || date < EPOCH

          remaining -= 1 unless weekend.include?(date.wday) || holidays.include?(date)
        end
        date
      end
      { "NETWORKDAYS" => workday_count, "WORKDAY" => workday_after }.each do |name, function|
        register(registry, name, 2..3) { |start, finish, holidays = []| function.call(start, finish, nil, holidays) }
        register(registry, "#{name}.INTL", 2..4, &function)
      end
      register(registry, "YEARFRAC", 2..3) { |a, b, basis = 0| year_fraction(date_value(a), date_value(b), integer!(basis)) }
    end

    def register_lookup_and_info(registry)
      register(registry, "CHOOSE", 2..255) do |index, *values|
        next index if index.is_a?(ErrorValue)

        choice = integer!(index)
        choice.between?(1, values.length) ? values[choice - 1] : ErrorValue.new(code: :value)
      end
      register(registry, "INDEX", 2..4) do |array, row, *rest|
        rows = row_matrix(array); row = integer!(row)
        column = rest.empty? ? 1 : integer!(rest.first)
        row, column = 1, row if rest.empty? && rows.length == 1
        next ErrorValue.new(code: :value) if row.negative? || column.negative?
        next ErrorValue.new(code: :ref) if row > rows.length || column > rows.first.length

        rows = [rows[row - 1]] if row.positive?
        rows = rows.map { |cells| [cells[column - 1]] } if column.positive?
        rows.length == 1 && rows.first.length == 1 ? rows.first.first : ArrayValue.new(rows: rows)
      end
      register(registry, "MATCH", 2..3) do |lookup, array, match_type = 1|
        values = array_value(array); type = number!(match_type)
        index = type.zero? ? find_equal(values, lookup) : type.positive? ? find_last_up_to(values, lookup) : values.cells.rindex(&ordering(lookup, 1))
        index ? index + 1 : ErrorValue.new(code: :na)
      end
      register(registry, "XMATCH", 2..4) do |lookup, array, match_mode = 0, search_mode = 1|
        index = search_index(array_value(array), lookup, number!(match_mode), number!(search_mode))
        index ? index + 1 : ErrorValue.new(code: :na)
      end
      register(registry, "VLOOKUP", 3..4) do |lookup, table, column, approximate = true|
        table = array_value(table)
        lookup_table(lookup, table.first_column, integer!(column), table.width, truthy?(approximate)) { |found, index| table[found, index] }
      end
      register(registry, "HLOOKUP", 3..4) do |lookup, table, row, approximate = true|
        table = array_value(table)
        lookup_table(lookup, table.first_row, integer!(row), table.height, truthy?(approximate)) { |found, index| table[index, found] }
      end
      register(registry, "XLOOKUP", 3..6) do |lookup, lookups, results, not_found = nil, match_mode = 0, search_mode = 1|
        error = [lookup, lookups, results, match_mode, search_mode].find { |value| value.is_a?(ErrorValue) }
        next error if error

        values = array_value(lookups); results = array_value(results)
        horizontal = values.height == 1
        next ErrorValue.new(code: :value) unless horizontal || values.width == 1
        next ErrorValue.new(code: :value) unless (horizontal ? results.width : results.height) == values.cells.length

        index = search_index(values, lookup, number!(match_mode), number!(search_mode))
        next not_found.nil? ? ErrorValue.new(code: :na) : not_found unless index

        found = horizontal ? results.rows.map { |row| row[index] } : results.rows[index]
        next found.first if found.length == 1

        ArrayValue.new(rows: horizontal ? found.map { |value| [value] } : [found])
      end
      register(registry, "LOOKUP", 2..3) do |lookup, vector, result = nil|
        vector = array_value(vector); across = vector.width > vector.height
        index = find_last_up_to(across ? vector.first_row : vector.first_column, lookup)
        index ? (result.nil? ? (across ? vector[-1, index] : vector[index, -1]) : array_value(result).cells[index]) : ErrorValue.new(code: :na)
      end
      register(registry, "ADDRESS", 2..5) do |row, column, abs = 1, a1 = true, sheet = nil|
        r = integer!(row); c = integer!(column); mode = integer!(abs)
        if !r.positive? || !c.between?(1, 16_384) || !mode.between?(1, 4)
          ErrorValue.new(code: :value)
        else
          cell = if truthy?(a1)
                   name = Formula.column_name(c)
                   "#{mode == 1 || mode == 3 ? "$#{name}" : name}#{mode == 1 || mode == 2 ? "$" : ""}#{r}"
                 else
                   row_reference = mode == 1 || mode == 2 ? "R#{r}" : "R[#{r}]"
                   column_reference = mode == 1 || mode == 3 ? "C#{c}" : "C[#{c}]"
                   row_reference + column_reference
                 end
          sheet.nil? ? cell : "#{Formula.render_sheet(text(sheet))}!#{cell}"
        end
      end
      register(registry, "ROW", 0..1) { |ref = nil| ref.is_a?(Area) ? index_array(ref.top, ref.bottom).then { |rows| ArrayValue.new(rows: rows) } : ref.is_a?(Reference) ? ref.row : ref.nil? ? 1 : ErrorValue.new(code: :value) }
      register(registry, "COLUMN", 0..1) { |ref = nil| ref.is_a?(Area) ? index_array(ref.left, ref.right).then { |rows| ArrayValue.new(rows: rows.transpose) } : ref.is_a?(Reference) ? ref.column : ref.nil? ? 1 : ErrorValue.new(code: :value) }
      register(registry, "ROWS", 1) { |x| x.is_a?(Area) ? x.bottom - x.top + 1 : matrix(x).length }
      register(registry, "COLUMNS", 1) { |x| x.is_a?(Area) ? x.right - x.left + 1 : matrix(x).first&.length || 0 }
      # Only the engine knows where these point.
      %w[ANCHORARRAY SINGLE].each { |name| register(registry, name, 1) { |_ref| ErrorValue.new(code: :ref) } }
      register(registry, "AREAS", 1) { |x| x.is_a?(ArrayValue) ? 1 : ErrorValue.new(code: :value) }
      register(registry, "ISBLANK", 1) { |x| x.nil? }
      register(registry, "ISERR", 1) { |x| x.is_a?(ErrorValue) && x.code != :na }
      register(registry, "ISERROR", 1) { |x| x.is_a?(ErrorValue) }
      register(registry, "ISNA", 1) { |x| x.is_a?(ErrorValue) && x.code == :na }
      register(registry, "ISNUMBER", 1) { |x| numeric?(x) }
      register(registry, "ISTEXT", 1) { |x| x.is_a?(String) }
      register(registry, "ISNONTEXT", 1) { |x| !x.is_a?(String) }
      register(registry, "ISLOGICAL", 1) { |x| x == true || x == false }
      register(registry, "ISEVEN", 1) { |x| integer!(x).even? }
      register(registry, "ISODD", 1) { |x| integer!(x).odd? }
      register(registry, "ISFORMULA", 1) { |_x| false }
      register(registry, "N", 1) { |x| x == true ? 1 : x == false || x.nil? || x.is_a?(String) ? 0 : x.is_a?(ErrorValue) ? x : number!(x) }
      register(registry, "NA", 0) { ErrorValue.new(code: :na) }
      register(registry, "TYPE", 1) { |x| x.nil? || numeric?(x) ? 1 : x.is_a?(String) ? 2 : x == true || x == false ? 4 : x.is_a?(ErrorValue) ? 16 : 64 }
      register(registry, "ERROR.TYPE", 1) do |x|
        if x.is_a?(ErrorValue)
          { div0: 2, value: 3, ref: 4, name: 5, num: 6, na: 7, spill: 9, calc: 14 }.fetch(x.code, 1)
        else
          ErrorValue.new(code: :na)
        end
      end
      register(registry, "FORMULATEXT", 1) { |x| x.is_a?(String) && x.start_with?("=") ? x : ErrorValue.new(code: :na) }
      register(registry, "HYPERLINK", 1..2) { |url, label = url| text(label) }
      register(registry, "SHEET", 0..1) { |_ref = nil| ErrorValue.new(code: :na) }
      register(registry, "SHEETS", 0..1) { |_ref = nil| ErrorValue.new(code: :na) }
      register(registry, "CELL", 1..2) { |_info, _ref = nil| ErrorValue.new(code: :value) }
      register(registry, "ISREF", 1) { |x| x.is_a?(Reference) || x.is_a?(Area) }
      register(registry, "INDIRECT", 1..2) { |_ref, _a1 = true| ErrorValue.new(code: :ref) }
      register(registry, "OFFSET", 3..5, volatile: true) { |_ref, _rows, _columns, _height = 1, _width = 1| ErrorValue.new(code: :ref) }
      # These evaluate their arguments themselves, so only the engine can run them.
      { "LET" => 3..253, "LAMBDA" => 1..254, "MAP" => 2..255, "REDUCE" => 3, "SCAN" => 3,
        "BYROW" => 2, "BYCOL" => 2, "MAKEARRAY" => 3, "ISOMITTED" => 1 }.each do |name, arity|
        register(registry, name, arity) { |*| ErrorValue.new(code: :value) }
      end
      register(registry, "FILTER", 2..3) do |array, include, *fallback|
        rows = matrix(array)
        mask = matrix(include)
        rows = [rows] if !rows.empty? && !rows.first.is_a?(Array)
        mask = [mask] if !mask.empty? && !mask.first.is_a?(Array)
        invalid_matrix = [rows, mask].any? do |values|
          values.empty? || !values.first.is_a?(Array) || values.first.empty? ||
            values.any? { |row| !row.is_a?(Array) || row.length != values.first.length }
        end

        if invalid_matrix
          ErrorValue.new(code: :value)
        else
          by_row = mask.length == rows.length && mask.first.length == 1
          by_column = mask.length == 1 && mask.first.length == rows.first.length
          unless by_row || by_column
            ErrorValue.new(code: :value)
          else
            selectors = by_row ? mask.map(&:first) : mask.first
            error = selectors.find { |value| value.is_a?(ErrorValue) }
            if error
              error
            else
              indices = selectors.each_index.select { |index| truthy?(selectors[index]) }
              if indices.empty?
                fallback.empty? ? ErrorValue.new(code: :calc) : fallback.first
              else
                selected = if by_row
                             indices.map { |index| rows[index] }
                           else
                             rows.map { |row| indices.map { |index| row[index] } }
                           end
                ArrayValue.new(rows: selected)
              end
            end
          end
        end
      end
      register(registry, "TRIMRANGE", 1..3) do |x, rows = 3, columns = 3|
        lines = trim_blank(row_matrix(x), rows) { |row| row.all?(&:nil?) }
        next ErrorValue.new(code: :ref) if lines.empty?

        ArrayValue.new(rows: trim_blank(lines.transpose, columns) { |column| column.all?(&:nil?) }.transpose)
      end
      register(registry, "TRANSPOSE", 1) { |x| ArrayValue.new(rows: matrix(x).transpose) }
      register(registry, "SEQUENCE", 1..4) do |rows, columns = 1, start = 1, step = 1|
        r = integer!(rows); c = integer!(columns)
        raise RangeError if r <= 0 || c <= 0 || r * c > MAX_CELLS
        ArrayValue.new(rows: Array.new(r) { |i| Array.new(c) { |j| number!(start) + (i * c + j) * number!(step) } })
      end
      register(registry, "SORT", 1..4) do |x, index = 1, order = 1, by_column = false|
        rows = matrix(x)
        columns = truthy?(by_column)
        items = columns ? rows.transpose : rows
        sorted = sort_items(items, [[items.map { |item| item.fetch(position!(index, :value)) }, order]])
        ArrayValue.new(rows: columns ? sorted.transpose : sorted)
      end
      register(registry, "SORTBY", 2..255) do |x, *keys|
        rows = matrix(x)
        columns = matrix(keys.first).length == 1 && rows.length > 1 || rows.length == 1
        items = columns ? rows.transpose : rows
        sorted = sort_items(items, keys.each_slice(2).map { |by, order = 1| [flatten([by]), order] })
        ArrayValue.new(rows: columns ? sorted.transpose : sorted)
      end
      %w[TAKE DROP].each do |name|
        register(registry, name, 2..3) do |x, rows, columns = nil|
          kept = slice_items(matrix(x), rows, name)
          kept = slice_items(kept.transpose, columns, name).transpose unless kept.empty?
          kept.empty? ? ErrorValue.new(code: :calc) : ArrayValue.new(rows: kept)
        end
      end
      %w[VSTACK HSTACK].each do |name|
        register(registry, name, 1..255) do |*xs|
          stacks = xs.map { |x| name == "HSTACK" ? row_matrix(x).transpose : row_matrix(x) }
          raise ArgumentError, "array must not be empty" if stacks.any?(&:empty?)

          stacked = rectangle(stacks.flatten(1), ErrorValue.new(code: :na))
          name == "HSTACK" ? ArrayValue.new(rows: stacked.rows.transpose) : stacked
        end
      end
      %w[CHOOSEROWS CHOOSECOLS].each do |name|
        register(registry, name, 2..255) do |x, *numbers|
          lines = name == "CHOOSECOLS" ? row_matrix(x).transpose : row_matrix(x)
          numbers = flatten(numbers).map { |number| integer!(number) }
          raise ArgumentError, "no such row or column" unless numbers.all? { |number| number.abs.between?(1, lines.length) }
          raise RangeError, "array is too large" if numbers.length * lines.first.length > MAX_CELLS

          chosen = numbers.map { |number| lines[number.positive? ? number - 1 : number] }
          ArrayValue.new(rows: name == "CHOOSECOLS" ? chosen.transpose : chosen)
        end
      end
      %w[TOCOL TOROW].each do |name|
        register(registry, name, 1..3) do |x, ignore = 0, by_column = false|
          skipped = integer!(ignore)
          raise ArgumentError, "unknown ignore value" unless skipped.between?(0, 3)

          rows = row_matrix(x)
          cells = (truthy?(by_column) ? rows.transpose : rows).flatten(1)
          cells = cells.compact if skipped.odd?
          cells = cells.grep_v(ErrorValue) if skipped >= 2
          next ErrorValue.new(code: :calc) if cells.empty?

          ArrayValue.new(rows: name == "TOCOL" ? cells.zip : [cells])
        end
      end
      %w[WRAPROWS WRAPCOLS].each do |name|
        register(registry, name, 2..3) do |x, count, pad = ErrorValue.new(code: :na)|
          rows = row_matrix(x)
          raise ArgumentError, "expected one row or column" unless rows.length == 1 || rows.first.length == 1

          wrapped = rectangle(rows.flatten(1).each_slice(position!(count) + 1).to_a, pad)
          name == "WRAPCOLS" ? ArrayValue.new(rows: wrapped.rows.transpose) : wrapped
        end
      end
      register(registry, "EXPAND", 2..4) do |x, rows, columns = nil, pad = ErrorValue.new(code: :na)|
        cells = row_matrix(x)
        height = rows.nil? ? cells.length : integer!(rows)
        width = columns.nil? ? cells.first.length : integer!(columns)
        raise ArgumentError, "array cannot shrink" if height < cells.length || width < cells.first.length
        raise RangeError, "array is too large" if height * width > MAX_CELLS

        ArrayValue.new(rows: Array.new(height) { |row| Array.new(width) { |column| row < cells.length && column < cells.first.length ? cells[row][column] : pad } })
      end
      unique = lambda do |array, by_col = false, exactly_once = false|
        rows = matrix(array)
        rows = rows.map { |value| [value] } if array.is_a?(Array) && !array.first.is_a?(Array)
        invalid_matrix = rows.empty? || !rows.first.is_a?(Array) || rows.first.empty? ||
          rows.any? { |row| !row.is_a?(Array) || row.length != rows.first.length }
        valid_flags = [by_col, exactly_once].all? { |flag| [true, false, 0, 1, nil].include?(flag) }

        if invalid_matrix || !valid_flags
          ErrorValue.new(code: :value)
        else
          columns = by_col == true || by_col == 1
          only_once = exactly_once == true || exactly_once == 1
          items = columns ? rows.transpose : rows
          groups = items.group_by { |item| item.map { |cell| unique_key(cell) } }.values
          unique = groups.reject { |group| only_once && group.length > 1 }.map(&:first)
          unique.empty? ? ErrorValue.new(code: :calc) : ArrayValue.new(rows: columns ? unique.transpose : unique)
        end
      end
      registry.register("UNIQUE", arity: 1..3, &unique)
    end

    def register_finance(registry)
      register(registry, "FV", 3..5) do |rate, periods, payment, present = 0, timing = 0|
        future_value(float!(rate), float!(periods), float!(payment), float!(present), float!(timing))
      end
      register(registry, "PV", 3..5) do |rate, periods, payment, future = 0, timing = 0|
        r = float!(rate); n = float!(periods); pmt = float!(payment); fv = float!(future); type = float!(timing)
        r.zero? ? -fv - pmt * n : -(fv + pmt * (1 + r * type) * ((1 + r)**n - 1) / r) / (1 + r)**n
      end
      register(registry, "PMT", 3..5) do |rate, periods, present, future = 0, timing = 0|
        payment_amount(float!(rate), float!(periods), float!(present), float!(future), float!(timing))
      end
      %w[IPMT PPMT].each do |name|
        register(registry, name, 4..6) do |rate, period, periods, present, future = 0, timing = 0|
          interest, principal = payment_parts(float!(rate), float!(period), float!(periods), float!(present), float!(future), float!(timing))
          name == "IPMT" ? interest : principal
        end
      end
      %w[CUMIPMT CUMPRINC].each do |name|
        register(registry, name, 6) do |rate, periods, present, first, last, timing|
          r = float!(rate); n = float!(periods); pv = float!(present); from = integer!(first); to = integer!(last); type = integer!(timing)
          raise RangeError unless r.positive? && pv.positive? && from.between?(1, to) && to <= n && [0, 1].include?(type) && to - from < MAX_PERIODS

          (from..to).sum { |period| payment_parts(r, period, n, pv, 0.0, type)[name == "CUMIPMT" ? 0 : 1] }
        end
      end
      register(registry, "NPER", 3..5) do |rate, payment, present, future = 0, timing = 0|
        r = float!(rate); pmt = float!(payment); pv = float!(present); fv = float!(future); type = float!(timing)
        r.zero? ? -divide(pv + fv, pmt) : Math.log((pmt * (1 + r * type) - fv * r) / (pv * r + pmt * (1 + r * type))) / Math.log(1 + r)
      end
      register(registry, "NPV", 2..255) do |rate, *values|
        r = float!(rate); numeric_values(values).each_with_index.sum { |value, i| value / ((1 + r)**(i + 1)) }
      end
      register(registry, "IRR", 1..2) do |*args|
        irr(numeric_values([args.fetch(0)]), float!(args.fetch(1, 0.1)))
      end
      register(registry, "XNPV", 3) { |rate, values, dates| xnpv(float!(rate), dated_values(values, dates)) }
      register(registry, "XIRR", 2..3) { |values, dates, guess = 0.1| xirr(dated_values(values, dates), guess.nil? ? 0.1 : float!(guess)) }
      register(registry, "MIRR", 3) { |values, finance, reinvestment| mirr(numeric_values([values]), float!(finance), float!(reinvestment)) }
      register(registry, "RATE", 3..6) { |periods, payment, present, future = 0, timing = 0, guess = 0.1| rate(float!(periods), float!(payment), float!(present), float!(future), float!(timing), float!(guess)) }
      register(registry, "SLN", 3) { |cost, salvage, life| divide(float!(cost) - float!(salvage), float!(life)) }
      register(registry, "SYD", 4) { |cost, salvage, life, period| 2 * (float!(cost) - float!(salvage)) * (float!(life) - float!(period) + 1) / (float!(life) * (float!(life) + 1)) }
      register(registry, "DDB", 4..5) { |cost, salvage, life, period, factor = 2| ddb(float!(cost), float!(salvage), float!(life), float!(period), float!(factor)) }
      register(registry, "DB", 4..5) { |cost, salvage, life, period, month = 12| db(float!(cost), float!(salvage), float!(life), integer!(period), integer!(month)) }
      register(registry, "EFFECT", 2) { |nominal, periods| (1 + float!(nominal) / integer!(periods))**integer!(periods) - 1 }
      register(registry, "NOMINAL", 2) { |effective, periods| integer!(periods) * ((1 + float!(effective))**(1.0 / integer!(periods)) - 1) }
    end

    def register(registry, name, arity, volatile: false, &block)
      registry.register(name, arity: arity, volatile: volatile, &block)
    end

    def flatten(values)
      values.flat_map do |value|
        case value
        when ArrayValue then value.rows.flatten
        when Array then value.flatten
        else [value]
        end
      end
    end

    # Text and logicals count as numbers only when passed directly, never inside an array.
    def numeric_values(values)
      values.each_with_object([]) do |value, numbers|
        if value.is_a?(ArrayValue)
          numbers.concat(value.numbers)
        elsif array?(value)
          flatten([value]).each { |cell| numbers << number!(cell) if numeric?(cell) }
        elsif !value.nil?
          numbers << number!(value)
        end
      end
    end

    def logicals(values)
      cells = values.flat_map { |value| array?(value) ? flatten([value]).select { |cell| cell == true || cell == false || numeric?(cell) } : value.nil? ? [] : [value] }
      raise ArgumentError, "no logical values" if cells.empty?

      cells.map { |cell| truthy?(cell) }
    end

    def number!(value)
      case value
      when Numeric then value
      when true then 1
      when false, nil then 0
      when DateTime then date_serial(value) + value.day_fraction.to_f
      when Date then date_serial(value)
      when Time then date_serial(value) + serial_fraction(value)
      when String then numeric_text(value) || raise(ArgumentError, "not numeric")
      else raise TypeError, "not numeric"
      end
    end

    NUMBER_TEXT = /\A[+-]?(?:\d{1,3}(?:,\d{3})+(?:\.\d*)?|\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?(%?)\z/i
    TIME_TEXT = /(\d{1,2}):(\d{2})(?::(\d{2}(?:\.\d+)?))?(?:\s*([AP])M)?/i
    DATE_TEXT = %r{\A(?:(?<year>\d{4})(?<sep>[-/])(?<month>\d{1,2})\k<sep>(?<day>\d{1,2})|(?<month>\d{1,2})/(?<day>\d{1,2})/(?<year>\d{4}))(?:(?:T|\s+)(?<time>\d.*))?\z}

    # String#to_f stops at the point in "5.e2" before Ruby 3.4.
    def float_text(text) = text.sub(/\.(?=e)/i, "").to_f

    def numeric_text(text)
      text = text.strip
      if (match = NUMBER_TEXT.match(text))
        number = float_text(text.delete(","))
        return match[1].empty? ? number : number / 100
      end

      date_text(text) || time_text(text)
    end

    def date_text(text)
      match = DATE_TEXT.match(text.strip) or return
      date = [match[:year], match[:month], match[:day]].map(&:to_i)
      return unless Date.valid_date?(*date)

      fraction = match[:time] ? time_text(match[:time]) : 0
      date_serial(Date.new(*date)) + fraction if fraction
    end

    def time_text(text)
      match = /\A#{TIME_TEXT}\z/.match(text) or return
      hour, minute, second = match[1].to_i, match[2].to_i, match[3].to_f
      hour = hour % 12 + (match[4].casecmp?("P") ? 12 : 0) if match[4]
      (hour * 3600 + minute * 60 + second) / 86_400.0 if minute < 60 && second < 60
    end

    def integer!(value) = number!(value).to_i
    def float!(value) = number!(value).to_f

    def position!(value, error = :num)
      integer = integer!(value)
      raise error == :num ? RangeError : ArgumentError, "position must be positive" unless integer.positive?

      integer - 1
    end

    def count!(value)
      integer!(value).tap { |count| raise ArgumentError, "count must not be negative" if count.negative? }
    end

    def array?(value) = value.is_a?(ArrayValue) || value.is_a?(Array)
    def numeric?(value) = value.is_a?(Numeric) || value.is_a?(Date) || value.is_a?(Time)
    def countable?(value) = value == true || value == false || numeric?(value) || (value.is_a?(String) && !numeric_text(value).nil?)

    def text(value)
      case value
      when String then value
      when nil then ""
      when true then "TRUE"
      when false then "FALSE"
      when Numeric then Format.general_number(value)
      when ArrayValue, Lambda then raise TypeError, "array or function is not text"
      else value.to_s
      end
    end

    def joined(text)
      raise ArgumentError, "text is too long" if text.length > MAX_TEXT

      text
    end

    def truthy?(value)
      case value
      when true, false then value
      when nil then false
      when Numeric then !value.zero?
      when Date, Time then true
      when String
        return true if value.casecmp?("true")
        return false if value.casecmp?("false")

        raise ArgumentError, "not a logical value"
      else raise TypeError, "not a logical value"
      end
    end

    def divide(numerator, denominator)
      raise ZeroDivisionError if denominator.zero?

      numerator.to_f / denominator
    end

    def average(values) = values.empty? ? ErrorValue.new(code: :div0) : values.sum.to_f / values.length
    def median(values) = values.empty? ? ErrorValue.new(code: :num) : values.sort.then { |a| a.length.odd? ? a[a.length / 2] : (a[a.length / 2 - 1] + a[a.length / 2]) / 2.0 }

    def variance(values, sample:)
      denominator = values.length - (sample ? 1 : 0)
      return ErrorValue.new(code: sample && denominator < 1 ? :div0 : :num) unless denominator.positive?

      mean = values.sum.to_f / values.length
      values.sum { |x| (x - mean)**2 } / denominator
    end

    # Sums of squared x, squared y and crossed deviations, then both means.
    def deviations(xs, ys)
      pairs = flatten([xs]).zip(flatten([ys]))
      raise ArgumentError, "array sizes differ" unless flatten([xs]).length == flatten([ys]).length

      pairs = pairs.select { |pair| pair.all? { |value| numeric?(value) } }.map { |pair| pair.map { |value| float!(value) } }
      raise ZeroDivisionError if pairs.empty?

      x_mean, y_mean = pairs.transpose.map { |values| values.sum / values.length }
      centered = pairs.map { |x, y| [x - x_mean, y - y_mean] }
      [centered.sum { |x, _| x * x }, centered.sum { |_, y| y * y }, centered.sum { |x, y| x * y }, x_mean, y_mean]
    end

    def forecast(x, ys, xs)
      xx, _, xy, x_mean, y_mean = deviations(xs, ys)
      y_mean + divide(xy, xx) * (x - x_mean)
    end

    def percentile(values, fraction, inclusive:)
      position = inclusive ? fraction * (values.length - 1) : fraction * (values.length + 1) - 1
      raise RangeError if values.empty? || !position.between?(0, values.length - 1)

      sorted = values.sort
      lower = sorted[position.floor]
      lower + (sorted[position.ceil] - lower) * (position - position.floor)
    end

    def factorial(value)
      n = Integer(value)
      raise RangeError if n.negative? || n > 170
      (1..n).reduce(1, :*)
    end

    def double_factorial(value)
      n = Integer(value)
      raise RangeError if n.negative? || n > 300
      (1..n).select { |x| (x - n).even? }.reduce(1, :*)
    end

    def choose(n, k)
      return 1 if k.zero? && n >= -1
      raise RangeError if k.negative? || k > n

      k = [k, n - k].min
      raise RangeError if k > 10_000

      (1..k).reduce(1) { |value, i| value * (n - k + i) / i }
    end

    # Excel works in 15 significant digits, so 4.35 is 435/100 here and not the binary value just below it.
    def decimal(value) = value.is_a?(Integer) ? value.to_r : Rational(Kernel.format("%.15g", value))
    def simplify(rational) = rational.denominator == 1 ? rational.to_i : rational.to_f

    def round_multiple(value, multiple)
      return 0 if multiple.zero?

      simplify((decimal(value) / decimal(multiple)).round * decimal(multiple))
    end

    def round_toward(value, digits, direction)
      simplify(decimal(value).public_send(direction, digits.clamp(-400, 400)).to_r)
    end

    def floor_ceiling(value, significance, ceiling, mode)
      return 0 if value.zero? || (ceiling && significance.zero?)
      raise RangeError if value.positive? && significance.negative?

      quotient = decimal(value) / decimal(significance)
      upward = ceiling ^ (value.negative? && mode != 0)
      simplify((upward ? quotient.ceil : quotient.floor) * decimal(significance))
    end

    def modulo(value, divisor)
      raise ZeroDivisionError if divisor.zero?

      value % divisor
    end

    def logarithm(value, base)
      return Math.log10(value) if base == 10
      return Math.log2(value) if base == 2

      divide(Math.log(value), Math.log(base))
    end

    def power(base, exponent)
      raise RangeError if base.zero? && exponent.zero?
      raise ZeroDivisionError if base.zero? && exponent.negative?
      return base.to_f**exponent unless base.is_a?(Integer) && exponent.is_a?(Integer) && !exponent.negative?
      raise RangeError if (base.abs.bit_length - 1) * exponent > 1_024

      base**exponent
    end

    def comparable_values(values)
      flatten(values).compact.map { |x| x == true ? 1 : x == false || x.is_a?(String) ? 0 : number!(x) }
    end

    def matching_indices(values, pairs)
      raise ArgumentError, "criteria must come in pairs" if pairs.length.odd?

      shape = array_value(values)
      tests = pairs.each_slice(2).map do |range, criteria|
        range = array_value(range)
        raise ArgumentError, "range shapes differ" unless range.height == shape.height && range.width == shape.width

        [range.cells, criterion(criteria), criterion_positions(range, criteria)]
      end
      start = tests.filter_map(&:last).min_by(&:length) || (0...shape.height * shape.width)
      tests.reduce(start) { |indices, (cells, test, _)| indices.select { |index| test.call(cells[index]) } }
    end

    def summarize(values, indices)
      cells = array_value(values).cells
      chosen = indices.map { |index| cells[index] }
      first_error(chosen) || yield(chosen.filter_map { |value| number!(value) if numeric?(value) })
    end

    def criterion(criteria)
      operator, target, number = criterion_parts(criteria)
      test = case operator
             when nil, "=", "<>"
               if target.empty? then ->(value) { value.nil? || value == "" }
               elsif number then ->(value) { number_equal?(value.is_a?(String) ? numeric_text(value) : value, number) }
               elsif %w[TRUE FALSE].include?(target.upcase) then ->(value) { !value.is_a?(Numeric) && text(value).casecmp?(target) }
               else equality(target)
               end
             else
               expected = { "<" => [-1], "<=" => [-1, 0], ">" => [1], ">=" => [1, 0] }.fetch(operator)
               operand = number || target
               ->(value) { !value.nil? && kind(value) == kind(operand) && expected.include?(compare(value, operand)) }
             end
      return ->(value) { !value.is_a?(ErrorValue) && !test.call(value) } if operator == "<>"

      ->(value) { !value.is_a?(ErrorValue) && test.call(value) }
    end

    def criterion_parts(criteria)
      criteria = 0 if criteria.nil?
      operator, target = text(criteria).match(/\A(<=|>=|<>|=|<|>)?(.*)\z/m).captures
      [operator, target, numeric?(criteria) ? number!(criteria) : numeric_text(target)]
    end

    # The cells that a criterion for one value may match, if an index can tell.
    def criterion_positions(range, criteria)
      return unless range.lookup_index.worthwhile?

      operator, target, number = criterion_parts(criteria)
      return if ![nil, "="].include?(operator) || target.empty?
      return range.lookup_index.number(number, text: true) if number

      range.lookup_index.text(target) unless target.match?(/[*?~]/) || %w[TRUE FALSE].include?(target.upcase)
    end

    def wildcard_source(pattern)
      pattern.gsub(/~([*?~])|[*?]|[^*?~]+|~/) do |part|
        case part
        when "*" then ".*"
        when "?" then "."
        else Regexp.escape(Regexp.last_match(1) || part)
        end
      end
    end

    def number_equal?(value, number) = numeric?(value) && compare(value, number).zero?

    # Lookups never match a blank cell or a cell of another type.
    def equality(lookup, wildcard: true)
      lookup = 0 if lookup.nil?
      return ->(value) { number_equal?(value, lookup) } if numeric?(lookup)
      return ->(value) { value == lookup } unless lookup.is_a?(String)
      unless wildcard && lookup.match?(/[*?~]/)
        # casecmp folds ASCII only but allocates nothing, which counts over a long column.
        return ->(value) { value.is_a?(String) && value.casecmp(lookup) == 0 } if lookup.ascii_only?

        return ->(value) { value.is_a?(String) && value.casecmp?(lookup) }
      end

      pattern = /\A#{wildcard_source(lookup)}\z/im
      ->(value) { value.is_a?(String) && pattern.match?(value) }
    end

    def ordering(lookup, sign)
      lookup = 0 if lookup.nil?
      ->(value) { !value.nil? && kind(value) == kind(lookup) && compare(value, lookup) * sign >= 0 }
    end

    # The first or the last position of a value.
    def find_equal(values, lookup, wildcard: true, last: false)
      test = equality(lookup, wildcard: wildcard); cells = values.cells
      if values.lookup_index.worthwhile?
        positions = values.lookup_index.number(number!(lookup)) if lookup.nil? || numeric?(lookup)
        positions = values.lookup_index.text(lookup) if lookup.is_a?(String) && !(wildcard && lookup.match?(/[*?~]/))
        return (last ? positions.reverse_each : positions).find { |index| test.call(cells[index]) } if positions
      end
      last ? cells.rindex(&test) : cells.index(&test)
    end

    def find_last_up_to(values, lookup)
      test = ordering(lookup, -1)
      found = values.lookup_index.worthwhile? && values.lookup_index.last_up_to(kind(lookup.nil? ? 0 : lookup), &test)
      found == false ? values.cells.rindex(&test) : found
    end

    def search_index(values, lookup, match_mode, search_mode)
      raise ArgumentError, "unknown match or search mode" unless [-1, 0, 1, 2].include?(match_mode) && [-2, -1, 1, 2].include?(search_mode)

      index = find_equal(values, lookup, wildcard: match_mode == 2, last: search_mode == -1)
      return index if index || match_mode.zero? || match_mode == 2

      candidates = values.cells.select(&ordering(lookup, match_mode))
      return if candidates.empty?

      nearest = candidates.reduce { |best, value| compare(value, best) * match_mode < 0 ? value : best }
      find_equal(values, nearest, wildcard: false, last: search_mode == -1)
    end

    def kind(value)
      case value
      when Numeric, Date, Time then 0
      when String then 1
      when true, false then 2
      end
    end

    # Numbers sort before text and text before logicals; a blank takes the other side's type.
    def compare(left, right)
      if left.nil? || right.nil?
        blanks = [0, "", false]
        left = right.nil? ? 0 : blanks[kind(right) || 0] if left.nil?
        right = blanks[kind(left) || 0] if right.nil?
      end
      left_kind = kind(left); right_kind = kind(right)
      raise TypeError, "cannot compare" unless left_kind && right_kind
      return left_kind <=> right_kind if left_kind != right_kind

      case left_kind
      when 0 then compare_numbers(number!(left), number!(right))
      when 1 then left.casecmp(right) == 0 ? 0 : left.downcase <=> right.downcase
      else (left ? 1 : 0) <=> (right ? 1 : 0)
      end
    end

    # 0.1+0.2 equals 0.3 in Excel, which ignores the bits past its 15 digits.
    def compare_numbers(left, right)
      return left <=> right if left.is_a?(Integer) && right.is_a?(Integer)

      (left - right).abs < left.abs * 3.5e-15 ? 0 : left <=> right
    end

    def sort_items(items, keys)
      keys = keys.map do |values, order|
        raise ArgumentError, "invalid sort key" unless values.length == items.length && [1, -1].include?(integer!(order))

        [values, integer!(order)]
      end
      items.each_index.sort do |a, b|
        order = 0
        keys.each do |values, direction|
          x = values[a]; y = values[b]
          order = x.nil? || y.nil? ? (x.nil? ? 1 : 0) <=> (y.nil? ? 1 : 0) : compare(x, y) * direction
          break unless order.zero?
        end
        order.zero? ? a <=> b : order
      end.map { |index| items[index] }
    end

    def slice_items(items, count, name)
      return items if count.nil?

      count = integer!(count)
      if name == "TAKE"
        count.negative? ? items.last(-count) : items.first(count)
      else
        count.negative? ? items.first([items.length + count, 0].max) : items.drop(count)
      end
    end

    # Mode 1 drops the blank items before the others, 2 those after them, 3 both, and 0 none.
    def trim_blank(items, mode, &blank)
      mode = integer!(mode)
      raise ArgumentError, "invalid trim mode" unless mode.between?(0, 3)

      items = items.drop_while(&blank) if mode & 1 == 1
      mode & 2 == 2 ? items.reverse.drop_while(&blank).reverse : items
    end

    def unique_key(cell)
      case cell
      when String then cell.downcase
      when Float then cell.to_i == cell ? cell.to_i : cell
      else cell
      end
    end

    def index_array(first, last)
      raise RangeError if last - first >= MAX_CELLS

      (first..last).map { |index| [index] }
    end

    # The option arguments of SUBTOTAL and AGGREGATE arrive as arrays when they are cells.
    def first_cell(value) = array?(value) ? flatten([value]).first : value

    # Fills short rows up to the longest one.
    def rectangle(rows, pad)
      width = rows.map(&:length).max
      raise RangeError, "array is too large" if rows.length * width > MAX_CELLS

      ArrayValue.new(rows: rows.map { |row| row + [pad] * (width - row.length) })
    end

    def matrix(value)
      value.is_a?(ArrayValue) ? value.rows : value.is_a?(Array) ? value : [[value]]
    end

    def array_value(value) = value.is_a?(ArrayValue) ? value : ArrayValue.new(rows: row_matrix(value))

    def row_matrix(value)
      rows = matrix(value)
      rows.empty? || !rows.first.is_a?(Array) ? [rows] : rows
    end

    def lookup_table(lookup, keys, index, size, approximate)
      raise ArgumentError, "index must be positive" unless index.positive?
      return ErrorValue.new(code: :ref) if index > size

      found = find_equal(keys, lookup, wildcard: !approximate)
      found ||= find_last_up_to(keys, lookup) if approximate
      found ? yield(found, index - 1) : ErrorValue.new(code: :na)
    end

    EPOCH = Date.new(1899, 12, 30)
    MAX_SERIAL = 2_958_465

    def date_serial(value) = (value.to_date - EPOCH).to_i

    def date_value(value)
      return value.to_date if value.is_a?(Date) || value.is_a?(Time)

      serial = number!(value).floor
      raise RangeError, "date is out of range" unless serial.between?(0, MAX_SERIAL)

      EPOCH + serial
    end

    def serial_fraction(value) = value.is_a?(Time) ? (value.hour * 3600 + value.min * 60 + value.sec + value.nsec / 1e9) / 86_400.0 : number!(value) % 1
    def day_seconds(value) = value.is_a?(Time) ? value.hour * 3600 + value.min * 60 + value.sec : (serial_fraction(value) * 86_400).round % 86_400

    def week_number(date, week_start)
      first_day = Date.new(date.year, 1, 1).wday
      (date.yday - 1 + (first_day - week_start) % 7) / 7 + 1
    end
    def weekday(date, type)
      case type
      when 1 then date.wday + 1
      when 2 then (date.wday + 6) % 7 + 1
      when 3 then (date.wday + 6) % 7
      when 11..17 then (date.wday - (type - 10)) % 7 + 1
      else raise RangeError
      end
    end

    # Weekend codes 1 to 7 are two days from Saturday on, 11 to 17 are one day from Sunday on.
    # Text has a digit for each day from Monday, where 1 is a day off.
    def weekend_days(code)
      if code.is_a?(String)
        raise ArgumentError, "invalid weekend" unless code.match?(/\A[01]{7}\z/)

        return (0..6).select { |day| code[day - 1] == "1" }
      end

      number = code.nil? ? 1 : integer!(code)
      return [(number + 5) % 7, (number + 6) % 7] if number.between?(1, 7)
      raise RangeError, "unknown weekend" unless number.between?(11, 17)

      [number - 11]
    end

    def days360(first, last, european)
      first_day = [first.day, 30].min
      last_day = last.day == 31 && (european || first_day == 30) ? 30 : last.day
      (last.year - first.year) * 360 + (last.month - first.month) * 30 + last_day - first_day
    end

    def year_fraction(first, last, basis)
      first, last = last, first if first > last
      days = (last - first).to_i
      case basis
      when 0 then days360(first, last, false) / 360.0
      when 1 then days / average_year_length(first, last)
      when 2 then days / 360.0
      when 3 then days / 365.0
      when 4 then days360(first, last, true) / 360.0
      else raise RangeError
      end
    end

    def average_year_length(first, last)
      return (first.year..last.year).sum { |year| Date.leap?(year) ? 366 : 365 } / (last.year - first.year + 1.0) if last > first >> 12

      leap_day = [first, last].map(&:year).uniq.any? { |year| Date.leap?(year) && (first.year == last.year || Date.new(year, 2, 29).between?(first, last)) }
      leap_day ? 366.0 : 365.0
    end

    def date_difference(first, last, unit)
      raise RangeError if first > last

      months = (last.year - first.year) * 12 + last.month - first.month - (last.day < first.day ? 1 : 0)
      case unit
      when "Y" then months / 12
      when "M" then months
      when "D" then (last - first).to_i
      when "YM" then months % 12
      when "MD" then (last - (first >> months)).to_i
      when "YD" then (last - (first >> months / 12 * 12)).to_i
      else raise RangeError
      end
    end

    def future_value(rate, periods, payment, present, timing)
      return -(present + payment * periods) if rate.zero?

      growth = (1 + rate)**periods
      -(present * growth + payment * (1 + rate * timing) * (growth - 1) / rate)
    end

    def payment_amount(rate, periods, present, future, timing)
      return -divide(present + future, periods) if rate.zero?

      growth = (1 + rate)**periods
      -(rate * (future + present * growth)) / ((1 + rate * timing) * (growth - 1))
    end

    # The interest and the principal of one payment.
    def payment_parts(rate, period, periods, present, future, timing)
      raise RangeError unless period.between?(1, periods)

      payment = payment_amount(rate, periods, present, future, timing)
      interest = future_value(rate, period - 1, payment, present, timing) * rate
      interest = period == 1 ? 0.0 : interest / (1 + rate) unless timing.zero?
      [interest, payment - interest]
    end

    # Pairs of an amount and the years since the first date.
    def dated_values(values, dates)
      amounts = flatten([values]).map { |value| float!(value) }
      days = flatten([dates]).map { |date| date_value(date) }
      raise RangeError, "dates and values differ" if amounts.length != days.length || days.any? { |day| day < days.first }

      amounts.zip(days.map { |day| (day - days.first).to_i / 365.0 })
    end

    def xnpv(rate, flows)
      raise RangeError unless rate > -1

      flows.sum { |amount, years| amount / (1 + rate)**years }
    end

    def xirr(flows, guess)
      raise RangeError unless guess > -1 && flows.map(&:first).minmax.then { |low, high| low.negative? && high.positive? }

      100.times do
        slope = flows.sum { |amount, years| -years * amount / (1 + guess)**(years + 1) }
        # A step never passes half the way to -100%, where the value has no meaning.
        following = [guess - divide(xnpv(guess, flows), slope), (guess - 1) / 2].max
        return following if (following - guess).abs < 1e-10

        guess = following
      end
      ErrorValue.new(code: :num)
    end

    def irr(values, guess = 0.1)
      100.times do
        value = values.each_with_index.sum { |cash, i| cash / (1 + guess)**i }
        derivative = values.each_with_index.sum { |cash, i| i.zero? ? 0 : -i * cash / (1 + guess)**(i + 1) }
        return guess if value.abs < 1e-9
        return ErrorValue.new(code: :num) if derivative.zero?

        step = value / derivative
        guess -= step
        return guess if step.abs < 1e-12
      end
      ErrorValue.new(code: :num)
    end

    def mirr(values, finance, reinvestment)
      n = values.length
      positive = values.each_with_index.sum { |x, i| x.positive? ? x * (1 + reinvestment)**(n - i - 1) : 0 }
      negative = values.each_with_index.sum { |x, i| x.negative? ? x / (1 + finance)**i : 0 }
      (positive / -negative)**(1.0 / (n - 1)) - 1
    end

    def rate(periods, payment, present, future, timing, guess)
      x = guess
      100.times do
        f = rate_equation(periods, payment, present, future, timing, x)
        return x if f.abs < 1e-9
        derivative = (rate_equation(periods, payment, present, future, timing, x + 1e-6) - f) / 1e-6
        return ErrorValue.new(code: :num) if derivative.zero?

        step = f / derivative
        x -= step
        return x if step.abs < 1e-12
      end
      ErrorValue.new(code: :num)
    end

    def rate_equation(n, pmt, pv, fv, type, rate)
      pv * (1 + rate)**n + pmt * (1 + rate * type) * annuity_factor(rate, n) + fv
    end

    # ((1 + rate)**n - 1) / rate, which keeps few digits near zero, so the first terms of its series replace it there.
    def annuity_factor(rate, n)
      return ((1 + rate)**n - 1) / rate if (rate * n).abs > 0.01

      sum = 0.0; term = n
      (2..9).each { |k| sum += term; term *= (n - k + 1) / k * rate }
      sum
    end

    def db(cost, salvage, life, period, month)
      raise RangeError unless cost.positive? && salvage >= 0 && salvage < cost && life.positive? && period.positive? && month.between?(1, 12)
      raise RangeError if period > life.ceil + (month < 12 ? 1 : 0) || period > MAX_PERIODS

      rate = (1 - (salvage / cost.to_f)**(1.0 / life)).round(3)
      book_value = cost
      depreciation = 0.0
      1.upto(period) do |current|
        depreciation = if current == 1
                         cost * rate * month / 12.0
                       elsif month < 12 && current == life.ceil + 1
                         book_value * rate * (12 - month) / 12.0
                       else
                         book_value * rate
                       end
        book_value -= depreciation
      end
      depreciation
    end

    def ddb(cost, salvage, life, period, factor)
      raise RangeError unless cost >= 0 && salvage >= 0 && life.positive? && period.positive? && factor.positive? && period <= [life, MAX_PERIODS].min

      book_value = cost
      depreciation = 0.0
      1.upto(integer!(period)) do
        depreciation = [book_value * factor / life.to_f, book_value - salvage].min
        book_value -= depreciation
      end
      depreciation
    end
  end
end
