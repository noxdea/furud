# frozen_string_literal: true

require "date"

module Furud
  module Format
    Section = Data.define(:pattern, :condition, :color)
    Spec = Data.define(:sections, :locale)
    LITERAL = /"(?<quoted>[^"]*)"?|\\(?<escaped>.)|_(?<space>.)|\*(?<fill>.)/m
    DATE_TOKEN = /\[(?:h+|m+|s+)\]|AM\/PM|A\/P|y+|m+|d+|h+|s+(?:\.0+)?/i
    NUMBER_TOKEN = /General|[Ee][+-]|./im
    LOCALE_MARKS = {
      en: [".", ","], ja: [".", ","], de: [",", "."], es: [",", "."],
      it: [",", "."], fr: [",", "\u202f"], pt: [",", "."]
    }.freeze

    module_function

    def parse(pattern, locale: :en)
      sections = split_sections(pattern.to_s)
      # An empty section between or after semicolons shows nothing, unlike an empty format.
      sections = sections.map { |section| section.empty? ? '""' : section } if sections.length > 1
      sections = sections.first(4).map do |section|
        condition_match = section.match(/\[(<=|>=|<>|=|<|>)(-?\d+(?:\.\d+)?)\]/)
        color = section.match(/\[(black|blue|cyan|green|magenta|red|white|yellow|color\d+)\]/i)&.captures&.first&.downcase
        cleaned = section.gsub(/\[(?:<=|>=|<>|=|<|>)-?\d+(?:\.\d+)?\]/, "")
                         .gsub(/\[(?:black|blue|cyan|green|magenta|red|white|yellow|color\d+)\]/i, "")
                         .gsub(/\[\$([^\]-]*)(?:-[^\]]*)?\]/) { Regexp.last_match(1).empty? ? "" : "\"#{Regexp.last_match(1)}\"" }
        Section.new(pattern: cleaned, condition: condition_match && [condition_match[1], condition_match[2].to_f], color: color&.to_sym)
      end
      Spec.new(sections: sections.freeze, locale: locale.to_sym)
    end

    def apply(value, spec)
      return [value.to_s, {}] if value.is_a?(ErrorValue)
      return ["", {}] if value.nil?

      section, index = select_section(value, spec.sections)
      style = { section: index }
      style[:color] = section.color if section&.color
      return [text_format(value, section&.pattern), style] if value.is_a?(String)
      return [Functions.text(value), style] if value == true || value == false

      pattern = section&.pattern.to_s
      if date_pattern?(pattern)
        return [format_date(value, pattern), style]
      end

      signed = index.zero? || (section.condition.nil? ? spec.sections.any?(&:condition) : !section.condition.first.start_with?("<"))
      [format_number(value, pattern, spec.locale, signed), style]
    rescue ArgumentError, TypeError, RangeError
      [value.to_s, style || {}]
    end

    # Returns [inferred_value, Excel format pattern].
    def infer(text, locale: :en)
      value = text.to_s.strip
      return [value, "@"] if value.empty?
      return [value.casecmp?("true"), "General"] if %w[true false].include?(value.downcase)
      return [Date.iso8601(value), "yyyy-mm-dd"] if value.match?(/\A\d{4}-\d{2}-\d{2}\z/) && Date.valid_date?(*value.split("-").map(&:to_i))

      decimal, group = LOCALE_MARKS.fetch(locale.to_sym, LOCALE_MARKS[:en])
      normalized = value.delete(group).sub(decimal, ".")
      if normalized.match?(/\A[+-]?(?:\d+|\d*\.\d+)%?\z/)
        percent = normalized.delete_suffix("%").to_f
        return [value.end_with?("%") ? percent / 100 : (normalized.include?(".") ? normalized.to_f : normalized.to_i), value.end_with?("%") ? "0.00%" : normalized.include?(".") ? "0.00" : "#,##0"]
      end
      [text, "@"]
    end

    def split_sections(pattern)
      sections = []
      current = +""
      quoted = false
      bracket = false
      escaped = false
      pattern.each_char do |char|
        if escaped
          current << char
          escaped = false
        elsif char == "\\"
          current << char
          escaped = true
        elsif char == '"' && !bracket
          quoted = !quoted
          current << char
        elsif char == "[" && !quoted
          bracket = true
          current << char
        elsif char == "]" && bracket
          bracket = false
          current << char
        elsif char == ";" && !quoted && !bracket
          sections << current
          current = +""
        else
          current << char
        end
      end
      sections << current
      sections
    end

    def select_section(value, sections)
      return [nil, 0] if sections.empty?

      if value.is_a?(String)
        index = sections.length > 3 ? 3 : sections.rindex { |section| tokens(section.pattern, NUMBER_TOKEN).include?("@") } || 3
        return [sections[index], index]
      end
      conditional = sections.each_with_index.find do |section, _index|
        section.condition && condition_match?(value, *section.condition)
      end
      return conditional if conditional
      if sections.any?(&:condition)
        fallback = sections.each_with_index.find { |section, _index| !section.condition }
        return fallback if fallback
        return [nil, 0]
      end

      index = if value.is_a?(Numeric) && value.negative?
                [1, sections.length - 1].min
              elsif value == 0
                sections.length > 2 ? 2 : 0
              else
                0
              end
      [sections[index], index]
    end

    def condition_match?(value, operator, target)
      value = Functions.number!(value)
      { "<" => value < target, "<=" => value <= target, ">" => value > target,
        ">=" => value >= target, "=" => value == target, "<>" => value != target }.fetch(operator)
    end

    # Literal text comes back as a frozen one-element array, so it never reads as a directive.
    def tokens(pattern, directive)
      result = []
      pattern.scan(/#{LITERAL}|(?<directive>#{directive})|(?<other>.)/m) do
        match = Regexp.last_match
        literal = match[:quoted] || match[:escaped] || (" " if match[:space]) || ("" if match[:fill]) || match[:other]
        result << (literal ? [literal].freeze : match[:directive])
      end
      result
    end

    def format_number(value, pattern, locale, signed)
      value = Functions.number!(value)
      return general_number(value) if pattern.empty? || pattern.casecmp?("General")

      parts = tokens(pattern, NUMBER_TOKEN)
      negative = value.negative?
      sign = negative && signed && parts.take_while { |part| !placeholder?(part) }.flatten.none?(/[-(]/) ? "-" : ""
      unless parts.any? { |part| placeholder?(part) }
        return sign + parts.map { |part| literal(part) || (part.casecmp?("General") ? general_number(value.abs) : part == "@" ? general_number(value) : part) }.join
      end

      fraction = fraction_range(parts)
      return sign + format_fraction(Functions.decimal(value).abs, parts, fraction) if fraction

      first = parts.index { |part| placeholder?(part) }
      point = parts.index(".")
      exponent = parts.index { |part| part.is_a?(String) && part.match?(/\A[Ee][+-]\z/) }
      integer_end = point || exponent || parts.length
      last = parts[0...integer_end].rindex { |part| placeholder?(part) }
      scaling = [integer_end, exponent || parts.length].uniq.sum do |finish|
        parts[0...finish].reverse.drop_while { |part| part.is_a?(Array) || part == "%" }.take_while { |part| part == "," }.length
      end
      grouped = last ? parts[first..last].include?(",") : false
      fraction = parts[(point || integer_end)...(exponent || parts.length)].select { |part| placeholder?(part) }
      whole = parts[0...integer_end].select { |part| placeholder?(part) }

      amount = Functions.decimal(value).abs * 100**parts.count("%") * 1000**parts.count("‰") / 1000**scaling
      amount, power = scientific(amount, whole.length, fraction.length) if exponent
      digits = (amount * 10**fraction.length).round.to_s.rjust(fraction.length + 1, "0")
      integer = digits[0, digits.length - fraction.length].sub(/\A0\z/, "")
      decimals = digits[(digits.length - fraction.length)..].chars
      optional = fraction.reverse.zip(decimals.reverse).take_while { |mark, digit| mark != "0" && digit == "0" }.length
      decimal_mark, group_mark = LOCALE_MARKS.fetch(locale.to_sym, LOCALE_MARKS[:en])
      group_mark = "" unless grouped

      output = +""
      remaining = whole.length
      seen = 0
      parts.each_with_index do |part, index|
        if (text = literal(part))
          output << text
        elsif exponent && index > exponent
          output << part unless placeholder?(part)
        elsif index == exponent
          width = parts.drop(index).count { |mark| placeholder?(mark) }
          output << part[0] << (power.negative? ? "-" : part[1] == "+" ? "+" : "") << power.abs.to_s.rjust(width, "0")
        elsif placeholder?(part) && index < integer_end
          output << integer_digits(integer, part, remaining, remaining == whole.length, group_mark)
          remaining -= 1
        elsif placeholder?(part)
          if seen < fraction.length - optional then output << decimals[seen]
          elsif part == "?" then output << " "
          end
          seen += 1
        elsif index == point
          output << integer if whole.empty?
          output << decimal_mark if fraction.length > optional
        elsif part != "," || index < first
          output << part
        end
      end
      sign + output
    end

    # Where "?/?" or "?/8" stands in a pattern.
    def fraction_range(parts)
      slashes = parts.each_index.select { |index| parts[index] == "/" }
      return if slashes.length != 1 || parts.include?(".") || slashes.first.zero? || !placeholder?(parts[slashes.first - 1])

      slash = slashes.first
      top = parts[0...slash].reverse.take_while { |part| placeholder?(part) }.length
      bottom = parts.drop(slash + 1).take_while { |part| part.is_a?(String) && part.match?(/\A[#?\d]\z/) }.length
      (slash - top)..(slash + bottom) if bottom.positive?
    end

    def format_fraction(amount, parts, range)
      slash = parts.index("/")
      top, bottom = parts[range.begin...slash], parts[(slash + 1)..range.end]
      marks = parts[0...range.begin].select { |part| placeholder?(part) }
      whole = marks.empty? ? 0 : amount.floor
      fixed = bottom.join
      rest = if fixed.match?(/[1-9]/)
               denominator = fixed.tr("#?", "0").to_i
               Rational(((amount - whole) * denominator).round, denominator)
             else
               nearest_fraction(amount - whole, 10**[bottom.length, 5].min - 1)
             end
      whole, rest = whole + 1, 0r if rest == 1 && marks.any?
      over, under = denominator ? [(rest * denominator).to_i, denominator] : [rest.numerator, rest.denominator]
      text = "#{over.to_s.rjust(top.first == "#" ? 0 : top.length, top.first == "0" ? "0" : " ")}/#{under.to_s.ljust(bottom.first == "?" ? bottom.length : 0)}"
      text = " " * text.length if over.zero? && marks.any? && !top.include?("0")

      digits = whole.zero? && !over.zero? ? "" : whole.to_s
      remaining = marks.length + 1
      parts.each_with_index.map do |part, index|
        next index == range.begin ? text : "" if range.cover?(index)
        next literal(part) || part unless placeholder?(part) && index < range.begin

        remaining -= 1
        integer_digits(digits, part, remaining, remaining == marks.length, "")
      end.join
    end

    # The fraction closest to an amount among those with a denominator up to a limit.
    def nearest_fraction(amount, limit)
      return amount.to_r if amount.to_r.denominator <= limit

      low, high = [0, 1], [1, 0]
      numerator, denominator = amount.to_r.numerator, amount.to_r.denominator
      loop do
        whole = numerator / denominator
        following = [low[0] + whole * high[0], low[1] + whole * high[1]]
        break if following[1] > limit

        low, high = high, following
        numerator, denominator = denominator, numerator - whole * denominator
      end
      steps = (limit - low[1]) / high[1]
      [Rational(low[0] + steps * high[0], low[1] + steps * high[1]), Rational(*high)].min_by { |found| (found - amount).abs }
    end

    def placeholder?(part) = part == "0" || part == "#" || part == "?"
    def literal(part) = (part.first if part.is_a?(Array))

    # The leftmost placeholder also carries every digit that has no placeholder of its own.
    def integer_digits(integer, mark, position, leftmost, group_mark)
      last = leftmost ? [integer.length, position].max : position
      last.downto(position).map do |place|
        digit = place <= integer.length ? integer[-place] : { "0" => "0", "?" => " " }.fetch(mark, "")
        separator = digit.match?(/\d/) && place > 1 && (place % 3) == 1 ? group_mark : ""
        digit + separator
      end.join
    end

    def scientific(amount, width, decimals)
      width = 1 if width.zero?
      return [amount, 0] if amount.zero?

      power = 0
      power += 1 while amount >= 10r**(power + 1)
      power -= 1 while amount < 10r**power
      power = power.div(width) * width
      power += width if (amount / 10r**power).round(decimals) >= 10**width
      [amount / 10r**power, power]
    end

    def date_pattern?(pattern)
      tokens(pattern, DATE_TOKEN).any?(String)
    end

    def format_date(value, pattern)
      parts = tokens(pattern, DATE_TOKEN)
      precision = parts.grep(String).filter_map { |part| part[/\As+\.(0+)\z/i, 1]&.length }.max || 0
      serial = Functions.number!(value)
      raise RangeError, "date is out of range" unless serial.between?(0, Functions::MAX_SERIAL + 1)

      total = (Functions.decimal(serial) * 86_400).round(precision)
      date = value.is_a?(Date) || value.is_a?(Time) ? value.to_date : Functions::EPOCH + (total / 86_400).floor
      hour = (total / 3600).floor % 24
      hour = (hour - 1) % 12 + 1 if parts.any? { |part| part.is_a?(String) && part.match?(%r{\AA(?:M/P)?M?}i) }
      parts.each_with_index.map do |part, index|
        next part.first if part.is_a?(Array)

        code = part[0].downcase
        case code
        when "["
          unit = { "h" => 3600, "m" => 60, "s" => 1 }.fetch(part[1].downcase)
          (total / unit).floor.to_s.rjust(part.length - 2, "0")
        when "a"
          mark = (total / 3600).floor % 24 < 12 ? "AM" : "PM"
          part.length == 3 ? mark[0] : mark
        when "y" then date.strftime(part.length > 2 ? "%Y" : "%y")
        when "d" then date.strftime(["%-d", "%d", "%a", "%A"][[part.length, 4].min - 1])
        when "h" then hour.to_s.rjust([part.length, 2].min, "0")
        when "s" then second_text(total % 60, part)
        else
          if minutes?(parts, index) then ((total / 60).floor % 60).to_s.rjust([part.length, 2].min, "0")
          elsif part.length == 5 then date.strftime("%B")[0]
          else date.strftime(["%-m", "%m", "%b", "%B"][[part.length, 4].min - 1])
          end
        end
      end.join
    end

    def minutes?(parts, index)
      before = parts[0...index].grep(String).last
      after = parts.drop(index + 1).grep(String).first
      before.to_s.match?(/\A\[?h/i) || after.to_s.match?(/\A\[?s/i)
    end

    def second_text(seconds, part)
      whole, zeros = part.split(".")
      text = seconds.floor.to_s.rjust([whole.length, 2].min, "0")
      zeros ? "#{text}.#{((seconds % 1) * 10**zeros.length).to_i.to_s.rjust(zeros.length, "0")}" : text
    end

    def text_format(value, pattern)
      return value.to_s if pattern.nil? || pattern.empty? || pattern.casecmp?("General")

      tokens(pattern, NUMBER_TOKEN).map { |part| literal(part) || (part == "@" ? value : part) }.join
    end

    # Fifteen significant digits, as in Excel's General format.
    def general_number(value)
      return value.to_s if (value.is_a?(Integer) && value.abs < 10**21) || (value.is_a?(Float) && !value.finite?)

      text = format("%.15g", value)
      mantissa, exponent = text.split("e")
      return text unless exponent
      return text.to_f.to_i.to_s if exponent.to_i.between?(0, 20)
      return "#{mantissa}E#{exponent}" unless exponent.to_i.between?(-9, -1)

      format("%.#{mantissa.delete("-.").length - 1 - exponent.to_i}f", value)
    end
  end
end
