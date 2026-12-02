# Blank-correct OD

Subtracts a blank from every read and clips the result at zero (negative
OD is not allowed). The original `od` is kept. Two ways to define the
blank:

## Usage

``` r
blank_correct(
  data,
  blank = NULL,
  n_reads = 5,
  od = "od",
  smooth = FALSE,
  window = 5,
  .by = NULL
)
```

## Arguments

- data:

  Tidy data frame from one of the readers.

- blank:

  Which wells are blanks. One of:

  - `NULL` (default): no blank wells; use each well's initial reads.

  - A logical expression on the columns of `data`, such as
    `well %in% c("A01", "B01")`. Rows where it is `TRUE` are blank
    reads. It is evaluated row by row, so the same wells act as blanks
    on every plate and in every group unless the expression says
    otherwise.

  - A data frame of blank wells with columns `plate_id` and `well` (or
    just `well` if `data` has no `plate_id`). It may also have grouping
    columns to give different blank wells per group; grouping columns it
    lacks mean the same wells are blanks in every group.

  - A character vector of well ids, when `data` has no `plate_id`
    column.

- n_reads:

  Number of initial reads averaged when `blank = NULL`.

- od:

  \<[`tidy-select`](https://dplyr.tidyverse.org/reference/dplyr_tidy_select.html)\>
  The OD column, as a bare name or a string. Use `all_of(var)` for a
  name stored in a variable.

- smooth:

  If `TRUE`, also add a rolling-mean-smoothed copy of the corrected OD
  with
  [`smooth_od()`](https://slhogle.github.io/plateReadeR/reference/smooth_od.md).
  Off by default.

- window:

  Window size for smoothing; see
  [`smooth_od()`](https://slhogle.github.io/plateReadeR/reference/smooth_od.md).

- .by:

  \<[`tidy-select`](https://dplyr.tidyverse.org/reference/dplyr_tidy_select.html)\>
  Optional columns to group by for this call only, as an alternative to
  [`dplyr::group_by()`](https://dplyr.tidyverse.org/reference/group_by.html).
  See the "Wells and groups" section.

## Value

`data` with added columns `blank_od` (the value subtracted at that row)
and `od_corrected` (`od - blank_od`, never below zero), plus
`od_corrected_rollmean` if `smooth = TRUE`. Existing columns of these
names are replaced.

## Details

- **Blank wells** (`blank` supplied): the blank is the OD of the blank
  well(s), matched by time point within the same plate. If a plate has
  several blank wells their ODs are averaged at each time point. Every
  well on a plate is corrected using the blank well(s) of that plate, so
  each plate in `data` needs at least one blank well. For grouped data
  the blank comes from the same plate in the same group. Times must line
  up between wells, which the readers ensure by snapping times (see
  [`snap_hours()`](https://slhogle.github.io/plateReadeR/reference/snap_hours.md)).

- **Initial reads** (`blank = NULL`): each well is corrected by the mean
  of its own first `n_reads` reads.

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
d <- read_bioscreen(f)
# each well minus the mean of its first 5 reads
blank_correct(d)
#> # A tibble: 4,000 × 8
#>    seconds  hours plate_id well  well_index    od blank_od od_corrected
#>      <dbl>  <dbl> <chr>    <chr>      <int> <dbl>    <dbl>        <dbl>
#>  1       0 0      Plate 1  001            1 0.072    0.072      0      
#>  2     300 0.0833 Plate 1  001            1 0.072    0.072      0      
#>  3     600 0.167  Plate 1  001            1 0.072    0.072      0      
#>  4     900 0.25   Plate 1  001            1 0.072    0.072      0      
#>  5    1200 0.333  Plate 1  001            1 0.072    0.072      0      
#>  6    1500 0.417  Plate 1  001            1 0.072    0.072      0      
#>  7    1800 0.5    Plate 1  001            1 0.072    0.072      0      
#>  8    2100 0.583  Plate 1  001            1 0.072    0.072      0      
#>  9    2400 0.667  Plate 1  001            1 0.072    0.072      0      
#> 10    2700 0.75   Plate 1  001            1 0.073    0.072      0.00100
#> # ℹ 3,990 more rows
# wells 001 and 002 on each plate are blanks
blank_correct(d, blank = well %in% c("001", "002"))
#> # A tibble: 4,000 × 8
#>    seconds  hours plate_id well  well_index    od blank_od od_corrected
#>      <dbl>  <dbl> <chr>    <chr>      <int> <dbl>    <dbl>        <dbl>
#>  1       0 0      Plate 1  001            1 0.072   0.0715     0.000500
#>  2     300 0.0833 Plate 1  001            1 0.072   0.0715     0.000500
#>  3     600 0.167  Plate 1  001            1 0.072   0.072      0       
#>  4     900 0.25   Plate 1  001            1 0.072   0.0715     0.000500
#>  5    1200 0.333  Plate 1  001            1 0.072   0.0715     0.000500
#>  6    1500 0.417  Plate 1  001            1 0.072   0.0715     0.000500
#>  7    1800 0.5    Plate 1  001            1 0.072   0.0715     0.000500
#>  8    2100 0.583  Plate 1  001            1 0.072   0.0715     0.000500
#>  9    2400 0.667  Plate 1  001            1 0.072   0.072      0       
#> 10    2700 0.75   Plate 1  001            1 0.073   0.0725     0.000500
#> # ℹ 3,990 more rows
# the same, with a table of blank wells
blanks <- data.frame(
  plate_id = rep(c("Plate 1", "Plate 2"), each = 2),
  well = c("001", "002", "001", "002")
)
blank_correct(d, blank = blanks)
#> # A tibble: 4,000 × 8
#>    seconds  hours plate_id well  well_index    od blank_od od_corrected
#>      <dbl>  <dbl> <chr>    <chr>      <int> <dbl>    <dbl>        <dbl>
#>  1       0 0      Plate 1  001            1 0.072   0.0715     0.000500
#>  2     300 0.0833 Plate 1  001            1 0.072   0.0715     0.000500
#>  3     600 0.167  Plate 1  001            1 0.072   0.072      0       
#>  4     900 0.25   Plate 1  001            1 0.072   0.0715     0.000500
#>  5    1200 0.333  Plate 1  001            1 0.072   0.0715     0.000500
#>  6    1500 0.417  Plate 1  001            1 0.072   0.0715     0.000500
#>  7    1800 0.5    Plate 1  001            1 0.072   0.0715     0.000500
#>  8    2100 0.583  Plate 1  001            1 0.072   0.0715     0.000500
#>  9    2400 0.667  Plate 1  001            1 0.072   0.072      0       
#> 10    2700 0.75   Plate 1  001            1 0.073   0.0725     0.000500
#> # ℹ 3,990 more rows

# two runs that reuse the same plate and well ids: group by run
runs <- dplyr::bind_rows(a = d, b = d, .id = "run")
runs |>
  dplyr::group_by(run) |>
  blank_correct(blank = well %in% c("001", "002")) |>
  smooth_od()
#> # A tibble: 8,000 × 10
#> # Groups:   run [2]
#>    run   seconds  hours plate_id well  well_index    od blank_od od_corrected
#>    <chr>   <dbl>  <dbl> <chr>    <chr>      <int> <dbl>    <dbl>        <dbl>
#>  1 a           0 0      Plate 1  001            1 0.072   0.0715     0.000500
#>  2 a         300 0.0833 Plate 1  001            1 0.072   0.0715     0.000500
#>  3 a         600 0.167  Plate 1  001            1 0.072   0.072      0       
#>  4 a         900 0.25   Plate 1  001            1 0.072   0.0715     0.000500
#>  5 a        1200 0.333  Plate 1  001            1 0.072   0.0715     0.000500
#>  6 a        1500 0.417  Plate 1  001            1 0.072   0.0715     0.000500
#>  7 a        1800 0.5    Plate 1  001            1 0.072   0.0715     0.000500
#>  8 a        2100 0.583  Plate 1  001            1 0.072   0.0715     0.000500
#>  9 a        2400 0.667  Plate 1  001            1 0.072   0.072      0       
#> 10 a        2700 0.75   Plate 1  001            1 0.073   0.0725     0.000500
#> # ℹ 7,990 more rows
#> # ℹ 1 more variable: od_corrected_rollmean <dbl>
# or for one call only
blank_correct(runs, .by = run)
#> # A tibble: 8,000 × 9
#>    run   seconds  hours plate_id well  well_index    od blank_od od_corrected
#>    <chr>   <dbl>  <dbl> <chr>    <chr>      <int> <dbl>    <dbl>        <dbl>
#>  1 a           0 0      Plate 1  001            1 0.072    0.072      0      
#>  2 a         300 0.0833 Plate 1  001            1 0.072    0.072      0      
#>  3 a         600 0.167  Plate 1  001            1 0.072    0.072      0      
#>  4 a         900 0.25   Plate 1  001            1 0.072    0.072      0      
#>  5 a        1200 0.333  Plate 1  001            1 0.072    0.072      0      
#>  6 a        1500 0.417  Plate 1  001            1 0.072    0.072      0      
#>  7 a        1800 0.5    Plate 1  001            1 0.072    0.072      0      
#>  8 a        2100 0.583  Plate 1  001            1 0.072    0.072      0      
#>  9 a        2400 0.667  Plate 1  001            1 0.072    0.072      0      
#> 10 a        2700 0.75   Plate 1  001            1 0.073    0.072      0.00100
#> # ℹ 7,990 more rows
```
