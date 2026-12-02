# Flag wells whose blank-corrected signal never rises

A well is flagged when its blank-corrected OD never climbs more than
`min_rise` above its starting level, where the starting level is the
mean of its first `n_reads` reads. Wells with a flat curve (for example
wells with no inoculum) are flagged. The threshold is a judgement call
that depends on your instrument noise and culture density, so check it
against known growing and non-growing wells.

## Usage

``` r
flag_no_growth(
  data,
  min_rise = 0.05,
  n_reads = 5,
  od = "od_corrected",
  .by = NULL
)
```

## Arguments

- data:

  Data frame with blank-corrected OD, from
  [`blank_correct()`](https://slhogle.github.io/plateReadeR/reference/blank_correct.md).

- min_rise:

  Smallest rise in OD (maximum minus starting level) for a well to count
  as growing.

- n_reads:

  Number of initial reads averaged to get the starting level.

- od:

  \<[`tidy-select`](https://dplyr.tidyverse.org/reference/dplyr_tidy_select.html)\>
  The blank-corrected OD column, as a bare name or a string. Use
  `all_of(var)` for a name stored in a variable.

- .by:

  \<[`tidy-select`](https://dplyr.tidyverse.org/reference/dplyr_tidy_select.html)\>
  Optional columns to group by for this call only, as an alternative to
  [`dplyr::group_by()`](https://dplyr.tidyverse.org/reference/group_by.html).
  See the "Wells and groups" section.

## Value

`data` with added well-level logical column `flag_no_growth`. It is `NA`
for wells with no readings (for example unused wells).

## Wells and groups

A well is identified by `plate_id` and `well` (or `well` alone if there
is no `plate_id` column). If `data` is grouped with
[`dplyr::group_by()`](https://dplyr.tidyverse.org/reference/group_by.html),
or `.by` is given, those columns are added to that key, so each well is
handled separately within each group. Use this when `data` stacks
several runs or files: plate and well ids repeat between runs, so group
by the columns that tell the runs apart (for example
`group_by(substrate, run)` or `.by = c(substrate, run)`).

As in dplyr, grouped input gives grouped output, while `.by` applies to
the one call and returns ungrouped data. `.by` can't be used on data
that is already grouped. The class of `data` (data frame or tibble) is
kept.

A warning is given if a well has more than one read at the same time
point, which usually means runs have been stacked without grouping.

## Examples

``` r
f <- system.file("extdata", "bioscreen_example.txt", package = "plateReadeR")
d <- read_bioscreen(f) |>
  blank_correct() |>
  flag_no_growth()
dplyr::distinct(d, plate_id, well, flag_no_growth)
#> # A tibble: 200 × 3
#>    plate_id well  flag_no_growth
#>    <chr>    <chr> <lgl>         
#>  1 Plate 1  001   TRUE          
#>  2 Plate 1  002   TRUE          
#>  3 Plate 1  003   TRUE          
#>  4 Plate 1  004   TRUE          
#>  5 Plate 1  005   TRUE          
#>  6 Plate 1  006   TRUE          
#>  7 Plate 1  007   TRUE          
#>  8 Plate 1  008   TRUE          
#>  9 Plate 1  009   TRUE          
#> 10 Plate 1  010   TRUE          
#> # ℹ 190 more rows
```
