#' nlm_mosaicgibbs
#'
#' @description Simulate a neutral landscape model using the Gibbs algorithm introduced in Gaucherel (2008).
#'
#' @details
#' \code{nlm_mosaicgibbs} offers the second option of simulating a neutral landscape model
#' described in Gaucherel (2008).
#' The method works like the tessellation method (\code{nlm_mosaictess}),
#' with germs placed by simple sequential inhibition.
#'
#' @param ncol [\code{numerical(1)}]\cr
#' Number of columns forming the raster.
#' @param nrow  [\code{numerical(1)}]\cr
#' Number of rows forming the raster.
#' @param resolution  [\code{numerical(1)}]\cr
#' Resolution of the raster in metres.
#' @param germs [\code{numerical(1)}]\cr
#' Number of points used to form the Voronoi polygons (at least two).
#' Each point defines a polygon covering the part of the landscape closest to it.
#' @param R [\code{numerical(1)}]\cr
#' Non-negative minimum separation between germs, measured in grid cells.
#' @param patch_classes [\code{numerical(1)}]\cr
#' Number of classes for germs, between 1 and \code{germs}.
#' @param user_seed [\code{numerical(1)}]\cr
#' Set random seed for the simulation.
#' @param rescale [\code{logical(1)}]\cr If \code{TRUE} (default), the values
#'                are rescaled between 0-1.
#' @return SpatRaster
#'
#' @examples
#' # simulate polygonal landscapes
#' mosaicgibbs <- nlm_mosaicgibbs(ncol = 40,
#'                               nrow = 30,
#'                               germs = 20,
#'                               R = 0.02,
#'                               patch_classes = 12)
#'
#' \dontrun{
#' # visualize the NLM
#' terra::plot(mosaicgibbs)
#' }
#'
#' @references
#' Gaucherel, C. (2008) Neutral models for polygonal landscapes with linear
#' networks. \emph{Ecological Modelling}, 219, 39 - 48.
#'
#' @aliases nlm_mosaicgibbs
#' @rdname nlm_mosaicgibbs
#'
#' @export
#'

nlm_mosaicgibbs <- function(ncol,
                            nrow,
                            resolution = 1,
                            germs,
                            R,
                            patch_classes,
                            user_seed = NULL,
                            rescale = TRUE) {

  # Check function arguments ----
  checkmate::assert_count(ncol, positive = TRUE)
  checkmate::assert_count(nrow, positive = TRUE)
  checkmate::assert_number(resolution, finite = TRUE)
  checkmate::assert_true(resolution > 0)
  checkmate::assert_int(germs, lower = 2, tol = 0)
  checkmate::assert_number(R, lower = 0, finite = TRUE)
  checkmate::assert_int(patch_classes, lower = 1, upper = germs, tol = 0)
  checkmate::assert_int(user_seed, lower = 1, null.ok = TRUE)
  checkmate::assert_flag(rescale)

  if (!is.null(user_seed)) {
    set.seed(as.integer(user_seed))
  }

  # create point pattern (germs); step 2 in section 2.2 of Gauchel 2008
  x <- spatstat.random::rSSI(R, germs, win = spatstat.geom::owin(c(0, ncol), c(0, nrow)))
  if (spatstat.geom::npoints(x) < germs) {
    stop("Could not place all germs. Use fewer germs or a smaller R.", call. = FALSE)
  }

  # ... and randomly allocate attribute class (here point pattern mark)
  m <- sample(rep(1:patch_classes, length.out = germs))
  spatstat.geom::marks(x) <- m

  # Coerce to SpatialPointsDataFrame to preserve marks for interpolation ----
  strauss_points <- sf::st_as_sf(data.frame(x), coords = c("x", "y"))

  # compute the voronoi tessellation and clip
  bounding_box <- sf::st_as_sfc(sf::st_bbox(c(xmin = 0, ymin = 0, xmax = ncol, ymax = nrow)))
  voronoi_tess <-
    sf::st_voronoi(sf::st_union(strauss_points), envelope = bounding_box, dTolerance = 0.1)
  voronoi_tess <-
    sf::st_intersection(sf::st_buffer(sf::st_cast(voronoi_tess), 0), bounding_box)
  voronoi_tess <-
    sf::st_sf(
      value = strauss_points$marks,
      geometry = sf::st_sfc(voronoi_tess)
    )

  # rasterize ----
  r <- terra::rast(
    ncol = ncol,
    nrow = nrow,
    xmin = 0,
    xmax = ncol,
    ymin = 0,
    ymax = nrow
  )
  r <- terra::rasterize(terra::vect(voronoi_tess), r, field = "value", fun = "sum")

  # specify resolution ----
  terra::ext(r) <- c(0,
                     terra::ncol(r) * resolution,
                     0,
                     terra::nrow(r) * resolution)

  # Rescale values to 0-1 ----
  if (rescale == TRUE) {
    r <- util_rescale(r)
  }

  r <- util_update_metadata(r)

  return(r)
}

