# Principles

What belongs in the archive of extra packages, `packages.omakasui.org`, and how it is run. How a package is built is in the [README](README.md).

## Shared by both archives

1. **Open source only.** Omakasui is committed to open source: no proprietary or commercial code gets in, not even in part. The licence is checked at its source before a package is added.
2. **Credit goes to the authors.** Every package names its authors, licence and source in `debian/copyright`. Each project belongs to the people who write it: Omakasui only packages it.
3. **Each repo stands on its own.** It has its own signing key, keyring and tools. The extra packages never depend on the core ones.
4. **One maintainer, no funds.** Native features of the platforms in use, free tiers, no code around them.
5. **No noise.** Only changes that matter carry the maintainer's name: new packages, changed recipes, freezes, removals. The bot proposes and merges version updates under its own name, once builds and checks pass on every distribution. The maintainer looks at the ones that fail.
6. **A principle changes only here,** with the reason in the commit. If [omakasui.org](https://omakasui.org) says something about it, the site changes too.

## Extra packages

7. **Only software by other authors,** with no changes to its code. This includes the forks we keep alive, such as `asdcontrol`: the credit stays with the original authors.
8. **Packages always move forward,** on every supported distribution.
9. **A package is frozen only when it has to be.** When a version cannot work on a distribution, the last one that does stays there, recorded with its version, date and reason. The other distributions carry on.
10. **A distribution is supported until its end of life:** the end of standard support for Ubuntu, without ESM, and of regular security support for Debian, without LTS (9 August 2028 for Debian 13). If the maintainer has to stop earlier, it is announced. Either way the packages stay available as they are.
