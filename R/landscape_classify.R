#' landscape_classify
#'
#' @description  Classify continuous landscapes into landscapes with discrete classes
#'
#' @details
#' Mode 1: Calculate the optimum breakpoints using Jenks natural
#'     breaks optimization, the number of classes is determined with `n`.
#'     The Jenks optimization seeks to minimize the variance within categories,
#'     while maximizing the variance between categories.
#'
#' Mode 2: Class codes correspond to positions in the weighting vector.
#'     Classes with zero weight are skipped.
#'     Use \code{level_names} to give the classes text labels.
#'     Weights are divided by their sum to get class proportions.
#'
#' Mode 3: For a given 'real' landscape the number of classes and the weightings are
#'     extracted and used to classify the given landscape (any given weighting parameter is
#'     overwritten in this case!). If an optional mask value is given the corresponding
#'     class from the 'real' landscape is cut from the landscape beforehand.
#'
#' Missing values are preserved. Tied values remain in the same class, so the
#' result can contain fewer classes than requested.
#'
#' @param x SpatRaster
#' @param n Number of classes
#' @param weighting Vector of finite, non-negative weights with a positive sum.
#' @param level_names Character vector of labels indexed by class code.
#' @param real_land SpatRaster with real landscape (see details)
#' @param mask_val Value to mask (refers to real_land).
#' When masking, \code{x} and \code{real_land} must have matching geometry.
#'
#' @return SpatRaster
#'
#' @examples
#' fractal_landscape <- nlm_fbm(20, 20, user_seed = 1)
#' gradient_landscape <- nlm_planargradient(20, 20, direction = 90)
#'
#' # Mode 1
#' landscape_classify(fractal_landscape,
#'                    n = 3,
#'                    level_names = c("Land Use 1", "Land Use 2", "Land Use 3"))
#'
#' # Mode 2
#' landscape_classify(fractal_landscape,
#'                    weighting = c(0.5, 0.25, 0.25),
#'                    level_names = c("Land Use 1", "Land Use 2", "Land Use 3"))
#'
#' # Mode 3
#' real_land <- landscape_classify(gradient_landscape,
#'                                 n = 3,
#'                                 level_names = c("Land Use 1", "Land Use 2", "Land Use 3"))
#'
#' fractal_landscape_real <- landscape_classify(fractal_landscape, real_land = real_land)
#' fractal_landscape_mask <- landscape_classify(fractal_landscape, real_land = real_land, mask_val = 1)
#'
#' \dontrun{
#' landscapes <- c(fractal_landscape, real_land, fractal_landscape_real,
#'                 fractal_landscape_mask)
#' names(landscapes) <- c("NLM", "Reference", "Classified", "Masked")
#' terra::plot(landscapes)
#' }
#'
#' @aliases landscape_classify
#' @rdname landscape_classify
#'
#' @export
landscape_classify <- function(x,
                               n = NULL,
                               weighting = NULL,
                               level_names = NULL,
                               real_land = NULL,
                               mask_val = NULL) {

  if (!inherits(x, "SpatRaster")) {
    stop("landscape_classify() only supports SpatRaster inputs.")
  }

  if (!is.null(n)) {
    checkmate::assert_count(n, positive = TRUE)
  }
  if (!is.null(weighting)) {
    checkmate::assert_numeric(weighting, lower = 0, finite = TRUE,
                              min.len = 1, any.missing = FALSE)
  }
  if (!is.null(level_names)) {
    checkmate::assert_character(level_names, min.len = 1, any.missing = FALSE)
  }
  if (!is.null(mask_val)) {
    checkmate::assert_numeric(mask_val, len = 1, any.missing = FALSE)
  }

  if (!is.null(real_land) && !inherits(real_land, "SpatRaster")) {
    stop("real_land must be a SpatRaster object.")
  }

  if (!is.null(weighting) && !is.null(n)) {
    warning("If both n and weighting are used, landscape_classify() will use weighting.")
  }

  if (!is.null(real_land)) {
    if (!is.null(mask_val)) {
      if (!terra::compareGeom(x, real_land, stopOnError = FALSE)) {
        stop("x and real_land must have matching geometry when masking.")
      }
      x <- terra::mask(x, real_land, maskvalues = mask_val)
    }

    real_vals <- as.vector(terra::values(real_land, mat = FALSE))
    if (!is.null(mask_val)) {
      real_vals <- real_vals[real_vals != mask_val]
    }
    real_vals <- real_vals[!is.na(real_vals)]
    if (length(real_vals) == 0) {
      stop("real_land contains no values after masking.")
    }
    weighting <- as.numeric(table(real_vals) / sum(table(real_vals)))
    x <- .classify_spatraster(x, weighting)

  } else {
    if (is.null(weighting)) {
      if (is.null(n)) {
        stop("Either n, weighting, or real_land must be supplied.")
      }
      values_x <- as.numeric(terra::values(x, mat = FALSE))
      x_vals <- values_x[!is.na(values_x)]
      if (length(x_vals) == 0) {
        return(x)
      }
      breaks <- .getJenksBreaks(x_vals, n)
      if (length(breaks) == 1) {
        breaks <- c(-Inf, Inf)
      }
      terra::values(x) <- as.integer(base::cut(values_x,
                                               breaks = breaks,
                                               include.lowest = TRUE,
                                               labels = FALSE))
    } else {
      x <- .classify_spatraster(x, weighting)
    }
  }

  if (!is.null(level_names)) {
    class_ids <- terra::values(x)
    for (layer in seq_len(ncol(class_ids))) {
      ids <- sort(unique(class_ids[, layer]))
      if (!length(ids)) {
        next
      }
      if (any(ids > length(level_names))) {
        stop("level_names must include an entry for each class ID used.")
      }
      categories <- data.frame(ID = ids, label = level_names[ids])
      names(categories)[2L] <- names(x)[layer]
      x <- terra::categories(x, layer = layer, value = categories)
    }
  }

  x
}

.classify_spatraster <- function(x, weighting){

  # Calculate cum. proportions and boundary values ----
  cumulative_proportions <- util_w2cp(weighting)
  x_vals <- as.vector(terra::values(x, mat = FALSE))

  if (all(is.na(x_vals))) {
    return(x)
  }

  classes <- which(diff(c(0, cumulative_proportions)) > 0)
  limits <- cumulative_proportions[classes]
  boundaries <- util_calc_boundaries(x_vals, limits[-length(limits)])
  intervals <- findInterval(x_vals, boundaries, left.open = TRUE)
  terra::values(x) <- classes[intervals + 1L]

  x

}

.getJenksBreaks <- function(var, k) {

  if (any(!is.finite(var))) {
    stop("Jenks classification requires finite values.")
  }
  n_unique <- length(unique(var))
  if (n_unique == 0) {
    return(numeric())
  }

  # Each Jenks class needs at least one distinct value.
  k <- min(k, n_unique)
  d <- sort(var)
  breaks <- rcpp_get_jenksbreaks(d, k)
  breaks[1L] <- -Inf
  unique(breaks)
}

util_w2cp <- function(weighting) {
  total <- sum(weighting)
  if (!is.finite(total) || total <= 0) {
    stop("weighting must sum to a finite positive value.")
  }
  cumsum(weighting / total)
}

# util_calc_boundaries
# 
# @description Determine upper class boundaries for classification of a vector with values ranging 0-1 based upon an
# vector of cumulative proportions.
# 
# @param x vector of data values.
# @param cumulative_proportions Vector of class cumulative proportions, as generated by `w2cp`.
# 
# 
# @return Numerical vector with boundaries for matrix classification
# 
# 
# @examples
# x <- matrix(runif(100,0,1),10,10)
# y <- util_w2cp(c(0.5, 0.25, 0.25)) #cumulative proportion
# util_calc_boundaries(x,y)

util_calc_boundaries <- function(x, cumulative_proportions) {

  # remove na (e.g. if cells are masked from classify)
  if (any(is.na(x))) {
      x <- x[!is.na(x)]
  }

  # Get number of cells  ----
  n_cells <- length(x)

  # Use number of cells to find index of upper boundary element ----
  boundary_indexes <- as.integer((cumulative_proportions * n_cells))
  boundary_indexes <- pmax(1L, pmin(length(x), boundary_indexes))

  # Get boundary values ----
  boundary_values <- sort(as.vector(x))[boundary_indexes]

  return(boundary_values)
}
