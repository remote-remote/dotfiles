# Bash exists for agents: Claude Code's Bash tool runs it (CLAUDE_CODE_SHELL)
# and sources ~/.bashrc non-interactively. It gets the shared PATH and env,
# and none of zsh's interactive setup.
{ ... }:
{
  programs.bash = {
    enable = true;
    # bashrcExtra runs before home-manager's interactive-only guard, so
    # non-interactive shells get it too.
    bashrcExtra = ''
      . ${./shell-env.sh}
    '';
  };
}
