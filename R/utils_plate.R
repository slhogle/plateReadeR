# Shared helpers for plate readers that export a wide layout: elapsed time in
# the first column and one column per well (A1, A2, ...) across the top.

well_id_pattern <- "^[A-Ha-h][0-9]+$"

# Convert the Time column of a wide export to elapsed seconds. Handles
# "H:MM:SS" strings (hours may exceed 24), Excel day fractions (numeric),
# date-times and hms/difftime objects.
plate_time_to_seconds <- function(x, call = rlang::caller_env()) {
  secs <- if (inherits(x, "POSIXt")) {
    as.numeric(x)
  } else if (inherits(x, c("hms", "difftime"))) {
    as.numeric(x, units = "secs")
  } else if (is.numeric(x)) {
    x * 86400
  } else {
    suppressWarnings(
      lubridate::period_to_seconds(lubridate::hms(
        as.character(x),
        quiet = TRUE
      ))
    )
  }
  if (anyNA(secs)) {
    cli::cli_abort(
      "Could not interpret the {.field Time} column as elapsed time.",
      call = call
    )
  }
  secs
}

# Zero-pad well ids so A1 becomes A01
pad_well_id <- function(x) {
  ok <- stringr::str_detect(x, well_id_pattern) %in% TRUE
  x[ok] <- sprintf(
    "%s%02d",
    stringr::str_to_upper(stringr::str_sub(x[ok], 1, 1)),
    as.integer(stringr::str_sub(x[ok], 2))
  )
  x
}

# Tidy a wide plate export (data frame with a `Time` column and one column per
# well) into a long tibble. Time is made relative to the first read and snapped
# to the nominal read interval so replicate plates align exactly.
tidy_plate_wide <- function(
  df,
  interval_hours = 1 / 3,
  thin_hours = NULL,
  call = rlang::caller_env()
) {
  if (!"Time" %in% names(df)) {
    cli::cli_abort("Expected a column named {.field Time}.", call = call)
  }
  well_cols <- stringr::str_subset(names(df), well_id_pattern)
  if (length(well_cols) == 0) {
    cli::cli_abort("No well columns (A1, A2, ...) found.", call = call)
  }

  secs <- plate_time_to_seconds(df$Time, call = call)
  secs <- secs - secs[1]
  if (!is.null(interval_hours)) {
    secs <- snap_hours(secs / 3600, interval_hours) * 3600
  }

  out <- df[c("Time", well_cols)] |>
    dplyr::mutate(seconds = round(secs, 6), .before = 1) |>
    dplyr::select(!"Time") |>
    tidyr::pivot_longer(
      dplyr::all_of(well_cols),
      names_to = "well",
      values_to = "od",
      values_transform = \(x) suppressWarnings(as.numeric(x))
    ) |>
    dplyr::mutate(
      hours = .data$seconds / 3600,
      well = pad_well_id(.data$well),
      .after = "seconds"
    )
  out <- thin_reads(out, thin_hours, interval_hours, call = call)
  dplyr::arrange(out, .data$well, .data$seconds)
}

# Keep only reads that fall on a coarser grid. This must run after snapping, so
# it needs the snapping interval and requires `thin_hours` to be a whole
# multiple of it.
thin_reads <- function(
  df,
  thin_hours,
  interval_hours,
  call = rlang::caller_env()
) {
  if (is.null(thin_hours)) {
    return(df)
  }
  if (!is.numeric(thin_hours) || length(thin_hours) != 1 || thin_hours <= 0) {
    cli::cli_abort(
      "{.arg thin_hours} must be a single positive number or {.code NULL}.",
      call = call
    )
  }
  if (is.null(interval_hours)) {
    cli::cli_abort(
      "{.arg thin_hours} needs times snapped to a grid; set
       {.arg interval_hours}.",
      call = call
    )
  }
  ratio <- thin_hours / interval_hours
  if (abs(ratio - round(ratio)) > 1e-6) {
    cli::cli_abort(
      "{.arg thin_hours} must be a whole multiple of {.arg interval_hours}.",
      call = call
    )
  }
  dplyr::filter(df, on_grid(.data$hours, .env$thin_hours))
}

on_grid <- function(hours, step) {
  k <- hours / step
  abs(k - round(k)) < 1e-6
}

# Plate id from a sheet name like "Plate 1 - Raw Data": the part before the
# dash
sheet_plate_id <- function(sheet) {
  stringr::str_trim(stringr::str_remove(sheet, "\\s*[-\u2013].*$"))
}

# Find the sheets of one kind (for example "Raw Data") in a plate-reader
# workbook. Sheet names look like "Plate 1 - Raw Data".
# `hint` is an optional extra cli bullet for the error when none are found.
plate_sheets <- function(path, kind, hint = NULL, call = rlang::caller_env()) {
  all_sheets <- readxl::excel_sheets(path)
  hit <- stringr::str_subset(all_sheets, stringr::fixed(kind))
  if (length(hit) == 0) {
    cli::cli_abort(
      c(
        "No sheets with {.val {kind}} in the name found.",
        i = "Sheets in this file: {.val {all_sheets}}.",
        hint
      ),
      call = call
    )
  }
  tibble::tibble(sheet = hit, plate_id = sheet_plate_id(hit))
}

# Read every sheet of one kind and stack the results. `read_one` takes a sheet
# name and plate id and returns a tibble.
read_plate_sheets <- function(
  path,
  kind,
  read_one,
  hint = NULL,
  call = rlang::caller_env()
) {
  sheets <- plate_sheets(path, kind, hint = hint, call = call)
  map_rbind(list(sheets$sheet, sheets$plate_id), read_one)
}

# purrr::pmap() then list_rbind(). purrr wraps errors from `.f` in an
# "In index: i" message; re-signal the original error instead so it keeps
# naming the user's call.
map_rbind <- function(.l, .f) {
  rlang::try_fetch(
    purrr::pmap(.l, .f) |> purrr::list_rbind(),
    purrr_error_indexed = function(cnd) rlang::cnd_signal(cnd$parent)
  )
}

# Read a "Raw Data" sheet (a `Time` header row, optionally preceded by a label
# row such as "OD600") and tidy it.
read_raw_sheet <- function(
  path,
  sheet,
  plate_id,
  interval_hours,
  thin_hours,
  call = rlang::caller_env()
) {
  top <- read_cells(path, sheet, n_max = 10)
  header_row <- which(top[[1]] == "Time")[1]
  if (is.na(header_row)) {
    cli::cli_abort(
      "Could not find a {.val Time} header row on sheet {.val {sheet}}.",
      call = call
    )
  }
  readxl::read_xlsx(
    path,
    sheet = sheet,
    skip = header_row - 1,
    .name_repair = "minimal"
  ) |>
    dplyr::filter(!is.na(.data$Time)) |>
    tidy_plate_wide(
      interval_hours = interval_hours,
      thin_hours = thin_hours,
      call = call
    ) |>
    dplyr::mutate(plate_id = .env$plate_id)
}

# Convert a duration like "02:00:00" with a format label like "D:HH:MM" to
# hours. The label says what each field means.
duration_to_hours <- function(value, format) {
  vals <- suppressWarnings(as.numeric(stringr::str_split_1(value, ":")))
  units <- stringr::str_split_1(format, ":")
  per_hour <- c(D = 24, HH = 1, MM = 1 / 60, SS = 1 / 3600)
  if (length(vals) != length(units) || !all(units %in% names(per_hour))) {
    return(NA_real_)
  }
  sum(vals * per_hour[units])
}

# Read a sheet as a grid of text cells with no header handling
read_cells <- function(path, sheet, ...) {
  suppressMessages(
    readxl::read_xlsx(
      path,
      sheet = sheet,
      col_names = FALSE,
      col_types = "text",
      ...
    )
  )
}
