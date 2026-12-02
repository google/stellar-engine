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

Stellar Engine does not enforce a one-issue-per-pull-request rule. Group related bug fixes, documentation edits, or compliance updates for the same stage, module family, blueprint group, or workstream into one cohesive pull request, while keeping the combined diff small enough for a maintainer to inspect cleanly. List every resolved issue on its own `Fixes #<id>` line in the description.

Split work across separate pull requests when diff size harms reviewability or when distinct rollback risk justifies it, such as isolating a breaking change or large refactor from unrelated features. Avoid per-file or per-blueprint micro-pull requests, deep stacked pull request chains, and bursts of concurrent pull requests that overload CI and maintainer review queues.

For unfamiliar areas or large design changes, open a GitHub issue with a short proposal or implementation plan before sending a pull request. State clear intent, motivation, and executed verification in the description instead of repeating a line-by-line summary of the diff.

### AI-assisted contributions

All submissions to Google Open Source projects need to follow the Google Contributor License Agreement, which covers any original work of authorship included in the submission. This does not prohibit coding assistance tools, including tool-, AI-, or machine-generated code, as long as submissions follow the CLA requirements, do not misrepresent code origins, and do not list AI tools as commit authors or co-authors.

Contributors remain responsible for every line of production code and test code they submit, regardless of how it was written. Inspect the full diff, verify that tests exercise meaningful behavior, consolidate related edits, and run checks locally before requesting review. Check open pull requests first to avoid duplicating in-flight work or stacking merge conflicts onto active areas.

Answer reviewer questions and design feedback directly rather than pasting unreviewed assistant replies. Maintainers may close or return pull requests that lack clear intent, exceed a reviewable size, or appear uninspected. Do not run autonomous agent loops that open parallel bursts of single-issue or speculative pull requests; coordinate with maintainers before opening large multi-PR waves, and follow [GEMINI.md](../GEMINI.md) and [.gemini/styleguide.md](../.gemini/styleguide.md).
