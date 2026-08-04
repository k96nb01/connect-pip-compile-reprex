# Minimal Posit Connect content that is both R and Python.
#
# The point of this content is the *build*, not the endpoints. Connect runs a
# separate Python build job for any bundle whose manifest declares a Python
# environment, and that job generates a lockfile from requirements.txt before
# it installs anything. That lockfile step is what fails.

library(plumber)

#* @apiTitle pip-compile reprex
#* @apiDescription Two endpoints. /echo needs only R, so it answers even when
#* the Python environment is missing. /python needs the environment Connect
#* builds from requirements.txt, so it is the one that proves the build worked.

#* Health check. Pure R, no Python involved.
#* @get /echo
function() {
  list(ok = TRUE, r_version = as.character(getRversion()))
}

#* Report the Python interpreter and the single package in requirements.txt.
#* @get /python
function() {
  toml <- reticulate::import("toml")
  list(
    python       = reticulate::py_config()$version_string,
    toml_version = toml$`__version__`
  )
}
