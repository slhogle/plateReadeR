# Smooth growth curves with a centered rolling mean

Smooths each well's curve with a centered rolling mean, which reduces
the jaggedness of the curves. Each smoothed point is the mean of the
focal read and the `(window - 1) / 2` reads on either side. Near the
start and end of a curve, where fewer reads are available, the mean uses
the reads that exist. Reads are taken in time order within each well,
whatever the row order.

## Usage

``` r
smooth_od(data, od = NULL, window = 5, .by = NULL)
```

## Arguments

- data:

  Tidy data frame from one of the readers.

- od:

  \<[`tidy-select`](https://dplyr.tidyverse.org/reference/dplyr_tidy_select.html)\>
  The OD column to smooth, as a bare name or a string. Use `all_of(var)`
  for a name stored in a variable. Defaults to `od_corrected` if
  present, otherwise `od`.

- window:

  Number of reads in the rolling mean. Must be odd; the default of 5 is
  the focal read plus two on each side.

- .by:

  \<[`tidy-select`](https://dplyr.tidyverse.org/reference/dplyr_tidy_select.html)\>
  Optional columns to group by for this call only, as an alternative to
  [`dplyr::group_by()`](https://dplyr.tidyverse.org/reference/group_by.html).
  See the "Wells and groups" section.

## Value

`data` with an added column named after `od` with `_rollmean` appended
(for example `od_rollmean` or `od_corrected_rollmean`).

## Details

Smoothing is not applied by default anywhere in the package. Methods
that infer growth rates can struggle when reads are very dense, so
smoothing is often used together with thinning to a coarser interval.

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
smooth_od(d)
#> # A tibble: 4,000 × 7
#>    seconds  hours plate_id well  well_index    od od_rollmean
#>      <dbl>  <dbl> <chr>    <chr>      <int> <dbl>       <dbl>
#>  1       0 0      Plate 1  001            1 0.072      0.072 
#>  2     300 0.0833 Plate 1  001            1 0.072      0.072 
#>  3     600 0.167  Plate 1  001            1 0.072      0.072 
#>  4     900 0.25   Plate 1  001            1 0.072      0.072 
#>  5    1200 0.333  Plate 1  001            1 0.072      0.072 
#>  6    1500 0.417  Plate 1  001            1 0.072      0.072 
#>  7    1800 0.5    Plate 1  001            1 0.072      0.072 
#>  8    2100 0.583  Plate 1  001            1 0.072      0.0722
#>  9    2400 0.667  Plate 1  001            1 0.072      0.0724
#> 10    2700 0.75   Plate 1  001            1 0.073      0.0726
#> # ℹ 3,990 more rows
smooth_od(d, od = od, window = 3)
#> # A tibble: 4,000 × 7
#>    seconds  hours plate_id well  well_index    od od_rollmean
#>      <dbl>  <dbl> <chr>    <chr>      <int> <dbl>       <dbl>
#>  1       0 0      Plate 1  001            1 0.072      0.072 
#>  2     300 0.0833 Plate 1  001            1 0.072      0.072 
#>  3     600 0.167  Plate 1  001            1 0.072      0.072 
#>  4     900 0.25   Plate 1  001            1 0.072      0.072 
#>  5    1200 0.333  Plate 1  001            1 0.072      0.072 
#>  6    1500 0.417  Plate 1  001            1 0.072      0.072 
#>  7    1800 0.5    Plate 1  001            1 0.072      0.072 
#>  8    2100 0.583  Plate 1  001            1 0.072      0.072 
#>  9    2400 0.667  Plate 1  001            1 0.072      0.0723
#> 10    2700 0.75   Plate 1  001            1 0.073      0.0727
#> # ℹ 3,990 more rows
```
