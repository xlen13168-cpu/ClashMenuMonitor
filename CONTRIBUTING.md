# Contributing

Use macOS 13+ with Swift Command Line Tools and Python 3. No third-party package installation is needed.

Run `bash test.sh`, `bash build.sh`, and `bash integration-test.sh` for functional changes. UI changes should also run `bash preferences-test.sh` and `bash layout-test.sh`; inspect the generated previews. Do not connect automated tests to a contributor's real proxy core.

Preserve serial network execution, explicit ordinary-group selection, private configuration storage, and the separation between ordinary routes and optional probe routes. Never log raw controller responses or pass credentials in process arguments. Missing measurements must remain unknown.

Keep sample names and endpoint paths synthetic. Do not add subscriptions, runtime configuration copies, personal home-directory paths, developer reports, signing credentials, or built artifacts to commits. `build/` and `dist/` are local outputs.

The supplied GitHub workflow runs read-only CI on pull requests, with no deployment credentials. Public release creation is a separate maintainer action.
