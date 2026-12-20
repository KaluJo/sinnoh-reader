# What you can share

Studio’s code, original examples and documentation are available under the [MIT license](LICENSE). Keep the copyright and license notice with any copy or substantial portion you distribute. The Mac build includes a copy under Contents/Resources.

## Adding a game or a language

- Use your own words when you demonstrate a feature. A made-up line like “The boat leaves at six” is enough to reproduce a translation problem.
- Contribute work you have the right to share under the project license. Explain where any outside material came from and what permission you have to use it.
- Keep games, patches, saves, dialogue dumps, screenshots of games, music, voices and recordings out of the project and public reports. Share the steps you took in Studio instead.
- Use your own service accounts. Check each provider’s terms before sharing generated audio or translations. Get permission before recording or sharing another person’s voice.

## Before you submit a change

Run `./check.command` and `./build.command --build-only` on your Mac. The checks use simulated replies, so you can leave your service keys out.

If you use Git (i.e., a project history tool, e.g., to propose a translation change), run `git diff --cached` to read the changes you selected, then `python3 -B Tests/release_check.py`. This checks the selected version of each file. A downloaded copy without Git history checks the unpacked files instead.

Only reviewed images of Studio’s own artwork and example text belong in the public package. If an image changes, inspect it, check its origin and update the matching entry in [the release check](Tests/release_check.py). Review the files yourself even when the check passes.

For a privacy or security issue, [send a private report](SECURITY.md).
