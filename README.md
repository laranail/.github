# laranail/.github

> Organization-wide community health files, the org profile, and reusable GitHub
> Actions workflows for the [laranail](https://github.com/laranail) organization.

`profile/README.md` renders at [github.com/laranail](https://github.com/laranail)
and is the canonical org index — this file deliberately duplicates none of it.
The default `SECURITY.md`, `SUPPORT.md`, `CONTRIBUTING.md`, and
`CODE_OF_CONDUCT.md` here apply to every laranail repository lacking its own copy.

## Reusable workflows

`.github/workflows/` holds the reusable CI workflows (`tests.yml`,
`static-analysis.yml`, `security.yml`, `release.yml`) that every package calls:

```yaml
jobs:
  test:
    uses: laranail/.github/.github/workflows/tests.yml@main
    with:
      php-versions: '["8.3","8.4"]'
      laravel-versions: '["13.*"]'
```

### A private dependency

A package that resolves one private repository through a `vcs` entry reads it with that repository's
read-only deploy key, not an app key:

```yaml
    uses: laranail/.github/.github/workflows/tests.yml@<sha>
    with:
      private-dep-repository: simtabi/sis-sdk
      actions-ref: <same sha>
    secrets:
      PRIVATE_DEP_DEPLOY_KEY: ${{ secrets.SIS_SDK_DEPLOY_KEY }}
```

Its `composer.json` sets `"no-api": true` on that repository and `"preferred-install": {"simtabi/sis-sdk":
"source", "*": "dist"}`. Workflows outside the reusable one use
`.github/actions/deploy-key` directly. Without the key, `private-dep-owner` and the app token still work.

### Running on a self-hosted runner

`tests.yml` and `static-analysis.yml` take their runner from the `RUNS_ON` variable.
Unset — which it is everywhere until somebody sets it — they run on GitHub's hosted
runners exactly as before, so this costs a repository nothing until it opts in.

Set it on a repository or on the org to a JSON array of runner labels, and those jobs
go to that runner instead, whose minutes are not billed:

```bash
gh variable set RUNS_ON --repo laranail/<repo> --body '["self-hosted","linux","arm64"]'
```

Those are the labels of a [probaci](https://github.com/simtabi/probaci/blob/main/docs/runners.md)
pool, which runs each job in a clone of a VM. probaci serves private repositories only. Unset
the variable to go back:

```bash
gh variable delete RUNS_ON --repo laranail/<repo>
```

Three things hold whatever the variable says, and `scripts/tests/runs-on-opt-in.test.sh`
fails the build if any stops holding:

- **A fork's pull request never reaches a self-hosted runner**, because it would run a
  stranger's code on the owner's machine. It falls back to the hosted runner rather than
  being skipped, so the job still reports and a required check cannot hang unreported.
- **`security.yml` and `release.yml` ignore the variable.** Every job in them handles a
  secret, and nothing secret belongs on a self-hosted runner. So does any `tests.yml`
  caller passing `private-dep-repository`, since that job receives a deploy key.
- **Job names do not change.** They are the required status-check contexts on the default
  branch; renaming one makes its check never report and blocks every merge.

A self-hosted runner is arm64 Linux. A job needing another architecture or OS stays on
the hosted runners, or is named as not run.

## License

MIT — see each repository's license file.
