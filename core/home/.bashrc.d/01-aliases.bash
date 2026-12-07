# ~/.bashrc.d/01-aliases.bash - Shell aliases and shortcuts

# ------------------------------------------------------------------------------
# Navigation & Listing
# ------------------------------------------------------------------------------
if command -v dircolors >/dev/null 2>&1; then
    test -r ~/.dircolors && eval "$(dircolors -b ~/.dircolors)" || eval "$(dircolors -b)"
    alias grep='grep --color=auto'
    alias fgrep='fgrep --color=auto'
    alias egrep='egrep --color=auto'
fi

if command -v eza >/dev/null 2>&1; then
    alias ls='eza --icons=always'
    alias ll='eza -l --icons=always'
    alias la='eza -a --icons=always'
    alias lla='eza -al --icons=always'
else
    alias ls='ls --color=auto'
    alias ll='ls -alF'
    alias la='ls -A'
    alias l='ls -CF'
fi

alias pj='cd ~/Projects/'

# ------------------------------------------------------------------------------
# Shell Navigation & Quick Actions
# ------------------------------------------------------------------------------
alias c='clear'
alias e='exit'
alias cf='clear && fastfetch'

# ------------------------------------------------------------------------------
# Sourcing & Environment Management
# ------------------------------------------------------------------------------
alias sourceb='source ~/.bashrc'
alias sourcez='source ~/.zshrc'

# Activate Python virtual environment (.venv from uv, falling back to legacy venv)
unalias source_venv 2>/dev/null || true
source_venv() {
    local venv_dir="${1:-}"
    if [ -n "$venv_dir" ]; then
        if [ -f "$venv_dir/bin/activate" ]; then
            . "$venv_dir/bin/activate"
            return 0
        fi
        echo "Virtual environment not found at: $venv_dir/bin/activate" >&2
        return 1
    fi
    if [ -f ".venv/bin/activate" ]; then
        . ".venv/bin/activate"
    elif [ -f "venv/bin/activate" ]; then
        . "venv/bin/activate"
    else
        echo "No .venv or venv directory found in $PWD" >&2
        return 1
    fi
}

# Universal Shell Reload Helper (Shell-agnostic)
unalias source_p 2>/dev/null || true
source_p() {
    if [ -n "$ZSH_VERSION" ]; then
        source "$HOME/.zshrc"
    elif [ -n "$BASH_VERSION" ]; then
        source "$HOME/.bashrc"
    else
        . "$HOME/.profile"
    fi
}
alias sourcep='source_p'

# ------------------------------------------------------------------------------
# Quick Configuration Editing
# ------------------------------------------------------------------------------
alias confb='${EDITOR:-nvim} ~/.bashrc'
alias confz='${EDITOR:-nvim} ~/.zshrc'
alias confp='${EDITOR:-nvim} ~/.profile'
alias confa='${EDITOR:-nvim} ~/.bashrc.d/01-aliases.bash'
alias confn='${EDITOR:-nvim} ~/.config/nvim/'
alias confg='${EDITOR:-nvim} ~/.config/ghostty/config'
alias confw='${EDITOR:-nvim} ~/.config/work/work.sh'
alias conff='${EDITOR:-nvim} ~/.config/fontconfig/fonts.conf'

# ------------------------------------------------------------------------------
# Developer Tools & Cross-Platform Utilities
# ------------------------------------------------------------------------------
case "$(uname -s)" in
Darwin)
    # macOS
    alias copy='pbcopy'
    alias paste='pbpaste'
    ;;
Linux)
    # Linux
    if command -v wl-copy >/dev/null 2>&1; then
        alias copy='wl-copy'
        alias paste='wl-paste'
    elif command -v xclip >/dev/null 2>&1; then
        alias copy='xclip -selection clipboard'
        alias paste='xclip -selection clipboard -o'
    fi
    ;;
esac

alias lg='lazygit'
alias lzd='lazydocker'
