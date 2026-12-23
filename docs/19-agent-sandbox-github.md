# Agent sandbox with its own GitHub identity (saved setup)

Status: guide and one draft script, not wired in. Three parts: a GitHub App as the agents' identity, a container that never sees your credentials, and rules that stop the App from merging alone. No separate Claude account is needed; one App can serve all agents. For Bitbucket see docs/17.

## 1. Agent identity: a GitHub App
Preferred over a second user account: fine-grained tokens do not work for collaborators on someone else's repo, so that account would need a broader classic token.
- Settings -> Developer settings -> GitHub Apps -> New. Webhook off.
- Read and write: Contents, Pull requests, Issues. Read: Checks, Actions.
- No access: Administration, Workflows, Commit statuses (cannot change rules, edit CI files or fake a status).
- Generate a private key, install the App on one repo only, note the client ID and installation ID (the number at the end of the installation's settings URL).

## 2. Short-lived tokens
Copy [agent-token.sh](../drafts/agent-sandbox/agent-token.sh) to `~/agent/` next to the key, outside any repo. It prints a token for one repo that expires after one hour. Script and key never enter the container.

## 3. Container
1. Make a separate clone for agents over HTTPS. Never share your own working folder: an agent could plant a git hook that later runs as you.
2. Copy Anthropic's [reference dev container](https://code.claude.com/docs/en/devcontainer) (three files, including an outbound firewall) into its `.devcontainer/`.
3. Start it from the terminal:
```sh
npm install -g @devcontainers/cli
cd ~/agent/REPO && devcontainer up --workspace-folder .
TOKEN=$(sh ~/agent/agent-token.sh CLIENT_ID INSTALLATION_ID ~/agent/key.pem REPO)
devcontainer exec --workspace-folder . --remote-env GH_TOKEN="$TOKEN" bash
```
4. Inside the container (`BOT_ID` is the `id` from `gh api "users/YOUR-APP%5Bbot%5D"`):
```sh
gh --version && gh auth setup-git
git config user.name  "YOUR-APP[bot]"
git config user.email "BOT_ID+YOUR-APP[bot]@users.noreply.github.com"
claude
```
Never mount your home folder, `~/.ssh`, `~/.config/gh` or the Docker socket. VS Code can pass your own git login into a container, so prefer the terminal.

Claude Code's built-in sandbox covers shell commands only, not file tools, MCP servers or hooks: a good extra layer, not enough for unattended agents.

## 4. Rules on `main`
- PR with one approval, renewed after new pushes; code-owner review with a human owner, so an App approval is never enough.
- `harness` and `strict-gates` required, with GitHub Actions as the source; no force push or deletion.
- You can approve the App's PRs because you are not their author. For your own PRs, be a bypass actor for pull requests only, on the approval rule but not on the checks.

## 5. Prove it (throwaway repo, App token)
All must fail: push to `main`; merge its own PR without approval; push a change to `.github/workflows/`; edit the ruleset.

## Limits
- Claude cloud sessions use your connected GitHub account, not the App. Use the container for agents that write code.
- The agent can read its own token; the limits are one hour, one repo and no admin rights.
- Verified: only the script's signing step, with a throwaway key. NOT verified: the token request, the container, the rules, and that the reference container ships `gh`.
