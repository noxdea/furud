# Changelog

## 0.2.3 - 2026-12-30

- Fix `RATE` returning `#NUM!` for payments without interest, such as `=RATE(10,-100,1000)`, which gives 0.
- Fix numbers such as `5.e2`, which lost their exponent on Ruby 3.3 and earlier.
- Show nothing for an empty section of a number format, so that `;;;` hides a cell and `0;-0;;@` hides zeros. They showed the value.
- Show fractions in formats such as `# #/#`, which showed the decimal number.
- Insert rows and columns when a formula refers to a range up to the last row or column, such as `A1:A1048576`. This raised `NoMethodError`.
- Quote the names of sheets that look like cells, such as `'Q1'!A1`, as Excel requires.
- Keep the parentheses in `@(A1:B2 B1:C2)`, which are needed for the same result.

## 0.2.2 - 2026-12-28

- Add `Engine#array_area`, the cells that the formula in a cell fills when it calculates with arrays. Files store these formulas in another way.

## 0.2.1 - 2026-12-28

- Accept formulas in `Engine#define_name`, so that a name can hold a calculation or a `LAMBDA` function to call as `=TAX(A1)`.
- Add 151 functions that were `#NAME?`:
  - distributions and their inverses, such as `NORM.DIST`, `T.INV.2T`, `CHISQ.DIST.RT`, `F.INV`, `BINOM.DIST`, and `POISSON.DIST`, with their older names such as `NORMSDIST` and `TINV`;
  - `LINEST`, `LOGEST`, `TREND`, `GROWTH`, `T.TEST`, `F.TEST`, `CHISQ.TEST`, `Z.TEST`, `COVARIANCE.S`, `SKEW`, `KURT`, `PERCENTRANK`, `TRIMMEAN`, and other statistics of samples;
  - `MMULT`, `MINVERSE`, `MDETERM`, and `MUNIT`;
  - `DEC2HEX` and the other conversions between bases, `BASE`, `DECIMAL`, `BITAND`, `ROMAN`, `ARABIC`, and `CONVERT`;
  - `ASC`, `JIS`, `LENB`, `YEN`, `REGEXTEST`, `REGEXEXTRACT`, and `REGEXREPLACE`;
  - `RANDARRAY`, `RRI`, `PDURATION`, `FVSCHEDULE`, `ISPMT`, `DOLLARDE`, and `DOLLARFR`.
- Add 65 more functions that were `#NAME?`:
  - `PRICE`, `YIELD`, `DURATION`, `COUPNUM`, `ACCRINT`, `DISC`, `ODDFPRICE`, `TBILLEQ`, and the other functions for bonds and securities;
  - `COMPLEX`, `IMSUM`, `IMEXP`, and the other functions for complex numbers;
  - `BESSELI`, `BESSELJ`, `BESSELK`, and `BESSELY`;
  - `VDB`, `AMORLINC`, `AMORDEGRC`, `ACOT`, `ACOTH`, `PERCENTOF`, `TRIMRANGE`, `ARRAYTOTEXT`, and `VALUETOTEXT`.
- Add `SHEET`, `SHEETS`, and `Engine#sheet_names=`, and the `address`, `row`, `col`, `contents`, and `type` of `CELL`.
- Accept a function at the end of a range, as in `=SUM(A1:INDEX(A:A,5))` or `=SUM(OFFSET(A1,1,0):A9)`. The formula did not parse.
- Take the position of what `INDIRECT`, `OFFSET`, and `INDEX` refer to in `ROW`, `ROWS`, `ISREF`, and similar functions. `=ROW(INDIRECT("A7"))` was `1`.
- Let `IF`, `IFS`, `SWITCH`, and `CHOOSE` give the reference that they pick, as in `=ROW(CHOOSE(2,A1,A3))` or `=SUM(A1:IF(B1,A3,A9))`. `SUM(IF(TRUE,A1))` now skips text and logicals in `A1`, as `SUM(A1)` does.
- Read a range for each position when `OFFSET` or `INDIRECT` gets an array, as in `=SUMPRODUCT(SUBTOTAL(9,OFFSET(A1,ROW(A1:A9)-1,0)))`. This was `#VALUE!`.
- Accept optional parameters in `LAMBDA`, as in `LAMBDA(x,[y],IF(ISOMITTED(y),x,x+y))`, and add `ISOMITTED`.
- Give `#VALUE!` instead of `1` in `ROW` and `COLUMN` of something that is not a reference.
- Do not stop the recalculation with `NoMethodError` when `COUNTBLANK` gets one cell from `OFFSET`, `INDEX`, or `INDIRECT`.
- Let a cell use its own position, as in `=ROW(A1)` or `=ROWS(A$1:A1)` in `A1`, and `INDEX` read another cell of its own column. Both were `#CYCLE!`.
- Map the functions that take a range over an array of criteria, keys, or positions, as in `=SUMPRODUCT(1/COUNTIF(A1:A9,A1:A9))`, `=SUM(LARGE(A1:A9,{1,2,3}))`, or `=VLOOKUP(A1,CHOOSE({1,2},C1:C9,B1:B9),2,FALSE)`. They were `#VALUE!` or `#N/A`.
- Use the default of an argument that is left out before another, as in `=SORT(A1:A9,,-1)`, and count one as zero in `COUNT`, `MAX`, `AND`, and similar functions.
- Accept ranges in `GCD`, `LCM`, and `MULTINOMIAL`.
- Accept `A1#`, `@A1:A9`, and the intersection `A1:C3 B2:D4` and union `(A1:A3,C1)` of references. They did not parse. An empty intersection is the new error `#NULL!`.
- Format fractions, such as `# ?/?` and `# ?/8`.
- Accept the name of a function in place of a `LAMBDA`, as in `=BYROW(A1:C9,SUM)`.
- Index a range that several formulas search. 4,000 `COUNTIF`, `SUMIFS`, `VLOOKUP`, or `MATCH` formulas over 4,000 rows take about a tenth of the time or less.
- Read a range that grows from row to row, such as `=SUM(A$1:A9)`, only once, and keep the results of a range that several formulas summarize. 4,000 running totals take 0.2 instead of 11 seconds, and an edit above them 0.01 instead of 1.2 seconds.
- Give an error to every formula that reads a loop which iteration did not settle. Some read its last number.
- Give `#REF!` instead of raising `NoMethodError` when the range of a `COUNTBLANK` is deleted.
- Give a result instead of `#VALUE!` in most searches of a range that holds text with a broken encoding.
- Let a function call itself, up to 200 nested calls, instead of returning `#NUM!` at the first one.
- Load formulas in about 40% less time.
- Take the end of a range such as `Sheet2!R1C1:R2C2` from the sheet of its start.

## 0.2.0 - 2026-12-24

Results that change:

- `MATCH`, `VLOOKUP`, and `HLOOKUP` now default to an approximate match when the match argument is omitted, as Excel does. Pass `0` or `FALSE` to require an exact match.
- `^` is left-associative and unary minus binds tighter than it, so `2^3^2` is 64 and `-2^2` is 4.
- Comparisons no longer equate a number with its text (`1="1"` is `FALSE`), and order numbers before text before logicals.
- Aggregates ignore text and logicals that come from a range, while direct arguments are still converted.

Added:

- Whole-column and whole-row references such as `A:C`, `$1:3`, and `Sheet!A:A`.
- `LET` and `LAMBDA`, with `MAP`, `REDUCE`, `SCAN`, `BYROW`, `BYCOL`, and `MAKEARRAY`. A function can be called where it is written, as in `=LAMBDA(x,x*2)(3)`, or through its `LET` name.
- 22 functions that workbooks use and that were `#NAME?`: `TEXTSPLIT`, `CHOOSECOLS`, `CHOOSEROWS`, `TOCOL`, `TOROW`, `WRAPCOLS`, `WRAPROWS`, `EXPAND`, `AGGREGATE`, `FREQUENCY`, `FORECAST`, `FORECAST.LINEAR`, `RSQ`, `NETWORKDAYS.INTL`, `WORKDAY.INTL`, `XNPV`, `XIRR`, `CUMIPMT`, `CUMPRINC`, `NUMBERVALUE`, `FIXED`, and `DOLLAR`.
- 33 functions: `SUMPRODUCT`, `MAXIFS`, `MINIFS`, `RANK`, `RANK.EQ`, `RANK.AVG`, `PERCENTILE`, `PERCENTILE.INC`, `PERCENTILE.EXC`, `QUARTILE`, `QUARTILE.INC`, `QUARTILE.EXC`, `GEOMEAN`, `CORREL`, `SLOPE`, `INTERCEPT`, `STDEV`, `STDEVP`, `VAR`, `VARP`, `MODE`, `TEXTBEFORE`, `TEXTAFTER`, `T`, `DATEDIF`, `XMATCH`, `SORTBY`, `TAKE`, `DROP`, `VSTACK`, `HSTACK`, `IPMT`, and `PPMT`.
- Approximate, wildcard, and last-to-first matching in `XLOOKUP`.
- Single-value functions applied to each element of an array, as in `SUMPRODUCT(--ISNUMBER(SEARCH("a",A1:A9)))`.
- Scientific notation, thousands scaling, elapsed time, AM/PM, fractional seconds, digit masks such as `000-0000`, and bracketed currency symbols in number formats.

Fixed:

- References with `$` markers now read their cell and recalculate when it changes.
- Ranges over a Hash source, as in the README quick start, no longer read as empty.
- Formulas that read spilled cells, a blocked spill whose cells become free, and dynamic `INDIRECT` or `OFFSET` targets are recalculated.
- `INDIRECT` formulas that read a volatile cell such as `TODAY()` are refreshed with it.
- A loop through `INDIRECT` or `OFFSET` gives the same result in incremental and full recalculation, whatever order the cells were set in.
- A formula that reads the cells its own previous array filled no longer becomes `#CYCLE!`, and a loop through a spill is checked again after every edit instead of staying `#CYCLE!`.
- `SUBTOTAL` accepts its function number from a cell.
- Dependency chains of any length are evaluated; a chain of thousands of formulas used to raise `SystemStackError`.
- Inserting or deleting rows and columns moves defined names, and a range whose first rows are deleted no longer loses rows below the deletion.
- Translating `Source!A1:B2` keeps both ends on `Source`.
- Integers with a leading zero are decimal, and names such as `tax2024rate` are no longer read as cells.
- Powers, repeated text, day counts, and depreciation periods are bounded instead of running without limit.
- Many function results that differed from Excel, mainly in rounding, criteria, text positions, dates, and finance. See `spec/compatibility_spec.rb` for the cases.

Performance:

- Formulas over ranges recalculate through an index of populated cells, and formulas that share a range read it once.

## 0.1.0 - 2026-09-23

- Initial release.
