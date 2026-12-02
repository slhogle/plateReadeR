test_that("flag_od_range flags wells, not just rows", {
  d <- flag_od_range(toy(), saturation = 2)
  s <- unique(d[c("plate_id", "well", "flag_saturated", "flag_negative")])
  expect_equal(nrow(s), 6)
  expect_equal(s$flag_saturated, c(FALSE, FALSE, FALSE, FALSE, TRUE, FALSE))
  expect_equal(s$flag_negative, c(FALSE, FALSE, FALSE, FALSE, FALSE, TRUE))
  expect_error(flag_od_range(toy(), saturation = "a"), "single number")
  one_plate <- toy()[toy()$plate_id == "Plate 1", -1]
  expect_no_warning(expect_no_error(flag_od_range(one_plate, saturation = 2)))
  expect_error(
    flag_od_range(toy(), saturation = 2, od = "nope"),
    "doesn't exist"
  )
})

test_that("blank_correct subtracts a time-matched blank within each plate", {
  blank <- data.frame(plate_id = c("Plate 1", "Plate 2"), well = "001")
  d <- blank_correct(toy(), blank = blank)
  p1 <- d[d$plate_id == "Plate 1" & d$well == "002", ]
  expect_equal(p1$od_corrected, c(0, 0.1, 0.4, 0.9))
  p2 <- d[d$plate_id == "Plate 2" & d$well == "002", ]
  expect_equal(p2$blank_od, rep(0.2, 4))
  expect_equal(d$od, toy()$od)
})

test_that("blank_correct averages several blanks and clips negatives", {
  d0 <- toy()
  d0$od[d0$plate_id == "Plate 1" & d0$well == "003" & d0$seconds == 3600] <- 0.3
  blank <- data.frame(plate_id = "Plate 1", well = c("001", "003"))
  d <- blank_correct(d0[d0$plate_id == "Plate 1", ], blank = blank)
  b <- d[d$well == "002", ]
  expect_equal(b$blank_od, c(0.1, 0.1, 0.1, 0.2))
  expect_true(all(d$od_corrected >= 0))
})

test_that("blank_correct with blank = NULL uses each well's first reads", {
  d <- blank_correct(toy(), n_reads = 2)
  w <- d[d$plate_id == "Plate 2" & d$well == "002", ]
  expect_equal(w$blank_od, rep(0.25, 4))
  expect_equal(w$od_corrected, c(0, 0.05, 0.65, 2.25), tolerance = 1e-8)
  neg <- d[d$plate_id == "Plate 2" & d$well == "003", ]
  expect_true(all(neg$od_corrected >= 0))
  expect_equal(min(neg$od_corrected), 0)
})

test_that("blank_correct handles first reads regardless of row order", {
  shuffled <- toy()[sample(nrow(toy())), ]
  d <- blank_correct(shuffled, n_reads = 1)
  expect_equal(
    unique(d$blank_od[d$plate_id == "Plate 1" & d$well == "002"]),
    0.1
  )
})

test_that("blank_correct validates blanks", {
  expect_error(
    blank_correct(
      toy(),
      blank = data.frame(plate_id = "Plate 1", well = "999")
    ),
    "not found"
  )
  expect_error(
    blank_correct(
      toy(),
      blank = data.frame(plate_id = "Plate 1", well = "001")
    ),
    "No blank well given"
  )
  expect_error(blank_correct(toy(), blank = "001"), "must be a data frame")
  no_plate <- toy()[toy()$plate_id == "Plate 1", -1]
  expect_equal(
    blank_correct(no_plate, blank = "001")$od_corrected[5:8],
    c(0, 0.1, 0.4, 0.9)
  )
  misaligned <- toy()
  misaligned$seconds[
    misaligned$well == "001" & misaligned$seconds == 1200
  ] <- 1201
  expect_error(
    blank_correct(
      misaligned,
      blank = data.frame(plate_id = c("Plate 1", "Plate 2"), well = "001")
    ),
    "line up"
  )
})

test_that("flag_no_growth flags flat wells", {
  d <- flag_no_growth(blank_correct(toy()), n_reads = 1)
  s <- unique(d[c("plate_id", "well", "flag_no_growth")])
  expect_equal(s$flag_no_growth, c(TRUE, FALSE, TRUE, TRUE, FALSE, TRUE))
  expect_error(flag_no_growth(toy()), "blank_correct")
  d2 <- flag_no_growth(blank_correct(toy()), min_rise = 5)
  expect_true(all(d2$flag_no_growth))
})

test_that("QC helpers work on reader output", {
  f <- system.file("extdata", "bioscreen_example.txt", package = "plateReadeR")
  d <- flag_no_growth(blank_correct(flag_od_range(
    read_bioscreen(f),
    saturation = 2
  )))
  expect_true(all(
    c(
      "flag_saturated",
      "flag_negative",
      "blank_od",
      "od_corrected",
      "flag_no_growth"
    ) %in%
      names(d)
  ))
  expect_equal(nrow(d), nrow(read_bioscreen(f)))
  expect_true(all(d$od_corrected >= 0))
})

test_that("smooth_od is a centered 5 point rolling mean with partial edges", {
  d <- tibble::tibble(
    well = "001",
    seconds = 0:6 * 1200,
    od = c(1, 2, 4, 8, 16, 32, 64)
  )
  s <- smooth_od(d)
  expect_equal(
    s$od_rollmean,
    c(
      mean(c(1, 2, 4)),
      mean(c(1, 2, 4, 8)),
      mean(c(1, 2, 4, 8, 16)),
      mean(c(2, 4, 8, 16, 32)),
      mean(c(4, 8, 16, 32, 64)),
      mean(c(8, 16, 32, 64)),
      mean(c(16, 32, 64))
    )
  )
  expect_equal(smooth_od(d, window = 3)$od_rollmean[2], mean(c(1, 2, 4)))
  expect_equal(smooth_od(d, window = 1)$od_rollmean, d$od)
  expect_error(smooth_od(d, window = 4), "odd")
})

test_that("smooth_od works per well and ignores row order", {
  d <- toy()
  shuffled <- d[sample(nrow(d)), ]
  a <- smooth_od(d)
  b <- smooth_od(shuffled)
  key <- function(x) paste(x$plate_id, x$well, x$seconds)
  expect_equal(b$od_rollmean[match(key(a), key(b))], a$od_rollmean)
  w <- a[a$plate_id == "Plate 1" & a$well == "002", ]
  expect_equal(w$od_rollmean[1], mean(c(0.1, 0.2, 0.5)))
})

test_that("smoothing is off by default and opt-in in blank_correct", {
  expect_false("od_corrected_rollmean" %in% names(blank_correct(toy())))
  d <- blank_correct(toy(), smooth = TRUE)
  expect_true("od_corrected_rollmean" %in% names(d))
  expect_equal(
    d$od_corrected_rollmean,
    smooth_od(blank_correct(toy()), "od_corrected")$od_corrected_rollmean
  )
})

# dplyr groups ------------------------------------------------------------

test_that("the well key adds dplyr group columns", {
  d <- two_runs()
  key <- function(x) qc_setup(x, rlang::quo(od), rlang::quo(NULL))$keys
  expect_equal(suppressWarnings(key(d)), c("plate_id", "well"))
  expect_equal(key(dplyr::group_by(d, run)), c("run", "plate_id", "well"))
})

test_that("smooth_od smooths within groups", {
  d <- dplyr::group_by(two_runs(), run)
  s <- smooth_od(d, window = 3)
  expect_s3_class(s, "grouped_df")
  expect_equal(dplyr::group_vars(s), "run")
  for (r in c("r1", "r2")) {
    one <- smooth_od(toy() |> transform(od = od + (r == "r2")), window = 3)
    expect_equal(s$od_rollmean[s$run == r], one$od_rollmean)
  }
})

test_that("blank_correct with blank = NULL uses first reads within groups", {
  d <- blank_correct(dplyr::group_by(two_runs(), run), n_reads = 2)
  w <- d[d$run == "r2" & d$plate_id == "Plate 2" & d$well == "002", ]
  expect_equal(w$blank_od, rep(1.25, 4))
  expect_s3_class(d, "grouped_df")
})

test_that("blank_correct takes blank wells from the same group", {
  blank <- data.frame(plate_id = c("Plate 1", "Plate 2"), well = "001")
  d <- blank_correct(dplyr::group_by(two_runs(), run), blank = blank)
  r1 <- d[d$run == "r1" & d$plate_id == "Plate 1" & d$well == "002", ]
  r2 <- d[d$run == "r2" & d$plate_id == "Plate 1" & d$well == "002", ]
  expect_equal(r1$blank_od, rep(0.1, 4))
  expect_equal(r2$blank_od, rep(1.1, 4))
  expect_equal(r2$od_corrected, c(0, 0.1, 0.4, 0.9), tolerance = 1e-8)
})

test_that("blank_correct matches group columns present in `blank`", {
  d <- dplyr::group_by(two_runs(), run)
  blank <- data.frame(
    run = c("r1", "r1", "r2", "r2"),
    plate_id = rep(c("Plate 1", "Plate 2"), 2),
    well = c("001", "001", "003", "001")
  )
  out <- blank_correct(d, blank = blank)
  w <- out[out$run == "r2" & out$plate_id == "Plate 1" & out$well == "002", ]
  expect_equal(w$blank_od, rep(1.1, 4))
  missing <- blank[blank$run == "r1", ]
  expect_error(blank_correct(d, blank = missing), "No blank well")
  bad <- data.frame(run = "r3", plate_id = "Plate 1", well = "001")
  expect_error(blank_correct(d, blank = bad), "not found")
})

test_that("flag functions obey groups", {
  d <- two_runs()
  d$od[d$run == "r2"] <- 0.5
  g <- dplyr::group_by(d, run)
  sat <- flag_od_range(g, saturation = 2)
  expect_false(any(sat$flag_saturated[sat$run == "r2"]))
  ng <- flag_no_growth(blank_correct(g))
  expect_true(all(ng$flag_no_growth[ng$run == "r2"]))
  expect_false(all(ng$flag_no_growth[ng$run == "r1"]))
})

test_that("pooled wells with repeated time points give a warning", {
  expect_warning(smooth_od(two_runs()), "same time")
  expect_warning(blank_correct(two_runs()), "same time")
  expect_warning(flag_no_growth(blank_correct(toy())), NA)
  expect_warning(smooth_od(dplyr::group_by(two_runs(), run)), NA)
})

test_that("rows with missing plate_id keep their own well key", {
  d <- toy()
  d$plate_id[d$well == "001" & d$plate_id == "Plate 1"] <- NA
  s <- smooth_od(d, window = 3)
  expect_equal(s$od_rollmean[is.na(s$plate_id)], rep(0.1, 4))
})

test_that("blank_correct validates n_reads", {
  expect_error(blank_correct(toy(), n_reads = 0), "single positive number")
  expect_error(blank_correct(toy(), n_reads = "a"), "single positive number")
})

test_that("smooth_od defaults to od_corrected when present", {
  s <- smooth_od(blank_correct(toy()))
  expect_true("od_corrected_rollmean" %in% names(s))
  expect_false("od_rollmean" %in% names(s))
  expect_true("od_rollmean" %in% names(smooth_od(toy())))
})

test_that("flag_no_growth gives NA for wells with no readings", {
  d <- blank_correct(toy())
  d$od_corrected[d$plate_id == "Plate 1" & d$well == "003"] <- NA
  f <- flag_no_growth(d)
  expect_true(all(is.na(f$flag_no_growth[
    f$plate_id == "Plate 1" & f$well == "003"
  ])))
})

# Tidyverse interface -----------------------------------------------------

test_that("od accepts a bare column name or a string", {
  d <- toy()
  d$signal <- d$od * 2
  bare <- smooth_od(d, od = signal)
  str <- smooth_od(d, od = "signal")
  expect_equal(bare$signal_rollmean, str$signal_rollmean)
  expect_equal(
    flag_od_range(d, saturation = 2, od = signal)$flag_saturated,
    flag_od_range(d, saturation = 2, od = "signal")$flag_saturated
  )
  expect_equal(
    blank_correct(d, od = signal)$od_corrected,
    blank_correct(d, od = "signal")$od_corrected
  )
  bc <- blank_correct(d)
  bc$alt <- bc$od_corrected
  expect_equal(
    flag_no_growth(bc, od = alt)$flag_no_growth,
    flag_no_growth(bc)$flag_no_growth
  )
})

test_that("od must select exactly one existing column", {
  expect_error(smooth_od(toy(), od = nope), "doesn't exist")
  expect_error(smooth_od(toy(), od = c(od, seconds)), "exactly one column")
  expect_error(blank_correct(toy(), od = c(od, seconds)), "exactly one column")
})

test_that(".by gives the same result as group_by()", {
  d <- two_runs()
  g <- dplyr::group_by(d, run)
  expect_equal(
    smooth_od(d, .by = run)$od_rollmean,
    smooth_od(g)$od_rollmean
  )
  expect_equal(
    blank_correct(d, .by = run)$blank_od,
    blank_correct(g)$blank_od
  )
  blank <- data.frame(plate_id = c("Plate 1", "Plate 2"), well = "001")
  expect_equal(
    blank_correct(d, blank = blank, .by = run)$blank_od,
    blank_correct(g, blank = blank)$blank_od
  )
  expect_equal(
    flag_od_range(d, saturation = 2, .by = run)$flag_saturated,
    flag_od_range(g, saturation = 2)$flag_saturated
  )
  expect_equal(
    flag_no_growth(blank_correct(d, .by = run), .by = run)$flag_no_growth,
    flag_no_growth(blank_correct(g))$flag_no_growth
  )
  expect_warning(smooth_od(d, .by = run), NA)
})

test_that(".by returns ungrouped data and cannot be combined with groups", {
  d <- two_runs()
  out <- smooth_od(d, .by = run)
  expect_false(dplyr::is_grouped_df(out))
  expect_s3_class(out, "tbl_df")
  expect_error(
    smooth_od(dplyr::group_by(d, run), .by = run),
    "grouped data frame"
  )
})

test_that("QC functions keep the input class", {
  df <- as.data.frame(toy())
  expect_identical(class(smooth_od(df)), "data.frame")
  expect_identical(class(blank_correct(df)), "data.frame")
  expect_identical(class(flag_od_range(df, saturation = 2)), "data.frame")
  expect_s3_class(smooth_od(toy()), "tbl_df")
})

test_that("blank accepts a logical expression on columns", {
  d <- blank_correct(toy(), blank = well == "001")
  ref <- blank_correct(
    toy(),
    blank = data.frame(plate_id = c("Plate 1", "Plate 2"), well = "001")
  )
  expect_equal(d$blank_od, ref$blank_od)
  expect_equal(d$od_corrected, ref$od_corrected)
})

test_that("blank expressions pick blanks within each group", {
  d <- blank_correct(two_runs(), blank = well == "001", .by = run)
  r2 <- d[d$run == "r2" & d$plate_id == "Plate 1" & d$well == "002", ]
  expect_equal(r2$blank_od, rep(1.1, 4))
  only_r1 <- function() {
    blank_correct(two_runs(), blank = well == "001" & run == "r1", .by = run)
  }
  expect_error(only_r1(), "No blank well")
})

test_that("blank expressions are validated", {
  expect_error(blank_correct(toy(), blank = od), "logical")
  expect_error(
    blank_correct(toy(), blank = c(TRUE, FALSE)),
    "one value per row"
  )
  expect_error(blank_correct(toy(), blank = well == "999"), "No blank well")
})

test_that("blank_correct overwrites earlier correction columns", {
  d <- blank_correct(toy())
  again <- blank_correct(d, blank = well == "001")
  expect_equal(sum(names(again) == "blank_od"), 1)
  expect_equal(again$blank_od[again$plate_id == "Plate 2"][1], 0.2)
})

# Review fixes ------------------------------------------------------------

test_that("blank wells work on a plain data.frame", {
  df <- as.data.frame(toy())
  ref <- blank_correct(toy(), blank = well == "001")
  expr <- blank_correct(df, blank = well == "001")
  expect_identical(class(expr), "data.frame")
  expect_equal(expr$blank_od, ref$blank_od)
  tbl <- blank_correct(
    df,
    blank = data.frame(plate_id = c("Plate 1", "Plate 2"), well = "001")
  )
  expect_equal(tbl$blank_od, ref$blank_od)
  expect_error(
    blank_correct(df, blank = well == "001" & plate_id == "Plate 1"),
    "No blank well given for plate: Plate 2"
  )
})

test_that("blank-not-found errors work for one-column tables", {
  nop <- as.data.frame(toy()[toy()$plate_id == "Plate 1", -1])
  expect_error(
    blank_correct(nop, blank = data.frame(well = c("001", "999"))),
    "not found in `data`: 999"
  )
})

test_that("blank = NULL can be passed through a variable", {
  wrapper <- function(x, b = NULL) blank_correct(x, blank = b)
  expect_equal(wrapper(toy())$blank_od, blank_correct(toy())$blank_od)
})

test_that("blank tables with columns outside the well key are rejected", {
  blank <- data.frame(run = "r1", plate_id = "Plate 1", well = "001")
  expect_error(
    suppressWarnings(blank_correct(two_runs(), blank = blank)),
    "not part of the well key"
  )
})

test_that("flag_no_growth hints at blank_correct for a bare od_corrected", {
  expect_error(flag_no_growth(toy(), od = od_corrected), "blank_correct")
})
