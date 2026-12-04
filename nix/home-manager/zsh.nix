{ pkgs, remote, ... }:
{
  home = {
    packages = with pkgs; [
      starship
    ];
  };

  programs.zsh = {
    enable = true;
    oh-my-zsh = {
      enable = true;
      plugins = [ "git" "vi-mode" ];
    };
    shellAliases = {
      vim = "nvim";
      vimdiff = "nvim -d";
      awk = "gawk";
      gbc = ''git branch --merged | egrep -v "(^\*|master|main|dev)" | xargs git branch -d'';
      hms = "home-manager switch --impure --flake ~/dotfiles/nix#default";
      yz = "yazi";
      cd = "z";
      lg = "lazygit";
    };
    initContent = ''
      autoload -U +X bashcompinit && bashcompinit
      if [[ -f ~/.config/zsh/local.zsh ]]; then
        source ~/.config/zsh/local.zsh
      else
        echo "Warning: ~/.config/zsh/local.zsh not found - secrets and local config unavailable" >&2
      fi

      source ${./shell-env.sh}

      for _nvm in /opt/homebrew/opt/nvm/etc/bash_completion.d/nvm \
                  /usr/local/opt/nvm/etc/bash_completion.d/nvm \
                  "$NVM_DIR/bash_completion"; do
        if [ -s "$_nvm" ]; then . "$_nvm"; break; fi
      done
      unset _nvm
    '';
  };

  programs.zoxide.enableZshIntegration = true;
  programs.direnv.enableZshIntegration = true;
  programs.starship.enable = true;
}
