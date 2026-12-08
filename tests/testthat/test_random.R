# nolint start
context("nlm_random")

test_that("nlm_random returns a SpatRaster with a local CRS", {
  example_nlm_random <- nlm_random(ncol = 5, nrow = 3,
                                   user_seed = 12112026)
  expect_that(example_nlm_random, is_a("SpatRaster"))
  expect_identical(terra::crs(example_nlm_random), terra::crs(terra::rast(crs = "local")))
})

test_that("nlm_random produces the correct number of columns", {
  example_nlm_random <- nlm_random(ncol = 5, nrow = 3,
                                   user_seed = 12112026)
  expect_equal(terra::ncol(example_nlm_random), 5)
})

test_that("nlm_random produces the correct number of rows", {
  example_nlm_random <- nlm_random(ncol = 5, nrow = 3,
                                   user_seed = 12112026)
  expect_equal(terra::nrow(example_nlm_random), 3)
})

test_that("nlm_random produces more than 0 values", {
  example_nlm_random <- nlm_random(3, 3, user_seed = 12112026)
  expect_false(terra::ncell(example_nlm_random) == 0)
})

test_that("nlm_random produces values between zero and one", {
  example_nlm_random <- nlm_random(100, 100, rescale = FALSE,
                                   user_seed = 12112026)
  values <- terra::values(example_nlm_random)
  expect_true(all(values >= 0 & values <= 1))
})

test_that("nlm_random reproduces output with user_seed", {
  random_a <- nlm_random(ncol = 20, nrow = 20, user_seed = 123)
  random_b <- nlm_random(ncol = 20, nrow = 20, user_seed = 123)
  expect_equal(terra::values(random_a), terra::values(random_b))
})
# nolint end
