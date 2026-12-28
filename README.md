<h1 align="center">Furud</h1>

<p align="center">
  <strong>A dependency-free Ruby spreadsheet formula and recalculation engine</strong>
</p>

<p align="center">
  <a href="https://rubygems.org/gems/furud"><img src="https://img.shields.io/gem/v/furud.svg?colorB=319e8c" alt="Gem version"></a>
  <a href="https://github.com/noxdea/furud/actions/workflows/main.yml"><img src="https://github.com/noxdea/furud/actions/workflows/main.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/ruby-%3E%3D%203.2-CC342D.svg" alt="Ruby 3.2 or newer">
  <a href="LICENSE.txt"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT License"></a>
</p>

Furud parses and evaluates spreadsheet formulas without owning cell storage or a UI. It maintains cell dependencies, recalculates only affected formulas, reports cycles, translates A1/R1C1 references, spills array results, and formats numbers and dates. Runtime code uses Ruby's standard library only.

## Install

```ruby
gem "furud"
```

Furud requires Ruby 3.2 or newer.

## Quick start

```ruby
require "furud"

source = {
  ["Sales", 1, 1] => 12,
  ["Sales", 2, 1] => 30
}
engine = Furud::Engine.new(source)
total = Furud::Reference.new(sheet: "Sales", row: 1, column: 2)

engine.set(total, "=SUM(A1:A2)")
engine.value(total) # => 42
engine.formula(total) # => "=SUM(A1:A2)"
```

Rows and columns are one-based. A source is any object with `value_at(reference)` and optionally `each_in(area) { |reference, value| }`; a storage library can therefore provide sparse range iteration without becoming a Furud dependency. A plain Hash keyed by `[sheet, row, column]` or `Reference` also works.

`set` accepts a formula string beginning with `=` or a raw Ruby value. `value` recalculates pending work before returning a value. `recalculate` returns cells whose values changed; `dirty`, `precedents`, and `dependents` expose pending work and dependency traces. `array_area` returns the `Area` that a formula fills when it calculates with arrays, such as `=SORT(A1:A9)` or `=SUM(A1:A9*2)`, and `nil` for other cells. `clear` removes a cell. `define_name` accepts a `Reference` or `Area`.

## Formulas and references

```ruby
origin = Furud::Reference.new(sheet: "Sales", row: 5, column: 2)
ast = Furud::Formula.parse("=SUM('Annual Plan'!$A$1:B2)+R[1]C[-1]", origin: origin)
Furud::Formula.render(ast, origin: origin) # => "=SUM('Annual Plan'!$A$1:B2)+A6"
Furud::Formula.references(ast) # => [an Area, a Reference]

copied = Furud::Formula.translate(ast, from: origin, to: Furud::Reference.new(sheet: "Sales", row: 5, column: 3))
adjusted = Furud::Formula.adjust(ast, type: :insert_rows, sheet: "Sales", at: 2, count: 1)
```

The parser supports A1 and R1C1 cell references, absolute and relative markers, quoted sheet names, cell ranges, whole columns and rows such as `A:C` and `1:3`, named ranges, arrays, Excel-style operator precedence, comparison and concatenation operators, errors, unary signs, percentages, and function calls. Two references with a space between them give the cells they share, `(A1:A3,C1)` joins references for functions such as `SUM`, `LARGE`, and `RANK`, `A1#` is the array that the formula in `A1` spills, and `@A1:A9` takes the cell in the row or column of the formula. Unqualified references resolve against the formula's origin sheet. Parse failures raise `Furud::ParseError`; they are not silently evaluated as partial formulas.

`Engine#insert_rows`, `#delete_rows`, `#insert_columns`, and `#delete_columns` adjust formulas and defined names and move cells stored by the engine. The host remains responsible for applying the same structural edit to its own source storage.

## Calculation and functions

The default registry contains 473 functions across arithmetic, statistics and probability distributions, regression, matrices, logic, text and regular expressions, dates, lookup/information, number bases and units, complex numbers, Bessel functions, bonds and other securities, and finance. It is extensible:

```ruby
functions = Furud::Functions.standard
functions.register("DOUBLE", arity: 1) { |number| number * 2 }
engine = Furud::Engine.new(source, functions: functions)
```

The function count describes registered names, not complete Excel compatibility. The covered standard-function cases have explicit expected values, but this is not a claim of full Excel parity. `XLOOKUP` and `XMATCH` support exact, next-smaller, next-larger, and wildcard matching, searching from either end; their binary search modes scan the array and give the same result as Excel on sorted data. As in Excel, `MATCH`, `VLOOKUP`, and `HLOOKUP` match approximately unless told otherwise, so pass `0` or `FALSE` for an exact match on unsorted data. `VLOOKUP` and `HLOOKUP` still return an exact match first when one exists. `INDIRECT` resolves A1 references in `Engine` formulas, but not R1C1 references. `INDIRECT`, `OFFSET`, `INDEX`, and `XLOOKUP` give a reference where one is needed, as in `=ROW(INDIRECT("1:9"))` or `=SUM(A1:INDEX(A:A,5))`; `IF`, `IFS`, `SWITCH`, and `CHOOSE` do so when they pick one, and other functions give values there. `OFFSET` also requires `Engine` formula context. `ISFORMULA` requires `Engine` reference context; calling it directly through the function registry returns `false`. `CELL` knows `address`, `row`, `col`, `contents`, and `type`; the rest, such as `format` and `filename`, is `#VALUE!` because the engine has no formats or files. `SHEET` and `SHEETS` are `#N/A` until the host lists its sheets with `engine.sheet_names = ["Sales", "Costs"]`, after which `INDIRECT` to any other sheet is `#REF!`. `SUBTOTAL` and `AGGREGATE` do not know which rows are hidden, so they include them all. Financial solvers use bounded numeric iteration, so difficult or multiple-root cases may not converge to Excel's chosen result; formula coercion and advanced statistical/date edge cases are also not exhaustive.

Formula errors are values: `#DIV/0!`, `#VALUE!`, `#REF!`, `#NAME?`, `#N/A`, `#NUM!`, `#CYCLE!`, `#CALC!`, `#NULL!` for references that share no cell, and `#SPILL!` for occupied array spill areas. Errors propagate through calculations; `IF`, `IFERROR`, `IFNA`, and `FILTER` handle only the errors relevant to their selected result. A formula is `#CYCLE!` when its written references form a loop, or when following the cells it reads, from left to right, leads back to it through `INDIRECT` or `OFFSET`. `iterative: true` enables bounded fixed-point evaluation for circular formulas.

Array constants and dynamic-array functions such as `SEQUENCE`, `TRANSPOSE`, and `UNIQUE` return a top-left value and spill into adjacent empty cells. Furud never overwrites non-empty cells; a blocked spill returns `#SPILL!`.

Array support is a subset: rectangular constants, operators and single-value functions applied to each element, and the array functions `SEQUENCE`, `SORT`, `SORTBY`, `TRANSPOSE`, `UNIQUE`, `FILTER`, `TAKE`, `DROP`, `HSTACK`, `VSTACK`, `CHOOSECOLS`, `CHOOSEROWS`, `TOCOL`, `TOROW`, `WRAPCOLS`, `WRAPROWS`, `EXPAND`, `TRIMRANGE`, `TEXTSPLIT`, `FREQUENCY`, `MMULT`, `MINVERSE`, `MUNIT`, `LINEST`, `LOGEST`, `TREND`, `GROWTH`, `MODE.MULT`, `RANDARRAY`, and `REGEXEXTRACT` are supported. One array holds at most 1,000,000 cells; larger results are `#NUM!`. A whole column or row is read up to the last populated cell of its sheet, which needs a source that is a Hash or implements `each_in`; without either it is `#NUM!`. `FILTER` accepts row or column masks and an optional empty-result fallback. `UNIQUE` compares rows by default or columns with `by_col`, and `exactly_once` keeps only rows or columns that occur once; its mode arguments accept logical values or `0`/`1`, and an empty result is `#CALC!`. Full spreadsheet dynamic-array semantics are not.

`LET` names a value inside one formula, and `LAMBDA` makes a function that can be called in place, through a `LET` name, or by `MAP`, `REDUCE`, `SCAN`, `BYROW`, `BYCOL`, and `MAKEARRAY`:

```ruby
engine.set(total, "=LET(net,A1:A2,rate,0.1,SUM(MAP(net,LAMBDA(n,ROUND(n*(1+rate),0)))))")
engine.value(total) # => 46
```

A parameter in brackets is optional, and `ISOMITTED` tells whether the call left it out, as in `LAMBDA(price,[rate],IF(ISOMITTED(rate),price,price*rate))`.

These functions also accept the name of a registered function, as in `=BYROW(A1:C9,SUM)`.

A defined name can hold a formula or a function, which may call itself:

```ruby
engine.define_name("discount", "=LAMBDA(price,price*(1-$D$1))")
engine.define_name("factorial", "=LAMBDA(n,IF(n<2,1,n*FACTORIAL(n-1)))")
engine.set(total, "=DISCOUNT(A1)+FACTORIAL(3)")
```

References in such a name do not move with the cell that uses it, and one without a sheet name points at that cell's sheet. The names of registered functions take precedence.

A formula is `#NUM!` when more than 200 function calls nest, or fewer if it runs out of stack, and when its functions go through more than 10,000,000 calls and array cells. Optional parameters (`[name]`) are not supported.

## Number formats

```ruby
spec = Furud::Format.parse("#,##0.00;[Red](#,##0.00)")
Furud::Format.apply(-1234.5, spec) # => ["(1,234.50)", { section: 1, color: :red }]
Furud::Format.apply(Date.new(2026, 9, 23), Furud::Format.parse("yyyy/mm/dd"))
# => ["2026/09/23", { section: 0 }]

Furud::Format.infer("12,5", locale: :de) # => [12.5, "0.00"]
```

Common numeric/date tokens, including scientific notation, thousands scaling, elapsed time such as `[h]:mm`, AM/PM, and currency symbols such as `[$€-407]`, up to four sections, positive/negative/zero/text selection, simple numeric conditions, named colors, decimal/grouping locale marks, percentages, and quoted literals are supported. This is a formatting engine for spreadsheet display, not an XLSX compatibility layer; unsupported Excel format directives are preserved as literal text where possible.

## Development

```sh
bundle install
bundle exec rake
bundle exec rbs -I sig validate
bundle exec rake bench
```

`BUDGET=1 bundle exec rake bench` checks the 100,000-formula workload against the 10 ms incremental and 3 second full-recalculation budgets. See [architecture decisions](docs/adr/README.md).
