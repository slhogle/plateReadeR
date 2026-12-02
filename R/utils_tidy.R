# Argument checks and tidyselect helpers shared by the exported functions.
# Errors are reported against the user's call (`call`), as in the tidyverse.

check_data_frame <- function(x, arg = "data", call = rlang::caller_env()) {
  if (!is.data.frame(x)) {
    cli::cli_abort(
      "{.arg {arg}} must be a data frame, not {.obj_type_friendly {x}}.",
      call = call
    )
  }
  invisible(x)
}

check_columns <- function(
  data,
  cols,
  arg = "data",
  call = rlang::caller_env()
) {
  absent <- setdiff(cols, names(data))
  if (length(absent) > 0) {
    cli::cli_abort(
      "{.arg {arg}} is missing column{?s} {.field {absent}}.",
      call = call
    )
  }
  invisible(data)
}

check_file <- function(path, call = rlang::caller_env()) {
  if (!rlang::is_string(path)) {
    cli::cli_abort(
      "{.arg path} must be a single string, not {.obj_type_friendly {path}}.",
      call = call
    )
  }
  if (!file.exists(path)) {
    cli::cli_abort("File not found: {.file {path}}.", call = call)
  }
  invisible(path)
}

check_number <- function(x, arg, call = rlang::caller_env()) {
  if (!is.numeric(x) || length(x) != 1 || is.na(x)) {
    cli::cli_abort(
      "{.arg {arg}} must be a single number, not {.obj_type_friendly {x}}.",
      call = call
    )
  }
  invisible(x)
}

check_count <- function(x, arg, call = rlang::caller_env()) {
  if (!is.numeric(x) || length(x) != 1 || is.na(x) || x < 1) {
    cli::cli_abort(
      "{.arg {arg}} must be a single positive number.",
      call = call
    )
  }
  invisible(x)
}

# Resolve a tidyselect argument (a quosure) that must pick exactly one column.
# A NULL argument gives `default`. Returns the column name.
select_one <- function(
  quo,
  data,
  default = NULL,
  arg = "od",
  call = rlang::caller_env()
) {
  if (rlang::quo_is_null(quo)) {
    check_columns(data, default, call = call)
    return(default)
  }
  loc <- tidyselect::eval_select(
    quo,
    data,
    allow_rename = FALSE,
    error_call = call
  )
  if (length(loc) != 1) {
    cli::cli_abort(
      "{.arg {arg}} must select exactly one column, not {length(loc)}.",
      call = call
    )
  }
  names(loc)
}

# Display the rows of a data frame of key columns as "a|b" strings
format_keys <- function(df) {
  tidyr::unite(df, "key", dplyr::everything(), sep = "|")$key
}
