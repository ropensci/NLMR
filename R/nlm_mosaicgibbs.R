#' nlm_mosaicgibbs
#'
#' @description Simulate a Voronoi tessellation from points placed with a
#' minimum separation.
#'
#' @details
#' Points are placed by simple sequential inhibition, inspired by the
#' second method in \insertCiteOnly{gaucherelNeutralModelsPolygonal2008;textual}{NLMR}.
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
#' \insertRef{gaucherelNeutralModelsPolygonal2008}{NLMR}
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

  # Place Voronoi seed points with a minimum separation.
  x <- spatstat.random::rSSI(R, germs, win = spatstat.geom::owin(c(0, ncol), c(0, nrow)))
  if (spatstat.geom::npoints(x) < germs) {
    stop("Could not place all germs. Use fewer germs or a smaller R.", call. = FALSE)
  }

  # ... and randomly allocate attribute class (here point pattern mark)
  m <- sample(rep(1:patch_classes, length.out = germs))
  spatstat.geom::marks(x) <- m

  germ_points <- sf::st_as_sf(data.frame(x), coords = c("x", "y"))

  # compute the voronoi tessellation and clip
  bounding_box <- sf::st_as_sfc(sf::st_bbox(c(xmin = 0, ymin = 0, xmax = ncol, ymax = nrow)))
  voronoi_tess <-
    sf::st_voronoi(sf::st_union(germ_points), envelope = bounding_box)
  voronoi_tess <-
    sf::st_intersection(sf::st_buffer(sf::st_cast(voronoi_tess), 0), bounding_box)
  germ_ids <- sf::st_intersects(voronoi_tess, germ_points)
  if (length(germ_ids) != germs || any(lengths(germ_ids) != 1L)) {
    stop("Could not match Voronoi polygons to their germs.", call. = FALSE)
  }
  voronoi_tess <-
    sf::st_sf(
      value = germ_points$marks[unlist(germ_ids, use.names = FALSE)],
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

