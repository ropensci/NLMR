#' nlm_mosaicfield
#'
#' @description Simulates a mosaic random field neutral landscape model.
#'
#' @param ncol [\code{numerical(1)}]\cr
#' Number of columns forming the raster.
#' @param nrow  [\code{numerical(1)}]\cr
#' Number of rows forming the raster.
#' @param resolution  [\code{numerical(1)}]\cr
#' Resolution of the raster in metres.
#' @param n [\code{numerical(1)}]\cr
#' Number of steps over which the mosaic random field algorithm is run.
#' Use \code{NA} with \code{infinit = TRUE} to simulate only the infinite field.
#' @param mosaic_mean [\code{numerical(1)}]\cr
#' Mean value of the mosaic displacement distribution
#' @param mosaic_sd [\code{numerical(1)}]\cr
#' Standard deviation of the mosaic displacement distribution
#' @param user_seed [\code{numerical(1)}]\cr
#' Set random seed for the simulation.
#' @param collect [\code{logical(1)}]\cr
#' The returned list includes a \code{SpatRaster} containing the cumulative field after each step
#' from 1 through \code{n}. These fields are not normalized by the number of
#' steps.
#' @param infinit [\code{logical(1)}]\cr
#' If \code{TRUE}, simulate a Gaussian field with fixed exponential spatial
#' correlation. \code{mosaic_mean} and \code{mosaic_sd} apply to the finite sum.
#' @param rescale [\code{logical(1)}]\cr
#' If \code{TRUE} (default), the values are rescaled between 0-1.
#'
#' @return SpatRaster or List with SpatRasters
#'
#' @references
#' \insertRef{schwabGeneralClassMosaic2017}{NLMR}
#'
#' \insertRef{BaddeleyEtAl2015}{NLMR}
#'
#' @examples
#' # simulate mosaic random field
#' mosaic_field <- nlm_mosaicfield(ncol = 100,
#'                                 nrow = 200,
#'                                 n = NA,
#'                                 infinit = TRUE,
#'                                 collect = FALSE)
#' \dontrun{
#' # visualize the NLM
#' terra::plot(mosaic_field)
#' }
#'
#' @aliases nlm_mosaicfield
#' @rdname nlm_mosaicfield
#'
#' @export
#'
nlm_mosaicfield <- function(ncol,
                            nrow,
                            resolution  = 1,
                            n           = 20,
                            mosaic_mean = 0.5,
                            mosaic_sd   = 0.5,
                            user_seed   = NULL,
                            collect     = FALSE,
                            infinit     = FALSE,
                            rescale     = TRUE) {

    # Check function arguments ----
    checkmate::assert_count(ncol, positive = TRUE)
    checkmate::assert_count(nrow, positive = TRUE)
    checkmate::assert_numeric(resolution)
    checkmate::assert_count(n, positive = TRUE, na.ok = TRUE)
    checkmate::assert_numeric(mosaic_mean)
    checkmate::assert_numeric(mosaic_sd)
    checkmate::assert_integerish(user_seed, len = 1, lower = 1, null.ok = TRUE)
    checkmate::assert_logical(collect)
    checkmate::assert_logical(infinit)
    checkmate::assert_logical(rescale)

    if (is.na(n) && !isTRUE(infinit)) {
      stop("n can be NA only when infinit = TRUE.", call. = FALSE)
    }

    if (!is.null(user_seed)) {
      set.seed(as.integer(user_seed))
    }

    mosaicfields_return <- list()

    if (!is.na(n)) {
      mosaicfield_result <- spatstat.random::rMosaicField(
        spatstat.random::rpoislinetess(4),
        stats::rnorm,
        dimyx = c(nrow, ncol),
        rgenargs = list(mean = mosaic_mean,
                        sd = mosaic_sd)
      )

      if (isTRUE(collect)) {
        mosaicfield_list <- list()
        mosaicfield_list[[1]] <- mosaicfield_result
      }

      for (i in seq_len(n)[-1L]) {
        mosaicfield_n <- spatstat.random::rMosaicField(
          spatstat.random::rpoislinetess(4),
          stats::rnorm,
          dimyx = c(nrow, ncol),
          rgenargs = list(mean = mosaic_mean,
                          sd = mosaic_sd)
        )

        mosaicfield_result <- mosaicfield_result + mosaicfield_n

        ### COLLECT STEPS IN LIST
        if (isTRUE(collect)) {
          mosaicfield_list[[i]] <- mosaicfield_result
        }
      }

      # coerce spatstat image to raster and set proper resolution ----
      mosaicfield_raster <- terra::rast(as.data.frame(mosaicfield_result), type = "xyz")

      terra::ext(mosaicfield_raster) <- c(
        0,
        terra::ncol(mosaicfield_raster) * resolution,
        0,
        terra::nrow(mosaicfield_raster) * resolution
      )

      # Rescale values to 0-1
      if (rescale == TRUE) {
        mosaicfield_raster <- util_rescale(mosaicfield_raster)
      }

      mosaicfields_return$mosaicfield_raster <- util_update_metadata(mosaicfield_raster)

      if (isTRUE(collect)) {
        mosaicfield_list <-
          lapply(seq_along(mosaicfield_list), function(i) {
            # coerce spatstat image list to raster and set proper resolution ----
            mosaicfield_list[[i]] <- terra::rast(
              as.data.frame(mosaicfield_list[[i]]),
              type = "xyz"
            )

            terra::ext(mosaicfield_list[[i]]) <- c(
              0,
              terra::ncol(mosaicfield_list[[i]]) * resolution,
              0,
              terra::nrow(mosaicfield_list[[i]]) * resolution
            )

            util_update_metadata(mosaicfield_list[[i]])
          })

        mosaicfields_brick <- terra::rast(mosaicfield_list)

        # Rescale values to 0-1
        if (rescale == TRUE) {
          mosaicfields_brick <- util_rescale(mosaicfields_brick)
        }

        mosaicfields_brick <- util_update_metadata(mosaicfields_brick)
        names(mosaicfields_brick) <-
          paste0("Step: ", seq_along(mosaicfield_list))
        mosaicfields_return$steps <- mosaicfields_brick
      }
    }

    if (isTRUE(infinit)) {
      # INFINITE STEPS:
      X <- spatstat.random::rLGCP(
        "exp",
        4,
        var = 1,
        dimyx = c(nrow, ncol),
        scale = .2,
        saveLambda = TRUE
      )
      mosaicfield_inf <- log(attr(X, "Lambda"))

      # coerce spatstat image to raster and set proper resolution ----
      mosaicfield_raster <- terra::rast(as.data.frame(mosaicfield_inf), type = "xyz")

      terra::ext(mosaicfield_raster) <- c(
        0,
        terra::ncol(mosaicfield_raster) * resolution,
        0,
        terra::nrow(mosaicfield_raster) * resolution
      )

      # Rescale values to 0-1
      if (rescale == TRUE) {
        mosaicfield_raster <- util_rescale(mosaicfield_raster)
      }


      mosaicfields_return$mosaicfield_inf <- util_update_metadata(mosaicfield_raster)
    }


    if (length(mosaicfields_return) == 1) {
      mosaicfields_return <- mosaicfields_return[[1]]
    }

    return(mosaicfields_return)
}
