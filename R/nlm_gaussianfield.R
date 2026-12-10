#' nlm_gaussianfield
#'
#' @description Simulates a spatially correlated random field (Gaussian random
#' field) as a neutral landscape model.
#'
#' @param ncol [\code{numerical(1)}]\cr
#'  Number of columns forming the raster.
#' @param nrow  [\code{numerical(1)}]\cr
#'  Number of rows forming the raster.
#' @param resolution  [\code{numerical(1)}]\cr
#' Resolution of the raster in metres.
#' @param autocorr_range [\code{numerical(1)}]\cr
#'  Scale (in raster cells) of spatial autocorrelation.
#' @param mag_var [\code{numerical(1)}]\cr
#'  Magnitude of variation over the entire landscape.
#'  This is the variance of the spatially correlated field.
#' @param nug [\code{numerical(1)}]\cr
#'  Magnitude of fine-scale variation (independent cell-level variance).
#'  Smaller values lead to more homogeneous landscapes.
#' @param mean [\code{numerical(1)}]\cr
#'  Mean value over the field.
#' @param user_seed [\code{numerical(1)}]\cr
#'  Set random seed for the simulation.
#' @param rescale [\code{logical(1)}]\cr
#'  If \code{TRUE} (default), the values are rescaled between 0 and 1.
#'
#' @return A \code{SpatRaster}.
#'
#' @details
#' Gaussian random fields are a collection of random numbers on a spatially
#' discrete set of coordinates (landscape raster). Natural sciences often apply
#' them with spatial autocorrelation, meaning that distant cells tend to be
#' more distinct from one another than closer cells.
#'
#' @references
#' Dietrich, C. R., & Newsam, G. N. (1997). Fast and exact simulation of
#' stationary Gaussian processes through circulant embedding of the covariance
#' matrix. \emph{SIAM Journal on Scientific Computing}, 18(4), 1088–1107.
#' \doi{10.1137/S1064827592240555}.
#'
#' For an ecological example, see Kéry, M., & Royle, J. A. (2021).
#' Spatial models of distribution and abundance.
#' \emph{Applied Hierarchical Modeling in Ecology}, volume 2, section 9.2.
#' \doi{10.1016/B978-0-12-809585-0.00009-0}.
#'
#' @examples
#' # simulate random gaussian field
#' gaussian_field <- nlm_gaussianfield(ncol = 90, nrow = 90,
#'                                     autocorr_range = 60,
#'                                     mag_var = 8,
#'                                     nug = 5)
#'
#' \dontrun{
#' # visualize the NLM
#' terra::plot(gaussian_field)
#' }
#'
#' @aliases nlm_gaussianfield
#' @rdname nlm_gaussianfield
#'
#' @export
#'
nlm_gaussianfield <- function(
  ncol,
  nrow,
  resolution = 1,
  autocorr_range = 10,
  mag_var = 5,
  nug = 0.2,
  mean = 0.5,
  user_seed = NULL,
  rescale = TRUE
) {
  checkmate::assert_count(ncol, positive = TRUE)
  checkmate::assert_count(nrow, positive = TRUE)
  checkmate::assert_number(resolution, lower = 0, finite = TRUE)
  checkmate::assert_number(autocorr_range, lower = 0, finite = TRUE)
  checkmate::assert_true(autocorr_range > 0)
  checkmate::assert_number(mag_var, lower = 0, finite = TRUE)
  checkmate::assert_number(nug, lower = 0, finite = TRUE)
  checkmate::assert_number(mean, finite = TRUE)
  checkmate::assert_integerish(user_seed, len = 1, null.ok = TRUE)
  checkmate::assert_flag(rescale)

  ncol <- round(ncol)
  nrow <- round(nrow)
  extent <- c(0, ncol * resolution, 0, nrow * resolution)
  if (resolution == 0 || any(!is.finite(extent))) {
    stop("Raster width and height must be positive and finite.", call. = FALSE)
  }

  if (!is.null(user_seed) && !is.na(user_seed)) {
    set.seed(round(user_seed))
  }

  if (mag_var > 0) {
    field <- sqrt(mag_var) * simulate_gaussian_grid(nrow, ncol, autocorr_range)
  } else {
    field <- matrix(0, nrow, ncol)
  }
  if (nug > 0) {
    field <- field + stats::rnorm(length(field), sd = sqrt(nug))
  }

  if (rescale) {
    # Min-max scaling is invariant to the mean and preserves small spans.
    limits <- range(field)
    span <- limits[2L] - limits[1L]
    field <- field - limits[1L]
    if (span > 0) {
      field <- field / span
    }
  } else {
    field <- field + mean
  }

  out <- terra::rast(field)
  terra::ext(out) <- extent
  util_update_metadata(out)
}

simulate_gaussian_grid <- function(nrow, ncol, autocorr_range) {
  grid_size <- c(nrow, ncol)
  dimensions <- stats::nextn(ifelse(grid_size == 1L, 1L, 2 * grid_size))
  initial_long_side <- max(dimensions)
  cell_count <- prod(grid_size)
  small_grid <- cell_count <= 1024
  square_side <- 2048
  # For small grids, switch to direct sampling when its matrix is smaller.
  padding_limit <- if (small_grid) cell_count^2 else square_side^2
  padding_limit <- max(prod(dimensions), padding_limit)

  while (prod(dimensions) <= padding_limit) {
    row_lags <- seq_len(dimensions[1L]) - 1
    col_lags <- seq_len(dimensions[2L]) - 1
    row_lags <- pmin(row_lags, dimensions[1L] - row_lags)
    col_lags <- pmin(col_lags, dimensions[2L] - col_lags)
    distance <- sqrt(outer(row_lags^2, col_lags^2, "+"))
    eigenvalues <- Re(stats::fft(exp(-distance / autocorr_range)))
    fft_cells <- length(eigenvalues)
    tolerance <- 10 * .Machine$double.eps * max(eigenvalues)

    if (min(eigenvalues) >= -tolerance) {
      # Clip round-off before filtering real Gaussian white noise.
      noise <- matrix(stats::rnorm(fft_cells), dimensions[1L], dimensions[2L])
      spectrum <- sqrt(pmax(eigenvalues, 0)) * stats::fft(noise)
      field <- Re(stats::fft(spectrum, inverse = TRUE)) / fft_cells
      return(field[seq_len(nrow), seq_len(ncol), drop = FALSE])
    }

    short_side <- 2 * min(dimensions)
    long_side <- max(dimensions)
    if (!small_grid && short_side * long_side > padding_limit) {
      # Use a square when it fits, or fill the budget along the shorter axis.
      long_side <- max(initial_long_side, square_side)
      short_sizes <- seq_len(floor(padding_limit / long_side))
      short_side <- max(short_sizes[stats::nextn(short_sizes) == short_sizes])
      if (all(sort(dimensions) == c(short_side, long_side))) {
        break
      }
    }
    dimensions[order(dimensions)] <- c(short_side, long_side)
  }

  if (small_grid) {
    return(simulate_gaussian_grid_direct(nrow, ncol, autocorr_range))
  }

  stop(
    "Could not construct a positive semidefinite covariance embedding ",
    "within the padding limit. Try a smaller autocorr_range.",
    call. = FALSE
  )
}

simulate_gaussian_grid_direct <- function(nrow, ncol, autocorr_range) {
  cells <- expand.grid(row = seq_len(nrow), column = seq_len(ncol))
  distance <- as.matrix(stats::dist(cells))
  covariance <- exp(-distance / autocorr_range)
  decomposition <- eigen(covariance, symmetric = TRUE)
  # Clip negative eigenvalues introduced by roundoff.
  weights <- sqrt(pmax(decomposition$values, 0))
  noise <- stats::rnorm(length(weights))
  matrix(decomposition$vectors %*% (weights * noise), nrow, ncol)
}
