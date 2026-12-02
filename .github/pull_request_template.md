## Description
Summarize intent, motivation, and context without repeating a line-by-line summary of the diff. Consolidate related issues from the same stage, module family, blueprint group, or workstream into one reviewable pull request instead of opening separate single-issue pull requests, and split work that grows too large to inspect cleanly.

Fixes # (add one line per resolved GitHub issue)

## Type of Change
- [ ] Bug fix (non-breaking change which fixes an issue)
- [ ] New feature (non-breaking change which adds functionality)
- [ ] Breaking change (fix or feature that would cause existing functionality to not work as expected)
- [ ] Documentation update

## Deployment & Compliance Impact
*   **Applicable Regimes:**
    *   [ ] US Region Restricted (e.g., Access Policy constraint)
    *   [ ] FedRAMP Moderate
    *   [ ] FedRAMP High
    *   [ ] DoD IL4
    *   [ ] DoD IL5
    *   [ ] General / All
*   **NIST 800-53r5 Controls:** (If this PR helps satisfy or modifies control implementations, list them here)

## Checklist

### Code Quality & Reusability
- [ ] My code adheres to the **Maximize Reusability** principle. I have not redefined common elements and have reused existing base configurations and modules where possible.
- [ ] I have checked that no existing module or configuration in `modules/` or `fast/stages-aw/` can be leveraged for this change.
- [ ] My code follows the established naming conventions outlined in `docs/naming-convention.md`.

### Documentation
- [ ] I have updated the `README.md` of the modified module or blueprint.
- [ ] I have added/updated documentation for inputs (variables) and outputs.

### Security
- [ ] My change adheres to GCP security best practices and the principle of least privilege.
- [ ] I have ensured compliance with the targeted regime (FedRAMP Moderate, FedRAMP High, IL4, IL5, etc.).

### Testing
- [ ] I have self-reviewed the full diff and verified that new or updated tests cover meaningful behavior.
- [ ] I have tested my changes locally.
- [ ] I have included details of my testing in this PR.

## Testing Performed
Please describe the tests that you ran to verify your changes.
