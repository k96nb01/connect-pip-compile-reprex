# Publish the reprex. Run from the repository root, in an R session whose
# working directory is this folder.
#
# ---------------------------------------------------------------------------
# FIRST TIME ON THIS MACHINE: register the server and an API key.
#
# `deployAPI()` looks your account up in a LOCAL registry that rsconnect keeps
# per machine. If nothing is registered there, it fails with
#
#   Can't find account with `name` = "..." and `server` = "..."
#
# which reads like a typo but actually means the registry is empty. Create the
# entry once and it persists:
#
#   rsconnect::addServer(
#     url      = "https://connect.example.com/",   # base URL, with the slash
#     name     = "my-connect",                     # a nickname YOU choose
#     validate = FALSE                             # see the note below
#   )
#
#   rsconnect::connectApiUser(
#     account = "your-connect-username",           # username, NOT your email
#     server  = "my-connect",                      # the nickname from above
#     apiKey  = Sys.getenv("CONNECT_API_KEY")      # see the note below
#   )
#
#   rsconnect::accounts()   # should now show a row for "my-connect"
#
# On `validate = FALSE`: recent Connect versions blank the `version` field of
# /__api__/server_settings for unauthenticated callers, and `addServer()` reads
# that field before you have supplied a key. The result is a false negative --
# "`url` does not appear to be a Posit Connect server" against a server that is
# perfectly fine. `validate = FALSE` skips only that pre-auth probe;
# `connectApiUser()` still authenticates for real, so a genuinely wrong URL will
# still fail there.
#
# On the API key: read it from an environment variable as shown rather than
# pasting the literal string. `connectApiUser()` takes it as an ordinary
# argument, so a literal ends up in .Rhistory and in any console transcript you
# later paste into a ticket or a chat. Put it in ~/.Renviron instead.
# ---------------------------------------------------------------------------
#
# Then edit the two values below. They are written WITHOUT angle brackets on
# purpose -- replace each whole quoted string, and do not leave any <> behind.
# Angle brackets left in place are a genuinely easy mistake to make and produce
# exactly the "Can't find account" error above.
#
# There is deliberately no `forceUpdate = TRUE` here. Without it, rsconnect
# creates new content rather than overwriting anything that already exists.

rsconnect::deployAPI(
  api      = ".",
  server   = "REPLACE_WITH_SERVER_NICKNAME",  # the nickname, NOT a URL
  account  = "REPLACE_WITH_ACCOUNT_NAME",     # the username, NOT an email
  appName  = "pip-compile-reprex",
  appTitle = "pip-compile reprex",
  python   = ".venv/bin/python"
)
