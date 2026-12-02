#' Read Bioscreen C output
#'
#' Reads a text or csv export from a Bioscreen C plate reader and returns a
#' tidy (long) table with one row per well per time point.
#'
#' Bioscreen exports are UTF-16LE files with two preamble lines (`Label` and
#' `Info`), a header line (`Time`, `Blank`, then well numbers) and one row of
#' readings per time point. Text exports separate fields with spaces; csv
#' exports separate them with commas and quote each value. The format is
#' detected from the header line, so both are read by the same call. The instrument computer often uses a comma
#' as the decimal mark, which is why `decimal_mark` defaults to `","`.
#'
#' A Bioscreen run holds either one or two 100-well plates, so files contain
#' either 100 or 200 wells. Wells 1-100 belong to plate 1 and wells 101-200 to
#' plate 2. Wells are named within each plate by a zero-padded string (`"001"`
#' to `"100"`), so a well is identified by `plate_id` and `well`, as for the
#' LogPhase600 readers. The 1-200 position in the run is kept as `well_index`.
#'
#' The Bioscreen does not report perfectly regular time intervals (for example
#' 00:30:06 versus 00:30:05), which makes it hard to combine runs. By default
#' times are therefore snapped onto a regular grid with [snap_hours()]; see
#' `interval_hours`.
#'
#' @param path Path to the Bioscreen text or csv file. Compressed files (`.gz`, `.xz`,
#'   `.bz2`, `.zip`) are read directly.
#' @param decimal_mark Decimal mark used in the file, `","` or `"."`.
#' @param encoding File encoding. If `NULL` (default) it is detected from the
#'   byte-order mark, falling back to `"UTF-16LE"`, which Bioscreen exports use.
#' @param interval_hours Nominal read interval in hours (default `1/12`, five
#'   minutes). Elapsed times are snapped to multiples of this with
#'   [snap_hours()] so that timepoints match exactly across plates and runs.
#'   Use `NULL` to keep the reported times.
#' @param thin_hours Optional coarser read interval in hours, for example `1/3`
#'   to keep one read every 20 minutes. Thinning happens after times are
#'   snapped to the `interval_hours` grid, keeps only reads that fall on the
#'   coarser grid, and requires `interval_hours` to be set and `thin_hours` to
#'   be a whole multiple of it. `NULL` (default) keeps every read.
#' @param wells_per_plate Number of wells in each Bioscreen plate (100 for the
#'   Honeycomb plates).
#' @param keep_blank If `TRUE`, keep the `Blank` column as well `"Blank"` (with
#'   `well_index` 0 and `plate_id` `NA`). The
#'   instrument reports this column as all zeros, so it is dropped by default.
#'
#' @return A tibble with columns `seconds`, `hours`, `plate_id` (`"Plate 1"`
#'   or `"Plate 2"`, the same format as the LogPhase600 readers), `well`
#'   (zero-padded well within the plate, `"001"` to `"100"`), `well_index`
#'   (integer position in the run, 1 to 100 or 1 to 200) and `od` (optical
#'   density).
#' @export
#' @examples
#' f <- system.file("extdata", "bioscreen_example.txt", package = "plateReadeR")
#' read_bioscreen(f)
read_bioscreen <- function(
  path,
  decimal_mark = ",",
  encoding = NULL,
  interval_hours = 1 / 12,
  thin_hours = NULL,
  wells_per_plate = 100,
  keep_blank = FALSE
) {
  check_file(path)
  encoding <- encoding %||% guess_bioscreen_encoding(path)

  lines <- readr::read_lines(
    path,
    locale = readr::locale(encoding = encoding),
    skip_empty_rows = TRUE
  )
  lines <- stringr::str_trim(stringr::str_remove(lines, "^\ufeff"))

  header_idx <- stringr::str_which(lines, "^Time\\b")[1]
  if (is.na(header_idx)) {
    cli::cli_abort("Could not find a header line starting with {.val Time}.")
  }

  parsed <- bioscreen_split_rows(lines[header_idx:length(lines)])
  header <- parsed$header
  mat <- parsed$mat

  seconds <- bioscreen_time_to_seconds(mat[, "Time"])
  if (!is.null(interval_hours)) {
    seconds <- round(snap_hours(seconds / 3600, interval_hours) * 3600, 6)
  }

  well_cols <- setdiff(header, c("Time", if (!keep_blank) "Blank"))
  vals <- readr::parse_double(
    as.vector(mat[, well_cols, drop = FALSE]),
    locale = readr::locale(decimal_mark = decimal_mark)
  )
  well_index <- dplyr::if_else(
    well_cols == "Blank",
    0L,
    suppressWarnings(as.integer(well_cols))
  )
  if (anyNA(well_index)) {
    cli::cli_abort(
      "Well columns must be named by number (and optionally {.val Blank})."
    )
  }

  n_wells <- sum(well_index > 0L)
  if (n_wells > 2L * wells_per_plate) {
    cli::cli_warn(c(
      "Found {n_wells} wells; at most {2L * wells_per_plate} (two plates) are
       expected.",
      i = "Check {.arg wells_per_plate}."
    ))
  }

  n <- length(seconds)
  index_long <- rep(well_index, each = n)
  seconds_long <- rep(seconds, times = length(well_index))
  is_blank <- index_long == 0L
  width <- nchar(as.character(wells_per_plate))
  out <- tibble::tibble(
    seconds = seconds_long,
    hours = seconds_long / 3600,
    plate_id = dplyr::if_else(
      is_blank,
      NA_character_,
      stringr::str_c("Plate ", (index_long - 1L) %/% wells_per_plate + 1L)
    ),
    well = dplyr::if_else(
      is_blank,
      "Blank",
      stringr::str_pad(
        (index_long - 1L) %% wells_per_plate + 1L,
        width,
        pad = "0"
      )
    ),
    well_index = index_long,
    od = vals
  )
  thin_reads(out, thin_hours, interval_hours) |>
    dplyr::arrange(.data$well_index, .data$seconds)
}

# Split the header and data lines of a Bioscreen export into a character
# matrix. Text exports are whitespace separated; csv exports are comma
# separated with quoted values. Blank rows (all fields empty) are dropped.
bioscreen_split_rows <- function(lines, call = rlang::caller_env()) {
  if (stringr::str_detect(lines[1], stringr::fixed(","))) {
    df <- readr::read_csv(
      I(lines),
      col_types = readr::cols(.default = readr::col_character()),
      name_repair = "minimal",
      progress = FALSE
    )
    header <- names(df)
    keep <- header %in%
      c("Time", "Blank") |
      stringr::str_detect(header, "^[0-9]+$")
    mat <- as.matrix(df[, keep, drop = FALSE])
    header <- header[keep]
    colnames(mat) <- header
    mat[is.na(mat)] <- ""
    mat <- mat[rowSums(mat != "") > 0, , drop = FALSE]
  } else {
    header <- stringr::str_split_1(lines[1], "\\s+")
    rows <- stringr::str_split(lines[-1], "\\s+")
    rows <- purrr::discard(rows, \(r) all(r == ""))
    if (!all(lengths(rows) == length(header))) {
      cli::cli_abort(
        "Data rows do not all have the same number of fields as the header.",
        call = call
      )
    }
    mat <- matrix(
      unlist(rows, use.names = FALSE),
      nrow = length(rows),
      byrow = TRUE
    )
    colnames(mat) <- header
  }
  if (nrow(mat) == 0) {
    cli::cli_abort("The file has a header but no data rows.", call = call)
  }
  list(header = header, mat = mat)
}

# Convert "HH:MM:SS" (hours may exceed 24) to seconds
bioscreen_time_to_seconds <- function(x, call = rlang::caller_env()) {
  secs <- suppressWarnings(
    lubridate::period_to_seconds(lubridate::hms(x, quiet = TRUE))
  )
  if (anyNA(secs)) {
    cli::cli_abort("Times must be formatted as {.code HH:MM:SS}.", call = call)
  }
  secs
}

#' Snap elapsed time onto a regular grid
#'
#' Each plate reader keeps its own clock, so the elapsed time for what is meant
#' to be the same nominal timepoint can drift by a second or more between
#' plates and runs. Left as is, that drift makes exact-value grouping (for
#' example `group_by(hours)` when pooling replicates across plates) fracture
#' into several near-duplicate groups, which shows up downstream as an
#' artificially jagged mean. Snapping elapsed hours onto the nominal read
#' interval grid makes timepoints line up exactly.
#'
#' @param hours Numeric vector of elapsed time in hours.
#' @param interval_hours Nominal read interval in hours. Defaults to 20
#'   minutes (`1/3`).
#'
#' @return Numeric vector of hours, rounded to the nearest multiple of
#'   `interval_hours`.
#' @export
#' @examples
#' snap_hours(c(0, 0.3336, 0.6661, 1.0003))
snap_hours <- function(hours, interval_hours = 1 / 3) {
  round(hours / interval_hours) * interval_hours
}

# Bioscreen exports are UTF-16LE with a byte-order mark. Detect the encoding
# from the BOM and default to UTF-16LE when there is none.
guess_bioscreen_encoding <- function(path) {
  bom <- readBin(path, what = "raw", n = 3)
  if (length(bom) >= 3 && identical(bom[1:3], as.raw(c(0xef, 0xbb, 0xbf)))) {
    "UTF-8"
  } else if (length(bom) >= 2 && identical(bom[1:2], as.raw(c(0xfe, 0xff)))) {
    "UTF-16BE"
  } else {
    "UTF-16LE"
  }
}
