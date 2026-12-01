# How to contribute

You can contribute patches, documentation improvements, and bug fixes to Stellar Engine through GitHub pull requests.

## 1. Before you begin

### Contributor License Agreement

Accompany every contribution to this project with a signed [Contributor License Agreement](https://cla.developers.google.com/about). You or your employer retain the copyright to your contribution while granting Google permission to use and redistribute your work as part of the project.

If you or your current employer already signed the Google CLA for another project, you do not need to sign it again.

Visit <https://cla.developers.google.com/> to view your active agreements or sign a new one.

### Community guidelines

Follow [Google's Open Source Community Guidelines](https://opensource.google/conduct/) when participating in this project.

## 2. Contribution process

### Code reviews

Submit all changes, including submissions from project maintainers, through GitHub pull requests for code review. Consult [GitHub Help](https://help.github.com/articles/about-pull-requests/) for instructions on creating and updating pull requests.

### Pull request scope

Stellar Engine does not enforce a one-issue-per-pull-request rule. Group related bug fixes, documentation edits, or compliance updates for the same stage, module family, blueprint group, or workstream into one cohesive pull request. List every resolved issue on its own `Fixes #<id>` line in the description.

Split work across separate pull requests only when distinct rollback risk justifies it, such as isolating a breaking change or large refactor from unrelated features. Avoid per-file or per-blueprint micro-pull requests, deep stacked pull request chains, and bursts of concurrent pull requests that overload CI and maintainer review queues.

### AI-assisted contributions

Contributors who use coding assistants or automated agents remain responsible for every line they submit. Review, consolidate, and test all generated changes locally before opening a pull request. Check open pull requests first to avoid duplicating in-flight work or stacking merge conflicts onto active areas.

Do not run autonomous agent loops that open parallel bursts of single-issue or speculative pull requests. Coordinate with maintainers before opening large multi-PR waves, and follow the guidelines in [GEMINI.md](../GEMINI.md) and [.gemini/styleguide.md](../.gemini/styleguide.md).
