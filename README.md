# pip-compile reprex for Posit Connect

The smallest piece of content I could write that still reproduces a Python build
failure on Posit Connect. It exists so that a server administrator can publish
it, read the log, and change server settings without needing a copy of the real
application or an account on anyone else's project.

## The failure

Connect builds a Python environment in two steps. First it bootstraps its own
tooling (pip, setuptools, wheel, pip-tools) into a shared directory. Then it
runs `pip-compile` from that tooling to turn the content's `requirements.txt`
into a lockfile. On an affected server the second step dies immediately:

```
Building environment using Python 3.12.13 ...
System bootstrap complete
Combining repositories from configuration and content.
Requested packages: toml==0.10.2
Generating lockfile python/requirements.txt.lock from requirements.txt
Traceback (most recent call last):
  File ".../_bootstrap/3.12.13/pip/bin/pip-compile", line 10, in <module>
    sys.exit(cli())
  ...
  File ".../piptools/resolver.py", line 608, in resolve
    preparer = self.command.make_requirement_preparer(**preparer_kwargs)
TypeError: RequirementCommand.make_requirement_preparer() missing 1 required
keyword-only argument: 'allow_editables'
pip-compile failed with exit code 1
```

`make_requirement_preparer()` is a private pip API. pip-tools calls into it, and
pip changed its signature. The bootstrap has installed a pip and a pip-tools
that do not agree about it, so `pip-compile` cannot run at all.

Two things follow, and both are the reason this repository is worth publishing:

1. **No content-specific dependency is involved.** The crash happens while
   reading `requirements.txt`, before a single package is downloaded. The one
   requirement here is pure Python, pinned, and has no dependencies of its own.
   If this content fails, nothing about the failure belongs to any particular
   application.
2. **The bootstrap is shared and cached.** Once Connect commits a bootstrap
   environment it reuses it, so correcting the pip version in Connect's
   configuration changes nothing until the cached environment is rebuilt. A
   retry after a config change can silently exercise the old environment. See
   "Reading the log" below for how to tell which one you got.

## Publishing it

A few commands, from a Workbench or RStudio session on a host that can reach
Connect.

```bash
git clone https://github.com/k96nb01/connect-pip-compile-reprex.git
cd connect-pip-compile-reprex
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
```

Then in R, with the working directory set to the repository root:

```r
install.packages(c("plumber", "reticulate", "rsconnect"))  # if not already present
```

Before publishing, it is worth confirming locally that the manifest will
actually declare a Python environment, because a manifest without one produces
no Python build job and therefore no failure to look at:

```r
rsconnect::writeManifest(appDir = ".", python = ".venv/bin/python")
```

Open the generated `manifest.json` and check that it contains a `"python"`
block naming a 3.x version. If it does not, the `python` argument did not
resolve and the path needs fixing. Delete `manifest.json` afterwards, since
publishing regenerates it.

### Registering the server, if you have not published from this machine before

`deployAPI()` resolves your account against a **local** registry that rsconnect
keeps per machine. If nothing has been registered there, it fails with

```
Can't find account with `name` = "..." and `server` = "..."
```

which looks like a typo in your arguments but usually means the registry is
simply empty. Create the entry once:

```r
rsconnect::addServer(
  url      = "https://connect.example.com/",   # base URL, with the slash
  name     = "my-connect",                     # a nickname you choose
  validate = FALSE                             # see below
)

rsconnect::connectApiUser(
  account = "your-connect-username",           # username, not your email
  server  = "my-connect",                      # the nickname from above
  apiKey  = Sys.getenv("CONNECT_API_KEY")      # see below
)

rsconnect::accounts()   # should now show a row for "my-connect"
```

Three things that trip people up here, in the order you will hit them:

- **`addServer()` may reject a perfectly good server.** Recent Connect versions
  blank the `version` field of `/__api__/server_settings` for unauthenticated
  callers, and `addServer()` validates that field *before* you supply a key. You
  get "``url`` does not appear to be a Posit Connect server" against a server
  that is fine. `validate = FALSE` skips only that pre-auth probe;
  `connectApiUser()` still authenticates for real, so a genuinely wrong URL
  still fails there. Confirm for yourself with
  `curl -s https://connect.example.com/__api__/server_settings` — the payload is
  otherwise complete.
- **Read the API key from an environment variable**, as above, rather than
  pasting the literal string. `connectApiUser()` takes it as an ordinary
  argument, so a literal lands in `.Rhistory` and in any console transcript you
  later paste into a ticket. Put it in `~/.Renviron`.
- **`server` wants the nickname, not a URL, and `account` wants a username, not
  an email address.**

### Publishing

Then edit `deploy.R` to name your own server and account, and run it. Replace
each placeholder string **entirely** — they are deliberately written without
angle brackets, because `<>` left behind in the edited value produces exactly
the "Can't find account" error above.

The R build job installs plumber, reticulate and their dependencies, which takes
a few minutes on a cold cache and seconds on a warm one. The Python build job
follows as a separate job with its own key, and that is the one that fails.

## Reading the log

The Python job's opening lines say which bootstrap environment it used, and
that is the single most useful thing in the log.

- **Download lines between "Building environment" and "System bootstrap
  complete"** mean Connect built a fresh bootstrap. The `Collecting pip` and
  `Downloading pip-x.y.z` lines name the version it actually installed, which is
  what you want to see after changing a pin.
- **No download lines at all**, going straight from `Building environment using
  Python 3.12.13` to `System bootstrap complete`, means Connect reused a cached
  bootstrap and any configuration change since it was built was not exercised.
  The traceback frames name the environment directory, and its name embeds the
  timestamp of the build it came from:

  ```
  /opt/rstudio-connect/mnt/python-environments/_bootstrap/3.12.13/pip_<TIMESTAMP>_<HASH>/
  ```

  Compare that timestamp against the clock. If it predates the configuration
  change, the change has not taken effect yet.

On the servers where this was seen, the relevant directories were:

```
/opt/rstudio-connect/mnt/python-environments/_bootstrap/3.12.13/
/opt/rstudio-connect/mnt/python-environments/_packages_cache/pip/3.12.13/
```

The first holds the committed bootstrap environments plus a `pip` entry pointing
at the active one. The second holds the downloaded wheels, which will still
contain the unwanted pip version after the first is cleared.

Note that `/opt/rstudio-connect/mnt/app` is not one of these. It appears in the
log as `Working directory`, it is the scratch directory for whichever build is
currently running, and it is empty the rest of the time.

## What fixed it

On the server where this was first seen, the fix was to let Connect use **`uv`**
instead of pip. Connect supports both; the instance had been configured to
override the default and use pip. Reverting that override, **together with
clearing the cached bootstrap**, was enough — neither on its own would have been,
for the reason in the first bullet below. uv does not call pip's private API, so
the whole class of failure disappears.

Two details worth knowing if you try this:

- **Clear the cached bootstrap at the same time.** Connect commits a bootstrap
  environment and reuses it, so a configuration change alone can appear to do
  nothing. Three separate rebuild attempts on the affected server silently
  exercised the old cached environment before the caches were finally cleared.
  Use the "Reading the log" section above to tell which one you got.
- **`Generating lockfile ... from requirements.txt` still appears under uv**, so
  that line does not tell you which tool ran. The giveaway is what follows it:
  `Resolved N packages in Nms` is uv. A `pip-compile` traceback is not.

Pinning pip to a version before the breaking release is the other route, and it
should also work — a version sweep off-server found that the last good pip
compiles cleanly with `pip-tools 7.6.0`, and every release back from there did
too. But we never got a clean server-side confirmation of the pin before uv made
it moot, and it leaves you tracking pip releases forever.

## Using `/python` as a reticulate probe

Once the build succeeds, the `/python` endpoint is useful in its own right,
beyond proving the environment exists. A single GET reports two independent
things: **where reticulate looked** for a Python, and **whether it could actually
bind** to it.

```json
{
  "discovered": {
    "python":         "/opt/rstudio-connect/mnt/app/python/env/bin/python",
    "libpython":      "(none)",
    "prefix":         "...",
    "virtualenv":     "...",
    "version_string": "..."
  },
  "reticulate_can_bind": false,
  "toml_version":        "(unavailable)",
  "bind_error":          "Python shared library not found, Python bindings not loaded."
}
```

`"libpython": "(none)"` alongside `"reticulate_can_bind": false` is the signature
of the shared-library problem described below.

The endpoint deliberately uses `reticulate::py_discover_config()` for the
discovery half rather than `py_config()`. `py_config()` calls
`ensure_python_initialized()` first, so on exactly the broken host you want
diagnosed it **throws** instead of telling you where it looked;
`py_discover_config()` inspects without initialising and still answers. The bind
attempt is made separately and its error is returned rather than raised, so one
request answers even when everything is wrong.

That matters because R content using reticulate has a *second*, independent way
to fail on a freshly built server: reticulate embeds CPython into the R process
and needs a real `libpython3.x.so` to link against. A Python built with a plain
`./configure && make install` does not have one, and content that touches
reticulate dies at startup with

```
Error: Python shared library not found, Python bindings not loaded.
```

The admin-side check is:

```bash
/opt/python/3.x.y/bin/python3.x -c \
  "import sysconfig; print(sysconfig.get_config_var('Py_ENABLE_SHARED'))"
```

`1` means it was built with `--enable-shared`, `0` means it was not.

This content is a convenient probe for that because it calls reticulate **lazily,
inside the endpoint**, rather than at startup. It will therefore start and serve
`/echo` even on a server where reticulate cannot load Python, and fail only when
you request `/python` — which isolates the problem instead of taking the whole
process down.

## What success looks like

The Python job ends with the lockfile generated and the packages installed, and
Connect starts the content. Then:

```
GET <content-url>/echo     -> {"ok":[true],"r_version":["4.4.3"]}
GET <content-url>/python   -> {"python":["3.12.13 ..."],"toml_version":["0.10.2"]}
```

`/echo` is pure R and will answer even if the Python environment never built, so
it is not evidence of anything on its own. `/python` imports the one package
from `requirements.txt`, so it only answers if the Python build actually
completed. That endpoint is the test.

## Notes

There is no `renv.lock` here on purpose. rsconnect captures R package versions
from the publishing session's library, which keeps the repository small and
avoids a lockfile restore standing between you and the build you are trying to
test.

One consequence worth knowing, since it is visible in the log. Without a
lockfile, rsconnect has no declared R version to work from, so the manifest
carries a bare pin rather than a constraint and Connect warns about it. The
same is true of the Python version, which needs a `.python-version`,
`pyproject.toml`, or `setup.cfg` to become a constraint. Both warnings are
advisory: Connect falls back to major-minor matching and proceeds.

`deploy.R` and this README are listed in `.rscignore`. That is not tidiness.
rsconnect derives R dependencies by scanning R files, so `deploy.R`'s own
`rsconnect::deployAPI()` call put rsconnect and its entire dependency tree into
the manifest: the first publish captured 43 R dependencies for an API that
loads two packages.

The `.rscignore` was added after that publish, and its effect has since been
measured: `rsconnect::listDeploymentFiles(".")` now returns only `plumber.R` and
`requirements.txt`, and the captured dependency count drops from 43 to 29. The
exclusion therefore reaches rsconnect's dependency scan, not just the bundle
contents. Both of those are local calls, so you can confirm it yourself without
publishing anything.

`rsconnect/` is gitignored. Deployment records carry the publisher's account and
the numeric id of the content they created, so committing them would make the
next person to clone this republish over content they do not own.
