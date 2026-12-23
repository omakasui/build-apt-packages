# Principles

The rules for packaging software here. How a recipe is written is in the [README](README.md).

1. **Open source only.** No proprietary code, not even in part. Check the licence at its source before adding a package. When a project also publishes an open source build, that is the one to use.
2. **Only what is missing.** Package what the distributions lack or ship too old.
3. **Software stays as its authors made it.** No changes to its code: fixes go to the project.
4. **Credit the authors.** `debian/copyright` names who wrote the software, its licence and its source. This is true for forks as well.
5. **Packages work for anyone.** They install on a plain Ubuntu or Debian, with everything they need declared.
6. **Always move forward.** Every package follows its project, on every supported distribution.
7. **Freeze only when you have to.** When a version cannot work on a distribution, the last one that does stays there, with its version, date and reason in `versions.yml`. The others carry on.
8. **Updates are for the bot, recipes are for people.** An update merges itself when it builds everywhere. One that fails waits for a person.
9. **Building is not enough.** A new or changed recipe is also installed and started on a clean system.
10. **Support ends with the distribution.** Until the end of standard support for Ubuntu and of security support for Debian, without ESM or LTS. What was published stays available.
