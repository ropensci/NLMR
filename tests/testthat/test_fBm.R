context("nlm_fbm")

fbm_raster <- nlm_fbm(ncol = 9, nrow = 12, fract_dim = 0.5)

test_that("nlm_fbm behaves like it should", {
  expect_s4_class(fbm_raster, "SpatRaster")
})

test_that("nlm_fbm produces the right number of rows", {
  expect_equal(terra::nrow(fbm_raster), 12)
})

test_that("nlm_fbm produces the right number of columns", {
  expect_equal(terra::ncol(fbm_raster), 9)
})

test_that("nlm_fbm is less correlated for small fract_dim", {
  fbm_rough <- nlm_fbm(
    ncol = 40, nrow = 40, fract_dim = 0.01, user_seed = 1, rescale = FALSE
  )
  fbm_smooth <- nlm_fbm(
    ncol = 40, nrow = 40, fract_dim = 1.99, user_seed = 1, rescale = FALSE
  )

  lag1_cor <- function(x) {
    m <- terra::as.matrix(x, wide = TRUE)
    stats::cor(
      c(m[-1, , drop = FALSE], m[, -1, drop = FALSE]),
      c(m[-nrow(m), , drop = FALSE], m[, -ncol(m), drop = FALSE])
    )
  }

  expect_lt(lag1_cor(fbm_rough), lag1_cor(fbm_smooth))
})
