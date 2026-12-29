# frozen_string_literal: true

require "strscan"

module Furud
  module Formula
    Token = Struct.new(:type, :value, :position)
    MAX_ROW = 1_048_576
    MAX_COLUMN = 16_384
    COLUMNS = (1..MAX_COLUMN).to_h do |number|
      value = number
      name = +""
      while value.positive?
        value, remainder = (value - 1).divmod(26)
        name.prepend((65 + remainder).chr)
      end
      [name, number]
    end.freeze
    COLUMN_NAMES = COLUMNS.invert.freeze
    ERROR_CODES = Furud::ERROR_CODES.to_h { |code, text| [text.upcase, code] }.freeze

    module_function

    def parse(source, origin: nil)
      Parser.new(source.to_s, origin: coerce_reference(origin)).parse
    rescue SystemStackError
      raise ParseError, "formula is nested too deeply"
    end

    def render(ast, origin: nil)
      "=#{render_node(ast, coerce_reference(origin))}"
    end

    def references(ast)
      result = []
      collect = lambda do |node|
        case node.type
        when :reference, :qualified_reference
          result << node.value
        when :range
          first, last = node.children.map(&:value)
          result << Area.new(sheet: first.sheet || last.sheet,
                             top: first.row, left: first.column,
                             bottom: last.row, right: last.column)
        else
          node.children.each { |child| collect.call(child) }
        end
      end
      collect.call(ast)
      result.uniq
    end

    def translate(ast, from:, to:)
      from = coerce_reference(from)
      to = coerce_reference(to)
      transform(ast) do |node|
        case node.type
        when :range
          type = node.children.first.type
          children = node.children.map { |child| translate_reference(child, from, to, type) }
          children.any? { |child| child.type == :error } ? ref_error_node : Node.new(type: :range, children: children)
        when :reference, :qualified_reference
          translate_reference(node, from, to)
        else
          node
        end
      end
    end

    def adjust(ast, operation)
      operation = normalize_adjustment(operation)
      adjust_node(ast, operation)
    end

    def coerce_reference(reference)
      case reference
      when Reference then reference
      when Hash
        Reference.new(sheet: reference[:sheet] || reference["sheet"],
                      row: reference[:row] || reference["row"] || 1,
                      column: reference[:column] || reference["column"] || 1,
                      absolute_row: reference[:absolute_row] || reference["absolute_row"],
                      absolute_column: reference[:absolute_column] || reference["absolute_column"])
      when nil then Reference.new(sheet: nil, row: 1, column: 1)
      else raise ArgumentError, "origin must be a Furud::Reference, Hash, or nil"
      end
    end

    def column_number(name)
      COLUMNS[name.upcase]
    end

    def column_name(number)
      COLUMN_NAMES.fetch(number) { raise ParseError, "column outside A:XFD" }
    end

    def render_reference(reference)
      prefix = reference.sheet ? "#{render_sheet(reference.sheet)}!" : ""
      row = reference.absolute_row ? "$#{reference.row}" : reference.row.to_s
      column = reference.absolute_column ? "$#{column_name(reference.column)}" : column_name(reference.column)
      "#{prefix}#{column}#{row}"
    end

    def render_reference_for(reference, origin)
      render_reference(reference.sheet == origin.sheet ? reference.with(sheet: nil) : reference)
    end

    def render_node(node, origin, parent_precedence = 0)
      case node.type
      when :literal then render_literal(node.value)
      when :reference then render_reference_for(node.value, origin)
      when :qualified_reference then render_reference(node.value)
      when :range
        first, last = node.children
        return render_whole_range(first, last.value, origin) if whole_columns?(first.value, last.value) || whole_rows?(first.value, last.value)

        if last.type == :reference && first.value.sheet == last.value.sheet
          last = Node.new(type: :reference, value: last.value.with(sheet: nil))
        end
        "#{render_node(first, origin, 100)}:#{render_node(last, origin, 100)}"
      when :intersection then node.children.map { |child| render_node(child, origin, 100) }.join(" ")
      when :union then "(#{node.children.map { |child| render_node(child, origin) }.join(",")})"
      when :span then node.children.map { |child| render_node(child, origin, 100) }.join(":")
      when :name then node.value
      when :optional then "[#{node.value}]"
      when :error then node.value.to_s
      when :array
        "{" + node.children.map { |row| row.children.map { |child| render_node(child, origin) }.join(",") }.join(";") + "}"
      when :call
        operand = node.children.first if node.children.length == 1
        if operand && node.value == "SINGLE"
          text = render_node(operand, origin, 100)
          return operand.type == :intersection ? "@(#{text})" : "@#{text}"
        end
        return "#{render_node(operand, origin)}#" if node.value == "ANCHORARRAY" && %i[reference qualified_reference name].include?(operand&.type)

        "#{node.value}(#{node.children.map { |child| render_node(child, origin) }.join(",")})"
      when :invoke
        callee, *arguments = node.children
        "#{render_node(callee, origin)}(#{arguments.map { |child| render_node(child, origin) }.join(",")})"
      when :unary
        op = node.value
        child = render_node(node.children.first, origin, 60)
        wrap("#{op}#{child}", 60, parent_precedence)
      when :postfix
        wrap("#{render_node(node.children.first, origin, 70)}%", 70, parent_precedence)
      when :binary
        precedence = PRECEDENCE.fetch(node.value)
        left, right = node.children
        wrap("#{render_node(left, origin, precedence)}#{node.value}#{render_node(right, origin, precedence + 1)}",
             precedence, parent_precedence)
      else raise Error, "unknown formula node: #{node.type}"
      end
    end

    def whole_columns?(first, last)
      first.absolute_row && last.absolute_row && first.row == 1 && last.row == MAX_ROW
    end

    def whole_rows?(first, last)
      first.absolute_column && last.absolute_column && first.column == 1 && last.column == MAX_COLUMN
    end

    def render_whole_range(node, last, origin)
      first = node.value
      prefix = node.type == :reference && first.sheet == origin.sheet || first.sheet.nil? ? "" : "#{render_sheet(first.sheet)}!"
      prefix + [first, last].map do |reference|
        if whole_columns?(first, last)
          "#{"$" if reference.absolute_column}#{column_name(reference.column)}"
        else
          "#{"$" if reference.absolute_row}#{reference.row}"
        end
      end.join(":")
    end

    PRECEDENCE = { "=" => 10, "<>" => 10, "<" => 10, ">" => 10, "<=" => 10, ">=" => 10,
                   "&" => 20, "+" => 30, "-" => 30, "*" => 40, "/" => 40, "^" => 50 }.freeze

    def visit(node, &block)
      yield node
      node.children.each { |child| visit(child, &block) }
    end

    # The names a formula takes from outside, without those LET and LAMBDA define.
    def free_names(node, bound = [], names = [])
      if node.type == :name
        names << node.value unless bound.include?(node.value.downcase)
      elsif node.type == :call && (node.value == "LET" || node.value == "LAMBDA")
        *definitions, body = node.children
        definitions.each_slice(node.value == "LET" ? 2 : 1) do |name, value|
          free_names(value, bound, names) if value
          bound += [name.value.downcase] if name.type == :name || name.type == :optional
        end
        free_names(body, bound, names) if body
      else
        node.children.each { |child| free_names(child, bound, names) }
      end
      names
    end

    def transform(node, &block)
      replaced = block.call(node)
      return replaced unless replaced.equal?(node)

      children = node.children.map { |child| transform(child, &block) }
      with_children(node, children)
    end

    def with_children(node, children)
      index = -1
      return node if children.all? { |child| child.equal?(node.children[index += 1]) }

      Node.new(type: node.type, value: node.value, children: children)
    end

    def translate_reference(node, from, to, sheet_type = node.type)
      reference = node.value
      row = reference.absolute_row ? reference.row : to.row + reference.row - from.row
      column = reference.absolute_column ? reference.column : to.column + reference.column - from.column
      return ref_error_node if row < 1 || column < 1

      sheet = sheet_type == :reference && reference.sheet == from.sheet ? to.sheet : reference.sheet
      ref_node(reference.with(row: row, column: column, sheet: sheet), node.type)
    end

    def ref_error_node
      Node.new(type: :error, value: ErrorValue.new(code: :ref))
    end

    def adjust_node(node, operation)
      case node.type
      when :reference, :qualified_reference
        adjust_reference(node.value, operation, node.type)
      when :range
        first_node, last_node = node.children
        first, last = first_node.value, last_node.value
        adjusted = adjust_range(first, last, operation)
        adjusted.is_a?(ErrorValue) ? Node.new(type: :error, value: adjusted) :
          Node.new(type: :range, value: nil, children: [ref_node(adjusted[0], first_node.type), ref_node(adjusted[1], last_node.type)])
      else
        children = node.children.map { |child| adjust_node(child, operation) }
        Formula.with_children(node, children)
      end
    end

    def adjust_reference(reference, operation, node_type)
      axis = operation.type.to_s.end_with?("rows") ? :row : :column
      kind = operation.type.to_s.start_with?("insert") ? :insert : :delete
      return ref_node(reference, node_type) unless operation.sheet.nil? || reference.sheet == operation.sheet

      coordinate = reference.public_send(axis)
      if kind == :insert
        coordinate += operation.count if coordinate >= operation.at
      elsif coordinate >= operation.at && coordinate < operation.at + operation.count
        return Node.new(type: :error, value: ErrorValue.new(code: :ref))
      elsif coordinate >= operation.at + operation.count
        coordinate -= operation.count
      end
      ref_node(reference.with(axis => coordinate), node_type)
    end

    def adjust_range(first, last, operation)
      axis = operation.type.to_s.end_with?("rows") ? :row : :column
      kind = operation.type.to_s.start_with?("insert") ? :insert : :delete
      sheet = first.sheet || last.sheet
      return [first, last] unless operation.sheet.nil? || sheet == operation.sheet
      return [first, last] if axis == :row ? whole_columns?(first, last) : whole_rows?(first, last)

      start = [first.public_send(axis), last.public_send(axis)].min
      finish = [first.public_send(axis), last.public_send(axis)].max
      if kind == :insert
        if operation.at <= start
          start += operation.count
          finish += operation.count
        elsif operation.at <= finish
          finish += operation.count
        end
        limit = axis == :row ? MAX_ROW : MAX_COLUMN
        return ErrorValue.new(code: :ref) if start > limit

        # A range up to the last row or column stays there.
        finish = [finish, limit].min
      else
        deleted_end = operation.at + operation.count - 1
        overlap = [finish, deleted_end].min - [start, operation.at].max + 1
        if overlap >= finish - start + 1
          return ErrorValue.new(code: :ref)
        elsif overlap.positive?
          finish -= [finish, deleted_end].min - operation.at + 1
          start = [start, operation.at].min
        elsif start > deleted_end
          start -= operation.count
          finish -= operation.count
        end
      end
      first_value = first.public_send(axis)
      last_value = last.public_send(axis)
      reversed = first_value > last_value
      if axis == :row
        new_first = first.with(row: reversed ? finish : start)
        new_last = last.with(row: reversed ? start : finish)
      else
        new_first = first.with(column: reversed ? finish : start)
        new_last = last.with(column: reversed ? start : finish)
      end
      [new_first, new_last]
    end

    def normalize_adjustment(operation)
      return operation if operation.is_a?(Adjustment)

      values = operation.transform_keys(&:to_sym)
      Adjustment.new(type: values.fetch(:type), sheet: values[:sheet],
                     at: values.fetch(:at), count: values.fetch(:count, 1))
    end

    def ref_node(reference, node_type = :reference)
      return Node.new(type: :error, value: ErrorValue.new(code: :ref)) unless reference.row.between?(1, MAX_ROW) && reference.column.between?(1, MAX_COLUMN)

      Node.new(type: node_type, value: reference)
    end

    def render_literal(value)
      case value
      when nil then ""
      when String then "\"#{value.gsub('"', '""')}\""
      when true then "TRUE"
      when false then "FALSE"
      else value.to_s
      end
    end

    def render_sheet(sheet)
      # Excel reads names such as Q1 or R2C as cells unless they are quoted.
      return sheet if sheet.match?(/\A(?!(?:[A-Z]{1,3}\d+|R?\d*C?\d*)\z)[A-Z_][A-Z0-9_.]*\z/i)

      "'#{sheet.gsub("'", "''")}'"
    end

    def wrap(text, precedence, parent_precedence)
      precedence < parent_precedence ? "(#{text})" : text
    end

    class Lexer
      BOUNDARY = /(?![\p{L}\p{M}\p{N}_.!]|\s*\()/
      QUALIFIER = /(?:'(?:[^']|'')+'|[\p{L}_][\p{L}\p{M}\p{N}_.]*)!/
      WHOLE_COLUMNS = /\$?[A-Za-z]{1,3}:\$?[A-Za-z]{1,3}#{BOUNDARY}/
      WHOLE_ROWS = /\$?\d+:\$?\d+#{BOUNDARY}/
      A1 = /(\$?)([A-Za-z]{1,3})(\$?)(\d+)#{BOUNDARY}/
      R1C1 = /R(?:\d+|\[-?\d+\])?C(?:\d+|\[-?\d+\])?#{BOUNDARY}/i

      # No other token starts with one of these.
      OPERATOR = /<=|>=|<>|[+\-*\/^&%=<>:(),;{}@]/
      PUNCTUATION = { "(" => :lparen, ")" => :rparen, "," => :separator, ";" => :row_separator,
                      "{" => :lbrace, "}" => :rbrace, ":" => :colon, "@" => :at }.freeze

      def initialize(source, origin)
        @source = source
        @origin = origin
        @scanner = StringScanner.new(source)
      end

      def tokens
        result = []
        until @scanner.eos?
          @scanner.skip(/\s+/)
          break if @scanner.eos?

          position = @scanner.pos
          result << next_token(position)
        end
        result << Token.new(:eof, nil, @scanner.pos)
      end

      private

      def next_token(position)
        if (operator = @scanner.scan(OPERATOR))
          return Token.new(PUNCTUATION.fetch(operator, :operator), operator, position)
        end
        if (raw = @scanner.scan(QUALIFIER))
          sheet = raw.start_with?("'") ? raw[1...-2].gsub("''", "'") : raw.chop
          type, value = reference_token(sheet)
          raise ParseError, "expected a cell reference after sheet name at #{@scanner.pos}" unless type

          return Token.new(type == :reference ? :qualified_reference : :qualified_whole_range, value, position)
        end
        type, value = reference_token(@origin.sheet)
        return Token.new(type, value, position) if type
        if (raw = @scanner.scan(/#(?:DIV\/0!|VALUE!|REF!|NAME\?|N\/A|NUM!|CYCLE!|SPILL!|CALC!|NULL!)/i))
          code = ERROR_CODES[raw.upcase]
          return Token.new(:error, ErrorValue.new(code: code), position)
        end
        return Token.new(:hash, "#", position) if @scanner.skip(/#/)

        if @scanner.scan(/"/)
          value = +""
          until @scanner.eos?
            part = @scanner.scan(/[^\"]+/)
            value << part if part
            break unless @scanner.scan(/"/)
            if @scanner.scan(/"/)
              value << '"'
            else
              return Token.new(:string, value, position)
            end
          end
          raise ParseError, "unterminated string at #{position}"
        end
        if (raw = @scanner.scan(/(?:\d+(?:\.\d*)?|\.\d+)(?:[Ee][+-]?\d+)?/))
          value = raw.match?(/[.Ee]/) ? Functions.float_text(raw) : raw.to_i
          raise ParseError, "number out of range at #{position}" if value.is_a?(Float) && value.infinite?

          return Token.new(:number, value, position)
        end
        if (identifier = @scanner.scan(/[\p{L}_\\][\p{L}\p{M}\p{N}_.\\]*/))
          value = identifier.upcase
          return Token.new(:boolean, value == "TRUE", position) if value == "TRUE" || value == "FALSE"

          return Token.new(:identifier, identifier, position)
        end

        # An optional parameter of LAMBDA.
        return Token.new(:optional, @scanner[1], position) if @scanner.scan(/\[\s*([\p{L}_\\][\p{L}\p{M}\p{N}_.\\]*)\s*\]/)

        raise ParseError, "unexpected character #{@scanner.peek(1).inspect} at #{position}"
      end

      # A1 wins over R1C1 where both match (RC5) because rendering always emits A1.
      def reference_token(sheet)
        if @scanner.skip(A1)
          [:reference, a1_reference(sheet, @scanner[1], @scanner[2], @scanner[3], @scanner[4])]
        elsif (raw = @scanner.scan(WHOLE_COLUMNS))
          first, last = raw.split(":").map { |name| parse_a1("#{name}$1", sheet) }
          [:whole_range, [first, last.with(row: MAX_ROW)]]
        elsif (raw = @scanner.scan(WHOLE_ROWS))
          first, last = raw.split(":").map { |row| parse_a1("$A#{row}", sheet) }
          [:whole_range, [first, last.with(column: MAX_COLUMN)]]
        elsif (raw = @scanner.scan(R1C1))
          [:reference, parse_r1c1(raw, sheet)]
        end
      end

      def parse_a1(raw, sheet)
        a1_reference(sheet, */\A(\$?)([A-Za-z]{1,3})(\$?)(\d+)\z/.match(raw).captures)
      end

      def a1_reference(sheet, absolute_column, letters, absolute_row, digits)
        column = COLUMNS[letters] || Formula.column_number(letters)
        row = digits.to_i
        unless column && row.between?(1, MAX_ROW)
          raise ParseError, "cell reference outside A1:XFD1048576: #{absolute_column}#{letters}#{absolute_row}#{digits}"
        end

        Reference.new(sheet: sheet, row: row, column: column,
                      absolute_row: !absolute_row.empty?, absolute_column: !absolute_column.empty?)
      end

      def parse_r1c1(raw, sheet)
        match = /\AR(?:(\d+)|\[(-?\d+)\])?C(?:(\d+)|\[(-?\d+)\])?\z/i.match(raw)
        row = match[1] ? match[1].to_i : @origin.row + match[2].to_i
        column = match[3] ? match[3].to_i : @origin.column + match[4].to_i
        raise ParseError, "cell reference outside A1:XFD1048576: #{raw}" unless row.between?(1, MAX_ROW) && column.between?(1, MAX_COLUMN)

        Reference.new(sheet: sheet, row: row, column: column,
                      absolute_row: !match[1].nil?, absolute_column: !match[3].nil?)
      end
    end

    class Parser
      REFERENCE_CALLS = %w[ANCHORARRAY CHOOSE IF INDEX INDIRECT OFFSET XLOOKUP].freeze
      REFERENCE_NODES = %i[reference qualified_reference range span union intersection name error].freeze
      REFERENCE_TOKENS = %i[reference qualified_reference whole_range qualified_whole_range identifier error].freeze

      def initialize(source, origin:)
        @origin = origin
        source = source.sub(/\A\s*=/, "")
        @source = source
        @tokens = Lexer.new(source, origin).tokens
        @index = 0
      end

      def parse
        raise ParseError, "formula is empty" if current.type == :eof

        node = expression
        raise ParseError, "unexpected token #{current.value.inspect} at #{current.position}" unless current.type == :eof

        node
      end

      private

      def expression(minimum = 0)
        node = unary
        while current.type == :operator && (precedence = PRECEDENCE[current.value]) && precedence >= minimum
          operator = advance.value
          node = Node.new(type: :binary, value: operator, children: [node, expression(precedence + 1)])
        end
        node
      end

      def unary
        if current.type == :operator && (current.value == "+" || current.value == "-")
          op = advance.value
          return Node.new(type: :unary, value: op, children: [unary])
        end

        postfix
      end

      def postfix
        node = range
        # A space between two references gives the cells they share.
        while REFERENCE_TOKENS.include?(current.type) && reference?(node) && @source.byteslice(current.position - 1).match?(/\s/)
          position = current.position
          other = range
          raise ParseError, "expected a reference at #{position}" unless reference?(other)

          node = Node.new(type: :intersection, children: [node, other])
        end
        node = Node.new(type: :postfix, value: "%", children: [node]) while accept_operator("%")
        node
      end

      def range
        return Node.new(type: :call, value: "SINGLE", children: [range]) if current.type == :at && advance

        node = anchored
        if current.type == :colon
          first = endpoint(node, advance.position)
          position = current.position
          last = endpoint(anchored, position)
          if cell?(first) && cell?(last)
            last = Node.new(type: :reference, value: last.value.with(sheet: first.value.sheet)) if first.type == :qualified_reference && last.type == :reference
            node = Node.new(type: :range, value: nil, children: [first, last])
          else
            # Where a range ends that a function gives is only known when the formula is evaluated.
            node = Node.new(type: :span, children: [first, last])
          end
        end
        node
      end

      # A1# is the whole array that the formula in A1 spills.
      def anchored
        node = primary
        return node unless current.type == :hash
        raise ParseError, "expected a cell reference before # at #{current.position}" unless cell?(node) || node.type == :name

        advance
        Node.new(type: :call, value: "ANCHORARRAY", children: [node])
      end

      def primary
        token = advance
        case token.type
        when :number then Node.new(type: :literal, value: token.value)
        when :string then Node.new(type: :literal, value: token.value)
        when :boolean then Node.new(type: :literal, value: token.value)
        when :error then Node.new(type: :error, value: token.value)
        when :reference then Node.new(type: :reference, value: token.value)
        when :qualified_reference then Node.new(type: :qualified_reference, value: token.value)
        when :whole_range, :qualified_whole_range
          first, last = token.value
          Node.new(type: :range, children: [
            Node.new(type: token.type == :whole_range ? :reference : :qualified_reference, value: first),
            Node.new(type: :reference, value: last)
          ])
        when :identifier then identifier(token)
        when :lparen
          node = expression
          if current.type == :separator && reference?(node)
            nodes = [node]
            while current.type == :separator
              position = advance.position
              nodes << expression
              raise ParseError, "expected a reference after #{position}" unless reference?(nodes.last)
            end
            node = Node.new(type: :union, children: nodes)
          end
          expect(:rparen)
          node
        when :lbrace then array_literal
        else raise ParseError, "expected a value at #{token.position}"
        end
      end

      def endpoint(node, position)
        return node if cell?(node) || (node.type == :call && REFERENCE_CALLS.include?(node.value))

        raise ParseError, "range endpoint must be a cell reference at #{position}"
      end

      def reference?(node) = REFERENCE_NODES.include?(node.type) || (node.type == :call && (node.value == "SINGLE" || REFERENCE_CALLS.include?(node.value)))
      def cell?(node) = node.type == :reference || node.type == :qualified_reference

      def identifier(token)
        return Node.new(type: :name, value: token.value) unless current.type == :lparen

        name = token.value.sub(/\A_xlfn\.(?:_xlws\.)?/i, "").upcase
        node = Node.new(type: :call, value: name, children: arguments(optional: name == "LAMBDA"))
        node = Node.new(type: :invoke, children: [node, *arguments]) while current.type == :lparen
        node
      end

      def arguments(optional: false)
        expect(:lparen)
        args = []
        unless current.type == :rparen
          loop do
            args << if %i[separator rparen].include?(current.type) then Node.new(type: :literal)
                    elsif optional && current.type == :optional then Node.new(type: :optional, value: advance.value)
                    elsif optional && current.type == :identifier && current.value.match?(/\A_xlop\./i) # As workbooks store it.
                      Node.new(type: :optional, value: advance.value.sub(/\A_xlop/i, "_xlpm"))
                    else expression
                    end
            break unless current.type == :separator

            advance
          end
        end
        expect(:rparen)
        args
      end

      def array_literal
        rows = [[]]
        until current.type == :rbrace
          rows.last << expression
          case current.type
          when :separator then advance
          when :row_separator then advance; rows << []
          when :rbrace then break
          else raise ParseError, "expected array separator at #{current.position}"
          end
        end
        expect(:rbrace)
        raise ParseError, "empty array" if rows.any?(&:empty?)
        raise ParseError, "array rows must have equal length" unless rows.map(&:length).uniq.one?

        Node.new(type: :array, children: rows.map { |row| Node.new(type: :row, children: row) })
      end

      def accept_operator(value)
        return false unless current.type == :operator && current.value == value

        advance
        true
      end

      def expect(type)
        return advance if current.type == type

        raise ParseError, "expected #{type}, got #{current.type} at #{current.position}"
      end

      def current = @tokens[@index]
      def advance = @tokens[@index].tap { @index += 1 }
    end
  end
end
