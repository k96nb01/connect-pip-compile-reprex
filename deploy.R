# Publish the reprex. Run from the repository root, in an R session whose
# working directory is this folder.
#
# Set your own server and account first. `rsconnect::accounts()` lists the
# servers and accounts already registered in your session.
#
# There is deliberately no `forceUpdate = TRUE` here. Without it, rsconnect
# creates new content rather than overwriting anything that already exists.

rsconnect::deployAPI(
  api      = ".",
  server   = "<your-connect-server>",
  account  = "<your-account>",
  appName  = "pip-compile-reprex",
  appTitle = "pip-compile reprex",
  python   = ".venv/bin/python"
)
