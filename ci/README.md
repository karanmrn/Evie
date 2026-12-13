# Local verification on Apple Silicon

Run `bash ci/verify.sh` from the repository root for offline verification. No GitHub runner, tokens or paid minutes needed. Use Xcode with the macOS 26 SDK, Swift, swift-format and Python 3. Run `make run` separately for interactive testing.

For an owner-authored PR, review the full diff (including Makefile, scripts and tests) and copy the **full reviewed commit SHA**. From a trusted main checkout with authenticated gh-axi and git, run:

    bash ci/reviewed-pr.sh NUMBER REVIEWED_FULL_SHA

The maintainer triggers this manually. It downloads that commit, runs the trusted check list in a clean temporary directory and sends only status metadata to GitHub. This is **not a sandbox**: build scripts execute as your user and can access this Mac. Never run untrusted changes here. No listener, webhook or unattended fork execution. Use an isolated disposable VM for external contributions.

Require the Evie / local macOS commit status on an up-to-date branch. Unlike a dedicated GitHub App, commit statuses can be submitted by other writers with status permission. Limit write access. Merge only after reviewing the results and matching the verified head. After main changes, update other branches, review and run again. A failed or interrupted run must be rerun; do not override protection.
