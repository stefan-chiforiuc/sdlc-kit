# What is the SDLC?

The Software Development Life Cycle is the repeatable path a change takes from idea to production, with checks along the way.

| Stage | Question it answers | Typical output |
|---|---|---|
| Plan | What and why? | Issue / spec with acceptance criteria |
| Design | How? | Short design note or ADR |
| Build | Does it exist? | Branch + commits |
| Verify | Is it correct and safe? | Tests, lint, SAST, secret/dependency scans |
| Review | Should we accept it? | Approved pull request |
| Release | Can we ship it? | Signed, versioned artifact + SBOM |
| Operate | Is it healthy? | Monitoring, incidents, feedback into Plan |

## With agents and humans

Agents can act in every stage; the stages and gates do **not** change.
The only differences are identity (an agent has its own account/token, never a human's) and autonomy (an agent never holds the final approval).

- Anyone, human or agent, proposes via a pull request.
- Automated gates (CI + policy) must pass. They are the same for everyone.
- A human other than the author (and not the agent's operator when avoidable) gives the final approval.
- Release to production needs a human approval on the protected environment.
