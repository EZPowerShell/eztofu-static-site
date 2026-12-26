# Contributing

Open pull requests against `main`. Before you push, run `tofu fmt -recursive`, then
`tofu init -backend=false`, `tofu validate` and `tofu test`.

## Releasing

Versions follow [semantic versioning](https://semver.org). Before 1.0, a minor version
can include breaking changes.

1. In a pull request, change every `?ref=` in the READMEs and `examples/basic/main.tf`
   to the new version, then merge it. Those references won't work until you finish step 2.
2. In the Actions tab, run the **release** workflow from `main` with the version, such as
   `v0.2.0`. It validates the module, then creates the tag and a GitHub release with
   generated notes.
3. If the release has breaking changes, edit the release notes to say how to upgrade.

Never move or delete a published tag, because people's projects are pinned to it. Release
a new version instead.
