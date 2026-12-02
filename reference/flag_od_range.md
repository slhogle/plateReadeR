# Flag wells with saturated or negative OD

Adds two well-level logical columns. Every row of a well carries the
same value, so wells can be filtered directly.

## Usage

``` r
flag_od_range(data, saturation, od = "od", .by = NULL)
```

## Arguments

- data:

  Tidy data frame from one of the readers.

- saturation:

  OD at or above which a read counts as saturated.

- od:

  \<[`tidy-select`](https://dplyr.tidyverse.org/reference/dplyr_tidy_select.html)\>
  The OD column, as a bare name or a string. Use `all_of(var)` for a
  name stored in a variable.

- .by:

  \<[`tidy-select`](https://dplyr.tidyverse.org/reference/dplyr_tidy_select.html)\>
  Optional columns to group by for this call only, as an alternative to
  [`dplyr::group_by()`](https://dplyr.tidyverse.org/reference/group_by.html).
  See the "Wells and groups" section.

## Value

`data` with added logical columns `flag_saturated` (any read at or above
`saturation`) and `flag_negative` (any read below zero).

## Details

Saturation depends on the instrument, plate and wavelength, so there is
no default threshold: supply one that suits your reader. Negative OD is
checked on the values as read, so run this before
[`blank_correct()`](https://slhogle.github.io/plateReadeR/reference/blank_correct.md),
which clips negatives to zero.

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
d <- flag_od_range(read_bioscreen(f), saturation = 2)
dplyr::distinct(d, plate_id, well, flag_saturated, flag_negative)
#> # A tibble: 200 × 4
#>    plate_id well  flag_saturated flag_negative
#>    <chr>    <chr> <lgl>          <lgl>        
#>  1 Plate 1  001   FALSE          FALSE        
#>  2 Plate 1  002   FALSE          FALSE        
#>  3 Plate 1  003   FALSE          FALSE        
#>  4 Plate 1  004   FALSE          FALSE        
#>  5 Plate 1  005   FALSE          FALSE        
#>  6 Plate 1  006   FALSE          FALSE        
#>  7 Plate 1  007   FALSE          FALSE        
#>  8 Plate 1  008   FALSE          FALSE        
#>  9 Plate 1  009   FALSE          FALSE        
#> 10 Plate 1  010   FALSE          FALSE        
#> # ℹ 190 more rows
```
