context("util_classify")

library(terra)

set.seed(4322)

test_that("landscape_classify returns SpatRaster for SpatRaster input", {
  x <- rast(ncol = 4, nrow = 3)
  values(x) <- runif(ncell(x))

  out <- landscape_classify(x, n = 3)

  expect_true(inherits(out, "SpatRaster"))
  values_out <- as.vector(terra::values(out, mat = FALSE))
  expect_true(all(is.na(values_out) | values_out %in% 1:3))
})

test_that("landscape_classify rejects non-SpatRaster input", {
  x <- matrix(runif(12), nrow = 3)

  expect_error(landscape_classify(x, n = 3), "only supports SpatRaster")
})

test_that("landscape_classify respects weighting for SpatRaster", {
  x <- rast(ncol = 4, nrow = 3)
  values(x) <- runif(ncell(x))

  out <- landscape_classify(x, weighting = c(0.5, 0.5))

  expect_true(inherits(out, "SpatRaster"))
  values_out <- as.vector(terra::values(out, mat = FALSE))
  expect_true(all(is.na(values_out) | values_out %in% 1:2))
})

test_that("landscape_classify keeps and labels a singleton Jenks class", {
  x <- rast(nrow = 1, ncol = 4, vals = c(0, 100, 101, 102))
  labels <- c("Low", "High")
  out <- landscape_classify(x, n = 2, level_names = labels)
  expect_equal(as.vector(values(out)), c(1L, 2L, 2L, 2L))
  expect_equal(terra::cats(out)[[1L]][[2L]], labels)
})

test_that("landscape_classify skips classes with zero weight", {
  x <- rast(nrow = 1, ncol = 4, nlyrs = 2, vals = c(1:4, rep(NA_real_, 4)))
  expect_warning(
    out <- landscape_classify(x, weighting = c(0, 0.5, 0, 0.5), level_names = letters[1:4]),
    NA
  )
  expect_equal(as.vector(values(out[[1L]])), c(2L, 2L, 4L, 4L))
  expect_equal(terra::cats(out)[[1L]][[2L]], c("b", "d"))
  expect_true(all(is.na(values(out[[2L]]))))
})

test_that("landscape_classify accepts real_land with mask", {
  x <- rast(ncol = 4, nrow = 3)
  values(x) <- runif(ncell(x))
  real_land <- rast(ncol = 4, nrow = 3)
  values(real_land) <- rep(c(1L, 2L, 3L, 2L), length.out = ncell(real_land))

  out <- landscape_classify(x, real_land = real_land, mask_val = 1)

  expect_true(inherits(out, "SpatRaster"))
  values_out <- as.vector(terra::values(out, mat = FALSE))
  expect_true(all(is.na(values_out) | values_out %in% 1:2))
  expect_true(any(is.na(values_out)))
})

test_that("landscape_classify requires matching geometry only when masking", {
  x <- rast(ncol = 4, nrow = 3, vals = 1:12)
  real_land <- rast(ncol = 5, nrow = 3, vals = rep(1:3, each = 5))

  out <- landscape_classify(x, real_land = real_land)
  expect_equal(values(out, mat = FALSE), rep(1:3, each = 4))
  expect_error(landscape_classify(x, real_land = real_land, mask_val = 1),
               "matching geometry")
})

test_that("landscape_classify handles tied and degenerate values", {
  tied <- rast(nrow = 1, ncol = 6, vals = c(0, 0, 1, 1, 2, NA))
  expect_equal(
    as.vector(values(landscape_classify(tied, n = 5), mat = FALSE)),
    c(1L, 1L, 2L, 2L, 3L, NA)
  )

  binary <- rast(nrow = 1, ncol = 3, vals = c(FALSE, TRUE, NA))
  expect_equal(
    as.vector(values(landscape_classify(binary, n = 2), mat = FALSE)),
    c(1L, 2L, NA)
  )

  negative <- rast(nrow = 1, ncol = 6,
                   vals = c(-4, -4, -2, -1, -1, NA))
  expect_equal(
    as.vector(values(landscape_classify(
      negative, weighting = c(0.5, 0.5)
    ), mat = FALSE)),
    c(1L, 1L, 2L, 2L, 2L, NA)
  )

  constant <- rast(nrow = 1, ncol = 3, vals = c(5, 5, NA))
  expect_equal(
    as.vector(values(landscape_classify(constant, n = 3), mat = FALSE)),
    c(1L, 1L, NA)
  )

  missing <- rast(nrow = 1, ncol = 3, vals = NA_real_)
  expect_true(all(is.na(values(landscape_classify(missing, n = 3)))))
})
