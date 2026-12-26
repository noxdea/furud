# frozen_string_literal: true

module Furud
  # The functions for bonds, bills, and other securities.
  module Functions
    COUPON_FREQUENCIES = [1, 2, 4].freeze
    private_constant :COUPON_FREQUENCIES

    # The coupon period that holds the settlement: its dates, the coupons left, and days by the basis.
    Coupons = Struct.new(:previous, :following, :count, :elapsed, :days, :remaining, :frequency, keyword_init: true) do
      def fraction = remaining / days.to_f
    end
    private_constant :Coupons

    module_function

    def register_securities(registry)
      { "COUPPCD" => :previous, "COUPNCD" => :following, "COUPNUM" => :count, "COUPDAYBS" => :elapsed, "COUPDAYS" => :days, "COUPDAYSNC" => :remaining }.each do |name, field|
        register(registry, name, 3..4) { |settlement, maturity, frequency, basis = 0| coupons(settlement, maturity, frequency, basis)[field] }
      end
      register(registry, "PRICE", 6..7) do |settlement, maturity, rate, yield_rate, redemption, frequency, basis = 0|
        bond_price(coupons(settlement, maturity, frequency, basis), not_negative!(rate), not_negative!(yield_rate), positive!(redemption))
      end
      register(registry, "YIELD", 6..7) do |settlement, maturity, rate, price, redemption, frequency, basis = 0|
        bond_yield(coupons(settlement, maturity, frequency, basis), not_negative!(rate), positive!(price), positive!(redemption))
      end
      %w[DURATION MDURATION].each do |name|
        register(registry, name, 5..6) do |settlement, maturity, rate, yield_rate, frequency, basis = 0|
          schedule = coupons(settlement, maturity, frequency, basis)
          duration(schedule, not_negative!(rate), annual = not_negative!(yield_rate)) / (name == "MDURATION" ? 1 + annual / schedule.frequency : 1)
        end
      end

      register(registry, "DISC", 4..5) { |from, to, price, redemption, basis = 0| (1 - positive!(price) / positive!(redemption)) / term(from, to, basis) }
      register(registry, "INTRATE", 4..5) { |from, to, investment, redemption, basis = 0| (positive!(redemption) / positive!(investment) - 1) / term(from, to, basis) }
      register(registry, "YIELDDISC", 4..5) { |from, to, price, redemption, basis = 0| (positive!(redemption) / positive!(price) - 1) / term(from, to, basis) }
      register(registry, "PRICEDISC", 4..5) { |from, to, discount, redemption, basis = 0| positive!(redemption) * (1 - positive!(discount) * term(from, to, basis)) }
      register(registry, "RECEIVED", 4..5) do |from, to, investment, discount, basis = 0|
        share = 1 - positive!(discount) * term(from, to, basis)
        share.positive? ? positive!(investment) / share : raise(RangeError)
      end
      register(registry, "PRICEMAT", 5..6) do |settlement, maturity, issue, rate, yield_rate, basis = 0|
        coupon = not_negative!(rate); held = issue_term(issue, settlement, basis)
        100 * ((1 + term(issue, maturity, basis) * coupon) / (1 + term(settlement, maturity, basis) * not_negative!(yield_rate)) - held * coupon)
      end
      register(registry, "YIELDMAT", 5..6) do |settlement, maturity, issue, rate, price, basis = 0|
        coupon = not_negative!(rate); held = issue_term(issue, settlement, basis)
        ((1 + term(issue, maturity, basis) * coupon) / (positive!(price) / 100 + held * coupon) - 1) / term(settlement, maturity, basis)
      end
      register(registry, "ACCRINTM", 3..5) { |issue, settlement, rate, par = 1_000, basis = 0| (par.nil? ? 1_000 : positive!(par)) * positive!(rate) * term(issue, settlement, basis) }
      register(registry, "ACCRINT", 6..8) do |issue, first_interest, settlement, rate, par, frequency, basis = 0, from_issue = true|
        issue, first_interest, settlement = [issue, first_interest, settlement].map { |date| date_value(date) }
        raise RangeError unless issue < settlement

        start = !truthy?(from_issue) && settlement > first_interest ? first_interest : issue
        periods = accrued_periods(start, settlement, first_interest, frequency!(frequency), basis!(basis))
        (par.nil? ? 1_000 : positive!(par)) * positive!(rate) / integer!(frequency) * periods
      end
      register(registry, "ODDFPRICE", 8..9) do |settlement, maturity, issue, first_coupon, rate, yield_rate, redemption, frequency, basis = 0|
        flows, accrued = odd_first(settlement, maturity, issue, first_coupon, rate, redemption, frequency, basis)
        growth = 1 + not_negative!(yield_rate) / integer!(frequency)
        flows.sum { |amount, periods| amount / growth**periods } - accrued
      end
      register(registry, "ODDFYIELD", 8..9) do |settlement, maturity, issue, first_coupon, rate, price, redemption, frequency, basis = 0|
        flows, accrued = odd_first(settlement, maturity, issue, first_coupon, rate, redemption, frequency, basis)
        yield_growth(flows, positive!(price) + accrued, not_negative!(rate) / integer!(frequency)) * integer!(frequency)
      end
      register(registry, "ODDLPRICE", 7..8) do |settlement, maturity, last_interest, rate, yield_rate, redemption, frequency, basis = 0|
        full, accrued, left, coupon, redeemed = odd_last(settlement, maturity, last_interest, rate, redemption, frequency, basis)
        (redeemed + full * coupon) / (1 + left * not_negative!(yield_rate) / integer!(frequency)) - accrued * coupon
      end
      register(registry, "ODDLYIELD", 7..8) do |settlement, maturity, last_interest, rate, price, redemption, frequency, basis = 0|
        full, accrued, left, coupon, redeemed = odd_last(settlement, maturity, last_interest, rate, redemption, frequency, basis)
        ((redeemed + full * coupon) / (positive!(price) + accrued * coupon) - 1) * integer!(frequency) / left
      end

      register(registry, "TBILLPRICE", 3) { |settlement, maturity, discount| 100 * bill_share(discount, bill_days(settlement, maturity)) }
      register(registry, "TBILLYIELD", 3) { |settlement, maturity, price| (100 / positive!(price) - 1) * 360 / bill_days(settlement, maturity) }
      register(registry, "TBILLEQ", 3) do |settlement, maturity, discount|
        days = bill_days(settlement, maturity)
        share = bill_share(discount, days)
        next 365 * float!(discount) / (360 - float!(discount) * days) if days <= 182

        years = days / (days > 365 ? 366.0 : 365.0)
        2 * (Math.sqrt(years**2 - (2 * years - 1) * (1 - 1 / share)) - years) / (2 * years - 1)
      end
    end

    def frequency!(value) = integer!(value).tap { |frequency| raise RangeError unless COUPON_FREQUENCIES.include?(frequency) }
    def basis!(value) = integer!(value).tap { |basis| raise RangeError unless basis.between?(0, 4) }

    # The years between two dates, which must be in order.
    def term(from, to, basis)
      from = date_value(from); to = date_value(to)
      raise RangeError unless from < to

      year_fraction(from, to, basis!(basis))
    end

    def issue_term(issue, settlement, basis) = date_value(issue) == date_value(settlement) ? 0.0 : term(issue, settlement, basis)

    # A coupon falls on the last day of its month when the date it is counted from does.
    def coupon_date(anchor, months)
      date = anchor >> months
      anchor.next_day.day == 1 ? Date.new(date.year, date.month, -1) : date
    end

    def basis_days(first, last, basis)
      [0, 4].include?(basis) ? days360(first, last, basis == 4) : (last - first).to_i
    end

    def period_days(first, last, frequency, basis)
      case basis
      when 1 then (last - first).to_i
      when 3 then 365.0 / frequency
      else 360 / frequency
      end
    end

    def coupons(settlement, maturity, frequency, basis)
      settlement = date_value(settlement); maturity = date_value(maturity); frequency = frequency!(frequency); basis = basis!(basis)
      raise RangeError unless settlement < maturity

      months = 12 / frequency
      count = [((maturity.year - settlement.year) * 12 + maturity.month - settlement.month) / months - 1, 0].max
      count += 1 while coupon_date(maturity, -count * months) > settlement
      previous = coupon_date(maturity, -count * months)
      following = coupon_date(maturity, (1 - count) * months)
      elapsed = basis_days(previous, settlement, basis)
      days = period_days(previous, following, frequency, basis)
      remaining = [0, 4].include?(basis) ? days - elapsed : (following - settlement).to_i
      Coupons.new(previous: previous, following: following, count: count, elapsed: elapsed, days: days, remaining: remaining, frequency: frequency)
    end

    def bond_price(schedule, rate, yield_rate, redemption)
      coupon = 100.0 * rate / schedule.frequency
      growth = yield_rate / schedule.frequency
      accrued = coupon * schedule.elapsed / schedule.days
      return (coupon + redemption) / (1 + schedule.fraction * growth) - accrued if schedule.count == 1

      bond_flows(schedule, coupon, redemption).sum { |amount, periods| amount / (1 + growth)**periods } - accrued
    end

    # Each payment with the coupon periods until it.
    def bond_flows(schedule, coupon, redemption)
      raise RangeError if schedule.count > MAX_PERIODS

      Array.new(schedule.count) { |index| [index == schedule.count - 1 ? coupon + redemption : coupon, index + schedule.fraction] }
    end

    def bond_yield(schedule, rate, price, redemption)
      frequency = schedule.frequency
      coupon = 100.0 * rate / frequency
      target = price + coupon * schedule.elapsed / schedule.days
      return ((coupon + redemption) / target - 1) / schedule.fraction * frequency if schedule.count == 1

      yield_growth(bond_flows(schedule, coupon, redemption), target, rate / frequency) * frequency
    end

    # The yield of one coupon period at which the payments are worth the target.
    def yield_growth(flows, target, growth)
      100.times do
        value = flows.sum { |amount, periods| amount / (1 + growth)**periods }
        slope = flows.sum { |amount, periods| -periods * amount / (1 + growth)**(periods + 1) }
        # A step never passes half the way to -100%, where the value has no meaning.
        following = [growth - (value - target) / slope, (growth - 1) / 2].max
        return following if (following - growth).abs < 1e-14 * [1, growth.abs].max

        growth = following
      end
      raise RangeError, "no yield was found"
    end

    def duration(schedule, rate, yield_rate)
      growth = 1 + yield_rate / schedule.frequency
      values = bond_flows(schedule, 100.0 * rate / schedule.frequency, 100.0).map { |amount, periods| [amount / growth**periods, periods] }
      values.sum { |value, periods| value * periods } / values.sum(&:first) / schedule.frequency
    end

    # How many coupon periods, counted from a coupon date, lie between two dates.
    def accrued_periods(first, last, anchor, frequency, basis)
      return 0.0 unless first < last

      months = 12 / frequency
      index = ((first.year - anchor.year) * 12 + first.month - anchor.month) / months - 1
      total = 0.0
      while (start = coupon_date(anchor, index * months)) < last
        index += 1
        finish = coupon_date(anchor, index * months)
        next unless finish > first

        from = [start, first].max; to = [finish, last].min
        total += from == start && to == finish ? 1.0 : basis_days(from, to, basis) / period_days(start, finish, frequency, basis).to_f
      end
      total
    end

    # The payments with the coupon periods until each, and the interest accrued.
    def odd_first(settlement, maturity, issue, first_coupon, rate, redemption, frequency, basis)
      settlement, maturity, issue, first_coupon = [settlement, maturity, issue, first_coupon].map { |date| date_value(date) }
      raise RangeError unless issue < settlement && settlement < first_coupon && first_coupon < maturity

      schedule = coupons(settlement, maturity, frequency, basis)
      flows = bond_flows(schedule, coupon = 100.0 * not_negative!(rate) / schedule.frequency, positive!(redemption))
      months = 12 / schedule.frequency
      odd = flows.each_index.find { |index| coupon_date(maturity, (index + 1 - schedule.count) * months) == first_coupon }
      raise RangeError, "the first coupon is not a coupon date" unless odd

      first, accrued = [first_coupon, settlement].map { |date| coupon * accrued_periods(issue, date, maturity, schedule.frequency, basis!(basis)) }
      [[[first, flows[odd].last], *flows.drop(odd + 1)], accrued]
    end

    def odd_last(settlement, maturity, last_interest, rate, redemption, frequency, basis)
      settlement, maturity, last_interest = [settlement, maturity, last_interest].map { |date| date_value(date) }
      raise RangeError unless last_interest < settlement && settlement < maturity

      frequency = frequency!(frequency); basis = basis!(basis)
      spans = [[last_interest, maturity], [last_interest, settlement], [settlement, maturity]].map { |first, last| accrued_periods(first, last, last_interest, frequency, basis) }
      [*spans, 100.0 * not_negative!(rate) / frequency, positive!(redemption)]
    end

    def bill_days(settlement, maturity)
      settlement = date_value(settlement); maturity = date_value(maturity)
      raise RangeError unless settlement < maturity && maturity <= settlement >> 12

      (maturity - settlement).to_i
    end

    def bill_share(discount, days) = (1 - positive!(discount) * days / 360).tap { |share| raise RangeError unless share.positive? }
  end
end
