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
function() {
  list(ok = TRUE, r_version = as.character(getRversion()))
}

#* Report reticulate's Python configuration and the one package in
#* requirements.txt. Errors if reticulate cannot bind to Python at all.
#* @get /python
function() {
  cfg  <- reticulate::py_config()
  toml <- reticulate::import("toml")

  # py_config() leaves fields NULL or empty depending on how Python was found,
  # and a NULL would silently vanish from the JSON. Report those as "(none)" so
  # an absent libpython is visible rather than merely missing from the response.
  fld <- function(x) if (is.null(x) || !length(x) || !nzchar(x[1])) "(none)" else as.character(x[1])

  list(
    python         = fld(cfg$python),          # interpreter Connect handed us
    libpython      = fld(cfg$libpython),       # the shared library, if any
    prefix         = fld(cfg$prefix),
    virtualenv     = fld(cfg$virtualenv),
    version_string = fld(cfg$version_string),
    toml_version   = toml$`__version__`
  )
}
