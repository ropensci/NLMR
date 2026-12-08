#' nlm_fbm
#'
#' @description Creates a two-dimensional fractional Brownian motion neutral landscape model.
#'
#' @param ncol [\code{numerical(1)}]\cr
#'  Number of columns forming the raster.
#' @param nrow  [\code{numerical(1)}]\cr
#'  Number of rows forming the raster.
#' @param resolution  [\code{numerical(1)}]\cr
#' Resolution of the raster in metres.
#' @param fract_dim [\code{numerical(1)}]\cr
#' Smoothness parameter in (0, 2].
#' @param user_seed [\code{numerical(1)}]\cr
#'  Set random seed for the simulation.
#' @param rescale [\code{logical(1)}]\cr
#'  If \code{TRUE} (default), the values are rescaled between 0 and 1.
#' @param ... Additional arguments are ignored.
#'
#' @details
#' Neutral landscapes are generated using fractional Brownian motion,
#' an extension of Brownian motion in which the amount of correlation between
#' steps is controlled by \code{fract_dim}.
#' A high value of \code{fract_dim} produces a smooth surface, while a low
#' value produces a rough one.
#' At \code{fract_dim = 2}, the surface is a plane with random slopes.
#' When \code{rescale = FALSE}, the upper-left cell is zero and the variance
#' of the difference between two cells at distance \eqn{d} (in cells) is
#' \eqn{2 d^\alpha}, where \eqn{\alpha} is \code{fract_dim}.
#'
#' @return A \code{SpatRaster}.
#'
#' @examples
#' # simulate fractional Brownian motion
#' fbm_raster <- nlm_fbm(ncol = 20, nrow = 30, fract_dim = 0.8)
#'
#' \dontrun{
#' # visualize the NLM
#' terra::plot(fbm_raster)
#' }
#'
#' @references
#' Travis, J.M.J. & Dytham, C. (2004). A method for simulating patterns of
#' habitat availability at static and dynamic range margins. \emph{Oikos} , 104, 410–416.
#'
#' Stein, M. L. (2002). Fast and exact simulation of fractional Brownian
#' surfaces. \emph{Journal of Computational and Graphical Statistics}, 11(3),
#' 587–599. \doi{10.1198/106186002466}.
#'
#' @aliases nlm_fbm
#' @rdname nlm_fbm
#'
#' @export
#'

nlm_fbm <- function(ncol,
                    nrow,
                    resolution = 1,
                    fract_dim = 1,
                    user_seed = NULL,
                    rescale = TRUE,
                    ...) {
  checkmate::assert_count(ncol, positive = TRUE)
  checkmate::assert_count(nrow, positive = TRUE)
  checkmate::assert_number(resolution, lower = 0, finite = TRUE)
  checkmate::assert_integerish(user_seed, len = 1, null.ok = TRUE)
  checkmate::assert_flag(rescale)

  if (!checkmate::test_number(fract_dim, upper = 2) || fract_dim <= 0) {
    stop("fract_dim must be a number in (0, 2].", call. = FALSE)
  }

  ncol <- round(ncol)
  nrow <- round(nrow)
  extent <- c(0, ncol * resolution, 0, nrow * resolution)
  if (resolution == 0 || any(!is.finite(extent))) {
    stop("Raster width and height must be positive and finite.", call. = FALSE)
  }

  if (!is.null(user_seed) && !is.na(user_seed)) {
    set.seed(round(user_seed))
  }

  field <- simulate_fbm(nrow, ncol, fract_dim)
  if (rescale) {
    limits <- range(field)
    if (limits[1L] < limits[2L]) {
      field <- (field - limits[1L]) / diff(limits)
    }
  }

  out <- terra::rast(field)
  terra::ext(out) <- extent
  util_update_metadata(out)
}

simulate_fbm <- function(nrow, ncol, alpha) {
  diameter <- sqrt((nrow - 1)^2 + (ncol - 1)^2)
  if (diameter == 0) {
    return(matrix(0, 1, 1))
  }
  if (alpha == 2) {
    return(simulate_fbm_plane(nrow, ncol))
  }

  # Stein uses a wider covariance taper for smoother fields.
  radius <- if (alpha <= 1.5) 1 else 2
  beta <- if (radius == 1) 0 else alpha * (2 - alpha) / 18
  c2 <- alpha / 2 - 2 * beta

  # Fit the covariance radius on both sides of zero in the FFT grid.
  side <- stats::nextn(2 * ceiling(radius * diameter))
  fft_dims <- ifelse(c(nrow, ncol) == 1L, 1L, side)
  fft_cells <- prod(fft_dims)
  if (fft_cells > .Machine$integer.max) {
    stop("The fBm embedding is too large for the FFT.", call. = FALSE)
  }

  weights <- Re(stats::fft(fbm_covariance(fft_dims, diameter, alpha, radius, beta)))
  if (min(weights) < -10 * .Machine$double.eps * max(weights)) {
    stop("The fBm embedding has negative FFT weights.", call. = FALSE)
  }

  # Clip round-off and draw the stationary field in the Fourier domain.
  weights <- sqrt(pmax(weights, 0) / fft_cells)
  noise <- complex(
    real = stats::rnorm(fft_cells, sd = weights),
    imaginary = stats::rnorm(fft_cells, sd = weights)
  )
  dim(noise) <- fft_dims
  field <- Re(stats::fft(noise)[seq_len(nrow), seq_len(ncol), drop = FALSE])

  # Anchor the field, add the independent plane, and restore cell-scale distances.
  plane <- sqrt(c2) / diameter * simulate_fbm_plane(nrow, ncol)
  (field - field[1L, 1L] + plane) * diameter^(alpha / 2)
}

fbm_covariance <- function(fft_dims, diameter, alpha, radius, beta) {
  # Evaluate the unique lags, then mirror them for the FFT.
  row_lags <- seq_len(fft_dims[1L]) - 1L
  col_lags <- seq_len(fft_dims[2L]) - 1L
  row_lags <- pmin(row_lags, fft_dims[1L] - row_lags)
  col_lags <- pmin(col_lags, fft_dims[2L] - col_lags)
  distance <- sqrt(outer(
    (unique(row_lags) / diameter)^2, (unique(col_lags) / diameter)^2, "+"
  ))

  gap <- 2 - alpha
  # Cap distances at 1 for the inner formula, then apply the taper beyond 1.
  d <- pmin(distance, 1)
  # Use expm1 to keep d^2 - d^alpha accurate near alpha = 2.
  covariance <- beta + (gap / 2 + 2 * beta) * (1 - d^2) +
    d^alpha * expm1(gap * log(d))

  outside <- distance > 1
  d <- distance[outside]
  covariance[outside] <- beta * pmax(radius - d, 0)^3 / d

  covariance[row_lags + 1L, col_lags + 1L, drop = FALSE]
}

simulate_fbm_plane <- function(nrow, ncol) {
  slopes <- sqrt(2) * stats::rnorm(2)
  outer(slopes[1L] * (seq_len(nrow) - 1), slopes[2L] * (seq_len(ncol) - 1), "+")
}
