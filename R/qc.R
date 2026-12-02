# Quality control helpers. These work on the tidy output of any reader: a data
# frame with `seconds`, `well`, an OD column and (optionally) `plate_id`. A well
# is identified by the dplyr grouping (or `.by`) columns plus `plate_id` (if
# present) and `well`; see qc_setup().

#' Flag wells with saturated or negative OD
#'
#' Adds two well-level logical columns. Every row of a well carries the same
#' value, so wells can be filtered directly.
#'
#' Saturation depends on the instrument, plate and wavelength, so there is no
#' default threshold: supply one that suits your reader. Negative OD is
#' checked on the values as read, so run this before [blank_correct()], which
#' clips negatives to zero.
#'
#' @param data Tidy data frame from one of the readers.
#' @param saturation OD at or above which a read counts as saturated.
#' @param od <[`tidy-select`][dplyr::dplyr_tidy_select]> The OD column, as a
#'   bare name or a string. Use `all_of(var)` for a
#'   name stored in a variable.
#' @param .by <[`tidy-select`][dplyr::dplyr_tidy_select]> Optional columns to
#'   group by for this call only, as an alternative to [dplyr::group_by()]. See
#'   the "Wells and groups" section.
#'
#' @inheritSection smooth_od Wells and groups
#' @return `data` with added logical columns `flag_saturated` (any read at or
#'   above `saturation`) and `flag_negative` (any read below zero).
#' @export
#' @examples
#' f <- system.file("extdata", "bioscreen_example.txt", package = "plateReadeR")
#' d <- flag_od_range(read_bioscreen(f), saturation = 2)
#' dplyr::distinct(d, plate_id, well, flag_saturated, flag_negative)
flag_od_range <- function(data, saturation, od = "od", .by = NULL) {
  qc <- qc_setup(data, rlang::enquo(od), rlang::enquo(.by))
  check_number(saturation, "saturation")
  out <- dplyr::mutate(
    dplyr::ungroup(data),
    flag_saturated = any(.data[[qc$od]] >= .env$saturation, na.rm = TRUE),
    flag_negative = any(.data[[qc$od]] < 0, na.rm = TRUE),
    .by = dplyr::all_of(qc$keys)
  )
  restore_groups(out, data)
}

#' Blank-correct OD
#'
#' Subtracts a blank from every read and clips the result at zero (negative OD
#' is not allowed). The original `od` is kept. Two ways to define the blank:
#'
#' * **Blank wells** (`blank` supplied): the blank is the OD of the blank
#'   well(s), matched by time point within the same plate. If a plate has
#'   several blank wells their ODs are averaged at each time point. Every well
#'   on a plate is corrected using the blank well(s) of that plate, so each
#'   plate in `data` needs at least one blank well. For grouped data the blank
#'   comes from the same plate in the same group. Times must line up between
#'   wells, which the readers ensure by snapping times (see [snap_hours()]).
#' * **Initial reads** (`blank = NULL`): each well is corrected by the mean of
#'   its own first `n_reads` reads.
#'
#' @param data Tidy data frame from one of the readers.
#' @param blank Which wells are blanks. One of:
#'   * `NULL` (default): no blank wells; use each well's initial reads.
#'   * A logical expression on the columns of `data`, such as
#'     `well %in% c("A01", "B01")`. Rows where it is `TRUE` are blank reads.
#'     It is evaluated row by row, so the same wells act as blanks on every
#'     plate and in every group unless the expression says otherwise.
#'   * A data frame of blank wells with columns `plate_id` and `well` (or just
#'     `well` if `data` has no `plate_id`). It may also have grouping columns
#'     to give different blank wells per group; grouping columns it lacks mean
#'     the same wells are blanks in every group.
#'   * A character vector of well ids, when `data` has no `plate_id` column.
#' @param n_reads Number of initial reads averaged when `blank = NULL`.
#' @param od <[`tidy-select`][dplyr::dplyr_tidy_select]> The OD column, as a
#'   bare name or a string. Use `all_of(var)` for a
#'   name stored in a variable.
#' @param smooth If `TRUE`, also add a rolling-mean-smoothed copy of the
#'   corrected OD with [smooth_od()]. Off by default.
#' @param window Window size for smoothing; see [smooth_od()].
#' @inheritParams flag_od_range
#'
#' @inheritSection smooth_od Wells and groups
#' @return `data` with added columns `blank_od` (the value subtracted at that
#'   row) and `od_corrected` (`od - blank_od`, never below zero), plus
#'   `od_corrected_rollmean` if `smooth = TRUE`. Existing columns of these
#'   names are replaced.
#' @export
#' @examples
#' f <- system.file("extdata", "bioscreen_example.txt", package = "plateReadeR")
#' d <- read_bioscreen(f)
#' # each well minus the mean of its first 5 reads
#' blank_correct(d)
#' # wells 001 and 002 on each plate are blanks
#' blank_correct(d, blank = well %in% c("001", "002"))
#' # the same, with a table of blank wells
#' blanks <- data.frame(
#'   plate_id = rep(c("Plate 1", "Plate 2"), each = 2),
#'   well = c("001", "002", "001", "002")
#' )
#' blank_correct(d, blank = blanks)
#'
#' # two runs that reuse the same plate and well ids: group by run
#' runs <- dplyr::bind_rows(a = d, b = d, .id = "run")
#' runs |>
#'   dplyr::group_by(run) |>
#'   blank_correct(blank = well %in% c("001", "002")) |>
#'   smooth_od()
#' # or for one call only
#' blank_correct(runs, .by = run)
blank_correct <- function(
  data,
  blank = NULL,
  n_reads = 5,
  od = "od",
  smooth = FALSE,
  window = 5,
  .by = NULL
) {
  qc <- qc_setup(data, rlang::enquo(od), rlang::enquo(.by))
  out <- dplyr::ungroup(data)
  # Evaluate first so that a NULL passed through a variable also means "no
  # blank wells"
  blank <- rlang::eval_tidy(rlang::enquo(blank), out)

  if (is.null(blank)) {
    check_count(n_reads, "n_reads")
    first_mean <- function(v) mean(utils::head(v, n_reads), na.rm = TRUE)
    out <- dplyr::mutate(
      out,
      blank_od = in_time_order(.data[[qc$od]], .data$seconds, first_mean),
      .by = dplyr::all_of(qc$keys)
    )
  } else {
    is_blank <- blank_rows(out, blank, qc)
    out <- add_blank_curve(out, is_blank, qc)
  }

  out <- dplyr::mutate(
    out,
    od_corrected = pmax(.data[[qc$od]] - .data$blank_od, 0)
  )
  out <- restore_groups(out, data)
  if (smooth) {
    out <- smooth_od(
      out,
      od = "od_corrected",
      window = window,
      .by = dplyr::all_of(qc$by)
    )
  }
  out
}

#' Smooth growth curves with a centered rolling mean
#'
#' Smooths each well's curve with a centered rolling mean, which reduces the
#' jaggedness of the curves. Each smoothed point is the mean of the focal read
#' and the `(window - 1) / 2` reads on either side. Near the start and end of a
#' curve, where fewer reads are available, the mean uses the reads that exist.
#' Reads are taken in time order within each well, whatever the row order.
#'
#' Smoothing is not applied by default anywhere in the package. Methods that
#' infer growth rates can struggle when reads are very dense, so smoothing is
#' often used together with thinning to a coarser interval.
#'
#' @param data Tidy data frame from one of the readers.
#' @param od <[`tidy-select`][dplyr::dplyr_tidy_select]> The OD column to
#'   smooth, as a bare name or a string. Use `all_of(var)` for a
#'   name stored in a variable. Defaults to `od_corrected` if present,
#'   otherwise `od`.
#' @param window Number of reads in the rolling mean. Must be odd; the default
#'   of 5 is the focal read plus two on each side.
#' @inheritParams flag_od_range
#'
#' @section Wells and groups:
#' A well is identified by `plate_id` and `well` (or `well` alone if there is
#' no `plate_id` column). If `data` is grouped with [dplyr::group_by()], or
#' `.by` is given, those columns are added to that key, so each well is
#' handled separately within each group. Use this when `data` stacks several
#' runs or files: plate and well ids repeat between runs, so group by the
#' columns that tell the runs apart (for example `group_by(substrate, run)` or
#' `.by = c(substrate, run)`).
#'
#' As in dplyr, grouped input gives grouped output, while `.by` applies to the
#' one call and returns ungrouped data. `.by` can't be used on data that is
#' already grouped. The class of `data` (data frame or tibble) is kept.
#'
#' A warning is given if a well has more than one read at the same time
#' point, which usually means runs have been stacked without grouping.
#'
#' @return `data` with an added column named after `od` with `_rollmean`
#'   appended (for example `od_rollmean` or `od_corrected_rollmean`).
#' @export
#' @examples
#' f <- system.file("extdata", "bioscreen_example.txt", package = "plateReadeR")
#' d <- read_bioscreen(f)
#' smooth_od(d)
#' smooth_od(d, od = od, window = 3)
smooth_od <- function(data, od = NULL, window = 5, .by = NULL) {
  qc <- qc_setup(
    data,
    rlang::enquo(od),
    rlang::enquo(.by),
    od_default = default_od(data)
  )
  if (!rlang::is_scalar_integerish(window) || window < 1 || window %% 2 != 1) {
    cli::cli_abort("{.arg window} must be a single odd positive number.")
  }
  half <- (window - 1) / 2
  rollmean <- function(v) {
    slider::slide_dbl(v, mean, .before = half, .after = half)
  }
  out <- dplyr::mutate(
    dplyr::ungroup(data),
    "{qc$od}_rollmean" := in_time_order(
      .data[[qc$od]],
      .data$seconds,
      rollmean
    ),
    .by = dplyr::all_of(qc$keys)
  )
  restore_groups(out, data)
}

#' Flag wells whose blank-corrected signal never rises
#'
#' A well is flagged when its blank-corrected OD never climbs more than
#' `min_rise` above its starting level, where the starting level is the mean of
#' its first `n_reads` reads. Wells with a flat curve (for example wells with no
#' inoculum) are flagged. The threshold is a judgement call that depends on
#' your instrument noise and culture density, so check it against known growing
#' and non-growing wells.
#'
#' @param data Data frame with blank-corrected OD, from [blank_correct()].
#' @param min_rise Smallest rise in OD (maximum minus starting level) for a
#'   well to count as growing.
#' @param n_reads Number of initial reads averaged to get the starting level.
#' @param od <[`tidy-select`][dplyr::dplyr_tidy_select]> The blank-corrected
#'   OD column, as a bare name or a string. Use `all_of(var)` for a
#'   name stored in a variable.
#' @inheritParams flag_od_range
#'
#' @inheritSection smooth_od Wells and groups
#' @return `data` with added well-level logical column `flag_no_growth`. It is
#'   `NA` for wells with no readings (for example unused wells).
#' @export
#' @examples
#' f <- system.file("extdata", "bioscreen_example.txt", package = "plateReadeR")
#' d <- read_bioscreen(f) |>
#'   blank_correct() |>
#'   flag_no_growth()
#' dplyr::distinct(d, plate_id, well, flag_no_growth)
flag_no_growth <- function(
  data,
  min_rise = 0.05,
  n_reads = 5,
  od = "od_corrected",
  .by = NULL
) {
  od <- rlang::enquo(od)
  od_expr <- rlang::quo_get_expr(od)
  asks_corrected <- identical(od_expr, "od_corrected") ||
    identical(od_expr, quote(od_corrected))
  if (asks_corrected && !"od_corrected" %in% names(data)) {
    cli::cli_abort(
      "Column {.field od_corrected} not found; run {.fn blank_correct} first."
    )
  }
  qc <- qc_setup(data, od, rlang::enquo(.by))
  check_number(min_rise, "min_rise")
  check_count(n_reads, "n_reads")
  rise <- function(v) {
    if (all(is.na(v))) {
      return(NA_real_)
    }
    max(v, na.rm = TRUE) - mean(utils::head(v, n_reads), na.rm = TRUE)
  }
  out <- dplyr::mutate(
    dplyr::ungroup(data),
    flag_no_growth = in_time_order(.data[[qc$od]], .data$seconds, rise) <
      .env$min_rise,
    .by = dplyr::all_of(qc$keys)
  )
  restore_groups(out, data)
}

# Helpers ----------------------------------------------------------------

# Validate the inputs shared by the QC functions and work out the well key.
# `od` and `by` are quosures. Returns the OD column name, the `.by` column
# names and the key columns (groups or `.by`, then `plate_id`, then `well`).
qc_setup <- function(
  data,
  od,
  by,
  od_default = NULL,
  call = rlang::caller_env()
) {
  check_data_frame(data, call = call)
  od <- select_one(od, data, default = od_default, arg = "od", call = call)
  by <- names(tidyselect::eval_select(
    by,
    data,
    allow_rename = FALSE,
    error_call = call
  ))
  groups <- dplyr::group_vars(data)
  if (length(by) > 0 && length(groups) > 0) {
    cli::cli_abort(
      c(
        "Can't supply {.arg .by} when {.arg data} is a grouped data frame.",
        i = "{.arg data} is grouped by {.field {groups}}."
      ),
      call = call
    )
  }
  check_columns(data, c("seconds", "well"), call = call)
  keys <- unique(c(groups, by, intersect("plate_id", names(data)), "well"))
  check_unique_reads(data, keys)
  list(od = od, by = by, keys = keys)
}

# Default OD column for smoothing and plotting
default_od <- function(data) {
  if ("od_corrected" %in% names(data)) "od_corrected" else "od"
}

# Re-apply the grouping of `original` to `out` (a modified, ungrouped copy)
restore_groups <- function(out, original) {
  if (!dplyr::is_grouped_df(original)) {
    return(out)
  }
  dplyr::grouped_df(
    out,
    dplyr::group_vars(original),
    drop = dplyr::group_by_drop_default(original)
  )
}

# Apply `fn` to `x` taken in time order and return the result in the original
# row order. A single value is returned as is (recycled by mutate()).
in_time_order <- function(x, seconds, fn) {
  o <- order(seconds)
  res <- fn(x[o])
  if (length(res) == 1L) {
    return(res)
  }
  out <- res
  out[o] <- res
  out
}

# Warn when a well has more than one read at a time point. This is what
# happens when runs that reuse plate and well ids are stacked without
# grouping, and it would silently pool their curves.
check_unique_reads <- function(data, keys) {
  if (vctrs::vec_duplicate_any(data[c(keys, "seconds")])) {
    cli::cli_warn(c(
      "Some wells have more than one read at the same time point, so their
       rows are pooled.",
      i = "If {.arg data} combines several runs, group it by the run columns
           with {.fn dplyr::group_by} or {.arg .by}."
    ))
  }
  invisible(keys)
}

# Logical vector marking the blank reads, from the `blank` argument of
# blank_correct().
# `value` is the evaluated argument.
blank_rows <- function(data, value, qc, call = rlang::caller_env()) {
  if (is.data.frame(value) || is.character(value)) {
    return(blank_rows_from_table(data, value, qc, call = call))
  }
  if (!is.logical(value)) {
    cli::cli_abort(
      "{.arg blank} must be a logical expression, a data frame of blank
       wells or {.code NULL}, not {.obj_type_friendly {value}}.",
      call = call
    )
  }
  if (length(value) != nrow(data)) {
    cli::cli_abort(
      "{.arg blank} must give one value per row of {.arg data}
       ({nrow(data)}), not {length(value)}.",
      call = call
    )
  }
  value %in% TRUE
}

blank_rows_from_table <- function(data, blank, qc, call) {
  has_plate <- "plate_id" %in% names(data)
  if (is.character(blank) && !has_plate) {
    blank <- tibble::tibble(well = blank)
  }
  if (
    !is.data.frame(blank) ||
      !"well" %in% names(blank) ||
      (has_plate && !"plate_id" %in% names(blank))
  ) {
    cli::cli_abort(
      "{.arg blank} must be a data frame with {.field plate_id} and
       {.field well} columns (or a character vector of wells if {.arg data}
       has no {.field plate_id}).",
      call = call
    )
  }
  blank$well <- as.character(blank$well)
  # Columns of `blank` that pick out the blank wells. Group columns missing
  # from `blank` mean "this well in every group".
  match_cols <- intersect(qc$keys, names(blank))
  ignored <- setdiff(intersect(names(blank), names(data)), match_cols)
  if (length(ignored) > 0) {
    cli::cli_abort(
      c(
        "{.arg blank} has column{?s} {.field {ignored}} that {?is/are} not
         part of the well key.",
        i = "Group {.arg data} by {.field {ignored}} with {.fn dplyr::group_by}
             or {.arg .by} to choose blank wells per group."
      ),
      call = call
    )
  }
  wanted <- blank[match_cols]
  found <- vctrs::vec_in(wanted, data[match_cols])
  if (!all(found)) {
    missing <- format_keys(vctrs::vec_unique(vctrs::vec_slice(wanted, !found)))
    cli::cli_abort(
      "Blank well{?s} not found in {.arg data}: {missing}.",
      call = call
    )
  }
  vctrs::vec_in(data[match_cols], wanted)
}

# Add `blank_od`: the mean blank read of each plate (within each group) at
# each time point.
add_blank_curve <- function(data, is_blank, qc, call = rlang::caller_env()) {
  # A "plate" is one plate within one group: blanks are only used for wells of
  # the same plate and the same group.
  plate_cols <- setdiff(qc$keys, "well")
  plates <- data[plate_cols]
  no_blank <- !vctrs::vec_in(plates, vctrs::vec_slice(plates, is_blank))
  if (any(no_blank)) {
    if (length(plate_cols) == 0) {
      cli::cli_abort("No blank well found in {.arg data}.", call = call)
    }
    shown <- format_keys(vctrs::vec_unique(vctrs::vec_slice(plates, no_blank)))
    cli::cli_abort(
      "No blank well given for plate{?s}: {shown}.",
      call = call
    )
  }

  read_cols <- c(plate_cols, "seconds")
  curve <- dplyr::summarise(
    vctrs::vec_slice(data, is_blank),
    .blank_od = mean(.data[[qc$od]]),
    .by = dplyr::all_of(read_cols)
  )
  if (!all(vctrs::vec_in(data[read_cols], curve[read_cols]))) {
    cli::cli_abort(
      c(
        "Blank wells have no read at some time points; times do not line up.",
        i = "Check {.field seconds} or use the readers' {.arg interval_hours}
             snapping."
      ),
      call = call
    )
  }
  data$blank_od <- NULL
  out <- dplyr::left_join(
    data,
    curve,
    by = read_cols,
    relationship = "many-to-one",
    na_matches = "na"
  )
  dplyr::rename(out, blank_od = ".blank_od")
}
