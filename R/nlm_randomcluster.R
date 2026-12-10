#' nlm_randomcluster
#'
#' Simulates a random cluster nearest-neighbour neutral landscape.
#'
#' @param ncol [\code{integer(1)}]\cr
#' Number of columns forming the raster.
#' @param nrow  [\code{integer(1)}]\cr
#' Number of rows forming the raster.
#' @param resolution  [\code{numerical(1)}]\cr
#' Resolution of the raster in metres.
#' @param neighbourhood [\code{numerical(1)}]\cr
#' Clusters are defined using a set of neighbourhood structures,
#'  4 (Rook's or von Neumann neighbourhood) (default), 8 (Queen's or Moore neighbourhood).
#' @param p [\code{numerical(1)}]\cr
#' Probability, from 0 to 1, that a cell is initially selected to form a cluster.
#' @param ai Finite, non-negative weights with a positive sum for assigning cluster types.
#' This directly controls the number of types via the given length.
#' @param user_seed [\code{numerical(1)}]\cr
#' Set random seed for the simulation.
#' @param rescale [\code{logical(1)}]\cr
#' If \code{TRUE} (default), the values are rescaled between 0-1.
#'
#' @return SpatRaster with class labels, ranging from 0-1 if \code{rescale = TRUE}.
#'
#' @details
#' This is an adaptation of the modified random clusters algorithm by
#' Saura & Martínez-Millán (2000).
#' Each cluster is assigned a class at random using the weights in \code{ai}.
#' The final class proportions can vary between simulations.
#'
#'
#' @examples
#' # simulate random clustering
#' random_cluster <- nlm_randomcluster(ncol = 30, nrow = 30,
#'                                     p = 0.4,
#'                                     ai = c(0.25, 0.25, 0.5))
#' \dontrun{
#' # visualize the NLM
#' terra::plot(random_cluster)
#' }
#'
#' @references
#' Saura, S. & Martínez-Millán, J. (2000) Landscape patterns simulation with a
#' modified random clusters method. \emph{Landscape Ecology}, 15, 661 – 678.
#'
#' @aliases nlm_randomcluster
#' @rdname nlm_randomcluster
#'
#' @export
#'


nlm_randomcluster <- function(ncol, nrow,
                              resolution = 1,
                              p,
                              ai = c(0.5, 0.5),
                              neighbourhood = 4,
                              user_seed = NULL,
                              rescale = TRUE) {
  # Check function arguments ----
  checkmate::assert_count(ncol, positive = TRUE)
  checkmate::assert_count(nrow, positive = TRUE)
  checkmate::assert_number(resolution, finite = TRUE)
  checkmate::assert_true(resolution > 0)
  checkmate::assert_number(p, lower = 0, upper = 1)
  checkmate::assert_numeric(ai, lower = 0, finite = TRUE, min.len = 1, any.missing = FALSE)
  checkmate::assert_choice(neighbourhood, c(4, 8))
  checkmate::assert_int(user_seed, lower = 1, null.ok = TRUE)
  checkmate::assert_flag(rescale)

  total_weight <- sum(ai)
  if (!is.finite(total_weight) || total_weight <= 0) {
    stop("ai must sum to a finite positive value.")
  }

  if (!is.null(user_seed)) {
    set.seed(as.integer(user_seed))
  }

  # Step A - Create percolation map
  ranclumap <- nlm_percolation(ncol, nrow, resolution = resolution, prob = p)

  # Step B - Cluster identification (clustering of adjoining pixels)
  if (any(terra::values(ranclumap) == 1)) {
    ranclumap <- terra::ifel(ranclumap, 1, NA)
    ranclumap <- terra::patches(
      ranclumap,
      directions = neighbourhood,
      values = FALSE,
      zeroAsNA = TRUE,
      allowGaps = FALSE
    )

    # Step C - Assign a class to each cluster
    patch_ids <- terra::values(ranclumap)
    classes <- sample(seq_along(ai), max(patch_ids, na.rm = TRUE),
                      replace = TRUE, prob = ai)
    terra::values(ranclumap) <- classes[patch_ids]
  } else {
    terra::values(ranclumap) <- sample(seq_along(ai), terra::ncell(ranclumap),
                                     replace = TRUE, prob = ai)
  }

  # Step D - Filling the map
  # helperfuction to choose values
  fillit <- function(cid) {
    # get neighbour cells
    nbrs <- terra::adjacent(ranclumap, cid, directions = "queen", pairs = FALSE)
    # count neighbour values (exclude NA see Saura 2000 paper)
    vals <- table(stats::na.omit(terra::values(ranclumap)[nbrs]))
    # check if everything is NA
    if (!length(vals)) {
      # be a rebel get your own value
      fili <- sample(seq_along(ai), 1, prob = ai)
    }else{
      # if there is a majority be an prick and join the winning team
      fili <- as.integer(names(vals)[vals == max(vals)])
      if (length(fili) > 1) {
        # if there is a tie just join a faction
        fili <- sample(fili, 1)
      }
    }
    # choose your destiny
    return(fili)
  }

  # identify unfilled cells
  gaps <- dplyr::rowwise(tibble::tibble(
    ctf = (1:(ncol * nrow))[is.na(terra::values(ranclumap))]
    ))
  # get values for the gaps
  gaps <- dplyr::mutate(gaps, val = fillit(ctf))
  # feed it back in the map
  terra::values(ranclumap)[gaps$ctf] <- gaps$val

  # specify resolution ----
  terra::ext(ranclumap) <- c(
    0,
    terra::ncol(ranclumap) * resolution,
    0,
    terra::nrow(ranclumap) * resolution
  )

  # Rescale values to 0-1 ----
  if (rescale == TRUE) {
    ranclumap <- util_rescale(ranclumap)
  }

  ranclumap <- util_update_metadata(ranclumap)

  return(ranclumap)
}
