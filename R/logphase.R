#' Read LogPhase600 text export
#'
#' Reads a text file exported from a LogPhase600 plate reader. The file has a
#' header block (procedure summary) followed by a line starting with `Time` and
#' the well names, and then one row per read. The header block is located
#' automatically.
#'
#' Time is made relative to the first read and snapped to a regular grid with
#' [snap_hours()] so that replicate plates line up exactly. Well ids are
#' zero-padded (`A1` becomes `A01`).
#'
#' @param path Path to the text file.
#' @param interval_hours Nominal read interval in hours, passed to
#'   [snap_hours()]. Default is 20 minutes (`1/3`). Use `NULL` to keep the
#'   reported times.
#' @param thin_hours Optional coarser read interval in hours, for example `1`
#'   to keep one read per hour. Thinning happens after times are snapped to the
#'   `interval_hours` grid, keeps only reads that fall on the coarser grid, and
#'   requires `interval_hours` to be set and `thin_hours` to be a whole
#'   multiple of it. `NULL` (default) keeps every read.
#' @param encoding File encoding. Defaults to `"latin1"`, which these exports
#'   use (the header contains a degree sign).
#'
#' @return A tibble with columns `seconds`, `hours`, `well`, `od` and
#'   `plate_id`. `plate_id` is taken from the `Plate Number` line of the
#'   header (for example `"Plate 1"`), matching the sheet names in the Excel
#'   export. If that line is missing, the file name without its extension is
#'   used.
#' @export
#' @examples
#' f <- system.file("extdata", "logphase600_example.txt", package = "plateReadeR")
#' read_logphase_txt(f)
read_logphase_txt <- function(
  path,
  interval_hours = 1 / 3,
  thin_hours = NULL,
  encoding = "latin1"
) {
  check_file(path)
  lines <- readr::read_lines(
    path,
    locale = readr::locale(encoding = encoding),
    skip_empty_rows = TRUE
  )
  header_idx <- stringr::str_which(lines, "^Time\\t")[1]
  if (is.na(header_idx)) {
    cli::cli_abort("Could not find a header line starting with {.val Time}.")
  }
  plate_id <- logphase_txt_plate_id(lines[seq_len(header_idx - 1)], path)
  readr::read_tsv(
    I(lines[header_idx:length(lines)]),
    col_types = readr::cols(.default = readr::col_character()),
    progress = FALSE
  ) |>
    tidy_plate_wide(interval_hours = interval_hours, thin_hours = thin_hours) |>
    dplyr::mutate(plate_id = .env$plate_id)
}

# Plate id from the "Plate Number:" header line, else the file name
logphase_txt_plate_id <- function(header_lines, path) {
  m <- stats::na.omit(
    stringr::str_extract(header_lines, "(?<=Plate Number:)\\s*[0-9]+")
  )
  if (length(m) > 0) {
    stringr::str_c("Plate ", stringr::str_trim(m[1]))
  } else {
    tools::file_path_sans_ext(basename(path))
  }
}

#' Read LogPhase600 Excel export
#'
#' Reads one kind of sheet from an Excel export of a LogPhase600 plate reader.
#' A run can hold up to four 96-well plates, and each plate has its own
#' `Results`, `Raw Data` and `Procedure` sheets (for example `Plate 1 - Raw
#' Data`). The `sheet` argument chooses which kind to read; every plate in the
#' file is read and the plates are stacked into one table, identified by
#' `plate_id`. To keep only some plates, filter on `plate_id` afterwards.
#'
#' * `"raw"`: the optical density time courses, equivalent to the text files.
#'   Processing is the same as for [read_logphase_txt()].
#' * `"results"`: the per-well summary the instrument software computed (lag
#'   time, maximum growth rate and stationary phase). These are rarely needed,
#'   since the package works from the raw reads, but they are available for
#'   comparison with your own estimates. The instrument stores lag time and
#'   stationary phase as Excel day fractions, which are converted to hours.
#'   Wells for which the software reported no value (`?????` in the sheet) are
#'   `NA`.
#' * `"procedure"`: the run settings recorded for each plate, parsed from the
#'   procedure summary text into one row per plate. Times are converted to
#'   hours and on/off settings to logicals. The original text is kept in
#'   `summary`, in case a setting is not covered by the parsed columns.
#'
#' @param path Path to the xlsx file.
#' @param sheet Which kind of sheet to read: `"raw"` (default), `"results"` or
#'   `"procedure"`.
#' @param interval_hours,thin_hours Used only when `sheet = "raw"`. See
#'   [read_logphase_txt()].
#'
#' @return A tibble. The columns depend on `sheet`; all have `plate_id`, the
#'   sheet name without the trailing sheet type (such as `"Plate 1"`).
#'
#'   * `"raw"`: `seconds`, `hours`, `well`, `od` and `plate_id`.
#'   * `"results"`: one row per well with `plate_id`, `well` (zero-padded as
#'     for `"raw"`), `lag_hours`, `max_rate` (OD per minute) and
#'     `stationary_hours`. Join to the raw data by `plate_id` and `well`.
#'   * `"procedure"`: one row per plate with `plate_id`, `plate_comment`,
#'     `plate_type`, `runtime_hours`, `interval_hours`, `max_reads`,
#'     `wavelength_nm`, `incubator`, `temperature_setpoint_c`,
#'     `temperature_gradient`, `shaking`, `shaking_rpm` and `summary`.
#' @export
#' @examples
#' f <- system.file("extdata", "logphase600_example.xlsx", package = "plateReadeR")
#' read_logphase_xlsx(f)
#' read_logphase_xlsx(f, sheet = "results")
#' read_logphase_xlsx(f, sheet = "procedure")
read_logphase_xlsx <- function(
  path,
  sheet = c("raw", "results", "procedure"),
  interval_hours = 1 / 3,
  thin_hours = NULL
) {
  sheet <- rlang::arg_match(sheet)
  check_file(path)
  kind <- c(raw = "Raw Data", results = "Results", procedure = "Procedure")
  call <- rlang::current_env()
  read_one <- switch(
    sheet,
    raw = \(name, plate_id) {
      read_raw_sheet(path, name, plate_id, interval_hours, thin_hours, call)
    },
    results = \(name, plate_id) {
      logphase_results_sheet(path, name, plate_id, call)
    },
    procedure = \(name, plate_id) {
      logphase_procedure_sheet(path, name, plate_id, call)
    }
  )
  read_plate_sheets(path, kind[[sheet]], read_one)
}

# One LogPhase600 Results sheet: one row per well
logphase_results_sheet <- function(
  path,
  sheet,
  plate_id,
  call = rlang::caller_env()
) {
  df <- readxl::read_xlsx(
    path,
    sheet = sheet,
    col_types = "text",
    .name_repair = "minimal"
  )
  needed <- c("Well", "Lagtime", "Max Rate (OD/min)", "Stationary Phase")
  absent <- setdiff(needed, names(df))
  if (length(absent) > 0) {
    cli::cli_abort(
      c(
        "Sheet {.val {sheet}} is missing columns {.field {absent}}.",
        i = "Synergy H1 exports are read with {.fn read_synergy_xlsx}."
      ),
      call = call
    )
  }
  num <- function(x) suppressWarnings(as.numeric(x))
  tibble::tibble(
    plate_id = plate_id,
    well = pad_well_id(df$Well),
    lag_hours = num(df$Lagtime) * 24,
    max_rate = num(df$`Max Rate (OD/min)`),
    stationary_hours = num(df$`Stationary Phase`) * 24
  )
}

# One LogPhase600 Procedure sheet: a single row. The sheet holds a "Plate
# Comment:" label in column 1 and the procedure summary text in column 2.
logphase_procedure_sheet <- function(
  path,
  sheet,
  plate_id,
  call = rlang::caller_env()
) {
  cells <- read_cells(path, sheet)
  all_text <- unlist(cells, use.names = FALSE)
  summary <- stringr::str_subset(all_text, "^\\s*Procedure Summary")[1]
  if (is.na(summary)) {
    cli::cli_abort(
      "No {.val Procedure Summary} text found on sheet {.val {sheet}}.",
      call = call
    )
  }
  comment <- cells[[1]] |>
    stringr::str_remove("^\\s*Plate Comment:?") |>
    stringr::str_trim()
  comment <- comment[!is.na(comment) & nzchar(comment)]
  comment <- if (length(comment)) {
    stringr::str_flatten(comment, "\n")
  } else {
    NA_character_
  }

  out <- parse_logphase_procedure(summary)
  tibble::add_column(
    out,
    plate_id = plate_id,
    plate_comment = comment,
    .before = 1
  )
}

# Parse the procedure summary text. Fields are separated by runs of two or
# more spaces and look like "Key: value".
parse_logphase_procedure <- function(x) {
  parts <- x |>
    stringr::str_remove("^\\s*Procedure Summary") |>
    stringr::str_split_1("\\s{2,}") |>
    stringr::str_trim() |>
    stringr::str_subset(stringr::fixed(":"))
  key <- stringr::str_trim(stringr::str_extract(parts, "^[^:]*"))
  value <- stringr::str_trim(stringr::str_remove(parts, "^[^:]*:"))
  get <- function(k) {
    v <- value[key == k]
    if (length(v) > 0) v[[1]] else NA_character_
  }
  on_off <- function(v) if (is.na(v)) NA else stringr::str_to_lower(v) == "on"
  num <- function(v) readr::parse_number(v)

  kinetics <- value[stringr::str_detect(key, "Kinetics$")][1]
  duration <- function(label) {
    m <- stringr::str_match(
      kinetics,
      stringr::str_c(label, "\\s+([0-9:]+)\\s*\\(([A-Z:]+)\\)")
    )
    if (!is.na(m[1, 1])) duration_to_hours(m[1, 2], m[1, 3]) else NA_real_
  }
  max_reads <- stringr::str_match(kinetics, "([0-9]+)\\s*Reads")[1, 2]

  tibble::tibble(
    plate_type = get("Plate Type"),
    runtime_hours = duration("Runtime"),
    interval_hours = duration("Interval"),
    max_reads = as.integer(max_reads),
    wavelength_nm = num(get("Read")),
    incubator = on_off(get("Incubator")),
    temperature_setpoint_c = num(get("Temperature setpoint")),
    temperature_gradient = on_off(get("Temperature gradient")),
    shaking = on_off(get("Shaking")),
    shaking_rpm = num(get("Shaking frequency")),
    summary = stringr::str_trim(x)
  )
}
