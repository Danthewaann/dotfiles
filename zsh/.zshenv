# If we are inside tmux we don't need to re-load the following variables
# since it has already been done when starting up the terminal
#
# From: https://stackoverflow.com/questions/13058578/how-to-prevent-tmux-from-filling-up-the-global-path-variable-with-duplicated-pat
#
# ~/.zshenv is sourced in all terminals and before ~/.zshrc
if [[ -z $TMUX ]]; then
    # Add XDG_CONFIG_HOME to broadbast where my config files should live
    export XDG_CONFIG_HOME="$HOME/.config"

    # Setup root variables
    export NVM_ROOT="$XDG_CONFIG_HOME/nvm"
    export PYENV_ROOT="$HOME/.pyenv"
    export RBENV_ROOT="$HOME/.rbenv"

    # Preferred editor for local and remote sessions
    export EDITOR="nvim"

    # My name on github, for use in scripts
    export MY_GITHUB_USERNAME="Danthewaann"

    # Set theme for bat
    export BAT_THEME="TwoDark"

    # Use nvim as the manpager
    export MANPAGER='nvim +Man!'

    # Add pyenv bin, bob, local scripts and golang to path
    export PATH="$PYENV_ROOT/bin:$HOME/.local/share/bob/nvim-bin:$HOME/.local/bin:/usr/local/go/bin:$HOME/go/bin${PATH+:$PATH}"

    # Use the default nvm alias
    if [[ -e "$NVM_ROOT/alias/default" ]]; then
        export PATH="$NVM_ROOT/versions/node/v$(< $NVM_ROOT/alias/default)/bin${PATH+:$PATH}"
    fi

    # Allow python and ruby to be findable
    export PATH="$HOME/.pyenv/shims:$HOME/.rbenv/shims${PATH+:$PATH}"

    # Allow cargo tools to be findable
    source "$HOME/.cargo/env"

    # Skip the global compinit that Ubuntu performs in favour of the one we perform in `.zshrc`
    #
    # From: https://gist.github.com/ctechols/ca1035271ad134841284?permalink_comment_id=3664231#gistcomment-3664231
    skip_global_compinit=1
fi
