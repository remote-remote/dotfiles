# PATH and environment for every shell, zsh and bash alike. Agents' Bash tool
# sources this too, so keep it POSIX: no arrays, and no unquoted expansions,
# which zsh does not word-split.

# path_helper in /etc/zprofile and /etc/profile moves the macOS system dirs
# ahead of the Nix profiles. Put the profiles back just before /usr/local/bin,
# so Nix packages beat macOS's copies but not the user dirs earlier in PATH.
_nix_bins="$HOME/.nix-profile/bin:/nix/var/nix/profiles/default/bin"
_rest="$PATH:"
_out=""
_placed=""
while [ -n "$_rest" ]; do
  _dir="${_rest%%:*}"
  _rest="${_rest#*:}"
  case ":$_nix_bins:" in *":$_dir:"*) continue ;; esac
  if [ -z "$_placed" ] && [ "$_dir" = /usr/local/bin ]; then
    _out="$_out:$_nix_bins"
    _placed=1
  fi
  _out="$_out:$_dir"
done
[ -n "$_placed" ] || _out="$_out:$_nix_bins"
export PATH="${_out#:}"
unset _nix_bins _rest _out _placed _dir

# nvm is brew-managed (see Brewfile). NVM_DIR holds the installed node
# versions and is independent of how nvm itself was installed, so the
# last candidate below still picks up a curl-installed nvm.
export NVM_DIR="$HOME/.nvm"
for _nvm in /opt/homebrew/opt/nvm/nvm.sh /usr/local/opt/nvm/nvm.sh "$NVM_DIR/nvm.sh"; do
  if [ -s "$_nvm" ]; then . "$_nvm"; break; fi
done
unset _nvm

# npm globals that must survive `nvm use` (see step 6 of scripts/install.sh).
export PATH="$HOME/.local/share/npm-global/bin:$PATH"

# The user-level tailscaled that `tailscaled-start` (zsh.nix) runs listens here.
# The tailscale CLI and `board remote` read it; the CLI needs it as --socket.
export TAILSCALE_SOCKET="$HOME/.local/share/tailscale/tailscaled.sock"

# chrome-devtools-axi bridges, and the headless Chrome each one launches, run
# until `stop` by default, so every finished agent session leaves one behind.
# A bridge with this set exits after 30 idle minutes; the next command restarts it.
export CHROME_DEVTOOLS_AXI_IDLE_TIMEOUT_MS=1800000
