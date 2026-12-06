# Dotfiles

`~/dotfiles` is the source of truth for managed personal configuration. Edit repo sources rather than installed paths. Configuration is installed through either Home-manager or GNU Stow.

## Home-manager

Generated files are read-only symlinks into the Nix store. Do not edit them directly.

- `~/.zshrc`: edit `nix/home-manager/zsh.nix`.
- `~/.config/kitty/*`: edit the source files in `kitty/`; their Home-manager wiring lives in `nix/home-manager/home.nix`.
- Other Home-manager configuration lives under `nix/home-manager/` and in `nix/flake.nix`.

Editing configuration does not authorize activating it. Run Home-manager or change installed symlinks only when the user requests activation.

## Stow

Stow packages mirror paths under `$HOME`. Editing an installed symlink edits the repo, but prefer the repo path directly. Some destination directories also contain machine-local files that are not managed here.

| Package | Destination |
| --- | --- |
| `aerospace` | `~/.config/aerospace/` |
| `tmux` | `~/.config/tmux/` |
| `nvim` | `~/.config/nvim/` |
| `bin` | `~/.local/bin/` |
| `nix` | `~/.config/nix/` |
| `herdr` | `~/.config/herdr/` |
| `rex` | `~/.config/rex/` |
| `workmux` | `~/.config/workmux/` |
| `claude` | `~/.claude/` and `~/.claude/skills/` |
| `pi` | `~/.pi/agent/` |
| `agents` | `~/.agents/skills/` |

`scripts/install.sh` creates each destination as a real directory before stowing, so Stow links individual files and leaves room for machine-local files beside them. Anything in a destination that is not a symlink into the repo is machine-local and does not belong here. Machines installed before that change may still have whole-directory links, such as `~/.config/nvim`, into the repo.

New files may need `stow --restow <pkg>` from `~/dotfiles` to appear in `$HOME`. Files added inside an already symlinked directory appear immediately. A new skill directory needs `stow --restow agents claude`, because each skill is linked individually. Check the existing links before restowing.

## Shared agent instructions and skills

`agent-instructions/AGENTS.md` is the canonical global instructions file. Both `~/.claude/CLAUDE.md` and `~/.pi/agent/AGENTS.md` resolve to it through their Stow packages. Keep it harness-neutral. This root `AGENTS.md` contains repo-specific guidance, not global instructions.

Shared skills live in `agents/.agents/skills/`, linked one per skill into `~/.agents/skills` and `~/.claude/skills`. Other directories in those two paths are machine-local skills and do not belong in the repo. That includes third-party bundles: record their source in `scripts/skill-bundles.txt` and install them with `agent-skills bundles`; do not copy their content into the repo. Harness settings remain separate. See the README's [agent setup section](README.md#agent-setup-pi--claude) for the wiring and checks.

## Secrets

Machine-local shell secrets belong in `~/.config/zsh/local.zsh`, which is gitignored and sourced by `zsh.nix` if present. Never commit secrets to the repo.
