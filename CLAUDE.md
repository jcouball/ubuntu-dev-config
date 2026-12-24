<!-- jcouball-github guardrails: begin sha256:f3d2a6edbe01 -->
Never commit or push to `main` or `master`. Create a topic branch
first (`git switch -c <type>/<short-description>`) and open a pull
request instead.
<!-- jcouball-github guardrails: end -->

A pull request does not need a certification run to merge. It needs review and
evidence that the change itself works: a script run against stand-ins, a test
of the logic. Say in the pull request what was done.

A pull request also has to pass the static check that GitHub Actions runs.
It shows that the files are well formed, and the evidence above is still what
shows that the change works. "Static check" in the README says what it covers.

Certification comes after the merge. `main` is certified when there is
something on it that a rebuild should get, and one run can cover several
merged changes. "Re-certify the rebuild" in the README says what needs a run
before it reaches `stable`, the branch a rebuild clones, and what does not.

A branch run before the merge (`./certification/certify.sh --branch <branch>`,
from a scratch clone on rama) is still worth making for a new script under
`.chezmoiscripts`. Make it once, after review, on the commit that will merge.

Certifying and recording happen on rama (`ssh rama`), in the chezmoi source,
which follows `main`. `certify.sh`, `verify.sh` and `record.sh` need no
password and no terminal, so run them through Rex or over ssh. Record a
CERTIFIED run without asking, and tell the owner afterwards. Never report a run
that did not happen. Nothing but `record.sh` pushes to `stable`.

`chezmoi update` asks for the sudo password when a script that needs root
runs. Look first: `chezmoi git -- pull`, then `chezmoi status --exclude=none`,
and read each script it lists for `sudo`. Without the option, status hides the
scripts that run on every apply. If none uses it, run `chezmoi apply`:
`chezmoi update` would pull again, and apply commits you have not read. If one
does, do not start: give the owner `sudo -v && chezmoi update` to run.
