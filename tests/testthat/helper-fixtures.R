# Shared test fixtures

# Two plates of three wells: a blank, a growing well and a flat or odd well
toy <- function() {
  tibble::tibble(
    plate_id = rep(c("Plate 1", "Plate 2"), each = 12),
    well = rep(rep(c("001", "002", "003"), each = 4), times = 2),
    seconds = rep(c(0, 1200, 2400, 3600), times = 6),
    od = c(
      0.1,
      0.1,
      0.1,
      0.1, # blank
      0.1,
      0.2,
      0.5,
      1.0, # growing
      0.1,
      0.1,
      0.1,
      0.1, # flat
      0.2,
      0.2,
      0.2,
      0.2, # blank, plate 2
      0.2,
      0.3,
      0.9,
      2.5, # growing and saturated
      0.2,
      0.2,
      0.1,
      -0.1 # negative
    )
  )
}

# Two runs that reuse the same plate_id and well ids, as separate files do.
two_runs <- function() {
  a <- toy()
  b <- toy()
  b$od <- b$od + 1
  a$run <- "r1"
  b$run <- "r2"
  rbind(a, b)
}
