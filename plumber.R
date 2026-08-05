# Minimal Posit Connect content that is both R and Python.
#
# The point of this content is the *build*, not the endpoints. Connect runs a
# separate Python build job for any bundle whose manifest declares a Python
# environment, and that job generates a lockfile from requirements.txt before
# it installs anything. That lockfile step is what fails.
#
# The /python endpoint doubles as a reticulate diagnostic -- see the README
# section "Using /python as a reticulate probe". Note that it touches reticulate
# LAZILY, inside the endpoint, rather than at the top level. That is deliberate:
# content which initialises reticulate at startup dies outright on a server whose
# Python has no shared library, whereas this still starts and serves /echo, so
# the failure is isolated to one route instead of taking the process down.

library(plumber)

#* @apiTitle pip-compile reprex
#* @apiDescription Two endpoints. /echo needs only R, so it answers even when
#* the Python environment is missing or unusable. /python needs the environment
#* Connect builds from requirements.txt, so it is the one that proves the build
#* worked, and it reports enough of reticulate's configuration to diagnose a
#* missing libpython.

#* Health check. Pure R, no Python involved.
#* @get /echo
#* @serializer unboxedJSON
function() {
  list(ok = TRUE, r_version = as.character(getRversion()))
}

#* Report reticulate's Python configuration, and separately whether reticulate
#* can actually bind to that Python. Answers in both cases.
#* @get /python
#* @serializer unboxedJSON
function() {
  # py_discover_config() INSPECTS without initialising Python, so it still
  # answers on a host where reticulate cannot bind -- which is precisely the
  # case worth diagnosing. py_config() is the wrong call here: it runs
  # ensure_python_initialized() first, so on a Python with no shared library it
  # throws instead of telling you where it looked.
  disc <- tryCatch(reticulate::py_discover_config(), error = function(e) e)

  # Fields are frequently NULL -- libpython especially, which is the whole point
  # -- and a NULL would silently vanish from the JSON. Report "(none)" so an
  # absent libpython is a visible value rather than a missing key.
  fld <- function(x) {
    if (is.null(x) || !length(x)) return("(none)")
    x <- as.character(x)[1]
    if (is.na(x) || !nzchar(x)) "(none)" else x
  }

  discovered <- if (inherits(disc, "error")) {
    list(error = conditionMessage(disc))
  } else {
    list(
      python         = fld(disc$python),      # interpreter reticulate would use
      libpython      = fld(disc$libpython),   # "(none)" => not found: the bug
      prefix         = fld(disc$prefix),
      virtualenv     = fld(disc$virtualenv),
      version_string = fld(disc$version_string)
    )
  }

  # Now the actual bind. This is what fails on a server whose Python was built
  # without --enable-shared, and it is reported rather than thrown so that the
  # discovery block above still reaches the caller.
  bound <- tryCatch(
    list(ok = TRUE, toml_version = reticulate::import("toml")$`__version__`),
    error = function(e) list(ok = FALSE, error = conditionMessage(e))
  )

  list(
    discovered          = discovered,
    reticulate_can_bind = isTRUE(bound$ok),
    toml_version        = if (isTRUE(bound$ok)) bound$toml_version else "(unavailable)",
    bind_error          = if (isTRUE(bound$ok)) "(none)" else bound$error
  )
}
