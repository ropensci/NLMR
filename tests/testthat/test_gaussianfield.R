context("nlm_gaussianfield")

test_that("nlm_gaussianfield returns a SpatRaster", {
  gaussian_field <- nlm_gaussianfield(
    ncol = 90, nrow = 30, autocorr_range = 75, mag_var = 0.4,
    user_seed = 249, rescale = FALSE
  )
  expect_s4_class(gaussian_field, "SpatRaster")
  expect_equal(dim(gaussian_field)[1:2], c(30, 90))
  expect_true(all(is.finite(terra::values(gaussian_field))))
})

test_that("nlm_gaussianfield produces the right number of rows", {
  gaussian_field <- nlm_gaussianfield(ncol = 9, nrow = 12)
  expect_equal(terra::nrow(gaussian_field), 12)
})

test_that("nlm_gaussianfield produces the right number of columns", {
  gaussian_field <- nlm_gaussianfield(ncol = 9, nrow = 12)
  expect_equal(terra::ncol(gaussian_field), 9)
})

test_that("nlm_gaussianfield gets smoother with larger autocorr_range", {
  short_range <- nlm_gaussianfield(
    ncol = 40, nrow = 40, autocorr_range = 3, mag_var = 1,
    nug = 0, mean = 0, user_seed = 1, rescale = FALSE
  )
  long_range <- nlm_gaussianfield(
    ncol = 40, nrow = 40, autocorr_range = 20, mag_var = 1,
    nug = 0, mean = 0, user_seed = 1, rescale = FALSE
  )

  lag1_cor <- function(x) {
    m <- terra::as.matrix(x, wide = TRUE)
    stats::cor(
      c(m[-1, , drop = FALSE], m[, -1, drop = FALSE]),
      c(m[-nrow(m), , drop = FALSE], m[, -ncol(m), drop = FALSE])
    )
  }

  expect_lt(lag1_cor(short_range), lag1_cor(long_range))
})

test_that("nlm_gaussianfield nugget increases short-scale variance", {
  smooth_field <- nlm_gaussianfield(
    ncol = 40, nrow = 40, autocorr_range = 10, mag_var = 1,
    nug = 0, mean = 0, user_seed = 1, rescale = FALSE
  )
  noisy_field <- nlm_gaussianfield(
    ncol = 40, nrow = 40, autocorr_range = 10, mag_var = 1,
    nug = 2, mean = 0, user_seed = 1, rescale = FALSE
  )

  lag1_variance <- function(x) {
    m <- terra::as.matrix(x, wide = TRUE)
    dx <- m[-1, , drop = FALSE] - m[-nrow(m), , drop = FALSE]
    dy <- m[, -1, drop = FALSE] - m[, -ncol(m), drop = FALSE]
    mean(c(dx^2, dy^2))
  }

  expect_gt(lag1_variance(noisy_field), lag1_variance(smooth_field))
})

test_that("nlm_gaussianfield reproduces a seeded narrow grid across resolutions", {
  set.seed(249)
  unit_grid <- nlm_gaussianfield(1, 2400, autocorr_range = 120000, nug = 0, user_seed = NA)
  field <- nlm_gaussianfield(
    1, 2400, resolution = 2, autocorr_range = 120000, nug = 0, user_seed = 249 - 1e-9
  )

  expect_equal(unname(as.vector(terra::ext(field))), c(0, 2, 0, 4800))
  expect_equal(terra::values(field), terra::values(unit_grid))
  expect_equal(range(terra::values(field)), c(0, 1))
})

test_that("Gaussian fields follow the exponential covariance along both axes", {
  set.seed(249)
  nearby_cells <- rbind(c(1, 1), c(2, 1), c(1, 2), c(2, 2), c(1, 3))

  # The small grid uses the direct fallback, while the larger grid uses the FFT.
  for (size in list(c(3, 4), c(30, 40))) {
    locations <- rbind(nearby_cells, size)
    distance <- sqrt(rowSums((locations - 1)^2))
    expected <- exp(-distance / 4)
    draws <- replicate(1000, {
      field <- simulate_gaussian_grid(size[1L], size[2L], autocorr_range = 4)
      field[locations]
    })
    observed <- stats::cov(t(draws))[1L, ]
    expect_lt(max(abs(observed - expected)), 0.15)
  }
})
