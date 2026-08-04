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

Then edit `deploy.R` to name your own server and account, and run it. The R
build job installs plumber, reticulate and their dependencies, which takes a
few minutes on a cold cache and seconds on a warm one. The Python build job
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
