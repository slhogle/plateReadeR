#' Plot growth curves for one plate
#'
#' Draws one panel per well for a single plate, with the well laid out on the
#' plate grid when well ids are row-column names (such as `"A01"`, as from the
#' LogPhase600 readers) and in a square-ish grid otherwise (such as the
#' Bioscreen's `"001"` to `"100"`). Each curve is coloured by its QC status,
#' built from whichever of the flag columns added by [flag_od_range()] and
#' [flag_no_growth()] are present in `data`. Wells with no flags are `"ok"`;
#' wells with several flags show them joined with `+`.
#'
#' @param data Tidy data frame from a reader, optionally with QC columns.
#' @param plate `plate_id` of the plate to draw. Can be omitted if `data` holds
#'   a single plate or has no `plate_id` column.
#' @param od <[`tidy-select`][dplyr::dplyr_tidy_select]> The OD column to
#'   plot, as a bare name or a string. Use `all_of(var)` for a
#'   name stored in a variable. Defaults to `od_corrected` if present,
#'   otherwise `od`.
#' @param flags <[`tidy-select`][dplyr::dplyr_tidy_select]> Logical flag
#'   columns to colour by, for example `starts_with("flag_")`. Defaults to
#'   all of `flag_saturated`, `flag_negative` and `flag_no_growth` found in
#'   `data`.
#' @param smooth If `TRUE`, overlay the smoothed curve (solid) on the raw
#'   curve (dashed, faded). Uses the `<od>_rollmean` column if present,
#'   otherwise computes it with [smooth_od()].
#' @param window Window size used if the smoothed curve has to be computed.
#' @param scales Panel scales, passed to [ggplot2::facet_wrap()] or
#'   [ggplot2::facet_grid()]: `"fixed"` (default) or `"free_y"`.
#'
#' @details
#' If `data` is grouped with [dplyr::group_by()] (for example by run), each
#' well is drawn as one line per group, so runs that share plate and well ids
#' are not joined into one line.
#'
#' @return A ggplot object.
#' @export
#' @examples
#' f <- system.file("extdata", "logphase600_example.txt", package = "plateReadeR")
#' d <- read_logphase_txt(f)
#' d |>
#'   flag_od_range(saturation = 2) |>
#'   blank_correct() |>
#'   flag_no_growth() |>
#'   plot_plate(smooth = TRUE)
plot_plate <- function(
  data,
  plate = NULL,
  od = NULL,
  flags = NULL,
  smooth = FALSE,
  window = 5,
  scales = "fixed"
) {
  check_data_frame(data)
  check_columns(data, c("hours", "well"))
  od <- select_one(rlang::enquo(od), data, default = default_od(data))
  flags <- select_flags(rlang::enquo(flags), data)
  groups <- dplyr::group_vars(data)
  data <- dplyr::ungroup(data)

  if ("plate_id" %in% names(data)) {
    plates <- unique(stats::na.omit(data$plate_id))
    if (is.null(plate)) {
      if (length(plates) != 1) {
        cli::cli_abort(c(
          "{.arg data} has several plates; choose one with {.arg plate}.",
          i = "Plates: {.val {plates}}."
        ))
      }
      plate <- plates
    }
    if (!plate %in% plates) {
      cli::cli_abort(c(
        "Plate {.val {plate}} not found.",
        i = "Available: {.val {plates}}."
      ))
    }
    data <- dplyr::filter(data, .data$plate_id == .env$plate)
  } else {
    plate <- plate %||% "plate"
  }

  smooth_col <- stringr::str_c(od, "_rollmean")
  if (smooth && !smooth_col %in% names(data)) {
    data <- smooth_od(
      data,
      od = dplyr::all_of(od),
      window = window,
      .by = dplyr::all_of(groups)
    )
  }
  # Built outside a data mask, so columns named like local variables (such as
  # `data` or `smooth`) can't get in the way
  data$qc_status <- qc_status(data, flags)
  data$.od <- data[[od]]
  if (smooth) {
    data$.od_smooth <- data[[smooth_col]]
  }
  data$.line <- format_keys(data[c(groups, "well")])

  is_grid <- all(stringr::str_detect(data$well, "^[A-Ha-h][0-9]+$") %in% TRUE)
  if (is_grid) {
    data <- dplyr::mutate(
      data,
      .row = stringr::str_to_upper(stringr::str_sub(.data$well, 1, 1)),
      .col = as.integer(stringr::str_sub(.data$well, 2))
    )
  }

  p <- ggplot2::ggplot(
    data,
    ggplot2::aes(
      x = .data$hours,
      y = .data$.od,
      colour = .data$qc_status,
      group = .data$.line
    )
  )
  p <- if (smooth) {
    p +
      ggplot2::geom_line(linetype = "dashed", alpha = 0.5) +
      ggplot2::geom_line(ggplot2::aes(y = .data$.od_smooth))
  } else {
    p + ggplot2::geom_line()
  }
  p <- p +
    ggplot2::scale_x_continuous(n.breaks = 3) +
    ggplot2::scale_y_continuous(n.breaks = 3) +
    ggplot2::labs(
      x = "Hours",
      y = od,
      colour = "QC status",
      title = plate,
      subtitle = if (smooth) "dashed = raw, solid = smoothed"
    ) +
    ggplot2::theme(
      axis.text = ggplot2::element_text(size = 5),
      strip.text = ggplot2::element_text(size = 6),
      panel.spacing = ggplot2::unit(0.1, "lines")
    )

  if (is_grid) {
    p +
      ggplot2::facet_grid(
        ggplot2::vars(.data$.row),
        ggplot2::vars(.data$.col),
        scales = scales
      )
  } else {
    n <- dplyr::n_distinct(data$well)
    p +
      ggplot2::facet_wrap(
        ggplot2::vars(.data$well),
        ncol = ceiling(sqrt(n)),
        scales = scales
      )
  }
}

# Flag columns to colour by: the `flags` selection, or the package's flag
# columns that are present. Each must be logical.
select_flags <- function(quo, data, call = rlang::caller_env()) {
  if (rlang::quo_is_null(quo)) {
    return(intersect(
      c("flag_saturated", "flag_negative", "flag_no_growth"),
      names(data)
    ))
  }
  flags <- names(tidyselect::eval_select(
    quo,
    data,
    allow_rename = FALSE,
    error_call = call
  ))
  not_logical <- flags[!purrr::map_lgl(data[flags], is.logical)]
  if (length(not_logical) > 0) {
    cli::cli_abort(
      "{.arg flags} must select logical columns; {.field {not_logical}}
       {?is/are} not logical.",
      call = call
    )
  }
  flags
}

# One label per row: "ok" or the flags that apply to that row's well joined
# with "+" (e.g. "saturated+no_growth")
qc_status <- function(data, flags) {
  if (length(flags) == 0) {
    return(rep("ok", nrow(data)))
  }
  labels <- stringr::str_remove(flags, "^flag_")
  hits <- purrr::map2(
    data[flags],
    labels,
    \(flag, label) dplyr::if_else(flag %in% TRUE, label, NA_character_)
  )
  status <- tidyr::unite(
    tibble::as_tibble(hits),
    "status",
    dplyr::everything(),
    sep = "+",
    na.rm = TRUE
  )$status
  dplyr::if_else(status == "", "ok", status)
}
