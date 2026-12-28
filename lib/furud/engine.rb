# frozen_string_literal: true

require "set"

module Furud
  class Engine
    REFERENCE_FUNCTIONS = %w[ROW COLUMN ROWS COLUMNS ISREF ISFORMULA FORMULATEXT CELL SHEET SHEETS].freeze
    # These look at every cell of (A1:A3,C1) in turn, as the aggregates do.
    UNION_FUNCTIONS = %w[LARGE SMALL RANK RANK.EQ RANK.AVG PERCENTILE PERCENTILE.INC PERCENTILE.EXC QUARTILE QUARTILE.INC QUARTILE.EXC
                         PERCENTRANK PERCENTRANK.INC PERCENTRANK.EXC TRIMMEAN FREQUENCY TEXTJOIN CONCAT COUNTA].freeze
    SHEET_FUNCTIONS = %w[INDIRECT SHEET SHEETS].freeze
    # These give back one of their arguments, which may be a reference.
    BRANCHES = %w[IF IFS SWITCH CHOOSE].freeze
    # These read a separate range for each cell of an array in OFFSET or INDIRECT.
    MAPPED_OVER_RANGES = %w[SUBTOTAL SUMIF SUMIFS COUNTIF COUNTIFS AVERAGEIF AVERAGEIFS MAXIFS MINIFS COUNTBLANK N T].freeze
    # These only use where their arguments are, so a cell may pass itself, as in ROWS(A$1:A1).
    POSITION_FUNCTIONS = %w[ROW COLUMN ROWS COLUMNS ISREF SHEET SHEETS].freeze
    # Spill results can feed back into earlier formulas; past this many passes they are circular.
    MAX_PASSES = 100
    # Function calls plus array cells that the LAMBDA functions of one formula may go through.
    MAX_LAMBDA_WORK = 10_000_000
    # Functions of one formula that may be running at once, so that one calling itself cannot use up the stack.
    MAX_LAMBDA_DEPTH = 200
    # Ranges kept so that a longer one, as in SUM(A$1:A9), only reads the rows below them.
    MAX_GROWING_RANGES = 16

    # Unwinds to the first visit of the cell read again. Every cell on the way is in
    # the loop, even if a function such as COUNTIF or IFERROR would hide the error.
    # None of them reads any further, so the loop is the same whichever cell came first.
    class CircularRead < StandardError
      attr_reader :reference

      def initialize(reference)
        @reference = reference
        super()
      end
    end
    # The value of a LET name or a LAMBDA parameter, the cells it stands for if it is a reference,
    # and whether the caller left it out.
    Local = Data.define(:value, :reference, :omitted) do
      def initialize(value:, reference: nil, omitted: false) = super
    end
    Scope = Struct.new(:locals, :running, :named, :work)
    private_constant :CircularRead, :Local, :Scope

    attr_reader :source, :locale, :sheet_names

    def initialize(source = nil, functions: Functions.standard, locale: :en,
                   iterative: false, max_iterations: 100, epsilon: 0.001)
      @source = source
      @functions = functions
      @locale = locale.to_sym
      @iterative = !!iterative
      @max_iterations = Integer(max_iterations)
      @epsilon = Float(epsilon)
      raise ArgumentError, "max_iterations must be positive" unless @max_iterations.positive?
      raise ArgumentError, "epsilon must be non-negative" if @epsilon.negative?

      @inputs = {}
      @formula_text = {}
      @formulas = {}
      @dynamic_formulas = Set.new
      @volatile_formulas = Set.new
      @evaluating = Set.new
      @values = {}
      @previous_values = {}
      @dirty = Set.new
      @dirty_areas = Set.new
      @precedents = {}
      @dependents = Hash.new { |hash, key| hash[key] = Set.new }
      @range_dependents = AreaIndex.new
      @cells = CellIndex.new
      @formula_cells = CellIndex.new
      @names = {}
      @named_formulas = {}
      @cycles = []
      @spill_values = {}
      @spill_refs = Hash.new { |hash, key| hash[key] = Set.new }
      @spill_parents = {}
      @blocked_spills = {}
      @pending = Set.new
      @stale = Set.new
      @unsettled = Set.new
      @scope = nil
      @range_cache = {}
      @growing_ranges = {}
      @extents = {}
    end

    # The sheets of the workbook in their order, for SHEET, SHEETS, and INDIRECT.
    def sheet_names=(names)
      names = names&.map { |name| name.to_s.dup.freeze }&.freeze
      return if names == @sheet_names

      @sheet_names = names
      @formulas.each do |reference, ast|
        mark_dirty(reference) if with_named_formulas(ast, reference).any? { |node| calls_any?(node, SHEET_FUNCTIONS) }
      end
    end

    def set(reference, input)
      reference = coerce_reference(reference)
      ast = Formula.parse(input, origin: reference) if input.is_a?(String) && input.start_with?("=")
      @previous_values[reference] = @values[reference] unless @previous_values.key?(reference)
      remove_formula(reference)
      @inputs[reference] = input
      @cells.add(reference)
      if ast
        @formulas[reference] = ast
        @formula_cells.add(reference)
        @formula_text[reference] = input
        add_formula_edges(reference, ast)
      else
        @formula_text.delete(reference)
        @values[reference] = input
      end
      @dynamic_formulas.each { |cell| mark_dirty(cell) }
      mark_dirty(reference)
      input
    end

    def clear(reference)
      reference = coerce_reference(reference)
      @previous_values[reference] = @values[reference] unless @previous_values.key?(reference)
      remove_formula(reference)
      @inputs.delete(reference)
      @cells.delete(reference)
      @formula_text.delete(reference)
      @values.delete(reference)
      @dynamic_formulas.each { |cell| mark_dirty(cell) }
      mark_dirty(reference)
      nil
    end

    def value(reference)
      reference = coerce_reference(reference)
      recalculate unless @dirty.empty?
      return @spill_values[reference] if @spill_values.key?(reference)
      return @values[reference] if @values.key?(reference)

      source_value(reference)
    end

    def formula(reference)
      @formula_text[coerce_reference(reference)]
    end

    def recalculate
      volatile_references.each { |reference| mark_dirty(reference) }
      return [] if @dirty.empty?

      # Any edit can end a loop through a spill, whose cells are no longer there to trace it by.
      @unsettled.each { |reference| mark_dirty(reference) }
      @unsettled.clear
      previous_spills = @spill_values.dup
      recalculated = nil
      MAX_PASSES.times do
        break if @dirty.empty?

        pending = @dirty.dup
        clear_dirty
        recalculate_pass(pending, first: recalculated.nil?)
        recalculated = recalculated ? recalculated | pending : pending
        next if @stale.empty?

        # Dynamic references record no edges, so they may have read a stale cell too.
        (@stale | @dynamic_formulas).each { |reference| mark_dirty(reference) }
      end
      @dirty.each do |reference|
        clear_spill(reference)
        next unless @formulas.key?(reference)

        store_value(reference, ErrorValue.new(code: :cycle))
        @unsettled.add(reference)
      end
      clear_dirty

      changed = recalculated.select do |reference|
        previous = @previous_values.delete(reference)
        # The source can still hold what a cleared cell had, which hides the change.
        !@values.key?(reference) || previous != value_without_recalculation(reference)
      end
      spill_cells = previous_spills.keys | @spill_values.keys
      changed.concat(spill_cells.select { |reference| previous_spills[reference] != @spill_values[reference] })
      sort_references(changed.uniq)
    ensure
      @pending.clear
      @stale.clear
      clear_range_cache
    end

    def dirty = @dirty.dup
    def cycles = @cycles.map(&:dup)

    def insert_rows(sheet, at, count = 1) = adjust_cells(:insert_rows, sheet, at, count)
    def delete_rows(sheet, at, count = 1) = adjust_cells(:delete_rows, sheet, at, count)
    def insert_columns(sheet, at, count = 1) = adjust_cells(:insert_columns, sheet, at, count)
    def delete_columns(sheet, at, count = 1) = adjust_cells(:delete_columns, sheet, at, count)

    # The target is a Reference, an Area, or a formula such as "=LAMBDA(x,x*2)".
    def define_name(name, target)
      normalized = normalize_name(name)
      target = name_target(target) if target.is_a?(String)
      return target if @names[normalized] == target

      @names[normalized] = target
      rebuild_formula_graph
      @formulas.each_key { |reference| mark_dirty(reference) }
      target
    end

    def precedents(reference)
      @precedents.fetch(coerce_reference(reference), []).dup
    end

    def dependents(reference)
      reference = coerce_reference(reference)
      dependents = @dependents.fetch(reference, []).to_a
      @range_dependents.each_containing(reference) { |_area, owners| dependents.concat(owners.to_a) }
      sort_references(dependents.uniq)
    end

    # The cells that an array formula fills, for files that store these formulas in another way.
    # Nil for a formula that neither spills nor maps an operator or a function over several cells.
    def array_area(reference)
      reference = coerce_reference(reference)
      recalculate unless @dirty.empty?
      return unless (ast = @formulas[reference])

      cells = @spill_refs.fetch(reference, [])
      return unless cells.any? || @blocked_spills.key?(reference) || with_named_formulas(ast, reference).any? { |tree| maps_array?(tree) }

      Area.new(sheet: reference.sheet, top: reference.row, left: reference.column,
               bottom: [reference.row, *cells.map(&:row)].max, right: [reference.column, *cells.map(&:column)].max)
    end

    private

    def maps_array?(ast)
      found = false
      Formula.visit(ast) do |node|
        found ||= case node.type
                  when :unary, :postfix, :binary then several_cells?(node)
                  when :call then mapped_arguments(node).any? { |argument| several_cells?(argument) }
                  end
      end
      found
    end

    def mapped_arguments(node)
      return node.children if Functions::ELEMENTWISE[node.value] || %w[ROW COLUMN].include?(node.value)

      node.children.values_at(*Functions::SCALAR_POSITIONS.fetch(node.value, []).select { |position| position < node.children.length })
    end

    def several_cells?(node)
      case node.type
      when :range, :union, :span, :array then true
      when :name then @names[normalize_name(node.value)].is_a?(Area)
      when :unary, :postfix, :binary then node.children.any? { |child| several_cells?(child) }
      when :call then Functions::ARRAY_RESULTS.key?(node.value) || mapped_arguments(node).any? { |argument| several_cells?(argument) }
      end
    end

    # Dependency tables key cells without their $ markers, so $A$1 and A1 are one cell.
    def coerce_reference(reference)
      plain(Formula.coerce_reference(reference))
    end

    def plain(reference)
      return reference unless reference.absolute_row || reference.absolute_column

      Reference.new(sheet: reference.sheet, row: reference.row, column: reference.column)
    end

    def remove_formula(reference)
      (@precedents.delete(reference) || []).each do |precedent|
        if precedent.is_a?(Reference)
          @dependents[precedent].delete(reference)
        else
          @range_dependents.delete(precedent, reference)
        end
      end
      @formula_cells.delete(reference) if @formulas.delete(reference)
      @dynamic_formulas.delete(reference)
      @volatile_formulas.delete(reference)
      @blocked_spills.delete(reference)
      @formula_text.delete(reference)
    end

    def add_formula_edges(reference, ast)
      formulas = with_named_formulas(ast, reference)
      references = formulas
        .flat_map { |node| read_references(node, reference) + dynamic_precedents(node, reference) + name_precedents(node, reference) }
        .map { |precedent| precedent.is_a?(Reference) ? plain(precedent) : precedent }.uniq
      @precedents[reference] = references
      @dynamic_formulas.add(reference) if formulas.any? { |node| dynamic_reference?(node, reference) }
      @volatile_formulas.add(reference) if formulas.any? { |node| volatile_formula?(node) }
      references.each do |precedent|
        if precedent.is_a?(Reference)
          @dependents[precedent].add(reference)
        else
          @range_dependents.add(precedent, reference)
        end
      end
    end

    # The references whose cells a formula reads.
    def read_references(node, origin, found = [])
      case node.type
      when :reference, :qualified_reference, :range then return found.concat(Formula.references(node))
      when :call
        if POSITION_FUNCTIONS.include?(node.value)
          node.children.each { |child| read_references(child, origin, found) unless %i[reference qualified_reference range].include?(child.type) }
          return found
        elsif indexes_itself?(node, origin)
          node.children.drop(1).each { |child| read_references(child, origin, found) }
          return found
        end
      end
      node.children.each { |child| read_references(child, origin, found) }
      found
    end

    # INDEX(A:A,ROW()-1) in column A reads one cell above it and not the column.
    def indexes_itself?(node, origin)
      node.value == "INDEX" && node.children.first&.type == :range && Formula.references(node.children.first).first.include?(origin)
    end

    def mark_dirty(reference)
      queue = [reference]
      index = 0
      while index < queue.length
        current = queue[index]
        index += 1
        # Everything downstream of a dirty cell is already dirty.
        next if index > 1 && @dirty.include?(current)

        @dirty.add(current)
        enqueue_dependents(current, queue)
        @spill_refs[current].each { |spill_ref| enqueue_dependents(spill_ref, queue) } if @spill_refs.key?(current)
        queue << @spill_parents[current] if @spill_parents[current]
      end
    end

    def enqueue_dependents(reference, queue)
      queue.concat(@dependents[reference].to_a) if @dependents.key?(reference)
      @range_dependents.each_containing(reference) do |area, owners|
        queue.concat(owners.to_a) if @dirty_areas.add?(area)
      end
      @blocked_spills.each { |anchor, area| queue << anchor if area.include?(reference) }
    end

    def clear_dirty
      @dirty.clear
      @dirty_areas.clear
    end

    def clear_range_cache
      @range_cache.clear
      @growing_ranges.clear
      @extents.clear
    end

    # Dynamic references record no edges, so any of them may read a volatile cell.
    def volatile_references
      @volatile_formulas.empty? ? @volatile_formulas : @volatile_formulas | @dynamic_formulas
    end

    def recalculate_pass(pending, first:)
      @stale.clear
      clear_range_cache
      pending.each { |reference| @previous_values[reference] = @values[reference] unless @previous_values.key?(reference) }
      formulas = pending.select { |reference| @formulas.key?(reference) }.to_set
      components = evaluation_order(formulas)
      looped = components.select(&:last).select { |cells, _| cells.any? { |reference| @spill_refs.key?(reference) } }.flat_map(&:first)
      if looped.any? && first
        # What these cells spilled before the edits may be all that closes the loop.
        looped.each { |reference| clear_spill(reference) }
        components = evaluation_order(formulas)
      else
        @unsettled.merge(looped)
      end
      @cycles = @cycles.reject { |cycle| cycle.any? { |reference| pending.include?(reference) } }
      pending.each { |reference| clear_spill(reference) }
      @pending = formulas

      # Loops come first, so that a dynamic reference into one finds the error.
      components = components.partition(&:last).flatten(1) unless @iterative
      components.each do |cells, circular|
        unless circular
          evaluate_cell(cells.first) if @pending.include?(cells.first)
          next
        end

        @cycles << cells
        @pending.subtract(cells)
        @iterative ? iterate_cycle(cells) : cells.each { |reference| store_value(reference, ErrorValue.new(code: :cycle)) }
      end
    end

    # Tarjan's algorithm over formulas and the areas they read. An area is a node of
    # its own, so many formulas over one large area share its edges. Returns
    # [cells, circular] pairs with precedents first.
    def evaluation_order(formulas)
      discovered = {}
      low = {}
      stack = []
      loops = {}
      components = []
      path = []
      visit = lambda do |node|
        discovered[node] = low[node] = discovered.length
        stack << node
        path << [node, dependencies(node, formulas), 0]
      end
      sort_references(formulas).each do |root|
        next if discovered.key?(root)

        visit.call(root)
        until path.empty?
          frame = path.last
          node, edges, position = frame
          if position < edges.length
            dependency = edges[position]
            frame[2] += 1
            if !discovered.key?(dependency)
              visit.call(dependency)
            elsif low.key?(dependency)
              loops[node] = true if dependency == node
              low[node] = [low[node], discovered[dependency]].min
            end
            next
          end

          path.pop
          parent = path.last&.first
          low[parent] = [low[parent], low[node]].min if parent
          next unless low[node] == discovered[node]

          if stack.last == node
            stack.pop
            low.delete(node)
            components << [[node], loops.key?(node)] if node.is_a?(Reference)
            next
          end

          members = stack.pop(stack.length - stack.rindex(node))
          members.each { |member| low.delete(member) }
          components << [sort_references(members.grep(Reference)), true]
        end
      end
      components
    end

    def dependencies(node, formulas)
      if node.is_a?(Area)
        cells = (node.bottom - node.top + 1) * (node.right - node.left + 1)
        if formulas.length < [cells, @formulas.length].min
          return formulas.select { |reference| node.include?(reference) } + spill_anchors(node, formulas)
        end

        found = []
        @formula_cells.each_in(node) { |reference| found << reference if formulas.include?(reference) }
        return found + spill_anchors(node, formulas)
      end

      @precedents.fetch(node, []).filter_map do |precedent|
        next precedent if precedent.is_a?(Area) || formulas.include?(precedent)

        parent = @spill_parents[precedent]
        parent if parent && formulas.include?(parent)
      end
    end

    def spill_anchors(area, formulas)
      return [] if @spill_parents.empty?

      anchors = Set.new
      @cells.each_in(area) do |reference|
        parent = @spill_parents[reference]
        anchors << parent if parent && formulas.include?(parent)
      end
      anchors.to_a
    end

    def evaluate_cell(reference)
      @pending.delete(reference)
      clear_spill(reference)
      @evaluating.add(reference)
      store_result(reference, evaluate_formula(reference))
    rescue CircularRead => error
      store_value(reference, ErrorValue.new(code: :cycle))
      raise unless error.reference == reference
    ensure
      @evaluating.delete(reference)
    end

    # One formula can be evaluated while another is, so each has names of its own.
    def evaluate_formula(reference)
      outer = @scope
      @scope = nil
      evaluate(@formulas.fetch(reference), reference)
    rescue SystemStackError
      ErrorValue.new(code: :num)
    ensure
      @scope = outer
    end

    def evaluate(node, origin)
      result = case node.type
               when :literal then node.value
               when :error then node.value
               when :reference, :qualified_reference then read_cell(node.value)
               when :range then read_range(node, origin)
               when :span
                 area = span_area(node, origin)
                 area.is_a?(Area) ? range_from_area(area) : area
               when :intersection
                 area = shared_area(node, origin)
                 area.is_a?(Area) ? read_reference(area) : area
               when :name then read_name(node.value, origin)
               when :array
                 ArrayValue.new(rows: node.children.map { |row| row.children.map { |child| evaluate(child, origin) } })
               when :unary
                 value = evaluate(node.children.first, origin)
                 value.is_a?(ArrayValue) ? Functions.broadcast([value]) { |cell| unary(node.value, cell) } : unary(node.value, value)
               when :postfix
                 value = evaluate(node.children.first, origin)
                 value.is_a?(ArrayValue) ? Functions.broadcast([value]) { |cell| unary("%", cell) } : unary("%", value)
               when :binary
                 left = evaluate(node.children[0], origin)
                 return left if left.is_a?(ErrorValue)
                 right = evaluate(node.children[1], origin)
                 return right if right.is_a?(ErrorValue)
                 return evaluate_binary(node.value, left, right) unless left.is_a?(ArrayValue) || right.is_a?(ArrayValue)

                 Functions.broadcast([left, right]) { |a, b| evaluate_binary(node.value, a, b) }
               when :call then evaluate_call(node, origin)
               when :invoke
                 function = evaluate(node.children.first, origin)
                 function.is_a?(ErrorValue) ? function : invoke(function, node.children.drop(1).map { |child| local(child, origin) }, origin)
               else ErrorValue.new(code: :value)
               end
      count_work(result.height * result.width) if result.is_a?(ArrayValue) && @scope&.running&.any?
      result
    rescue ZeroDivisionError
      ErrorValue.new(code: :div0)
    rescue Math::DomainError, RangeError
      ErrorValue.new(code: :num)
    rescue ArgumentError, TypeError
      ErrorValue.new(code: :value)
    end

    def evaluate_call(node, origin)
      name = node.value
      function = local_named(name)&.value
      return invoke(function, node.children.map { |child| local(child, origin) }, origin) if function.is_a?(Lambda)

      entry = @functions[name]
      return invoke_named(name, node.children, origin) unless entry
      return ErrorValue.new(code: :value) unless entry.accepts?(node.children.length)

      children = node.children
      if MAPPED_OVER_RANGES.include?(name) && children.any? { |child| moving_range?(child) }
        children = settle_ranges(name, children, origin)
        return children if children.is_a?(ArrayValue)
      end
      case name
      when *BRANCHES
        branch = chosen_branch(name, children, entry, origin)
        return branch.is_a?(Node) ? evaluate(branch, origin) : branch
      when "IFERROR", "IFNA"
        value = evaluate(children[0], origin)
        return entry.call(value, evaluate(children[1], origin)) if value.is_a?(ArrayValue)

        catch_error = value.is_a?(ErrorValue) && (name == "IFERROR" || value.code == :na)
        return catch_error ? evaluate(children[1], origin) : value
      when "INDIRECT"
        return evaluate_indirect(evaluate(children[0], origin), origin)
      when "OFFSET"
        return read_reference(offset_area(node, origin))
      when "INDEX"
        target = index_target(children, entry, origin)
        return reference?(target) ? read_reference(target) : target
      when "CELL"
        return cell_information(children, origin)
      when "ANCHORARRAY"
        area = spilled_area(children.first, origin)
        return area.is_a?(ErrorValue) ? area : read_reference(area)
      when "SINGLE"
        return implicit_cell(children.first, origin)
      when "AREAS"
        areas = children.first.type == :union ? children.first.children : children
        targets = areas.map { |area| required_reference(area, origin) }
        return targets.find { |target| target.is_a?(ErrorValue) } || targets.length
      when "LET"
        return evaluate_let(children, origin)
      when "LAMBDA"
        *names, body = children
        required = names.take_while { |child| child.type == :name }
        optional = names.drop(required.length)
        raise ArgumentError, "a required parameter follows an optional one" unless optional.all? { |child| child.type == :optional }

        return Lambda.new(names: local_names(required) + optional.map { |child| normalize_name(child.value) }, required: required.length,
                          body: body, locals: @scope ? @scope.locals : {})
      when "ISOMITTED"
        return children.first.type == :name && !!local_named(children.first.value)&.omitted
      when "MAP", "REDUCE", "SCAN", "BYROW", "BYCOL", "MAKEARRAY"
        return apply_lambda(name, children, origin)
      when "COUNTBLANK"
        target = resolve(children.first, origin)
        return entry.call(reference?(target) ? read_cell(target) : target) unless target.is_a?(Area)

        cells = range_from_area(target)
        count = entry.call(cells)
        # Reading a whole column stops at the last used row; the rest is blank.
        return count.is_a?(ErrorValue) ? count : count + cell_count(target) - cells.height * cells.width
      end

      if children.any? { |child| child.type == :union } && Functions::AGGREGATES.include?(name)
        children = children.flat_map { |child| child.type == :union ? child.children : [child] }
      end
      args = with_defaults(name, children, children.map { |child| function_argument(child, name, origin) })
      args = [origin] if args.empty? && %w[ROW COLUMN SHEET].include?(name)
      case name
      when "FORMULATEXT"
        return @formula_text[args.first] || ErrorValue.new(code: :na)
      when "ISFORMULA"
        return @formulas.key?(args.first)
      when "SHEET"
        return sheet_number(args.first)
      when "SHEETS"
        return args.first if args.first.is_a?(ErrorValue)
        return ErrorValue.new(code: :na) if args.first.nil? ? !@sheet_names : !(args.first.is_a?(Reference) || args.first.is_a?(Area))
        return args.empty? ? @sheet_names.length : 1
      end
      entry.call(*args)
    end

    def with_defaults(name, children, args)
      return args unless args.include?(nil) && (defaults = Functions::OMITTED[name])

      args.each_with_index.map { |value, index| children[index].type == :literal && value.nil? ? defaults[index] : value }
    end

    def moving_range?(node) = node.type == :call && %w[OFFSET INDIRECT].include?(node.value) && !local_named(node.value)

    # Evaluates what OFFSET and INDIRECT depend on once, and gives the arguments with the results in place.
    # If one is an array, gives the results of the function for each of its cells instead, as in
    # SUBTOTAL(9,OFFSET(A1,{0,1,2},0)).
    def settle_ranges(name, children, origin)
      fixed = children.map { |child| moving_range?(child) ? child.children.take(child.value == "OFFSET" ? 1 : 0) : nil }
      values = children.zip(fixed).flat_map { |child, kept| kept ? child.children.drop(kept.length).map { |part| evaluate(part, origin) } : [] }
      build = lambda do |cells|
        children.zip(fixed).map do |child, kept|
          next child unless kept

          settled = cells.shift(child.children.length - kept.length).map { |value| Node.new(type: :literal, value: value) }
          Node.new(type: :call, value: child.value, children: kept + settled)
        end
      end
      return build.call(values) if values.none?(ArrayValue)

      Functions.broadcast(values) { |*cells| Functions.first_cell(evaluate(Node.new(type: :call, value: name, children: build.call(cells)), origin)) }
    end

    # The argument that IF, IFS, SWITCH, or CHOOSE picks, not evaluated yet, or the result when that is an array or an error.
    def chosen_branch(name, children, entry, origin)
      case name
      when "IF"
        condition = evaluate(children[0], origin)
        return condition if condition.is_a?(ErrorValue)
        return entry.call(condition, *children.drop(1).map { |child| evaluate(child, origin) }) if condition.is_a?(ArrayValue)

        branch = children[Functions.truthy?(condition) ? 1 : 2]
        branch || Node.new(type: :literal, value: false)
      when "IFS"
        children.each_slice(2).with_index do |(condition_node, result_node), index|
          return ErrorValue.new(code: :value) unless result_node
          condition = evaluate(condition_node, origin)
          return condition if condition.is_a?(ErrorValue)
          return entry.call(condition, *children.drop(index * 2 + 1).map { |child| evaluate(child, origin) }) if condition.is_a?(ArrayValue)
          return result_node if Functions.truthy?(condition)
        end
        ErrorValue.new(code: :na)
      when "SWITCH"
        value = evaluate(children[0], origin)
        return value if value.is_a?(ErrorValue)
        return entry.call(value, *children.drop(1).map { |child| evaluate(child, origin) }) if value.is_a?(ArrayValue)

        children.drop(1).each_slice(2).with_index do |(match_node, result_node), index|
          return match_node unless result_node
          match = evaluate(match_node, origin)
          return match if match.is_a?(ErrorValue)
          return entry.call(value, match, *children.drop(index * 2 + 2).map { |child| evaluate(child, origin) }) if match.is_a?(ArrayValue)

          return result_node if Functions.compare(value, match).zero?
        end
        ErrorValue.new(code: :na)
      when "CHOOSE"
        index = evaluate(children[0], origin)
        return index if index.is_a?(ErrorValue)
        return entry.call(index, *children.drop(1).map { |child| evaluate(child, origin) }) if index.is_a?(ArrayValue)

        index = Functions.integer!(index)
        index.between?(1, children.length - 1) ? children[index] : ErrorValue.new(code: :value)
      end
    end

    def evaluate_let(children, origin)
      *definitions, body = children
      names = local_names(definitions.each_slice(2).map(&:first))
      raise ArgumentError, "a LET name has no value" if definitions.length.odd?

      locals = @scope ? @scope.locals : {}
      names.zip(definitions.each_slice(2).map(&:last)) do |name, node|
        locals = locals.merge(name => with_locals(locals) { local(node, origin) })
      end
      with_locals(locals) { evaluate(body, origin) }
    end

    def apply_lambda(name, children, origin)
      values = children[0...-1].map { |child| evaluate(child, origin) }
      function = function_value(children.last, origin)
      error = [*values, function].find { |value| value.is_a?(ErrorValue) }
      return error if error

      call = ->(*cells) { invoke(function, cells.map { |cell| Local.new(value: cell) }, origin) }
      single = ->(*cells) { single_value(call.call(*cells)) }
      case name
      when "MAP"
        shapes = values.map { |value| Functions.row_matrix(value) }.map { |rows| [rows.length, rows.first.length] }
        raise ArgumentError, "array shapes differ" unless shapes.uniq.one?

        Functions.broadcast(values, &single)
      when "BYROW"
        ArrayValue.new(rows: Functions.matrix(values.first).map { |row| [single.call(ArrayValue.new(rows: [row]))] })
      when "BYCOL"
        ArrayValue.new(rows: [Functions.matrix(values.first).transpose.map { |column| single.call(ArrayValue.new(rows: column.zip)) }])
      when "MAKEARRAY"
        height, width = values.map { |value| Functions.integer!(value) }
        raise RangeError, "invalid array size" unless height.positive? && width.positive? && height * width <= Functions::MAX_CELLS

        ArrayValue.new(rows: Array.new(height) { |row| Array.new(width) { |column| single.call(row + 1, column + 1) } })
      else
        initial, array = values
        rows = Functions.matrix(array)
        cells = rows.flatten(1)
        # Without an initial value the first cell takes its place.
        omitted = children.first.type == :literal && children.first.value.nil?
        accumulator = omitted ? cells.shift : initial
        return cells.reduce(accumulator, &call) if name == "REDUCE"

        steps = omitted ? [accumulator] : []
        cells.each { |cell| steps << accumulator = single.call(accumulator, cell) }
        ArrayValue.new(rows: steps.each_slice(rows.first.length).to_a)
      end
    end

    # The name of a function stands for it, as in BYROW(A1:C9,SUM). Workbooks store it as _xleta.SUM.
    def function_value(node, origin)
      value = evaluate(node, origin)
      return value unless node.type == :name && value == ErrorValue.new(code: :name) && !@names.key?(normalize_name(node.value))

      entry = @functions[node.value.sub(/\A_xleta\./i, "").upcase]
      entry ? Lambda.new(names: nil, required: nil, body: entry, locals: {}) : value
    end

    def single_value(value)
      return value unless value.is_a?(ArrayValue) || value.is_a?(Lambda)

      value.is_a?(ArrayValue) && value.height == 1 && value.width == 1 ? value[0, 0] : ErrorValue.new(code: :calc)
    end

    def invoke_named(name, arguments, origin)
      function = read_name(name, origin)
      return function if function.is_a?(ErrorValue)

      invoke(function, arguments.map { |child| local(child, origin) }, origin)
    end

    def invoke(function, arguments, origin)
      raise TypeError, "not a function" unless function.is_a?(Lambda)
      return call_entry(function.body, arguments.map(&:value)) unless function.names
      raise ArgumentError, "wrong number of arguments" unless arguments.length.between?(function.required, function.names.length)

      arguments += Array.new(function.names.length - arguments.length) { Local.new(value: nil, omitted: true) }
      with_locals(function.locals.merge(function.names.zip(arguments).to_h)) do
        running = @scope.running
        raise RangeError, "LAMBDA calls nest too deeply" if running.length >= MAX_LAMBDA_DEPTH

        count_work(1)
        running.push(function.body)
        begin
          evaluate(function.body, origin)
        ensure
          running.pop
        end
      end
    end

    def call_entry(entry, values)
      count_work(1) if @scope
      # A cell that is passed on its own is still a cell, so its text and logicals are skipped.
      values = values.map { |value| value.is_a?(ArrayValue) || value.is_a?(ErrorValue) ? value : ArrayValue.new(rows: [[value]]) } if Functions::AGGREGATES.include?(entry.name)
      entry.call(*values)
    end

    def count_work(amount)
      @scope.work += amount
      raise RangeError, "LAMBDA does too much work" if @scope.work > MAX_LAMBDA_WORK
    end

    def with_locals(locals)
      scope = @scope ||= Scope.new({}, [], [], 0)
      outer = scope.locals
      scope.locals = locals
      yield
    ensure
      scope.locals = outer
    end

    def local(node, origin)
      omitted = node.type == :literal && node.value.nil?
      return Local.new(value: evaluate(node, origin), reference: reference_argument(node, origin), omitted: omitted) unless %i[call span intersection].include?(node.type)

      target = resolve(node, origin)
      reference?(target) ? Local.new(value: evaluate_area(area_of(target)), reference: target) : Local.new(value: target)
    end

    def evaluate_area(area)
      count_work(cell_count(area)) if @scope&.running&.any?
      read_reference(area)
    end

    def local_named(name) = @scope && @scope.locals[normalize_name(name)]

    def local_names(nodes)
      raise ArgumentError, "expected a name" unless nodes.all? { |node| node.type == :name }

      nodes.map { |node| normalize_name(node.value) }
    end

    def evaluate_indirect(text, origin)
      ast = indirect_node(text, origin)
      ast.is_a?(ErrorValue) ? ast : with_locals({}) { evaluate(ast, origin) }
    end

    def indirect_node(text, origin)
      return text if text.is_a?(ErrorValue)

      ast = Formula.parse("=#{Functions.text(text)}", origin: origin)
      known = %i[reference qualified_reference range name].include?(ast.type) &&
        Formula.references(ast).all? { |reference| @sheet_names.nil? || sheet_index(reference.sheet) }
      known ? ast : ErrorValue.new(code: :ref)
    rescue ParseError
      ErrorValue.new(code: :ref)
    end

    def sheet_index(name) = @sheet_names&.index { |sheet| sheet.casecmp?(name.to_s) }

    def sheet_number(target)
      return target if target.is_a?(ErrorValue)
      return ErrorValue.new(code: :value) unless target.is_a?(String) || target.is_a?(Reference) || target.is_a?(Area)

      index = sheet_index(target.is_a?(String) ? target : target.sheet)
      index ? index + 1 : ErrorValue.new(code: :na)
    end

    # What a formula can know of a cell. Its format, width, and file belong to the host.
    def cell_information(children, origin)
      information = evaluate(children[0], origin)
      return information if information.is_a?(ErrorValue)

      target = children[1] ? required_reference(children[1], origin) : origin
      return target if target.is_a?(ErrorValue)

      cell = target.is_a?(Area) ? Reference.new(sheet: target.sheet, row: target.top, column: target.left) : target
      case Functions.text(information).downcase
      when "address"
        Formula.render_reference_for(cell.with(absolute_row: true, absolute_column: true), origin)
      when "row" then cell.row
      when "col" then cell.column
      when "contents" then read_cell(cell)
      when "type"
        value = read_cell(cell)
        value.nil? ? "b" : value.is_a?(String) ? "l" : "v"
      else ErrorValue.new(code: :value)
      end
    end

    def function_argument(child, name, origin)
      return union_cells(child, origin) if child.type == :union && UNION_FUNCTIONS.include?(name)

      return resolve(child, origin) if REFERENCE_FUNCTIONS.include?(name)

      aggregate = Functions::AGGREGATES.include?(name)
      if aggregate && child.type == :call && (BRANCHES.include?(child.value) || child.value == "XLOOKUP")
        target = resolve(child, origin)
        return reference?(target) ? range_from_area(area_of(target)) : target
      end
      value = evaluate(child, origin)
      return value unless aggregate && !value.is_a?(ArrayValue) && refers?(child, origin)

      ArrayValue.new(rows: [[value]])
    end

    # The cell or area a node points at, or nil when it is an ordinary expression.
    def reference_argument(node, origin)
      case node.type
      when :reference, :qualified_reference then plain(node.value)
      when :range then range_area(node, origin)
      when :name
        local = local_named(node.value)
        return local.reference if local

        named = @names[normalize_name(node.value)]
        return if named.is_a?(String)

        named.respond_to?(:sheet) && named.sheet.nil? ? named.with(sheet: origin.sheet) : named
      end
    end

    # Whether a node stands for cells, found without evaluating it.
    def refers?(node, origin)
      return true if node.type == :intersection
      return !reference_argument(node, origin).nil? unless node.type == :call && !local_named(node.value)

      %w[OFFSET ANCHORARRAY SINGLE].include?(node.value) || node.value == "INDIRECT" || (node.value == "INDEX" && !node.children.empty? && refers?(node.children.first, origin))
    end

    # The cells that a node stands for, found also through the functions that return a reference,
    # or its value if it stands for none. Every part is evaluated once.
    def resolve(node, origin)
      case node.type
      when :span then return span_area(node, origin)
      when :intersection then return shared_area(node, origin)
      when :call
        entry = @functions[node.value] unless local_named(node.value)
        if entry&.accepts?(node.children.length)
          case node.value
          when *BRANCHES
            branch = chosen_branch(node.value, node.children, entry, origin)
            return branch.is_a?(Node) ? resolve(branch, origin) : branch
          when "INDIRECT"
            ast = indirect_node(evaluate(node.children.first, origin), origin)
            return ast.is_a?(ErrorValue) ? ast : with_locals({}) { resolve(ast, origin) }
          when "OFFSET" then return offset_area(node, origin)
          when "INDEX" then return index_target(node.children, entry, origin)
          when "XLOOKUP" then return lookup_target(node.children, entry, origin)
          when "ANCHORARRAY" then return spilled_area(node.children.first, origin)
          when "SINGLE"
            target = resolve(node.children.first, origin)
            return reference?(target) ? implicit_reference(target, origin) : Functions.first_cell(target)
          end
        end
      end
      reference_argument(node, origin) || evaluate(node, origin)
    rescue ZeroDivisionError
      ErrorValue.new(code: :div0)
    rescue Math::DomainError, RangeError
      ErrorValue.new(code: :num)
    rescue ArgumentError, TypeError
      ErrorValue.new(code: :value)
    end

    def reference?(target) = target.is_a?(Reference) || target.is_a?(Area)

    def shared_area(node, origin)
      first, last = node.children.map { |child| required_reference(child, origin) }
      return first if first.is_a?(ErrorValue)
      return last if last.is_a?(ErrorValue)

      first, last = area_of(first), area_of(last)
      top, left = [first.top, last.top].max, [first.left, last.left].max
      bottom, right = [first.bottom, last.bottom].min, [first.right, last.right].min
      return ErrorValue.new(code: :null) if first.sheet != last.sheet || top > bottom || left > right

      Area.new(sheet: first.sheet, top: top, left: left, bottom: bottom, right: right)
    end

    def union_cells(node, origin)
      areas = node.children.map { |child| required_reference(child, origin) }
      values = areas.map { |area| area.is_a?(ErrorValue) ? area : range_from_area(area_of(area)) }
      values.find { |value| value.is_a?(ErrorValue) } || ArrayValue.new(rows: values.flat_map(&:cells).zip)
    end

    # The array that the formula in a cell spills, which starts at that cell.
    def spilled_area(node, origin)
      anchor = required_reference(node, origin)
      return anchor if anchor.is_a?(ErrorValue)
      return ErrorValue.new(code: :ref) unless anchor.is_a?(Reference) && @formulas.key?(anchor)

      value = read_cell(anchor)
      cells = @spill_refs.fetch(anchor, [])
      return value if value.is_a?(ErrorValue) && cells.empty?

      Area.new(sheet: anchor.sheet, top: anchor.row, left: anchor.column, bottom: [anchor.row, *cells.map(&:row)].max, right: [anchor.column, *cells.map(&:column)].max)
    end

    # The cell of a range in the row or column of the formula, or the first value of an array.
    def implicit_cell(node, origin)
      target = resolve(node, origin)
      return Functions.first_cell(target) unless reference?(target)

      target = implicit_reference(target, origin)
      target.is_a?(ErrorValue) ? target : read_cell(target)
    end

    def implicit_reference(target, origin)
      return target unless target.is_a?(Area)

      row = target.top == target.bottom ? target.top : origin.row
      column = target.left == target.right ? target.left : origin.column
      cell = Reference.new(sheet: target.sheet, row: row, column: column)
      target.include?(cell) ? cell : ErrorValue.new(code: :value)
    end

    # The reference, or the error of a node that gives none.
    def required_reference(node, origin)
      target = resolve(node, origin)
      reference?(target) || target.is_a?(ErrorValue) ? target : ErrorValue.new(code: :value)
    end

    def span_area(node, origin)
      first, last = node.children.map { |child| required_reference(child, origin) }
      return first if first.is_a?(ErrorValue)
      return last if last.is_a?(ErrorValue)
      return ErrorValue.new(code: :ref) if first.sheet != last.sheet

      areas = [area_of(first), area_of(last)]
      Area.new(sheet: first.sheet, top: areas.map(&:top).min, left: areas.map(&:left).min,
               bottom: areas.map(&:bottom).max, right: areas.map(&:right).max)
    end

    def area_of(target)
      return target if target.is_a?(Area)

      Area.new(sheet: target.sheet, top: target.row, left: target.column, bottom: target.row, right: target.column)
    end

    def read_reference(area)
      return area if area.is_a?(ErrorValue)
      return range_from_area(area) if area.top != area.bottom || area.left != area.right

      read_cell(Reference.new(sheet: area.sheet, row: area.top, column: area.left))
    end

    # The cells that INDEX picks from a range, or the value that it picks from an array.
    def index_target(children, entry, origin)
      base = resolve(children.first, origin)
      return base if base.is_a?(ErrorValue)

      positions = children.drop(1).map { |child| evaluate(child, origin) }
      return indexed_area(area_of(base), positions) if reference?(base) && positions.none?(ArrayValue)

      entry.call(reference?(base) ? range_from_area(area_of(base)) : base, *positions)
    end

    def indexed_area(base, positions)
      height, width = base.bottom - base.top + 1, base.right - base.left + 1
      error = positions.find { |position| position.is_a?(ErrorValue) }
      return error if error

      row, column = positions.first(2).map { |position| Functions.integer!(position) }
      row, column = 1, row if column.nil? && height == 1
      column ||= 1
      return ErrorValue.new(code: :value) if row.negative? || column.negative?
      return ErrorValue.new(code: :ref) if row > height || column > width

      top, bottom = row.zero? ? [base.top, base.bottom] : [base.top + row - 1] * 2
      left, right = column.zero? ? [base.left, base.right] : [base.left + column - 1] * 2
      Area.new(sheet: base.sheet, top: top, left: left, bottom: bottom, right: right)
    end

    def lookup_target(children, entry, origin)
      values = children.each_with_index.map { |child, index| index == 2 ? resolve(child, origin) : evaluate(child, origin) }
      lookup, array, result, missing, match_mode, search_mode = with_defaults("XLOOKUP", children, values)
      return result if result.is_a?(ErrorValue)

      position = @functions["XMATCH"].call(lookup, array, match_mode || 0, search_mode || 1) if reference?(result)
      if position.nil? || position.is_a?(ArrayValue)
        result = range_from_area(area_of(result)) if reference?(result)
        return entry.call(lookup, array, result, missing, match_mode || 0, search_mode || 1)
      end
      return position.code == :na && !missing.nil? ? missing : position if position.is_a?(ErrorValue)

      result = area_of(result)
      across = Functions.row_matrix(array).length == 1 && Functions.row_matrix(array).first.length > 1
      across ? result.with(left: result.left + position - 1, right: result.left + position - 1) : result.with(top: result.top + position - 1, bottom: result.top + position - 1)
    end

    def offset_area(node, origin)
      base = required_reference(node.children.fetch(0), origin)
      return base if base.is_a?(ErrorValue)

      area = base.is_a?(Area) ? base : Area.new(sheet: base.sheet || origin.sheet,
                                                 top: base.row, left: base.column,
                                                 bottom: base.row, right: base.column)
      row_shift = Functions.integer!(evaluate(node.children.fetch(1), origin))
      column_shift = Functions.integer!(evaluate(node.children.fetch(2), origin))
      height, width = [3, 4].map { |index| evaluate(node.children[index], origin) if node.children[index] }
      height = height.nil? ? area.bottom - area.top + 1 : Functions.integer!(height)
      width = width.nil? ? area.right - area.left + 1 : Functions.integer!(width)
      return ErrorValue.new(code: :ref) unless height.positive? && width.positive?
      return ErrorValue.new(code: :ref) unless (area.top + row_shift).positive? && (area.left + column_shift).positive?

      shifted = Area.new(sheet: area.sheet, top: area.top + row_shift, left: area.left + column_shift,
                         bottom: area.top + row_shift + height - 1, right: area.left + column_shift + width - 1)
      return ErrorValue.new(code: :ref) if shifted.top < 1 || shifted.left < 1 || shifted.bottom > Formula::MAX_ROW || shifted.right > Formula::MAX_COLUMN

      shifted
    rescue IndexError, ArgumentError, TypeError
      ErrorValue.new(code: :value)
    end

    def read_range(node, origin)
      area = range_area(node, origin)
      area.is_a?(Area) ? range_from_area(area) : area
    end

    def range_area(node, origin)
      first, last = node.children.map(&:value)
      first_sheet = first.sheet || origin.sheet
      return ErrorValue.new(code: :ref) if first_sheet != (last.sheet || first_sheet)

      Area.new(sheet: first_sheet, top: first.row, left: first.column, bottom: last.row, right: last.column)
    end

    def range_from_area(area)
      return @range_cache[area] if @range_cache.key?(area)

      shared = @range_dependents.shared?(area)
      value = extended_range(area)
      @range_cache[area] = value if shared
      value
    end

    def extended_range(area)
      return read_area(area) if area.top == area.bottom || cell_count(area) > Functions::MAX_CELLS

      key = [area.sheet, area.top, area.left, area.right]
      bottom, read = @growing_ranges[key]
      below = read_area(area.with(top: bottom + 1)) if read && bottom < area.bottom
      # Reading may evaluate a formula that spills into the rows above, which forgets them.
      value = below && @growing_ranges.key?(key) ? read.followed_by(below) : read_area(area)
      @growing_ranges.delete(key)
      @growing_ranges.shift if @growing_ranges.length >= MAX_GROWING_RANGES
      @growing_ranges[key] = [area.bottom, value]
      value
    end

    def read_area(area)
      waiting = @evaluating.select { |reference| area.include?(reference) }
      @formula_cells.each_in(area) { |reference| waiting << reference if @pending.include?(reference) } if @pending.any?
      sort_references(waiting).each { |reference| read_cell(reference) }
      area = clip(area) if cell_count(area) > Functions::MAX_CELLS
      return ErrorValue.new(code: :num) if cell_count(area) > Functions::MAX_CELLS

      top = area.top
      left = area.left
      rows = Array.new(area.bottom - top + 1) { Array.new(area.right - left + 1) }
      each_source_cell(area) { |reference, value| rows[reference.row - top][reference.column - left] = value }
      @cells.each_in(area) do |reference|
        rows[reference.row - top][reference.column - left] = @spill_values.fetch(reference) { @values[reference] }
      end
      ArrayValue.new(rows: rows)
    end

    def cell_count(area) = (area.bottom - area.top + 1) * (area.right - area.left + 1)

    # Whole columns and rows only reach as far as the sheet is populated.
    def clip(area)
      bottom, right = @extents[area.sheet] ||= sheet_extent(area.sheet)
      return area unless bottom

      Area.new(sheet: area.sheet, top: area.top, left: area.left,
               bottom: [area.bottom, [bottom, area.top].max].min, right: [area.right, [right, area.left].max].min)
    end

    def sheet_extent(sheet)
      return if @source.respond_to?(:value_at) && !@source.respond_to?(:each_in)

      bottom, right = @cells.extent(sheet)
      each_source_cell(Area.new(sheet: sheet, top: 1, left: 1, bottom: Formula::MAX_ROW, right: Formula::MAX_COLUMN)) do |reference, value|
        next if value.nil?

        bottom = reference.row if reference.row > bottom
        right = reference.column if reference.column > right
      end
      [bottom, right]
    end

    def each_source_cell(area)
      if @source.respond_to?(:each_in)
        @source.each_in(area) do |reference, value|
          yield reference, value if reference.is_a?(Reference) && area.include?(reference)
        end
      elsif @source.respond_to?(:value_at) || (@source.is_a?(Hash) && cell_count(area) <= @source.length)
        area.top.upto(area.bottom) do |row|
          area.left.upto(area.right) do |column|
            reference = Reference.new(sheet: area.sheet, row: row, column: column)
            yield reference, source_value(reference)
          end
        end
      elsif @source.is_a?(Hash)
        @source.each do |key, value|
          reference = key.is_a?(Array) ? Reference.new(sheet: key[0], row: key[1], column: key[2]) : key
          yield reference, value if reference.is_a?(Reference) && area.include?(reference)
        end
      end
    end

    def read_name(name, origin)
      local = local_named(name)
      return local.value if local
      return evaluate_named(normalize_name(name), origin) if @names[normalize_name(name)].is_a?(String)

      value = reference_argument(Node.new(type: :name, value: name), origin)
      case value
      when nil then ErrorValue.new(code: :name)
      when Reference then read_cell(value)
      when Area then range_from_area(value)
      else value
      end
    end

    def evaluate_named(name, origin)
      ast = named_formula(name, origin)
      with_locals({}) do
        named = @scope.named
        next ErrorValue.new(code: :cycle) if named.include?(name)

        named.push(name)
        begin
          evaluate(ast, origin)
        ensure
          named.pop
        end
      end
    end

    def read_cell(reference)
      reference = plain(reference)
      raise CircularRead, reference if @evaluating.include?(reference)

      evaluate_cell(reference) if @pending.include?(reference)
      return @spill_values[reference] if @spill_values.key?(reference)
      return @values[reference] if @values.key?(reference)

      source_value(reference)
    end

    def source_value(reference)
      if @source.respond_to?(:value_at)
        @source.value_at(reference)
      elsif @source.is_a?(Hash)
        @source.fetch(reference) { @source[[reference.sheet, reference.row, reference.column]] }
      end
    rescue KeyError
      nil
    end

    def evaluate_binary(operator, left, right)
      return left if left.is_a?(ErrorValue)
      return right if right.is_a?(ErrorValue)

      result = case operator
               when "+" then Functions.number!(left) + Functions.number!(right)
               when "-" then Functions.number!(left) - Functions.number!(right)
               when "*" then Functions.number!(left) * Functions.number!(right)
               when "/" then Functions.divide(Functions.number!(left), Functions.number!(right))
               when "^" then Functions.power(Functions.number!(left), Functions.number!(right))
               when "&" then return Functions.joined(Functions.text(left) + Functions.text(right))
               when "=" then return Functions.compare(left, right).zero?
               when "<>" then return !Functions.compare(left, right).zero?
               when "<" then return Functions.compare(left, right).negative?
               when ">" then return Functions.compare(left, right).positive?
               when "<=" then return !Functions.compare(left, right).positive?
               when ">=" then return !Functions.compare(left, right).negative?
               else return ErrorValue.new(code: :value)
               end
      Functions.finite(result)
    rescue ZeroDivisionError
      ErrorValue.new(code: :div0)
    rescue RangeError
      ErrorValue.new(code: :num)
    rescue ArgumentError, TypeError, EncodingError
      ErrorValue.new(code: :value)
    end

    def unary(operator, value)
      return value if value.is_a?(ErrorValue) || operator == "+"

      number = Functions.number!(value)
      operator == "-" ? -number : number / 100.0
    rescue ArgumentError, TypeError
      ErrorValue.new(code: :value)
    end

    def store_result(reference, result)
      unless result.is_a?(ArrayValue)
        result = single_value(result)
        store_value(reference, result)
        return result
      end

      area = Area.new(sheet: reference.sheet, top: reference.row, left: reference.column,
                      bottom: reference.row + result.height - 1, right: reference.column + result.width - 1)
      spill = {}
      result.rows.each_with_index do |row, row_offset|
        row.each_with_index do |value, column_offset|
          next if row_offset.zero? && column_offset.zero?

          target = Reference.new(sheet: reference.sheet, row: reference.row + row_offset,
                                 column: reference.column + column_offset)
          if target.row > Formula::MAX_ROW || target.column > Formula::MAX_COLUMN || occupied?(target)
            @blocked_spills[reference] = area
            return store_value(reference, ErrorValue.new(code: :spill))
          end
          spill[target] = single_value(value)
        end
      end
      store_value(reference, single_value(result[0, 0]))
      return @values[reference] if spill.empty?

      clear_range_cache
      @spill_refs[reference] = spill.keys.to_set
      spill.each do |target, value|
        @cells.add(target)
        @spill_values[target] = value
        @spill_parents[target] = reference
        mark_stale(target) unless value.nil?
      end
      @values[reference]
    end

    # A formula that read this cell before the spill reached it has to run again.
    def mark_stale(reference)
      @dependents[reference].each { |owner| @stale << owner unless @pending.include?(owner) } if @dependents.key?(reference)
      @range_dependents.each_containing(reference) do |_area, owners|
        owners.each { |owner| @stale << owner unless @pending.include?(owner) }
      end
    end

    def clear_spill(reference)
      @blocked_spills.delete(reference)
      refs = @spill_refs.delete(reference) or return
      clear_range_cache
      refs.each do |spill_ref|
        @spill_values.delete(spill_ref)
        @spill_parents.delete(spill_ref)
        @cells.delete(spill_ref) unless @inputs.key?(spill_ref)
      end
    end

    def occupied?(reference)
      @inputs.key?(reference) || @spill_parents.key?(reference) || !source_value(reference).nil?
    end

    def store_value(reference, value)
      @values[reference] = value
    end

    def value_without_recalculation(reference)
      return @spill_values[reference] if @spill_values.key?(reference)
      return @values[reference] if @values.key?(reference)

      source_value(reference)
    end

    def iterate_cycle(cycle)
      cycle.each { |reference| @values[reference] = 0 if @values[reference].nil? || @values[reference].is_a?(ErrorValue) }
      converged = false
      @max_iterations.times do
        previous = cycle.to_h { |reference| [reference, @values[reference]] }
        cycle.each do |reference|
          clear_range_cache
          clear_spill(reference)
          store_result(reference, evaluate_formula(reference))
        end
        converged = cycle.all? do |reference|
          old = previous[reference]; current = @values[reference]
          old.is_a?(Numeric) && current.is_a?(Numeric) ? (old - current).abs <= @epsilon : old == current
        end
        break if converged
      end
      cycle.each { |reference| store_value(reference, ErrorValue.new(code: :cycle)) } unless converged
      clear_range_cache
    end

    def adjust_cells(type, sheet, at, count)
      operation = Adjustment.new(type: type, sheet: sheet, at: at, count: count)
      formulas = @formulas
      inputs = @inputs
      @inputs = {}
      @formulas = {}
      @formula_text = {}
      @values = {}
      @cells = CellIndex.new
      @formula_cells = CellIndex.new
      inputs.each do |reference, input|
        moved_reference = move_cell(reference, operation)
        next unless moved_reference

        @inputs[moved_reference] = input
        @cells.add(moved_reference)
        if formulas.key?(reference)
          ast = Formula.adjust(formulas.fetch(reference), operation)
          @formulas[moved_reference] = ast
          @formula_cells.add(moved_reference)
          @formula_text[moved_reference] = Formula.render(ast, origin: moved_reference)
        else
          @values[moved_reference] = input
        end
      end
      @names = @names.transform_values { |target| adjust_name(target, operation) }
      @previous_values = {}
      @spill_values.clear
      @spill_refs.clear
      @spill_parents.clear
      @blocked_spills.clear
      @cycles.clear
      rebuild_formula_graph
      clear_dirty
      @dirty.merge(@inputs.keys)
      self
    end

    def adjust_name(target, operation)
      return Formula.render(Formula.adjust(Formula.parse(target), operation)) if target.is_a?(String)

      node = case target
             when Reference then Node.new(type: :reference, value: target)
             when Area
               corners = [[target.top, target.left], [target.bottom, target.right]].map do |row, column|
                 Node.new(type: :reference, value: Reference.new(sheet: target.sheet, row: row, column: column))
               end
               Node.new(type: :range, children: corners)
             else return target
             end
      adjusted = Formula.adjust(node, operation)
      adjusted.type == :error ? adjusted.value : Formula.references(adjusted).first
    end

    def rebuild_formula_graph
      @named_formulas.clear
      @precedents.clear
      @dependents.clear
      @range_dependents.clear
      @dynamic_formulas.clear
      @volatile_formulas.clear
      @formulas.each { |reference, ast| add_formula_edges(reference, ast) }
    end

    def move_cell(reference, operation)
      return reference unless operation.sheet.nil? || reference.sheet == operation.sheet

      axis = operation.type.to_s.end_with?("rows") ? :row : :column
      coordinate = reference.public_send(axis)
      if operation.type.to_s.start_with?("insert")
        coordinate += operation.count if coordinate >= operation.at
      elsif coordinate >= operation.at && coordinate < operation.at + operation.count
        return nil
      elsif coordinate >= operation.at + operation.count
        coordinate -= operation.count
      end
      reference.with(axis => coordinate)
    end

    def normalize_name(name) = name.to_s.downcase

    def dynamic_reference?(ast, origin)
      found = false
      Formula.visit(ast) do |node|
        found ||= node.type == :span
        next unless node.type == :call

        found ||= indexes_itself?(node, origin) || node.value == "OFFSET" || (node.value == "INDIRECT" && node.children.first&.type != :literal)
      end
      found
    end

    def calls_any?(ast, names)
      found = false
      Formula.visit(ast) { |node| found ||= node.type == :call && names.include?(node.value) }
      found
    end

    def volatile_formula?(ast)
      found = false
      Formula.visit(ast) do |node|
        next unless node.type == :call

        entry = @functions[node.value]
        found ||= entry&.volatile
      end
      found
    end

    def dynamic_precedents(ast, origin)
      references = []
      positions = []
      Formula.visit(ast) do |node|
        next unless node.type == :call

        positions.concat(node.children) if POSITION_FUNCTIONS.include?(node.value)
        next if positions.any? { |position| position.equal?(node) }

        if node.value == "INDIRECT" && node.children.first&.type == :literal && node.children.first.value.is_a?(String)
          begin
            references.concat(Formula.references(Formula.parse("=#{node.children.first.value}", origin: origin)))
          rescue ParseError
            nil
          end
        elsif node.value == "OFFSET" && node.children.first
          next if node.children.length < 3

          base_node = node.children.first
          base = if base_node.type == :reference
                   base_node.value
                 elsif base_node.type == :range
                   first, last = base_node.children.map(&:value)
                   Area.new(sheet: first.sheet || last.sheet || origin.sheet,
                            top: first.row, left: first.column, bottom: last.row, right: last.column)
                 end
          next unless base
          next unless node.children[1..2].all? { |arg| arg&.type == :literal && arg.value.is_a?(Numeric) }

          row_delta, column_delta = node.children[1..2].map { |arg| arg.value.to_i }
          top = (base.is_a?(Area) ? base.top : base.row) + row_delta
          left = (base.is_a?(Area) ? base.left : base.column) + column_delta
          height = node.children[3]&.value || (base.is_a?(Area) ? base.bottom - base.top + 1 : 1)
          width = node.children[4]&.value || (base.is_a?(Area) ? base.right - base.left + 1 : 1)
          if [height, width].all? { |size| size.is_a?(Numeric) && size.positive? }
            references << if height == 1 && width == 1
                            Reference.new(sheet: base.is_a?(Area) ? base.sheet : (base.sheet || origin.sheet), row: top, column: left)
                          else
                            Area.new(sheet: base.is_a?(Area) ? base.sheet : (base.sheet || origin.sheet), top: top, left: left,
                                     bottom: top + height.to_i - 1, right: left + width.to_i - 1)
                          end
          end
        end
      end
      references
    end

    # A name for a plain range is that range, so that it can be passed on as a reference.
    def name_target(formula)
      raise ArgumentError, "a name needs a reference, an area, or a formula" unless formula.start_with?("=")

      ast = Formula.parse(formula)
      %i[reference qualified_reference range].include?(ast.type) ? plain_target(Formula.references(ast).first) : formula
    end

    def plain_target(target) = target.is_a?(Reference) ? plain(target) : target

    # References without a sheet belong to the sheet of the cell that uses the name.
    def named_formula(name, origin)
      @named_formulas[[name, origin.sheet]] ||=
        Formula.parse(@names.fetch(name), origin: Reference.new(sheet: origin.sheet, row: 1, column: 1))
    end

    def with_named_formulas(ast, origin)
      return [ast] unless @names.any? { |_, target| target.is_a?(String) }

      found = {}
      nodes = [ast]
      nodes.each do |node|
        names = Formula.free_names(node)
        Formula.visit(node) { |child| names << child.value if child.type == :call && !@functions[child.value] }
        names.each do |name|
          name = normalize_name(name)
          next if found.key?(name) || !@names[name].is_a?(String)

          found[name] = true
          nodes << named_formula(name, origin)
        end
      end
    end

    def name_precedents(ast, origin)
      return [] if @names.empty?

      references = []
      Formula.free_names(ast).each do |name|
        area = @names[normalize_name(name)]
        case area
        when Reference
          references << (area.sheet.nil? ? area.with(sheet: origin.sheet) : area)
        when Area
          references << (area.sheet.nil? ? area.with(sheet: origin.sheet) : area)
        end
      end
      references
    end

    def sort_references(references)
      references.group_by { |reference| reference.sheet.to_s }.sort_by(&:first).flat_map do |_sheet, group|
        group.sort_by { |reference| reference.row * (Formula::MAX_COLUMN + 1) + reference.column }
      end
    end
  end
end
