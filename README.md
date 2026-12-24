# omakasui-packages

Software by other authors, packaged for Debian and Ubuntu and published in the APT archive `packages.omakasui.org`. The packages are listed on [omakasui.org/apt](https://omakasui.org/apt).

What belongs here, and when a package is updated or frozen: [PRINCIPLES.md](PRINCIPLES.md).

## Using the archive

```bash
curl -fsSL https://omakasui.org/apt.sh | bash               # stable
curl -fsSL https://omakasui.org/apt.sh | bash -s -- --dev   # dev channel
```

By hand:

```bash
codename=$(. /etc/os-release && echo "$VERSION_CODENAME")
wget -O /tmp/omakasui-archive-keyring.deb \
  "https://packages.omakasui.org/omakasui-archive-keyring/$codename.deb"
sudo apt install /tmp/omakasui-archive-keyring.deb
sudo apt update
```

| Distribution | Suites | Architectures |
| --- | --- | --- |
| Debian 13 | `trixie`, `trixie-dev` | `amd64`, `arm64` |
| Ubuntu 24.04 | `noble`, `noble-dev` | `amd64`, `arm64` |
| Ubuntu 26.04 | `resolute`, `resolute-dev` | `amd64`, `arm64` |

The dev suites have every stable package, and the newer ones that are not in stable yet.

## Copyright and licensing

The packages distributed through this repository are **third-party software**. Each package remains the property of its respective upstream author(s) and is subject to its own license, stated with its authors and source in the `copyright` file of the package.

This repository does not claim any ownership over the upstream software. Its sole purpose is to make installation easier by providing pre-built `.deb` packages. All trademarks, copyrights, and licenses belong to their respective holders.

If you are an upstream maintainer and have concerns about the distribution of your software here, please open an issue.

## How a package is published

1. A push to `main` changes a version in `versions.yml`: the update check does it for new releases, a person for anything else.
2. **Build package** builds it for each of its distributions and uploads the files to the release `<package>-<version>`.
3. The archive's index is updated and signed: the package is on the dev channel, or on stable too with `stable_release`.
4. **Archive** promotes it from dev to stable, by hand.

The archive is the [`archive`](https://github.com/omakasui/omakasui-packages/tree/archive) branch, served by GitHub Pages: the index and the signed metadata, written by `scripts/archive.sh` and only from CI. `scripts/credits.sh` adds the authors, licence and source of every package, and the frozen ones, which the site shows. The `.deb` files stay in the releases, where `worker/` redirects the downloads. A release is deleted once no index names it, at least two days after its package was replaced.

| Workflow | Runs | What it does |
| --- | --- | --- |
| **Build package** | on `versions.yml` changes, or by hand | builds, and publishes unless `channel` is `none` |
| **Archive** | by hand | `promote` to stable all the dev packages or some, `remove` one, `rebuild` the metadata |
| **Worker** | by hand | deploys `worker/` |
| **Check for upstream updates** | every 6 hours, or by hand | opens the update pull requests, which merge themselves |

A published version never changes. To publish a new recipe for the same version, raise its `revision`.

## versions.yml

One entry per package, keyed by its short upstream name:

```yaml
package-name:
  version: "1.2.3"
  revision: 2
  depends_on: []
  stable_release: false
  auto_update: true
  frozen:
    noble:
      version: "1.2.0"
      date: "2026-10-28"
      reason: "1.2.1 needs GTK 4.18, noble has 4.14"
```

| Field | Default | Description |
| --- | --- | --- |
| `version` | required | Upstream version to build. |
| `revision` | `1` | Raise it when the recipe changes and the version stays: `1.2.3-1` becomes `1.2.3-2`. The update check removes it with the next version. |
| `depends_on` | `[]` | Sibling keys required at build time. The build installs their `.deb`. |
| `stable_release` | `false` | Set to `true` to publish to stable right away. Otherwise dev only. |
| `auto_update` | `true` | Set to `false` to exclude the package from the automated version-update workflow. |
| `frozen` | unset | Suites that keep an older version because the new ones cannot work there, each with the `version` that stays, the `date` and the `reason`. Builds skip them. |
| `sha256` | — | `passthrough` only, required: sha256 of the upstream `.deb` per arch (`amd64`, `arm64`, or `all`). The build fails on a mismatch; the update check fills it in. |

## package.yml

Build metadata only. All Debian control fields live in `debian/control`, not here.

```yaml
type: build
distros: [debian13, ubuntu2404]
```

| Field | Default | Description |
| --- | --- | --- |
| `type` | `build` | One of `build`, `repackage`, `passthrough`. See below. |
| `distros` | required | Target distributions. Keys must exist in `build-matrix.yml`. |
| `arch` | unset | Restrict the build. `amd64` builds amd64 only; `all` also marks the package `Architecture: all` (use it for arch-independent content, not for compiled binaries). |
| `produces` | key name | Installed names, used for `.deb` filenames. Only needed when they differ from the `versions.yml` key. |
| `source` | — | `passthrough` only: `url` or `url_<arch>` of the upstream `.deb`. |

### Build types

* **`type: build`**: the Dockerfile stages files under `/output/staged/` and `scripts/build.sh` assembles the `.deb` from `debian/`.
* **`type: repackage`**: the Dockerfile writes complete `.deb` files to `/output/`, named `<name>_<version>-<revision>+<suite>_<arch>.deb`.
* **`type: passthrough`**: no Dockerfile. The upstream `.deb` is downloaded, checked against its pinned `sha256`, and `debian/control` is applied as an overlay.

### Dockerfile arguments

* `ARG VERSION` must be declared in every Dockerfile.
* `REVISION`, `SUITE`, `BASE_IMAGE` and `TARGETARCH` are also available.

## debian/

Required for `build` and `passthrough` packages. `scripts/build.sh` substitutes
`@VERSION@`, `@REVISION@`, `@SUITE@`, `@ARCH@`, `@INSTALLED_SIZE@`, `@PACKAGE@` and
`@DATE@` into `control` and `changelog`.

| File | Description |
| --- | --- |
| `control` | Required. Full control template — this is where `Depends`, `Section`, `Homepage`, `Description` and friends go. Must contain `@VERSION@`. |
| `changelog` | Installed as `changelog.Debian.gz` (Debian Policy §12.7). |
| `copyright` | Required. Authors, licence and source, taken from the project itself. Installed to `usr/share/doc/<pkg>/` (Debian Policy §12.7). |
| `postinst`, `preinst`, `prerm`, `postrm` | Optional maintainer scripts. |
| `control.<produce>` | Optional per-output control file for packages with multiple `produces`. |
| `lintian-overrides` | Optional. |

Use `packages/alacritty/debian/` as a reference.

## Adding a package

Check the licence at its source first: only open source software gets in.

1. Add an entry to `versions.yml` with the short upstream name. This is the package
   registry — a directory without an entry here is invisible to the build workflow.
2. Add an entry to `update-sources.yml` so the daily check can bump it.
3. Create `packages/<name>/Dockerfile`, `packages/<name>/package.yml` and
   `packages/<name>/debian/`.
4. Run `make lint PKG=<name>` and `make build PKG=<name>`.
5. Push. The workflow detects the new entry, builds it and publishes it.

## Inter-package dependencies

List sibling package keys in `depends_on`. Their `.deb` is downloaded from its release, or built on the spot when it is not released yet, and installed in the build container before the build starts. A dependency that is not built for a distribution comes from the distribution itself: the Dockerfile installs it with `apt`.

## Local build

Prerequisites:

* `docker` (with buildx)
* `yq`
* `fakeroot`
* `dpkg-deb`
* `qemu-user-static` (arm64 builds only)
* authenticated `gh` (packages using `depends_on` only)
* `apt-utils`, `gpg` and `node` (`make test-archive` only)

```bash
make help
make build PKG=fzf                        # default: debian13/amd64
make build PKG=ghostty DISTRO=ubuntu2404
make build PKG=starship ARCH=arm64
make lint PKG=fzf
make shell PKG=fzf
make list
make list-dev                             # what is waiting to be promoted
make test-archive                         # publish and update in a local copy
make clean
```

Output: `output/<package>/`.
