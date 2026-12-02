test_that("check_data_frame rejects non-data-frames", {
  expect_error(smooth_od(1:3), "must be a data frame")
  expect_error(
    plot_plate(list(hours = 1, well = "A01")),
    "must be a data frame"
  )
})

test_that("check_columns names the missing columns", {
  expect_error(smooth_od(toy()[c("well", "od")]), "missing column.*seconds")
  expect_error(plot_plate(toy()), "missing column.*hours")
})

test_that("check_file needs a single existing path", {
  expect_error(read_logphase_txt(c("a", "b")), "single string")
  expect_error(read_bioscreen(1), "single string")
  expect_error(read_synergy_endpoint("nope.xlsx"), "File not found")
})

test_that("check_number rejects non-numbers", {
  expect_error(
    flag_no_growth(blank_correct(toy()), min_rise = NA),
    "single number"
  )
})

test_that("select_one errors when the default column is absent", {
  d <- toy()
  d$od <- NULL
  d$signal <- 1
  expect_error(smooth_od(d), "missing column.*od")
  expect_no_error(smooth_od(d, od = signal))
})

test_that("blank_correct errors with no blank when data has no plate_id", {
  d <- toy()[toy()$plate_id == "Plate 1", -1]
  expect_error(blank_correct(d, blank = well == "999"), "No blank well found")
  expect_equal(
    blank_correct(d, blank = "001")$blank_od,
    rep(0.1, nrow(d))
  )
})

test_that("plot_plate works without plate_id", {
  d <- toy()[toy()$plate_id == "Plate 1", -1]
  d$hours <- d$seconds / 3600
  p <- plot_plate(d)
  expect_equal(p$labels$title, "plate")
})

test_that("format_keys joins key columns with |", {
  df <- data.frame(a = c("x", "y"), b = c(1, 2))
  expect_equal(format_keys(df), c("x|1", "y|2"))
})
